@tool
extends VBoxContainer
## Typed variable rows. Edit detached subresources until the inspector applies
## the complete form, never the graph or the shared behavior under the cursor.

const I18n = preload("timeline_i18n.gd")
const Definition = preload("../variable_definition.gd")
const Condition = preload("../variable_condition.gd")
const Group = preload("../condition_group.gd")
const Operation = preload("../variable_operation.gd")
const Event = preload("../variable_event.gd")
const NodeDef = preload("../behavior_node.gd")
const Graph = preload("../behavior_graph.gd")

signal definitions_requested

var graph: Graph
var field: String
var owner_node: NodeDef
var root_group: Group
var entries: Array[Resource] = []
var _pending: Dictionary = {}
var _invalid: Array[LineEdit] = []


static func t(en: String, zh: String) -> String:
	return zh if I18n.is_zh() else en


static func label_for(g: Graph, id: StringName) -> String:
	var variable := g.variable_for(id)
	if variable == null:
		return "? " + str(id)
	if not variable.display_name.is_empty():
		return variable.display_name
	return str(id)


static func summary(g: Graph, group: Group) -> String:
	if group == null: return ""
	var pieces := PackedStringArray()
	for term: Resource in group.conditions:
		if term is Group:
			pieces.append("(" + summary(g, term) + ")")
		elif term is Condition:
			pieces.append("%s %s %s" % [label_for(g, term.variable_id), term.comparator, term.value])
	return (t(" or ", " 或 ") if group.mode == &"any" else t(" and ", " 且 ")).join(pieces)


static func trigger_label(key: StringName) -> String:
	match key:
		&"enter": return t("On entry", "进入行为")
		&"exit": return t("On exit", "退出行为")
		&"hit": return t("On confirmed hit", "攻击段命中")
		&"event": return t("Timeline event", "时间轴事件")
		&"interrupted": return t("Forced hit", "强制受击打断")
		&"land": return t("On landing", "角色落地")
		&"commit": return t("Winning transition", "转移胜出")
	return str(key)


static func valid_int(input: String) -> bool:
	# SpinBox uses floating point, which cannot roundtrip every int64.
	var raw := input.strip_edges()
	if not raw.is_valid_int(): return false
	var digits := raw.trim_prefix("-").trim_prefix("+").lstrip("0")
	var bound := "9223372036854775808" if raw.begins_with("-") else "9223372036854775807"
	return digits.length() < 19 or (digits.length() == 19 and digits <= bound)


static func choice(parent: Control, key: String, labels: Dictionary, selected: Variant, changed: Callable) -> OptionButton:
	var opt := OptionButton.new()
	opt.name = key
	opt.size_flags_horizontal = SIZE_EXPAND_FILL
	opt.fit_to_longest_item = false
	opt.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	parent.add_child(opt)
	if not labels.has(selected): labels[selected] = "? " + str(selected)
	for value: Variant in labels:
		var index := opt.item_count
		opt.add_item(str(labels[value]))
		opt.set_item_metadata(index, value)
		opt.get_popup().set_item_tooltip(index, str(value))
		if value == selected:
			opt.select(index)
			opt.tooltip_text = str(value)
	opt.item_selected.connect(func(i: int) -> void:
		var value: Variant = opt.get_item_metadata(i)
		opt.tooltip_text = str(value)
		changed.call(value))
	return opt


static func line(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	parent.add_child(row)
	return row


static func button(parent: Control, key: String, title: String, action: Callable, tip: String = "") -> Button:
	var btn := Button.new()
	btn.name = key
	btn.text = title
	btn.tooltip_text = tip
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(action)
	parent.add_child(btn)
	return btn


static func caption(parent: Control, title: String) -> Label:
	var label := Label.new()
	label.text = title
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	label.modulate.a = 0.76
	parent.add_child(label)
	return label


func present(g: Graph, resource: Resource, property: String) -> void:
	graph = g
	field = property
	owner_node = resource as NodeDef
	name = "VariableForm_" + field
	root_group = null
	entries = []
	_pending.clear()
	if field in ["entry_conditions", "variable_conditions"]:
		var condition := resource.get(field) as Group
		if condition != null:
			root_group = condition.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as Group
	else:
		for item: Resource in resource.get(field):
			if item != null:
				entries.append(item.duplicate_deep(Resource.DEEP_DUPLICATE_ALL))
	_draw_form()


func write_into(resource: Resource) -> bool:
	for entry: LineEdit in _invalid:
		if not valid_int(entry.text):
			entry.grab_focus()
			return false
	if field in ["entry_conditions", "variable_conditions"]:
		resource.set(field, root_group if root_group != null and not root_group.conditions.is_empty() else null)
	else:
		resource.set(field, entries)
	return true


func _draw_form() -> void:
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	_invalid.clear()
	if graph.variables.is_empty() and root_group == null and entries.is_empty():
		button(self, "ShowVariables", t("Define variables…", "先定义变量…"), definitions_requested.emit)
		return
	match field:
		"entry_conditions", "variable_conditions":
			if root_group == null:
				root_group = Group.new()
			_group(self, root_group, true)
		"variable_operations":
			_operations(self, entries)
		"variable_events":
			_events()


func _card(parent: Control, key: String) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.name = key
	parent.add_child(panel)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.16, 0.28, 0.42, 0.13)
	bg.set_corner_radius_all(3)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		bg.set_content_margin(side, 4)
	panel.add_theme_stylebox_override("panel", bg)
	var box := VBoxContainer.new()
	panel.add_child(box)
	return box


func _move(items: Array[Resource], index: int, destination: int) -> void:
	var item := items[index]
	items.remove_at(index)
	items.insert(destination, item)
	_draw_form()


func _tools(parent: Control, items: Array[Resource], index: int) -> void:
	if items.size() > 1:
		button(parent, "Up", "↑", _move.bind(items, index, index - 1), t("Move up", "上移")).disabled = index == 0
		button(parent, "Down", "↓", _move.bind(items, index, index + 1), t("Move down", "下移")).disabled = index + 1 >= items.size()
	button(parent, "Remove", "×", func() -> void:
		items.remove_at(index)
		_draw_form(), t("Remove", "移除"))


func _new_row(is_operation: bool) -> Resource:
	var row: Resource = Operation.new() if is_operation else Condition.new()
	var variable := graph.variables[0] as Definition
	row.variable_id = variable.variable_id
	row.value = variable.default_value
	return row


func _group(parent: Control, group: Group, outer: bool, index: int = -1) -> void:
	var head := line(parent)
	choice(head, "Mode", {&"all": t("ALL · Every condition", "全部满足"), &"any": t("ANY · At least one", "任一满足")},
			group.mode, func(value: StringName) -> void: group.mode = value)
	if not outer: _tools(head, root_group.conditions, index)
	for i: int in group.conditions.size():
		var item := group.conditions[i]
		if item is Group:
			_group(_card(parent, "Group_" + str(i)), item, false, i)
		elif item is Condition:
			_variable_row(parent, group.conditions, i, false)
	var bar := line(parent)
	button(bar, "AddCondition", t("+ Condition", "+ 条件"), func() -> void:
		group.conditions.append(_new_row(false))
		_draw_form()).disabled = graph.variables.is_empty()
	if outer:
		button(bar, "AddGroup", t("+ Group", "+ 条件组"), func() -> void:
			var inner := Group.new()
			inner.mode = &"any" if group.mode == &"all" else &"all"
			inner.conditions.append(_new_row(false))
			group.conditions.append(inner)
			_draw_form()).disabled = graph.variables.is_empty()


func _operations(parent: Control, items: Array[Resource]) -> void:
	for index: int in items.size():
		_variable_row(parent, items, index, true)
	button(parent, "AddOperation", t("+ Operation", "+ 添加修改"), func() -> void:
		items.append(_new_row(true))
		_draw_form()).disabled = graph.variables.is_empty()


func _variable_row(parent: Control, items: Array[Resource], index: int, is_op: bool) -> void:
	var item := items[index]
	var card := _card(parent, ("Operation_" if is_op else "Condition_") + str(index))
	var head := line(card)
	var labels := {}
	for variable: Definition in graph.variables:
		if variable == null: continue
		labels[variable.variable_id] = label_for(graph, variable.variable_id)
	choice(head, "Variable", labels, item.variable_id, func(id: StringName) -> void:
		if id == item.variable_id: return
		item.variable_id = id
		_pending.erase(item)
		var def := graph.variable_for(id)
		if def == null: return
		item.value = def.default_value
		if is_op: item.operation = &"set"
		else: item.comparator = &"=="
		_draw_form())
	_tools(head, items, index)
	var variable := graph.variable_for(item.variable_id)
	if variable == null:
		caption(card, t("Missing variable", "变量已失效"))
		return
	var row := line(card)
	if is_op:
		var options := {&"set": t("Set", "设置"), &"reset": t("Reset", "重置")}
		if variable.kind == &"int":
			options[&"add"] = t("Add", "增加")
			options[&"subtract"] = t("Subtract", "减少")
		choice(row, "Operation", options, item.operation, func(op: StringName) -> void:
			if op == item.operation: return
			item.operation = op
			_pending.erase(item)
			item.value = 1 if op in [&"add", &"subtract"] else variable.default_value
			_draw_form())
		if item.operation == &"reset": return
	else:
		var options := {&"==": "==", &"!=": "!="}
		if variable.kind == &"int":
			for op: StringName in [&">", &">=", &"<", &"<="]:
				options[op] = str(op)
		choice(row, "Comparator", options, item.comparator, func(op: StringName) -> void: item.comparator = op)
	if variable.kind == &"bool":
		choice(row, "Value", {true: t("True", "真"), false: t("False", "假")}, item.value,
			func(value: bool) -> void: item.value = value)
	else:
		var edit := LineEdit.new()
		edit.name = "Value"
		edit.size_flags_horizontal = SIZE_EXPAND_FILL
		edit.text = _pending.get(item, str(item.value))
		row.add_child(edit)
		_invalid.append(edit)
		edit.text_changed.connect(func(value: String) -> void:
			_pending[item] = value
			if valid_int(value):
				item.value = value.to_int()
				edit.remove_theme_color_override("font_color")
			else:
				edit.add_theme_color_override("font_color", Color("#e47373")))


func _events() -> void:
	var sources := []
	if owner_node == null:
		sources = [[&"land", &""], [&"interrupted", &""]]
	else:
		sources = [[&"enter", &""], [&"exit", &""]]
		if owner_node.definition != null:
			for track: Resource in owner_node.definition.tracks:
				if track != null and track.kind in [&"event", &"attack"]:
					sources.append([&"hit" if track.kind == &"attack" else &"event", track.track_id])
	var used := []
	for event: Event in entries:
		used.append([event.trigger, event.track_id])
	var available := sources.filter(func(pair: Array) -> bool: return not used.has(pair))
	for i: int in entries.size():
		var event := entries[i] as Event
		var card := _card(self, "Event_" + str(i))
		var row := line(card)
		var options := {}
		for source: Array in sources:
			if source == used[i] or source in available:
				options[source] = trigger_label(source[0]) + (" · " + str(source[1]) if not str(source[1]).is_empty() else "")
		choice(row, "Trigger", options, used[i], func(pair: Array) -> void:
			event.trigger = pair[0]
			event.track_id = pair[1]
			_draw_form())
		_tools(row, entries, i)
		_operations(card, event.operations)
	if not available.is_empty() and not graph.variables.is_empty():
		var add := MenuButton.new()
		add.name = "AddEvent"
		add.text = t("+ Event", "+ 添加事件")
		add.flat = false
		add_child(add)
		for pair: Array in available:
			add.get_popup().add_item(trigger_label(pair[0]) + (" · " + str(pair[1]) if not str(pair[1]).is_empty() else ""))
		add.get_popup().id_pressed.connect(func(i: int) -> void:
			var event := Event.new()
			event.trigger = available[i][0]
			event.track_id = available[i][1]
			event.operations.append(_new_row(true))
			entries.append(event)
			_draw_form())


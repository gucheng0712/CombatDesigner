@tool
extends VBoxContainer
## Graph-local definitions and graph events share the graph document's undo history.
const UI = preload("graph_inspector.gd")
const Form = preload("graph_variable_form.gd")
const Graph = preload("../behavior_graph.gd")
const Definition = preload("../variable_definition.gd")

signal committed(graph: Graph, title: String)
signal locate(reference: Dictionary)
signal message(text: String)

var graph: Graph
var current: StringName
var search := LineEdit.new()
var list := Tree.new()
var fields: Dictionary = {}
var events := Form.new()
var refs: Array[Dictionary] = []
var _form := VBoxContainer.new()
var _definitions := VBoxContainer.new()
var _events_scroll := ScrollContainer.new()
var _switch: Button
var _toolbar: HBoxContainer
var _new: Button
var _duplicate: Button
var _delete: Button
var _apply: Button
var _box := VBoxContainer.new()
var _scroll := ScrollContainer.new()
var _showing_events := false
var _updating := false


func _ready() -> void:
	add_theme_constant_override("separation", 4)
	_toolbar = Form.line(self)
	_new = UI.icon_button(_toolbar, "Add", "+", UI.t("New variable", "新建变量"), _add.bind(false), "NewVariable")
	_duplicate = UI.icon_button(_toolbar, "Duplicate", UI.t("Copy", "复制"), UI.t("Duplicate variable", "复制变量"), _add.bind(true), "DuplicateVariable")
	_delete = UI.icon_button(_toolbar, "Remove", "×", UI.t("Delete unreferenced variable", "删除未使用的变量"), _remove, "DeleteVariable")
	_switch = Form.button(_toolbar, "GraphEvents", UI.t("Events", "图事件"), func() -> void: show_events(not _showing_events))
	_switch.toggle_mode = true
	_switch.tooltip_text = UI.t("Landing and forced interruption", "落地和强制受击打断时修改变量")
	_switch.size_flags_horizontal = SIZE_EXPAND_FILL
	_apply = Form.button(_toolbar, "ApplyVariables", UI.t("Apply", "应用"), apply)
	_apply.tooltip_text = UI.t("Apply to graph draft", "应用到图草稿，保存连招图后生效")
	_definitions.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(_definitions)
	search.name = "VariableSearch"
	search.placeholder_text = UI.t("Search by group, name or ID", "搜索分组、名称或标识")
	search.clear_button_enabled = true
	search.text_changed.connect(func(_text: String) -> void: _refresh_list())
	_definitions.add_child(search)
	list.name = "VariableList"
	list.columns = 3
	list.hide_root = true
	list.column_titles_visible = true
	list.set_column_title(0, UI.t("Group / variable", "分组 / 变量"))
	list.set_column_title(1, UI.t("Default", "默认值"))
	list.set_column_title(2, UI.t("Refs", "引用"))
	list.set_column_expand_ratio(0, 3)
	list.set_column_expand_ratio(1, 1)
	list.set_column_expand_ratio(2, 1)
	list.custom_minimum_size.y = 90
	list.size_flags_vertical = SIZE_EXPAND_FILL
	list.item_selected.connect(_pick)
	_definitions.add_child(list)
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_scroll.size_flags_stretch_ratio = 1.8
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_definitions.add_child(_scroll)
	_form.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll.add_child(_form)
	_events_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_events_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_events_scroll)
	_box.size_flags_horizontal = SIZE_EXPAND_FILL
	_events_scroll.add_child(_box)
	Form.caption(_box, UI.t("Graph events · after landing resets or on forced hit",
			"图事件 · 角色落地重置后，或强制受击打断时执行"))
	_box.add_child(events)
	events.definitions_requested.connect(show_events.bind(false))
	show_events(false)


func present(value: Graph) -> void:
	if graph == value and value != null: return
	graph = value
	if graph == null or graph.variable_for(current) == null:
		current = &""
		if graph != null and not graph.variables.is_empty() and graph.variables[0] != null:
			current = graph.variables[0].variable_id
	_refresh_list()
	_edit()
	if graph != null: events.present(graph, graph, "variable_events")
	_update_buttons()


func _update_buttons() -> void:
	var enabled := graph != null and graph.variable_for(current) != null
	_new.disabled = graph == null
	_duplicate.disabled = not enabled
	_delete.disabled = not enabled or not refs.is_empty()
	_delete.tooltip_text = UI.t("Remove references before deleting", "请先移除下方列出的引用") if not refs.is_empty() else UI.t("Delete", "删除")
	_apply.disabled = graph == null or not (_showing_events or enabled)
	_switch.disabled = graph == null


func show_events(value: bool) -> void:
	_showing_events = value
	_switch.set_pressed_no_signal(value)
	_switch.text = UI.t("Variables", "返回变量") if value else UI.t("Events", "图事件")
	_definitions.visible = not value
	_events_scroll.visible = value
	for btn: Button in [_new, _duplicate, _delete]: btn.visible = not value
	_update_buttons()


func _refresh_list() -> void:
	_updating = true
	list.clear()
	var root := list.create_item()
	var groups := {}
	var query := search.text.strip_edges().to_lower()
	if graph != null:
		for def: Definition in graph.variables:
			if def == null: continue
			if not query.is_empty() and not ("%s %s %s" % [def.group, def.variable_id, def.display_name]).to_lower().contains(query):
				continue
			if not groups.has(def.group):
				var parent := list.create_item(root)
				parent.set_text(0, def.group if not def.group.is_empty() else UI.t("Ungrouped", "未分组"))
				for col: int in 3: parent.set_selectable(col, false)
				groups[def.group] = parent
			var item := list.create_item(groups[def.group])
			var count := graph.variable_references(def.variable_id).size()
			item.set_metadata(0, def.variable_id)
			item.set_text(0, Form.label_for(graph, def.variable_id))
			item.set_text(1, str(def.default_value))
			item.set_text(2, str(count))
			var icon := "bool" if def.kind == &"bool" else "int"
			if has_theme_icon(icon, "EditorIcons"): item.set_icon(0, get_theme_icon(icon, "EditorIcons"))
			for col: int in 3:
				item.set_tooltip_text(col, "%s · %s\n%s" % [def.variable_id, def.kind, def.description])
			if current == def.variable_id: item.select(0)
	_updating = false


func _pick() -> void:
	if _updating or list.get_selected() == null: return
	var id: Variant = list.get_selected().get_metadata(0)
	if id != null: select_variable(id)


func select_variable(id: StringName) -> void:
	current = id
	show_events(false)
	_edit()
	_scroll.scroll_vertical = 0


func reveal(id: StringName) -> void:
	search.text = ""
	select_variable(id)
	_refresh_list()
	if list.get_selected() != null: list.scroll_to_item(list.get_selected())


func _input_row(key: String, title: String, control: Control) -> void:
	var row := Form.line(_form)
	var label := Form.caption(row, title)
	label.size_flags_stretch_ratio = 0.62
	label.size_flags_vertical = SIZE_SHRINK_CENTER
	control.name = key
	control.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(control)
	fields[key] = control


func _text_field(key: String, title: String, initial: String) -> void:
	var input := LineEdit.new()
	input.text = initial
	_input_row(key, title, input)


func _toggle(key: String, title: String, initial: bool) -> void:
	var check := CheckButton.new()
	check.button_pressed = initial
	_input_row(key, title, check)


func _bound(key: String, title: String, enabled: bool, value: int) -> void:
	var container := HBoxContainer.new()
	_input_row("range_" + key, title, container)
	var check := CheckBox.new()
	check.name = "has_" + key
	check.button_pressed = enabled
	container.add_child(check)
	var input := LineEdit.new()
	input.name = key + "_value"
	input.text = str(value)
	input.size_flags_horizontal = SIZE_EXPAND_FILL
	input.editable = enabled
	container.add_child(input)
	check.toggled.connect(func(active: bool) -> void: input.editable = active)
	fields[check.name] = check
	fields[input.name] = input


func _edit() -> void:
	fields.clear()
	refs.clear()
	for child: Node in _form.get_children():
		_form.remove_child(child)
		child.queue_free()
	var def := graph.variable_for(current) if graph != null else null
	if def == null:
		Form.caption(_form, UI.t("Create a graph variable with +. Each fighter has its own value.",
				"点 + 新建变量。每名角色独立保存当前值。"))
		_update_buttons()
		return
	refs = graph.variable_references(current)
	_text_field("variable_id", UI.t("Stable ID", "稳定标识"), str(current))
	_text_field("display_name", UI.t("Name", "显示名称"), def.display_name)
	_text_field("group", UI.t("Group", "分组"), def.group)
	var kind := OptionButton.new()
	kind.add_item(UI.t("Boolean", "布尔值"))
	kind.add_item(UI.t("Integer", "整数"))
	kind.fit_to_longest_item = false
	kind.select(1 if def.kind == &"int" else 0)
	kind.disabled = not refs.is_empty()
	if kind.disabled: kind.tooltip_text = UI.t("Clear references before changing type", "修改类型前请先移除引用")
	_input_row("kind", UI.t("Type", "类型"), kind)
	_toggle("bool_value", UI.t("Default", "默认值"), def.kind == &"bool" and def.default_value == true)
	_text_field("int_value", UI.t("Default", "默认值"), str(def.default_value) if def.kind == &"int" else "0")
	_bound("min", UI.t("Minimum", "最小值"), def.has_min, def.min_value)
	_bound("max", UI.t("Maximum", "最大值"), def.has_max, def.max_value)
	kind.item_selected.connect(_show_type)
	_show_type(kind.selected)
	_toggle("reset_on_land", UI.t("Reset on landing", "落地重置"), def.reset_on_land)
	var description := TextEdit.new()
	description.text = def.description
	description.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	description.custom_minimum_size.y = 56
	_input_row("description", UI.t("Description", "说明"), description)
	_form.add_child(HSeparator.new())
	Form.caption(_form, UI.t("References · ", "引用位置 · ") + str(refs.size()))
	for i: int in refs.size():
		var ref := refs[i]
		var title := str(ref.node) if not str(ref.node).is_empty() else UI.t("Global", "全局")
		if not str(ref.rule).is_empty(): title += " / " + str(ref.rule)
		var field := str(ref.field).get_slice("/", 0)
		var description_field := str({
			"entry_conditions": UI.t("Entry", "主动进入条件"),
			"variable_conditions": UI.t("Conditions", "转移条件"),
			"variable_operations": UI.t("On win", "转移成功"),
		}.get(field, Form.trigger_label(ref.trigger)))
		if not str(ref.track).is_empty(): description_field += " · " + str(ref.track)
		var btn := Form.button(_form, "Reference_" + str(i), title + " · " + description_field,
				func() -> void: locate.emit(ref), ref.location)
		btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_update_buttons()


func _show_type(index: int) -> void:
	fields.bool_value.get_parent().visible = index == 0
	for key: String in ["int_value", "range_min", "range_max"]:
		fields[key].get_parent().visible = index == 1


func _add(copy: bool) -> void:
	if graph == null: return
	var draft := graph.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as Graph
	var def := Definition.new()
	var prefix := "var"
	if copy:
		var source := draft.variable_for(current)
		if source == null: return
		def = source.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as Definition
		prefix = str(current)
		if not def.display_name.is_empty(): def.display_name += UI.t(" copy", " 副本")
	var i := 1
	while draft.variable_for(StringName("%s_%d" % [prefix, i])) != null: i += 1
	current = StringName("%s_%d" % [prefix, i])
	def.variable_id = current
	draft.variables.append(def)
	search.text = ""
	committed.emit(draft, UI.t("Add variable", "添加变量"))
	fields.variable_id.grab_focus()
	fields.variable_id.select_all()


func _remove() -> void:
	if graph == null or graph.variable_for(current) == null: return
	if not graph.variable_references(current).is_empty():
		message.emit(UI.t("Remove references before deleting", "请先移除下方列出的引用"))
		return
	var draft := graph.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as Graph
	draft.variables.erase(draft.variable_for(current))
	current = &""
	committed.emit(draft, UI.t("Delete variable", "删除变量"))


func apply() -> void:
	if graph == null: return
	var draft := graph.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as Graph
	if _showing_events:
		if not events.write_into(draft):
			message.emit(UI.t("Expected 64-bit integer", "请输入有效的 64 位整数"))
			return
		committed.emit(draft, UI.t("Edit graph events", "编辑图事件"))
		return
	var key := StringName(str(fields.variable_id.text).strip_edges())
	if not draft.rename_variable(current, key):
		message.emit(UI.t("Invalid or duplicate variable ID", "变量标识无效或重复"))
		return
	var def := draft.variable_for(key)
	def.display_name = str(fields.display_name.text).strip_edges()
	def.group = str(fields.group.text).strip_edges()
	def.description = fields.description.text
	def.reset_on_land = fields.reset_on_land.button_pressed
	var integer: bool = fields.kind.selected == 1
	def.kind = &"int" if integer else &"bool"
	def.has_min = integer and fields.has_min.button_pressed
	def.has_max = integer and fields.has_max.button_pressed
	if integer:
		for entry: String in ["int_value", "min_value", "max_value"]:
			if (entry == "min_value" and not def.has_min) or (entry == "max_value" and not def.has_max): continue
			if not Form.valid_int(fields[entry].text):
				fields[entry].grab_focus()
				message.emit(UI.t("Expected a 64-bit integer", "请输入有效的 64 位整数"))
				return
		def.min_value = str(fields.min_value.text).to_int() if def.has_min else 0
		def.max_value = str(fields.max_value.text).to_int() if def.has_max else 0
		def.default_value = str(fields.int_value.text).to_int()
		if def.bounded(def.default_value) != def.default_value or (def.has_min and def.has_max and def.min_value > def.max_value):
			message.emit(UI.t("Check the bounds and default", "请检查上下限和默认值"))
			return
	else:
		def.default_value = fields.bool_value.button_pressed
	current = key
	search.text = ""
	committed.emit(draft, UI.t("Edit variable", "编辑变量"))


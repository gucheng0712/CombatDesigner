@tool
extends VBoxContainer
## Read-only view of the transitions that can enter or leave one node.
const UI = preload("graph_inspector.gd")
const Graph = preload("../behavior_graph.gd")
const NodeDef = preload("../behavior_node.gd")
const Rule = preload("../behavior_transition.gd")
const Role = preload("../character_config.gd")
const Track = preload("../behavior_track.gd")
const Extension = preload("../extension_ref.gd")

signal navigate(node_id: StringName, rule_id: StringName, is_global: bool)
signal locate_window(node_id: StringName, window_id: StringName)

var _rows := {"incoming":[], "outgoing":[]}
var _scroll := ScrollContainer.new()
var _list := VBoxContainer.new()
var _graph: Graph
var _selected: StringName


func _ready() -> void:
	name = "NodeRelations"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 4)
	_scroll.add_child(_list)
	_render()


func present(graph: Graph, node_id: StringName, config: Role) -> void:
	var moved := _graph != graph or _selected != node_id
	_graph = graph
	_selected = node_id
	_rows = {"incoming":[], "outgoing":[]}
	if graph != null and graph.node_for(node_id) != null:
		if config != null:
			_role_entry(config.initial_node, "entry", UI.t("The character starts here", "角色创建或重置时进入"))
			_role_entry(config.hurt_node, "hurt", UI.t("Default destination when a hit forces a reaction", "命中触发强制受击时的默认去向"))
			_role_entry(config.death_node, "death", UI.t("Health reaches zero at settlement", "结算后生命降至零时进入"))
		for item: Resource in graph.nodes:
			var source := item as NodeDef
			if source != null:
				_collect(source)
	if is_node_ready():
		_render()
		if moved: _scroll.scroll_vertical = 0


func rows_for_test() -> Dictionary:
	return _rows.duplicate(true)


func _row(kind: String, source: StringName, target: StringName, condition: String) -> Dictionary:
	return {"kind":kind, "source":source, "target":target, "rule":&"", "window":&"", "window_valid":false,
		"is_global":false, "condition":condition, "details":""}


func _append(row: Dictionary) -> void:
	if row.target == _selected: _rows.incoming.append(row)
	if row.source == _selected: _rows.outgoing.append(row)


func _role_entry(target: StringName, kind: String, reason: String) -> void:
	if target == _selected:
		_append(_row(kind, &"", target, reason))


func _collect(source: NodeDef) -> void:
	var def := source.definition
	var masked: Array[StringName] = source.blocked_globals.duplicate()
	var fallback_rules: Dictionary = {}
	for resource: Resource in source.rules:
		var rule := resource as Rule
		if rule == null: continue
		if not rule.overrides_global.is_empty():
			if rule.replace_global:
				masked.append(rule.overrides_global)
			else:
				if not fallback_rules.has(rule.overrides_global):
					fallback_rules[rule.overrides_global] = PackedStringArray()
				fallback_rules[rule.overrides_global].append(str(rule.rule_id))
		_input_row(source, rule, false)
	for resource: Resource in _graph.global_rules:
		var rule := resource as Rule
		if rule != null and not masked.has(rule.rule_id):
			_input_row(source, rule, true, fallback_rules.get(rule.rule_id, PackedStringArray()))
	if def != null and not def.loop and not source.end_target.is_empty():
		if source.node_id == _selected or source.end_target == _selected:
			var last := def.frame_count - 1
			var finished := UI.t("After frame %d completes", "第 %d 帧执行完毕") % last
			_append(_row("end", source.node_id, source.end_target, finished))
	if not source.landing_target.is_empty() and (source.node_id == _selected or source.landing_target == _selected):
		_append(_row("landing", source.node_id, source.landing_target, UI.t("On contact with the ground from the air", "从空中实际接触地面时")))
	if source.node_id == _selected and def != null:
		for resource: Resource in def.tracks:
			var track := resource as Track
			if track != null and track.kind == &"event" and track.extension != null:
				var event := UI.t("Frame %d · %s may request a destination at runtime", "第 %d 帧 · 事件 %s 可在运行时申请去向")
				_append(_row("script", source.node_id, &"", event % [track.start_frame, track.track_id]))


func _input_row(source: NodeDef, rule: Rule, inherited: bool, fallbacks: PackedStringArray = []) -> void:
	if source.node_id != _selected and rule.target != _selected: return
	var pieces := PackedStringArray()
	var action := str(rule.intent)
	if not rule.chord_intent.is_empty():
		action += " + " + str(rule.chord_intent)
	pieces.append((UI.t("Release %s", "松开 %s") if rule.on_release else UI.t("Press %s", "按下 %s")) % action)
	if rule.footing == 1:
		pieces.append(UI.t("grounded", "在地面"))
	elif rule.footing == 2:
		pieces.append(UI.t("airborne", "在空中"))
	var window := source.definition.find_window(rule.window_id) if source.definition != null else null
	if window != null:
		pieces.append(UI.t("frames [%d, %d)", "窗口帧 [%d, %d)") % [window.start_frame,window.end_frame])
	elif not rule.window_id.is_empty():
		pieces.append(UI.t("missing window %s", "缺失窗口 %s") % rule.window_id)
	if not rule.required_hit.is_empty():
		pieces.append(UI.t("normal hit by %s", "%s 正常命中") % rule.required_hit)
	if not rule.required_direction.is_empty():
		var bearing := UI.t("at decision", "裁决时方位") if rule.direction_at_decision else UI.t("at input", "输入时方位")
		pieces.append(UI.t("direction %s (%s)", "方向 %s（%s）") % [rule.required_direction,bearing])
	if rule.cost > 0: pieces.append(UI.t("stamina ≥ %d", "精力 ≥ %d") % rule.cost)
	if rule.cooldown_steps > 0: pieces.append(UI.t("cooldown ready (%d steps)", "冷却就绪（%d 步）") % rule.cooldown_steps)
	if rule.pair_with_entry: pieces.append(UI.t("paired with the entry press", "匹配进入本行为的按下"))
	if not rule.chord_intent.is_empty():
		pieces.append(UI.t("presses ≤ %d steps apart", "两次按下步差 ≤ %d") % rule.chord_steps)
	if rule.wait_steps > 0:
		pieces.append(UI.t("single input waits %d steps", "单键等待 %d 步") % rule.wait_steps)
	for entry: Resource in rule.extensions:
		var ext := entry as Extension
		if ext != null:
			var parameters := "" if ext.parameters.is_empty() else " " + JSON.stringify(ext.parameters)
			pieces.append(UI.t("condition %s", "条件 %s") % ext.type_id + parameters)
	if not fallbacks.is_empty():
		pieces.append(UI.t("fallback if none qualify: %s", "以下局部规则均不合格时回退：%s") % ", ".join(fallbacks))
	if not rule.overrides_global.is_empty():
		var mode := UI.t("replaces %s", "完全替换 %s") if rule.replace_global else UI.t("preferred over %s", "合格时优先于 %s")
		pieces.append(mode % rule.overrides_global)
	var row := _row("input",source.node_id,rule.target," · ".join(pieces))
	row.rule = rule.rule_id
	row.window = rule.window_id
	row.window_valid = window != null
	row.is_global = inherited
	row.details = UI.t("Priority %d · tie order %d", "优先级 %d · 显式次序 %d") % [rule.priority,rule.order]
	_append(row)


func _render() -> void:
	for old: Node in _list.get_children():
		_list.remove_child(old)
		old.queue_free()
	var node := _graph.node_for(_selected) if _graph != null else null
	if node == null:
		_label(_list, UI.t("Select a node to inspect its routes.", "选择一个节点查看来源与去向。"))
		return
	var title := _label(_list, _node_name(_selected))
	title.name = "SelectedNodeTitle"
	title.add_theme_font_size_override("font_size", _list.get_theme_font_size("font_size", "Label") + 3)
	_section("incoming", UI.t("From", "来源"))
	_section("outgoing", UI.t("To", "去向"))


func _section(direction: String, caption: String) -> void:
	var entries: Array = _rows[direction]
	_list.add_child(HSeparator.new())
	_label(_list, "%s  ·  %d" % [caption, entries.size()])
	if entries.is_empty():
		_label(_list, UI.t("No declared incoming route", "没有声明的来源") if direction == "incoming" else UI.t("No declared outgoing route", "没有声明的去向"))
	for row: Dictionary in entries:
		_show_row(row, direction)


func _show_row(row: Dictionary, direction: String) -> void:
	var block := VBoxContainer.new()
	block.set_meta("relation", row.duplicate(true))
	block.set_meta("direction", direction)
	block.add_theme_constant_override("separation", 0)
	_list.add_child(block)
	var heading := HFlowContainer.new()
	block.add_child(heading)
	var other := StringName(row.source if direction == "incoming" else row.target)
	_label(heading, _kind_name(row))
	if not other.is_empty():
		var link := _link(heading, _node_name(other), "NodeLink")
		link.disabled = _graph.node_for(other) == null
		link.tooltip_text = UI.t("Open node %s", "查看节点 %s") % other
		link.pressed.connect(func() -> void: navigate.emit(other, &"", false))
	var trigger := _label(block, row.condition)
	trigger.name = "TriggerLabel"
	trigger.tooltip_text = row.details
	if row.kind == "input":
		var links := HFlowContainer.new()
		block.add_child(links)
		var rule_link := _link(links, UI.t("Rule %s", "规则 %s") % row.rule, "RuleLink")
		rule_link.tooltip_text = row.details
		rule_link.pressed.connect(func() -> void: navigate.emit(row.source, row.rule, row.is_global))
		if not str(row.window).is_empty():
			var window_link := _link(links, UI.t("Window %s", "窗口 %s") % row.window, "WindowLink")
			window_link.disabled = not row.window_valid
			window_link.pressed.connect(func() -> void: locate_window.emit(row.source, row.window))


func _node_name(id: StringName) -> String:
	var node := _graph.node_for(id)
	if node == null or node.display_name.is_empty() or node.display_name == str(id): return str(id)
	return "%s · %s" % [node.display_name,id]


func _kind_name(row: Dictionary) -> String:
	match row.kind:
		"input": return UI.t("Global input", "全局输入") if row.is_global else UI.t("Input", "输入")
		"end": return UI.t("Natural end", "自然结束")
		"landing": return UI.t("Landing", "触地")
		"entry": return UI.t("Character entry", "角色入口")
		"hurt": return UI.t("Hurt mapping", "受击映射")
		"death": return UI.t("Death mapping", "死亡映射")
		"script": return UI.t("Script request", "脚本请求")
	return ""


func _label(parent: Control, caption: String) -> Label:
	var label := Label.new()
	label.text = caption
	if parent is VBoxContainer:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(label)
	return label


func _link(parent: Control, caption: String, control_name: String) -> LinkButton:
	var link := LinkButton.new()
	link.name = control_name
	link.text = caption
	link.focus_mode = Control.FOCUS_ALL
	link.underline = LinkButton.UNDERLINE_MODE_ON_HOVER
	link.add_theme_color_override("font_color", get_theme_color("accent_color","Editor"))
	parent.add_child(link)
	return link

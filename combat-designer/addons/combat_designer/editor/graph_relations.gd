@tool
extends VBoxContainer
## Read-only structured route overview of transitions entering or leaving one node.

const UI = preload("graph_inspector.gd")
const VariableForm = preload("graph_variable_form.gd")
const Graph = preload("../behavior_graph.gd")
const NodeDef = preload("../behavior_node.gd")
const Rule = preload("../behavior_transition.gd")
const Role = preload("../character_config.gd")
const Track = preload("../behavior_track.gd")
const Extension = preload("../extension_ref.gd")

signal navigate(node_id: StringName, rule_id: StringName, is_global: bool)
signal locate_window(node_id: StringName, window_id: StringName)

const KIND_COLORS := {
	"input": Color("#52a39b"),
	"global": Color("#c89b3c"),
	"end": Color("#7c8998"),
	"landing": Color("#6ea4d8"),
	"entry": Color("#6ea8dc"),
	"hurt": Color("#c96b6b"),
	"death": Color("#b85a5a"),
	"script": Color("#8b7ec4"),
}

var _rows := {"incoming": [], "outgoing": []}
var _scroll := ScrollContainer.new()
var _list := VBoxContainer.new()
var _graph: Graph
var _selected: StringName
var _default_node: StringName
var _hurt_node: StringName
var _death_node: StringName
var _collapsed: Dictionary = {}


func _ready() -> void:
	name = "NodeRelations"
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	add_theme_constant_override("separation", 3)
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 4)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_top", 4)
	margin.add_theme_constant_override("margin_bottom", 8)
	_scroll.add_child(margin)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 5)
	margin.add_child(_list)
	_render()


func _editor_color(name_key: String, fallback: Color) -> Color:
	if has_theme_color(name_key, "Editor"):
		return get_theme_color(name_key, "Editor")
	return fallback


func _muted_color(alpha: float = 0.70) -> Color:
	var c := _editor_color("font_color", Color("#e0e0e0"))
	return Color(c.r, c.g, c.b, alpha)


func present(graph: Graph, node_id: StringName, config: Role) -> void:
	var moved := _graph != graph or _selected != node_id
	_graph = graph
	_selected = node_id
	_default_node = config.initial_node if config != null else &""
	_hurt_node = config.hurt_node if config != null else &""
	_death_node = config.death_node if config != null else &""
	_rows = {"incoming": [], "outgoing": []}
	if graph != null and graph.node_for(node_id) != null:
		if config != null:
			_role_entry(_default_node, "entry", UI.t(
				"Start, reset, or default fallback on action end",
				"开场、复位或未指定后继的非循环行为结束时进入"))
			_role_entry(config.hurt_node, "hurt", UI.t("Default forced hit reaction", "命中触发强制受击时的默认去向"))
			_role_entry(config.death_node, "death", UI.t("Health reaches zero at settlement", "结算后生命归零时进入"))
		for item: Resource in graph.nodes:
			var source := item as NodeDef
			if source != null:
				_collect(source)
	if is_node_ready():
		_render()
		if moved:
			_scroll.scroll_vertical = 0


func rows_for_test() -> Dictionary:
	return _rows.duplicate(true)


func _row(kind: String, source: StringName, target: StringName, condition: String) -> Dictionary:
	return {
		"kind": kind,
		"source": source,
		"target": target,
		"rule": &"",
		"window": &"",
		"window_valid": false,
		"is_global": false,
		"condition": condition,
		"details": "",
	}


func _append(row: Dictionary) -> void:
	if row.target == _selected:
		_rows.incoming.append(row)
	if row.source == _selected:
		_rows.outgoing.append(row)


func _role_entry(target: StringName, kind: String, reason: String) -> void:
	if target == _selected:
		_append(_row(kind, &"", target, reason))


func _collect(source: NodeDef) -> void:
	var def := source.definition
	var masked: Array[StringName] = source.blocked_globals.duplicate()
	var fallback_rules: Dictionary = {}
	for resource: Resource in source.rules:
		var rule := resource as Rule
		if rule == null:
			continue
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
	if def != null and not def.loop and source.node_id != _death_node:
		var target := source.natural_end_target(_default_node)
		var grounded := source.natural_end_target(_default_node, true)
		var last := def.frame_count - 1
		if grounded == target:
			_end_row(source, target, UI.t("End after frame %d", "第 %d 帧结束") % last)
		else:
			_end_row(source, target, UI.t("End airborne after frame %d", "第 %d 帧结束时仍在空中") % last)
			_end_row(source, grounded, UI.t("End grounded after frame %d", "第 %d 帧结束时已接地") % last)
	if not source.landing_target.is_empty() and (source.node_id == _selected or source.landing_target == _selected):
		_append(_row("landing", source.node_id, source.landing_target, UI.t("Ground contact from air", "空中接触地面时")))
	if source.node_id == _selected and def != null:
		for resource: Resource in def.tracks:
			var track := resource as Track
			if track != null and track.kind == &"event" and track.extension != null:
				var event := UI.t("F%d · %s runtime route", "第 %d 帧 · 事件 %s 运行时申请去向")
				_append(_row("script", source.node_id, &"", event % [track.start_frame, track.track_id]))


func _end_row(source: NodeDef, target: StringName, reason: String) -> void:
	if target.is_empty() or (source.node_id != _selected and target != _selected):
		return
	var row := _row("end", source.node_id, target, reason)
	if target != _default_node:
		_append(row)
	elif source.node_id == _selected:
		_rows.outgoing.append(row)


func _input_row(source: NodeDef, rule: Rule, inherited: bool, fallbacks: PackedStringArray = []) -> void:
	if source.node_id != _selected and rule.target != _selected:
		return
	var pieces := PackedStringArray()
	var action := str(rule.intent)
	if not rule.chord_intent.is_empty():
		action += " + " + str(rule.chord_intent)
	pieces.append((UI.t("↑ %s", "松开 %s") if rule.on_release else action) % [] if not rule.on_release else (UI.t("↑ %s", "松开 %s") % action))
	if rule.footing == 1:
		pieces.append(UI.t("grounded", "在地面"))
	elif rule.footing == 2:
		pieces.append(UI.t("airborne", "在空中"))
	var window := source.definition.find_window(rule.window_id) if source.definition != null else null
	if window != null:
		pieces.append("[%d, %d)" % [window.start_frame, window.end_frame])
	elif not rule.window_id.is_empty():
		pieces.append(UI.t("missing %s", "缺失 %s") % rule.window_id)
	if not rule.required_hit.is_empty():
		pieces.append(UI.t("hit %s", "命中 %s") % rule.required_hit)
	if not rule.required_direction.is_empty():
		var bearing := UI.t("decision", "裁决") if rule.direction_at_decision else UI.t("input", "输入")
		pieces.append("%s (%s)" % [rule.required_direction, bearing])
	if rule.cost > 0:
		pieces.append(UI.t("cost %d", "精力 %d") % rule.cost)
	if rule.cooldown_steps > 0:
		pieces.append(UI.t("CD %d", "冷却 %d") % rule.cooldown_steps)
	if rule.pair_with_entry:
		pieces.append(UI.t("paired", "匹配进入按下"))
	if not rule.chord_intent.is_empty():
		pieces.append("≤%d" % rule.chord_steps)
	if rule.wait_steps > 0:
		pieces.append(UI.t("wait %d", "等 %d 步") % rule.wait_steps)
	if rule.variable_conditions != null:
		pieces.append(VariableForm.summary(_graph, rule.variable_conditions))
	var destination := _graph.node_for(rule.target)
	if destination != null and destination.entry_conditions != null:
		pieces.append(UI.t("Entry · ", "主动进入 · ") + VariableForm.summary(_graph, destination.entry_conditions))
	for entry: Resource in rule.extensions:
		var ext := entry as Extension
		if ext != null:
			var parameters := "" if ext.parameters.is_empty() else " " + JSON.stringify(ext.parameters)
			pieces.append(str(ext.type_id) + parameters)
	if not fallbacks.is_empty():
		pieces.append(UI.t("fallback: %s", "回退：%s") % ", ".join(fallbacks))
	if not rule.overrides_global.is_empty():
		var mode := UI.t("replaces %s", "替换 %s") if rule.replace_global else UI.t("over %s", "优先于 %s")
		pieces.append(mode % rule.overrides_global)
	var row := _row("input", source.node_id, rule.target, " · ".join(pieces))
	row.rule = rule.rule_id
	row.window = rule.window_id
	row.window_valid = window != null
	row.is_global = inherited
	row.details = UI.t("Priority %d · Order %d", "优先级 %d · 次序 %d") % [rule.priority, rule.order]
	_append(row)


func _render() -> void:
	for old: Node in _list.get_children():
		_list.remove_child(old)
		old.queue_free()
	var node := _graph.node_for(_selected) if _graph != null else null
	if node == null:
		_list.add_child(_muted_label(UI.t("Select a node to inspect its routes.", "选择一个节点查看来源与去向。"), true))
		return

	# Compact node title bar with subtle role badge & route counts
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	_list.add_child(header)

	if has_theme_icon("Animation", "EditorIcons"):
		var ic := TextureRect.new()
		ic.texture = get_theme_icon("Animation", "EditorIcons")
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var sz := maxi(14, get_theme_default_font_size())
		ic.custom_minimum_size = Vector2(sz, sz)
		ic.size_flags_vertical = SIZE_SHRINK_CENTER
		header.add_child(ic)

	var title := Label.new()
	title.name = "SelectedNodeTitle"
	title.text = _node_name(_selected)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if has_theme_font("bold", "EditorFonts"):
		title.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
	header.add_child(title)

	if _selected == _default_node and not _default_node.is_empty():
		header.add_child(_chip(UI.t("Default", "默认"), KIND_COLORS["entry"]))
	elif _selected == _hurt_node and not _hurt_node.is_empty():
		header.add_child(_chip(UI.t("Hurt", "受击"), KIND_COLORS["hurt"]))
	elif _selected == _death_node and not _death_node.is_empty():
		header.add_child(_chip(UI.t("Death", "死亡"), KIND_COLORS["death"]))

	var counts := _muted_label("%d↙ · %d↗" % [_rows.incoming.size(), _rows.outgoing.size()])
	counts.tooltip_text = UI.t("%d incoming · %d outgoing", "%d 条来源 · %d 条去向") % [_rows.incoming.size(), _rows.outgoing.size()]
	header.add_child(counts)

	_section("incoming", UI.t("From", "来源"))
	_section("outgoing", UI.t("To", "去向"))


func _section(direction: String, caption: String) -> void:
	var entries: Array = _rows[direction]
	var collapsed := bool(_collapsed.get(direction, false))

	var header := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = _editor_color("dark_color_1", Color("#252525"))
	st.content_margin_left = 4
	st.content_margin_right = 6
	st.content_margin_top = 1
	st.content_margin_bottom = 1
	st.set_corner_radius_all(2)
	header.add_theme_stylebox_override("panel", st)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 4)
	header.add_child(hbox)

	var toggle := Button.new()
	toggle.name = "ToggleRel_" + direction
	toggle.flat = true
	toggle.theme_type_variation = &"FlatButton"
	toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	toggle.text = "%s (%d)" % [caption, entries.size()]
	toggle.size_flags_horizontal = SIZE_EXPAND_FILL
	toggle.focus_mode = Control.FOCUS_NONE
	if has_theme_font("bold", "EditorFonts"):
		toggle.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
	var arrow_name := "GuiTreeArrowRight" if collapsed else "GuiTreeArrowDown"
	if has_theme_icon(arrow_name, "EditorIcons"):
		toggle.icon = get_theme_icon(arrow_name, "EditorIcons")
	hbox.add_child(toggle)
	_list.add_child(header)

	var body := VBoxContainer.new()
	body.visible = not collapsed
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 4)
	_list.add_child(body)

	toggle.pressed.connect(func() -> void:
		var next := not bool(_collapsed.get(direction, false))
		_collapsed[direction] = next
		body.visible = not next
		var next_arrow := "GuiTreeArrowRight" if next else "GuiTreeArrowDown"
		if has_theme_icon(next_arrow, "EditorIcons"):
			toggle.icon = get_theme_icon(next_arrow, "EditorIcons"))

	if entries.is_empty():
		body.add_child(_muted_label(UI.t("No incoming routes", "无声明来源") if direction == "incoming" else UI.t("No outgoing routes", "无声明去向")))
		return
	for row: Dictionary in entries:
		_show_row(body, row, direction)


func _show_row(parent: VBoxContainer, row: Dictionary, direction: String) -> void:
	var accent_key := "global" if (row.kind == "input" and bool(row.is_global)) else str(row.kind)
	var stripe: Color = KIND_COLORS.get(accent_key, Color("#7c8998"))

	var card := PanelContainer.new()
	card.set_meta("relation", row.duplicate(true))
	card.set_meta("direction", direction)
	card.size_flags_horizontal = SIZE_EXPAND_FILL
	var st := StyleBoxFlat.new()
	st.bg_color = Color(1, 1, 1, 0.03)
	st.border_color = stripe
	st.border_width_left = 2
	st.content_margin_left = 7
	st.content_margin_right = 6
	st.content_margin_top = 4
	st.content_margin_bottom = 4
	st.set_corner_radius_all(2)
	card.add_theme_stylebox_override("panel", st)
	parent.add_child(card)

	var block := VBoxContainer.new()
	block.size_flags_horizontal = SIZE_EXPAND_FILL
	block.add_theme_constant_override("separation", 2)
	card.add_child(block)

	# Row 1: Kind chip + target/source NodeLink + compact RuleLink / WindowLink action pills
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 5)
	block.add_child(top)

	top.add_child(_chip(_kind_name(row), stripe))

	var other := StringName(row.source if direction == "incoming" else row.target)
	if not other.is_empty():
		var link := _pill_button(
			_node_name(other),
			"NodeLink",
			_editor_color("accent_color", Color("#6ea8dc")),
			Color.TRANSPARENT,
			"Back" if direction == "incoming" else "Forward"
		)
		link.size_flags_horizontal = SIZE_EXPAND_FILL
		link.alignment = HORIZONTAL_ALIGNMENT_LEFT
		link.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		link.disabled = _graph.node_for(other) == null
		link.tooltip_text = UI.t("Jump to node %s", "跳转到节点 %s") % other
		link.pressed.connect(func() -> void: navigate.emit(other, &"", false))
		top.add_child(link)
	else:
		var spacer := Control.new()
		spacer.size_flags_horizontal = SIZE_EXPAND_FILL
		top.add_child(spacer)

	if row.kind == "input":
		var rule_btn := _pill_button(
			"",
			"RuleLink",
			_muted_color(0.86),
			Color(1, 1, 1, 0.06),
			"Edit"
		)
		rule_btn.tooltip_text = "%s\n%s" % [UI.t("Edit rule %s", "编辑规则 %s") % row.rule, row.details]
		rule_btn.pressed.connect(func() -> void: navigate.emit(row.source, row.rule, row.is_global))
		top.add_child(rule_btn)

		if not str(row.window).is_empty():
			var valid: bool = bool(row.window_valid)
			var win_fg := Color("#8ed1ca") if valid else _editor_color("error_color", Color("#d96b6b"))
			var win_bg := Color("#4a999224") if valid else Color("#d96b6b28")
			var win_btn := _pill_button(
				"",
				"WindowLink",
				win_fg,
				win_bg,
				"Window" if valid else "StatusError"
			)
			win_btn.disabled = not valid
			win_btn.tooltip_text = UI.t("Locate window %s in Combat Timeline", "在战斗时间轴中定位窗口 %s") % row.window if valid else UI.t("Missing window %s", "缺失窗口 %s") % row.window
			win_btn.pressed.connect(func() -> void: locate_window.emit(row.source, row.window))
			top.add_child(win_btn)

	# Row 2: Compact muted trigger summary
	var trigger := Label.new()
	trigger.name = "TriggerLabel"
	trigger.text = str(row.condition)
	trigger.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	trigger.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	trigger.add_theme_color_override("font_color", _muted_color(0.74))
	trigger.tooltip_text = str(row.details) if not str(row.details).is_empty() else str(row.condition)
	block.add_child(trigger)


func _chip(caption: String, tint: Color) -> PanelContainer:
	var pill := PanelContainer.new()
	pill.size_flags_vertical = SIZE_SHRINK_CENTER
	var st := StyleBoxFlat.new()
	st.bg_color = Color(tint.r, tint.g, tint.b, 0.16)
	st.content_margin_left = 5
	st.content_margin_right = 5
	st.content_margin_top = 0
	st.content_margin_bottom = 0
	st.set_corner_radius_all(3)
	pill.add_theme_stylebox_override("panel", st)
	var lbl := Label.new()
	lbl.text = caption
	lbl.add_theme_color_override("font_color", tint.lightened(0.28))
	pill.add_child(lbl)
	return pill


func _pill_button(caption: String, control_name: String, fg: Color, bg: Color, icon_name: String = "") -> Button:
	var b := Button.new()
	b.name = control_name
	b.text = caption
	b.flat = bg == Color.TRANSPARENT
	if b.flat:
		b.theme_type_variation = &"FlatButton"
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.size_flags_vertical = SIZE_SHRINK_CENTER
	b.add_theme_color_override("font_color", fg)
	b.add_theme_color_override("font_hover_color", fg.lightened(0.16))
	b.add_theme_color_override("icon_normal_color", fg)
	b.add_theme_color_override("icon_hover_color", fg.lightened(0.16))
	if not icon_name.is_empty() and has_theme_icon(icon_name, "EditorIcons"):
		b.icon = get_theme_icon(icon_name, "EditorIcons")
	if bg != Color.TRANSPARENT:
		var st := StyleBoxFlat.new()
		st.bg_color = bg
		st.content_margin_left = 5
		st.content_margin_right = 5
		st.content_margin_top = 1
		st.content_margin_bottom = 1
		st.set_corner_radius_all(3)
		b.add_theme_stylebox_override("normal", st)
		var st_hov := st.duplicate() as StyleBoxFlat
		st_hov.bg_color = Color(bg.r, bg.g, bg.b, minf(0.42, bg.a + 0.12))
		b.add_theme_stylebox_override("hover", st_hov)
		b.add_theme_stylebox_override("pressed", st_hov)
	return b


func _muted_label(caption: String, wrap: bool = false) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_color_override("font_color", _muted_color())
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


func _node_name(id: StringName) -> String:
	var node := _graph.node_for(id)
	return UI.node_label(node, _default_node) if node != null else str(id)


func _kind_name(row: Dictionary) -> String:
	match row.kind:
		"input": return UI.t("Global", "全局") if row.is_global else UI.t("Input", "输入")
		"end": return UI.t("End", "结束")
		"landing": return UI.t("Land", "触地")
		"entry": return UI.t("Default", "默认")
		"hurt": return UI.t("Hurt", "受击")
		"death": return UI.t("Death", "死亡")
		"script": return UI.t("Script", "脚本")
	return ""

@tool
extends VBoxContainer
## Collapsible native-Godot property inspector for Combo Graph nodes and transition rules.

const I18n = preload("timeline_i18n.gd")
const Rule = preload("../behavior_transition.gd")
const NodeDef = preload("../behavior_node.gd")
const Def = preload("../behavior_def.gd")
const Extension = preload("../extension_ref.gd")
const Variables = preload("graph_variable_form.gd")
const Graph = preload("../behavior_graph.gd")

signal applied
signal timeline_requested
signal definition_requested
signal fold_state_changed
signal variables_requested

var fields: Dictionary = {}
var active: Resource
var form_error := ""

var _collapsed: Dictionary = {}
var _section_defs: Array[Dictionary] = []
var _target: VBoxContainer
var _variable_forms: Array[Variables] = []


static func t(en: String, zh: String) -> String:
	return zh if I18n.is_zh() else en


static func button(parent: Control, title: String, action: Callable, key: String = "") -> Button:
	var value := Button.new()
	value.text = title
	if not key.is_empty():
		value.name = key
	value.pressed.connect(action)
	parent.add_child(value)
	return value


static func icon_button(parent: Control, icon_name: String, fallback: String, tip: String,
		action: Callable, key: String = "", no_focus: bool = true) -> Button:
	var b := Button.new()
	if not key.is_empty():
		b.name = key
	b.flat = true
	b.theme_type_variation = &"FlatButton"
	b.tooltip_text = tip
	if no_focus:
		b.focus_mode = Control.FOCUS_NONE
	if parent.has_theme_icon(icon_name, "EditorIcons"):
		b.icon = parent.get_theme_icon(icon_name, "EditorIcons")
	else:
		b.text = fallback
	b.pressed.connect(action)
	parent.add_child(b)
	return b


static func node_label(node: NodeDef, default_node: StringName) -> String:
	if not node.display_name.is_empty():
		return "%s · %s" % [node.display_name, node.node_id] if node.display_name != str(node.node_id) else node.display_name
	return "Default" if node.node_id == default_node else str(node.node_id)


func _ready() -> void:
	add_theme_constant_override("separation", 4)


func _editor_color(name_key: String, fallback: Color) -> Color:
	if has_theme_color(name_key, "Editor"):
		return get_theme_color(name_key, "Editor")
	return fallback


func _muted_color() -> Color:
	var c := _editor_color("font_color", Color("#e0e0e0"))
	return Color(c.r, c.g, c.b, 0.68)


func _label(caption: String, muted: bool = false, wrap: bool = false) -> Label:
	var lbl := Label.new()
	lbl.text = caption
	if wrap:
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if muted:
		lbl.add_theme_color_override("font_color", _muted_color())
	return lbl


func _is_collapsed(sec_id: String, default_collapsed: bool = false) -> bool:
	return bool(_collapsed.get(sec_id, default_collapsed))


func any_collapsed() -> bool:
	for entry: Dictionary in _section_defs:
		if _is_collapsed(str(entry.id), bool(entry.default_collapsed)):
			return true
	return false


func toggle_fold_all() -> void:
	var expand_mode := any_collapsed()
	for entry: Dictionary in _section_defs:
		var sid := str(entry.id)
		var next_collapsed := false if expand_mode else bool(entry.default_collapsed)
		_set_section_collapsed(entry, next_collapsed)
	fold_state_changed.emit()


func _set_section_collapsed(entry: Dictionary, collapsed: bool) -> void:
	var sid := str(entry.id)
	_collapsed[sid] = collapsed
	var body_wrap: Control = entry.body_wrap
	var toggle: Button = entry.toggle
	var sum_lbl: Label = entry.sum_lbl
	if is_instance_valid(body_wrap):
		body_wrap.visible = not collapsed
	if is_instance_valid(toggle):
		var arrow_name := "GuiTreeArrowRight" if collapsed else "GuiTreeArrowDown"
		if has_theme_icon(arrow_name, "EditorIcons"):
			toggle.icon = get_theme_icon(arrow_name, "EditorIcons")
	if is_instance_valid(sum_lbl):
		sum_lbl.visible = collapsed and not sum_lbl.text.is_empty()


func _begin_section(sec_id: String, title: String, default_collapsed: bool = false, summary: String = "") -> void:
	var collapsed := _is_collapsed(sec_id, default_collapsed)

	var header := PanelContainer.new()
	header.name = "Section_" + sec_id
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
	toggle.name = "Toggle_" + sec_id
	toggle.flat = true
	toggle.theme_type_variation = &"FlatButton"
	toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	toggle.text = title
	toggle.size_flags_horizontal = SIZE_EXPAND_FILL
	toggle.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	toggle.focus_mode = Control.FOCUS_NONE
	if has_theme_font("bold", "EditorFonts"):
		toggle.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
	var arrow_name := "GuiTreeArrowRight" if collapsed else "GuiTreeArrowDown"
	if has_theme_icon(arrow_name, "EditorIcons"):
		toggle.icon = get_theme_icon(arrow_name, "EditorIcons")
	hbox.add_child(toggle)

	var sum_lbl := _label(summary, true)
	sum_lbl.visible = collapsed and not summary.is_empty()
	hbox.add_child(sum_lbl)

	add_child(header)

	var body_wrap := PanelContainer.new()
	body_wrap.name = "Body_" + sec_id
	body_wrap.visible = not collapsed
	var body_st := StyleBoxFlat.new()
	body_st.bg_color = Color.TRANSPARENT
	body_st.border_color = Color(1, 1, 1, 0.08)
	body_st.border_width_left = 1
	body_st.content_margin_left = 10
	body_st.content_margin_right = 2
	body_st.content_margin_top = 2
	body_st.content_margin_bottom = 4
	body_wrap.add_theme_stylebox_override("panel", body_st)
	add_child(body_wrap)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 4)
	body_wrap.add_child(body)
	_target = body

	var entry := {
		"id": sec_id,
		"default_collapsed": default_collapsed,
		"body_wrap": body_wrap,
		"toggle": toggle,
		"sum_lbl": sum_lbl,
	}
	_section_defs.append(entry)
	toggle.pressed.connect(func() -> void:
		_set_section_collapsed(entry, not _is_collapsed(sec_id, default_collapsed))
		fold_state_changed.emit())


func _row(caption: String, control: Control) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_target.add_child(row)
	var lbl := _label(caption, true)
	lbl.size_flags_horizontal = SIZE_EXPAND_FILL
	lbl.size_flags_stretch_ratio = 0.65
	lbl.size_flags_vertical = SIZE_SHRINK_CENTER
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(lbl)
	control.custom_minimum_size.x = 92
	control.size_flags_horizontal = SIZE_EXPAND_FILL
	control.size_flags_stretch_ratio = 1.0
	row.add_child(control)


func _spin_control(key: String, initial: int, min_v: int, max_v: int, suffix: String = "") -> SpinBox:
	var num := SpinBox.new()
	num.name = key
	num.min_value = min_v
	num.max_value = max_v
	num.rounded = true
	if not suffix.is_empty():
		num.suffix = suffix
	num.value = initial
	num.custom_minimum_size.x = 64
	num.size_flags_horizontal = SIZE_EXPAND_FILL
	fields[key] = num
	return num


func _pair_ints(t1: String, k1: String, v1: int, min1: int, t2: String, k2: String, v2: int, min2: int, suffix: String = "") -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_target.add_child(row)
	for spec: Array in [[t1, k1, v1, min1], [t2, k2, v2, min2]]:
		var lbl := _label(str(spec[0]), true)
		lbl.size_flags_vertical = SIZE_SHRINK_CENTER
		row.add_child(lbl)
		row.add_child(_spin_control(str(spec[1]), int(spec[2]), int(spec[3]), 100000, suffix))


func _line_field(caption: String, key: String, initial: String, placeholder: String = "") -> void:
	var entry := LineEdit.new()
	entry.name = key
	entry.text = initial
	if not placeholder.is_empty():
		entry.placeholder_text = placeholder
	fields[key] = entry
	_row(caption, entry)


func _bool_field(caption: String, key: String, initial: bool) -> void:
	var toggle := CheckButton.new()
	toggle.name = key
	toggle.button_pressed = initial
	toggle.size_flags_horizontal = SIZE_SHRINK_BEGIN
	fields[key] = toggle
	var wrap := HBoxContainer.new()
	wrap.add_child(toggle)
	_row(caption, wrap)


func _option_field(caption: String, key: String, items: Array, selected_meta: Variant) -> void:
	var choices := OptionButton.new()
	choices.name = key
	choices.fit_to_longest_item = false
	choices.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	var match_idx := 0
	for item: Array in items:
		choices.add_item(str(item[0]))
		var idx := choices.item_count - 1
		choices.set_item_metadata(idx, item[1])
		if str(item[1]) == str(selected_meta):
			match_idx = idx
	if choices.item_count > 0:
		choices.select(match_idx)
	fields[key] = choices
	_row(caption, choices)


func _node_ref_items(node_labels: Dictionary, current_id: String, empty_label: String) -> Array:
	var ids: Array[String] = [""]
	for k: Variant in node_labels.keys():
		ids.append(str(k))
	if not ids.has(current_id):
		ids.append(current_id)
	var items: Array = []
	for id: String in ids:
		var caption := empty_label if id.is_empty() else str(node_labels.get(id, id))
		items.append([caption, id])
	return items


func _track_ref_field(caption: String, key: String, current_id: String, source: NodeDef, kind: String) -> void:
	if source != null and source.definition != null:
		var ids: Array[String] = [""]
		for track: Resource in source.definition.tracks:
			if str(track.kind) == kind:
				ids.append(str(track.track_id))
		if not ids.has(current_id):
			ids.append(current_id)
		var items: Array = []
		for id: String in ids:
			items.append(["—" if id.is_empty() else id, id])
		_option_field(caption, key, items, current_id)
	else:
		_line_field(caption, key, current_id, t("Shared track ID", "共享轨道标识"))


func present(resource: Resource, node_labels: Dictionary, source: NodeDef, graph: Graph = null) -> void:
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	active = resource
	fields.clear()
	_section_defs.clear()
	_variable_forms.clear()
	_target = self
	if resource == null:
		add_child(_label(t("Select a node or rule to edit its properties.", "选择一个节点或规则以编辑属性。"), true, true))
		fold_state_changed.emit()
		return

	if resource is Rule:
		_present_rule(resource as Rule, node_labels, source)
	elif resource is NodeDef:
		_present_node(resource as NodeDef, node_labels)
	if graph != null:
		var for_node := resource is NodeDef
		var clauses := "entry_conditions" if for_node else "variable_conditions"
		var changes := "variable_events" if for_node else "variable_operations"
		var condition_summary := Variables.summary(graph, resource.get(clauses))
		var count: int = resource.get(changes).size()
		_variable_section(graph, resource, clauses,
				t("Active entry conditions", "主动进入条件") if for_node else t("Variable conditions", "变量条件"),
				condition_summary)
		_variable_section(graph, resource, changes,
				t("Variable events", "事件与变量修改") if for_node else t("On winning transition", "转移成功时修改"),
				str(count) if count > 0 else "")
	fold_state_changed.emit()


func _variable_section(graph: Graph, resource: Resource, property: String, title: String, summary: String) -> void:
	_begin_section(property, title, summary.is_empty(), summary.left(18) + ("…" if summary.length() > 18 else ""))
	var form := Variables.new()
	_target.add_child(form)
	_variable_forms.append(form)
	form.definitions_requested.connect(variables_requested.emit)
	form.present(graph, resource, property)


func reveal_variable_section(property: String) -> void:
	for entry: Dictionary in _section_defs:
		if entry.id == property:
			_set_section_collapsed(entry, false)
			fold_state_changed.emit()
			_scroll_to.call_deferred(entry.toggle.get_instance_id())
			return


func _scroll_to(header_id: int) -> void:
	if not is_inside_tree() or not is_instance_id_valid(header_id): return
	var header := instance_from_id(header_id) as Button
	var scroll := get_parent().get_parent() as ScrollContainer
	if scroll != null and scroll.is_ancestor_of(header):
		scroll.ensure_control_visible(header)


func _present_node(node: NodeDef, node_labels: Dictionary) -> void:
	var def_name := node.definition.resource_path.get_file().get_basename() if node.definition != null else t("None", "未绑定")
	_begin_section("node_basic", t("Node Identity", "节点基础"), false, "%s · %s" % [node.node_id, def_name])
	_line_field(t("Stable ID", "稳定标识"), "node_id", str(node.node_id))
	_line_field(t("Display Name", "显示名"), "display_name", node.display_name, t("Optional label (uses ID)", "可选显示名（留空用标识）"))

	var def_btn := Button.new()
	def_btn.name = "definition"
	def_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	def_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if node.definition != null:
		def_btn.text = node.definition.resource_path.get_file()
		def_btn.tooltip_text = node.definition.resource_path + "\n" + t("Click to replace behavior resource", "点击更换行为资源")
	else:
		def_btn.text = t("Choose…", "选择…")
		def_btn.tooltip_text = t("Assign a behavior resource", "绑定行为资源")
	if has_theme_icon("Animation", "EditorIcons"):
		def_btn.icon = get_theme_icon("Animation", "EditorIcons")
	def_btn.pressed.connect(func() -> void: definition_requested.emit())
	fields["definition"] = def_btn
	_row(t("Behavior", "行为资源"), def_btn)

	var end_desc := str(node_labels.get(str(node.end_target), node.end_target)) if not node.end_target.is_empty() else t("Default", "默认")
	var block_cnt := node.blocked_globals.size()
	var fall_sum := end_desc if block_cnt == 0 else ("%s · %d %s" % [end_desc, block_cnt, t("blocked", "屏蔽")])
	_begin_section("node_fallback", t("Fallback & Globals", "自然去向与全局屏蔽"), false, fall_sum)
	_option_field(t("Natural End", "自然结束"), "end_target", _node_ref_items(node_labels, str(node.end_target), t("Use character default", "跟随角色默认节点")), str(node.end_target))
	_option_field(t("Landing", "触地去向"), "landing_target", _node_ref_items(node_labels, str(node.landing_target), t("Continue this action", "继续当前招式")), str(node.landing_target))
	_option_field(t("End on ground", "在地面结束时"), "grounded_end_target", _node_ref_items(node_labels, str(node.grounded_end_target), t("Use natural end", "沿用自然结束去向")), str(node.grounded_end_target))
	_line_field(t("Blocked Globals", "屏蔽全局"), "blocked_globals", ", ".join(node.blocked_globals), t("Comma-separated IDs", "逗号分隔全局规则标识"))


func _present_rule(rule: Rule, node_labels: Dictionary, source: NodeDef) -> void:
	# 1. Core Route (expanded by default)
	var core_sum := "%s → %s" % [rule.intent, rule.target]
	_begin_section("rule_core", t("Core Route", "核心路由"), false, core_sum)
	_line_field(t("Rule ID", "规则标识"), "rule_id", str(rule.rule_id))
	_option_field(t("Target", "目标节点"), "target", _node_ref_items(node_labels, str(rule.target), "—"), str(rule.target))
	_track_ref_field(t("Window", "触发窗口"), "window_id", str(rule.window_id), source, "window")
	_line_field(t("Intent", "操作意图"), "intent", str(rule.intent), t("e.g. attack, dodge", "例如 attack、dodge"))
	_track_ref_field(t("Hit Confirm", "需命中段"), "required_hit", str(rule.required_hit), source, "attack")

	_begin_section("hit_target", t("Target selection","命中对象"),rule.target_scope==0,
			t("Any hit","任一命中") if rule.target_scope==0 else t("Action target","行动对象"))
	_option_field(t("Scope","命中范围"),"target_scope",[[t("Any hit","任一命中"),0],[t("Action target","行动对象"),1]],rule.target_scope)
	_bool_field(t("Survivors only","仅存活者"),"target_alive",rule.target_alive)
	_bool_field(t("Airborne","需浮空"),"target_airborne",rule.target_airborne)
	_bool_field(t("Allow fallback","软锁允许回退"),"target_fallback",rule.target_fallback)
	_bool_field(t("Clear path","需无遮挡"),"target_clear_path",rule.target_clear_path)
	for key: String in ["target_distance","target_height"]:
		var limit := SpinBox.new()
		limit.name=key
		limit.min_value=0.0
		limit.allow_greater=true
		limit.step=0.01
		limit.suffix="m"
		limit.value=rule.get(key)
		fields[key]=limit
		_row(t("Range","水平距离") if key=="target_distance" else t("Height","绝对高差"),limit)
	_target.add_child(_label(t("0 means unrestricted. Action targets must survive.","0 表示不限。行动对象必须存活。"),true,true))
	var scope := fields.target_scope as OptionButton
	var sync := func(index: int) -> void:
		var action := index==1
		for key: String in ["target_fallback","target_airborne","target_clear_path"]:
			fields[key].disabled=not action
		for key: String in ["target_distance","target_height"]:
			fields[key].editable=action
		fields.target_alive.disabled=action
		fields.target_alive.button_pressed=true if action else rule.target_alive
	scope.item_selected.connect(sync)
	sync.call(rule.target_scope)

	# 2. Priority & Cost (expanded by default, compact pairs)
	var pc_parts := PackedStringArray(["P%d" % rule.priority])
	if rule.cost > 0:
		pc_parts.append("-%d" % rule.cost)
	if rule.cooldown_steps > 0:
		pc_parts.append("CD %d" % rule.cooldown_steps)
	_begin_section("rule_cost", t("Priority & Cost", "优先级与消耗"), false, " · ".join(pc_parts))
	_pair_ints(t("Priority", "优先级"), "priority", rule.priority, -100000, t("Order", "次序"), "order", rule.order, -100000)
	_pair_ints(t("Cost", "精力"), "cost", rule.cost, 0, t("Cooldown", "冷却"), "cooldown_steps", rule.cooldown_steps, 0, t("st", "步"))

	# 3. Input & Footing (collapsed by default with live summary)
	var in_parts := PackedStringArray()
	if rule.on_release:
		in_parts.append(t("Release", "松开"))
	if rule.pair_with_entry:
		in_parts.append(t("Paired", "配对"))
	if not rule.required_direction.is_empty():
		in_parts.append(str(rule.required_direction))
	if rule.footing == 1:
		in_parts.append(t("Grounded", "地面"))
	elif rule.footing == 2:
		in_parts.append(t("Airborne", "空中"))
	var in_sum := " · ".join(in_parts) if not in_parts.is_empty() else t("Default", "默认")
	_begin_section("input_footing", t("Input & Footing", "输入与站位条件"), true, in_sum)
	_bool_field(t("Consume Batch", "消费同批输入"), "consume_same_batch", rule.consume_same_batch)
	_bool_field(t("On Release", "松开触发"), "on_release", rule.on_release)
	_bool_field(t("Pair w/ Entry", "匹配进入按下"), "pair_with_entry", rule.pair_with_entry)
	var dir_items := [
		[t("Any", "任意"), ""],
		[t("Forward", "前"), "forward"],
		[t("Back", "后"), "back"],
	]
	if not str(rule.required_direction).is_empty() and str(rule.required_direction) not in ["forward", "back"]:
		dir_items.append([str(rule.required_direction), str(rule.required_direction)])
	_option_field(t("Direction", "方向条件"), "required_direction", dir_items, str(rule.required_direction))
	_bool_field(t("Sample at Decision", "裁决时取方向"), "direction_at_decision", rule.direction_at_decision)
	_option_field(t("Footing", "地面条件"), "footing", [
		[t("Any", "任意"), 0],
		[t("Grounded", "在地面"), 1],
		[t("Airborne", "在空中"), 2],
	], rule.footing)

	# 4. Chord & Hold (collapsed by default)
	var chord_parts := PackedStringArray()
	if not rule.chord_intent.is_empty():
		chord_parts.append("+%s (≤%d)" % [rule.chord_intent, rule.chord_steps])
	if rule.wait_steps > 0:
		chord_parts.append("W%d" % rule.wait_steps)
	var chord_sum := " · ".join(chord_parts) if not chord_parts.is_empty() else t("Off", "关闭")
	_begin_section("chord", t("Chord & Wait", "组合键与等待"), true, chord_sum)
	_line_field(t("Chord Intent", "组合意图"), "chord_intent", str(rule.chord_intent), t("Optional second intent", "可选第二意图"))
	_pair_ints(t("Interval", "步差"), "chord_steps", rule.chord_steps, 0, t("Wait", "等待"), "wait_steps", rule.wait_steps, 0, t("st", "步"))

	# 5. Global Override & Extensions (auto-shown if populated, otherwise collapsed by default)
	var ext_parts := PackedStringArray()
	if not rule.overrides_global.is_empty():
		ext_parts.append((t("Replaces ", "替换 ") if rule.replace_global else t("Overrides ", "覆盖 ")) + str(rule.overrides_global))
	if not rule.extensions.is_empty():
		ext_parts.append(t("%d ext", "%d 项扩展") % rule.extensions.size())
	var ext_sum := " · ".join(ext_parts) if not ext_parts.is_empty() else t("None", "无")
	var has_override_data := not rule.overrides_global.is_empty() or not rule.extensions.is_empty()
	_begin_section("override_ext", t("Override & Extensions", "全局覆盖与扩展"), not has_override_data, ext_sum)
	_line_field(t("Overrides Global", "覆盖全局"), "overrides_global", str(rule.overrides_global), t("Global rule ID", "全局规则标识"))
	_bool_field(t("Fully Replace", "完全替换"), "replace_global", rule.replace_global)

	var refs: Array = []
	for ref: Extension in rule.extensions:
		if ref != null:
			refs.append({"type_id": str(ref.type_id), "parameters": ref.parameters})
	_target.add_child(_label(t("Extension Conditions (JSON)", "扩展条件（JSON）"), true))
	var edit := TextEdit.new()
	edit.name = "extensions"
	edit.text = JSON.stringify(refs)
	edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	edit.custom_minimum_size = Vector2(140, 68)
	edit.size_flags_horizontal = SIZE_EXPAND_FILL
	if has_theme_font("source", "EditorFonts"):
		edit.add_theme_font_override("font", get_theme_font("source", "EditorFonts"))
	fields["extensions"] = edit
	_target.add_child(edit)


func write_into(target: Resource) -> bool:
	form_error = ""
	for form: Variables in _variable_forms:
		if not form.write_into(target):
			form_error = t("Variable value must be a 64-bit integer", "变量数值必须是 64 位整数")
			return false
	for key: String in fields:
		var c: Control = fields[key]
		if c is OptionButton:
			var opt := c as OptionButton
			var meta: Variant = opt.get_item_metadata(opt.selected)
			if typeof(target.get(key)) == TYPE_INT:
				target.set(key, int(meta))
			else:
				target.set(key, StringName(str(meta)))
		elif c is SpinBox:
			if typeof(target.get(key))==TYPE_FLOAT:
				target.set(key,(c as SpinBox).value)
			else:
				target.set(key, int((c as SpinBox).value))
		elif c is BaseButton and (c is CheckButton or c is CheckBox):
			target.set(key, (c as BaseButton).button_pressed)
		elif c is TextEdit:
			var existing: Array = []
			for ref: Extension in target.extensions:
				if ref!=null: existing.append({"type_id":str(ref.type_id),"parameters":ref.parameters})
			if JSON.stringify(existing)==(c as TextEdit).text: continue
			var parsed: Variant = JSON.parse_string((c as TextEdit).text)
			if not parsed is Array:
				form_error = t("Expected a JSON array of conditions", "扩展条件需要 JSON 数组")
				return false
			var refs: Array[Resource] = []
			for row: Variant in parsed:
				if not row is Dictionary or not row.get("parameters", {}) is Dictionary or str(row.get("type_id", "")).is_empty():
					form_error = t("Each condition needs type_id and parameters", "每项需要 type_id 和 parameters")
					return false
				var ref := Extension.new()
				ref.type_id = StringName(row.type_id)
				ref.parameters = row.get("parameters", {})
				refs.append(ref)
			target.set(key, refs)
		elif c is LineEdit:
			var content := (c as LineEdit).text.strip_edges()
			if key == "blocked_globals":
				var ids: Array[StringName] = []
				for id: String in content.split(",", false):
					ids.append(StringName(id.strip_edges()))
				target.set(key, ids)
			elif typeof(target.get(key)) == TYPE_STRING_NAME:
				target.set(key, StringName(content))
			else:
				target.set(key, content)
	if target is Rule and target.target_scope==0:
		target.target_airborne=false
		target.target_distance=0.0
		target.target_height=0.0
		target.target_clear_path=false
		target.target_fallback=true
	return true

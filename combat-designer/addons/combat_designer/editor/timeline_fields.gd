@tool
extends VBoxContainer
## Forms edit the draft via one snapshot transaction per submitted field.

const Def = preload("../behavior_def.gd")
const Track = preload("../behavior_track.gd")
const Impulse = preload("../camera_impulse.gd")
const Extension = preload("../extension_ref.gd")
const Region = preload("../spatial/attack_region.gd")
const Hurt = preload("../spatial/hurt_region.gd")
const CurveEditor = preload("motion_curve_editor.gd")
const I18n = preload("timeline_i18n.gd")
const AnimationTools = preload("animation_tools.gd")

const AXIS_PREFIXES := ["X ", "Y ", "Z "]
const KIND_KEYS := {
	&"attack": "kind_attack",
	&"event": "kind_event",
	&"spawn": "kind_spawn",
	&"window": "kind_window",
	&"effect": "kind_effect",
}

var workspace: Variant
var tabs: TabBar
var tab_row: HBoxContainer
var fold_all_btn: Button
var scroll: ScrollContainer
var form: VBoxContainer
var curve_editor: CurveEditor
var _curve_preset_popup: PopupMenu
var _dir_preset_popup: PopupMenu
var _collapsed: Dictionary = {
	"anim": true,
	"hit": true,
	"camera": true,
	"sweep": true,
	"direction": true,
}
var _section_headers: Dictionary = {}
var _pending_scroll_section := ""
var _last_context_key := ""
var _target: VBoxContainer
var generation := 0
var refresh_queued := false


func _ready() -> void:
	add_theme_constant_override("separation", 2)

	tab_row = HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 2)
	add_child(tab_row)

	tabs = TabBar.new()
	tabs.tab_alignment = TabBar.ALIGNMENT_LEFT
	tabs.size_flags_horizontal = SIZE_EXPAND_FILL
	for key: String in ["tab_behavior", "tab_track", "tab_motion"]:
		tabs.add_tab(I18n.t(key))
	tabs.tab_changed.connect(func(_i: int) -> void: request_rebuild())
	tab_row.add_child(tabs)

	fold_all_btn = Button.new()
	fold_all_btn.name = "FoldAllButton"
	fold_all_btn.flat = true
	fold_all_btn.theme_type_variation = &"FlatButton"
	fold_all_btn.focus_mode = Control.FOCUS_NONE
	fold_all_btn.pressed.connect(_toggle_fold_all)
	tab_row.add_child(fold_all_btn)

	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(scroll)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 4)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_top", 2)
	margin.add_theme_constant_override("margin_bottom", 8)
	scroll.add_child(margin)

	form = VBoxContainer.new()
	form.size_flags_horizontal = SIZE_EXPAND_FILL
	form.add_theme_constant_override("separation", 4)
	margin.add_child(form)
	_target = form


func _editor_color(name_key: String, fallback: Color) -> Color:
	if has_theme_color(name_key, "Editor"):
		return get_theme_color(name_key, "Editor")
	return fallback


func _icon_btn(parent: Control, btn_name: String, icon_name: String, fallback: String, tip: String, action: Callable) -> Button:
	var b := Button.new()
	b.name = btn_name
	b.flat = true
	b.theme_type_variation = &"FlatButton"
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = tip
	if has_theme_icon(icon_name, "EditorIcons"):
		b.icon = get_theme_icon(icon_name, "EditorIcons")
	else:
		b.text = fallback
	b.pressed.connect(action)
	parent.add_child(b)
	return b


func show_panel(i: int) -> void:
	if tabs != null:
		tabs.current_tab = i


func reveal_section(sec_id: String, tab_index: int = -1) -> void:
	_collapsed[sec_id] = false
	_pending_scroll_section = sec_id
	if tab_index >= 0 and tabs != null:
		tabs.current_tab = tab_index
	request_rebuild()


func _current_tab_sections() -> Array[String]:
	if tabs == null:
		return []
	match tabs.current_tab:
		0:
			return ["basic", "rules", "anim"]
		1:
			return ["track_meta", "win_refs", "regions", "hit", "camera", "sweep"]
		2:
			return ["curve", "keypoints", "direction"]
	return []


func _any_section_collapsed() -> bool:
	for sec_id: String in _current_tab_sections():
		if _section_headers.has(sec_id) and _is_collapsed(sec_id, false):
			return true
	return false


func _sync_fold_all_btn() -> void:
	if fold_all_btn == null:
		return
	var expand_mode := _any_section_collapsed()
	var icon_name := "GuiTreeArrowDown" if expand_mode else "GuiTreeArrowRight"
	if has_theme_icon(icon_name, "EditorIcons"):
		fold_all_btn.icon = get_theme_icon(icon_name, "EditorIcons")
		fold_all_btn.text = ""
	else:
		fold_all_btn.text = "▾" if expand_mode else "▸"
	fold_all_btn.tooltip_text = I18n.t("expand_all_tip" if expand_mode else "collapse_all_tip")


func _toggle_fold_all() -> void:
	var expand_mode := _any_section_collapsed()
	var secondary := ["anim", "hit", "sweep", "direction"]
	for sec_id: String in _current_tab_sections():
		if expand_mode:
			_collapsed[sec_id] = false
		else:
			_collapsed[sec_id] = sec_id in secondary
	rebuild()


func update_cursor(frame: int) -> void:
	if is_instance_valid(curve_editor):
		curve_editor.set_cursor_frame(frame)


func request_rebuild() -> void:
	if not refresh_queued:
		refresh_queued = true
		rebuild.call_deferred()


func rebuild() -> void:
	refresh_queued = false
	if form == null:
		return
	var context_key := "%s|%d|%d" % [
		workspace.doc.path if workspace.doc != null else "",
		tabs.current_tab if tabs != null else -1,
		workspace.selection,
	]
	var saved_scroll := scroll.scroll_vertical if (scroll != null and context_key == _last_context_key) else 0
	_last_context_key = context_key

	generation += 1
	curve_editor = null
	_section_headers.clear()
	_target = form
	for node: Node in form.get_children():
		form.remove_child(node)
		node.queue_free()

	if workspace.doc == null:
		_set_tabs_visible(true)
		form.add_child(_muted_label(I18n.t("insp_empty"), true))
		_sync_fold_all_btn()
		return

	var resource: Resource = workspace.doc.draft
	if resource is Hurt:
		_set_tabs_visible(false)
		_hurt_form(resource as Hurt)
		_restore_scroll(saved_scroll)
		return

	_set_tabs_visible(true)
	var def := resource as Def
	if def == null:
		form.add_child(_muted_label(I18n.t("insp_invalid"), true))
		_sync_fold_all_btn()
		return

	match tabs.current_tab:
		0:
			_behavior(def)
		1:
			_track(def)
		2:
			_motion(def)
	_sync_fold_all_btn()
	if not _pending_scroll_section.is_empty():
		var target_sec := _pending_scroll_section
		_pending_scroll_section = ""
		_scroll_to_section.call_deferred(target_sec)
	else:
		_restore_scroll(saved_scroll)


func _scroll_to_section(sec_id: String) -> void:
	if scroll == null or not _section_headers.has(sec_id):
		return
	var header: Control = _section_headers[sec_id] as Control
	if is_instance_valid(header) and header.is_inside_tree():
		scroll.ensure_control_visible(header)


func _restore_scroll(pos: int) -> void:
	if scroll != null and pos > 0:
		scroll.set_deferred("scroll_vertical", pos)


func _set_tabs_visible(shown: bool) -> void:
	if tab_row != null:
		tab_row.visible = shown


func _is_collapsed(sec_id: String, default_collapsed: bool = false) -> bool:
	return bool(_collapsed.get(sec_id, default_collapsed))


func _begin_section(sec_id: String, title: String, default_collapsed: bool = false,
		summary: String = "", right_control: Control = null, summary_color: Color = Color.TRANSPARENT,
		header_tip: String = "") -> bool:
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
	_section_headers[sec_id] = header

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
	if not header_tip.is_empty():
		toggle.tooltip_text = header_tip
	if has_theme_font("bold", "EditorFonts"):
		toggle.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
	var arrow_name := "GuiTreeArrowRight" if collapsed else "GuiTreeArrowDown"
	if has_theme_icon(arrow_name, "EditorIcons"):
		toggle.icon = get_theme_icon(arrow_name, "EditorIcons")
	toggle.pressed.connect(func() -> void:
		_collapsed[sec_id] = not _is_collapsed(sec_id, default_collapsed)
		rebuild())
	hbox.add_child(toggle)

	if collapsed and not summary.is_empty():
		var sum_lbl := _muted_label(summary)
		if summary_color != Color.TRANSPARENT:
			sum_lbl.add_theme_color_override("font_color", summary_color)
		hbox.add_child(sum_lbl)

	if right_control != null:
		hbox.add_child(right_control)

	form.add_child(header)

	if collapsed:
		_target = form
		return false

	# Subtle indented body with a quiet 1px left guide rail (Godot Inspector hierarchy).
	var body_wrap := PanelContainer.new()
	var body_st := StyleBoxFlat.new()
	body_st.bg_color = Color.TRANSPARENT
	body_st.border_color = Color(1, 1, 1, 0.08)
	body_st.border_width_left = 1
	body_st.content_margin_left = 10
	body_st.content_margin_right = 2
	body_st.content_margin_top = 2
	body_st.content_margin_bottom = 3
	body_wrap.add_theme_stylebox_override("panel", body_st)
	form.add_child(body_wrap)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 4)
	body_wrap.add_child(body)
	_target = body
	return true


func _hurt_form(hurt: Hurt) -> void:
	if _begin_section("hurt", I18n.t("sec_hurt", [hurt.part]), false):
		_line(I18n.t("f_part"), "part", hurt, [])
		_vec(I18n.t("f_offset"), "offset", hurt, [], 0.05)
		_number(I18n.t("f_radius"), "radius", hurt, [], false, 0.05, "m")
		AnimationTools.region(self, hurt, [], workspace.last_def)
		if workspace.last_def != null:
			var ref_def: Def = workspace.last_def
			_target.add_child(_muted_label(I18n.t("hurt_ref_note", [ref_def.behavior_id, workspace.tick]), true))


func _behavior(def: Def) -> void:
	var basic_sum := "%df · %s" % [def.frame_count, I18n.t("f_loop") if def.loop else str(def.end_behavior)]
	if _begin_section("basic", I18n.t("sec_basic", [def.behavior_id]), false, basic_sum):
		_line(I18n.t("f_display_name"), "resource_name", def, [], I18n.t("ph_display_name"))
		var timing_row := HBoxContainer.new()
		timing_row.add_theme_constant_override("separation", 8)
		_target.add_child(timing_row)
		var fc_lbl := _label(I18n.t("f_frame_count"), true)
		fc_lbl.size_flags_vertical = SIZE_SHRINK_CENTER
		timing_row.add_child(fc_lbl)
		var fc_spin := _spin(float(def.frame_count), true, 1.0, "f")
		fc_spin.name = "Field_frame_count"
		fc_spin.value_changed.connect(func(v: float) -> void: _set_value([], "frame_count", int(v)))
		timing_row.add_child(fc_spin)
		var loop_lbl := _label(I18n.t("f_loop"), true)
		loop_lbl.size_flags_vertical = SIZE_SHRINK_CENTER
		timing_row.add_child(loop_lbl)
		var loop_btn := CheckButton.new()
		loop_btn.name = "Field_loop"
		loop_btn.button_pressed = def.loop
		loop_btn.toggled.connect(func(v: bool) -> void: _set_value([], "loop", v))
		timing_row.add_child(loop_btn)
		_line(I18n.t("f_end_behavior"), "end_behavior", def, [], I18n.t("ph_end_behavior"))

	# Transitions placed right after Basic so combo routes are immediately visible.
	var source_rules: Array = workspace.displayed_rules(def)
	var broken_rules := 0
	for rule: Resource in source_rules:
		if rule != null and def.find_window(StringName(rule.get("window_id"))) == null:
			broken_rules += 1
	var rule_sum := I18n.t("sum_rules_broken", [broken_rules]) if broken_rules > 0 else I18n.t("sum_rules_count", [source_rules.size()])
	var rule_sum_col := _editor_color("error_color", Color("#d96b6b")) if broken_rules > 0 else Color.TRANSPARENT
	if _begin_section("rules", I18n.t("sec_rules", [source_rules.size()]), false, rule_sum, null, rule_sum_col, I18n.t("sec_rules_tip")):
		if source_rules.is_empty():
			_target.add_child(_muted_label(I18n.t("no_rules")))
		else:
			var intent_w := _measure_intent_column(source_rules)
			for rule: Resource in source_rules:
				if rule == null:
					continue
				_target.add_child(_rule_item(def, rule, true, intent_w))

	# Animation & Sampling collapsed by default with live summary.
	var clip_str := str(def.animation_clip) if not def.animation_clip.is_empty() else (str(def.pose_profile) if not def.pose_profile.is_empty() else I18n.t("sum_anim_default"))
	var end_str := I18n.t("sum_anim_end") if def.animation_end < 0.0 else ("%.2fs" % def.animation_end)
	var anim_sum := "%s · %.1f–%s" % [clip_str, def.animation_start, end_str]
	if _begin_section("anim", I18n.t("sec_anim"), true, anim_sum):
		_line(I18n.t("f_anim_clip"), "animation_clip", def, [], I18n.t("ph_anim_clip"))
		_line(I18n.t("f_pose_profile"), "pose_profile", def, [], I18n.t("ph_pose_profile"))
		_number_pair(I18n.t("f_anim_start"), "animation_start", I18n.t("f_anim_end"), "animation_end", def, [], false, 0.02, "s")
		var opt := OptionButton.new()
		for key: String in ["samp_auto", "samp_align", "samp_interval"]:
			opt.add_item(I18n.t(key))
		opt.select(clampi(def.animation_sampling, 0, 2))
		opt.item_selected.connect(func(i: int) -> void: _set_value([], "animation_sampling", i))
		_row(I18n.t("f_sampling"), opt)


func _label(value: String, muted: bool = false, wrap: bool = false) -> Label:
	var item := Label.new()
	item.text = value
	if wrap:
		item.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if muted:
		var base := _editor_color("font_color", Color("#e0e0e0"))
		item.add_theme_color_override("font_color", Color(base.r, base.g, base.b, 0.72))
	return item


func _muted_label(value: String, wrap: bool = false) -> Label:
	return _label(value, true, wrap)


func _label_font_metrics() -> Dictionary:
	var font := get_theme_font("font", "Label") if has_theme_font("font", "Label") else get_theme_default_font()
	var fs := get_theme_font_size("font_size", "Label") if has_theme_font_size("font_size", "Label") else maxi(12, get_theme_default_font_size())
	var line_h := font.get_height(fs)
	return {"font": font, "fs": fs, "line_h": line_h}


func _measure_intent_column(rules: Array) -> float:
	var m := _label_font_metrics()
	var font: Font = m.font
	var fs: int = m.fs
	var widest := 0.0
	for rule: Resource in rules:
		if rule == null:
			continue
		var txt := str(rule.get("intent"))
		widest = maxf(widest, font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	return clampf(ceilf(widest) + 18.0, 56.0, 160.0)


func _badge_pill(text: String, bg: Color, fg: Color, icon_name: String = "", icon_tint: Color = Color.WHITE,
		min_w: float = 0.0, center_text: bool = false) -> PanelContainer:
	var m := _label_font_metrics()
	var fs: int = m.fs
	var line_h: float = m.line_h
	var pill := PanelContainer.new()
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.size_flags_vertical = SIZE_SHRINK_CENTER
	pill.custom_minimum_size = Vector2(min_w, ceilf(line_h) + 2.0)
	var st := StyleBoxFlat.new()
	st.bg_color = bg
	st.content_margin_left = 6
	st.content_margin_right = 6
	st.content_margin_top = 0
	st.content_margin_bottom = 0
	st.set_corner_radius_all(3)
	pill.add_theme_stylebox_override("panel", st)

	var hbox := HBoxContainer.new()
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER if center_text or text.is_empty() else BoxContainer.ALIGNMENT_BEGIN
	hbox.add_theme_constant_override("separation", 4)
	pill.add_child(hbox)

	if not icon_name.is_empty() and has_theme_icon(icon_name, "EditorIcons"):
		var ic := TextureRect.new()
		ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ic.texture = get_theme_icon(icon_name, "EditorIcons")
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var sz := maxi(13, fs - 1)
		ic.custom_minimum_size = Vector2(sz, sz)
		ic.modulate = icon_tint
		ic.size_flags_vertical = SIZE_SHRINK_CENTER
		hbox.add_child(ic)

	if not text.is_empty():
		var lbl := Label.new()
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbl.text = text
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if center_text else HORIZONTAL_ALIGNMENT_LEFT
		lbl.add_theme_color_override("font_color", fg)
		lbl.size_flags_vertical = SIZE_SHRINK_CENTER
		hbox.add_child(lbl)
	return pill


func _rule_item(def: Def, rule: Resource, clickable: bool, intent_col_w: float = 0.0) -> Control:
	var wid := StringName(rule.get("window_id"))
	var win_track: Track = def.find_window(wid)
	var missing := (win_track == null)
	var rule_id := str(rule.get("rule_id"))
	var intent := str(rule.get("intent"))
	var target := str(rule.get("target"))
	var prio := int(rule.get("priority"))
	var cost := int(rule.get("cost"))
	var req_hit := StringName(rule.get("required_hit"))

	var tip_lines := PackedStringArray()
	tip_lines.append("%s · %s → %s" % [rule_id, intent, target])
	if win_track != null:
		tip_lines.append(I18n.t("rule_tip_window", [wid, win_track.start_frame, win_track.end_frame]))
	else:
		tip_lines.append(I18n.t("rule_tip_missing", [wid]))
	var meta_parts := PackedStringArray([I18n.t("rule_tip_meta", [prio])])
	if cost > 0:
		meta_parts.append(I18n.t("rule_tip_cost", [cost]))
	if not req_hit.is_empty():
		meta_parts.append(I18n.t("rule_tip_hit", [req_hit]))
	tip_lines.append(" · ".join(meta_parts))
	if clickable and win_track != null:
		tip_lines.append(I18n.t("rule_jump_tip"))

	var m := _label_font_metrics()
	var line_h: float = m.line_h
	var btn := Button.new()
	btn.name = "RuleRow_" + rule_id
	btn.flat = true
	btn.theme_type_variation = &"FlatButton"
	btn.focus_mode = Control.FOCUS_NONE
	btn.size_flags_horizontal = SIZE_EXPAND_FILL
	btn.custom_minimum_size.y = ceilf(line_h) + 12.0
	btn.disabled = not clickable or missing
	btn.tooltip_text = "\n".join(tip_lines)
	if clickable and not missing:
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.pressed.connect(func() -> void:
			for idx: int in def.tracks.size():
				var tr := def.tracks[idx] as Track
				if tr != null and tr.track_id == wid:
					workspace._select(idx)
					workspace._seek(tr.start_frame)
					break)

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 4)
	margin.add_theme_constant_override("margin_right", 4)
	margin.add_theme_constant_override("margin_top", 4)
	margin.add_theme_constant_override("margin_bottom", 4)
	btn.add_child(margin)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	margin.add_child(row)

	var base_fg := _editor_color("font_color", Color("#e0e0e0"))
	var muted_fg := Color(base_fg.r, base_fg.g, base_fg.b, 0.72)
	var err_col := _editor_color("error_color", Color("#d96b6b"))

	# Left: column-aligned intent chip → target behavior
	row.add_child(_badge_pill(intent, Color(1, 1, 1, 0.07), Color(base_fg.r, base_fg.g, base_fg.b, 0.88), "", Color.WHITE, intent_col_w, true))

	var arrow := Label.new()
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arrow.text = "→"
	arrow.add_theme_color_override("font_color", muted_fg)
	arrow.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(arrow)

	var target_lbl := Label.new()
	target_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	target_lbl.text = target
	target_lbl.size_flags_horizontal = SIZE_EXPAND_FILL
	target_lbl.size_flags_vertical = SIZE_SHRINK_CENTER
	target_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	target_lbl.add_theme_color_override("font_color", err_col if missing else base_fg)
	row.add_child(target_lbl)

	# Right: uniform-height icon/number condition badges (no prose words)
	if not req_hit.is_empty():
		var hit_tint := Color("#e89a6a")
		row.add_child(_badge_pill("", Color("#df855422"), hit_tint, "CollisionShape3D", hit_tint, ceilf(line_h) + 6.0, true))

	if cost > 0:
		row.add_child(_badge_pill("-%d" % cost, Color("#c89b3c22"), Color("#e0be72"), "", Color.WHITE, 0.0, true))

	if clickable:
		if missing:
			row.add_child(_badge_pill(str(wid), Color("#d96b6b26"), err_col, "StatusError", err_col))
		else:
			var win_fg := Color("#8ed1ca")
			row.add_child(_badge_pill("%d–%d" % [win_track.start_frame, win_track.end_frame], Color("#4a999224"), win_fg, "Window", win_fg))
	else:
		row.add_child(_badge_pill("P%d" % prio, Color(1, 1, 1, 0.05), muted_fg, "", Color.WHITE, 0.0, true))

	return btn


func _row(title: String, control: Control) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_target.add_child(row)
	var caption := _label(title, true)
	caption.size_flags_horizontal = SIZE_EXPAND_FILL
	caption.size_flags_stretch_ratio = 0.62
	caption.size_flags_vertical = SIZE_SHRINK_CENTER
	caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(caption)
	control.custom_minimum_size.x = 84
	control.size_flags_horizontal = SIZE_EXPAND_FILL
	control.size_flags_stretch_ratio = 1.0
	row.add_child(control)


func _line(title: String, key: String, obj: Resource, path: Array, placeholder: String = "") -> void:
	var field := LineEdit.new()
	field.name = "Field_" + key
	field.text = str(obj.get(key))
	if not placeholder.is_empty():
		field.placeholder_text = placeholder
	var gen := generation
	var submit := func(s: String) -> void:
		if gen == generation and s != str(obj.get(key)):
			_set_value(path, key, StringName(s) if typeof(obj.get(key)) == TYPE_STRING_NAME else s)
	field.text_submitted.connect(submit)
	field.focus_exited.connect(func() -> void: submit.call(field.text))
	_row(title, field)


func _spin(initial: float, integral: bool, arrow_step: float = 0.05, suffix: String = "") -> SpinBox:
	var field := SpinBox.new()
	field.min_value = -100000
	field.max_value = 100000
	field.step = 1 if integral else 0.001
	field.custom_arrow_step = 1.0 if integral else arrow_step
	field.rounded = integral
	if not suffix.is_empty():
		field.suffix = suffix
	field.value = initial
	field.custom_minimum_size.x = 64
	field.size_flags_horizontal = SIZE_EXPAND_FILL
	return field


func _number(title: String, key: String, obj: Resource, path: Array, integral: bool,
		arrow_step: float = 0.05, suffix: String = "") -> void:
	var field := _spin(float(obj.get(key)), integral, arrow_step, suffix)
	field.name = "Field_" + key
	field.value_changed.connect(func(v: float) -> void: _set_value(path, key, int(v) if integral else v))
	_row(title, field)


func _number_pair(t1: String, k1: String, t2: String, k2: String, obj: Resource, path: Array,
		integral: bool, arrow_step: float = 0.05, suffix: String = "") -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_target.add_child(row)
	for pair: Array in [[t1, k1], [t2, k2]]:
		var lbl := _label(str(pair[0]), true)
		lbl.size_flags_vertical = SIZE_SHRINK_CENTER
		row.add_child(lbl)
		var key_name := str(pair[1])
		var field := _spin(float(obj.get(key_name)), integral, arrow_step, suffix)
		field.name = "Field_" + key_name
		field.value_changed.connect(func(v: float) -> void: _set_value(path, key_name, int(v) if integral else v))
		row.add_child(field)


func _bool(title: String, key: String, obj: Resource, path: Array, tip := "") -> void:
	var toggle := CheckButton.new()
	toggle.tooltip_text = tip
	toggle.name = "Field_" + key
	toggle.button_pressed = bool(obj.get(key))
	toggle.size_flags_horizontal = SIZE_SHRINK_BEGIN
	toggle.toggled.connect(func(v: bool) -> void: _set_value(path, key, v))
	var wrap := HBoxContainer.new()
	wrap.add_child(toggle)
	_row(title, wrap)


func _vec(title: String, key: String, obj: Resource, path: Array, arrow_step: float = 0.05) -> void:
	if not title.is_empty():
		_target.add_child(_label(title, true))
	var row := HBoxContainer.new()
	row.name = "Vec_" + key
	row.add_theme_constant_override("separation", 4)
	_target.add_child(row)
	var vector: Vector3 = obj.get(key)
	for axis: int in 3:
		var field := _spin(vector[axis], false, arrow_step)
		field.prefix = AXIS_PREFIXES[axis]
		field.value_changed.connect(func(v: float) -> void:
			var next := vector
			next[axis] = v
			_set_value(path, key, next))
		row.add_child(field)


func _set_value(path: Array, key: String, value: Variant) -> void:
	var draft: Resource = workspace.doc.snapshot()
	var object: Resource = draft
	for i: int in range(0, path.size(), 2):
		object = object.get(path[i])[int(path[i + 1])]
	if object.get(key) == value:
		return
	object.set(key, value)
	if object is Track and (object as Track).kind in [&"event",&"spawn"] and key == "start_frame":
		(object as Track).end_frame = int(value) + 1
	workspace.commit(I18n.t("act_edit_field", [key]), draft)


func _track_extension(track: Track, index: int) -> void:
	var descriptor := track.extension as Extension
	if not _begin_section("track_extension", "扩展 / Extension", true,
			str(descriptor.type_id) if descriptor != null else "—"):
		return
	var type := LineEdit.new()
	type.placeholder_text = "类型标识 / Type ID"
	type.text = str(descriptor.type_id) if descriptor != null else ""
	_target.add_child(type)
	var params := LineEdit.new()
	params.placeholder_text = "JSON"
	params.text = JSON.stringify(descriptor.parameters) if descriptor != null else "{}"
	_target.add_child(params)
	var apply := Button.new()
	apply.text = "应用" if I18n.is_zh() else "Apply"
	apply.pressed.connect(func() -> void:
		if type.text.strip_edges().is_empty():
			_set_value(["tracks",index],"extension",null)
			return
		var data: Variant = JSON.parse_string(params.text)
		if not data is Dictionary:
			workspace._set_status("扩展参数需要 JSON 对象 / Expected a JSON object")
			return
		var ref := Extension.new()
		ref.type_id = StringName(type.text.strip_edges())
		ref.parameters = data
		_set_value(["tracks",index],"extension",ref))
	_target.add_child(apply)


func _track(def: Def) -> void:
	var i: int = workspace.selection
	if i < 0 or i >= def.tracks.size():
		form.add_child(_muted_label(I18n.t("no_track_sel"), true))
		return
	var t := def.tracks[i] as Track
	if t == null:
		return
	var kind_label := I18n.t(str(KIND_KEYS.get(t.kind, "kind_event")))
	var span := t.end_frame - t.start_frame
	var span_desc := I18n.t("track_event_span", [t.start_frame]) if t.kind in [&"event",&"spawn"] else I18n.t("track_range_span", [t.start_frame, t.end_frame, span])

	if _begin_section("track_meta", "%s · %s" % [kind_label, t.track_id], false, span_desc):
		if not t.is_built_in():
			_target.add_child(_muted_label(I18n.t("ext_track_note", [t.resource_path]), true))
			return
		var path := ["tracks", i]
		_line(I18n.t("f_display_name"), "resource_name", t, path, I18n.t("ph_display_name"))
		_line(I18n.t("f_track_id"), "track_id", t, path)
		if t.kind in [&"event", &"effect"]:
			_line(I18n.t("f_signal_id"), "signal_id", t, path, I18n.t("ph_signal_id"))
		if t.kind in [&"event",&"spawn"]:
			_number(I18n.t("f_start_frame"), "start_frame", t, path, true, 1.0, "f")
		else:
			_number_pair(I18n.t("f_start_frame"), "start_frame", I18n.t("f_end_frame"), "end_frame", t, path, true, 1.0, "f")
		if t.kind == &"effect":
			_bool(I18n.t("f_on_enter"), "on_enter", t, path)
		if t.anchor_hold_frames >= 0:
			var hold := _spin(t.anchor_hold_frames, true, 1., "f")
			hold.name = "Field_anchor_hold_frames"
			hold.min_value = 0
			hold.max_value = 120
			hold.value_changed.connect(func(v: float) -> void: _set_value(path, "anchor_hold_frames", int(v)))
			var effect := t.kind == &"effect"
			_row(I18n.t("anchor_effect" if effect else "anchor_hold"), hold)
			_target.add_child(_muted_label(I18n.t("anchor_effect_note" if effect else "anchor_note"), true))
	elif not t.is_built_in():
		return

	if t.kind in [&"event", &"effect"] and t.is_built_in():
		_track_extension(t,i)
	if t.kind == &"spawn":
		_skill_form(t,i)
		return
	if t.kind == &"window":
		var refs: Array[Resource] = []
		for rule: Resource in workspace.displayed_rules(def):
			if rule != null and rule.get("window_id") == t.track_id:
				refs.append(rule)
		if _begin_section("win_refs", I18n.t("sec_win_refs"), false, I18n.t("sum_rules_count", [refs.size()])):
			if refs.is_empty():
				_target.add_child(_muted_label(I18n.t("win_unused"), true))
			else:
				var ref_intent_w := _measure_intent_column(refs)
				for rule: Resource in refs:
					_target.add_child(_rule_item(def, rule, false, ref_intent_w))
		return

	if t.kind != &"attack":
		return

	var reg_tools := HBoxContainer.new()
	reg_tools.add_theme_constant_override("separation", 2)
	_icon_btn(reg_tools, "AddRegionButton", "Add", "+", I18n.t("add_region_tip"), _region_change.bind(true))
	var del_reg := _icon_btn(reg_tools, "DeleteRegionButton", "Remove", "-", I18n.t("del_region_tip"), _region_change.bind(false))
	del_reg.disabled = t.regions.is_empty()

	var reg_sum := ""
	if not t.regions.is_empty():
		workspace.region_index = clampi(workspace.region_index, 0, t.regions.size() - 1)
		var cur_r := t.regions[workspace.region_index] as Region
		if cur_r != null:
			reg_sum = "%s · r=%.2fm" % [cur_r.region_id, cur_r.radius]

	if _begin_section("regions", I18n.t("sec_regions", [t.regions.size()]), false, reg_sum, reg_tools):
		if t.regions.is_empty():
			_target.add_child(_muted_label(I18n.t("no_regions"), true))
			return
		var pick := OptionButton.new()
		pick.name = "RegionPicker"
		for item: Resource in t.regions:
			if item == null:
				pick.add_item(I18n.t("missing_region"))
			else:
				var r_item := item as Region
				var label_id := str(r_item.region_id) if r_item != null else str(item.get("region_id"))
				pick.add_item("%s (r=%.2fm)" % [label_id, r_item.radius] if r_item != null else label_id)
		pick.select(workspace.region_index)
		pick.item_selected.connect(func(n: int) -> void:
			workspace.region_index = n
			workspace.refresh())
		_row(I18n.t("f_region"), pick)

		var r := t.regions[workspace.region_index] as Region
		if r == null:
			return
		if not r.is_built_in():
			_target.add_child(_muted_label(I18n.t("ext_region_note", [r.resource_path]), true))
			return

		var rp := ["tracks", i, "regions", workspace.region_index]
		_line(I18n.t("f_display_name"), "resource_name", r, rp, I18n.t("ph_display_name"))
		_vec(I18n.t("f_offset"), "offset", r, rp, 0.05)
		_number(I18n.t("f_radius"), "radius", r, rp, false, 0.05, "m")
		AnimationTools.region(self, r, rp, def)

	if t.regions.is_empty():
		return
	var active_r := t.regions[workspace.region_index] as Region
	if active_r == null or not active_r.is_built_in():
		return
	var active_rp := ["tracks", i, "regions", workspace.region_index]

	# Collapsible Hit & Hitstop with live numerical summary.
	var hit_sum := I18n.t("sum_hit", [active_r.damage, active_r.attacker_freeze, active_r.target_freeze])
	if t.attacker_freeze_once:
		hit_sum += " · ×1"
	if _begin_section("hit", I18n.t("sec_hit"), true, hit_sum):
		_number_pair(I18n.t("f_damage"), "damage", I18n.t("f_block_cost"), "block_cost", active_r, active_rp, true, 1.0)
		_number_pair(I18n.t("f_atk_freeze"), "attacker_freeze", I18n.t("f_tgt_freeze"), "target_freeze", active_r, active_rp, true, 1.0, "f")
		_bool(I18n.t("freeze_once"), "attacker_freeze_once", t, ["tracks", i], I18n.t("freeze_once_tip"))
		_bool(I18n.t("f_interrupt"), "interrupt", active_r, active_rp)
		_number("反应优先级" if I18n.is_zh() else "Reaction priority","priority",active_r,active_rp,true,1.0)
		var reaction := OptionButton.new()
		reaction.name="Field_reaction_type"
		for label: String in (["默认受击","普通受击","挑空","重受击"] if I18n.is_zh() else ["Default","Normal","Launch","Heavy"]):
			reaction.add_item(label)
		reaction.select(active_r.reaction_type)
		reaction.item_selected.connect(func(i: int) -> void: _set_value(active_rp,"reaction_type",i))
		_row("反应类型" if I18n.is_zh() else "Reaction",reaction)
		var speed_mode := OptionButton.new()
		speed_mode.name = "Field_impact_mode"
		for key: String in ["impact_auto", "impact_set", "impact_keep"]:
			speed_mode.add_item(I18n.t(key))
		speed_mode.select(active_r.impact_mode)
		speed_mode.item_selected.connect(func(i: int) -> void: _set_value(active_rp, "impact_mode", i))
		_row(I18n.t("f_impact_mode"), speed_mode)
		if active_r.impact_mode != CDAttackRegion.ImpactMode.KEEP:
			_vec(I18n.t("f_knockback"), "knockback", active_r, active_rp, 0.25)

	_camera_form(def, t, active_r, active_rp)

	# Collapsible Sweep & Path Check with live summary.
	var sweep_sum := I18n.t("sum_sweep_on") if active_r.sweep else I18n.t("sum_sweep_off")
	if not is_zero_approx(active_r.yaw_travel_degrees):
		sweep_sum += " · %.0f°" % active_r.yaw_travel_degrees
	if _begin_section("sweep", I18n.t("sec_sweep"), true, sweep_sum):
		_bool(I18n.t("f_sweep"), "sweep", active_r, active_rp)
		_vec(I18n.t("f_sweep_motion"), "motion", active_r, active_rp, 0.05)
		_number_pair(I18n.t("f_yaw_start"), "yaw_start_degrees", I18n.t("f_yaw_travel"), "yaw_travel_degrees", active_r, active_rp, false, 5.0, "°")


# Apply the whole embedded profile on a new snapshot. Presets and mode changes
# are single undoable edits and never write through a shared resource.
func _camera_form(def: Def, track: Track, region: Region, path: Array) -> void:
	var profile := region.camera_impulse
	var mode := 0 if profile == null else (2 if profile.enabled else 1)
	var modes := [I18n.t("camera_inherit"), I18n.t("camera_off"), I18n.t("camera_custom")]
	var summary: String = modes[mode]
	if mode == 2:
		summary = "%.2f%% · %df · +%.2f%%" % [profile.strength, profile.steps, profile.zoom]
	if not _begin_section("camera", I18n.t("sec_camera"), true, summary):
		return
	var picker := OptionButton.new()
	picker.name = "Field_camera_mode"
	for label: String in modes:
		picker.add_item(label)
	picker.select(mode)
	_row(I18n.t("camera_mode"), picker)
	var shared := profile != null and not profile.is_built_in()
	picker.disabled = shared
	if shared:
		_target.add_child(_muted_label(I18n.t("camera_shared"), true))
	else:
		picker.item_selected.connect(func(index: int) -> void:
			if index == mode: return
			var next: Impulse
			if index != 0:
				var base: Impulse = workspace.preview.camera_profile(def, track, region, &"hit")
				next = base.duplicate() if base != null else Impulse.new()
				next.enabled = index == 2
			_set_value(path, "camera_impulse", next))
		if mode == 2:
			_camera_custom(profile, path)
	if mode == 1:
		return
	var preview := HFlowContainer.new()
	preview.name = "CameraPreview"
	_target.add_child(_muted_label(I18n.t("camera_preview"), true))
	_target.add_child(preview)
	for outcome: StringName in [&"hit", &"block", &"parry", &"stop"]:
		var button := Button.new()
		button.name = "CameraPreview_" + outcome
		button.text = I18n.t("camera_" + outcome)
		button.disabled = outcome != &"stop" and profile != null and not profile.diagnostics().is_empty()
		button.pressed.connect(func() -> void:
			if outcome == &"stop":
				workspace.preview.stop_impulse()
				return
			workspace._stop_play()
			workspace.preview.simulate_impulse(def, track, region, outcome))
		preview.add_child(button)
	if not workspace.preview.has_camera_adapter():
		_target.add_child(_muted_label(I18n.t("camera_preview_fallback"), true))


func _camera_custom(profile: Impulse, path: Array) -> void:
	var preset := OptionButton.new()
	preset.name = "Field_camera_preset"
	preset.add_item(I18n.t("camera_preset_pick"))
	preset.fit_to_longest_item = false
	for item: String in (["横切", "挑空", "下砸", "回锋", "回锋 · 推近"] if I18n.is_zh() else
			["Slash", "Launch", "Slam", "Finisher", "Finisher + push"]):
		preset.add_item(item)
	preset.set_item_disabled(0, true)
	preset.item_selected.connect(func(index: int) -> void:
		var values: Array = [
			[Impulse.Direction.LEFT, 0.35, 5, 0.0],
			[Impulse.Direction.UP, 0.55, 7, 0.0],
			[Impulse.Direction.DOWN, 0.85, 9, 0.0],
			[Impulse.Direction.FORWARD, 1.2, 12, 0.0],
			[Impulse.Direction.FORWARD, 1.2, 12, 1.8]][index - 1]
		var next := Impulse.new()
		next.direction = values[0]
		next.strength = values[1]
		next.steps = values[2]
		next.zoom = values[3]
		_set_value(path, "camera_impulse", next))
	_row(I18n.t("camera_preset"), preset)
	var direction := OptionButton.new()
	direction.name = "Field_camera_direction"
	for label: String in (["向前", "向后", "向左", "向右", "上提", "下压", "刀路切线", "斜上挑"] if I18n.is_zh() else
			["Forward", "Back", "Left", "Right", "Up", "Down", "Sweep tangent", "Rising"]):
		direction.add_item(label)
	direction.select(profile.direction if profile.direction >= 0 and profile.direction < direction.item_count else -1)
	direction.item_selected.connect(func(index: int) -> void: _camera_value(path, "direction", index))
	_row(I18n.t("camera_dir"), direction)
	for setting: Array in [["strength", 0.0, 1.4], ["steps", 3, 18], ["zoom", 0.0, 2.0]]:
		var key: String = setting[0]
		var integer := key == "steps"
		var field := _spin(profile.get(key), integer, 0.05, "" if integer else "%")
		field.name = "Field_camera_" + key
		field.min_value = setting[1]
		field.max_value = setting[2]
		field.value_changed.connect(func(v: float) -> void: _camera_value(path, key, int(v) if integer else v))
		_row(I18n.t("camera_" + key), field)


func _camera_value(path: Array, key: String, value: Variant) -> void:
	var track := workspace.doc.draft.tracks[path[1]] as Track
	var region := track.regions[path[3]] as Region
	if region.camera_impulse == null or not region.camera_impulse.is_built_in() or region.camera_impulse.get(key) == value:
		return
	var copy := region.camera_impulse.duplicate() as Impulse
	copy.set(key, value)
	_set_value(path, "camera_impulse", copy)


func _region_change(add: bool) -> void:
	var def := workspace.doc.snapshot() as Def
	var t := def.tracks[workspace.selection] as Track
	if not t.is_built_in():
		return
	if add:
		var r := Region.new()
		var n := 1
		while true:
			r.region_id = StringName("%s_area_%d" % [t.track_id, n])
			if t.regions.all(func(x: Resource) -> bool: return x == null or x.get("region_id") != r.region_id):
				break
			n += 1
		t.regions.append(r)
		workspace.region_index = t.regions.size() - 1
	elif not t.regions.is_empty():
		t.regions.remove_at(workspace.region_index)
	else:
		return
	workspace.commit(I18n.t("act_regions"), def)


func _motion(def: Def) -> void:
	if _begin_section("animation_motion", "动画位移与进入速度 / Animation motion", true):
		AnimationTools.motion(self, def)
	if def.motion_source != 0:
		return
	var curve_tools := HBoxContainer.new()
	curve_tools.add_theme_constant_override("separation", 2)

	var readout_lbl := _muted_label("")
	curve_tools.add_child(readout_lbl)

	if def.motion_curve == null or def.motion_curve.is_built_in():
		_icon_btn(curve_tools, "AddCurvePointButton", "Add", "+", I18n.t("add_key_tip"), _add_key)
		var preset_btn := _icon_btn(curve_tools, "CurvePresetMenu", "Curve2D", "Preset", I18n.t("curve_preset_tip"), func() -> void: pass)
		preset_btn.pressed.connect(_open_curve_preset_menu.bind(preset_btn))

	if _begin_section("curve", I18n.t("sec_curve"), false, "%.2fm" % def.motion_distance, curve_tools):
		curve_editor = CurveEditor.new()
		curve_editor.readout_changed.connect(func(txt: String) -> void:
			if is_instance_valid(readout_lbl):
				readout_lbl.text = txt)
		curve_editor.set_data(def, workspace.tick)
		curve_editor.curve_committed.connect(_apply_curve_points)
		_target.add_child(curve_editor)

		var dist_row := HBoxContainer.new()
		dist_row.add_theme_constant_override("separation", 8)
		_target.add_child(dist_row)
		var dist_lbl := _label(I18n.t("f_distance"), true)
		dist_lbl.size_flags_vertical = SIZE_SHRINK_CENTER
		dist_row.add_child(dist_lbl)
		var dist_spin := _spin(def.motion_distance, false, 0.1, "m")
		dist_spin.value_changed.connect(func(v: float) -> void: _set_value([], "motion_distance", v))
		dist_row.add_child(dist_spin)
		var follow_lbl := _label(I18n.t("f_follow_input"), true)
		follow_lbl.size_flags_vertical = SIZE_SHRINK_CENTER
		dist_row.add_child(follow_lbl)
		var follow_btn := CheckButton.new()
		follow_btn.button_pressed = def.motion_uses_input
		follow_btn.toggled.connect(func(v: bool) -> void: _set_value([], "motion_uses_input", v))
		dist_row.add_child(follow_btn)

		_number_pair(I18n.t("f_start_frame"), "motion_start_frame", I18n.t("f_motion_end"), "motion_end_frame", def, [], true, 1.0, "f")

	# Keypoints section (expanded by default, collapsible).
	var key_count := def.motion_curve.point_count if def.motion_curve != null else 0
	if _begin_section("keypoints", I18n.t("sec_keypoints", [key_count]), false, I18n.t("sum_keys", [key_count])):
		if def.motion_curve != null and not def.motion_curve.is_built_in():
			_target.add_child(_muted_label(I18n.t("ext_curve_note", [def.motion_curve.resource_path]), true))
		elif key_count == 0:
			_target.add_child(_muted_label(I18n.t("curve_empty")))
		else:
			for i: int in key_count:
				var point := def.motion_curve.get_point_position(i)
				var row := HBoxContainer.new()
				row.name = "CurvePointRow_%d" % i
				row.add_theme_constant_override("separation", 6)
				_target.add_child(row)
				for axis: int in 2:
					var field := _spin(point[axis], false, 0.05)
					field.prefix = "t " if axis == 0 else "d "
					field.value_changed.connect(func(v: float) -> void: _move_key(i, axis, v))
					row.add_child(field)
				_icon_btn(row, "RemoveKeyButton_%d" % i, "Remove", "-", I18n.t("remove_key_tip"), _remove_key.bind(i))

	# Local Direction collapsed by default with live vector summary + quick direction menu on header.
	var dir_btn := Button.new()
	dir_btn.name = "DirectionMenu"
	dir_btn.flat = true
	dir_btn.theme_type_variation = &"FlatButton"
	dir_btn.focus_mode = Control.FOCUS_NONE
	dir_btn.tooltip_text = I18n.t("dir_preset_tip")
	if has_theme_icon("Path3D", "EditorIcons"):
		dir_btn.icon = get_theme_icon("Path3D", "EditorIcons")
	else:
		dir_btn.text = "Dir"
	dir_btn.pressed.connect(_open_dir_preset_menu.bind(dir_btn))
	var d := def.motion_local_direction
	var dir_sum := "(%.1f, %.1f, %.1f)" % [d.x, d.y, d.z]
	if _begin_section("direction", I18n.t("sec_direction"), true, dir_sum, dir_btn):
		_vec("", "motion_local_direction", def, [], 0.1)


func _popup_below(anchor: Control, popup: PopupMenu) -> void:
	var win := get_window()
	var origin: Vector2 = anchor.get_global_rect().position if (win != null and win.is_embedding_subwindows()) else anchor.get_screen_position()
	popup.reset_size()
	popup.popup(Rect2i(Vector2i(origin + Vector2(0.0, anchor.size.y)), Vector2i(1, 1)))


func _open_curve_preset_menu(anchor: Control) -> void:
	if _curve_preset_popup == null:
		_curve_preset_popup = PopupMenu.new()
		_curve_preset_popup.add_item(I18n.t("preset_linear"), 0)
		_curve_preset_popup.add_item(I18n.t("preset_ease_out"), 1)
		_curve_preset_popup.add_item(I18n.t("preset_ease_in"), 2)
		_curve_preset_popup.add_item(I18n.t("preset_ease_io"), 3)
		_curve_preset_popup.id_pressed.connect(_on_curve_preset)
		add_child(_curve_preset_popup)
	_popup_below(anchor, _curve_preset_popup)


func _open_dir_preset_menu(anchor: Control) -> void:
	if _dir_preset_popup == null:
		_dir_preset_popup = PopupMenu.new()
		_dir_preset_popup.add_item(I18n.t("dir_fwd"), 0)
		_dir_preset_popup.add_item(I18n.t("dir_back"), 1)
		_dir_preset_popup.add_item(I18n.t("dir_left"), 2)
		_dir_preset_popup.add_item(I18n.t("dir_right"), 3)
		_dir_preset_popup.id_pressed.connect(_on_dir_preset)
		add_child(_dir_preset_popup)
	_popup_below(anchor, _dir_preset_popup)


func _on_curve_preset(id: int) -> void:
	match id:
		0:
			_apply_curve_points([Vector2(0, 0), Vector2(1, 1)])
		1:
			_apply_curve_points([Vector2(0, 0), Vector2(0.35, 0.72), Vector2(1, 1)])
		2:
			_apply_curve_points([Vector2(0, 0), Vector2(0.5, 0.25), Vector2(1, 1)])
		3:
			_apply_curve_points([Vector2(0, 0), Vector2(0.25, 0.12), Vector2(0.75, 0.88), Vector2(1, 1)])


func _on_dir_preset(id: int) -> void:
	var dirs := [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]
	if id >= 0 and id < dirs.size():
		_set_value([], "motion_local_direction", dirs[id])


func _apply_curve_points(points: Array) -> void:
	var def := workspace.doc.snapshot() as Def
	var c := def.motion_curve
	if c == null or not c.is_built_in():
		c = Curve.new()
		def.motion_curve = c
	c.clear_points()
	for pt: Vector2 in points:
		c.add_point(pt, 0, 0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
	workspace.commit(I18n.t("act_curve"), def)


func _move_key(i: int, axis: int, v: float) -> void:
	var def := workspace.doc.snapshot() as Def
	if axis == 0:
		def.motion_curve.set_point_offset(i, v)
	else:
		def.motion_curve.set_point_value(i, v)
	workspace.commit(I18n.t("act_move_key"), def)


func _remove_key(i: int) -> void:
	var def := workspace.doc.snapshot() as Def
	def.motion_curve.remove_point(i)
	workspace.commit(I18n.t("act_del_key"), def)


func _add_key() -> void:
	_collapsed["keypoints"] = false
	var def := workspace.doc.snapshot() as Def
	var c := def.motion_curve
	if c == null:
		c = Curve.new()
		def.motion_curve = c
	if c.point_count == 0:
		c.add_point(Vector2.ZERO, 0, 0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
		c.add_point(Vector2.ONE, 0, 0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
	else:
		var widest := 0.0
		var position := 0.5
		for i: int in range(1, c.point_count):
			var a := c.get_point_position(i - 1).x
			var b := c.get_point_position(i).x
			if b - a > widest:
				widest = b - a
				position = (a + b) / 2.0
		c.add_point(Vector2(position, c.sample(position)), 0, 0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
	workspace.commit(I18n.t("act_add_key"), def)


func _skill_form(track: Track, index: int) -> void:
	if not _begin_section("spawn_skill","生成技能实体"): return
	var path := ["tracks",index]
	var picker := EditorResourcePicker.new()
	picker.base_type = "CDSkillDef"
	picker.edited_resource = track.skill
	picker.resource_changed.connect(func(value: Resource) -> void: _set_value(path,"skill",value))
	picker.resource_selected.connect(func(value: Resource,_inspect: bool) -> void: EditorInterface.edit_resource(value))
	_row("技能资源",picker)
	_vec("局部出生偏移","spawn_offset",track,path)
	_line("骨骼挂点","socket",track,path,"留空使用角色局部")
	var direction := OptionButton.new()
	for item: String in ["出招朝向","按键时方向","原目标方向"]: direction.add_item(item)
	direction.select(track.direction_policy)
	direction.item_selected.connect(func(value: int) -> void: _set_value(path,"direction_policy",value))
	_row("方向",direction)
	if not track.skill: return
	var skill := track.skill
	var fork := Button.new()
	fork.text = "创建独立副本"
	fork.pressed.connect(func() -> void:
		var copy := skill.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as Track.Skill
		copy.skill_id = StringName(str(skill.skill_id)+"_copy")
		_set_value(path,"skill",copy))
	_target.add_child(fork)
	_target.add_child(_muted_label("点击资源在检查器编辑。外部资源的改动会影响所有引用它的招式。",true))
	if skill.problem() != "":
		_target.add_child(_muted_label(skill.problem(),true))
		return
	var ground := skill.mode == 1
	var radius: float = skill.regions[0].radius
	var travel := minf(skill.reach,skill.speed*skill.lifetime/60.0)
	_target.add_child(_muted_label("行为帧 %d 出生 · 世界步 N+1 为年龄 0\n有效年龄 [%d, %d) · 寿命 %d 步\n%s" % [
		track.start_frame,skill.active_from,skill.active_until,skill.lifetime,
		"地面半径 %.2f 米 · 间隔 %d 步" % [radius,skill.interval] if ground else "前向预览 %.2f 米 · 未计转向和阻挡" % travel],true))
	var canvas := Control.new()
	canvas.custom_minimum_size.y = 86
	_target.add_child(canvas)
	canvas.draw.connect(func() -> void:
		var w := canvas.size.x
		var origin := Vector2(w/2 if ground else 38,30)
		canvas.draw_rect(Rect2(Vector2.ZERO,canvas.size),Color("131f2d"))
		if not ground:
			var end := Vector2(w-22,30)
			canvas.draw_line(origin,end,skill.tint,2)
			canvas.draw_line(end,end+Vector2(-9,6),skill.tint,2)
			canvas.draw_line(end,end+Vector2(-9,-6),skill.tint,2)
		canvas.draw_circle(origin,22 if ground else 8,skill.tint,false,2)
		canvas.draw_circle(origin,3,Color.WHITE)
		var dx := (w-24)/skill.lifetime
		canvas.draw_rect(Rect2(12,66,w-24,8),Color("405367"))
		for age: int in range(skill.active_from,skill.active_until,skill.interval if ground else skill.lifetime):
			canvas.draw_rect(Rect2(12+age*dx,66,maxf(2,dx if ground else (skill.active_until-age)*dx),8),skill.tint))

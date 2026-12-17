@tool
extends VBoxContainer

const Doc = preload("timeline_document.gd")
const Lanes = preload("frame_lanes.gd")
const Preview = preload("pose_preview.gd")
const Fields = preload("timeline_fields.gd")
const I18n = preload("timeline_i18n.gd")
const Def = preload("../behavior_def.gd")
const Track = preload("../behavior_track.gd")
const Region = preload("../spatial/attack_region.gd")
const Hurt = preload("../spatial/hurt_region.gd")

const TRACK_KINDS: Array[StringName] = [&"event", &"attack", &"effect", &"window", &"spawn"]
const ZOOM_LEVELS := [1.0, 1.5, 2.0, 3.0]

var history: EditorUndoRedoManager
signal graph_requested(path: String, window: StringName)
signal graph_issue_requested(issue: Dictionary)
signal behavior_saved(path: String)
var graph_validation: Callable
var graph_issues: Callable
var graph_context: Callable
var graph_rules: Callable
var graph_test_error: Callable

func displayed_rules(def: Def) -> Array:
	if doc != null and graph_rules.is_valid():
		var rules: Variant = graph_rules.call(doc.path)
		if rules is Array:
			return rules
	return def.transitions
var doc: Doc
var documents: Dictionary = {}
var picker: OptionButton
var lanes: Lanes
var preview: Preview
var fields: Fields
var info: Label
var status: Label
var diagnostics: ItemList
var diag_box: VBoxContainer
var diag_summary: Label
var timeline_box: VBoxContainer
var lane_scroll: ScrollContainer
var dialog: EditorFileDialog
var reload_prompt: ConfirmationDialog
var identity: ConfirmationDialog
var name_field: LineEdit
var copy_mode := false
var cursor: SpinBox
var frame_readout: Label
var play_button: Button
var speed_picker: OptionButton
var loop_button: Button
var add_track_menu: Button
var zoom_menu: Button
var _add_track_popup: PopupMenu
var _zoom_popup: PopupMenu
var _zoom_idx := 0
var save_button: Button
var test_button: Button
var open_button: Button
var reload_button: Button
var new_button: Button
var fork_button: Button
var undo_button: Button
var redo_button: Button
var delete_track_button: Button
var move_up_button: Button
var move_down_button: Button
var _return_def_button: Button

var selection := 0
var region_index := 0
var tick := 0
var stamp := 0
var last_def: Def
var last_def_path := ""
var last_hurt: Hurt
var issues: Array[Dictionary] = []

var playing := false
var play_speed := 1.0
var play_loop := true
var _play_accum := 0.0


func _ready() -> void:
	name = "CombatTimelineWorkspace"
	size_flags_vertical = SIZE_EXPAND_FILL
	focus_mode = FOCUS_CLICK
	add_theme_constant_override("separation", 4)

	# 1. Unified Borderless Top Command Bar (icons + tooltips + Save/Test CTAs)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 3)
	add_child(bar)

	picker = OptionButton.new()
	picker.name = "BehaviorList"
	picker.custom_minimum_size.x = 132
	picker.fit_to_longest_item = false
	picker.tooltip_text = I18n.t("picker_tooltip")
	picker.item_selected.connect(_choose_resource)
	bar.add_child(picker)

	open_button = _icon_only_btn(bar, "OpenButton", "Load", "Open", I18n.t("open_tip"), _open_dialog)
	reload_button = _icon_only_btn(bar, "ReloadButton", "Reload", "Reload", I18n.t("reload_tip"), _request_reload)
	new_button = _icon_only_btn(bar, "NewButton", "New", "New", I18n.t("new_tip"), _request_id.bind(false))
	fork_button = _icon_only_btn(bar, "ForkButton", "Duplicate", "Fork", I18n.t("fork_tip"), _request_id.bind(true))

	bar.add_child(VSeparator.new())

	_icon_only_btn(bar, "BehaviorGraph", "GraphEdit", I18n.t("combo_graph"), I18n.t("combo_graph"), func() -> void:
		if doc == null or not doc.draft is Def: return
		var def := doc.draft as Def
		var window := StringName(def.tracks[selection].track_id) if selection >= 0 and selection < def.tracks.size() else &""
		graph_requested.emit(doc.path, window))

	undo_button = _icon_only_btn(bar, "UndoButton", "UndoRedo", "Undo", I18n.t("undo_tip_empty"), _history_key.bind(false))
	redo_button = _icon_only_btn(bar, "RedoButton", "Redo", "Redo", I18n.t("redo_tip_empty"), _history_key.bind(true))

	_return_def_button = _icon_only_btn(bar, "ReturnBehaviorButton", "Back", "Back", "", _return_to_last_behavior)
	_return_def_button.visible = false

	info = Label.new()
	info.name = "MetaLabel"
	info.size_flags_horizontal = SIZE_EXPAND_FILL
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_theme_color_override("font_color", _muted_text_color())
	bar.add_child(info)

	bar.add_child(VSeparator.new())

	save_button = _cta_btn(bar, "SaveButton", I18n.t("save"), "Save", I18n.t("save_tip"), _save)
	test_button = _cta_btn(bar, "TestButton", I18n.t("test"), "Play", I18n.t("test_tip"), _retest)

	add_child(HSeparator.new())

	# 2. Main Vertical Split: Top = 3D Preview + Inspector, Bottom = Timeline
	var main_split := VSplitContainer.new()
	main_split.size_flags_vertical = SIZE_EXPAND_FILL
	main_split.add_theme_constant_override("separation", 6)
	add_child(main_split)

	var top_split := HSplitContainer.new()
	top_split.size_flags_vertical = SIZE_EXPAND_FILL
	top_split.size_flags_stretch_ratio = 1.48
	top_split.custom_minimum_size.y = 220
	top_split.add_theme_constant_override("separation", 8)
	main_split.add_child(top_split)

	preview = Preview.new()
	preview.size_flags_horizontal = SIZE_EXPAND_FILL
	preview.size_flags_vertical = SIZE_EXPAND_FILL
	preview.size_flags_stretch_ratio = 1.15
	preview.custom_minimum_size.x = 300
	top_split.add_child(preview)

	fields = Fields.new()
	fields.size_flags_horizontal = SIZE_EXPAND_FILL
	fields.size_flags_vertical = SIZE_EXPAND_FILL
	fields.size_flags_stretch_ratio = 1.0
	fields.custom_minimum_size.x = 300
	fields.workspace = self
	top_split.add_child(fields)

	# 3. Bottom Timeline Area (borderless toolbar + single-bordered FrameLanes canvas)
	timeline_box = VBoxContainer.new()
	timeline_box.size_flags_vertical = SIZE_EXPAND_FILL
	timeline_box.size_flags_stretch_ratio = 1.0
	timeline_box.custom_minimum_size.y = 200
	timeline_box.add_theme_constant_override("separation", 3)
	main_split.add_child(timeline_box)

	var timebar := HBoxContainer.new()
	timebar.add_theme_constant_override("separation", 2)
	timeline_box.add_child(timebar)

	# Native icon transport controls
	_icon_only_btn(timebar, "FirstFrameButton", "PageFirst", "|<", I18n.t("first_frame_tip"), func() -> void: _stop_play(); _seek(0), true)
	_icon_only_btn(timebar, "PrevFrameButton", "Back", "<", I18n.t("prev_frame_tip"), func() -> void: _stop_play(); _step_frame(-1), true)
	play_button = _icon_only_btn(timebar, "PlayButton", "Play", "▶", I18n.t("play_tip"), _toggle_play, true)
	_icon_only_btn(timebar, "NextFrameButton", "Forward", ">", I18n.t("next_frame_tip"), func() -> void: _stop_play(); _step_frame(1), true)
	_icon_only_btn(timebar, "LastFrameButton", "PageLast", ">|", I18n.t("last_frame_tip"), func() -> void: _stop_play(); _seek(_max_frame()), true)

	loop_button = Button.new()
	loop_button.name = "LoopButton"
	loop_button.toggle_mode = true
	loop_button.button_pressed = true
	loop_button.flat = true
	loop_button.theme_type_variation = &"FlatButton"
	loop_button.focus_mode = Control.FOCUS_NONE
	loop_button.tooltip_text = I18n.t("loop_tip")
	var loop_ic := _safe_editor_icon("Loop")
	if loop_ic != null:
		loop_button.icon = loop_ic
	else:
		loop_button.text = "Loop"
	loop_button.toggled.connect(func(v: bool) -> void: play_loop = v; _sync_loop_tint())
	timebar.add_child(loop_button)
	_sync_loop_tint()

	speed_picker = OptionButton.new()
	speed_picker.name = "SpeedPicker"
	speed_picker.flat = true
	speed_picker.fit_to_longest_item = false
	speed_picker.custom_minimum_size.x = 64
	speed_picker.tooltip_text = I18n.t("speed_tip")
	for spd: Array in [["0.25x", 0.25], ["0.5x", 0.5], ["1.0x", 1.0]]:
		speed_picker.add_item(str(spd[0]))
		speed_picker.set_item_metadata(speed_picker.item_count - 1, float(spd[1]))
	speed_picker.select(2)
	speed_picker.item_selected.connect(func(idx: int) -> void: play_speed = float(speed_picker.get_item_metadata(idx)))
	timebar.add_child(speed_picker)

	timebar.add_child(VSeparator.new())

	cursor = SpinBox.new()
	cursor.name = "CursorSpin"
	cursor.custom_minimum_size.x = 62
	cursor.rounded = true
	cursor.min_value = 0
	cursor.value_changed.connect(func(v: float) -> void: _seek(int(v)))
	timebar.add_child(cursor)

	frame_readout = Label.new()
	frame_readout.add_theme_color_override("font_color", _muted_text_color())
	timebar.add_child(frame_readout)

	timebar.add_child(VSeparator.new())

	# Add Track icon button + lazy PopupMenu (avoids MenuButton single-window resize issues)
	add_track_menu = _icon_only_btn(timebar, "AddTrackMenu", "Add", "+", I18n.t("add_track_tip"), _open_add_track_menu)

	move_up_button = _icon_only_btn(timebar, "MoveUpButton", "MoveUp", "Up", I18n.t("move_up_tip"), _reorder.bind(-1))
	move_down_button = _icon_only_btn(timebar, "MoveDownButton", "MoveDown", "Down", I18n.t("move_down_tip"), _reorder.bind(1))
	delete_track_button = _icon_only_btn(timebar, "DeleteTrackButton", "Remove", "Del", I18n.t("delete_track_tip"), _delete)

	var timebar_spacer := Control.new()
	timebar_spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	timebar.add_child(timebar_spacer)

	zoom_menu = _icon_only_btn(timebar, "ZoomMenu", "Zoom", "Zoom", I18n.t("zoom_tip"), _open_zoom_menu, true)

	lane_scroll = ScrollContainer.new()
	lane_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	lane_scroll.custom_minimum_size.y = 140
	lane_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	timeline_box.add_child(lane_scroll)

	lanes = Lanes.new()
	lanes.name = "FrameLanes"
	lanes.seek.connect(func(f: int) -> void: _stop_play(); _seek(f))
	lanes.select_track.connect(_select)
	lanes.interval_changed.connect(_interval)
	lanes.toggle_playback.connect(_toggle_play)
	lanes.delete_requested.connect(_delete)
	lanes.zoom_changed.connect(_sync_zoom_ui)
	lane_scroll.add_child(lanes)

	# 4. Diagnostics Tray (only shown when issues exist, single hairline separator + ItemList)
	diag_box = VBoxContainer.new()
	diag_box.visible = false
	diag_box.add_theme_constant_override("separation", 3)
	add_child(diag_box)

	diag_box.add_child(HSeparator.new())
	var diag_header := HBoxContainer.new()
	diag_box.add_child(diag_header)
	diag_summary = Label.new()
	if has_theme_font("bold", "EditorFonts"):
		diag_summary.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
	diag_header.add_child(diag_summary)

	var diag_hint := Label.new()
	diag_hint.text = I18n.t("diag_hint")
	diag_hint.size_flags_horizontal = SIZE_EXPAND_FILL
	diag_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	diag_hint.add_theme_color_override("font_color", _muted_text_color())
	diag_header.add_child(diag_hint)

	diagnostics = ItemList.new()
	diagnostics.custom_minimum_size.y = 74
	diagnostics.item_selected.connect(_locate)
	diag_box.add_child(diagnostics)

	# 5. Borderless Footer Status Strip
	add_child(HSeparator.new())
	var foot_row := HBoxContainer.new()
	foot_row.add_theme_constant_override("separation", 12)
	add_child(foot_row)

	status = Label.new()
	status.size_flags_horizontal = SIZE_EXPAND_FILL
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	foot_row.add_child(status)

	var shortcuts := Label.new()
	shortcuts.text = I18n.t("shortcuts_hint")
	shortcuts.add_theme_color_override("font_color", _muted_text_color())
	foot_row.add_child(shortcuts)

	# Dialogs
	dialog = EditorFileDialog.new()
	dialog.access = EditorFileDialog.ACCESS_RESOURCES
	dialog.add_filter("*.tres", I18n.t("dlg_filter"))
	dialog.file_selected.connect(_file_chosen)
	add_child(dialog)

	identity = ConfirmationDialog.new()
	identity.title = I18n.t("dlg_id_title")
	name_field = LineEdit.new()
	name_field.placeholder_text = I18n.t("dlg_id_placeholder")
	identity.add_child(name_field)
	identity.confirmed.connect(_create)
	add_child(identity)

	reload_prompt = ConfirmationDialog.new()
	reload_prompt.dialog_text = I18n.t("dlg_reload_text")
	reload_prompt.confirmed.connect(_reload)
	add_child(reload_prompt)

	picker.get_popup().about_to_popup.connect(_catalog)
	if history != null and history.has_signal("history_changed"):
		history.history_changed.connect(_update_history_buttons)
	_catalog()
	refresh()


func _editor_color(name_key: String, fallback: Color) -> Color:
	if has_theme_color(name_key, "Editor"):
		return get_theme_color(name_key, "Editor")
	return fallback


func _muted_text_color() -> Color:
	var c := _editor_color("font_color", Color("#e0e0e0"))
	return Color(c.r, c.g, c.b, 0.65)


func _safe_editor_icon(icon_name: String) -> Texture2D:
	if has_theme_icon(icon_name, "EditorIcons"):
		return get_theme_icon(icon_name, "EditorIcons")
	return null


func _icon_only_btn(parent: Control, btn_name: String, icon_name: String, fallback: String,
		tip: String, action: Callable, no_focus: bool = false) -> Button:
	var item := Button.new()
	item.name = btn_name
	item.flat = true
	item.theme_type_variation = &"FlatButton"
	item.tooltip_text = tip
	if no_focus:
		item.focus_mode = Control.FOCUS_NONE
	var ic := _safe_editor_icon(icon_name)
	if ic != null:
		item.icon = ic
	else:
		item.text = fallback
	item.pressed.connect(action)
	parent.add_child(item)
	return item


func _cta_btn(parent: Control, btn_name: String, title: String, icon_name: String,
		tip: String, action: Callable) -> Button:
	var item := btn(parent, title, action)
	item.name = btn_name
	item.tooltip_text = tip
	var ic := _safe_editor_icon(icon_name)
	if ic != null:
		item.icon = ic
	return item


func _sync_loop_tint() -> void:
	if loop_button == null:
		return
	if play_loop:
		loop_button.add_theme_color_override("icon_pressed_color", _editor_color("accent_color", Color("#6ea8dc")))
	else:
		loop_button.remove_theme_color_override("icon_pressed_color")


func _process(delta: float) -> void:
	if not playing:
		return
	if not is_visible_in_tree() or doc == null or not doc.draft is Def:
		_stop_play()
		return
	var def := doc.draft as Def
	if def.frame_count <= 1:
		_stop_play()
		return
	_play_accum += delta * 60.0 * play_speed
	var steps := int(_play_accum)
	if steps <= 0:
		return
	_play_accum -= float(steps)
	var next := tick + steps
	if next >= def.frame_count:
		if play_loop or def.loop:
			next = next % def.frame_count
		else:
			next = def.frame_count - 1
			_stop_play()
	_seek(next)


func _shortcut_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var focused := get_viewport().gui_get_focus_owner()
	if focused == null or not is_ancestor_of(focused):
		return
	var key := event as InputEventKey
	if key.ctrl_pressed and not key.alt_pressed and key.keycode == KEY_S:
		_save()
		accept_event()
	elif key.keycode == KEY_SPACE and not (focused is LineEdit) and not (focused is TextEdit):
		_toggle_play()
		accept_event()


func btn(parent: Control, title: String, action: Callable) -> Button:
	var item := Button.new()
	item.text = title
	item.pressed.connect(action)
	parent.add_child(item)
	return item


func label(value: String) -> Label:
	var item := Label.new()
	item.text = value
	return item


func _max_frame() -> int:
	var def := doc.draft as Def if doc != null else null
	return maxi(0, def.frame_count - 1) if def != null else 0


func _toggle_play() -> void:
	if doc == null or not doc.draft is Def:
		_stop_play()
		return
	playing = not playing
	_play_accum = 0.0
	if playing and tick >= _max_frame():
		_seek(0)
	_update_play_button()


func _stop_play() -> void:
	if not playing:
		return
	playing = false
	_play_accum = 0.0
	_update_play_button()


func _update_play_button() -> void:
	if play_button == null:
		return
	var ic := _safe_editor_icon("Pause" if playing else "Play")
	if ic != null:
		play_button.icon = ic
		play_button.text = ""
	else:
		play_button.text = "⏸" if playing else "▶"


func _step_frame(delta: int) -> void:
	if doc == null or not doc.draft is Def:
		return
	_seek(clampi(tick + delta, 0, _max_frame()))


func _popup_below(anchor: Control, popup: PopupMenu) -> void:
	var win := get_window()
	var origin: Vector2 = anchor.get_global_rect().position if (win != null and win.is_embedding_subwindows()) else anchor.get_screen_position()
	popup.reset_size()
	popup.popup(Rect2i(Vector2i(origin + Vector2(0.0, anchor.size.y)), Vector2i(1, 1)))


func _open_add_track_menu() -> void:
	if _add_track_popup == null:
		_add_track_popup = PopupMenu.new()
		var kind_entries := [
			["add_event", "Key"],
			["add_attack", "CollisionShape3D"],
			["add_effect", "Timer"],
			["add_window", "Window"],
			["add_spawn", "GPUParticles3D"],
		]
		for idx: int in kind_entries.size():
			var ic := _safe_editor_icon(str(kind_entries[idx][1]))
			if ic != null:
				_add_track_popup.add_icon_item(ic, I18n.t(str(kind_entries[idx][0])), idx)
			else:
				_add_track_popup.add_item(I18n.t(str(kind_entries[idx][0])), idx)
		_add_track_popup.id_pressed.connect(func(id: int) -> void:
			if id >= 0 and id < TRACK_KINDS.size():
				_add(TRACK_KINDS[id]))
		add_child(_add_track_popup)
	_popup_below(add_track_menu, _add_track_popup)


func _open_zoom_menu() -> void:
	if _zoom_popup == null:
		_zoom_popup = PopupMenu.new()
		_zoom_popup.add_radio_check_item(I18n.t("zoom_fit"), 0)
		_zoom_popup.add_radio_check_item("1.5x", 1)
		_zoom_popup.add_radio_check_item("2x", 2)
		_zoom_popup.add_radio_check_item("3x", 3)
		_zoom_popup.id_pressed.connect(_on_zoom_selected)
		add_child(_zoom_popup)
	for i: int in ZOOM_LEVELS.size():
		_zoom_popup.set_item_checked(i, i == _zoom_idx)
	_popup_below(zoom_menu, _zoom_popup)


func _on_zoom_selected(id: int) -> void:
	if id < 0 or id >= ZOOM_LEVELS.size():
		return
	var factor: float = ZOOM_LEVELS[id]
	lanes.set_zoom(factor)
	_sync_zoom_ui(factor)


func _sync_zoom_ui(factor: float) -> void:
	lane_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if factor > 1.01 else ScrollContainer.SCROLL_MODE_DISABLED
	var best_idx := 0
	var best_diff := 999.0
	for i: int in ZOOM_LEVELS.size():
		var diff := absf(float(ZOOM_LEVELS[i]) - factor)
		if diff < best_diff:
			best_diff = diff
			best_idx = i
	_zoom_idx = best_idx
	if _zoom_popup != null:
		for i: int in ZOOM_LEVELS.size():
			_zoom_popup.set_item_checked(i, i == best_idx)


func _return_to_last_behavior() -> void:
	for p: Variant in documents:
		var d: Doc = documents[p]
		if d != null and d.draft == last_def:
			_activate(d)
			return
	if not last_def_path.is_empty():
		open_path(last_def_path)


func _normalize_path(p: String) -> String:
	if p.is_empty():
		return ""
	var out := p
	if out.begins_with("uid://"):
		var uid := ResourceUID.text_to_id(out)
		if uid != ResourceUID.INVALID_ID and ResourceUID.has_id(uid):
			out = ResourceUID.get_id_path(uid)
	return out.simplify_path()


func _catalog() -> void:
	var entries: Array[Dictionary] = []
	_scan("res://", entries)
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return str(a.path) < str(b.path))

	var grouped: Dictionary = {}
	var dirs: Array[String] = []
	for entry: Dictionary in entries:
		var path := str(entry.path)
		var dir := path.get_base_dir().trim_prefix("res://")
		if dir.is_empty():
			dir = "res://"
		if not grouped.has(dir):
			grouped[dir] = []
			dirs.append(dir)
		(grouped[dir] as Array).append(entry)

	picker.clear()
	var anim_ic := _safe_editor_icon("Animation")
	var hurt_ic := _safe_editor_icon("SphereShape3D")
	for dir: String in dirs:
		picker.add_separator(dir)
		for entry: Dictionary in grouped[dir]:
			var path := str(entry.path)
			var is_hurt: bool = bool(entry.is_hurt)
			var cached: Doc = documents.get(path)
			var dirty_prefix := "● " if (cached != null and cached.get_meta("timeline_saved") != cached.get_meta("timeline_version")) else ""
			var short_name := dirty_prefix + path.get_file().get_basename()
			var ic := hurt_ic if is_hurt else anim_ic
			if ic != null:
				picker.add_icon_item(ic, short_name)
			else:
				picker.add_item(short_name)
			var idx := picker.item_count - 1
			picker.set_item_metadata(idx, path)
			picker.set_item_tooltip(idx, path)
	_sync_picker_display()


func _sync_picker_display() -> void:
	if picker == null:
		return
	var anim_ic := _safe_editor_icon("Animation")
	var hurt_ic := _safe_editor_icon("SphereShape3D")
	if doc == null:
		picker.select(-1)
		picker.text = I18n.t("picker_empty")
		if anim_ic != null:
			picker.icon = anim_ic
		picker.tooltip_text = I18n.t("picker_tooltip")
		return
	var dirty: bool = doc.get_meta("timeline_saved") != doc.get_meta("timeline_version")
	var dirty_mark := "● " if dirty else ""
	var is_hurt := doc.draft is Hurt
	var ic := hurt_ic if is_hurt else anim_ic
	var short_name := ""
	if not doc.path.is_empty():
		short_name = doc.path.get_file().get_basename()
	elif doc.draft is Def:
		short_name = str((doc.draft as Def).behavior_id)
	else:
		short_name = I18n.t("new_draft")
	var norm_doc := _normalize_path(doc.path)
	var matched := -1
	if not norm_doc.is_empty():
		for i: int in picker.item_count:
			if picker.is_item_separator(i):
				continue
			if _normalize_path(str(picker.get_item_metadata(i))) == norm_doc:
				matched = i
				break
	if matched >= 0:
		picker.set_item_text(matched, dirty_mark + short_name)
		if ic != null:
			picker.set_item_icon(matched, ic)
		picker.select(matched)
	else:
		picker.select(-1)
		picker.text = dirty_mark + short_name
		if ic != null:
			picker.icon = ic
	var path_display := doc.path if not doc.path.is_empty() else I18n.t("new_draft")
	picker.tooltip_text = path_display + "\n" + I18n.t("picker_tooltip")


func _scan(folder: String, entries: Array[Dictionary]) -> void:
	for file: String in DirAccess.get_files_at(folder):
		if file.get_extension() != "tres":
			continue
		var path := folder.path_join(file)
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			continue
		var head := f.get_buffer(mini(4096, f.get_length())).get_string_from_utf8()
		var is_def := head.contains("/behavior_def.gd") or head.contains("script_class=\"CDBehaviorDef\"")
		var is_hurt := head.contains("/spatial/hurt_region.gd") or head.contains("script_class=\"CDHurtRegion\"")
		if is_def or is_hurt:
			entries.append({"path": path, "is_hurt": is_hurt})
	for sub: String in DirAccess.get_directories_at(folder):
		if not sub.begins_with("."):
			_scan(folder.path_join(sub), entries)


func _choose_resource(i: int) -> void:
	if i < 0 or i >= picker.item_count or picker.is_item_separator(i):
		return
	var path := str(picker.get_item_metadata(i))
	if not path.is_empty():
		open_path(path)


func open_path(path: String) -> void:
	if doc != null and doc.path == path:
		# The same action may now be reached from a different character or graph.
		_bind_context()
		refresh()
		return
	var next: Doc = documents.get(path)
	if next == null:
		next = Doc.new()
		next.open_file(path)
		documents[path] = next
	_activate(next)


func _request_reload() -> void:
	if doc == null or doc.path.is_empty():
		return
	if doc.get_meta("timeline_saved") != doc.get_meta("timeline_version"):
		reload_prompt.popup_centered()
	else:
		_reload()


func _reload() -> void:
	var path := doc.path
	documents.erase(path)
	doc = null
	open_path(path)


func _bind_context() -> void:
	if doc.draft is Hurt:
		return
	var context: Dictionary = graph_context.call(doc.path) if graph_context.is_valid() else {}
	var character_path := str(context.get("character_path", ProjectSettings.get_setting("combat_designer/authoring/character", "")))
	var character := load(character_path) as CDCharacterConfig if ResourceLoader.exists(character_path) else null
	preview.set_rig(character.pose_rig if character != null else null)
	doc.validate_legacy_rules = not graph_rules.is_valid() or not graph_rules.call(doc.path) is Array


func _activate(next: Doc) -> void:
	_stop_play()
	doc = next
	_bind_context()
	selection = 0
	region_index = 0
	tick = 0
	if not doc.has_meta("timeline_version"):
		doc.set_meta("timeline_version", 0)
		doc.set_meta("timeline_saved", 0 if not doc.path.is_empty() else -1)
	_sync_picker_display()
	refresh()


func _request_id(fork: bool) -> void:
	if fork and (doc == null or not doc.draft is Def):
		return
	copy_mode = fork
	identity.title = I18n.t("dlg_fork_title") if fork else I18n.t("dlg_new_title")
	name_field.text = (str((doc.draft as Def).behavior_id) + "_copy") if fork else ""
	identity.popup_centered(Vector2i(360, 115))
	name_field.grab_focus()


func _create() -> void:
	var id := StringName(name_field.text.strip_edges())
	if id == &"":
		_set_status(I18n.t("st_fill_id"), _editor_color("error_color", Color("#d96b6b")))
		return
	var next := Doc.new()
	next.new_behavior(id)
	if copy_mode:
		var copied: Resource = doc.fork_behavior(id)
		if copied == null:
			_set_status(I18n.localize_issue(doc.error_message), _editor_color("error_color", Color("#d96b6b")))
			return
		next.apply_snapshot(copied)
	_activate(next)
	_save()


func _open_dialog() -> void:
	dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	dialog.popup_file_dialog()


func _file_chosen(path: String) -> void:
	if dialog.file_mode == EditorFileDialog.FILE_MODE_OPEN_FILE:
		open_path(path)
	else:
		_write(path)


func _save() -> void:
	if doc == null:
		return
	if _blocked():
		return
	if doc.path.is_empty():
		dialog.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
		dialog.current_file = str(doc.draft.get("behavior_id")).validate_filename() + ".tres"
		dialog.popup_file_dialog()
	else:
		_write(doc.path)


func _write(path: String) -> void:
	if graph_validation.is_valid() and doc.draft is Def:
		var graph_problem := str(graph_validation.call(path, doc.draft))
		if not graph_problem.is_empty():
			_set_status(graph_problem, _editor_color("error_color", Color("#d96b6b")))
			return
	if doc.path != path and FileAccess.file_exists(path):
		_set_status(I18n.t("st_unused_path"), _editor_color("error_color", Color("#d96b6b")))
		return
	if not doc.save_file(path):
		_set_status(I18n.localize_issue(doc.error_message), _editor_color("error_color", Color("#d96b6b")))
		return
	doc.set_meta("timeline_saved", doc.get_meta("timeline_version"))
	documents[path] = doc
	EditorInterface.get_resource_filesystem().update_file(path)
	behavior_saved.emit(path)
	_catalog()
	refresh()
	_set_status(I18n.t("st_saved", [path]), _editor_color("success_color", Color("#7ac789")))


func _blocked() -> bool:
	for issue: Dictionary in doc.diagnostics():
		if issue.severity == "error":
			refresh()
			_set_status(I18n.t("st_fix_diag"), _editor_color("error_color", Color("#d96b6b")))
			return true
	return false


func trial_request() -> Dictionary:
	var request := {"resource_path":doc.path, "project_path":ProjectSettings.globalize_path("res://")}
	if doc.draft is Hurt:
		if doc.draft.reference_mode != 0:
			request["reference_path"] = last_def_path
			if preview.pose_rig != null:
				request["rig_path"] = preview.pose_rig.resource_path
	elif graph_context.is_valid():
		request.merge(graph_context.call(doc.path))
	return request


func _hurt_trial_error(hurt: Hurt) -> String:
	if hurt.reference_mode == 0:
		return ""
	if last_def == null or last_def_path.is_empty() or not ResourceLoader.exists(last_def_path):
		return "请先选择已保存的受击参考行为"
	var target := documents.get(last_def_path) as Doc
	if target != null:
		if target.get_meta("timeline_version") != target.get_meta("timeline_saved"):
			return "请先保存受击参考行为"
		var problem := target.saved_test_error()
		if not problem.is_empty():
			return problem
	if hurt.reference_mode == 1 and (preview.pose_rig == null or preview.pose_rig.resource_path.is_empty()):
		return "请先选择已保存的受击角色骨骼映射"
	return hurt.binding_error(last_def, preview.pose_rig)


func _retest() -> void:
	if doc == null or _blocked():
		return
	if doc.path.is_empty() or doc.get_meta("timeline_saved") != doc.get_meta("timeline_version"):
		_set_status(I18n.t("st_save_first"), _editor_color("warning_color", Color("#d9b45b")))
		return
	var problem: String = doc.saved_test_error()
	if problem.is_empty() and doc.draft is Hurt:
		problem = _hurt_trial_error(doc.draft)
	if problem.is_empty() and graph_test_error.is_valid():
		problem = str(graph_test_error.call(doc.path))
	if not problem.is_empty():
		_set_status(I18n.localize_issue(problem), _editor_color("error_color", Color("#d96b6b")))
		return
	var scene := str(ProjectSettings.get_setting("combat_designer/authoring/test_scene", ""))
	if not ResourceLoader.exists(scene):
		_set_status(I18n.t("st_no_test_scene"), _editor_color("error_color", Color("#d96b6b")))
		return
	var f := FileAccess.open("user://combat_designer_timeline_request.json", FileAccess.WRITE)
	if f == null:
		_set_status(I18n.t("st_req_fail"), _editor_color("error_color", Color("#d96b6b")))
		return
	f.store_string(JSON.stringify(trial_request()))
	f.close()
	if EditorInterface.is_playing_scene():
		EditorInterface.stop_playing_scene()
		await get_tree().process_frame
	EditorInterface.play_custom_scene(scene)
	_set_status(I18n.t("st_test_started", [doc.path]), _editor_color("success_color", Color("#7ac789")))


func _history_key(redo: bool) -> void:
	_stop_play()
	if lanes.is_visible_in_tree():
		lanes.grab_focus()
	elif is_inside_tree():
		grab_focus()
	for pressed: bool in [true, false]:
		var key := InputEventKey.new()
		key.keycode = KEY_Z
		key.ctrl_pressed = true
		key.shift_pressed = redo
		key.pressed = pressed
		Input.parse_input_event(key)


func commit(title: String, after: Resource) -> void:
	stamp += 1
	history.create_action(I18n.t("act_prefix") + title, UndoRedo.MERGE_DISABLE, doc, false, false)
	history.add_do_method(self, "_apply", doc, after, stamp)
	history.add_undo_method(self, "_apply", doc, doc.snapshot(), int(doc.get_meta("timeline_version")))
	history.commit_action()


func _apply(target: Doc, value: Resource, version: int) -> void:
	target.apply_snapshot(value)
	target.set_meta("timeline_version", version)
	if doc == target:
		refresh()


func _seek(frame: int) -> void:
	tick = frame
	refresh(false)


func _select(index: int) -> void:
	if selection != index:
		selection = index
		region_index = 0
	fields.show_panel(1)
	refresh()


func _interval(index: int, first: int, last: int) -> void:
	var value := doc.snapshot() as Def
	var track := value.tracks[index] as Track
	if track == null or not track.is_built_in():
		_set_status(I18n.t("st_ext_track"), _editor_color("warning_color", Color("#d9b45b")))
		return
	track.start_frame = first
	track.end_frame = last
	commit(I18n.t("act_interval"), value)


func _add(kind: StringName) -> void:
	if doc == null or not doc.draft is Def:
		return
	var value := doc.snapshot() as Def
	var track := Track.new()
	track.kind = kind
	var id := 1
	while true:
		track.track_id = StringName("%s_%d" % [kind, id])
		if value.tracks.all(func(x: Resource) -> bool: return x == null or x.get("track_id") != track.track_id):
			break
		id += 1
	if kind == &"spawn":
		track.skill = Track.Skill.new()
		track.skill.skill_id = StringName("%s_%s" % [value.behavior_id,track.track_id])
		var area := Region.new()
		area.offset = Vector3.ZERO
		area.sweep = true
		area.radius = 0.22
		track.skill.regions.append(area)
	track.start_frame = tick
	track.end_frame = mini(value.frame_count, tick + 1)
	value.tracks.append(track)
	selection = value.tracks.size() - 1
	fields.show_panel(1)
	commit(I18n.t("act_add_track"), value)


func _delete() -> void:
	if doc == null or not doc.draft is Def:
		return
	var value := doc.snapshot() as Def
	if selection < 0 or selection >= value.tracks.size():
		return
	value.tracks.remove_at(selection)
	commit(I18n.t("act_del_track"), value)


func _reorder(direction: int) -> void:
	if doc == null or not doc.draft is Def:
		return
	var value := doc.snapshot() as Def
	var next := selection + direction
	if selection < 0 or next < 0 or next >= value.tracks.size():
		return
	var track := value.tracks[selection]
	value.tracks.remove_at(selection)
	value.tracks.insert(next, track)
	selection = next
	commit(I18n.t("act_reorder"), value)


func _set_status(message: String, color: Color = Color.TRANSPARENT) -> void:
	if status == null:
		return
	status.text = message
	status.tooltip_text = message
	if color == Color.TRANSPARENT:
		status.remove_theme_color_override("font_color")
	else:
		status.add_theme_color_override("font_color", color)


func _selected_preview_ids(def: Def) -> Array[StringName]:
	var track_id := &""
	var region_id := &""
	if def != null and selection >= 0 and selection < def.tracks.size():
		var t := def.tracks[selection] as Track
		if t != null:
			track_id = t.track_id
			if t.kind == &"attack" and region_index >= 0 and region_index < t.regions.size():
				var r := t.regions[region_index] as Region
				if r != null:
					region_id = r.region_id
	return [track_id, region_id]


func _update_history_buttons() -> void:
	if undo_button == null or redo_button == null:
		return
	if history == null or doc == null:
		undo_button.disabled = true
		redo_button.disabled = true
		return
	var hid := history.get_object_history_id(doc)
	var ur := history.get_history_undo_redo(hid)
	if ur == null:
		undo_button.disabled = true
		redo_button.disabled = true
		return
	undo_button.disabled = not ur.has_undo()
	redo_button.disabled = not ur.has_redo()
	undo_button.tooltip_text = I18n.t("undo_tip_named", [ur.get_current_action_name()]) if ur.has_undo() else I18n.t("undo_tip_empty")
	redo_button.tooltip_text = I18n.t("redo_tip") if ur.has_redo() else I18n.t("redo_tip_empty")


func refresh(rebuild: bool = true) -> void:
	if lanes == null:
		return
	var def := doc.draft as Def if doc != null else null
	var is_hurt := doc != null and doc.draft is Hurt
	if def != null:
		last_def = def
		last_def_path = doc.path
		selection = clampi(selection, 0, def.tracks.size() - 1) if not def.tracks.is_empty() else -1
		tick = clampi(tick, 0, maxi(0, def.frame_count - 1))
	elif is_hurt:
		last_hurt = doc.draft as Hurt

	cursor.max_value = maxi(0, def.frame_count - 1) if def != null else 0
	cursor.set_value_no_signal(tick)
	cursor.tooltip_text = I18n.t("cursor_tip", [float(tick) / 60.0])
	if frame_readout != null:
		if def != null:
			frame_readout.text = "/ %d" % maxi(0, def.frame_count - 1)
			frame_readout.tooltip_text = cursor.tooltip_text
		else:
			frame_readout.text = ""
			frame_readout.tooltip_text = ""

	var sel_ids := _selected_preview_ids(last_def if doc != null and doc.draft != null else null)
	preview.show_frame(
		last_def if doc != null and doc.draft != null else null,
		tick,
		last_hurt if doc != null and doc.draft != null else null,
		sel_ids[0],
		sel_ids[1]
	)
	fields.update_cursor(tick)

	if not rebuild:
		lanes.set_data(def, selection, tick, issues)
		return

	timeline_box.visible = not is_hurt

	var dirty: bool = doc != null and doc.get_meta("timeline_saved") != doc.get_meta("timeline_version")
	var error_count := 0
	var warn_count := 0
	var err_col := _editor_color("error_color", Color("#d96b6b"))
	var warn_col := _editor_color("warning_color", Color("#d9b45b"))
	issues.clear()
	diagnostics.clear()
	if doc != null:
		issues = doc.diagnostics()
		if dirty and def != null and graph_issues.is_valid():
			issues.append_array(graph_issues.call(doc.path, def))
		var err_icon := _safe_editor_icon("StatusError")
		var warn_icon := _safe_editor_icon("StatusWarning")
		for issue: Dictionary in issues:
			var is_err: bool = issue.severity == "error"
			if is_err:
				error_count += 1
			else:
				warn_count += 1
			var sev_text := I18n.t("sev_error") if is_err else I18n.t("sev_warn")
			var msg_text := I18n.localize_issue(str(issue.message))
			var idx := diagnostics.add_item("%s · %s · %s" % [sev_text, issue.field, msg_text], err_icon if is_err else warn_icon)
			diagnostics.set_item_custom_fg_color(idx, err_col if is_err else warn_col)
			diagnostics.set_item_tooltip(idx, doc.path + "\n" + str(issue))

	lanes.set_data(def, selection, tick, issues)

	diag_box.visible = not issues.is_empty()
	if diag_box.visible:
		var parts := PackedStringArray()
		if error_count > 0:
			parts.append(I18n.t("diag_errors", [error_count]))
		if warn_count > 0:
			parts.append(I18n.t("diag_warnings", [warn_count]))
		diag_summary.text = I18n.t("diag_prefix") + " · ".join(parts)
		diag_summary.add_theme_color_override("font_color", err_col if error_count > 0 else warn_col)
		var row_h := maxi(28, get_theme_default_font_size() + 18)
		diagnostics.custom_minimum_size.y = clampi(issues.size() * row_h + 10, row_h + 10, 152)

	var path_display := doc.path if (doc != null and not doc.path.is_empty()) else I18n.t("new_draft")
	var dirty_mark := "● " if dirty else ""
	if is_hurt:
		var hurt_res := doc.draft as Hurt
		info.text = dirty_mark + I18n.t("meta_hurt", [hurt_res.part, hurt_res.radius])
		info.tooltip_text = I18n.t("meta_hurt_tip", [path_display, hurt_res.part, hurt_res.radius])
		_return_def_button.visible = last_def != null
		if last_def != null:
			_return_def_button.tooltip_text = I18n.t("return_behavior_tip", [last_def.behavior_id])
	elif def != null:
		var track_word := I18n.t("word_track_one" if def.tracks.size() == 1 else "word_track_many")
		info.text = dirty_mark + I18n.t("meta_behavior", [def.frame_count, float(def.frame_count) / 60.0, def.tracks.size(), track_word, def.motion_distance])
		info.tooltip_text = I18n.t("meta_behavior_tip", [path_display, def.frame_count, float(def.frame_count) / 60.0, def.tracks.size(), def.transitions.size(), def.motion_distance])
		_return_def_button.visible = false
	else:
		info.text = I18n.t("select_prompt")
		info.tooltip_text = info.text
		_return_def_button.visible = false
	_sync_picker_display()

	if error_count > 0:
		_set_status(I18n.t("st_diag_count", [error_count]), err_col)
	elif dirty:
		_set_status(I18n.t("st_dirty"), warn_col)
	elif doc != null:
		_set_status(I18n.t("st_ready"), _muted_text_color())
	else:
		_set_status("")

	save_button.disabled = doc == null
	test_button.disabled = doc == null
	reload_button.disabled = doc == null or doc.path.is_empty()
	fork_button.disabled = def == null
	add_track_menu.disabled = def == null
	delete_track_button.disabled = def == null or selection < 0 or selection >= def.tracks.size()
	move_up_button.disabled = def == null or selection <= 0
	move_down_button.disabled = def == null or selection < 0 or selection >= def.tracks.size() - 1
	_update_history_buttons()
	_update_history_buttons.call_deferred()
	_update_play_button()

	if dirty:
		save_button.add_theme_color_override("icon_normal_color", _editor_color("accent_color", Color("#6ea8dc")))
	else:
		save_button.remove_theme_color_override("icon_normal_color")

	fields.request_rebuild()


func _locate(i: int) -> void:
	var issue := issues[i]
	if issue.has("graph_path"):
		graph_issue_requested.emit(issue)
		return
	var def := doc.draft as Def
	var field_name := str(issue.get("field", ""))
	var matched_track := false
	if def != null:
		for n: int in def.tracks.size():
			var track := def.tracks[n] as Track
			if track != null and track.track_id == StringName(issue.track_id):
				matched_track = true
				_select(n)
				_seek(track.start_frame)
				break
		if field_name.contains("animation"):
			fields.reveal_section("anim", 0)
		elif field_name.contains("motion_local_direction"):
			fields.reveal_section("direction", 2)
		elif field_name.contains("motion"):
			fields.reveal_section("curve", 2)
		elif matched_track or field_name.begins_with("tracks["):
			fields.reveal_section("track_meta", 1)
			if field_name.contains(".regions["):
				var r_start := field_name.find(".regions[") + 9
				var r_end := field_name.find("]", r_start)
				if r_end > r_start:
					region_index = int(field_name.substr(r_start, r_end - r_start))
				fields.reveal_section("regions", 1)
				if field_name.contains("yaw"):
					fields.reveal_section("sweep", 1)
				if field_name.contains("knockback") or field_name.contains("damage") or field_name.contains("freeze"):
					fields.reveal_section("hit", 1)
				if field_name.contains(".camera_impulse."):
					fields.reveal_section("camera", 1)
				refresh()
		elif field_name.contains("transitions") or not StringName(issue.get("rule_id", &"")).is_empty():
			fields.reveal_section("rules", 0)
		else:
			fields.reveal_section("basic", 0)
	_set_status(
		"%s · %s · %s · %s" % [doc.path, str(issue.get("rule_id", "")), issue.field, I18n.localize_issue(str(issue.message))],
		_editor_color("error_color", Color("#d96b6b")) if issue.severity == "error" else _editor_color("warning_color", Color("#d9b45b"))
	)

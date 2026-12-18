@tool
extends VBoxContainer
## Passive presentation scene with its own World3D. A project can supply a
## Node3D script implementing build(is_player) and preview_pose(definition, frame).

const Def = preload("res://addons/combat_designer/behavior_def.gd")
const Track = preload("res://addons/combat_designer/behavior_track.gd")
const Impulse = preload("../camera_impulse.gd")
const Region = preload("res://addons/combat_designer/spatial/attack_region.gd")
const Hurt = preload("res://addons/combat_designer/spatial/hurt_region.gd")
const Rig = preload("../spatial/pose_rig.gd")
const I18n = preload("res://addons/combat_designer/editor/timeline_i18n.gd")

const ATTACK_COLOR := Color("#df8554")
const ATTACK_SELECTED_COLOR := Color("#f2bc8a")
const ATTACK_GHOST_COLOR := Color("#df855450")
const HURT_COLOR := Color("#6ea4e8")
const PATH_COLOR := Color("#5eb8b4")
const CURSOR_MARKER_COLOR := Color("#e0cb8d")
const SWEEP_TRAIL_COLOR := Color("#e8b080a0")

const DEFAULT_HEADING := 1.95
const DEFAULT_PITCH := 0.32
const DEFAULT_ZOOM := 1.0

var viewport: SubViewport
var view_camera: Camera3D
var model: Node3D
var pose_rig: Rig
var _sampler: RefCounted
var _mount_warning := ""
var recorded_motion := PackedVector3Array()
var recorded_behavior: StringName
var _capture_dialog: EditorFileDialog
var status: Label
var _lines := ImmediateMesh.new()
var _material := StandardMaterial3D.new()
var _floor_lines := ImmediateMesh.new()
var _grid_mesh: MeshInstance3D
var _sphere_root: Node3D
var _sphere_mesh := SphereMesh.new()
var _attack_fill_mat := StandardMaterial3D.new()
var _attack_selected_fill_mat := StandardMaterial3D.new()
var _hurt_fill_mat := StandardMaterial3D.new()

var _definition: Def
var _hurt: Hurt
var _frame := 0
var _selected_track := &""
var _selected_region := &""
var _anchor_row: HBoxContainer
var _anchor_toggle: Button
var _anchor_step: HSlider
var _anchor_time: Label
var _pair_row := HBoxContainer.new()
var _pair_choice := OptionButton.new()
var _pair_step := HSlider.new()
var _pair_time := Label.new()
var _samples: Array[Dictionary] = []
var _recorded := false
var _heading := DEFAULT_HEADING
var _pitch := DEFAULT_PITCH
var _zoom := DEFAULT_ZOOM
var _pan_offset := Vector3.ZERO
var _focus := Vector3.UP * 0.9
var _extent := 1.2
var _pose_state: Dictionary = {}
var _visible_areas: Array[Dictionary] = []
var _target_area: Dictionary = {}
var _endpoint := Vector3.ZERO

var _active_preset := 0
var _show_attack := true
var _show_hurt := true
var _show_path := true
var _show_grid := true
var _show_ghost_selected := false
var _view_btn: Button
var _overlay_btn: Button
var _view_popup: PopupMenu
var _overlay_popup: PopupMenu
var _redraw_frames := 0
var _impulse: Impulse
var _impulse_elapsed := 0.0
var _impulse_axis := Vector2.ZERO
var _connected_window: Window


func _ready() -> void:
	set_process(false)
	add_theme_constant_override("separation", 3)

	# Borderless compact icon toolbar + inline telemetry readout.
	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 2)
	add_child(toolbar)

	_view_btn = Button.new()
	_view_btn.name = "ViewMenu"
	_view_btn.flat = true
	_view_btn.theme_type_variation = &"FlatButton"
	_view_btn.focus_mode = Control.FOCUS_NONE
	_view_btn.tooltip_text = I18n.t("view_menu_tip")
	_apply_icon_or_text(_view_btn, "Camera3D", "View")
	_view_btn.pressed.connect(_open_view_menu)
	toolbar.add_child(_view_btn)

	_overlay_btn = Button.new()
	_overlay_btn.name = "OverlayMenu"
	_overlay_btn.flat = true
	_overlay_btn.theme_type_variation = &"FlatButton"
	_overlay_btn.focus_mode = Control.FOCUS_NONE
	_overlay_btn.tooltip_text = I18n.t("overlay_menu_tip")
	_apply_icon_or_text(_overlay_btn, "GuiVisibilityVisible", "Layers")
	_overlay_btn.pressed.connect(_open_overlay_menu)
	toolbar.add_child(_overlay_btn)

	var reset_btn := Button.new()
	reset_btn.name = "ResetCameraButton"
	reset_btn.flat = true
	reset_btn.theme_type_variation = &"FlatButton"
	reset_btn.focus_mode = Control.FOCUS_NONE
	reset_btn.tooltip_text = I18n.t("reset_cam_tip")
	_apply_icon_or_text(reset_btn, "RotateLeft", "Reset")
	reset_btn.pressed.connect(_reset_camera)
	toolbar.add_child(reset_btn)

	var capture_button := Button.new()
	capture_button.text = "实测轨迹"
	capture_button.tooltip_text = "打开 F8 录制的 steps.jsonl，对照当前招式预期（青色）与实际运动（绿色）"
	capture_button.pressed.connect(_open_capture)
	toolbar.add_child(capture_button)

	status = Label.new()
	status.size_flags_horizontal = SIZE_EXPAND_FILL
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if has_theme_color("font_color", "Editor"):
		var fc := get_theme_color("font_color", "Editor")
		status.add_theme_color_override("font_color", Color(fc.r, fc.g, fc.b, 0.72))
	toolbar.add_child(status)

	# The effect may outlive its triggering window or even the whole action.
	# Scrub it separately, keeping the behavior cursor and draft untouched.
	_anchor_row = HBoxContainer.new()
	add_child(_anchor_row)
	_anchor_toggle = Button.new()
	_anchor_toggle.name = "AnchorPreview"
	_anchor_toggle.text = I18n.t("anchor_preview")
	_anchor_toggle.toggle_mode = true
	_anchor_toggle.toggled.connect(func(_active: bool) -> void: _refresh())
	_anchor_row.add_child(_anchor_toggle)
	_anchor_step = HSlider.new()
	_anchor_step.name = "AnchorStep"
	_anchor_step.size_flags_horizontal = SIZE_EXPAND_FILL
	_anchor_step.value_changed.connect(func(_age: float) -> void: _refresh())
	_anchor_row.add_child(_anchor_step)
	_anchor_time = Label.new()
	_anchor_row.add_child(_anchor_time)
	_anchor_row.hide()

	# A paired reference uses its own clock. Editing a behavior or
	# inspecting collision shapes still uses the primary frame cursor.
	add_child(_pair_row)
	_pair_row.hide()
	_pair_choice.name = "PairChoice"
	_pair_choice.tooltip_text = I18n.t("pair_tip")
	_pair_choice.item_selected.connect(func(_index: int) -> void:
		_samples.clear()
		if _recorded and _index == 0:
			_recorded = false
			_pair_choice.clear()
		_refresh())
	_pair_choice.fit_to_longest_item = false
	_pair_choice.custom_minimum_size.x = 155
	_pair_row.add_child(_pair_choice)
	_pair_step.name = "PairStep"
	_pair_step.size_flags_horizontal = SIZE_EXPAND_FILL
	_pair_step.value_changed.connect(func(_step: float) -> void: _refresh())
	_pair_row.add_child(_pair_step)
	_pair_row.add_child(_pair_time)

	# Single crisp 1px border directly on the 3D canvas (no outer wrapper box).
	var stage_frame := PanelContainer.new()
	stage_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var stage_st := StyleBoxFlat.new()
	stage_st.bg_color = Color("#232528")
	stage_st.border_color = Color(1, 1, 1, 0.12)
	stage_st.set_border_width_all(1)
	stage_st.set_corner_radius_all(2)
	stage_frame.add_theme_stylebox_override("panel", stage_st)
	add_child(stage_frame)

	var container := SubViewportContainer.new()
	container.custom_minimum_size = Vector2(260, 200)
	container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_STOP
	container.tooltip_text = I18n.t("viewport_nav_tip")
	container.gui_input.connect(_navigate)
	container.resized.connect(_request_render.bind(3))
	container.visibility_changed.connect(_request_render.bind(3))
	stage_frame.add_child(container)

	viewport = SubViewport.new()
	viewport.world_3d = World3D.new()
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	viewport.size_changed.connect(_request_render.bind(3))
	container.add_child(viewport)

	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#232528")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#e0e4eb")
	environment.ambient_light_energy = 0.80
	viewport.world_3d.environment = environment

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -28, 0)
	sun.light_energy = 1.4
	viewport.add_child(sun)

	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-18, 148, 0)
	rim.light_color = Color("#b8c8dc")
	rim.light_energy = 0.40
	viewport.add_child(rim)

	view_camera = Camera3D.new()
	view_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	viewport.add_child(view_camera)
	view_camera.current = true

	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.vertex_color_use_as_albedo = true
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	_sphere_mesh.radius = 1.0
	_sphere_mesh.height = 2.0
	_sphere_mesh.radial_segments = 24
	_sphere_mesh.rings = 14

	_configure_fill_material(_attack_fill_mat, Color(ATTACK_COLOR.r, ATTACK_COLOR.g, ATTACK_COLOR.b, 0.16))
	_configure_fill_material(_attack_selected_fill_mat, Color(ATTACK_SELECTED_COLOR.r, ATTACK_SELECTED_COLOR.g, ATTACK_SELECTED_COLOR.b, 0.23))
	_configure_fill_material(_hurt_fill_mat, Color(HURT_COLOR.r, HURT_COLOR.g, HURT_COLOR.b, 0.16))

	_grid_mesh = MeshInstance3D.new()
	_grid_mesh.mesh = _floor_lines
	viewport.add_child(_grid_mesh)

	var wire := MeshInstance3D.new()
	wire.mesh = _lines
	viewport.add_child(wire)

	_sphere_root = Node3D.new()
	viewport.add_child(_sphere_root)

	_build_floor_grid()

	var path := String(ProjectSettings.get_setting("combat_designer/authoring/preview_adapter", ""))
	if not path.is_empty() and ResourceLoader.exists(path):
		var script := load(path) as Script
		if script != null and script.can_instantiate() and (not Engine.is_editor_hint() or script.is_tool()):
			model = script.new() as Node3D
			if model != null:
				viewport.add_child(model)
				if model.has_method("build"):
					model.call("build", true)

	_update_camera()
	_refresh()


func _enter_tree() -> void:
	_sync_window_signal()
	_request_render(3)


func _exit_tree() -> void:
	if is_instance_valid(_connected_window) and _connected_window.size_changed.is_connected(_on_window_resized):
		_connected_window.size_changed.disconnect(_on_window_resized)
	_connected_window = null


func _sync_window_signal() -> void:
	var win := get_window()
	if win == _connected_window:
		return
	if is_instance_valid(_connected_window) and _connected_window.size_changed.is_connected(_on_window_resized):
		_connected_window.size_changed.disconnect(_on_window_resized)
	_connected_window = win
	if is_instance_valid(_connected_window) and not _connected_window.size_changed.is_connected(_on_window_resized):
		_connected_window.size_changed.connect(_on_window_resized)


func _on_window_resized() -> void:
	_request_render(4)


func _request_render(frames: int = 2) -> void:
	if viewport == null:
		return
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_redraw_frames = maxi(_redraw_frames, frames)
	set_process(true)


func _process(delta: float) -> void:
	if viewport == null:
		set_process(false)
		return
	if not is_visible_in_tree():
		stop_impulse()
		set_process(false)
		return
	if viewport.size.x <= 0 or viewport.size.y <= 0:
		return
	if _impulse != null:
		# The first delta belongs to the editor frame preceding the click.
		_impulse_elapsed = 0.0 if _impulse_elapsed < 0.0 else _impulse_elapsed + delta
		_sample_impulse(floori(_impulse_elapsed * 60.0))
	if _redraw_frames > 0:
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		_redraw_frames -= 1
	if _redraw_frames <= 0:
		set_process(false)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_RESIZED, NOTIFICATION_VISIBILITY_CHANGED, NOTIFICATION_WM_WINDOW_FOCUS_IN, NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_THEME_CHANGED]:
		_sync_window_signal()
		_request_render(3)


func _apply_icon_or_text(button: Button, icon_name: String, fallback: String) -> void:
	if has_theme_icon(icon_name, "EditorIcons"):
		button.icon = get_theme_icon(icon_name, "EditorIcons")
		button.text = ""
	else:
		button.text = fallback


func _popup_below(anchor: Control, popup: PopupMenu) -> void:
	var win := get_window()
	var origin: Vector2 = anchor.get_global_rect().position if (win != null and win.is_embedding_subwindows()) else anchor.get_screen_position()
	popup.reset_size()
	popup.popup(Rect2i(Vector2i(origin + Vector2(0.0, anchor.size.y)), Vector2i(1, 1)))


func _open_view_menu() -> void:
	if _view_popup == null:
		_view_popup = PopupMenu.new()
		_view_popup.add_radio_check_item(I18n.t("view_iso"), 0)
		_view_popup.add_radio_check_item(I18n.t("view_front"), 1)
		_view_popup.add_radio_check_item(I18n.t("view_side"), 2)
		_view_popup.add_radio_check_item(I18n.t("view_top"), 3)
		_view_popup.add_separator()
		_view_popup.add_item(I18n.t("view_reset"), 4)
		_view_popup.id_pressed.connect(_on_view_preset)
		add_child(_view_popup)
	for i: int in 4:
		_view_popup.set_item_checked(i, i == _active_preset)
	_popup_below(_view_btn, _view_popup)


func _open_overlay_menu() -> void:
	if _overlay_popup == null:
		_overlay_popup = PopupMenu.new()
		_overlay_popup.hide_on_checkable_item_selection = false
		_overlay_popup.add_check_item(I18n.t("ov_attack"), 0)
		_overlay_popup.add_check_item(I18n.t("ov_hurt"), 1)
		_overlay_popup.add_check_item(I18n.t("ov_path"), 2)
		_overlay_popup.add_check_item(I18n.t("ov_grid"), 3)
		_overlay_popup.add_separator()
		_overlay_popup.add_check_item(I18n.t("ov_ghost"), 4)
		_overlay_popup.id_pressed.connect(_on_overlay_toggle)
		add_child(_overlay_popup)
	_overlay_popup.set_item_checked(0, _show_attack)
	_overlay_popup.set_item_checked(1, _show_hurt)
	_overlay_popup.set_item_checked(2, _show_path)
	_overlay_popup.set_item_checked(3, _show_grid)
	_overlay_popup.set_item_checked(5, _show_ghost_selected)
	_popup_below(_overlay_btn, _overlay_popup)


func _on_view_preset(id: int) -> void:
	match id:
		0:
			_heading = DEFAULT_HEADING
			_pitch = DEFAULT_PITCH
			_set_view_radio(0)
		1:
			_heading = PI
			_pitch = 0.14
			_set_view_radio(1)
		2:
			_heading = PI * 0.5
			_pitch = 0.12
			_set_view_radio(2)
		3:
			_heading = PI
			_pitch = 1.38
			_set_view_radio(3)
		4:
			_reset_camera()
			return
	_update_camera()
	_request_render(2)


func _set_view_radio(selected_id: int) -> void:
	_active_preset = selected_id
	if _view_popup != null:
		for i: int in 4:
			_view_popup.set_item_checked(i, i == selected_id)


func _on_overlay_toggle(id: int) -> void:
	if _overlay_popup == null:
		return
	var idx := _overlay_popup.get_item_index(id)
	var checked := not _overlay_popup.is_item_checked(idx)
	_overlay_popup.set_item_checked(idx, checked)
	match id:
		0:
			_show_attack = checked
			_refresh()
		1:
			_show_hurt = checked
			_refresh()
		2:
			_show_path = checked
			_refresh()
		3:
			_show_grid = checked
			if _grid_mesh != null:
				_grid_mesh.visible = checked
			_request_render(2)
		4:
			_show_ghost_selected = checked
			_refresh()


func _configure_fill_material(mat: StandardMaterial3D, col: Color) -> void:
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = col
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_BACK


func _reset_camera() -> void:
	_heading = DEFAULT_HEADING
	_pitch = DEFAULT_PITCH
	_zoom = DEFAULT_ZOOM
	_pan_offset = Vector3.ZERO
	_set_view_radio(0)
	_update_camera()
	_request_render(2)


func _build_floor_grid() -> void:
	_floor_lines.clear_surfaces()
	_floor_lines.surface_begin(Mesh.PRIMITIVE_LINES, _material)
	for tick: int in range(-8, 9):
		var offset := tick * 0.5
		var is_major := (tick % 2 == 0)
		var col := Color("#45484d") if is_major else Color("#33363b")
		if tick == 0:
			_floor_lines.surface_set_color(Color("#7c4d50"))
			_floor_lines.surface_add_vertex(Vector3(-4, 0.002, 0))
			_floor_lines.surface_add_vertex(Vector3(4, 0.002, 0))
			_floor_lines.surface_set_color(Color("#4c7c79"))
			_floor_lines.surface_add_vertex(Vector3(0, 0.002, -4))
			_floor_lines.surface_add_vertex(Vector3(0, 0.002, 4))
		else:
			_floor_lines.surface_set_color(col)
			_floor_lines.surface_add_vertex(Vector3(offset, 0, -4))
			_floor_lines.surface_add_vertex(Vector3(offset, 0, 4))
			_floor_lines.surface_add_vertex(Vector3(-4, 0, offset))
			_floor_lines.surface_add_vertex(Vector3(4, 0, offset))
	_floor_lines.surface_end()


func _clear_spheres() -> void:
	if _sphere_root == null:
		return
	for child: Node in _sphere_root.get_children():
		_sphere_root.remove_child(child)
		child.queue_free()


func _add_volume_sphere(center: Vector3, radius: float, mat: Material) -> void:
	if _sphere_root == null or radius <= 0.0:
		return
	var mesh_node := MeshInstance3D.new()
	mesh_node.mesh = _sphere_mesh
	mesh_node.material_override = mat
	mesh_node.position = center
	mesh_node.scale = Vector3.ONE * radius
	_sphere_root.add_child(mesh_node)


func show_frame(definition: Def, frame: int, target_hurt: Resource = null,
		selected_track: StringName = &"", selected_region: StringName = &"") -> void:
	_samples.clear()
	if definition == null or _definition == null or definition.behavior_id != _definition.behavior_id \
			or frame != _frame or selected_track != _selected_track:
		_recorded = false
		_pair_choice.clear()
		_pair_step.set_value_no_signal(0.)
	if _anchor_toggle and (definition == null or _definition == null or definition.behavior_id != _definition.behavior_id
			or selected_track != _selected_track or frame != _frame):
		_anchor_toggle.set_pressed_no_signal(false)
	_definition = definition
	_hurt = target_hurt as Hurt
	_selected_track = selected_track
	_selected_region = selected_region
	_frame = clampi(frame, 0, maxi(0, definition.frame_count - 1)) if definition != null else 0
	if status != null:
		_refresh()


func set_rig(value: Rig) -> void:
	if pose_rig != value:
		pose_rig = value
		_sampler = value.create_sampler() if value != null else null


func _open_capture() -> void:
	if _definition == null:
		return
	if _capture_dialog == null:
		_capture_dialog = EditorFileDialog.new()
		_capture_dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
		_capture_dialog.access = EditorFileDialog.ACCESS_FILESYSTEM
		_capture_dialog.add_filter("*.jsonl", "逐步实战记录")
		add_child(_capture_dialog)
		_capture_dialog.file_selected.connect(load_capture)
	_capture_dialog.popup_centered_ratio(0.6)


func load_capture(path: String) -> void:
	if _definition == null:
		return
	recorded_behavior = _definition.behavior_id
	recorded_motion = preload("movement_capture.gd").read(path, recorded_behavior)
	_refresh()
	if recorded_motion.is_empty():
		status.text = "记录中没有从第 0 帧开始的该招式运动"


func _mount(area: Resource) -> Variant:
	if area.reference_mode == 0:
		return Transform3D.IDENTITY
	if area.reference_mode == 2:
		var trajectory: Resource = area.trajectory_for(_definition) if area is Hurt else area.trajectory
		if trajectory != null and trajectory.validation_error().is_empty():
			return trajectory.pose_at(_frame)
	if area.reference_mode == 1 and _sampler != null and _definition != null:
		var sample: Dictionary = _sampler.call("sample", _definition, area.socket_id, _frame)
		if sample.has("transform"):
			return sample.transform
		_mount_warning = str(sample.error)
	else:
		_mount_warning = "检查骨骼映射、关联招式和判定轨迹"
	return null


func _anchor_preview() -> Track:
	var track: Track
	var last := -1
	if _definition and model and model.has_method("anchor_preview_end") and model.has_method("preview_anchor"):
		for item: Resource in _definition.tracks:
			var row := item as Track
			if row and row.track_id == _selected_track and row.anchor_hold_frames >= 0:
				track = row
				last = model.call("anchor_preview_end", _definition, track)
				break
	_anchor_row.visible = last >= 0
	if last < 0:
		_anchor_toggle.set_pressed_no_signal(false)
		return null
	_anchor_step.set_value_no_signal(minf(last, _anchor_step.value))
	_anchor_step.max_value = last
	_anchor_step.editable = _anchor_toggle.button_pressed
	_anchor_time.visible = _anchor_toggle.button_pressed
	_anchor_time.text = I18n.t("anchor_age", [int(_anchor_step.value), last])
	return track if _anchor_toggle.button_pressed else null


func show_replay(report: Dictionary, index: int) -> bool:
	if not model or not model.has_method("replay_options") or not _definition:return false
	var options: PackedStringArray = model.call("replay_options", report)
	_recorded = index >= 0 and index < options.size()
	_samples.clear()
	_pair_choice.clear()
	if not _recorded:
		_refresh()
		return false
	_pair_choice.add_item(I18n.t("pair_off"))
	for option in options:_pair_choice.add_item(option)
	_pair_choice.select(index+1)
	_refresh()
	return not _samples.is_empty() and not _pose_state.is_empty()


func _show_pair() -> bool:
	_pair_row.hide()
	if not _definition or not model or not model.has_method("pair_options"):return false
	if _pair_choice.item_count==0:
		var options: PackedStringArray = model.call("pair_options",_definition)
		if options.is_empty():return false
		_pair_choice.add_item(I18n.t("pair_off"))
		for option in options:_pair_choice.add_item(option)
	_pair_row.show()
	var help: String=model.call("pair_help",_definition) if model.has_method("pair_help") else ""
	if _recorded:help = _pair_choice.get_item_text(_pair_choice.selected)
	_pair_choice.tooltip_text=help if not help.is_empty() else I18n.t("pair_tip")
	var active := _pair_choice.selected>0
	_pair_step.visible = active
	_pair_time.visible = active
	if not active:return false
	if _samples.is_empty():
		if _recorded:
			_samples = model.call("replay_samples",_pair_choice.selected-1)
			_pair_step.max_value = maxi(0,_samples.size()-1)
			_pair_step.set_value_no_signal(_samples.find_custom(func(row: Dictionary):return row.get("focus",false)))
		else:
			_samples = model.call("pair_samples",_definition,_pair_choice.selected-1)
	if _samples.is_empty():
		_pair_time.text = I18n.t("pair_missing") if help.is_empty() else "F8"
		if help.is_empty():return false
		_pair_step.hide()
		status.text=help
		status.tooltip_text=help
		model.hide()
		_request_render(2)
		return true
	var last := _samples.size()-1
	_pair_step.set_value_no_signal(minf(_pair_step.value,last))
	_pair_step.max_value = last
	var at := int(_pair_step.value)
	_pair_time.text = I18n.t("anchor_age",[at,last])
	model.show()
	model.position = Vector3.ZERO
	_pose_state = model.call("preview_pair",_samples[at])
	if _pose_state.is_empty():
		status.text=help if not help.is_empty() else I18n.t("pair_missing")
		model.hide()
		_request_render(2)
		return true
	status.text = _pose_state.label
	status.tooltip_text = status.text + "\n" + _pair_choice.tooltip_text
	var bounds: AABB = _pose_state.bounds
	_focus = bounds.get_center()
	_extent = maxf(1.05, bounds.size.length()*.48)
	_update_camera()
	_request_render(2)
	return true


func _refresh() -> void:
	stop_impulse()
	_mount_warning = ""
	_visible_areas.clear()
	_target_area.clear()
	_pose_state.clear()
	_endpoint = Vector3.ZERO
	_lines.clear_surfaces()
	_clear_spheres()
	var anchor_track := _anchor_preview()
	if _show_pair():return

	if _definition == null and _hurt == null:
		status.text = I18n.t("preview_empty")
		status.tooltip_text = status.text
		if model != null:
			model.hide()
		_request_render(2)
		return

	var bounds := AABB(Vector3(-0.5, 0, -0.5), Vector3(1.0, 1.85, 1.0))
	_lines.surface_begin(Mesh.PRIMITIVE_LINES, _material)

	# Forward orientation arrow.
	_line(Vector3.ZERO, Vector3.FORWARD * 0.62, PATH_COLOR)
	_line(Vector3.FORWARD * 0.62, Vector3(0.09, 0, -0.49), PATH_COLOR)
	_line(Vector3.FORWARD * 0.62, Vector3(-0.09, 0, -0.49), PATH_COLOR)

	if _definition != null:
		var axis := _definition.motion_local_direction.normalized()
		_endpoint = _definition.local_motion_at_boundary(_frame + 1)
		var stride := maxi(1, ceili(_definition.frame_count / 120.0))
		var ticks := range(0, _definition.frame_count, stride)
		ticks.append(_definition.frame_count)
		var path_bounds := AABB(Vector3.ZERO, Vector3.ZERO)
		var previous := Vector3.ZERO
		var tick_width := axis.cross(Vector3.UP).normalized() * 0.042
		for tick_i: int in ticks:
			var point := _definition.local_motion_at_boundary(tick_i)
			path_bounds = path_bounds.expand(point)
			if _show_path:
				var raised := point + Vector3.UP * 0.025
				_line(previous + Vector3.UP * 0.025, raised, PATH_COLOR)
				_line(raised - tick_width, raised + tick_width, PATH_COLOR)
			previous = point

		if _show_path and (_definition.motion_source != 0 or not is_zero_approx(_definition.motion_distance)):
			var cur_p := _endpoint + Vector3.UP * 0.025
			_line(cur_p, cur_p + Vector3.UP * 0.22, CURSOR_MARKER_COLOR)
			_line(cur_p - Vector3(0.06, 0, 0), cur_p + Vector3(0.06, 0, 0), CURSOR_MARKER_COLOR)
			_line(cur_p - Vector3(0, 0, 0.06), cur_p + Vector3(0, 0, 0.06), CURSOR_MARKER_COLOR)
			var final_p := _definition.local_motion_at_boundary(_definition.frame_count) + Vector3.UP * 0.025
			_line(final_p + Vector3(-0.07, 0, 0), final_p + Vector3(0, 0, -0.07), PATH_COLOR)
			_line(final_p + Vector3(0, 0, -0.07), final_p + Vector3(0.07, 0, 0), PATH_COLOR)
			_line(final_p + Vector3(0.07, 0, 0), final_p + Vector3(0, 0, 0.07), PATH_COLOR)
			_line(final_p + Vector3(0, 0, 0.07), final_p + Vector3(-0.07, 0, 0), PATH_COLOR)

		for entry: Resource in _definition.tracks:
			var track := entry as Track
			if track == null or track.kind != &"attack":
				continue
			for item: Resource in track.regions:
				var region := item as Region
				if region == null:
					continue
				var sampled: Variant = _mount(region)
				if sampled == null:
					continue
				var mount: Transform3D = sampled
				bounds = bounds.merge(mount * _region_bounds(region))
				var is_sel_region := (track.track_id == _selected_track and (region.region_id == _selected_region or _selected_region.is_empty()))
				var active := _frame >= track.start_frame and _frame < track.end_frame
				if not active:
					if _show_attack and _show_ghost_selected and is_sel_region:
						var ghost_center := _endpoint + mount * region.local_center(0.5)
						_wire_sphere(ghost_center, region.radius, ATTACK_GHOST_COLOR)
					continue
				var progress := float(_frame + 1 - track.start_frame) / float(track.end_frame - track.start_frame)
				var center := _endpoint + mount * region.local_center(progress)
				_visible_areas.append({"track": track.track_id, "region": region.region_id, "center": center, "radius": region.radius})
				if _show_attack:
					var wire_col := ATTACK_SELECTED_COLOR if is_sel_region else ATTACK_COLOR
					_wire_sphere(center, region.radius, wire_col)
					_add_volume_sphere(center, region.radius, _attack_selected_fill_mat if is_sel_region else _attack_fill_mat)
					if not region.motion.is_zero_approx() or not is_zero_approx(region.yaw_travel_degrees):
						_draw_sweep_trail(region, mount)

		bounds = AABB(bounds.position + path_bounds.position, bounds.size + path_bounds.size)
		if _show_path and _definition.behavior_id == recorded_behavior:
			for i in range(1, recorded_motion.size()):
				_line(recorded_motion[i-1], recorded_motion[i], Color("#a2df67"))
				bounds = bounds.expand(recorded_motion[i])

	var hurt_mount: Variant = _mount(_hurt) if _hurt != null else null
	if hurt_mount != null:
		var target_origin := Vector3.ZERO if _definition == null else Vector3.FORWARD * 1.25
		var mount: Transform3D = hurt_mount
		var center := target_origin + mount * _hurt.offset
		_target_area = {"part": _hurt.part, "center": center, "radius": _hurt.radius}
		bounds = bounds.merge(AABB(center - Vector3.ONE * _hurt.radius, Vector3.ONE * _hurt.radius * 2.0))
		if _show_hurt:
			_wire_sphere(center, _hurt.radius, HURT_COLOR)
			_add_volume_sphere(center, _hurt.radius, _hurt_fill_mat)

	_lines.surface_end()

	if model != null:
		model.show()
		model.position = _endpoint
		if anchor_track != null:
			_pose_state = model.call("preview_anchor", _definition, anchor_track, int(_anchor_step.value))
			bounds = bounds.merge(_pose_state.get("bounds", bounds))
		elif _definition != null and model.has_method("preview_pose"):
			_pose_state = model.call("preview_pose", _definition, _frame)
			bounds = bounds.merge(_pose_state.get("bounds", bounds))
		elif model.has_method("reset_pose"):
			model.call("reset_pose", model.position)

	_focus = bounds.get_center()
	_extent = maxf(1.05, bounds.size.length() * 0.55)
	_update_camera()

	if anchor_track:
		status.text = I18n.t("anchor_preview")
		status.tooltip_text = I18n.t("anchor_effect_note" if anchor_track.kind == &"effect" else "anchor_note")
	elif _definition == null:
		status.text = I18n.t("preview_hurt_status", [_hurt.part])
		status.tooltip_text = status.text
	else:
		var warn := str(_pose_state.get("warning", ""))
		if warn.is_empty() and not _pose_state.is_empty():
			status.text = I18n.t("preview_status_compact", [_frame, float(_pose_state.time), _endpoint.length(), _visible_areas.size()])
			status.tooltip_text = I18n.t("preview_status_full", [_frame, str(_pose_state.clip), float(_pose_state.time), _endpoint.length(), _visible_areas.size()])
		else:
			var label_info := warn if not warn.is_empty() else I18n.t("preview_no_adapter")
			status.text = I18n.t("preview_status_no_clip", [_frame, label_info, _endpoint.length(), _visible_areas.size()])
			status.tooltip_text = status.text
	if not _mount_warning.is_empty():
		status.text = _mount_warning
		status.tooltip_text = _mount_warning
	_request_render(2)


func _draw_sweep_trail(region: Region, mount: Transform3D) -> void:
	var prev := _endpoint + mount * region.local_center(0.0)
	for step: int in range(1, 13):
		var cur := _endpoint + mount * region.local_center(float(step) / 12.0)
		_line(prev, cur, SWEEP_TRAIL_COLOR)
		prev = cur


func _region_bounds(region: Region) -> AABB:
	var first := region.local_center(0.0)
	var last := region.local_center(1.0)
	var box := AABB(first, Vector3.ZERO).expand(last)
	if not is_zero_approx(region.yaw_travel_degrees):
		var reach := maxf(Vector2(first.x, first.z).length(), Vector2(last.x, last.z).length())
		box = AABB(Vector3(-reach, box.position.y, -reach), Vector3(2.0 * reach, box.size.y, 2.0 * reach))
	return box.grow(region.radius)


func _line(a: Vector3, b: Vector3, tint: Color) -> void:
	_lines.surface_set_color(tint)
	_lines.surface_add_vertex(a)
	_lines.surface_add_vertex(b)


func _wire_sphere(center: Vector3, radius: float, tint: Color) -> void:
	for plane: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		var radial := Vector3.RIGHT if plane == Vector3.UP else Vector3.UP
		var previous := center + radial * radius
		for step: int in range(1, 49):
			var point := center + radial.rotated(plane, TAU * step / 48.0) * radius
			_line(previous, point, tint)
			previous = point


func _navigate(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		var pan_drag: bool = (motion.button_mask & MOUSE_BUTTON_MASK_MIDDLE) != 0 or ((motion.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0 and motion.shift_pressed)
		if pan_drag:
			var scale := (2.0 * _extent * _zoom) / maxf(180.0, size.y)
			var cam_basis := view_camera.global_basis
			_pan_offset += (-cam_basis.x * motion.relative.x + cam_basis.y * motion.relative.y) * scale
		elif (motion.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0:
			_heading -= motion.relative.x * 0.01
			_pitch = clampf(_pitch + motion.relative.y * 0.01, -0.1, 1.45)
		else:
			return
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_zoom = clampf(_zoom * (0.87 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.15), 0.35, 3.2)
		else:
			return
	else:
		return
	_update_camera()
	_request_render(2)


func _update_camera() -> void:
	_impulse = null
	view_camera.h_offset = 0.0
	view_camera.v_offset = 0.0
	var target := _focus + _pan_offset
	var back := Vector3(sin(_heading) * cos(_pitch), sin(_pitch), cos(_heading) * cos(_pitch))
	view_camera.position = target + back * (_extent + 6.0)
	view_camera.look_at(target)
	view_camera.size = 2.0 * _extent * _zoom


func has_camera_adapter() -> bool:
	return model != null and model.has_method("preview_camera_impulse")


func camera_profile(def: Def, track: Track, region: Region, outcome: StringName) -> Impulse:
	if has_camera_adapter():
		return model.call("preview_camera_impulse", def.behavior_id, track.track_id, outcome, region.camera_impulse) as Impulse
	if region.camera_impulse != null and (not region.camera_impulse.enabled or outcome == &"hit"):
		return region.camera_impulse
	var example := Impulse.new()
	if outcome == &"block":
		example.strength = 0.20
		example.steps = 4
	elif outcome == &"parry":
		example.direction = Impulse.Direction.BACK
		example.strength = 0.75
		example.steps = 6
	return example


## A one-shot preview on this isolated viewport. Leave the document, playhead,
## pose and collision overlays untouched. A new pose or navigation cancels it.
func simulate_impulse(def: Def, track: Track, region: Region, outcome: StringName) -> void:
	stop_impulse()
	var profile := camera_profile(def, track, region, outcome)
	if profile == null or not profile.enabled or not profile.diagnostics().is_empty():
		return
	var u := clampf(float(_frame + 1 - track.start_frame) / maxi(1, track.end_frame - track.start_frame), 0., 1.)
	var tangent := Vector3.UP.cross(region.local_center(u)) * signf(region.yaw_travel_degrees)
	var world_axis := Impulse.axis(profile.direction, Basis.IDENTITY, tangent)
	_impulse_axis = Impulse.project_axis(world_axis, view_camera.basis, Vector3.FORWARD)
	_impulse = profile
	_impulse_elapsed = -1.0
	_sample_impulse(0)


func _sample_impulse(age: int) -> void:
	if age >= _impulse.steps:
		stop_impulse()
		return
	var weight := Impulse.sample(age, _impulse.steps)
	view_camera.size = 2.0 * _extent * _zoom * (1.0 - weight.y * _impulse.zoom * 0.01)
	var offset := _impulse_axis * weight.x * _impulse.strength * 0.01 * view_camera.size
	view_camera.h_offset = -offset.x
	view_camera.v_offset = offset.y
	_request_render()


func stop_impulse() -> void:
	if _impulse == null:
		return
	_update_camera()
	_request_render()


func observation() -> Dictionary:
	return {
		"frame": _frame,
		"pose": _pose_state.duplicate(true),
		"areas": _visible_areas.duplicate(true),
		"target_area": _target_area.duplicate(),
		"expected_offset": _endpoint,
	}

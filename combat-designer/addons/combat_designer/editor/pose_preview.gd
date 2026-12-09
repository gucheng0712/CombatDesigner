@tool
extends VBoxContainer
## Passive presentation scene with its own World3D. A project can supply a
## Node3D script implementing build(is_player) and preview_pose(definition, frame).
const Def = preload("res://addons/combat_designer/behavior_def.gd")
const Track = preload("res://addons/combat_designer/behavior_track.gd")
const Region = preload("res://addons/combat_designer/spatial/attack_region.gd")
const Hurt = preload("res://addons/combat_designer/spatial/hurt_region.gd")
const ATTACK_COLOR := Color("#ff985c")
const HURT_COLOR := Color("#86b3ff")
const PATH_COLOR := Color("#66dfcd")

var viewport: SubViewport
var view_camera: Camera3D
var model: Node3D
var status: Label
var _lines := ImmediateMesh.new()
var _material := StandardMaterial3D.new()
var _floor_lines := ImmediateMesh.new()
var _definition: Def
var _hurt: Hurt
var _frame := 0
var _heading := 1.95
var _pitch := 0.32
var _zoom := 1.0
var _focus := Vector3.UP * 0.9
var _extent := 1.2
var _pose_state: Dictionary = {}
var _visible_areas: Array[Dictionary] = []
var _target_area: Dictionary = {}
var _endpoint := Vector3.ZERO

func _ready() -> void:
	var container := SubViewportContainer.new()
	container.custom_minimum_size = Vector2(220, 170)
	container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_STOP
	container.tooltip_text = "右键拖动旋转视角，滚轮缩放。青色刻度表示每帧预期位移，橙色为有效攻击区，蓝色为目标受击区。"
	container.gui_input.connect(_navigate)
	add_child(container)
	viewport = SubViewport.new()
	viewport.world_3d = World3D.new()
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	container.add_child(viewport)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#202a32")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#e5ecfa")
	environment.ambient_light_energy = 0.85
	viewport.world_3d.environment = environment
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -28, 0)
	sun.light_energy = 1.45
	viewport.add_child(sun)
	view_camera = Camera3D.new()
	view_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	viewport.add_child(view_camera)
	view_camera.current = true
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.vertex_color_use_as_albedo = true
	var grid := MeshInstance3D.new()
	var wire := MeshInstance3D.new()
	grid.mesh = _floor_lines
	wire.mesh = _lines
	viewport.add_child(grid)
	viewport.add_child(wire)
	_floor_lines.surface_begin(Mesh.PRIMITIVE_LINES, _material)
	for tick in range(-8, 9):
		var offset := tick * 0.5
		_floor_lines.surface_set_color(Color("#46515b"))
		_floor_lines.surface_add_vertex(Vector3(offset,0,-4))
		_floor_lines.surface_add_vertex(Vector3(offset,0,4))
		_floor_lines.surface_add_vertex(Vector3(-4,0,offset))
		_floor_lines.surface_add_vertex(Vector3(4,0,offset))
	_floor_lines.surface_end()
	var path := String(ProjectSettings.get_setting("combat_designer/authoring/preview_adapter", ""))
	if not path.is_empty() and ResourceLoader.exists(path):
		var script := load(path) as Script
		if script != null and script.can_instantiate() and (not Engine.is_editor_hint() or script.is_tool()):
			model = script.new() as Node3D
			if model != null:
				viewport.add_child(model)
				if model.has_method("build"): model.call("build", true)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status)
	_update_camera()
	_refresh()

func show_frame(definition: Def, frame: int, target_hurt: Resource = null) -> void:
	_definition = definition
	_hurt = target_hurt as Hurt
	_frame = clampi(frame, 0, maxi(0, definition.frame_count-1)) if definition != null else 0
	if status != null:
		_refresh()

func _refresh() -> void:
	_visible_areas.clear()
	_target_area.clear()
	_pose_state.clear()
	_endpoint = Vector3.ZERO
	_lines.clear_surfaces()
	if _definition == null and _hurt == null:
		status.text = "选择行为或角色受击区域以预览"
		if model != null: model.hide()
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		return
	var bounds := AABB(Vector3(-0.5,0,-0.5), Vector3(1.0,1.85,1.0))
	_lines.surface_begin(Mesh.PRIMITIVE_LINES, _material)
	# Draw a short forward arrow even when there are no attack or motion tracks.
	_line(Vector3.ZERO, Vector3.FORWARD*0.55, PATH_COLOR)
	_line(Vector3.FORWARD*0.55, Vector3(0.08,0,-0.43), PATH_COLOR)
	_line(Vector3.FORWARD*0.55, Vector3(-0.08,0,-0.43), PATH_COLOR)
	if _definition != null:
		var axis := _definition.motion_local_direction.normalized()
		_endpoint = axis*_definition.motion_at_boundary(_frame+1)
		var stride := maxi(1, ceili(_definition.frame_count/120.0))
		var ticks := range(0, _definition.frame_count, stride)
		ticks.append(_definition.frame_count)
		var path_bounds := AABB(Vector3.ZERO,Vector3.ZERO)
		var previous := Vector3.ZERO
		var tick_width := axis.cross(Vector3.UP).normalized()*0.036
		for tick in ticks:
			var point := axis*_definition.motion_at_boundary(tick)
			path_bounds = path_bounds.expand(point)
			var raised := point+Vector3.UP*0.02
			_line(previous+Vector3.UP*0.02, raised, PATH_COLOR)
			_line(raised-tick_width, raised+tick_width, PATH_COLOR)
			previous = point
		for entry in _definition.tracks:
			var track := entry as Track
			if track == null or track.kind != &"attack":
				continue
			for item in track.regions:
				var region := item as Region
				if region == null: continue
				bounds = bounds.merge(_region_bounds(region))
				if _frame < track.start_frame or _frame >= track.end_frame: continue
				var progress := float(_frame+1-track.start_frame)/(track.end_frame-track.start_frame)
				var center := _endpoint + region.local_center(progress)
				_wire_sphere(center, region.radius, ATTACK_COLOR)
				_visible_areas.append({"track":track.track_id,"region":region.region_id,"center":center,"radius":region.radius})
		# Preserve the same composition across a move, including inactive frames.
		bounds = AABB(bounds.position+path_bounds.position, bounds.size+path_bounds.size)
	if _hurt != null:
		# A hurt definition opened by itself is displayed on its own stationary host.
		var target_origin := Vector3.ZERO if _definition == null else Vector3.FORWARD*1.25
		var center := target_origin+_hurt.offset
		_wire_sphere(center, _hurt.radius, HURT_COLOR)
		_target_area = {"part":_hurt.part, "center":center, "radius":_hurt.radius}
		bounds = bounds.merge(AABB(center-Vector3.ONE*_hurt.radius,Vector3.ONE*_hurt.radius*2.0))
	_lines.surface_end()
	if model != null:
		model.show()
		model.position = _endpoint
		if _definition != null and model.has_method("preview_pose"):
			_pose_state = model.call("preview_pose", _definition, _frame)
		elif model.has_method("reset_pose"):
			model.call("reset_pose", model.position)
	_focus = bounds.get_center()
	_extent = maxf(1.05,bounds.size.length()*0.55)
	_update_camera()
	var clip_label := str(_pose_state.get("warning",""))
	if clip_label.is_empty() and not _pose_state.is_empty():
		clip_label = "%s  %.3f 秒" % [_pose_state.clip,_pose_state.time]
	if clip_label.is_empty() and _definition != null:
		clip_label = "仅配置几何（项目未设置姿态适配器）"
	status.text = ("第 %d 帧  ·  %s  ·  预期位移 %.2f 米  ·  有效区域 %d" %
			[_frame,clip_label,_endpoint.length(),_visible_areas.size()]) if _definition != null else "角色受击部位  ·  %s" % _hurt.part
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _region_bounds(region: Region) -> AABB:
	var first := region.local_center(0.0)
	var last := region.local_center(1.0)
	var box := AABB(first,Vector3.ZERO).expand(last)
	if not is_zero_approx(region.yaw_travel_degrees):
		var reach := maxf(Vector2(first.x,first.z).length(), Vector2(last.x,last.z).length())
		box = AABB(Vector3(-reach,box.position.y,-reach),Vector3(2.0*reach,box.size.y,2.0*reach))
	return box.grow(region.radius)

func _line(a: Vector3, b: Vector3, tint: Color) -> void:
	_lines.surface_set_color(tint)
	_lines.surface_add_vertex(a)
	_lines.surface_add_vertex(b)

func _wire_sphere(center: Vector3, radius: float, tint: Color) -> void:
	for plane in [Vector3.RIGHT,Vector3.UP,Vector3.BACK]:
		var radial := Vector3.RIGHT if plane == Vector3.UP else Vector3.UP
		var previous := center + radial*radius
		for step in range(1,49):
			var point := center + radial.rotated(plane,TAU*step/48.0)*radius
			_line(previous,point,tint)
			previous = point

func _navigate(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		_heading -= event.relative.x*0.01
		_pitch = clampf(_pitch+event.relative.y*0.01,-0.1,1.4)
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		_zoom = clampf(_zoom*(0.87 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.15),0.4,3.0)
	else:
		return
	_update_camera()
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _update_camera() -> void:
	var back := Vector3(sin(_heading)*cos(_pitch),sin(_pitch),cos(_heading)*cos(_pitch))
	view_camera.position = _focus+back*(_extent+6.0)
	view_camera.look_at(_focus)
	view_camera.size = 2.0*_extent*_zoom

func observation() -> Dictionary:
	return {"frame":_frame,"pose":_pose_state.duplicate(true),"areas":_visible_areas.duplicate(true),
			"target_area":_target_area.duplicate(), "expected_offset":_endpoint}

extends Node3D

const Def = preload("res://addons/combat_designer/behavior_def.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Actor = preload("res://addons/combat_designer/actor_state.gd")
const View = preload("res://samples/phase2/fighter_view.gd")
const Stride = preload("stride_root.tres")
const StrideCurve = preload("stride_extracted.tres")

var space := Space.new()
var actors: Dictionary[StringName, Actor] = {}
var views: Dictionary[StringName, View] = {}
var starts: Dictionary[StringName, Vector3] = {}
var ticks := 0
var status := Label.new()
var rows: Array[Dictionary] = []
var output := ""


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--motion-report="):
			output = arg.trim_prefix("--motion-report=")
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-60, -28, 0)
	light.light_energy = 1.4
	light.shadow_enabled = true
	add_child(light)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("#253542")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color.WHITE
	environment.environment.ambient_light_energy = 0.7
	add_child(environment)
	_box(Vector3(12,0.2,6),Vector3(0,-0.12,0),Color("#40535c"))
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 5.4
	add_child(camera)
	camera.position = Vector3(-1.0,3.6,-7.2)
	camera.look_at(Vector3(0,0.5,-0.3))
	_runner(&"root", "直接根运动", 2.5, Stride)
	_runner(&"curve", "提取曲线", 0, StrideCurve)
	_runner(&"blocked", "根运动 · 受阻", -2.5, Stride)
	var barrier := StaticBody3D.new()
	add_child(barrier)
	barrier.position = Vector3(-2.5, 0.12, -0.5)
	_shape(barrier,Vector3(1.8,0.24,0.15))
	_box(Vector3(1.8, 0.24, 0.15), barrier.position, Color("#af7556"))
	var hud := CanvasLayer.new()
	add_child(hud)
	hud.add_child(status)
	status.position = Vector2(18,16)
	status.add_theme_font_size_override("font_size",19)
	status.add_theme_constant_override("outline_size",4)
	_reset()


func _box(size_m: Vector3, at: Vector3, tint: Color) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size_m
	mesh.mesh = box
	var material := StandardMaterial3D.new()
	material.albedo_color = tint
	mesh.material_override = material
	add_child(mesh)
	mesh.position = at


func _shape(node: CollisionObject3D, size_m: Vector3) -> void:
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size_m
	shape.shape = box
	node.add_child(shape)


func _runner(id: StringName, title: String, x: float, definition: Def) -> void:
	var body := CharacterBody3D.new()
	add_child(body)
	_shape(body,Vector3(0.45,0.8,0.45))
	var view := View.new()
	body.add_child(view)
	view.build(true)
	views[id] = view
	starts[id] = Vector3(x,0,0.6)
	space.register_actor(id,body)
	var actor := Actor.new()
	actor.id = id
	var fixture := definition.duplicate() as Def
	fixture.gravity_scale = 0
	actor.begin_behavior(fixture)
	actors[id] = actor
	var label := Label3D.new()
	label.text = title
	label.font_size = 36
	label.pixel_size = 0.01
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	add_child(label)
	label.position = Vector3(x, 0.1, -1.8)


func _reset() -> void:
	ticks = 0
	for id: StringName in actors:
		var actor := actors[id]
		actor.begin_behavior(actor.behavior)
		space.teleport(id,starts[id])
		views[id].reset_pose(starts[id])


func _physics_process(_dt: float) -> void:
	if ticks == 90:
		_reset()
	var frozen := ticks >= 18 and ticks < 26
	var frame := 17 if frozen else clampi(ticks - (8 if ticks >= 26 else 0),0,39)
	var held := frozen or ticks >= 48
	for actor: Actor in actors.values():
		actor.frame = frame
		actor.frozen_this_step = held
	space.advance(ticks, actors)
	var row: Dictionary = {"tick":ticks,"frame":frame,"frozen":frozen}
	for id: StringName in actors:
		var actor := actors[id]
		var location := space.bodies[id].global_position
		views[id].pose("stride_root",frame,held,location,Vector3.FORWARD,actor.behavior)
		var pose := views[id].animation_state()
		var feet := views[id].motion_landmarks()
		row[id] = {"position":location, "left_ankle":feet.left_ankle, "right_ankle":feet.right_ankle,
				"clip":pose.clip, "time":pose.time, "blend":pose.blend_weight,
				"intended":space._paths[id].expected, "actual":space._paths[id].actual}
	status.text = "动画位移对照   ·   行为帧 %02d / 39%s\nF4  返回演武庭" % [frame, "   顿帧" if frozen else ""]
	if not output.is_empty():
		rows.append(row)
		if ticks == 88:
			var file := FileAccess.open(output, FileAccess.WRITE)
			file.store_string(JSON.stringify(rows))
			output = ""
	ticks += 1


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == KEY_F4:
		get_viewport().set_input_as_handled()
		get_tree().change_scene_to_file("res://samples/phase2/arena.tscn")

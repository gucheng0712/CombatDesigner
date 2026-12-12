extends Node3D
const World = preload("res://addons/combat_designer/world.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Chase = preload("res://extensions/air_chase_target.gd")
const FIGHTER = preload("res://actions/fighter.tres")
var world := World.new()
var space := Space.new()
var events: Array[Dictionary] = []
var history: Array[Dictionary] = []
var queue: Array[Dictionary] = []
var ticks := 0
var out_path := ""
var status := Label.new()
var marker := MeshInstance3D.new()

func _ready() -> void:
	var condition := Chase.new()
	condition.lock_for_actor = func(_actor: StringName) -> StringName: return &"dummy"
	world.register_extension(&"air_chase_target",condition)
	var floor_body := StaticBody3D.new()
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3(8,1,8)
	var floor_coll := CollisionShape3D.new()
	floor_coll.shape = floor_shape
	floor_coll.position.y = -0.5
	floor_body.add_child(floor_coll)
	add_child(floor_body)
	var floor_mesh := BoxMesh.new()
	floor_mesh.size = floor_shape.size
	_mesh(floor_body,floor_mesh,Vector3.DOWN*0.5,Color("#303d4f"))
	for id: StringName in [&"hero", &"dummy"]:
		var body := CharacterBody3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.32
		capsule.height = 1.65
		var collision := CollisionShape3D.new()
		collision.shape = capsule
		collision.position.y = 0.825
		body.add_child(collision)
		body.position = Vector3(-0.65 if id == &"hero" else 0.65, 0.008, 0)
		add_child(body)
		space.register_actor(id,body)
		space.teleport(id,body.position,Vector3.RIGHT if id == &"hero" else Vector3.LEFT)
		space.bind_pose_rig(id,FIGHTER.pose_rig)
		if not world.add_graph_actor(id,FIGHTER,100,100):
			get_tree().quit(2)
			return
		var mesh := CapsuleMesh.new()
		mesh.radius = capsule.radius
		mesh.height = capsule.height
		_mesh(body,mesh,collision.position,Color("#55cfc3") if id == &"hero" else Color("#df9a68"))
	world.spatial_step = space.advance
	world.impact_step = space.set_velocity
	var camera := Camera3D.new()
	add_child(camera)
	camera.position = Vector3(3,4.5,7)
	camera.look_at(Vector3.UP * 1.2)
	add_child(status)
	status.position = Vector2(18,12)
	add_child(marker)
	var sphere := SphereMesh.new()
	sphere.radius = 0.075
	sphere.height = 0.15
	marker.mesh = sphere
	var marker_material := StandardMaterial3D.new()
	marker_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	marker_material.albedo_color = Color.WHITE
	marker.material_override = marker_material
	marker.hide()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--report="):
			out_path = arg.trim_prefix("--report=")

func _mesh(node: Node3D, mesh: Mesh, at: Vector3, color: Color) -> void:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position = at
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	part.material_override = mat
	node.add_child(part)

func _press(intent: StringName) -> void:
	for down in [true,false]:
		queue.append({"actor":&"hero","intent":intent,"pressed":down,"aim_target":&"dummy"})

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_press(&"attack")
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_E:
			_press(&"special")
		elif event.keycode == KEY_R:
			get_tree().reload_current_scene.call_deferred()

func _physics_process(_delta: float) -> void:
	ticks += 1
	if not out_path.is_empty():
		if ticks in [4,38,64]:
			_press(&"attack")
		if ticks == 26:
			_press(&"special")
	var result := world.step(queue)
	queue.clear()
	marker.hide()
	for entry: Dictionary in space.debug_shapes:
		if entry.kind == "attack" and entry.actor == &"hero":
			marker.position = entry.pos
			marker.show()
	var node := world.node_for(&"hero")
	status.text = "左键挑空 → E 追击 → 左键空一 → 左键空二    R 复位\n%s    第 %d 帧" % [node, world.snapshot().actors.hero.frame]
	if out_path.is_empty():
		return
	for event: Dictionary in result.events:
		if event.kind in ["hit","input_consume"]:
			events.append({"step":ticks,"kind":event.kind,"id":event.id,"rule":event.get("rule",""),"actor":event.actor})
	history.append({"step":ticks,"node":node,"position":space.bodies.hero.position,"target":space.bodies.dummy.position,
			"mount":marker.position if marker.visible else null, "contacts":result.spatial.contacts, "faults":space.faults.duplicate()})
	if ticks == 165:
		var chosen: Array = events.filter(func(item: Dictionary) -> bool: return item.kind == "input_consume")
		var rules: Array = chosen.map(func(item: Dictionary) -> Variant: return item.rule)
		var hits: Array = events.filter(func(item: Dictionary) -> bool: return item.kind == "hit")
		var segments: Array = hits.map(func(item: Dictionary) -> Variant: return item.id)
		var ok := rules == [&"launch",&"chase",&"first",&"second"] and segments == [&"lift",&"first_cut",&"second_cut"] and node == &"idle"
		ok = ok and history.all(func(item: Dictionary) -> bool: return item.faults.is_empty())
		var file := FileAccess.open(out_path,FileAccess.WRITE)
		file.store_string(JSON.stringify({"passed":ok,"events":events,"steps":history,
				"socket":FIGHTER.pose_rig.sockets.get(&"weapon_hand"),"revision":FIGHTER.graph.revision()}, "\t"))
		file.close()
		get_tree().quit(0 if ok else 1)

extends Node3D
## Exercise the cursor against the actual equipped rig, not the gameplay body.
const Fighter = preload("res://samples/phase2/fighter_view.gd")
const Controls = preload("res://samples/phase2/devices/arena_input.gd")
var camera := Camera3D.new()
var opponent := Fighter.new()
var player := Fighter.new()
var terrain := Node3D.new()
var wall := MeshInstance3D.new()
var controls := Controls.new()
var checks: Dictionary = {}
var pixels: Dictionary = {}

func _ready() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1152, 648)
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	viewport.add_child(terrain)
	viewport.add_child(player)
	viewport.add_child(opponent)
	player.position = Vector3(-3, 0, 0)
	player.build(true)
	opponent.build(false)
	viewport.add_child(camera)
	camera.current = true
	camera.position = Vector3(0, 1.9, 5)
	camera.look_at(Vector3.UP*0.9)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 3.4
	var box := BoxMesh.new()
	box.size = Vector3(1.3, 2.5, 0.07)
	wall.mesh = box
	wall.position = Vector3(0, 0.98, 0.70)
	terrain.add_child(wall)
	wall.hide()
	controls.bind_pointer_scene(player, opponent, terrain)
	call_deferred("_run")

func _hover(pixel: Vector2) -> bool:
	var motion := InputEventMouseMotion.new()
	motion.position = pixel
	motion.relative = Vector2.RIGHT
	controls.ingest(motion, camera, player.position, opponent.position, &"rival")
	var result := controls.sample(&"player", camera, player.position, opponent.position, &"rival", 1)
	return result.aim_target == &"rival"

## Pick an interior triangle point of the accessory, then hide that exact
## accessory and verify the same pixel reveals air. Tests track animated bones.
func _only_accessory(mesh_name: String) -> void:
	var part := opponent.find_child(mesh_name, true, false) as MeshInstance3D
	var attachment := part.get_parent() as BoneAttachment3D
	var rig := attachment.get_parent() as Skeleton3D
	var xform := rig.global_transform * rig.get_bone_global_pose(attachment.bone_idx) * part.transform
	var faces := part.mesh.get_faces()
	var passed := false
	for i in range(0, faces.size(), 3):
		var middle := (faces[i] + faces[i+1] + faces[i+2]) / 3.0
		var pixel := camera.unproject_position(xform * middle)
		if not _hover(pixel): continue
		part.hide()
		var over_ground := not _hover(pixel)
		part.show()
		if over_ground:
			pixels[mesh_name] = [pixel.x, pixel.y]
			passed = true
			break
	checks[mesh_name + "_visible_then_hidden"] = passed

func _measure_hover(pixel: Vector2) -> Dictionary:
	var observations: Array[int] = []
	var targeted := false
	_hover(pixel)
	# The mouse stays at a single pixel while the real fixed-step sampler keeps
	# refreshing its pick. This measures the picker and normal packet creation.
	for tick in 204:
		var start := Time.get_ticks_usec()
		var packet := controls.sample(&"player",camera,player.position,opponent.position,&"rival",tick+1)
		var elapsed := Time.get_ticks_usec() - start
		targeted = packet.aim_target == &"rival"
		if tick >= 24: observations.append(elapsed)
	observations.sort()
	return {"warmup":24,"samples":observations.size(),"median_us":observations[89],
			"p95_us":observations[170],"max_us":observations.back(),"targeted":targeted}

func _run() -> void:
	var directory := ""
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--evidence-dir="): directory = option.trim_prefix("--evidence-dir=")
	opponent.pose("idle", 0, false, opponent.position)
	_only_accessory("1H_Sword")
	_only_accessory("Badge_Shield")
	var head := camera.unproject_position(Vector3.UP*1.50)
	checks["drawn_head"] = _hover(head)
	wall.show()
	checks["wall_hides_head"] = not _hover(head)
	wall.hide()
	checks["removed_wall_reveals_head"] = _hover(head)
	var player_start := player.position
	player.position = opponent.position - camera.project_ray_normal(head)*0.75
	checks["player_in_front_hides_head"] = not _hover(head)
	player.position = player_start
	checks["clear_head_is_not_persistent_lock"] = _hover(head) and not controls.locked
	# At ankle height a ray can pass through air between the boot silhouettes.
	var gap_found := false
	for height in [0.06, 0.1, 0.14, 0.18, 0.22]:
		var left_seen := false
		var empty_after_left := false
		for ix in range(-22,23):
			var pixel := camera.unproject_position(Vector3(ix*0.02, height, 0))
			var covers := _hover(pixel)
			if covers and empty_after_left:
				gap_found = true
				break
			if left_seen and not covers:
				pixels["between_silhouettes"] = [pixel.x,pixel.y]
				empty_after_left = true
			if covers: left_seen = true
		if gap_found: break
	checks["empty_pixel_between_drawn_parts"] = gap_found
	opponent.position.y += 1.25
	camera.position.y += 0.65
	var air_head := camera.unproject_position(opponent.position + Vector3.UP*1.50)
	checks["raised_opponent_head"] = _hover(air_head)
	checks["ground_below_raised_opponent"] = not _hover(camera.unproject_position(Vector3.UP*0.2))
	opponent.position.y = 0.0
	camera.position.y -= 0.65
	player.position = opponent.position + Vector3(-1.15, 0.0, 0.25)
	var timing := {}
	for accessory: String in ["Badge_Shield","1H_Sword"]:
		if pixels.has(accessory):
			var point: Array = pixels[accessory]
			timing[accessory] = _measure_hover(Vector2(point[0],point[1]))
			checks[accessory + "_near_player_hover"] = timing[accessory].targeted
	timing["chest"] = _measure_hover(camera.unproject_position(opponent.position+Vector3.UP*0.9))
	timing["empty_ground"] = _measure_hover(camera.unproject_position(Vector3(2.5,0,0)))
	checks["chest_and_ground_benchmark_target"] = timing.chest.targeted and not timing.empty_ground.targeted
	pixels["occlusion_head"] = [head.x,head.y]
	var on_screen := true
	for pixel: Array in pixels.values():
		if not camera.get_viewport().get_visible_rect().has_point(Vector2(pixel[0],pixel[1])):
			on_screen = false
	checks["tested_pixels_on_screen"] = on_screen
	var passed := not checks.values().has(false)
	var report := {"passed":passed,"checks":checks,"pixels":pixels,
			"source":"Constructed Godot pointer events against the posed KayKit meshes", "editor_build":OS.has_feature("editor"),
			"hover_cpu":timing, "cpu":OS.get_processor_name()}
	if not directory.is_empty():
		DirAccess.make_dir_recursive_absolute(directory)
		var file := FileAccess.open(directory.path_join("pointer.json"),FileAccess.WRITE)
		if file == null: get_tree().quit(2); return
		file.store_line(JSON.stringify(report, "\t"))
	print(JSON.stringify(report))
	get_tree().quit(0 if passed else 1)

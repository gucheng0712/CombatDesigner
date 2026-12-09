extends SceneTree
## Measures the direction an actual mouse click gives a light attack in the playable arena.
## May be run externally against a previous PCK to compare identical screen-space gestures.

var arena: Variant
var viewport: SubViewport
var report_file: String
var loaded_pack: String
var samples: Array[Dictionary] = []
var movement_samples: Array[Dictionary] = []
var failures: Array[String] = []


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--aim-report="):
			report_file = arg.trim_prefix("--aim-report=")
		if arg.begins_with("--source-pck="):
			loaded_pack = arg.trim_prefix("--source-pck=")
	_run.call_deferred()


func _run() -> void:
	viewport = SubViewport.new()
	viewport.size = Vector2i(1152,648)
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(viewport)
	_spawn_arena()
	await physics_frame
	for follow: bool in [false, true]:
		for height: float in [0.0, 0.9, 1.55]:
			for lock: bool in [false, true]:
				await _measure(follow, height, lock)
	for key: Key in [KEY_W, KEY_S, KEY_A, KEY_D]:
		await _measure_move(key)
	var dodge: Dictionary = await _measure_retreat_dodge()
	var report := {"engine": Engine.get_version_info().string, "input":"constructed Godot mouse/key events",
			"pck_sha256":FileAccess.get_sha256(loaded_pack) if not loaded_pack.is_empty() else "",
			"viewport_px":[viewport.size.x,viewport.size.y],"cases":samples,
			"locked_movement": movement_samples,"locked_back_input_dodge":dodge,"errors":failures}
	if not report_file.is_empty():
		var out := FileAccess.open(report_file, FileAccess.WRITE)
		if out == null:
			push_error("Cannot write " + report_file)
			quit(2)
			return
		out.store_string(JSON.stringify(report,"\t") + "\n")
	print("Mouse aim: %d cases; locked movement: %d cases; %d unexpected results" %
			[samples.size(),movement_samples.size(),failures.size()])
	quit(0 if failures.is_empty() else 1)


func _spawn_arena() -> void:
	if is_instance_valid(arena):
		arena.free()
	var scene := load("res://samples/phase2/arena.tscn") as PackedScene
	arena = scene.instantiate()
	viewport.add_child(arena)
	arena.set_physics_process(false)


func _measure(follow: bool, height: float, lock: bool) -> void:
	arena.third = follow
	arena._restart()
	var player: CharacterBody3D = arena.space.bodies[&"player"]
	var rival: CharacterBody3D = arena.space.bodies[&"rival"]
	var camera: Camera3D = arena.camera
	# Settle the same start pose in Jolt before taking the cursor sample.
	for step in 3:
		await physics_frame
		arena._physics_process(1.0/60.0)
	var bearing := rival.position - player.position
	bearing.y = 0.0
	var pixel := camera.unproject_position(rival.position + Vector3.UP*height).round()
	var origin := camera.project_ray_origin(pixel)
	var ray := camera.project_ray_normal(pixel)
	var projected := origin + ray * ((player.position.y-origin.y)/ray.y)
	var miss := Vector2(projected.x-rival.position.x,projected.z-rival.position.z).length()
	if lock:
		_press(KEY_Q)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = pixel
	click.pressed = true
	arena._input(click)
	await physics_frame
	arena._physics_process(1.0/60.0)
	var facing := -player.global_basis.z
	var error := rad_to_deg(facing.angle_to(bearing))
	click.pressed = false
	arena._input(click)
	var first_damage := 0
	for tick in range(1, 52):
		await physics_frame
		arena._physics_process(1.0/60.0)
		var states: Dictionary = arena.world.snapshot().actors
		if first_damage == 0 and int(states[&"rival"].health) < 100:
			first_damage = tick
	var health: int = arena.world.snapshot().actors[&"rival"].health
	var label := "%s %s %.2fm" % ["follow" if follow else "top","lock" if lock else "free",height]
	if (lock or height == 0.0) and (error > 1.0 or first_damage == 0):
		failures.append(label)
	samples.append({"camera": "follow" if follow else "top","locked": lock,"cursor_height_m":height,
			"pixel":[pixel.x,pixel.y],"ground_point_offset_m":miss,"facing_error_deg":error,
			"first_damage_ticks_after_press":first_damage if first_damage>0 else -1,"rival_health":health})


func _start_locked_movement() -> Vector3:
	# A fresh instance gives every direction the same starting gait phase.
	_spawn_arena()
	arena.third = false
	arena._restart()
	var camera: Camera3D = arena.camera
	var right := camera.global_basis.x
	right.y = 0.0
	right = right.normalized()
	var forward := Vector3.UP.cross(right)
	var start := Vector3(0.0,0.008,0.0)
	# Place the target straight ahead on the camera axes so A/D are exact lateral inputs.
	arena.space.teleport(&"player",start,forward)
	arena.space.teleport(&"rival",start+forward*3.5,-forward)
	arena._update_camera()
	_press(KEY_Q)
	for step in 4:
		await physics_frame
		arena._physics_process(1.0/60.0)
	return forward


func _measure_move(key: Key) -> void:
	var forward: Vector3 = await _start_locked_movement()
	var right := forward.cross(Vector3.UP)
	var player: CharacterBody3D = arena.space.bodies[&"player"]
	var rival: CharacterBody3D = arena.space.bodies[&"rival"]
	var origin := player.position
	_press(key)
	var wanted: Vector3 = {KEY_W:forward, KEY_S:-forward, KEY_A:-right, KEY_D:right}[key]
	var yaw_error := 0.0
	var first_course := 0.0
	var travelled := 0.0
	var feet: Array[Dictionary] = []
	var view: Node3D = arena.views[&"player"]
	for step in 8:
		await physics_frame
		var target := rival.position - player.position
		target.y = 0
		var previous := player.position
		arena._physics_process(1.0/60.0)
		var change := (player.position-previous).slide(Vector3.UP)
		travelled += change.length()
		if step == 0: first_course = rad_to_deg(change.angle_to(wanted))
		yaw_error = maxf(yaw_error, rad_to_deg((-player.global_basis.z).angle_to(target)))
		feet.append(_feet_local(view))
	var delta := player.position - origin
	delta.y = 0.0
	var course_error := rad_to_deg(delta.angle_to(wanted))
	var label := OS.get_keycode_string(key)
	# Both control revisions start on the same axes. Later steps can curve around the target.
	if absf(travelled - 4.4*8.0/60.0) > 0.002 or first_course > 0.1 or yaw_error > 0.1:
		failures.append("locked movement " + label)
	movement_samples.append({"key":label,"steps":8,"distance_m":delta.length(),
			"from_initial_facing_forward_m":delta.dot(forward),"from_initial_facing_right_m":delta.dot(right),
			"travel_error_deg":course_error,"first_step_error_deg":first_course,"path_length_m":travelled,
			"max_facing_error_vs_target_at_sampling_deg":yaw_error,
			"poses_in_actor_space":feet})


func _feet_local(view: Node3D) -> Dictionary:
	var left: Vector3
	var right: Vector3
	var clip := "legacy"
	if view.has_method("motion_landmarks"):
		var marks: Dictionary = view.call("motion_landmarks")
		left = view.to_local(marks.left_ankle)
		right = view.to_local(marks.right_ankle)
		clip = view.call("animation_state").clip
	else:
		# The archived mannequin has rigid leg pivots; sample its visible boot centers.
		var left_pivot: Node3D = view.get("left_leg")
		var right_pivot: Node3D = view.get("right_leg")
		left = view.to_local(left_pivot.to_global(Vector3(0,-0.58,-0.04)))
		right = view.to_local(right_pivot.to_global(Vector3(0,-0.58,-0.04)))
	return {"left":[left.x,left.y,left.z],"right":[right.x,right.y,right.z],"clip":clip}


func _measure_retreat_dodge() -> Dictionary:
	var forward: Vector3 = await _start_locked_movement()
	var player: CharacterBody3D = arena.space.bodies[&"player"]
	var origin := player.position
	_press(KEY_S)
	_press(KEY_SHIFT)
	var started := false
	for step in 16:
		await physics_frame
		arena._physics_process(1.0/60.0)
		if arena.world.snapshot().actors[&"player"].behavior == &"dodge":
			started = true
	var delta := player.position-origin
	if not started:
		failures.append("locked S+Shift did not invoke dodge")
	return {"keys":"Q then S+Shift","steps":16,"entered_dodge":started,
			"displacement_toward_target_m":delta.dot(forward),"displacement_along_move_key_m":delta.dot(-forward)}


func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	arena._input(event)

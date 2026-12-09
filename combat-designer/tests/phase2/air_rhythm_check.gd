extends Node
## Run the playable arena with real jump, attack and dodge edges on the physics clock.
const Arena = preload("res://samples/phase2/arena.gd")
const ArenaScene = preload("res://samples/phase2/arena.tscn")
const Recorder = preload("res://samples/phase2/devices/session_recorder.gd")

var arena: Arena
var player: CharacterBody3D
var rival: CharacterBody3D
var results: Array[Dictionary] = []

func _ready() -> void:
	arena = ArenaScene.instantiate() as Arena
	add_child(arena)
	arena.set_physics_process(false)
	arena.set_process_input(false)
	arena.debug = true
	player = arena.space.bodies[&"player"]
	rival = arena.space.bodies[&"rival"]
	_run.call_deferred()

func _key(code: Key, down: bool) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = code
	key.pressed = down
	arena._input(key)

func _tap(code: Key) -> void:
	_key(code,true)
	_key(code,false)

func _attack() -> void:
	for down: bool in [true,false]:
		var click := InputEventMouseButton.new()
		click.position = arena.camera.unproject_position(rival.position + Vector3.UP)
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = down
		arena._input(click)

func _raised_platform() -> StaticBody3D:
	var platform := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.2,0.2,1.2)
	collision.shape = box
	platform.add_child(collision)
	platform.position = Vector3(player.position.x,3.0,player.position.z)
	arena.add_child(platform)
	arena.space.teleport(&"player",platform.position+Vector3.UP*0.108,-player.global_basis.z)
	return platform

func _exercise(label: String, attack_step: int) -> Dictionary:
	arena._restart()
	var platform: StaticBody3D
	if label == "elevated":
		platform = _raised_platform()
	if label in ["far","elevated"]:
		var away := (rival.position-player.position).slide(Vector3.UP).normalized()
		arena.space.teleport(&"rival",rival.position+away*3,-away)
	var frames: Array[int] = []
	var active: Array[int] = []
	var land: Array[int] = []
	var ordinary_land: Array[int] = []
	var hits: Array[int] = []
	var hit_steps: Array[int] = []
	var last_tip := Vector3.ZERO
	var last_hand := Vector3.ZERO
	var last_feet := Vector3.ZERO
	var last_velocity_y := 0.0
	var last_active_tip := Vector3.ZERO
	var last_local_tip := Vector3.ZERO
	var last_local_hips := Vector3.ZERO
	var last_pose: StringName
	var last_frame := -1
	var last_clip_time := 0.0
	var last_land_position := Vector3.ZERO
	var freeze_steps := 0
	var max_freeze_motion := 0.0
	var max_air_accel_error := 0.0
	var blade_overlap := 0
	var blade_travel := 0.0
	var startup_travel := 0.0
	var recovery_travel := 0.0
	var landing_hips_travel := 0.0
	var clip_sync := true
	var touchdown := 0
	var touchdown_air_frame := -1
	var last_landing_step := 0
	var dodge_steps: Array[int] = []
	var air_to_fall := false
	var apex := 0.0
	var actual_landing_height := -1.0
	var max_landing_slide := 0.0
	for step: int in range(1,99):
		await get_tree().physics_frame
		var before: Dictionary = arena.world.snapshot().actors[&"player"]
		if step == 2: _tap(KEY_Q)
		if step == 3 and label == "elevated": _key(KEY_W,true)
		if step == 4: _tap(KEY_SPACE)
		if step == attack_step: _attack()
		if step == 9 and label == "elevated": _key(KEY_W,false)
		if label == "early" and before.behavior == &"air_land":
			# The first press must expire. The last survives until the free startup step.
			if before.frame in [2,18]: _tap(KEY_SHIFT)
		arena._physics_process(1.0/60.0)
		var view := arena.views[&"player"]
		var pose := view.animation_state()
		var marks := view.motion_landmarks()
		var tip: Vector3 = marks.sword_tip
		var hand: Vector3 = marks.sword_hand
		var local_tip := player.to_local(tip)
		var local_hips := player.to_local(marks.hips)
		var advanced: bool = last_pose == pose.action and int(pose.logic_frame) == last_frame+1
		if advanced and pose.action == &"air_attack":
			clip_sync = clip_sync and float(pose.time) > last_clip_time
			if pose.logic_frame < 16: startup_travel += local_tip.distance_to(last_local_tip)
			if pose.logic_frame > 22: recovery_travel += local_tip.distance_to(last_local_tip)
		if advanced and pose.action == &"air_land":
			clip_sync = clip_sync and float(pose.time) > last_clip_time
			landing_hips_travel += local_hips.distance_to(last_local_hips)
		last_pose = pose.action
		last_frame = pose.logic_frame
		last_clip_time = pose.time
		last_local_tip = local_tip
		last_local_hips = local_hips
		var events: Array[Dictionary] = arena.world._events
		for event: Dictionary in events:
			if event.actor == &"rival" and event.kind == "hit" and event.id == &"air_cut":
				hits.append(int(pose.logic_frame))
				hit_steps.append(step)
			if event.actor != &"player": continue
			if event.kind == "frozen":
				freeze_steps += 1
				max_freeze_motion = maxf(max_freeze_motion,maxf(tip.distance_to(last_tip),
						maxf(hand.distance_to(last_hand),player.position.distance_to(last_feet))))
			if event.kind == "transition" and event.id == &"landing":
				touchdown = step
				actual_landing_height = player.position.y
				last_land_position = player.position
				if pose.action == &"air_attack": touchdown_air_frame = pose.logic_frame
			if event.kind == "transition" and event.get("target") == &"fall" and pose.action == &"air_attack":
				air_to_fall = true
			if event.kind != "frame": continue
			var frame := int(event.frame)
			if event.id == &"air_attack":
				frames.append(frame)
				clip_sync = clip_sync and pose.action == event.id and pose.logic_frame == frame and pose.clip == &"1H_Melee_Attack_Slice_Diagonal"
				if not arena.world._actors[&"player"].grounded:
					max_air_accel_error = maxf(max_air_accel_error,absf((player.velocity.y-last_velocity_y)*60.0+19.0))
			elif event.id == &"air_land":
				land.append(frame)
				last_landing_step = step
				clip_sync = clip_sync and pose.action == event.id and pose.logic_frame == frame and pose.clip == &"Jump_Land"
				max_landing_slide = maxf(max_landing_slide,(player.position-last_land_position).slide(Vector3.UP).length())
			elif event.id == &"land":
				ordinary_land.append(frame)
			elif event.id == &"dodge" and frame == 0:
				dodge_steps.append(step)
		for shape: Dictionary in arena.space.debug_shapes:
			if shape.kind != "attack" or shape.actor != &"player" or shape.region != &"air_cut_edge": continue
			if not active.is_empty(): blade_travel += local_tip.distance_to(last_active_tip)
			active.append(int(pose.logic_frame))
			last_active_tip = local_tip
			var nearest := Geometry3D.get_closest_point_to_segment(shape.pos,hand,tip)
			if nearest.distance_to(shape.pos) <= float(shape.radius): blade_overlap += 1
		last_tip = tip
		last_hand = hand
		last_feet = player.position
		last_velocity_y = player.velocity.y
		apex = maxf(apex,player.position.y)
	if platform != null: platform.queue_free()
	return {"air_frames":frames,"active":active,"hits":hits,"hit_steps":hit_steps,
			"land":land,"ordinary_land":ordinary_land,"touchdown_step":touchdown,
			"touchdown_air_frame":touchdown_air_frame,"landing_height":actual_landing_height,
			"last_landing_step":last_landing_step,"dodge_steps":dodge_steps,"apex":apex,
			"natural_fall":air_to_fall,"freeze_steps":freeze_steps,"max_freeze_motion":max_freeze_motion,
			"max_air_acceleration_error":max_air_accel_error,"blade_frames_overlapping":blade_overlap,
			"blade_travel_m":blade_travel,"max_landing_slide_m":max_landing_slide,"clips_matched":clip_sync,
			"startup_sword_travel_m":startup_travel,"recovery_sword_travel_m":recovery_travel,
			"landing_hips_travel_m":landing_hips_travel,
			"rival_health":int(arena.world.snapshot().actors[&"rival"].health)}

func _record(label: String, passed: bool, data: Dictionary) -> void:
	results.append({"case":label,"passed":passed,"observations":data})

func _run() -> void:
	var normal: Dictionary = await _exercise("plain_jump",-1)
	_record("plain_jump_seven_frame_landing",normal.ordinary_land == range(7) and normal.air_frames.is_empty(),normal)
	var early: Dictionary = await _exercise("early",8)
	_record("near_air_cut_and_hitstop",early.active == range(16,23) and early.hits.size() == 1
			and early.rival_health == 89 and early.freeze_steps == 3 and early.max_freeze_motion < 0.00001,early)
	_record("visible_blade_and_natural_flight",early.clips_matched and early.blade_frames_overlapping == 7
			and early.blade_travel_m > 0.5 and early.max_air_acceleration_error < 0.001
			and early.startup_sword_travel_m > 0.1 and early.recovery_sword_travel_m > 0.1
			and early.landing_hips_travel_m > 0.03
			and absf(early.apex-normal.apex)<0.001,early)
	_record("early_attack_recovers_in_air_and_on_floor",early.touchdown_air_frame > 22
			and early.land == range(20) and early.max_landing_slide_m < 0.001
			and early.dodge_steps == [int(early.last_landing_step)+1],early)
	var late: Dictionary = await _exercise("late",int(normal.touchdown_step)-5)
	_record("late_press_touches_down_before_active",late.air_frames == range(5) and late.active.is_empty()
			and late.hits.is_empty() and late.rival_health == 100 and late.land == range(20),late)
	var edge: Dictionary = await _exercise("touchdown_on_first_active",int(normal.touchdown_step)-17)
	_record("touchdown_retains_last_active_frame_and_hit",edge.touchdown_air_frame == 16 and edge.active == [16]
			and edge.hits == [16] and edge.hit_steps == [edge.touchdown_step] and edge.land == range(20),edge)
	var far: Dictionary = await _exercise("far",8)
	_record("out_of_reach_remains_a_miss",far.active == range(16,23) and far.hits.is_empty()
			and far.rival_health == 100 and far.touchdown_step == normal.touchdown_step,far)
	var elevated: Dictionary = await _exercise("elevated",8)
	_record("full_air_recovery_on_platform_jump",elevated.air_frames == range(46) and elevated.active == range(16,23)
			and elevated.apex > 4.0 and elevated.natural_fall and elevated.ordinary_land == range(7)
			and elevated.landing_height < 0.02 and elevated.land.is_empty(),elevated)
	var passed := results.all(func(r: Dictionary) -> bool: return r.passed)
	var directory := "user://air-rhythm"
	for option: String in OS.get_cmdline_user_args():
		if option.begins_with("--evidence-dir="): directory = option.trim_prefix("--evidence-dir=")
	directory = ProjectSettings.globalize_path(directory)
	DirAccess.make_dir_recursive_absolute(directory)
	var output := FileAccess.open(directory.path_join("air-rhythm.json"),FileAccess.WRITE)
	if output == null:
		push_error("Cannot write air-rhythm.json")
		get_tree().quit(2)
		return
	output.store_string(JSON.stringify(Recorder.portable({"passed":passed,"checks":results,
			"executable":OS.get_executable_path(),"editor_build":OS.has_feature("editor"),
			"input":"scripted keyboard and mouse through playable arena input"}),"\t")+"\n")
	output.close()
	print("Air attack rhythm: ",passed)
	get_tree().quit(0 if passed else 1)

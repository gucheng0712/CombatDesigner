extends SceneTree
## GD-SNG --headless --path combat-designer --script <this file> -- <evidence directory>
const Training = preload("res://samples/phase5/poses/training_pose.tres")
const Knight = preload("res://samples/phase5/poses/knight_pose.tres")
const Fighter = preload("res://samples/phase2/fighter_view.gd")
const Signed = preload("res://samples/phase4/fighter.tres")
const Launcher = preload("res://samples/phase5/mixed/launcher.tres")
const Definition = preload("res://addons/combat_designer/behavior_def.gd")
const Actor = preload("res://addons/combat_designer/actor_state.gd")
const Track = preload("res://addons/combat_designer/behavior_track.gd")
const Attack = preload("res://addons/combat_designer/spatial/attack_region.gd")
const Hurt = preload("res://addons/combat_designer/spatial/hurt_region.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Fixture = preload("res://tests/phase2/collision_fixture.gd")
const Library = preload("res://addons/combat_designer/behavior_library.gd")
var rows: Array[Dictionary] = []
var destination: String


func _initialize() -> void:
	_run.call_deferred()


func _check(label: String, passed: bool, observation: Variant) -> void:
	rows.append({"case":label, "passed":passed, "observed":observation})
	if not passed:
		printerr(label, " ", observation)


func _action(count: int) -> Definition:
	var action := Definition.new()
	action.animation_clip = &"Rest"
	action.gravity_scale = 0
	action.frame_count = count
	action.behavior_id = StringName("rest_" + str(count))
	return action


func _run() -> void:
	destination = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(destination)
	_knight_profiles()
	_motion_scale()
	await _hurt_bindings()
	var passed := not rows.is_empty() and rows.all(func(row: Dictionary) -> bool: return row.passed)
	var report := FileAccess.open(destination.path_join("bindings.json"), FileAccess.WRITE)
	report.store_string(JSON.stringify({"passed":passed, "checks":rows, "engine":Engine.get_version_info().string}, "  "))
	report.close()
	print("Pose bindings ", passed, " (", rows.size(), ")")
	quit(0 if passed else 1)


func _knight_profiles() -> void:
	var config := Signed.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as CDCharacterConfig
	config.pose_rig = Knight
	var light := config.graph.node_for(&"light_attack").definition
	var region := light.tracks[0].regions[0] as Attack
	region.reference_mode = Attack.Mode.SOCKET
	region.socket_id = &"weapon_hand"
	var problems := config.validation_errors()
	_check("legacy graph with knight socket", problems.is_empty(), problems)
	var view := Fighter.new()
	root.add_child(view)
	view.build(false)
	var sampler := Knight.create_sampler()
	var copied := light.duplicate(true) as Definition
	copied.pose_profile = light.behavior_id
	copied.behavior_id = &"copied_light"
	for action: Definition in [light, copied, Launcher]:
		var baked := Knight.extract_trajectory(action, &"weapon_hand")
		var samples: Array[Dictionary] = []
		var matched: bool = baked.errors.is_empty()
		for frame in action.frame_count:
			view.pose(action.behavior_id, frame, false, Vector3.ZERO, Vector3.FORWARD, action)
			var track := action.tracks[2 if action == Launcher else 0] as Track
			if frame < track.start_frame or frame >= track.end_frame:
				continue
			var hand: Vector3 = view.motion_landmarks().sword_hand
			var sample := sampler.sample(action, &"weapon_hand", frame)
			var visible := view.animation_state()
			if sample.has("error") or not baked.errors.is_empty():
				matched = false
				samples.append({"frame":frame, "errors":baked.errors})
				continue
			var live_error := hand.distance_to(sample.transform.origin)
			var baked_error := hand.distance_to(baked.trajectory.pose_at(frame).origin)
			matched = matched and visible.clip == sample.clip and is_equal_approx(visible.time, sample.time)
			matched = matched and live_error <= 0.001 and baked_error <= 0.001
			samples.append({"frame":frame, "clip":sample.clip, "time":sample.time, "visible":hand,
					"socket_error_m":live_error, "trajectory_error_m":baked_error})
		_check("active frames " + String(action.behavior_id), matched and not samples.is_empty(), samples)
	view.free()
	copied.pose_profile = &"dodge"
	var invalid := Knight.extract_trajectory(copied, &"weapon_hand")
	_check("dynamic profile requires a clip", not invalid.errors.is_empty(), invalid.errors)


func _motion_scale() -> void:
	for factor: float in [0.5, 1.0, 2.0]:
		var rig := Training.duplicate() as CDPoseRig
		var source := rig.model.instantiate()
		var source_bones := source.get_node(rig.skeleton_path) as Skeleton3D
		source_bones.motion_scale = factor
		rig.model = PackedScene.new()
		var packed := rig.model.pack(source)
		source.free()
		var instance := rig.model.instantiate()
		root.add_child(instance)
		var bones := instance.get_node(rig.skeleton_path) as Skeleton3D
		var player := instance.get_node(rig.player_path) as AnimationPlayer
		player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		var action := _action(10)
		player.play(action.animation_clip)
		player.seek(0.0, true, true)
		var actual := bones.get_bone_global_pose(bones.find_bone("Wrist")).origin
		var logical: Vector3 = rig.create_sampler().sample(action, &"weapon_hand", 0).transform.origin
		var baked: Vector3 = rig.extract_trajectory(action, &"weapon_hand").trajectory.pose_at(0).origin
		_check("motion_scale " + str(factor), packed == OK and is_equal_approx(actual.y, factor)
				and actual.distance_to(logical) < 0.001 and actual.distance_to(baked) < 0.001,
				{"visible":actual, "socket":logical, "trajectory":baked})
		# The same wrist has no position keys in Swing and keeps its unscaled rest offset.
		action.animation_clip = &"Swing"
		var rest: Vector3 = rig.create_sampler().sample(action, &"weapon_hand", 0).transform.origin
		_check("unkeyed rest " + str(factor), rest.is_equal_approx(Vector3.UP), rest)
		instance.free()


func _hurt_bindings() -> void:
	var host := Node3D.new()
	root.add_child(host)
	var space := Space.new()
	var attack := Attack.new()
	attack.region_id = &"tip"
	attack.offset = Vector3.UP
	attack.radius = 0.08
	var track := Track.new()
	track.track_id = &"swing"
	track.kind = &"attack"
	track.end_frame = 10
	track.regions.append(attack)
	var source := _action(10)
	source.tracks.append(track)
	var short := _action(10)
	var long := _action(12)
	var actors := {}
	for id: StringName in [&"source", &"target"]:
		var actor := Actor.new()
		actor.id = id
		actor.begin_behavior(source if id == &"source" else short)
		actors[id] = actor
		space.register_actor(id, Fixture.actor(host, Vector3.ZERO, Vector3.FORWARD, false))
	actors.source.attack_segments[&"swing"] = true
	var region := Hurt.new()
	region.reference_mode = Hurt.Mode.SOCKET
	region.socket_id = &"weapon_hand"
	region.offset = Vector3.ZERO
	space.set_hurt_region(&"target", region)
	var errors := space.validate_hurt_regions(&"target", [short])
	_check("missing skeleton rejected", not errors.is_empty(), errors)
	space.bind_pose_rig(&"target", Training)
	errors = space.validate_hurt_regions(&"target", [short, long])
	_check("valid socket accepted", errors.is_empty(), errors)
	region.reference_mode = Hurt.Mode.TRAJECTORY
	region.trajectory = Training.extract_trajectory(short, region.socket_id).trajectory
	var single_path := destination.path_join("single-torso.tres")
	var single_saved := ResourceSaver.save(region, single_path)
	region = ResourceLoader.load(single_path, "", ResourceLoader.CACHE_MODE_IGNORE) as Hurt
	space.set_hurt_region(&"target", region)
	_check("reopened old single trajectory", single_saved == OK and region.trajectories_by_behavior.is_empty()
			and region.binding_error(short).is_empty(), region.trajectory.positions.size())
	await physics_frame
	errors = space.validate_hurt_regions(&"target", [short, long])
	_check("legacy single track catches mismatched action", errors.size() == 1 and "rest_12" in errors[0], errors)
	var target := actors.target as Actor
	target.begin_behavior(long)
	var fallback := space.advance(1, actors)
	_check("bypassed preflight cannot disable the only hurt volume",
			space.faults.size() == 1 and fallback.contacts.size() == 1, space.faults.duplicate())
	region.trajectories_by_behavior[short.behavior_id] = region.trajectory
	errors = space.validate_hurt_regions(&"target", [short, long])
	_check("mapped actions require coverage", errors.size() == 1 and "rest_12" in errors[0], errors)
	region.trajectories_by_behavior[long.behavior_id] = Training.extract_trajectory(long, region.socket_id).trajectory
	region.trajectories_by_behavior[long.behavior_id].positions[0] += Vector3.UP * 0.25
	region.trajectory = null
	var path := destination.path_join("mapped-torso.tres")
	var saved := ResourceSaver.save(region, path)
	var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Hurt
	space.set_hurt_region(&"target", loaded)
	errors = space.validate_hurt_regions(&"target", [short, long])
	_check("reopened two-action mapping", saved == OK and errors.is_empty()
			and Library.diagnostics(loaded).is_empty() and loaded.trajectories_by_behavior.size() == 2, errors)
	var step := 1
	for action: Definition in [short, long, short]:
		step += 1
		target.begin_behavior(action)
		var outcome := space.advance(step, actors)
		var height := 1.25 if action == long else 1.0
		var actual_height := -1.0
		for shape: Dictionary in space.debug_shapes:
			if shape.kind == "hurt" and shape.actor == &"target":
				actual_height = shape.pos.y
		_check("contact on step %d / %s" % [step, action.behavior_id], outcome.contacts.size() == 1
				and space.faults.is_empty() and is_equal_approx(actual_height, height),
				{"height_m":actual_height, "contacts":outcome.contacts, "faults":space.faults.duplicate()})
	host.free()

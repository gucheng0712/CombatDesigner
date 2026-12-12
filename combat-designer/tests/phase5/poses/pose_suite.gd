extends Node3D
const TRAINING = preload("res://samples/phase5/poses/training_pose.tres")
const KNIGHT = preload("res://samples/phase5/poses/knight_pose.tres")
const Definition = preload("res://addons/combat_designer/behavior_def.gd")
const Actor = preload("res://addons/combat_designer/actor_state.gd")
const Track = preload("res://addons/combat_designer/behavior_track.gd")
const Attack = preload("res://addons/combat_designer/spatial/attack_region.gd")
const Hurt = preload("res://addons/combat_designer/spatial/hurt_region.gd")
const Rig = preload("res://addons/combat_designer/spatial/pose_rig.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Fixture = preload("res://tests/phase2/collision_fixture.gd")
var checks: Array[Dictionary] = []
var rows: Array[Dictionary] = []
var space: Space
var host: Node3D
var actors: Dictionary = {}
var attack: Attack
var target_region: Hurt
var definition: Definition
var tick := 0
var dest := "user://pose-suite"

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--pose-output="):
			dest = arg.trim_prefix("--pose-output=")
	DirAccess.make_dir_recursive_absolute(dest)
	await get_tree().physics_frame
	_compare_engine(TRAINING, &"Swing")
	_compare_engine(KNIGHT, &"1H_Melee_Attack_Chop")
	_edit_and_reopen()
	await _rotation_tests()
	await _edge_tests()
	await _path_tests()
	var passed := checks.size() >= 31 and checks.all(func(item: Dictionary) -> bool: return item.passed)
	var file := FileAccess.open(dest.path_join("results.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"passed":passed, "checks":checks, "samples":rows}, "\t"))
	file.close()
	print("POSE-SUITE ",passed," ",checks.size()," assertion groups")
	get_tree().quit(0 if passed else 1)

func _check(label: String, accepted: bool, actual: Variant) -> void:
	checks.append({"case":label, "passed":accepted, "actual":actual})
	if not accepted:
		printerr("POSE FAIL ", label, " ", actual)

func _action(clip: StringName, count: int) -> Definition:
	var result := Definition.new()
	result.behavior_id = clip
	result.animation_clip = clip
	result.frame_count = count
	result.gravity_scale = 0.0
	return result

func _compare_engine(rig: Rig, clip: StringName) -> void:
	var action := _action(clip, 40)
	var sample := rig.create_sampler()
	var proposal := rig.extract_trajectory(action, &"weapon_hand")
	if not proposal.errors.is_empty():
		_check("extract "+String(clip), false, Array(proposal.errors))
		return
	var scene := rig.model.instantiate() as Node3D
	scene.transform = rig.model_to_actor * scene.transform
	add_child(scene)
	var skel := scene.get_node(rig.skeleton_path) as Skeleton3D
	var player := scene.get_node(rig.player_path) as AnimationPlayer
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	player.play(clip)
	var bone := skel.find_bone(rig.sockets[&"weapon_hand"])
	var root := skel.find_bone(rig.motion_root_bone)
	var ancestor := bone
	while ancestor >= 0 and ancestor != root:
		ancestor = skel.get_bone_parent(ancestor)
	var max_position := 0.0
	var max_rotation := 0.0
	var max_extracted := 0.0
	var max_extracted_angle := 0.0
	for frame in action.frame_count:
		var value := sample.sample(action, &"weapon_hand", frame)
		player.seek(value.time, true, true)
		var actual := skel.get_bone_global_pose(bone)
		if root >= 0 and ancestor == root:
			actual = skel.get_bone_global_rest(root) * skel.get_bone_global_pose(root).affine_inverse() * actual
		actual = skel.global_transform * actual
		var mounted: Transform3D = value.transform
		var extracted: Transform3D = proposal.trajectory.pose_at(frame)
		max_position = maxf(max_position, actual.origin.distance_to(mounted.origin))
		max_rotation = maxf(max_rotation, rad_to_deg(actual.basis.get_rotation_quaternion().angle_to(mounted.basis.get_rotation_quaternion())))
		max_extracted = maxf(max_extracted, mounted.origin.distance_to(extracted.origin))
		max_extracted_angle = maxf(max_extracted_angle, rad_to_deg(mounted.basis.get_rotation_quaternion().angle_to(extracted.basis.get_rotation_quaternion())))
		rows.append({"case":String(clip),"frame":frame,"bone":value.bone,"time":value.time,
				"live":mounted.origin,"engine":actual.origin,"extracted":extracted.origin,"rotation":mounted.basis.get_rotation_quaternion()})
	scene.free()
	_check("real Skeleton3D "+String(clip), max_position <= 0.001 and max_rotation <= 0.1, [max_position, max_rotation])
	_check("trajectory "+String(clip), max_extracted <= 0.001 and max_extracted_angle <= 0.1, [max_extracted,max_extracted_angle])

func _edit_and_reopen() -> void:
	var action := _action(&"Swing", 3)
	var proposal := TRAINING.extract_trajectory(action,&"weapon_hand")
	if not proposal.errors.is_empty():
		_check("authoring extraction",false,proposal.errors)
		return
	var old: Transform3D = proposal.trajectory.pose_at(1)
	proposal.trajectory.positions[1] += Vector3.UP * 0.5
	var path := dest.path_join("hand-edited.tres")
	var saved := ResourceSaver.save(proposal.trajectory,path)
	var reopened := ResourceLoader.load(path,"",ResourceLoader.CACHE_MODE_IGNORE)
	action.animation_start = 0.25
	var fresh := TRAINING.extract_trajectory(action,&"weapon_hand")
	var invalid := TRAINING.extract_trajectory(action,&"missing")
	_check("edit, save, reload, re-extract", saved == OK and reopened.pose_at(1).origin.is_equal_approx(old.origin + Vector3.UP*0.5)
			and reopened.source_revision != fresh.trajectory.source_revision and not invalid.errors.is_empty()
			and reopened.positions[1] == proposal.trajectory.positions[1], [fresh.trajectory.source_revision, reopened.source_revision, Array(invalid.errors)])

func _fresh(mode: int, sweep: bool, count: int = 2) -> void:
	if is_instance_valid(host):
		host.free()
	host = Node3D.new()
	add_child(host)
	actors.clear()
	space = Space.new()
	definition = _action(&"Swing",count)
	var target_action := _action(&"Rest",count)
	attack = Attack.new()
	attack.region_id = &"tip"
	attack.reference_mode = mode
	attack.socket_id = &"weapon_hand"
	if mode == 2:
		attack.trajectory = TRAINING.extract_trajectory(definition,attack.socket_id).trajectory
	attack.offset = Vector3.FORWARD * 1.5
	attack.radius = 0.08
	attack.sweep = sweep
	var track := Track.new()
	track.kind = &"attack"
	track.track_id = &"swing"
	track.start_frame = 0
	track.end_frame = count
	track.regions.append(attack)
	var local := Attack.new()
	local.region_id = &"local_control"
	local.offset = Vector3(6,1,0)
	track.regions.append(local)
	definition.tracks.append(track)
	for id: StringName in [&"source", &"target"]:
		var pos := Vector3.ZERO if id == &"source" else Vector3(0,0,-1.5)
		space.register_actor(id, Fixture.actor(host,pos,Vector3.FORWARD,false))
		space.bind_pose_rig(id, TRAINING)
		var a := Actor.new()
		a.id = id
		a.begin_behavior(definition if id == &"source" else target_action)
		actors[id] = a
	actors.source.attack_segments[&"swing"] = true
	target_region = Hurt.new()
	target_region.part = &"hand"
	target_region.reference_mode = 1
	target_region.socket_id = &"weapon_hand"
	target_region.offset = Vector3.ZERO
	target_region.radius = 0.08
	space.set_hurt_region(&"target", target_region)
	await get_tree().physics_frame

func _advance(frame: int) -> Dictionary:
	actors.source.frame = frame
	actors.target.frame = frame
	tick += 1
	var outcome := space.advance(tick, actors)
	rows.append({"case":"spatial", "frame":frame,"reference":attack.reference_mode,"step":tick,"contacts":outcome.contacts,
			"shapes":space.debug_shapes.duplicate(), "stats":space.stats.duplicate(), "faults":space.faults.duplicate()})
	return outcome

func _rotation_tests() -> void:
	for mode in [1,2]:
		for sweep in [false,true]:
			await _fresh(mode,sweep)
			var first := _advance(0)
			var second := _advance(1)
			var match_count := 1 if sweep else 0
			_check("rotating-volume mode%d sweep%s" % [mode,sweep], first.contacts.is_empty() and second.contacts.size() == match_count and space.faults.is_empty(),second.contacts)
			if not second.contacts.is_empty():
				_check("mounted hurt region",second.contacts[0].part == &"hand" and second.contacts[0].segment == &"swing",second.contacts[0].part)
			var local_shape := _shape(&"source",&"local_control")
			_check("same-segment local control",local_shape.is_equal_approx(Vector3(6,1,0)),local_shape)
	await _fresh(1,true)
	space.max_subdivisions = 1
	_advance(0)
	_advance(1)
	_check("subdivision budget and interval", "subdivision budget [0,1]" in str(space.faults),space.faults.duplicate())

func _shape(id: StringName, region: StringName) -> Vector3:
	for entry in space.debug_shapes:
		if entry.kind in ["attack","hurt"] and entry.actor == id and entry.region == region:
			return entry.pos
	return Vector3.INF

func _edge_tests() -> void:
	await _fresh(1,true,3)
	_advance(0)
	attack.socket_id = &"absent"
	_advance(1)
	_check("invalid mapping points to actor/action/region/socket",
			"source" in str(space.faults) and "tip" in str(space.faults) and "Swing" in str(space.faults) and "absent" in str(space.faults)
			and _shape(&"source",&"local_control").is_finite(),space.faults.duplicate())
	attack.socket_id = &"weapon_hand"
	var start := Vector3(5,2,1)
	space.teleport(&"source",start,Vector3.RIGHT)
	_advance(2)
	var sampler := TRAINING.create_sampler()
	var local: Transform3D = sampler.sample(definition,attack.socket_id,2).transform
	var wanted := space.bodies.source.global_transform * (local * attack.offset)
	_check("moving and rotating actor applies pose once", _shape(&"source",&"tip").distance_to(wanted) <= 0.001,wanted)
	actors.source.frozen_this_step = true
	var paused := _advance(2)
	_check("frozen attacker issues no query",paused.contacts.is_empty() and not _shape(&"source",&"tip").is_finite(),paused.contacts)
	await _fresh(1,false,3)
	var blend_rig := TRAINING.duplicate() as Rig
	blend_rig.blend_frames = 3
	space.bind_pose_rig(&"source",blend_rig)
	var old := _action(&"Rest",3)
	actors.source.begin_behavior(old)
	_advance(0)
	actors.source.begin_behavior(definition)
	actors.source.attack_segments[&"swing"] = true
	_advance(0)
	var b: Transform3D = sampler.sample(old,attack.socket_id,0).transform
	var c: Transform3D = sampler.sample(definition,attack.socket_id,0).transform
	var expected := b.interpolate_with(c,smoothstep(0,1,1.0/3.0)) * attack.offset
	_check("behavior entry logical blend",_shape(&"source",&"tip").distance_to(expected) <= 0.001,expected)

func _path_tests() -> void:
	for sweep in [false, true]:
		await _fresh(1,sweep,3)
		attack.offset = Vector3.ZERO
		space.teleport(&"target",Vector3.LEFT)
		space.set_velocity(&"target",Vector3.RIGHT*120.0)
		var crossed := _advance(0)
		_check("target crosses fixed socket, sweep="+str(sweep), crossed.contacts.size() == (1 if sweep else 0),crossed.contacts)
		await _fresh(2,sweep,3)
		attack.offset = Vector3.ZERO
		space.teleport(&"source",Vector3.LEFT*2.0)
		space.teleport(&"target",Vector3.LEFT*0.7)
		space.register_actor(&"second", Fixture.actor(host,Vector3.RIGHT*0.7,Vector3.FORWARD,false))
		space.bind_pose_rig(&"second",TRAINING)
		space.set_hurt_region(&"second",target_region)
		var second := Actor.new()
		second.id = &"second"
		second.begin_behavior(actors.target.behavior)
		actors[&"second"] = second
		space.set_velocity(&"source",Vector3.RIGHT*240.0)
		var crossings := _advance(0)
		_check("two targets on actual path, sweep="+str(sweep),crossings.contacts.size() == (2 if sweep else 0),crossings.contacts)
	await _fresh(1,true,3)
	attack.offset = Vector3.ZERO
	space.teleport(&"target", Vector3.ZERO)
	space.set_velocity(&"target",Vector3.RIGHT*120)
	var overlap := _advance(0)
	_check("starting overlap",overlap.contacts.size() == 1 and is_zero_approx(overlap.contacts[0].time),overlap.contacts)
	await _fresh(1,true,3)
	attack.offset = Vector3.ZERO
	space.teleport(&"source",Vector3.LEFT*2)
	space.teleport(&"target",Vector3.RIGHT)
	Fixture.wall(host,Vector3(0,1,0),Vector3(0.18,4,5))
	await get_tree().physics_frame
	space.set_velocity(&"source",Vector3.RIGHT*240)
	var blocked := _advance(0)
	var path: Dictionary = space.last_details.paths.source
	_check("wall limits actual mounted sweep",blocked.contacts.is_empty() and path.actual.x < -0.38 and path.expected.x > 1.9,path)
	space.teleport(&"source",Vector3.RIGHT*3)
	var blink := _advance(1)
	_check("teleport breaks prior sweep",blink.contacts.is_empty(),blink.contacts)
	await _fresh(1,true,3)
	attack.offset = Vector3.ZERO
	space.teleport(&"source",Vector3.LEFT*2)
	space.teleport(&"target",Vector3.ZERO)
	actors.source.attack_segments.clear()
	space.set_velocity(&"source",Vector3.RIGHT*240)
	var closed := _advance(0)
	space.set_velocity(&"source",Vector3.ZERO)
	var track: Track = definition.tracks[0]
	track.start_frame = 1
	actors.source.attack_segments[&"swing"] = true
	var open := _advance(1)
	_check("inactive travel breaks reopened interval",closed.contacts.is_empty() and open.contacts.is_empty(),open.contacts)
	await _fresh(1,false,3)
	attack.offset = Vector3.ZERO
	Fixture.floor_body(host)
	space.teleport(&"source",Vector3.UP * 0.04)
	await get_tree().physics_frame
	space.set_velocity(&"source",Vector3.DOWN * 4)
	var landing := _advance(1)
	var center := _shape(&"source",&"tip")
	_check("landing uses resolved transform",landing.movement.source.landed and center.distance_to(space.bodies.source.position+Vector3.UP) <= 0.001,[landing.movement.source,center])
	await _fresh(1,true,3)
	attack.offset = Vector3.ZERO
	space.teleport(&"target",Vector3.LEFT)
	actors.source.frozen_this_step = true
	space.set_velocity(&"target",Vector3.RIGHT*120)
	var frozen := _advance(0)
	actors.source.frozen_this_step = false
	space.set_velocity(&"target",Vector3.ZERO)
	var thaw := _advance(0)
	_check("target crosses suspended source before thaw",frozen.contacts.is_empty() and thaw.contacts.is_empty(),[frozen.contacts,thaw.contacts])
	actors.target.frozen_this_step = true
	space.teleport(&"source",space.bodies.target.position)
	var third := _advance(1)
	_check("frozen target still receives outside attack",third.contacts.size() == 1,third.contacts)

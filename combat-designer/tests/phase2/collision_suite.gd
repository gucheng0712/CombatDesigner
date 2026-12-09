extends Node3D

## Runs inside physics ticks against the same solid bodies, adapter and rule
## world as the playable arena. No geometric contacts are supplied by tests.
const World = preload("res://addons/combat_designer/world.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Region = preload("res://addons/combat_designer/spatial/attack_region.gd")
const Definition = preload("res://addons/combat_designer/behavior_def.gd")
const Track = preload("res://addons/combat_designer/behavior_track.gd")
const Fixture = preload("collision_fixture.gd")
const WARMUP: int = 20
const SAMPLE: int = 120
const POSITION_TOLERANCE: float = 0.01
const DEFAULT_HURT := {"part":&"torso","offset":Vector3(0,0.9,0),"radius":0.16}

var world: World
var space: Space
var host: Node3D
var checks: Array[Dictionary] = []
var metrics: Array[Dictionary] = []
var attack: Definition
var idle: Definition
var zone: Region
var track: Track


func _ready() -> void:
	await get_tree().physics_frame
	await _pose_tests()
	await _filters()
	await _sweep_tests()
	await _breaks()
	await _ledger()
	await _playback()
	await _capacity()
	await _measure()
	_finish()


func _fresh(positions: Dictionary, solid: bool = false, reverse: bool = false) -> void:
	if is_instance_valid(host):
		host.free()
	host = Node3D.new()
	add_child(host)
	Fixture.floor_body(host)
	world = World.new()
	space = Space.new()
	world.spatial_step = space.advance
	attack = _definition(&"attack")
	idle = _definition(&"idle")
	zone = Region.new()
	zone.offset = Vector3(0,0.9,0)
	zone.radius = 0.13
	zone.interrupt = false
	zone.attacker_freeze = 0
	zone.target_freeze = 0
	track = _track(&"edge", &"attack", 0, attack.frame_count)
	track.regions.append(zone)
	attack.tracks.append(track)
	world.add_behavior(attack)
	world.add_behavior(idle)
	var ids := positions.keys()
	if reverse:
		ids.reverse()
	for id: StringName in ids:
		var body := Fixture.actor(host,positions[id],Vector3.FORWARD,solid)
		space.register_actor(id, body)
		space.set_hurtboxes(id, [DEFAULT_HURT])
		var initial: StringName = &"attack" if id == &"source" else &"idle"
		world.add_actor(id, initial, 20, 100, &"idle", &"idle")


func _definition(id: StringName) -> Definition:
	var def := Definition.new()
	def.behavior_id = id
	def.frame_count = 512
	def.loop = true
	def.gravity_scale = 0.0
	def.turn_during_action = true
	return def


func _track(id: StringName, kind: StringName, start: int, end: int) -> Track:
	var result := Track.new()
	result.track_id = id
	result.kind = kind
	result.start_frame = start
	result.end_frame = end
	return result


func _check(id: String, description: String, ok: bool, actual: Variant) -> void:
	checks.append({"case":id, "description":description, "passed":ok, "actual":actual})
	if not ok:
		printerr("COLLISION FAIL ", id, " ", description, " ", actual)


func _info(report: Dictionary) -> Dictionary:
	return {"step":report.step,"poses":report.spatial.movement,"contacts":report.spatial.contacts,
			"paths":space.last_details.paths,"shapes":space.debug_shapes.duplicate(true),
			"health":world.values.health(&"target"),"faults":space.faults.duplicate()}


func _pose_tests() -> void:
	for mode: int in 4:
		var initial_x: float = 0.0 if mode < 2 else 2.0
		var y: float = 4.0 if mode == 3 else 1.0
		_fresh({&"source":Vector3(0,1,0), &"target":Vector3(initial_x,y,0)})
		zone.sweep = mode == 1
		space.set_velocity(&"target",Vector3(120 if mode < 2 else -120,0,0))
		await get_tree().physics_frame
		var r := world.step()
		var found: bool = r.spatial.contacts.size() == 1
		var expect: bool = mode in [1,2]
		var end: Vector3 = r.spatial.movement.target.position
		var ok := found == expect and absf(end.x - (2.0 if mode < 2 else 0.0)) <= POSITION_TOLERANCE
		if mode == 1 and found:
			ok = ok and is_zero_approx(r.spatial.contacts[0].time)
		var titles := ["终点已离开","路径起点重叠","受击区同一步移入终点","平面相交但高度分离"]
		_check("C1",titles[mode],ok and space.faults.is_empty(),_info(r))


func _filters() -> void:
	_fresh({&"source":Vector3(0,1,0), &"target":Vector3(0,1,0)})
	zone.mask = 16
	await get_tree().physics_frame
	var rejected := world.step()
	zone.mask = 8
	var accepted := world.step()
	_check("C1","攻受区域按层与掩码过滤",rejected.spatial.contacts.is_empty() and accepted.spatial.contacts.size() == 1,
			{"masked":rejected.spatial.contacts,"matched":accepted.spatial.contacts})


func _sweep_tests() -> void:
	for mode: int in 5:
		var positions := {&"source":Vector3(-2,1,0), &"target":Vector3(0,1,0)}
		if mode == 2:
			positions = {&"source":Vector3(0,1,0), &"target":Vector3(0,1,-1.5)}
		elif mode == 3:
			positions = {&"source":Vector3(0,1,0), &"target":Vector3(-2,1,0)}
		elif mode == 4:
			positions[&"target"] = Vector3(-0.65,1,0)
			positions[&"second"] = Vector3(0.65,1,0)
		_fresh(positions)
		zone.sweep = mode != 0
		if mode == 2:
			zone.offset = Vector3(0,0.9,-1.5)
			track.end_frame = 1
			zone.yaw_start_degrees = -70
			zone.yaw_travel_degrees = 140
		elif mode < 2:
			attack.frame_count = 1
			track.end_frame = 1
			attack.motion_curve = Curve.new()
			attack.motion_curve.add_point(Vector2.ZERO)
			attack.motion_curve.add_point(Vector2.ONE)
			attack.motion_distance = 4.0
			space.teleport(&"source",positions.source,Vector3.RIGHT)
		else:
			space.set_velocity(&"target" if mode == 3 else &"source",Vector3.RIGHT * 240.0)
		await get_tree().physics_frame
		var r := world.step()
		var count: int = r.spatial.contacts.size()
		var ok: bool = count == (0 if mode == 0 else (2 if mode == 4 else 1))
		if mode == 2 and count == 1:
			ok = ok and float(r.spatial.contacts[0].time) > 0.20 and float(r.spatial.contacts[0].time) < 0.55
		if mode == 4:
			ok = ok and world.values.health(&"second") == 90 and world.values.health(&"target") == 90
			space.set_velocity(&"source", Vector3.LEFT * 240)
			var back := world.step()
			ok = ok and back.spatial.contacts.size() == 2 and world.values.health(&"second") == 90 and world.values.health(&"target") == 90
		_check("C2",["高速仅终点","高速开启路径","纯旋转弧线","目标横穿静止攻击区","穿过两靶后同段返回"][mode],ok and space.faults.is_empty(),{"step":r.step,"movement":r.spatial.movement,"contacts":r.spatial.contacts,"queries":space.stats.queries})


func _breaks() -> void:
	_fresh({&"source":Vector3(-2,1,0),&"target":Vector3(1,1,0)})
	zone.sweep = true
	var wall := Fixture.wall(host,Vector3(0,2,0),Vector3(0.18,4,5))
	space.set_velocity(&"source",Vector3.RIGHT * 240)
	await get_tree().physics_frame
	var blocked := world.step()
	var path: Dictionary = space.last_details.paths.source
	var wall_proof := _info(blocked)
	var wall_shape := wall.get_child(0) as CollisionShape3D
	var box := wall_shape.shape as BoxShape3D
	wall_proof["wall"] = {"center":wall_shape.global_position,"size":box.size}
	var body_shape := space.bodies[&"source"].get_child(0) as CollisionShape3D
	var capsule := body_shape.shape as CapsuleShape3D
	wall_proof["capsule"] = {"center":body_shape.global_position,"height":capsule.height,"radius":capsule.radius}
	_check("C3","实际运动受墙截断",blocked.spatial.contacts.is_empty() and path.expected.x > 1.9 and path.actual.x < -0.38,wall_proof)
	_fresh({&"source":Vector3(-2,1,0),&"target":Vector3(0,1,0)})
	zone.sweep = true
	track.start_frame = 1
	track.end_frame = 2
	var reopened := _track(&"reopen",&"attack",3,4)
	reopened.regions.append(zone)
	attack.tracks.append(reopened)
	await get_tree().physics_frame
	var traces: Array = []
	for v: float in [240,0,-240,0]:
		space.set_velocity(&"source", Vector3.RIGHT * v)
		traces.append(_info(world.step()))
	var ok := true
	for r: Dictionary in traces:
		ok = ok and r.contacts.is_empty()
	_check("C3","开启前、关闭期间、重新开启均不回接轨迹",ok,traces)
	_fresh({&"source":Vector3(-2,1,0),&"target":Vector3(0,1,0)})
	zone.sweep = true
	await get_tree().physics_frame
	var previous := world.step()
	space.teleport(&"source",Vector3(2,1,0))
	var teleported := world.step()
	var break_seen := false
	for marker: Dictionary in space.debug_shapes:
		if marker.kind == "break" and marker.actor == &"source":
			break_seen = true
	var reset_proof := _info(teleported)
	reset_proof["previous_step"] = previous.step
	reset_proof["previous_source_position"] = previous.spatial.movement.source.position
	_check("C3","瞬移后从新起点取样并标记断点",teleported.spatial.contacts.is_empty() and break_seen,reset_proof)


func _ledger() -> void:
	for mode: int in 4:
		_fresh({&"source":Vector3(0,1,-0.05),&"target":Vector3(0,1,0)})
		var other := zone.duplicate() as Region
		zone.region_id = &"b"
		other.region_id = &"a"
		other.damage = 7
		other.block_cost = 2
		track.regions.append(other)
		space.query_batch_size = 1
		var parts := [{"part":&"leg","offset":DEFAULT_HURT.offset,"radius":0.16},
				{"part":&"arm","offset":DEFAULT_HURT.offset,"radius":0.16}]
		if mode == 1:
			track.regions.reverse()
			parts.reverse()
		space.set_hurtboxes(&"target",parts)
		if mode == 2:
			idle.tracks.append(_track(&"invulnerable",&"effect",0,1))
		if mode == 3:
			idle.tracks.append(_track(&"guard",&"effect",0,5))
		await get_tree().physics_frame
		var rows: Array = []
		for tick: int in 3:
			var r := world.step()
			var outcomes: Array = []
			for event: Dictionary in r.events:
				if event.kind in ["hit","block","immune"]:
					outcomes.append(event)
			rows.append({"step":r.step,"outcomes":outcomes,"candidates":r.spatial.contacts.size(),
					"batches":space.stats.batches,"peak_batch":space.stats.peak_batch,
					"health":world.values.health(&"target"),"stamina":world.values.stamina(&"target")})
		var chosen_step: int = 1 if mode == 2 else 0
		var selected: Array = rows[chosen_step].outcomes
		var ok := selected.size() == 1
		if ok:
			ok = selected[0].part == &"arm" and selected[0].region == &"a" and selected[0].kind == ("block" if mode == 3 else "hit")
		if mode == 2:
			ok = ok and rows[0].health == 100 and not rows[0].outcomes.is_empty() and rows[0].outcomes[0].kind == "immune"
		ok = ok and rows[2].outcomes.is_empty() and rows[2].candidates == 4 and rows[2].batches == 4 and rows[2].peak_batch == 1 and rows[2].health == (100 if mode == 3 else 93) and rows[2].stamina == (18 if mode == 3 else 20)
		_check("C4",["多区域多部位同段去重","反转候选次序","先无敌再解除","格挡后不重复结算"][mode],ok,rows)


func _playback() -> void:
	for solid: bool in [false,true]:
		var reference: Array = []
		for scenario: int in 4:
			_fresh({&"source":Vector3(-1.2,0.7,0),&"target":Vector3(0.1,0,0)},solid,scenario % 2 == 1)
			zone.sweep = true
			zone.offset.x = 0.75
			attack.gravity_scale = 1.0
			var manual: bool = scenario >= 2
			var paused_ok := true
			var rows: Array = []
			await get_tree().physics_frame
			space.set_velocity(&"source",Vector3(3.8,0,0))
			world.set_paused(manual)
			for tick: int in 31:
				if manual:
					var before := world.snapshot()
					var p := space.bodies[&"source"].global_position
					var q := space.bodies[&"target"].global_position
					var paused := world.step()
					paused_ok = paused_ok and paused.is_empty() and before == world.snapshot() and p == space.bodies[&"source"].global_position and q == space.bodies[&"target"].global_position
				var r := world.single_step() if manual else world.step()
				var pose: Dictionary = r.spatial.movement.source
				var summary := {"step":r.step,"source":pose.position,"target":r.spatial.movement.target.position,"landed":pose.landed,"health":world.values.health(&"target"),"contacts":r.spatial.contacts.size(),"requested":space.last_details.paths.source.expected}
				rows.append(summary)
				await get_tree().physics_frame
			if scenario == 0:
				reference = rows.duplicate(true)
			var landings: Array = []
			for row: Dictionary in rows:
				if row.landed:
					landings.append(row.step)
			var end_x: float = rows.back().source.x
			var ok: bool = rows == reference and paused_ok and landings.size() == 1
			ok = ok and (end_x < -0.48 if solid else end_x > 0.15)
			_check("C5","solid=%s reverse=%s single_step=%s" % [solid, scenario % 2 == 1,manual],ok,{"snapshot_matches":rows == reference,"pause_preserved_both":paused_ok,"landing_steps":landings,"first":rows.front(),"last":rows.back(),"trajectory":rows if scenario == 0 else []})


func _capacity() -> void:
	_fresh({&"source":Vector3(0,1,0),&"target":Vector3(0,1,0)})
	zone.sweep = true
	space.max_candidates = 0
	await get_tree().physics_frame
	world.step()
	_check("C5","容量超限指出世界步和区域",space.faults.size() == 1 and "step=1 actor=source region=weapon" in space.faults[0],space.faults.duplicate())
	_fresh({&"source":Vector3(0,1,0),&"target":Vector3(0,1,-1.0)})
	zone.offset = Vector3(0,0.9,-1)
	zone.sweep = true
	space.drive(&"source",Vector3.ZERO,Vector3.RIGHT)
	space.max_subdivisions = 1
	await get_tree().physics_frame
	world.step()
	_check("C5","旋转细分预算超限可复现",space.faults.size() == 1 and "subdivision budget" in space.faults[0],space.faults.duplicate())


func _measure() -> void:
	for sweep: bool in [false,true]:
		for detail: bool in [false,true]:
			_fresh({&"source":Vector3(0,0,0),&"target":Vector3(0.8,0,0)},true)
			zone.sweep = sweep
			zone.offset = Vector3(0.8,0.9,0)
			space.trace_enabled = detail
			world.record_steps = detail
			await get_tree().physics_frame
			var samples := {"total_us":[],"movement_us":[],"query_us":[],"rule_and_record_us":[],"queries":[],"candidates":[]}
			var ok := true
			for tick: int in WARMUP + SAMPLE:
				var start := Time.get_ticks_usec()
				world.step()
				var total := Time.get_ticks_usec() - start
				if tick >= WARMUP:
					samples.total_us.append(total)
					samples.movement_us.append(space.stats.movement_us)
					samples.query_us.append(space.stats.query_us)
					samples.rule_and_record_us.append(total-space.stats.movement_us-space.stats.query_us)
					samples.queries.append(space.stats.queries)
					samples.candidates.append(space.stats.candidates)
					ok = ok and space.faults.is_empty() and space.stats.queries >= 1 and space.stats.shapes == 3
				await get_tree().physics_frame
			var row := {"path":sweep,"detail":detail,"actors":space.stats.actors,"shapes":space.stats.shapes,"warmup":WARMUP,"samples":SAMPLE}
			for key: String in samples:
				row[key] = _percentiles(samples[key])
			metrics.append(row)
			_check("C5","实测路径=%s 详细记录=%s" % [sweep,detail],ok,row)


func _percentiles(values: Array) -> Dictionary:
	values.sort()
	return {"median":values[ceili(values.size()*0.50)-1],"p95":values[ceili(values.size()*0.95)-1],"max":values.back()}


func _json_value(value: Variant) -> Variant:
	if value is Vector3:
		return [value.x,value.y,value.z]
	if value is Dictionary:
		var out: Dictionary = {}
		for key: Variant in value:
			out[key] = _json_value(value[key])
		return out
	if value is Array:
		var out: Array = []
		for item: Variant in value:
			out.append(_json_value(item))
		return out
	return value


func _finish() -> void:
	var failed := 0
	for result: Dictionary in checks:
		if not result.passed:
			failed += 1
	var out := "user://phase2"
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--evidence-dir="):
			out = arg.trim_prefix("--evidence-dir=")
	var path := ProjectSettings.globalize_path(out).path_join("collision.json")
	var setup := {"processor":OS.get_processor_name(),"os":OS.get_name()+" "+OS.get_version(),"architecture":Engine.get_architecture_name(),"renderer":RenderingServer.get_video_adapter_name(),"display":DisplayServer.get_name(),"engine":Engine.get_version_info().string,"ticks_per_second":Engine.physics_ticks_per_second,"editor_build":OS.has_feature("editor"),"fixed_dt":Space.DT}
	var proof := {"suite":"C1–C5","configuration":setup,"position_tolerance_m":POSITION_TOLERANCE,"arc_error_m":Space.ARC_ERROR,"candidate_budget":space.max_candidates,"subdivision_budget":space.max_subdivisions,"failed":failed,"checks":checks,"timings":metrics}
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK:
		failed += 1
	else:
		var file := FileAccess.open(path,FileAccess.WRITE)
		if file == null:
			failed += 1
		else:
			file.store_string(JSON.stringify(_json_value(proof),"\t")+"\n")
			file.close()
	print("COLLISION_CHECKS=",checks.size()," FAILED=",failed," FILE=",path)
	get_tree().quit(1 if failed else 0)

extends Node3D
## New process, disk resources, real world and Jolt collision fixtures.
const World = preload("res://addons/combat_designer/world.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Behavior = preload("res://addons/combat_designer/behavior_def.gd")
const Track = preload("res://addons/combat_designer/behavior_track.gd")
const Attack = preload("res://addons/combat_designer/spatial/attack_region.gd")
const Hurt = preload("res://addons/combat_designer/spatial/hurt_region.gd")
const Catalog = preload("res://tests/fixtures/actions/catalog.gd")
const Fixture = preload("res://tests/phase2/collision_fixture.gd")
const DODGE = preload("res://tests/fixtures/actions/dodge.tres")
const LIGHT = preload("res://tests/fixtures/actions/playable/light_attack.tres")
const TORSO = preload("res://tests/fixtures/actions/rival_torso.tres")
var checks: Array[Dictionary] = []
var traces: Dictionary = {}
var fixtures: String
var out: String


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--fixtures="): fixtures = arg.trim_prefix("--fixtures=")
		if arg.begins_with("--evidence-dir="): out = arg.trim_prefix("--evidence-dir=")
	if not FileAccess.file_exists(fixtures.path_join("calibration.tres")) or out.is_empty():
		printerr("Supply --fixtures and --evidence-dir")
		get_tree().quit(2)
		return
	_run.call_deferred()


func _run() -> void:
	var calibration := _read("calibration") as Behavior
	for mode: String in ["free","wall","frozen","interrupted"]:
		await _distance(calibration, mode)
	await _distance(DODGE,"dodge_original")
	await _distance(_read("dodge_midpoint") as Behavior,"dodge_midpoint")
	await _duel("original",LIGHT,TORSO)
	await _duel("raised_edge",_read("raised_edge") as Behavior,TORSO)
	await _duel("restored_edge",_read("restored_edge") as Behavior,TORSO)
	await _duel("two_regions",_read("two_regions") as Behavior,TORSO)
	await _duel("raised_torso",LIGHT,_read("raised_torso") as Hurt)
	await _duel("restored_torso",LIGHT,TORSO)
	var passed := checks.all(func(item: Dictionary) -> bool: return item.passed)
	DirAccess.make_dir_recursive_absolute(out)
	var file := FileAccess.open(out.path_join("runtime.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"passed":passed,"engine":Engine.get_version_info().string,"executable":OS.get_executable_path(),"physics":"Jolt, one fixed world step per physics frame","physics_hz":Engine.physics_ticks_per_second,"input":"attack press and release aimed at the rival on world step 4","position_tolerance_m":0.001,"checks":checks,"steps":traces},"\t"))
	file.close()
	print("Authoring runtime: ",passed," (",checks.size()," checks)")
	get_tree().quit(0 if passed else 1)


func _read(name: String) -> Resource:
	return ResourceLoader.load(fixtures.path_join(name+".tres"),"",ResourceLoader.CACHE_MODE_IGNORE)


func _check(id: String, passed: bool, result: Dictionary) -> void:
	checks.append({"case":id,"passed":passed,"observed":result})
	if not passed: printerr("FAIL ",id," ",result)


func _distance(definition: Behavior, mode: String) -> void:
	var host := Node3D.new()
	add_child(host)
	Fixture.floor_body(host)
	if mode == "wall":
		Fixture.wall(host, Vector3(0,1,-0.9), Vector3(4,2,0.2))
	var world := World.new()
	var space := Space.new()
	world.spatial_step = space.advance
	world.impact_step = space.set_velocity
	var idle := Behavior.new()
	idle.behavior_id = &"idle"
	idle.loop = true
	world.add_behavior(idle)
	world.add_behavior(definition)
	var body := Fixture.actor(host,Vector3.ZERO)
	space.register_actor(&"player",body)
	world.add_actor(&"player",definition.behavior_id,100,100,&"idle",&"idle")
	if mode in ["frozen","interrupted"]:
		var contact_at_four := Behavior.new()
		contact_at_four.behavior_id = &"fixture_hit"
		contact_at_four.frame_count = 10
		contact_at_four.end_behavior = &"idle"
		var track := Track.new()
		track.track_id = &"touch"
		track.kind = &"attack"
		track.start_frame = 4
		track.end_frame = 5
		var region := Attack.new()
		region.radius = 4.0
		region.interrupt = mode == "interrupted"
		region.target_freeze = 2 if mode == "frozen" else 0
		region.attacker_freeze = 0
		track.regions.append(region)
		contact_at_four.tracks.append(track)
		world.add_behavior(contact_at_four)
		space.register_actor(&"rival",Fixture.actor(host,Vector3(2,0,0)))
		world.add_actor(&"rival",&"fixture_hit",100,100,&"idle",&"idle")
	await get_tree().physics_frame
	await get_tree().physics_frame
	space.teleport(&"player",Vector3.ZERO, Vector3.FORWARD)
	var rows: Array[Dictionary] = []
	var invulnerable_frames: Array[int] = []
	var frozen_steps: Array[int] = []
	var first_blocked := -1
	var requests_correct := true
	var midpoint := 0.0
	var peak_error := 0.0
	var predicted_total := 0.0
	var hit_step := -1
	var interrupted_step := -1
	var dodge := mode.begins_with("dodge")
	for step: int in range(1, 17 if dodge else 43):
		await get_tree().physics_frame
		var report := world.step()
		var path: Dictionary = space.last_details.paths.player
		var from := Vector3(path.points[0])
		var expected := Vector3(path.expected)
		var actual := Vector3(path.actual)
		var requested := from.z - expected.z
		predicted_total += requested
		var err := absf(expected.z - actual.z)
		peak_error = maxf(peak_error,err)
		if first_blocked < 0 and err > 0.001: first_blocked = step
		var frame := -1
		var behavior: StringName
		var execution := 0
		for event: Dictionary in report.events:
			if event.actor != &"player": continue
			if event.kind in ["frame","frozen"]:
				frame = event.frame
				behavior = event.behavior
				execution = event.execution
			if event.kind == "frozen": frozen_steps.append(step)
			if event.kind == "hit": hit_step = step
			if event.kind == "transition" and event.reason == "forced_hit": interrupted_step = step
		if report.actors.player.effects.has(&"invulnerable"): invulnerable_frames.append(frame)
		if not dodge:
			var expected_request := 0.1 if behavior == &"calibrate" and frame >= 2 and frame < 10 and not frozen_steps.has(step) else 0.0
			requests_correct = requests_correct and absf(requested - expected_request) < 0.00001
		if step == 8: midpoint = -actual.z
		rows.append({"step":step,"execution":execution,"behavior":behavior,"frame":frame,"frozen":frozen_steps.has(step),"requested_delta_m":requested,"authored_total_m":predicted_total,"expected_z":expected.z,"actual_z":actual.z,"first_wall_divergence":step == first_blocked})
	var finish := -body.position.z
	var expected_finish := 0.3 if mode == "interrupted" else 0.8
	var metrics := {"midpoint_m":midpoint,"actual_m":finish,"authored_total_m":predicted_total,"first_blocked_step":first_blocked,"peak_requested_vs_actual_step_m":peak_error,"frozen_steps":frozen_steps,"incoming_hit_step":hit_step,"forced_transition_step":interrupted_step,"invulnerable_frames":invulnerable_frames}
	var ok := requests_correct and space.faults.is_empty()
	if dodge:
		ok = ok and absf(midpoint - (1.2 if mode == "dodge_original" else 0.6)) <= 0.001 and absf(finish - 2.4) <= 0.001 and invulnerable_frames == [0,1,2,3,4,5]
	elif mode == "wall":
		ok = ok and first_blocked == 7 and finish > 0.45 and finish < 0.49 and absf(predicted_total - 0.8) <= 0.001
	else:
		ok = ok and first_blocked == -1 and absf(finish - expected_finish) <= 0.001
		if mode == "frozen": ok = ok and frozen_steps == [6,7] and hit_step == 5
		if mode == "interrupted": ok = ok and hit_step == 5 and interrupted_step == 5 and rows[5].behavior == &"idle"
	_check(mode,ok,metrics)
	traces[mode] = rows
	host.free()


func _duel(label: String, light: Behavior, target_hurt: Hurt) -> void:
	var host := Node3D.new()
	add_child(host)
	Fixture.floor_body(host)
	var moves: Array[Resource] = Catalog.PLAYABLE_ACTIONS.duplicate()
	moves[0] = light
	var world := Catalog.new_world(moves)
	var space := Space.new()
	world.spatial_step = space.advance
	world.impact_step = space.set_velocity
	var a := Vector3(-0.60, 0.008, 0.17)
	var b := Vector3(0.60, 0.008, -0.17)
	space.register_actor(&"player", Fixture.actor(host, a))
	space.register_actor(&"rival", Fixture.actor(host, b))
	space.set_hurt_region(&"rival", target_hurt)
	world.add_actor(&"player",&"idle",100,100)
	world.add_actor(&"rival",&"idle",100,100)
	await get_tree().physics_frame
	space.teleport(&"player", a, a.direction_to(b))
	space.teleport(&"rival", b, b.direction_to(a))
	var swings: Array[int] = []
	var hits: Array[Dictionary] = []
	var active_frames: Array[int] = []
	var swept: Array[StringName] = []
	var regions: Array[StringName] = []
	var bounds: Array[Dictionary] = []
	var rows: Array[Dictionary] = []
	var max_error := 0.0
	var track := light.tracks[0] as Track
	for step: int in range(1,68):
		await get_tree().physics_frame
		var inputs := []
		if step == 4:
			for pressed in [true,false]:
				inputs.append({"actor":&"player","intent":&"attack","pressed":pressed,
						"aim_direction":a.direction_to(b),"aim_target":&"rival","ttl":9})
		var report := world.step(inputs)
		var frame := -1
		var execution := 0
		for event: Dictionary in report.events:
			if event.actor == &"rival" and event.kind == "hit":
				hits.append({"step":step,"segment":event.id,"damage":event.damage})
			if event.actor != &"player": continue
			if event.kind == "event" and event.id == &"swing": swings.append(step)
			if event.kind == "frame" and event.id == &"light_attack":
				frame = event.frame
				execution = event.execution
		var shapes: Array = []
		for shape: Dictionary in space.debug_shapes:
			if shape.actor != &"player": continue
			if shape.kind == "sweep" and not swept.has(shape.region): swept.append(shape.region)
			if shape.kind != "attack": continue
			if not active_frames.has(frame): active_frames.append(frame)
			if not regions.has(shape.region): regions.append(shape.region)
			for region: Attack in track.regions:
				if region.region_id != shape.region: continue
				var t := float(frame+1-track.start_frame) / (track.end_frame-track.start_frame)
				var sampled := space.bodies[&"player"].global_transform * region.local_center(t)
				max_error = maxf(max_error,sampled.distance_to(shape.pos))
			shapes.append({"id":shape.region,"position":[shape.pos.x,shape.pos.y,shape.pos.z],"radius":shape.radius})
		var contact_rows: Array = []
		for contact: Dictionary in space.last_details.contacts:
			contact_rows.append({"segment":contact.segment,"region":contact.region,"part":contact.part,"time":contact.time})
		if frame in [17,18,22,23]: bounds.append({"frame":frame,"regions":shapes.size()})
		rows.append({"step":step,"light_frame":frame,"execution":execution,"regions":shapes,"contacts":contact_rows,"rival_health":world.values.health(&"rival")})
	var health: int = world.values.health(&"rival")
	var expected_hit := label not in ["raised_edge","raised_torso"]
	var ok := swings == [22] and hits.size() == int(expected_hit) and health == (92 if expected_hit else 100) and active_frames == [18,19,20,21,22] and max_error < 0.001
	if expected_hit:
		ok = ok and hits[0].step == 22 and hits[0].damage == 8 and rows[21].contacts[0].part == &"torso"
	if label == "two_regions":
		ok = ok and regions.size() == 2 and swept == [&"strike_a_swept"] and rows[21].contacts.size() == 2
	else:
		ok = ok and swept.is_empty() and regions == [&"strike_a_edge"]
	var player_part: Dictionary = space.hurtboxes[&"player"][0]
	var rival_part: Dictionary = space.hurtboxes[&"rival"][0]
	ok = ok and is_equal_approx(player_part.offset.y,0.9) and is_equal_approx(rival_part.offset.y,3.9 if label == "raised_torso" else 0.9)
	_check(label,ok,{"swings":swings,"hits":hits,"ending_rival_health":health,"active_frames":active_frames,"bounds":bounds,"regions":regions,"swept_regions":swept,"max_preview_geometry_delta_m":max_error,"player_torso_y":player_part.offset.y,"rival_torso_y":rival_part.offset.y,"attack_y":(track.regions[0] as Attack).offset.y,"attack_radius":(track.regions[0] as Attack).radius})
	traces[label] = rows
	host.free()

extends SceneTree
## Run with --headless --script this-file -- --out=<new directory>.

const F = preload("res://tests/phase1/fixtures.gd")
const Def = preload("res://addons/combat_designer/behavior_def.gd")
const Motion = preload("res://addons/combat_designer/motion_asset.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Actor = preload("res://addons/combat_designer/actor_state.gd")
const Region = preload("res://addons/combat_designer/spatial/attack_region.gd")
const ROOT_MOVE = preload("res://samples/phase5/motion/stride_root.tres")
const PlayableGraph = preload("res://samples/phase4/playable_graph.tres")
const SignedRevision = "583d4937104d081283ce263c60c3e1647355801102d681cb442bcc5ff0b8a31c"

var out := ""
var checks: Array[Dictionary] = []
var topics := PackedStringArray()
var samples: Dictionary = {}
var problems := 0
var body: CharacterBody3D
var space := Space.new()
var actor := Actor.new()
var step := 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
	if out.is_empty():
		printerr("Use -- --out=<directory>")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(out)
	call_deferred("_run")


func check(name: String, passed: bool, observed: Variant = null) -> void:
	checks.append({"name":name, "passed":passed, "observed":observed, "topics":topics})
	if not passed:
		problems += 1
		printerr(name, " ", observed)


func store_json(file_name: String, value: Variant) -> void:
	var file := FileAccess.open(out.path_join(file_name), FileAccess.WRITE)
	file.store_string(JSON.stringify(value, "  "))


func _run() -> void:
	topics = PackedStringArray(["timing"])
	_timing()
	# Recover each previous revision in memory, leaving both resources intact.
	var original := PlayableGraph.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as CDBehaviorGraph
	var addition := original.node_for(&"double_jump")
	check("variable graph revision", PlayableGraph.revision() == "97810210108e19df53ae266abe3d680d30f13a60777a1ae28945fbe958b0d2ab", PlayableGraph.revision())
	original.variables.clear()
	addition.entry_conditions = null
	addition.variable_events.clear()
	for rule: Resource in addition.rules.duplicate():
		if rule.rule_id == &"double_jump" and rule.target == &"double_jump": addition.rules.erase(rule)
	check("double jump graph revision", original.revision() == "03fe1c1f416af92f38d225e18a651e16309a03123bae8d8906a4aea77f09f147", original.revision())
	var exits := 0
	for source: StringName in [&"jump", &"fall"]:
		var node := original.node_for(source)
		for rule: Resource in node.rules.duplicate():
			if rule.rule_id == &"double_jump" and rule.intent == &"air_jump" and rule.target == &"double_jump":
				node.rules.erase(rule)
				exits += 1
	if addition != null: original.nodes.erase(addition)
	check("signed graph revision", addition != null and exits == 2 and original.revision() == SignedRevision, original.revision())
	var output := root
	body = CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	(shape.shape as SphereShape3D).radius = 0.15
	body.add_child(shape)
	output.add_child(body)
	var wall := StaticBody3D.new()
	var obstacle := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(10, 20, 0.2)
	obstacle.shape = box
	wall.add_child(obstacle)
	output.add_child(wall)
	wall.position = Vector3(0, 0, -1.1)
	var floor_body := StaticBody3D.new()
	var surface := CollisionShape3D.new()
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3(6, 1, 6)
	surface.shape = floor_shape
	floor_body.add_child(surface)
	floor_body.position = Vector3(30, -0.5, 10)
	output.add_child(floor_body)
	await physics_frame
	await physics_frame
	space.register_actor(&"fighter", body)
	actor.id = &"fighter"
	topics = PackedStringArray(["velocity"])
	_speed_cases()
	_animation_cases()
	store_json("steps.json", samples)
	store_json("results.json", {"engine":Engine.get_version_info().string, "checks":checks, "failures":problems, "passed":problems == 0})
	for topic: String in ["timing", "velocity", "root-motion", "extracted-motion"]:
		var report := []
		var passed := true
		for row: Dictionary in checks:
			if topic in row.topics:
				report.append(row)
				passed = passed and row.passed
		store_json(topic + ".json", {"checks":report,"count":report.size(),"passed":passed and not report.is_empty()})
	print("motion/timing checks: ", checks.size(), " failures: ", problems)
	quit(int(problems != 0))


func _timing() -> void:
	var setting: String = F.World.FREE_START_SETTING
	var original: Variant = ProjectSettings.get_setting(setting, false)
	for late: bool in [false, true]:
		ProjectSettings.set_setting(setting, late)
		var world := F.new_world()
		world.add_actor("hero", "idle")
		var first := world.step([F.input("hero", "attack")])
		var second := world.step()
		var immediate := F.frames([first], "hero", "frame", "light_attack")
		check("free start step-end=%s" % late, immediate == ([] if late else [0]) and
				F.frames([second], "hero", "frame", "light_attack") == ([0] if late else [1]) and
				F.events([first, second], "hero", "input_consume").size() == 1)
		samples["start_%s" % late] = [first, second]
	for on_enter: bool in [true, false]:
		var guard := F.behavior("guard", 3)
		var effect := F.track("invulnerable", "effect", 0, 2)
		effect.on_enter = on_enter
		guard.tracks.append(effect)
		var free := F.behavior("free", 3)
		free.loop = true
		free.free_action = true
		free.tracks.append(F.track("ready", "window", 0, 3))
		F.add_rule(free, "guard_now", "guard", "guard", "ready")
		var world := F.new_world([free, guard, F.emitter()])
		world.add_actor("hero", "free")
		world.add_actor("first", "emitter")
		world.add_actor("second", "emitter")
		var n := world.step([F.input("hero", "guard")], [F.touch("first", "hero", "pulse", {"damage":1,"target_freeze":2})])
		var next := world.step([], [F.touch("second", "hero", "pulse", {"damage":3,"interrupt":true})])
		check("on enter during hitstop=%s" % on_enter, n.actors.hero.health == 99 and n.actors.hero.behavior == "guard" and
				next.actors.hero.health == (99 if on_enter else 96) and
				next.actors.hero.behavior == ("guard" if on_enter else "hurt") and F.frames([next], "hero", "frame", "guard").is_empty())
		samples["guard_%s" % on_enter] = [n,next]
	ProjectSettings.set_setting(setting, original)


func _reset(definition: Def, origin := Vector3(20, 4, 0)) -> void:
	space.teleport(actor.id, origin)
	actor.begin_behavior(definition)
	actor.frozen_this_step = false
	step = 0


func _move(frame: int) -> Dictionary:
	actor.frame = frame
	step += 1
	return space.advance(step, {actor.id:actor}).movement[actor.id]


func _speed_cases() -> void:
	var data: Dictionary = {}
	for mode in 4:
		var move := F.behavior("speed", 20)
		move.override_horizontal_speed = (mode & 1) != 0
		move.entry_horizontal_velocity = Vector2(1, 3)
		move.override_vertical_speed = (mode & 2) != 0
		move.entry_vertical_speed = -2
		_reset(move)
		body.velocity = Vector3(-2, 4, 1)
		var expect := Vector3(1, 4, -3) if move.override_horizontal_speed else body.velocity
		if move.override_vertical_speed:
			expect.y = -2
		expect.y -= Space.GRAVITY * Space.DT
		var row := _move(0)
		check("entry velocity mode %d" % mode, expect.distance_to(row.velocity) < 0.0001, row.velocity)
		data[str(mode)] = row
	var normal := F.behavior("ordinary", 40)
	_reset(normal)
	body.velocity = Vector3(1, 1, 0)
	for i in 8:
		_move(i)
	actor.begin_behavior(F.behavior("fall", 20))
	var transfer := body.velocity
	_move(0)
	check("cross apex and carry fall velocity", transfer.y < 0 and body.velocity.is_equal_approx(transfer + Vector3.DOWN * Space.GRAVITY * Space.DT))
	var special := F.behavior("special", 20)
	special.override_horizontal_speed = true
	special.override_vertical_speed = true
	special.entry_vertical_speed = 8
	special.entry_horizontal_velocity = Vector2(1,1)
	actor.begin_behavior(special)
	space.set_velocity(actor.id, Vector3(3,3,2))
	actor.frozen_this_step = true
	var previous := body.position
	_move(0)
	check("hitstop pauses impulse and gravity", body.position == previous and body.velocity == Vector3(3,3,2))
	actor.frozen_this_step = false
	_move(0)
	check("external hit impulse wins both axes", body.velocity.is_equal_approx(Vector3(3,3-Space.GRAVITY*Space.DT,2)), body.velocity)
	_zero_hit_exit()
	_followup_hit("clear", Vector3.ZERO, Region.ImpactMode.SET, false)
	_followup_hit("replace", Vector3(-3, 0, 0), Region.ImpactMode.SET, false)
	_followup_hit("keep", Vector3(1, 0, 1), Region.ImpactMode.KEEP, true)
	_followup_hit("keep_grounded", Vector3.ZERO, Region.ImpactMode.KEEP, true, true)
	_followup_hit("legacy_zero", Vector3.ZERO, Region.ImpactMode.AUTO, true)
	_followup_hit("legacy_nonzero", Vector3(-3, 0, 0), Region.ImpactMode.AUTO, false)
	for exit_speed: float in [0.0, 2.0]:
		for mid: float in [0.15, 0.9]:
			var travel := F.behavior("travel", 3)
			travel.gravity_scale = 0
			travel.motion_distance = 1
			travel.motion_curve = Curve.new()
			travel.motion_curve.add_point(Vector2.ZERO)
			travel.motion_curve.add_point(Vector2(0.5, mid))
			travel.motion_curve.add_point(Vector2.ONE)
			travel.exit_speed = exit_speed
			_reset(travel)
			for i in 3:
				_move(i)
			actor.begin_behavior(normal)
			_move(0)
			check("curve exit=%s mid=%s" % [exit_speed, mid], is_equal_approx(body.velocity.z, -exit_speed), body.velocity)
	samples["velocity"] = data


func _zero_hit_exit() -> void:
	# Run a real forced transition, including the cost of its original free start.
	var ready := F.behavior("ready", 4)
	ready.free_action = true
	ready.tracks.append(F.track("window","window",0,4))
	F.add_rule(ready,"dash","attack","slide","window",2)
	var slide := F.behavior("slide",20)
	slide.gravity_scale = 0
	slide.exit_speed = 5
	var reaction := F.behavior("custom_hurt",5)
	reaction.override_horizontal_speed = true
	reaction.entry_horizontal_velocity = Vector2(0,9)
	reaction.override_vertical_speed = true
	reaction.entry_vertical_speed = 6
	reaction.gravity_scale = 0
	var world := F.new_world([ready,slide,reaction,F.emitter()])
	world.add_actor("fighter","ready",10,100,"custom_hurt")
	world.add_actor("enemy","emitter")
	space.teleport(&"fighter",Vector3(20,4,0))
	world.impact_step = space.set_velocity
	world.spatial_step = func(n: int, participants: Dictionary) -> Dictionary:
		var state := space.advance(n,{&"fighter":participants[&"fighter"]})
		if n == 1:
			state.contacts.append(F.touch("enemy","fighter","pulse",{"damage":1,"interrupt":true,"explicit_impact":true,"impact_velocity":Vector3.ZERO}))
		return state
	var n := world.step([F.input("fighter","attack")])
	var movement: Dictionary = world.step().spatial.movement.fighter
	check("zero-impact interrupt suppresses voluntary slide/entry speeds", n.actors.fighter.stamina == 8 and
			n.actors.fighter.behavior == "custom_hurt" and Vector3(movement.velocity).is_zero_approx(), movement.velocity)


func _impact_move(id: String, frame: int, velocity: Vector3, freeze: int, mode: Region.ImpactMode) -> Def:
	var move := F.behavior(id, 15)
	move.gravity_scale = 0
	var area := Region.new()
	area.knockback = velocity
	if mode != Region.ImpactMode.AUTO:
		area.impact_mode = mode
	area.target_freeze = freeze
	area.damage = 1
	var track := F.track(id, "attack", frame, frame + 1)
	track.regions.append(area)
	move.tracks.append(track)
	return move


func _followup_hit(label: String, replacement: Vector3, mode: Region.ImpactMode, inherit: bool, grounded: bool = false) -> void:
	# Exercise the actual area -> contact -> selected reaction -> body handoff.
	# Hit during the first freeze, then separately after a grounded slide begins.
	var first_velocity := Vector3(6, 0, 0) if grounded else Vector3(6, 10, 0)
	var second_step := 6 if grounded else 2
	var resume_step := maxi(5, second_step + 3)
	var reaction := F.behavior("struck", 15)
	reaction.gravity_scale = 0
	var world := F.new_world([reaction, _impact_move("launch", 0, first_velocity, 3, Region.ImpactMode.AUTO),
			_impact_move("follow", second_step - 1, replacement, 2, mode)])
	world.add_actor("fighter", "struck", 10, 100, "struck")
	world.add_actor("enemy", "launch")
	world.add_actor("third", "follow")
	var origin := Vector3(30, 0.151 if grounded else 4.0, 10)
	var arena := Space.new()
	arena.register_actor(&"fighter", body)
	arena.teleport(&"fighter", origin)
	for id: StringName in [&"enemy", &"third"]:
		var source := CharacterBody3D.new()
		root.add_child(source)
		arena.register_actor(id, source)
		arena.set_hurtboxes(id, [])
		arena.teleport(id, origin + Vector3.BACK * 0.9)
	world.spatial_step = arena.advance
	world.impact_step = arena.set_velocity
	var history: Array[Dictionary] = []
	var at_second_hit := origin
	var wanted := first_velocity if inherit else replacement
	var passed := true
	for n in range(1, resume_step + 2):
		var row := world.step()
		var state: Dictionary = row.actors.fighter
		var current: Dictionary = row.spatial.movement.fighter
		if n == second_step:
			at_second_hit = body.position
			passed = passed and state.execution == 3 and state.health == 98 and state.freeze == 2
			var contacts: Array = row.spatial.contacts
			passed = passed and not row.spatial.has("implicit_zero_impact")
			passed = passed and contacts.size() == 1 and contacts[0].has("impact_velocity") == (mode != Region.ImpactMode.KEEP)
			passed = passed and contacts[0].get("explicit_impact", false) == (mode == Region.ImpactMode.SET)
		if n >= second_step:
			var expected := at_second_hit + wanted * Space.DT * maxi(0, n - resume_step + 1)
			passed = passed and body.position.distance_to(expected) < 0.0001 and body.velocity.is_equal_approx(wanted)
		passed = passed and current.grounded == grounded
		history.append({"step":n, "execution":state.execution, "health":state.health, "freeze":state.freeze,
				"contacts":row.spatial.contacts, "position":body.position, "velocity":body.velocity, "grounded":current.grounded})
	for id: StringName in [&"enemy", &"third"]:
		arena.bodies[id].free()
	samples["followup_" + label] = history
	check("follow-up impact " + label, passed, body.velocity)


func _route(definition: Def, origin: Vector3, freeze: bool = false) -> Array[Vector3]:
	_reset(definition, origin)
	var poses: Array[Vector3] = []
	for f in definition.frame_count:
		if freeze and f == 10:
			var prev := body.position
			actor.frozen_this_step = true
			for held in 3:
				_move(f)
			check("frozen root pose", body.position == prev)
			actor.frozen_this_step = false
		_move(f)
		poses.append(body.position - origin)
	return poses


func _animation_cases() -> void:
	topics = PackedStringArray(["root-motion", "extracted-motion"])
	var direct := ROOT_MOVE.duplicate(true) as Def
	direct.gravity_scale = 0
	var baked := direct.duplicate(true) as Def
	baked.extracted_motion = Motion.extract(baked)
	baked.motion_source = 2
	check("sample root track", Motion.errors(direct).is_empty() and direct.root_animation.track_get_key_count(0) == 4)
	var start := Vector3(20, 4, 0)
	var roots := _route(direct, start, true)
	var edges := _route(baked, start)
	var maximum := 0.0
	var preview_error := 0.0
	for f in roots.size():
		maximum = maxf(maximum, roots[f].distance_to(edges[f]))
		preview_error = maxf(preview_error, roots[f].distance_to(direct.local_motion_at_boundary(f+1)))
	check("direct and extracted through collision adapter", maximum < 0.001 and roots[-1].distance_to(Vector3(0.25,0,-1.4)) < 0.001, maximum)
	check("preview samples within 1 mm", preview_error < 0.001, preview_error)
	samples["direct"] = roots
	samples["extracted"] = edges
	direct.motion_curve = Curve.new()
	direct.motion_curve.add_point(Vector2.ZERO)
	direct.motion_curve.add_point(Vector2.ONE)
	direct.motion_distance = 7
	check("selected root does not stack authored curve", _route(direct,start)[-1].distance_to(roots[-1]) < 0.001)
	direct.motion_source = 0
	check("selected timeline excludes root", _route(direct,start)[-1].distance_to(Vector3.FORWARD*7) < 0.001)
	direct.motion_source = 1
	topics = PackedStringArray(["root-motion"])
	var wall_result := _route(direct, Vector3(0,4,0))
	check("wall removes blocked displacement", wall_result[-1].z > -0.86 and wall_result[-1].z < -0.83, wall_result[-1])
	samples["blocked"] = wall_result
	direct.turn_during_action = true
	_reset(direct)
	space.drive(actor.id, Vector3.ZERO, Vector3.RIGHT)
	for i in 40:
		_move(i)
	check("root motion follows approved facing", (body.position-start).distance_to(Vector3(1.4,0,0.25)) < 0.001, body.position-start)
	actor.begin_behavior(F.behavior("cancel", 12))
	var before := body.position
	_move(0)
	check("exiting root source stops motion", Vector2(body.position.x-before.x,body.position.z-before.z).length() < 0.0001)
	topics = PackedStringArray(["root-motion","extracted-motion"])
	for mode in [0,1,2]:
		direct.loop = true
		direct.animation_sampling = mode
		baked = direct.duplicate(true) as Def
		baked.extracted_motion = Motion.extract(baked)
		baked.motion_source = 2
		var a := _route(direct,start)
		_move(0)
		var seam := body.position-start
		var b := _route(baked,start)
		_move(0)
		check("loop at cycle seam sampling %s" % mode, seam.distance_to(body.position-start) < 0.001 and
				body.position.distance_to(start+Vector3(0.25,0,-1.4)) < 0.001 and a[-1].distance_to(b[-1]) < 0.001, seam)
	check("interval mapping", is_equal_approx(direct.animation_time_at(39,1), 0.975))
	direct.animation_sampling = 1
	check("endpoint override on loop", is_equal_approx(direct.animation_time_at(39,1), 1))
	direct.frame_count = 1
	check("single frame samples origin", direct.animation_time_at(0,1) == 0 and Motion.root_delta(direct,0,true) == Vector3.ZERO)
	direct.frame_count = 40
	direct.root_track = ^"unknown:Root"
	check("missing root path diagnostic", not Motion.errors(direct).is_empty() and Motion.extract(direct) == null, Motion.errors(direct))
	direct.root_track = ROOT_MOVE.root_track
	direct.animation_end = 1.2
	check("out of bounds clip diagnostic", not Motion.errors(direct).is_empty(), Motion.errors(direct))
	direct.animation_end = -1.0
	var sparse := direct.root_animation.duplicate(true) as Animation
	sparse.loop_mode = Animation.LOOP_LINEAR
	sparse.track_set_interpolation_loop_wrap(0,true)
	sparse.track_set_key_time(0,3,0.9)
	direct.root_animation = sparse
	check("looping source holds last root key", Motion.root_offset(direct,40).distance_to(Vector3(0.25,0,-1.4)) < 0.001, Motion.root_offset(direct,40))
	topics = PackedStringArray(["extracted-motion"])
	_edit_roundtrip(baked)


func _edit_roundtrip(baked: Def) -> void:
	var path := out.path_join("edited-motion.tres")
	var curve := baked.extracted_motion.forward
	var original := curve.get_point_position(15).y
	curve.set_point_value(15, original + 0.25)
	var generated := Motion.extract(baked)
	check("new extraction preserves manual edit until applied", is_equal_approx(curve.get_point_position(15).y, original + 0.25) and is_equal_approx(generated.forward.get_point_position(15).y, original))
	check("save edited behavior", ResourceSaver.save(baked,path) == OK)
	var reopened := ResourceLoader.load(path,"",ResourceLoader.CACHE_MODE_IGNORE_DEEP) as Def
	check("cold load curve edit", reopened != null and is_equal_approx(reopened.extracted_motion.forward.get_point_position(15).y, original + 0.25))
	var expected := reopened.local_motion_at_boundary(16)
	var actual := _route(reopened, Vector3(20,4,0))
	check("edited key changes executed movement", actual[15].distance_to(expected) < 0.001 and is_equal_approx(-actual[15].z, original + 0.25), actual[15])

extends Node3D
## Every case executes one production world step per physics frame. Fixtures author
## attacks and place physical bodies. Only the spatial adapter can produce contacts.
const Catalog = preload("res://samples/phase2/actions/catalog.gd")
const World = preload("res://addons/combat_designer/world.gd")
const Action = preload("res://addons/combat_designer/behavior_def.gd")
const Track = preload("res://addons/combat_designer/behavior_track.gd")
const Rule = preload("res://addons/combat_designer/behavior_transition.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Region = preload("res://addons/combat_designer/spatial/attack_region.gd")
const Fixture = preload("res://tests/phase2/collision_fixture.gd")
const NEAR := Vector3(0,0,-1.55)
const FAR := Vector3(0,0,-5)
const TRAJECTORY_TOLERANCE := 0.025

var world: World
var space: Space
var arena: Node3D
var cases: Dictionary = {}
var scenarios: Array[Dictionary] = []
var scenario: Dictionary = {}
var category: String
var report: Dictionary


func run() -> Dictionary:
	category = "F1"
	await _ground_chains()
	category = "F2"
	await _trade()
	category = "F3"
	await _frozen_windows()
	category = "F4"
	await _third_source()
	category = "F5"
	await _airborne()
	category = "F6"
	await _camera_order()
	var passed := cases.size() == 6
	for group: Dictionary in cases.values():
		passed = passed and group.passed and group.checks > 0
	return {"passed":passed, "engine":Engine.get_version_info().string,
			"executable":OS.get_executable_path(), "editor_build":OS.has_feature("editor"),
			"physics_hz":Engine.physics_ticks_per_second, "position_tolerance_m":TRAJECTORY_TOLERANCE,
			"actor_step_columns":["behavior","execution","next_frame","health","stamina","remaining_freeze","position"],
			"cases":cases, "scenarios":scenarios}


func _start(label:String, starts:Dictionary, extra:Array = [], positions:Dictionary = {}, health:int = 100, stamina:int = 50, reversed:bool = false) -> void:
	if is_instance_valid(arena):
		arena.free()
	# The signed three-party scenarios schedule the third attacker after the duellists.
	world = World.new(null, [&"rival", &"player", &"third"])
	Catalog.register(world, Catalog.MULTI_HIT_EXAMPLE)
	space = Space.new()
	arena = Node3D.new()
	add_child(arena)
	Fixture.floor_body(arena)
	scenario = {"name":label, "category":category, "initial":starts.duplicate(), "health":health,
			"stamina":stamina, "transforms":{}, "checks":[], "steps":[]}
	scenarios.append(scenario)
	if not cases.has(category):
		cases[category] = {"checks":0,"passed":true,"failures":[]}
	for action: Action in extra:
		_check(world.add_behavior(action), "registered " + String(action.behavior_id))
	var order := starts.keys()
	if reversed:
		order.reverse()
	for key: String in order:
		var id := StringName(key)
		var pos: Vector3 = positions.get(key, NEAR if key == "rival" else Vector3.ZERO)
		var face := Vector3.BACK if key == "rival" else Vector3.FORWARD
		var body := Fixture.actor(arena,pos,face)
		scenario.transforms[key] = [pos,face]
		space.register_actor(id,body)
		_check(world.add_actor(id,starts[id],stamina,health), "registered " + key)
	world.spatial_step = space.advance
	world.impact_step = space.set_velocity
	_check(world.configuration_error().is_empty(), "all action destinations exist")
	await get_tree().physics_frame
	await get_tree().physics_frame
	# Register the initial ground contact after Jolt incorporated new colliders.
	for key: String in order:
		var initial: Array = scenario.transforms[key]
		space.teleport(StringName(key), initial[0], initial[1])


func _tick(inputs:Array = []) -> Dictionary:
	await get_tree().physics_frame
	report = world.step(inputs)
	var actors := {}
	for id: StringName in report.actors:
		var a: Dictionary = report.actors[id]
		actors[id] = [a.behavior,a.execution,a.frame,a.health,a.stamina,a.freeze,a.position]
	var facts: Array = []
	for item: Dictionary in report.events:
		if item.kind != "frame" and item.kind != "frozen":
			facts.append(item)
	var row := {"n":world.world_step,"actors":actors}
	if not inputs.is_empty():
		row["inputs"] = inputs.duplicate(true)
	if not facts.is_empty():
		row["events"] = facts
	if not report.spatial.contacts.is_empty():
		row["contacts"] = report.spatial.contacts
	for id: StringName in report.spatial.movement:
		if report.spatial.movement[id].landed:
			if not row.has("landings"):
				row["landings"] = []
			row.landings.append(id)
	if not space.faults.is_empty():
		_check(false, "spatial query fault " + str(space.faults))
	scenario.steps.append(row)
	return report


func _check(ok:bool, label:String) -> void:
	scenario.checks.append({"passed":ok,"condition":label,"step":world.world_step})
	cases[category].checks += 1
	if not ok:
		cases[category].passed = false
		cases[category].failures.append(scenario.name + ": " + label)
		printerr("FAIL ", category, " ", scenario.name," @",world.world_step," ",label)


func _edge(intent:StringName, actor:StringName = &"player") -> Dictionary:
	return {"actor":actor,"intent":intent,"ttl":10}


func _event_count(kind:String, id:String = "", actor:String = "", detail:String = "", value:Variant = null) -> int:
	var count := 0
	for row: Dictionary in scenario.steps:
		for e: Dictionary in row.get("events",[]):
			if e.kind == kind and (id.is_empty() or e.id == id) and (actor.is_empty() or e.actor == actor):
				if detail.is_empty() or e.get(detail) == value:
					count += 1
	return count


func _track(kind:StringName,id:StringName,first:int,last:int) -> Track:
	var t := Track.new()
	t.kind = kind
	t.track_id = id
	t.start_frame = first
	t.end_frame = last
	return t


func _action(id:StringName,length:int,end:StringName = &"idle") -> Action:
	var a := Action.new()
	a.behavior_id = id
	a.frame_count = length
	a.end_behavior = end
	return a


func _strike(a:Action, first:int, last:int, segment:StringName, interrupts:bool = false, source_freeze:int = 0, target_freeze:int = 0) -> void:
	var t := _track(&"attack",segment,first,last)
	var r := Region.new()
	r.region_id = segment
	r.offset = Vector3(0,0.9,-1.13)
	r.radius = 0.6
	r.damage = 10
	r.block_cost = 6
	r.interrupt = interrupts
	r.attacker_freeze = source_freeze
	r.target_freeze = target_freeze
	t.regions.append(r)
	a.tracks.append(t)


func _transition(a:Action,first:int,last:int,intent:StringName,target:StringName,cost:int = 0) -> void:
	var t := _track(&"window", &"eligible",first,last)
	a.tracks.append(t)
	var rule := Rule.new()
	rule.rule_id = &"use_window"
	rule.window_id = t.track_id
	rule.intent = intent
	rule.target = target
	rule.cost = cost
	a.transitions.append(rule)


func _ground_chains() -> void:
	for mode: String in ["hit","block","whiff","only_a","only_b","only_b_ordinary","interrupted"]:
		var counter := _action(&"counter",50)
		_strike(counter,20,21,&"counter_hit",true)
		var rival: String = "guard" if mode == "block" else "idle"
		if mode == "interrupted":
			rival = "counter"
		await _start(mode,{"player":"light_attack","rival":rival},[counter])
		var sent := false
		for n in 57:
			var p: Dictionary = world.snapshot().actors.player
			var inputs: Array = []
			if p.behavior == "light_attack":
				if p.freeze == 0 and (p.frame == 0 or p.frame == 22):
					var near := mode not in ["whiff","interrupted"]
					if mode == "interrupted":
						near = p.frame == 22
					if mode in ["only_a","only_b","only_b_ordinary"]:
						near = (p.frame == 0) == (mode == "only_a")
					space.teleport(&"rival", NEAR if near else FAR,Vector3.BACK)
				if mode == "interrupted" and n == 19:
					space.teleport(&"rival",NEAR,Vector3.BACK)
				if p.freeze == 0 and p.frame == 36 and not sent:
					sent = true
					inputs = [_edge(&"attack")]
					if mode in ["only_a","only_b"]:
						inputs.append(_edge(&"special"))
					# Bring a target back in range to prove that the acquired successor attacks.
					space.teleport(&"rival",NEAR,Vector3.BACK)
			await _tick(inputs)
		for seg: String in ["strike_a","strike_b"]:
			var outcome := "hit"
			if mode == "block":
				outcome = "blocked"
			if mode == "whiff" or (seg == "strike_b" and mode == "only_a") or (seg == "strike_a" and mode in ["only_b","only_b_ordinary","interrupted"]):
				outcome = "whiff"
			if mode == "interrupted" and seg == "strike_b":
				outcome = "unexecuted"
			_check(_event_count("segment_end",seg,"player","outcome",outcome) == 1,seg + " = " + outcome)
		if mode == "interrupted":
			_check(_event_count("enter","hurt","player") == 1,"early counter interrupts")
		elif mode == "only_b":
			_check(_event_count("enter","special","player") == 1,"second strike unlocks special")
		else:
			_check(_event_count("enter","light_follow","player") == 1,"ordinary successor admitted")
			_check(_event_count("hit","follow_cut","rival") + _event_count("block","follow_cut","rival") == 1,"successor's own strike physically connects once")
			if mode == "only_a":
				_check(_event_count("request_rejected","finisher","player","reason","required_hit") > 0,"first strike alone rejects special")


func _trade() -> void:
	for mode: String in ["cancel","interrupt","lethal","block_cost"]:
		var attack := _action(&"duel",40)
		var counter := _action(&"counter",40)
		_strike(attack,20,21,&"strike20")
		attack.tracks.append(_track(&"event",&"event20",20,21))
		_transition(attack,20,21,&"dodge",&"dodge",8)
		if mode != "cancel":
			_strike(counter,20,21,&"retaliation",true)
		if mode == "block_cost":
			var guard := _track(&"effect",&"guard",0,40)
			guard.on_enter = true
			attack.tracks.append(guard)
		await _start(mode,{"player":"duel","rival":"counter"},[attack,counter],{},10 if mode == "lethal" else 100,10)
		for n in 21:
			await _tick([_edge(&"dodge")] if n == 18 else [])
		var p: Dictionary = report.actors.player
		_check(_event_count("hit","strike20","rival") == 1 and _event_count("event","event20","player") == 1,"old frame 20 hit and event")
		match mode:
			"cancel":
				_check(p.behavior == "dodge" and p.stamina == 2 and p.frame == 0,"cancel committed and paid once")
				await _tick()
				_check(report.actors.player.frame == 1,"next step executes dodge frame zero")
			"interrupt":
				_check(p.behavior == "hurt" and p.stamina == 10,"forced reaction wins over dodge without spending")
			"lethal":
				_check(p.defeated and report.actors.rival.defeated and _event_count("hit","retaliation","player") == 1,"two real lethal hits settle")
			"block_cost":
				_check(p.stamina == 4 and p.behavior == "duel" and p.inputs.size() == 1,"block costs six, losing dodge retains its input")
				_check(_event_count("block","retaliation","player") == 1,"same-step block committed")


func _frozen_windows() -> void:
	for v: Array in [[12,false,8],[34,false,6],[39,true,5],[39,false,5]]:
		var f: int = v[0]
		var preset := _action(&"freeze_cut",40)
		_strike(preset,f,f+1,&"contact",false,4)
		preset.tracks.append(_track(&"event",&"impact_sound",f,f+1))
		_transition(preset,15,40,&"attack",&"light_follow")
		await _start("hit_%d_press_%s" % [f,"N" if v[1] else "N+2"],{"player":"freeze_cut","rival":"idle"},[preset])
		for step in range(f + 1 + int(v[2])):
			await _tick([_edge(&"attack")] if step == (f if v[1] else f+2) else [])
			if step == f:
				_check(report.actors.player.freeze == 4 and _event_count("hit","contact","rival") == 1,"real hit starts four frozen steps")
			if step > f and step <= f+4:
				_check(report.actors.player.freeze == f+4-step,"remaining freeze at N+%d"%[step-f])
		var successor := "light_attack" if f == 39 and not v[1] else "light_follow"
		_check(report.actors.player.behavior == successor and report.actors.player.frame == 1,"first frame of %s at N+%d" % [successor,v[2]])
		_check(_event_count("event","impact_sound","player") == 1,"frozen event fired once")


func _third_source() -> void:
	for entry: bool in [false,true]:
		var dodge := _action(&"test_dodge",12)
		var effect := _track(&"effect",&"invulnerable",0,6)
		effect.on_enter = entry
		dodge.tracks.append(effect)
		var original := _action(&"original",10)
		_strike(original,0,1,&"opening",false,4)
		_transition(original,0,1,&"dodge",&"test_dodge")
		var third := _action(&"third",10)
		_strike(third,2,3,&"third_cut",true,2,1)
		await _start("invulnerability_" + ("entry" if entry else "frame0"),
				{"player":"original","rival":"idle","third":"third"},[dodge,original,third],{"third":Vector3(0,0,1.6)})
		await _tick([_edge(&"dodge")])
		_check(report.actors.player.behavior == "test_dodge" and report.actors.player.freeze == 4,"dodge submitted and held at frame zero")
		await _tick()
		await _tick()
		var outcome := "immune" if entry else "hit"
		_check(_event_count(outcome,"third_cut","player") == 1,"third party contact during freeze is " + outcome)
		_check(report.actors.player.behavior == ("test_dodge" if entry else "hurt") and report.actors.player.frame == 0,"third contact adjudicated before first dodge frame")
	for incoming: int in [0,2,6]:
		var initial := _action(&"initial_hit",20)
		_strike(initial,0,1,&"launcher",true,1,4)
		var region: Region = initial.tracks[0].regions[0]
		region.set("knockback",Vector3(0,4,-3))
		var third := _action(&"third",20)
		_strike(third,1,2,&"extra_hit",false,2,incoming)
		await _start("merge_%d" % incoming,{"player":"light_attack","rival":"initial_hit","third":"third"},
			[initial,third],{"third":Vector3(0,0,1.55)})
		await _tick()
		var stationary: Vector3 = report.spatial.movement.player.position
		_check(report.actors.player.freeze == 4 and report.actors.rival.freeze == 1,"first hit freezes both parties independently")
		var impact_velocity := space.bodies[&"player"].velocity
		_check(impact_velocity.y > 0 and absf(impact_velocity.z) > 0,"physical hit assigned horizontal and vertical reaction velocity")
		await _tick()
		var remaining := maxi(3,incoming)
		_check(report.actors.player.freeze == remaining and report.actors.third.freeze == 2 and report.actors.rival.freeze == 0,"new freeze max = %d and independent attacker counters" % remaining)
		_check(report.actors.player.health == 80 and _event_count("hit","extra_hit","player") == 1,"second hit immediately subtracts health")
		for k in remaining:
			_check(stationary.distance_to(report.spatial.movement.player.position) < 0.00001 and impact_velocity.distance_to(report.spatial.movement.player.velocity) < 0.00001,"frozen position, gravity and impulse")
			await _tick()
		await _tick()
		_check(stationary.distance_to(report.spatial.movement.player.position) > 0.01,"movement resumes after freeze")
	# A frozen attack keeps both its animation coordinate and authored movement curve.
	var lunge := _action(&"lunge",12)
	lunge.motion_curve = Curve.new()
	lunge.motion_curve.add_point(Vector2.ZERO)
	lunge.motion_curve.add_point(Vector2.ONE)
	lunge.motion_distance = 1.8
	_strike(lunge,1,2,&"pause_lunge",false,3,0)
	await _start("freeze_authored_curve",{"player":"lunge","rival":"idle"},[lunge])
	await _tick()
	await _tick()
	var stopped: Vector3 = report.spatial.movement.player.position
	var frame: int = report.actors.player.frame
	for n in 3:
		await _tick()
		_check(stopped.is_equal_approx(report.spatial.movement.player.position) and report.actors.player.frame == frame,"frozen authored curve holds")
	await _tick()
	_check(stopped.distance_to(report.spatial.movement.player.position) > 0.01,"authored curve resumes")


func _airborne() -> void:
	var reference: Dictionary = {}
	for air: bool in [false,true]:
		await _start("running_jump_" + ("air_attack" if air else "free"),{"player":"idle","rival":"idle"},[],{"rival":FAR})
		space.drive(&"player",Vector3.RIGHT,Vector3.FORWARD)
		var apex := 0.0
		var landed := false
		var before_switch := Vector3.ZERO
		var touchdown := Vector3.ZERO
		for n in 80:
			var inputs: Array = []
			if n == 1:
				inputs.append(_edge(&"jump"))
			if air and n == 8:
				inputs.append(_edge(&"attack"))
			await _tick(inputs)
			var pose: Dictionary = report.spatial.movement.player
			var velocity: Vector3 = pose.velocity
			apex = maxf(apex,pose.position.y)
			if n == 8:
				before_switch = velocity
			if n == 9 and air:
				_check(before_switch.x > 1.0 and absf(velocity.x-before_switch.x) < 0.001 and is_equal_approx(before_switch.y - velocity.y,Space.GRAVITY*Space.DT),"horizontal velocity inherited and vertical gravity uninterrupted")
			if n > 2 and pose.landed:
				landed = true
				touchdown = pose.position
				break
		_check(landed and apex > 0.5 and touchdown.x > 1.0,"running jump reached apex and landed")
		scenario["apex_m"] = apex
		scenario["touchdown"] = touchdown
		if not air:
			reference = {"apex":apex,"touchdown":touchdown}
		else:
			_check(absf(reference.apex-apex) <= TRAJECTORY_TOLERANCE and touchdown.distance_to(reference.touchdown) <= TRAJECTORY_TOLERANCE,"plain jump and air attack agree within declared tolerance")

	# Calibrate the descending contact tick using the same Jolt shapes, then author
	# a one-frame event/attack exactly on that tick for all landing variants.
	var drop := Vector3(0,0.4,0)
	await _start("drop_calibration",{"player":"fall","rival":"idle"},[],{"player":drop,"rival":FAR})
	var floor_frame := -1
	for n in 60:
		await _tick()
		if report.spatial.movement.player.landed:
			floor_frame = n
			break
	_check(floor_frame > 1,"observed descending ground contact")
	if floor_frame <= 1:
		return
	for mode: String in ["default","continue","custom","forced","air_interrupt"]:
		var a := _action(&"landing_attack",60,&"fall")
		a.landing_behavior = &"" if mode == "continue" else (&"dedicated_landing" if mode == "custom" else &"land")
		a.tracks.append(_track(&"effect",&"air_marker",0,60))
		a.tracks.append(_track(&"event",&"ground_event",floor_frame,floor_frame+1))
		_strike(a,floor_frame,floor_frame+1,&"ground_cut")
		var counter := _action(&"retaliate",60)
		if mode in ["forced","air_interrupt"]:
			var f := floor_frame if mode == "forced" else floor_frame-3
			_strike(counter,f,f+1,&"return_cut",true)
		await _start("landing_" + mode,{"player":"landing_attack","rival":"retaliate"},
				[a,counter,_action(&"dedicated_landing",8)],{"player":drop})
		for n in range(floor_frame+1):
			await _tick()
		_check(report.spatial.movement.player.landed,"physical ground contact observed")
		if mode != "air_interrupt":
			_check(_event_count("event","ground_event","player") == 1 and _event_count("hit","ground_cut","rival") == 1,"touchdown frame keeps event and real hit")
		if mode == "continue":
			_check(report.actors.player.behavior == "landing_attack" and report.actors.player.execution == 1 and report.actors.player.frame == floor_frame+1,"same execution advances on the ground")
		elif mode in ["default","custom"]:
			var target := "land" if mode == "default" else "dedicated_landing"
			_check(report.actors.player.behavior == target and report.actors.player.frame == 0,"entered configured landing at step end")
			await _tick()
			_check(report.actors.player.frame == 1 and _event_count("effect_exit","air_marker","player") == 1,"landing frame zero executes once on following step")
		else:
			_check(report.actors.player.behavior == "hurt" and _event_count("effect_exit","air_marker","player") == 1,"forced reaction wins, clears effect once")
			for n in 22:
				await _tick()
			await _tick([_edge(&"jump")])
			_check(report.actors.player.behavior == "jump" and not report.actors.player.effects.has(&"air_marker"),"next jump has no interrupted effect")
	for speed: float in [0.0,3.0]:
		var curve := _action(&"curve",3,&"fall")
		curve.motion_curve = Curve.new()
		curve.motion_curve.add_point(Vector2.ZERO)
		curve.motion_curve.add_point(Vector2.ONE)
		curve.motion_distance = 0.8
		curve.exit_speed = speed
		await _start("curve_exit_%.1f" % speed,{"player":"curve","rival":"idle"},[curve],{"player":Vector3(0,3,0),"rival":FAR})
		for n in 3:
			await _tick()
		var z: float = report.spatial.movement.player.position.z
		for n in 4:
			await _tick()
		var distance: float = z-report.spatial.movement.player.position.z
		_check(absf(z+0.8)<0.001 and absf(distance - speed*4.0/60.0) < 0.002,"curve contributes authored displacement and only explicit exit speed keeps sliding")


func _camera_order() -> void:
	var reference: Array = []
	for variant: Array in [["overhead",false],["third_person",false],["overhead",true],["third_person",true]]:
		var view: String = variant[0]
		var reversed: bool = variant[1]
		await _start("%s_reversed_%s"%[view,reversed],{"player":"idle","rival":"idle"},[],{},100,50,reversed)
		var camera := Camera3D.new()
		arena.add_child(camera)
		camera.position = Vector3(0,8,6) if view == "overhead" else Vector3(0,2,4)
		camera.look_at(Vector3(0,0.8,-0.8))
		camera.current = true
		scenario["camera_pose"] = camera.transform
		var trial: Array = []
		for n in 120:
			var inputs: Array = []
			if n in [0,26,74]:
				inputs.append(_edge(&"attack"))
			if n == 65:
				inputs.append(_edge(&"jump"))
			if n == 30:
				space.drive(&"rival",Vector3.BACK,Vector3.BACK)
			if n == 52:
				space.drive(&"rival",Vector3.ZERO,Vector3.BACK)
			await _tick(inputs)
			var state: Array = []
			for id: String in ["player","rival"]:
				var actor: Dictionary = report.actors[id]
				var pose: Dictionary = report.spatial.movement[id]
				state.append([actor.behavior,actor.execution,actor.frame,actor.health,actor.stamina,actor.freeze,
					Vector3(pose.position).snapped(Vector3.ONE * 0.001), pose.landed])
			for e: Dictionary in report.events:
				if e.kind in ["transition","hit","block","cost"]:
					state.append([e.kind,e.id,e.actor,e.get("target","")])
			trial.append(state)
		if reference.is_empty():
			reference = trial
		else:
			_check(trial == reference,"world step positions, settlements, resources and landings match baseline (1 mm paths)")
		_check(_event_count("enter","light_follow","player") == 1 and _event_count("enter","air_attack","player") == 1 and _event_count("enter","land","player") == 1 and _event_count("hit","","rival") > 0,"ground chain, physical contact and aerial landing all exercised")

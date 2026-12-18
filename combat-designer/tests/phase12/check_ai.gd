extends SceneTree
## World + Jolt tests. Teleports configure the initial slot or place the
## player on a precise boundary; attacks and reactions run through the graphs.
const Game = preload("res://samples/freestyle/flow_match.gd")
const Court = Game.Encounter
const P := Game.HERO
const A := &"fist_1"
const B := &"fist_2"
const C := &"bell_1"
var g := Game.new()
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",what," step=",g._step," cues=",g.encounter.cues," decisions=",g.encounter.decisions)


func fresh(mode: int, role := Game.BLADE, first := &"") -> void:
	g.loadout = role
	g.encounter_opening = first
	g.reset(mode)
	g.world.trace_capacity = 4096
	await physics_frame


func run_to(step: int, direction := Vector3.ZERO) -> void:
	for i in range(g._step, step):g.advance(direction,Vector3.ZERO)


func events(phase: StringName, reason: StringName) -> Array:
	var trace := g.world.trace_report()
	g.encounter.append_trace(trace)
	return trace.records.filter(func(e:Dictionary)->bool:return e.phase == phase and e.reason == reason)


func pairs() -> void:
	for reverse in [false,true]:
		await fresh(Game.PAIR)
		if reverse:
			g.encounter.ids.reverse()
			g.targets.reverse()
		check(g.encounter.configs[A] == g.encounter.configs[B],"shared graph")
		run_to(1)
		check(g.encounter.cues.has(A) and g.encounter.decisions[B].reason == &"yield","stable permit")
		run_to(15)
		check(g.pos(B).distance_to(g.encounter.positions[B])>.1,"waiting guard circles")
		run_to(165)
		var hits := events(&"exchange",&"hit")
		check(hits.size() == 3 and hits[0].actor == A and hits[1].actor == B and hits[2].actor == A,
				"alternate aggressors independently of insertion order")
		check(hits.size() == 3 and hits[1].world_step >= hits[0].world_step + 30 + 24,
				"hit stop and forced recovery do not spend the response interval")
		check(hits.size() == 3 and hits[1].target_actor == P and hits[1].segment == &"punch_strike" and
				hits[1].revision == g.encounter.configs[B].graph.revision(),"trace retains attacker and graph")
	await fresh(Game.PAIR,Game.BLADE,B)
	run_to(18)
	g.queue(&"guard")
	run_to(30)
	check(g.counter_target == B and g.world.node_for(B) == &"stagger" and g.world.node_for(A) == &"idle",
			"perfect guard staggers only the chosen opener")
	run_to(56)
	check(g.world.values.health(P) == 100,"no immediate second punch after parry")
	await fresh(Game.PAIR)
	g.encounter.visible = func(id: StringName) -> bool:return id == B
	run_to(1)
	check(g.encounter.decisions[A].reason == &"offscreen" and g.encounter.cues.has(B),"offscreen actor yields")
	await fresh(Game.PAIR)
	# Leave the second guard out of the arc so only the permit holder is struck.
	g.space.teleport(B,Vector3(-4.41,.008,0),Vector3.RIGHT)
	await physics_frame
	g.queue(&"attack")
	g.advance(Vector3.ZERO,Vector3.RIGHT)
	run_to(12)
	check(g.world.node_for(A) == &"hurt" and not g.encounter.cues.has(A),"windup interrupted")
	run_to(28)
	check(g.encounter.cues.has(B),"interruption releases the permit")


func schedule() -> void:
	await fresh(Game.MIXED)
	run_to(12)
	check(g.encounter.cues[A].frame == 11 and g.encounter.cues[C].frame == 0,"windups may overlap")
	run_to(25)
	check(g.world.values.health(P) == 90 and g.world.node_for(P) == &"hurt","punch on frame 24")
	run_to(26)
	check(not g.encounter.cues.has(C) and g.world.node_for(C) == &"idle" and
			events(&"decision",&"reschedule").size() == 1,"unsafe overlap abandoned before lock")
	run_to(95)
	var hits := events(&"exchange",&"hit")
	check(hits.size() == 2 and hits[1].actor == C and hits[1].frame == 49 and hits[1].world_step > 80,
			"rescheduled bell allows full recovery")
	await fresh(Game.MIXED,Game.SHADOW)
	run_to(15)
	g.queue(&"substitute")
	run_to(36)
	check(g.assassin.hidden and g.encounter.cues[C].locked,"substitute creates a hidden target")
	check(g.encounter.cues[C].point.distance_to(Game.flat(g.pos(P))) > 2. and
			g.encounter.cues[C].point.is_equal_approx(Game.flat(g._seen())),"bell follows last visible position")
	run_to(66)
	check(g.world.values.health(P) == 100 and events(&"exchange",&"miss").size() == 1,
			"old position receives the attack")


func bells() -> void:
	await fresh(Game.BELL)
	check(Court.problem(Court.FIST).is_empty() and Court.problem(Court.BELL).is_empty(),"authored trajectories")
	var bad := Court.BELL.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as CDCharacterConfig
	bad.graph.node_for(&"bell").definition.tracks.pop_back()
	check(not Court.problem(bad).is_empty(),"missing spawn rejected")
	run_to(12,Vector3.BACK)
	var early: Vector3 = g.encounter.cues[C].point
	run_to(25,Vector3.BACK)
	var point: Vector3 = g.encounter.cues[C].point
	check(g.encounter.cues[C].locked and point.distance_to(early) > .75,"follows until frame 24")
	run_to(49,Vector3.BACK)
	check(g.encounter.cues[C].point == point and g.world.skills.live.size() == 1 and
			g.world.skills.live.values()[0].position == point and g.world.values.health(P) == 100,
			"real entity spawned at the fixed mark, no contact on birth")
	g.space.teleport(P,point+Vector3(1.301,.008,0),Vector3.LEFT)
	run_to(53)
	check(g.world.values.health(P) == 100,"outside circle is safe")
	g.space.teleport(P,point+Vector3(1.299,.008,0),Vector3.LEFT)
	run_to(54)
	var hits := events(&"exchange",&"hit")
	check(hits.size() == 1 and hits[0].frame == 53 and hits[0].entity == 1 and
			g.world.values.health(P) == 84 and g.world.skills.live.is_empty(),"entry on fifth tick lands")
	for role: CDCharacterConfig in [Game.BLADE,Game.MAGE,Game.SHADOW]:
		await fresh(Game.BELL,role)
		run_to(44)
		g.queue(&"guard" if role == Game.BLADE else (&"ward" if role == Game.MAGE else &"substitute"))
		run_to(58)
		check(g.world.values.health(P) == 84 and events(&"exchange",&"hit").size() == 1 and
				events(&"exchange",&"block").is_empty(),"unblockable, single contact for %s" % role.graph.graph_id)
	await fresh(Game.BELL)
	run_to(29)
	g.queue(&"pull")
	run_to(50)
	check(g.world.values.health(C) < 90 and not g.encounter.cues.has(C) and g.world.skills.serial == 0,
			"interrupt prior to generation clears marker")
	await fresh(Game.BELL)
	run_to(32)
	g.queue(&"pull")
	run_to(49)
	check(g.world.values.health(C) < 90 and g.world.skills.live.size() == 1,"contact on spawn does not erase emitted entity")
	# Pull moves the swordsman away. Re-enter the mark during hit stop.
	g.space.teleport(P,g.encounter.cues[C].point+Vector3.UP*.008,Vector3.RIGHT)
	run_to(55)
	check(g.world.values.health(P) == 84 and events(&"exchange",&"hit").size() == 1,"spell survives source hit stop")
	await fresh(Game.BELL)
	run_to(49)
	g.world.values.commit(C,0,-90)
	run_to(50)
	check(g.world.skills.live.is_empty() and g.encounter.cues.is_empty(),"death cleans active entity")
	await fresh(Game.MIXED)
	check(g.encounter.cues.is_empty() and g.encounter.decisions.is_empty() and g.world.skills.live.is_empty()
			and g.world.values.health(P) == 100 and g.encounter.response_left == 0,"clean restart")


func collisions() -> void:
	# A body shove from a fire chaser is not a damaging contact on the
	# second victim. It must still cancel a windup before a bell can spawn.
	await fresh(Game.MIXED,Game.MAGE,C)
	run_to(18)
	g.push.launch(A,g.pos(A).direction_to(g.pos(C)),g.pos(P),g.LIMIT,false,func(_id):return true)
	run_to(36)
	check(not g.encounter.cues.has(C) and g.world.node_for(C) != &"bell","body transfer interrupts the ringer")
	run_to(56)
	check(g.world.skills.serial == 0 and g.world.values.health(P) == 100,"no ghost strike after transfer")
	# Bypass only the *scheduler* to exercise a simultaneous, physically
	# overlapping punch and independent bell. Both must enter one batch.
	for role: CDCharacterConfig in [Game.BLADE,Game.SHADOW,Game.MAGE]:
		await fresh(Game.MIXED,role,C)
		run_to(25)
		for step in range(26,51):
			var inputs := []
			if step == 26:inputs.append({"actor":A,"intent":&"punch","ttl":1})
			if step == 47:
				var defend := &"guard" if role == Game.BLADE else (&"ward" if role == Game.MAGE else &"substitute")
				inputs.append({"actor":P,"intent":defend,"ttl":1})
			g._step = step
			g.report = g.world.step(inputs)
		var outcomes := {}
		for e: Dictionary in g.report.events:
			if e.actor == P and e.kind in ["hit","block"]:outcomes[e.id] = e.kind
		check(outcomes.get(&"bell_drop") == "hit" and outcomes.get(&"punch_strike") == "block"
				and g.world.values.health(P) == 84,"bell bypass and punch defense share a batch for %s" % role.graph.graph_id)


func outcomes() -> void:
	for defeated in [A,C]:
		await fresh(Game.MIXED)
		g.training.infinite_golem_health = true
		g.world.values.commit(defeated,0,-120)
		run_to(1)
		var survivor: StringName = C if defeated == A else A
		check(g.alive() == 1 and g.outcome().is_empty() and g.world.values.health(survivor) == g.encounter.hp[survivor],
				"defeating either first does not end the round")
		g.world.values.commit(survivor,0,-120)
		run_to(2)
		check(g.outcome() == &"win" and g.encounter.cues.is_empty(),"victory after clearing both")
	for count in [1,2]:
		await fresh(Game.MIXED)
		g.world.values.commit(P,0,-100)
		for id in g.targets.slice(0,count):g.world.values.commit(id,0,-120)
		run_to(1)
		check(g.outcome() == (&"draw" if count == 2 else &"loss"),"settle whole step before declaring winner")


func obstacles() -> void:
	await fresh(Game.FIST)
	g.space.teleport(P,Vector3(-6.06,.008,-1),Vector3.RIGHT)
	g.space.teleport(A,Vector3(-3.84,.008,-1),Vector3.LEFT)
	await physics_frame
	run_to(1)
	check(g.encounter.decisions[A].reason == &"obstacle","pier blocks initial strike")
	run_to(190)
	check(g.world.values.health(P) < 100,"walks around pier and reacquires")
	await fresh(Game.BELL)
	g.space.teleport(P,Vector3(1.4,.008,0),Vector3.RIGHT)
	g.space.teleport(C,Vector3(3.1,.008,0),Vector3.LEFT)
	await physics_frame
	run_to(15)
	check(g.pos(C).x > 3.35 and g.encounter.decisions[C].reason == &"retreat","retreats in open space")
	await fresh(Game.BELL)
	g.space.teleport(P,Vector3(4.8,.008,2),Vector3.RIGHT)
	g.space.teleport(C,Vector3(6.06,.008,2),Vector3.LEFT)
	await physics_frame
	run_to(10)
	check(g.pos(C).x < 6.12 and g.encounter.cues.has(C),"no endless retreat at boundary")


func _run() -> void:
	root.add_child(g)
	await physics_frame
	await pairs()
	await schedule()
	await bells()
	await collisions()
	await outcomes()
	await obstacles()
	g.free()
	print("P12 AI checks=",checks," failures=",failures)
	quit(1 if failures else 0)

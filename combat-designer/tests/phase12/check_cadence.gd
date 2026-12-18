extends "check_ai.gd"
## P12-08b. Resolve pressure with real attack frames, hit stop and movement.
const LEAD := &"captain"


func reservations() -> void:
	await fresh(Game.SQUAD)
	run_to(12)
	check(g.encounter.cues.get(C,{}).get("preparing",false),
			"do not mark a speculative bell under the first punch")
	run_to(18)
	g.queue(&"guard")
	var projected := false
	for i in range(19,29):
		run_to(i)
		if g.encounter.cues.has(C) and not g.encounter.cues[C].preparing:projected = true
	check(not projected and not g.encounter.cues.has(C) and g.world.skills.serial == 0,
			"parry releases the reservation before either floor warning or emission")
	check(events(&"decision",&"reschedule").size() == 1 and g.encounter._wait_for.has(A),
			"the ringer remembers which partner consumed the response margin")
	await fresh(Game.SQUAD,Game.SHADOW)
	check(g.encounter._wait_for.is_empty(),"new encounter clears partner history")
	run_to(15)
	g.queue(&"substitute")
	var first := 0
	var flicker := false
	var locked := false
	for i in range(16,62):
		run_to(i)
		var cue: Dictionary = g.encounter.cues.get(C,{})
		if cue.is_empty() or cue.preparing:
			if first > 0:flicker = true
		elif first == 0:first = i
		if cue.get("locked",false):locked = true
	check(first > 15 and first <= 29 and locked and not flicker,
			"projection is continuous for at least seven steps before lock and through emission")
	check(events(&"decision",&"project").size() == 1 and g.world.skills.serial == 1,
			"one projected bell for a resolved reservation")


func pressure() -> void:
	await fresh(Game.SQUAD,Game.SHADOW,LEAD)
	g.encounter.first_move = &"crush"
	g.world.values.commit(A,0,-120)
	g.world.values.commit(C,0,-90)
	g.space.teleport(LEAD,g.pos(P)+Vector3.RIGHT*1.55,Vector3.LEFT)
	await physics_frame
	var start := g.pos(LEAD)
	for i in range(1,29):
		if i in [1,11,21]:g.queue(&"attack")
		run_to(i)
	check(events(&"exchange",&"interrupted").size() == 2 and g.encounter._members[LEAD].turn == 0,
			"two interrupted windups do not advance the attack rotation")
	run_to(30)
	check(g.encounter.decisions[LEAD].reason == &"regroup" and not g.encounter.cues.has(LEAD),
			"only after leaving hit stun, move instead of starting a third warning")
	var health: int = g.world.values.health(LEAD)
	run_to(34)
	check(g.world.values.health(LEAD) < health and g.world.node_for(LEAD) == &"hurt",
			"the third knife can interrupt the step, no invulnerability")
	var remaining: int = g.encounter._reset_left
	run_to(43)
	check(g.encounter._reset_left == remaining,"hit stun cannot spend the footwork budget")
	run_to(62)
	var away := Game.flat(g.pos(LEAD)-start)
	check(away.x > .45 and absf(away.z) > .45,"the leader opens distance and changes lane")
	run_to(125)
	check(g.encounter._members[LEAD].turn == 1 and g.encounter._interruptions == 0,
			"on a clean opening the leader resumes its normal rotation after one real attack")


func _run() -> void:
	root.add_child(g)
	await physics_frame
	await reservations()
	await pressure()
	g.free()
	print("P12 CADENCE checks=",checks," failures=",failures)
	quit(1 if failures else 0)

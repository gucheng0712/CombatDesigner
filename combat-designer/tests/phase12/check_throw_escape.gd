extends "final_play.gd"
## Take over after the first kick and before any dodge input in the demo.
## Hit Stop freezes both actors, but the captain's second punch keeps running.

func _landing(press: int, miss := false) -> void:
	var g := trial.game
	_tap(KEY_P)
	await physics_frame
	tick(519)
	_tap(KEY_A)
	check(not trial.route and g.action == &"slam" and g.assassin.held(F), "manual airborne handoff")
	var before := g.world.values.stamina(P)
	var hp := g.world.values.health(P)
	var original := g.space.can_contact
	if miss:
		# Suppress only this player's contact. Both bodies still land,
		# and the captain can hit the player's unprotected recovery.
		g.space.can_contact = func(source: StringName, target: StringName) -> bool:
			return source != P and original.call(source,target)
	var allowed := not miss and press >= 525 and press <= 530
	var slams := 0
	var dodges := 0
	var punches := 0
	var evaded := false
	var impact := Vector3.ZERO
	for step in range(520,565):
		if step == press:
			key(KEY_A)
			_tap(KEY_SHIFT)
		tick()
		if step == press:key(KEY_A,false)
		for e: Dictionary in g.report.events:
			if e.kind == "enter" and e.actor == P and e.id == &"dodge":
				dodges += 1
				check(step == 530, "no dodge before actual touchdown")
			if e.kind == "hit" and e.actor == F and e.id == &"slam":
				slams += 1
				check(step == 530 and e.damage == 54 and g.report.spatial.movement[F].landed,
						"one ordinary landing strike")
			if e.actor == P and e.id == &"flurry_right":
				if e.kind == "hit":punches += 1
				if e.kind == "immune" and step == 536 and g.action == &"dodge":evaded = true
		if step == 530:
			impact = g.pos(P)
			var rings := trial.fx._active.filter(func(effect):return effect.kind == &"slam")
			check(rings.size() == int(not miss), "one landing effect only on hit")
			check((g.assassin.status(F) == &"down") == not miss, "only a connected throw knocks down")
		if not miss and step >= 530 and step <= 535:
			check(g.report.actors[P].freeze == 535-step and g.report.actors[F].freeze == 535-step
					and g.pos(P).is_equal_approx(impact), "shared five-step stop before moving")
	g.space.can_contact = original
	check(slams == int(not miss) and dodges == int(allowed), "touchdown gate, Shift at %d" % press)
	check(punches == int(not allowed) and evaded == allowed, "ordinary flurry at W536")
	check(g.world.values.health(P) == hp-14*punches, "punch damage exactly once")
	check(g.world.values.stamina(P) == before and not g.assassin.held(F), "no extra grab cost or hold")
	if allowed:check(g.pos(P).x < impact.x-1.5, "brief directional input survives landing stop")


func _run() -> void:
	root.size = Vector2i(1920,1080)
	root.content_scale_size = root.size
	trial = Entry.instantiate()
	root.add_child(trial)
	trial.set_physics_process(false)
	await physics_frame
	await physics_frame
	_tap(KEY_J)
	_tap(KEY_8)
	# No input, just outside and inside the six-step buffer, then too late.
	for press in [0,524,525,530,531,536]:await _landing(press)
	await _landing(530,true)
	# Earlier in this same fight a real sweep interrupts the descent.
	await _throw(true)
	trial.sounds.reset()
	trial.free()
	print("P12 THROW ESCAPE checks=",checks," failures=",failures)
	quit(1 if failures else 0)

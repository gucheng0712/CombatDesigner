extends SceneTree
## Real contacts, normal inputs and a private Timeline copy for the counter
## boundary. Teleports only set the initial facing or obstacle fixture.
const Match = preload("res://samples/freestyle/flow_match.gd")
const Timeline = preload("timeline_case.gd")
const P := Match.HERO
const E := Match.Duel.ID
var game := Match.new()
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label, " step=", game.world.world_step, " action=", game.action, "/", game.frame,
				" target=", game.target, " stamina=", game.world.values.stamina(P))


func fresh(opening := &"", role := Match.SHADOW, drill := 0) -> void:
	game.loadout = role
	game.practice_opening = opening
	game.fixed_facing = false
	game.reset(drill if opening.is_empty() else Match.DUEL)
	game.world.trace_capacity = 2048
	await physics_frame


func tick(input := &"", aim := Vector3.ZERO, move := Vector3.ZERO) -> void:
	if input != &"":game.queue(input)
	game.advance(move, aim)


func run_steps(count: int) -> void:
	for i in count:tick()


func at_frame(action: StringName, frame: int) -> void:
	for i in 64:
		var hero: Dictionary = game.report.actors[P]
		if hero.behavior == action and hero.frame == frame and not hero.freeze:return
		tick()
	check(false, "could not reach %s/%d" % [action,frame])


func ram(role: CDCharacterConfig, offset: int, success: bool, wall := false) -> Vector3:
	await fresh(&"ram", role)
	if wall:
		game.space.teleport(P, Vector3(0,.008,-4.24), Vector3.FORWARD)
		game.space.teleport(E, Vector3(0,.008,-5.94), Vector3.BACK)
		await physics_frame
	var start := Match.flat(game.pos(P))
	run_steps(offset)
	tick(&"substitute")
	run_steps(24-offset)
	var results: Array = game.report.events.filter(func(e: Dictionary) -> bool:
		return e.actor == P and e.kind in ["block","hit"])
	check(results.size() == 1 and results[0].id == &"ram_strike" and results[0].frame == 24-offset
			and results[0].kind == ("block" if success else "hit"), "first contact at S+24, press S+%d" % offset)
	check(game.world.values.health(P) == (100 if success else 88) and game.world.values.stamina(P) == (8 if success else 4),
			"counter pays once and only refunds on success")
	check(game.report.actors[P].freeze == (0 if success else 2) and game.report.actors[E].freeze == (0 if success else 2),
			"override both halves of hit stop only on success")
	run_steps(6)
	if wall:
		check(not game.assassin.hidden and Match.flat(game.pos(P)).is_equal_approx(start)
				and game.assassin.reason.contains("受阻"), "wall blocks all three swap destinations")
	elif success:
		check(game.assassin.hidden_steps == 120 and game.world.node_for(P) == &"idle"
				and absf(game.pos(P).x-game.pos(E).x-1.15) < .01, "six-step swap lands behind source")
	else:
		check(not game.assassin.hidden and game.world.node_for(P) == &"hurt", "missed counter stays visible")
	return game.pos(P)


func timing() -> void:
	var base := Match.SHADOW
	var shorter := Timeline.with_end(base, &"substitute", &"counter", 8)
	check(shorter != null and shorter.graph.revision() != base.graph.revision(), "saved counter window changes revision")
	if not shorter:return
	var restored := Timeline.with_end(shorter, &"substitute", &"counter", 12)
	check(restored != null and restored.graph.revision() == base.graph.revision(), "reloaded original revision")
	if not restored:return
	var a := await ram(base,14,true)
	await ram(shorter,14,false)
	await ram(shorter,18,true)
	var restored_pos := await ram(restored,14,true)
	check(a.is_equal_approx(restored_pos), "same swap after restoring the counter window")
	await ram(base,13,true) # last valid counter frame 11
	await ram(base,12,false)
	await ram(base,24,true)
	await ram(base,14,true,true)
	for spec in [[&"sweep",34], [&"crush",48], [&"leap",52]]:
		await fresh(spec[0])
		run_steps(spec[1]-5)
		tick(&"substitute")
		run_steps(7)
		check(game.world.values.health(P) < 100 and not game.assassin.hidden and game.world.values.stamina(P) == 4,
				"cannot counter " + spec[0])


func approach(rear: bool) -> void:
	await fresh()
	if rear:
		game.fixed_facing = true
		var foe := game.targets[0]
		game.space.teleport(foe,game.pos(foe),Match.flat(game.pos(foe)-game.pos(P)).normalized())
		await physics_frame
	tick(&"stealth")
	run_steps(9)
	check(game.assassin.hidden == rear and game.world.values.stamina(P) == (9 if rear else 6),
			"stealth requires both rear checks")


func duration() -> void:
	await approach(false)
	tick(&"stealth")
	check(game.assassin.cooldown(&"stealth") > 0 and game.world.node_for(P) != &"whirl", "front does not allow a second use")
	await approach(true)
	var seen := game.pos(P)
	for i in 119:tick(&"", Vector3.ZERO, Vector3.RIGHT)
	check(game.assassin.hidden_steps == 1 and game.assassin.visible_position().is_equal_approx(seen)
			and game.pos(P).distance_to(seen)>1., "last visible point remains fixed through hidden step 119")
	tick()
	check(not game.assassin.hidden and game.assassin.visible_position().is_equal_approx(game.pos(P)), "visible after 120 steps")
	for input in [&"jump",&"dodge"]:
		await approach(true)
		tick(input)
		tick()
		check(not game.assassin.hidden and game.action == input, "break stealth on " + input)


func flurry() -> void:
	await fresh(&"flurry")
	var last := game.pos(P)
	run_steps(11)
	tick(&"substitute")
	run_steps(14)
	check(game.world.world_step == 26 and game.assassin.hidden and game.world.values.stamina(P)==8,
			"first fist countered without freezing the second fist")
	run_steps(30)
	check(game.duel.heading.dot(Match.flat(last-game.pos(E)).normalized()) > .99 and game.world.values.health(P)==100,
			"second fist locks the last visible point")
	await fresh(&"flurry")
	run_steps(11)
	tick(&"substitute")
	run_steps(14)
	tick(&"stealth")
	run_steps(9)
	check(game.assassin.status(E) == &"paralyzed" and game.assassin.remaining(E)==60 and game.world.values.health(E)==438,
			"whirl interrupts flurry and paralyzes the elite for 60 effective steps")
	at_frame(&"idle",0)
	tick(&"launch")
	check(game.world.node_for(P)==&"idle" and not game.assassin.can_launch(), "paralysis is not stun")
	tick(&"attack")
	run_steps(5)
	check(not game.assassin.held(E) and game.assassin.protection(E)==60 and not game.assassin.can_launch()
			and game.world.values.health(E)==431, "normal knife wakes elite without launch permission")


func refill() -> void:
	for knives in [1,2]:
		await fresh(&"flurry")
		game.world.values.commit(P,-1,0)
		run_steps(11)
		tick(&"substitute")
		run_steps(14)
		tick(&"attack")
		run_steps(6)
		check(game.assassin.status(E)==&"stun" and game.assassin.remaining(E)==32 and game.world.values.stamina(P)==4,
				"backstab stops the second fist with 32-step stun")
		at_frame(&"backstab",11)
		tick(&"attack")
		at_frame(&"knife1",9)
		check(game.world.values.stamina(P)==5 and game.assassin.remaining(E)==18,
				"one knife restores one point without restarting stun")
		if knives == 2:
			tick(&"attack")
			at_frame(&"knife2",10)
		tick(&"launch")
		run_steps(9)
		if knives == 2:
			check(game.world.values.health(E)==410 and not game.assassin.held(E) and game.assassin.protection(E)>0,
					"late contact after the second knife deals only six and cannot launch")
			continue
		check(game.assassin.status(E)==&"launched" and game.world.values.stamina(P)==3, "one refill leaves three")
		run_steps(9)
		tick(&"attack")
		run_steps(28)
		check(game.world.values.stamina(P)==0 and game.world.values.health(E)==355 and game.assassin.status(E)==&"down",
				"four-point opening plus one knife funds one landing")


func crowd() -> void:
	await fresh(&"", Match.SHADOW, 1)
	game.fixed_facing = true
	var a := game.targets[0]
	var b := game.targets[1]
	game.space.teleport(P, Vector3(-2,.008,-4.5), Vector3.RIGHT)
	game.space.teleport(a, Vector3(-.3,.008,-4.5), Vector3.RIGHT)
	game.space.teleport(b, Vector3(-1.45,.008,-5.8), Vector3.BACK)
	await physics_frame
	tick(&"stealth",Vector3.RIGHT)
	run_steps(9)
	tick(&"stealth")
	run_steps(10)
	check(game.assassin.status(a)==&"paralyzed" and game.assassin.remaining(a)==120
			and game.assassin.cooldown(&"stealth")>0 and game.assassin.cooldown(&"whirl")>0,
			"independent cooldowns and 120-step training paralysis")
	at_frame(&"idle",0)
	tick(&"launch",Vector3.FORWARD)
	check(game.target==b and game.world.node_for(P)==&"idle", "switch to B without borrowing A's control")
	tick(&"attack",Vector3.FORWARD)
	run_steps(5)
	check(game.world.values.health(b)==game.target_health-7 and game.assassin.status(a)==&"paralyzed"
			and game.world.values.health(a)==game.target_health-12 and game._hits==2, "B takes the knife, A stays asleep")


func knife_exits() -> void:
	# Short tap during hit stop. Releasing direction before the link must
	# not turn a chosen escape into the default backwards dodge.
	await fresh()
	tick(&"attack")
	run_steps(5)
	check(game.report.actors[P].freeze>0 and game.assassin.can_slip(),"hit confirms exit during stop")
	tick(&"dodge",Vector3.ZERO,Vector3.FORWARD)
	run_steps(6)
	check(game.action==&"dodge" and game.evade_heading.is_equal_approx(Vector3.FORWARD),"buffer keeps slip direction")

	# A missed cut has the same animation window but no required_hit.
	await fresh()
	game.space.teleport(P,Vector3(5,.008,0),Vector3.LEFT)
	await physics_frame
	tick(&"attack")
	at_frame(&"knife1",10)
	tick(&"dodge")
	run_steps(8)
	check(not game.assassin.can_slip() and game.world.node_for(P)==&"knife1"
			and game.world.values.stamina(P)==5,"no slip or resource on whiff")

	await fresh()
	tick(&"attack")
	at_frame(&"knife1",18)
	tick(&"dodge")
	run_steps(3)
	check(game.world.node_for(P)==&"idle","expired cancel does not leak to idle")

	# A full chain earns the five points needed to fund a new substitute
	# route. The next chain at the cap must never overflow.
	await fresh()
	game.world.values.commit(P,-5,0)
	for n in 3:
		tick(&"attack")
		at_frame(&"knife1",9)
		tick(&"attack")
		at_frame(&"knife2",10)
		tick(&"attack")
		at_frame(&"knife3",14)
		check(game.world.values.stamina(P)==mini(10,5*(n+1)),"full knife income and cap")
		check(game.assassin.can_slip(),"third hit allows recovery cut")
		at_frame(&"idle",0)
	await fresh()
	tick(&"substitute")
	check(game.assassin.cooldown(&"substitute")==210,"counter uses full cooldown even on miss")
	run_steps(28)
	check(game.world.node_for(P)==&"substitute" and not game.assassin.hidden,"unconfirmed seal recovery")
	run_steps(181)
	tick(&"substitute")
	check(game.world.node_for(P)==&"idle" and game.world.values.stamina(P)==4,"last cooldown step refused")
	tick(&"substitute")
	check(game.world.node_for(P)==&"substitute" and game.world.values.stamina(P)==3,"reopened counter pays again")


# These patterns must leave openings in the ordinary B duel. Do not fix
# the exact defeat tick: minor movement tuning may change the last punch.
func pressure() -> void:
	for pattern in [[&"attack"],[&"substitute"],[&"stealth"],[&"dodge"],[&"substitute",&"attack"]]:
		await fresh(&"",Match.SHADOW,Match.DUEL)
		var sent := 0
		for i in 1200:
			if i % 5 == 0:
				tick(pattern[sent % pattern.size()])
				sent += 1
			else:tick()
			if not game.duel.result.is_empty():break
		check(game.duel.result==&"loss" and game.world.values.health(E)>0,
				"repeating %s does not suppress the elite" % [pattern])


func _run() -> void:
	root.add_child(game)
	await timing()
	await duration()
	await flurry()
	await refill()
	await crowd()
	await knife_exits()
	await pressure()
	print("ASSASSIN STEALTH checks=",checks," failures=",failures)
	quit(1 if failures else 0)

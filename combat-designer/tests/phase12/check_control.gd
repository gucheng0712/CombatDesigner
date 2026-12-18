extends "check_boss.gd"
## Stage spacing, prior pressure and rune inventory only. Combat input,
## graph transitions, hit stop, transfers and recovery are the live path.
const ShadowRoute = preload("res://samples/freestyle/assassin_route.gd")
const SWORD := {1:&"rise",22:&"storm",37:&"attack",55:&"attack",70:&"attack",89:&"storm"}
const SPEAR := {1:&"heavy",28:&"qte",46:&"light",65:&"light",84:&"heavy"}


func close_stage(role: CDCharacterConfig, move := &"ram", pressure := 0) -> void:
	await boss_at(1000,move,role)
	g.space.teleport(P,Vector3(0,.008,0),Vector3.RIGHT)
	g.space.teleport(W,Vector3(1.66,.008,0),Vector3.LEFT)
	if pressure:g.boss.damage(pressure,&"fixture")
	await physics_frame


func air_route(role: CDCharacterConfig, opened: bool, wait := 0) -> void:
	var expected := []
	var route := ShadowRoute.new()
	if role == Game.SHADOW:
		await boss_at(1000,&"ram",role)
		expected = [&"backstab",&"launch",&"kick1",&"kick2",&"kick3",&"slam"]
	else:
		await close_stage(role,&"ram",100 if opened else 0)
		if role == Game.BLADE:
			expected = [&"rise_12",&"chase_10",&"air1_08",&"air2_09",&"air3_12",&"plunge_14"]
		else:
			expected = [&"vault",&"sky_chase",&"sky_arc",&"sky_spin",&"meteor"]
	var label := "%s opened=%s wait=%d " % [role.graph.graph_id,opened,wait]
	run_to(wait)
	var peak := 0.
	var contacts := []
	var recovered := -1
	var last_strike := -1
	var protected_air := false
	for step in range(1,241):
		var key: StringName
		if role == Game.BLADE:
			key = SWORD.get(step,&"")
		elif role == Game.MAGE:
			if step == 1:g.mage.air.heavy_held = true
			if step == 18:g.mage.air.heavy_held = false
			key = SPEAR.get(step,&"")
		else:
			if step == 25:key = &"substitute"
			if step == 39 and opened:g.boss.damage(100,&"fixture")
			if step >= 40:key = route.tick(g)
		if not key.is_empty():g.queue(key)
		g.advance(Vector3.ZERO,Vector3.ZERO)
		peak = maxf(peak,g.pos(W).y)
		if g.boss.broken() and g.boss.remaining == 0 and g._airborne(W):protected_air = true
		for e: Dictionary in g.report.events:
			if e.actor == W and e.kind == "hit":
				contacts.append(e.id)
				last_strike = g._step
		if g.boss.recovery_end > 0:
			recovered = g._step
			break
	if not opened:
		check(contacts.has(expected[0]) and not contacts.has(expected[1]),label+"opener hurts without pursuit")
		check(peak < .05 and g.boss.posture < 100 and not g.boss.broken(),label+"weight resists launch but pressure remains")
		if role == Game.SHADOW:check(not g.assassin.can_launch(),label+"no throw ticket without break")
		return
	check(contacts == expected,label+"complete air route "+str(contacts))
	check(peak > 1. and recovered > last_strike and recovered < wait + 240,label+"recovery waits for finisher")
	check(not g.boss.busy() and g.boss.posture == 100 and not g.boss.allow_launch(),label+"launch authorization cleared")
	check(g.boss.recovery_end == recovered + Game.Posture.RECOVER,label+"brief control resistance")
	if wait > 0:
		check(protected_air,label+"earned pursuit survives window expiry")
	run_to(recovered+90)
	check(not g.boss.busy() and g._step >= g.boss.recovery_end and g.world.values.health(W) > 0,
			label+"no permanent control")


func cast(rune: StringName) -> void:
	g.mage.slots.assign([rune])
	g.queue(&"light")
	run_to(g._step+8)
	check(g.mage.release_end > g._step,"light earns release ticket")
	g.queue(&"release")
	for i in 15:
		g.advance(Vector3.ZERO,Vector3.ZERO)
		for event: Dictionary in g.report.events:
			if event.actor == W and event.kind == "hit" and event.id == StringName("bolt_"+String(rune)):return
	check(false,"chaser did not land: "+String(rune))


func chasers() -> void:
	for opened in [false,true]:
		for rune: StringName in [&"fire",&"water",&"wind",&"earth"]:
			await close_stage(Game.MAGE,&"sweep",100 if opened else 0)
			await cast(rune)
			var v := g.mage.victim(W)
			var before := g.pos(W)
			var label := "%s opened=%s " % [rune,opened]
			check(g.world.values.health(W) < 1000 and v.posture == g.boss.posture and g.boss.posture < 100,
					label+"one shared posture meter")
			match rune:
				&"fire":
					check(g.push.velocity.has(W) == opened,label+"full transfer only when broken")
					run_to(g._step+15)
					var distance := g.pos(W).distance_to(before)
					check(distance > 2. if opened else distance > .05 and distance < .5,label+"actual displacement "+str(distance))
				&"water":
					check(v.ice_until-g._step == (60 if opened else 16),label+"bounded freeze")
				&"wind":
					run_to(g._step+15)
					check((g.pos(W).y > .6) == opened,label+"airborne authorization")
				&"earth":
					check((v.grounded_until > g._step) == opened,label+"ground control authorization")
	await close_stage(Game.MAGE,&"ram",100)
	run_to(142)
	check(not g.boss.broken() and g._step < g.boss.recovery_end,"recovery begun")
	await cast(&"water")
	check(g.mage.victim(W).ice_until <= g._step and g.boss.posture < 100,"temporary freeze resistance still takes pressure")


func armour() -> void:
	for pressure in [0,90]:
		await close_stage(Game.BLADE,&"crush",pressure)
		run_to(26)
		g.queue(&"rise")
		run_to(39)
		check(g.boss.posture == maxi(0,100-pressure-11) and g.world.values.health(W) < 1000,
				"armour keeps HP and posture damage")
		check(g.boss.broken() == (pressure == 90) and not g._airborne(W),"resolving blow does not self-authorize a launch")
		run_to(70)
		check((g.world.values.health(P) == 100) == (pressure == 90),"only break interrupts committed smash")
	await close_stage(Game.MAGE,&"crush")
	run_to(27)
	await cast(&"water")
	check(g.boss.armored() and g.mage.victim(W).ice_until <= g._step and g.boss.posture < 100,
			"crush resists ice without ignoring chaser pressure")


func rise_break() -> void:
	# The first F cracks the shell. It cannot launch retroactively or
	# consume the one launch authorized by the newly opened window.
	await close_stage(Game.BLADE,&"ram",90)
	g.queue(&"rise")
	run_to(13)
	check(g.boss.broken() and not g._airborne(W) and g.combo == 1,"first rise breaks armour on the ground")
	run_to(65)
	check(g.world.node_for(P) == &"idle" and g.boss.allow_launch() and not g.spent(&"rise")
			and g.combo == 1,"F reopens before the original combo expires")
	g.queue(&"rise")
	run_to(87)
	check(g._airborne(W) and g.spent(&"rise") and not g.boss.allow_launch() and g.combo == 2,
			"second rise earns and consumes exactly one launch")


func backstab_break() -> void:
	# The substitution leaves 18 posture. Backstab must open the full
	# stun window on that same contact so F can still connect after startup.
	await boss_at(1000,&"ram",Game.SHADOW)
	g.boss.damage(70,&"fixture")
	var route := ShadowRoute.new()
	var hits := []
	for step in range(1,175):
		if step == 25:g.queue(&"substitute")
		if step >= 40:
			var intent := route.tick(g)
			if not intent.is_empty():g.queue(intent)
		g.advance(Vector3.ZERO,Vector3.ZERO)
		for e: Dictionary in g.report.events:
			if e.actor == W and e.kind == "hit":hits.append(e.id)
		if step == 38:check(g.assassin.hidden and g.boss.posture == 18,"substitution alone does not break")
		if step == 51:
			check(g.boss.break_at == step and g.assassin.remaining(W) == 32,
					"backstab gets full stun on the breaking hit")
		if step == 71:
			check(g.assassin.status(W) == &"launched" and not g.boss.allow_launch(),
					"stun is still valid on F impact")
	check(hits == [&"backstab",&"launch",&"kick1",&"kick2",&"kick3",&"slam"],
			"breaking backstab keeps all three passes and the throw")


func finish() -> void:
	for opened in [false,true]:
		await close_stage(Game.MAGE,&"sweep",100 if opened else 0)
		run_to(3)
		check((g.mage.execute_target == W) == opened,"Z requires posture break")
		g.queue(&"finish")
		run_to(68)
		check(g.world.values.health(W) == (925 if opened else 1000),"fixed 75 damage instead of remaining HP")
		check(not g.boss.broken() and g.mage.execute_target.is_empty(),"cannot chain executions")


func escape() -> void:
	for role: CDCharacterConfig in [Game.BLADE,Game.SHADOW,Game.MAGE]:
		await boss_at(500,&"",role)
		run_to(150)
		check(g.world.values.health(P) == 70 and g.world.node_for(P) == &"hurt","first bell and shoulder both landed")
		for i in 27:
			if g.world.node_for(P) == &"idle":break
			g.advance(Vector3.ZERO,Vector3.ZERO)
		g.queue(&"dodge")
		run_to(183,Vector3.BACK)
		check(g.world.values.health(P) == 70 and g.encounter.echo.is_empty(),"recover and dodge before echo: "+String(role.graph.graph_id))


func _run() -> void:
	root.add_child(g)
	await physics_frame
	for role: CDCharacterConfig in [Game.BLADE,Game.SHADOW,Game.MAGE]:
		await air_route(role,false)
		await air_route(role,true)
	await air_route(Game.BLADE,true,119)
	await chasers()
	await armour()
	await rise_break()
	await backstab_break()
	await finish()
	await escape()
	g.free()
	print("P12 CONTROL checks=",checks," failures=",failures)
	quit(1 if failures else 0)

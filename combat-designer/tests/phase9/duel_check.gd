extends SceneTree
## Normal world and spatial adapter. Only explicit boundary fixtures set positions or HP.
const Match = preload("res://samples/freestyle/flow_match.gd")
const P := Match.HERO
const E := Match.Duel.ID
var game := Match.new()
var failures := 0
var checks := 0
var output := ""


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label, " step=", game.world.world_step, " player=", game.action,
				" enemy=", game.world.node_for(game.targets[0]), " previous=", game.duel.previous if game.duel else &"training")


func fresh(opening := &"ram", record := false) -> void:
	game.trial_opening = opening
	game.reset(Match.DUEL)
	if record:game.world.trace_capacity = 8192
	await physics_frame


func tick(key := &"", move := Vector3.ZERO) -> void:
	if not key.is_empty():game.queue(key)
	game.advance(move, Vector3.ZERO)


func until(step: int) -> void:
	while game.world.world_step < step and (not game.duel or game.duel.result.is_empty()):
		tick()


func timing() -> void:
	for press in [7, 8, 26]:
		await fresh()
		until(press - 1)
		game.guard_held = true
		tick(&"guard")
		until(29)
		if press == 7:
			check(game.duel.previous == &"block" and game.block_step == 25 and game.counter_end < 0,
					"one step early becomes a block")
		elif press == 8:
			check(game.duel.previous == &"parry" and game.world.node_for(E) == &"stagger"
					and game.counter_end == 85, "guard frame 17 opens exactly 60 counter steps")
		else:
			check(game.world.values.health(P) == 88 and game.counter_end < 0, "late guard")
	for last in [85,86]:
		await fresh()
		until(7)
		tick(&"guard")
		until(last - 1)
		tick(&"attack")
		until(last + 16)
		check(game.action == (&"counter" if last == 85 else &"cut1"), "counter deadline %d" % last)
		check(game.counter_end == -1 and game._hits == 1, "one opportunity consumed")
	await fresh(&"crush")
	until(31)
	tick(&"guard")
	until(55)
	check(game.duel.previous == &"parry" and game.world.node_for(E) == &"stagger", "late heavy parry")
	await fresh()
	until(6)
	tick(&"attack")
	until(19)
	check(game.duel.previous == &"interrupted" and game.duel.cue.is_empty(), "cancel active warning")
	until(32)
	check(game.world.values.health(P) == 100, "cancelled attack cannot settle")


func planted_stagger() -> void:
	for role: CDCharacterConfig in [Match.BLADE, Match.MAGE]:
		var blade := role==Match.BLADE
		var guard := &"guard" if blade else &"ward"
		var label := String(role.graph.graph_id)
		game.loadout=role
		await fresh(&"flurry",true)
		until(15)
		tick(guard)
		until(20)
		check(game.is_parry(E) and game.world.values.health(E)==450, "deflection without damage "+label)
		var here := game.pos(E)
		var steps := 0
		var stationary := true
		for i in 100:
			tick()
			if game.world.node_for(E)==&"stagger":
				steps+=1
				stationary=stationary and game.pos(E).distance_to(here)<.01 and not game._airborne(E)
			elif steps>0:break
		check(steps==78 and stationary and game.world.node_for(E)==&"idle","78 grounded stagger frames "+label)
		check(exchanges()==[[&"flurry_left",&"parry",20]] and game.world.values.health(P)==100,
				"second flurry fist never settles "+label)
		game.golem_resists_parry=true
		game.reset(2)
		await physics_frame
		until(85)
		tick(guard)
		until(96)
		check(game.world.node_for(game.targets[0])==&"cut1" and game.world.values.health(P)==100 and
				game.counter_end<0 and (blade or game.mage.qte.is_empty()),"resistant training target keeps attacking "+label)
		game.golem_resists_parry=false
	game.loadout=Match.BLADE


# Regression poses from the first capture. The windup is already committed
# when the bodies are placed so the test is independent of the AI's route.
func pier_contacts() -> void:
	await fresh()
	game.space.teleport(P, Vector3(4.53,1.78,1.02), Vector3.FORWARD)
	game.space.teleport(E, Vector3(5.04,1.78,-.20), Vector3.BACK)
	await physics_frame
	check(game._opposing(P,E) and game._opposing(E,P), "air3 over pier, step 551")
	for foot in [Vector3(4.76,.008,-2.20), Vector3(5.58,.008,.83)]:
		await fresh()
		until(3)
		var top := Vector3(5.07,.648,-.34)
		var direction := Match.flat(top-foot).normalized()
		game.space.teleport(P, foot, direction)
		game.space.teleport(E, top, -direction)
		await physics_frame
		check(game._opposing(P,E) and game._opposing(E,P), "pier edge, both directions")
		until(15)
		tick(&"guard")
		until(36)
		check(game.counter_end == 85, "pier parry")
		tick(&"attack")
		until(55)
		check(game.world.values.health(E) == 422 and game._hits == 1, "pier counter deals 28 once")


	for x in [-5.2,5.2]:
		await fresh()
		game.space.teleport(E, Vector3(x,.648,-1), Vector3.LEFT)
		game.space.teleport(P, Vector3(x,.008,.7), Vector3.FORWARD)
		await physics_frame
		until(110)
		check(game.pos(E).y < .05 and not game.duel.decision.is_empty(), "step off and re-engage")


func movement() -> void:
	await fresh(&"crush")
	until(31)
	check(not game.duel.dodge_ready(game.config), "heavy direction lock precedes full dodge coverage")
	var locked := game.duel.heading
	tick(&"dodge", Vector3.BACK)
	until(50)
	check(game.duel.heading.is_equal_approx(locked) and game.pos(P).z > 2.0, "dodge after direction lock")
	until(57)
	check(game.duel.previous == &"miss" and game.world.values.health(P) == 100, "evaded heavy")
	tick(&"rise")
	until(76)
	tick(&"storm")
	until(90)
	check(game.action == &"chase" and game._hits >= 1, "launcher in heavy recovery")
	await fresh(&"crush")
	until(41)
	check(not game.duel.dodge_ready(game.config), "one step early leaves last heavy frame exposed")
	tick()
	check(game.duel.dodge_ready(game.config), "all heavy frames covered")
	tick(&"dodge",Vector3.BACK)
	until(57)
	check(game.duel.previous == &"miss" and game.world.values.health(P) == 100, "safe dodge on prompt")
	await fresh()
	game.space.teleport(P, Vector3(6, .01, -1), Vector3.LEFT)
	game.space.teleport(E, Vector3(4.4, .01, -1), Vector3.RIGHT)
	await physics_frame
	check(not game._opposing(E,P) and not game._opposing(P,E), "low pier blocks both directions")
	tick(&"rise")
	until(24)
	check(game._hits == 0 and not game.can_follow and game.duel.decision.is_empty(), "no hit through pier")
	until(195)
	check(not game.duel.decision.is_empty(), "walk around a pier")
	for x in [-5.2,5.2]:
		for side in [-1.0,1.0]:
			await fresh()
			game.space.teleport(P, Vector3(x,.01,-1.0+1.4*side), Vector3.LEFT)
			game.space.teleport(E, Vector3(x,.01,-1.0-1.4*side), Vector3.RIGHT)
			await physics_frame
			until(200)
			check(not game.duel.decision.is_empty(), "bidirectional detour at %s / %s" % [x,side])
	await fresh()
	until(20)
	game.space.teleport(P, Vector3(6, .01, -1), Vector3.LEFT)
	game.space.teleport(E, Vector3(4.4, .01, -1), Vector3.RIGHT)
	await physics_frame
	until(32)
	check(game.duel.previous == &"miss" and game.world.values.health(P) == 100, "obstruction during attack")
	for follow in [&"attack", &"rise", &""]:
		await fresh()
		game.space.teleport(P, Vector3(-1.5, .01, -1), Vector3.RIGHT)
		game.space.teleport(E, Vector3(-.2, .01, -1), Vector3.LEFT)
		await physics_frame
		until(12)
		tick(&"guard")
		until(32)
		tick(&"attack")
		var origin := game.pos(E)
		var hits := []
		var grounded := true
		var planted := true
		for i in 115:
			var command := &""
			if game.action==&"counter" and game.frame==26:command=follow
			elif game.action==&"rise" and game.frame==15:command=&"storm"
			elif game.action in [&"cut1",&"cut2"] and game.frame==11:
				command=&"attack"
			tick(command)
			if game.action==&"counter" or (follow.is_empty() and game.world.world_step<=90):
				grounded=grounded and not game.can_follow and not game._airborne(E)
				planted=planted and game.pos(E).distance_to(origin)<.01 and game.world.node_for(E)==&"stagger"
			for event in game.report.events:
				if event.kind=="hit" and event.actor==E:
					hits.append(game.action)
					if game.action==&"counter":
						check(game.pos(P).distance_to(game.pos(E))>=1.6,"a planted counter leaves blade room")
			if hits.size()>=4 or &"chase" in hits or (follow.is_empty() and game.world.world_step>=90):break
		check(planted and grounded and game.push.velocity.is_empty(),"planted counter preserves stagger without a free chase")
		if follow.is_empty():
			check(hits==[&"counter"] and game.world.values.health(E)==422 and game.world.values.stamina(P)==1, "no phantom score")
		elif follow==&"attack":
			check(hits==[&"counter",&"cut1",&"cut2",&"cut3"], "ground follow %s" % [hits])
		else:
			check(hits==[&"counter",&"rise",&"chase"], "explicit launch required %s" % [hits])


func exchanges() -> Array:
	var trace := game.world.trace_report()
	game.duel.append_trace(trace,game.elite_config.graph.resource_path)
	var rows := []
	for entry in trace.records:
		if entry.phase == "exchange":
			rows.append([entry.segment,entry.reason,entry.world_step])
			check(entry.segment == entry.track, "Trace selects the striking segment")
	return rows


func arsenal() -> void:
	for opening in [&"sweep",&"leap",&"flurry"]:
		await fresh(opening,true)
		until(63)
		var hp: int = {&"sweep":86,&"leap":80,&"flurry":78}[opening]
		check(game.world.values.health(P) == hp, "damage exactly once per segment " + opening)
		if opening == &"flurry":
			check(exchanges() == [[&"flurry_left",&"hit",20],[&"flurry_right",&"hit",53]],"two hits include hit stop")
		await fresh(opening,true)
		var first := game.elite_config.graph.node_for(opening).definition
		until(Match.Duel.strike(first).start_frame - 10)
		tick(&"guard")
		until(66)
		check(game.duel.previous == &"parry" and game.world.node_for(E) == &"stagger", "parry " + opening)
		check(game.world.values.health(P) == 100 and exchanges().size() == 1, "no delayed hit after parry " + opening)
		await fresh(opening)
		game.guard_held = true
		tick(&"guard")
		until(63)
		check(game.duel.previous == &"block" and game.counter_end == -1 and game.world.values.health(P)==100, "hold against " + opening)

	await fresh(&"flurry",true)
	game.guard_held = true
	tick(&"guard")
	until(20)
	game.guard_held = false
	until(42)
	tick(&"guard")
	until(60)
	check(exchanges() == [[&"flurry_left",&"block",20],[&"flurry_right",&"parry",53]], "re-guard the second punch")
	check(game.world.node_for(E) == &"stagger" and game.counter_end == 113, "second punch has its own reversal")
	await fresh(&"flurry",true)
	until(44)
	tick(&"guard")
	until(60)
	check(game.world.values.health(P) == 92 and game.duel.previous == &"parry", "can recover and parry after first hit")
	await fresh(&"flurry",true)
	game.guard_held = true
	tick(&"guard")
	until(20)
	game.guard_held = false
	until(30)
	tick(&"attack")
	until(49)
	check(game.world.values.health(P) == 100 and game.world.values.health(E) == 439, "interrupt between punches after block")
	check(game.duel.previous == &"interrupted", "interrupt the second punch")

	# At the same radius, a lateral target is swept while the rear is safe.
	for direction: Vector3 in [Vector3.BACK,Vector3.FORWARD,Vector3.RIGHT]:
		await fresh(&"sweep")
		until(24)
		var fixed := game.duel.heading
		game.space.teleport(P,game.pos(E)+direction*2.35,-direction)
		await physics_frame
		until(50)
		check(game.duel.heading.is_equal_approx(fixed), "sweep keeps the locked heading")
		check(game.world.values.health(P) == (100 if direction == Vector3.RIGHT else 86),"sweep sector " + str(direction))

	await fresh(&"leap")
	until(25)
	var destination := game.duel.landing
	tick(&"dodge",Vector3.BACK)
	until(38)
	check(game.pos(E).y > 1.85 and not game.can_follow and game.lift_target.is_empty(), "a jump cannot grant a free pursuit")
	check(game.duel.landing.is_equal_approx(destination), "fixed touchdown despite movement")
	until(52)
	check(Match.flat(game.pos(E)).distance_to(destination) < .02 and game.pos(E).y < .02, "land before active")
	until(61)
	check(game.world.values.health(P)==100 and game.duel.previous == &"miss", "leave the landing zone")
	await fresh(&"")
	game.duel.last_move = &"ram"
	game.space.teleport(E, Vector3(5.2,.008,1.7), Vector3.FORWARD)
	game.space.teleport(P, Vector3(5.2,.008,-3.7), Vector3.BACK)
	await physics_frame
	tick()
	check(game.duel.cue.is_empty(), "never initiate a leap across a pier")
	await fresh(&"leap")
	until(10)
	game.space.teleport(P,Vector3(3.2,.008,3.8),Vector3.FORWARD)
	await physics_frame
	until(23)
	check(game.duel.landing.z > 3., "adjust landing while the golem can turn")
	await fresh(&"leap")
	until(32)
	tick(&"rise")
	until(62)
	check(game.world.values.health(P)==100 and game.duel.previous == &"interrupted", "cancel landing damage in flight")


func pressure(move: StringName) -> void:
	await fresh(&"")
	var inputs := []
	var contacts := []
	var enemy_hits := 0
	for step in 1800:
		var intent := move
		if move == &"air_loop":
			intent = &"storm" if game.can_follow else (&"attack" if game.action in game.AIR else &"rise")
		if step % 5 == 0:
			inputs.append([step+1, intent])
			game.queue(intent)
		tick()
		for event in game.report.events:
			if event.kind == "hit":
				contacts.append([step+1,event.actor,game.action,game.world.values.health(P),game.world.values.health(E)])
				if event.actor == P:enemy_hits += 1
		if not game.duel.result.is_empty():break
	print("PRESSURE ",move," step=",game.world.world_step," enemy_hits=",enemy_hits," result=",game.duel.result)
	check(enemy_hits > 0, "can answer " + move)
	check(game.duel.result == &"loss", "no win by repeated pattern " + move)
	if not output.is_empty():
		var file := FileAccess.open(output.path_join("pressure_%s.json" % move),FileAccess.WRITE)
		file.store_string(JSON.stringify({"inputs":inputs,"contacts":contacts,"result":game.duel.result}))


func endurance(period: int, record: bool) -> Array:
	await fresh(&"", record)
	var actions := []
	var contacts := []
	for step in range(1, 1601):
		var command := &""
		if period == -1 and step == 1:
			command = &"guard"
			game.guard_held = true
		elif period > 0 and step % period == 0:command = &"attack"
		tick(command)
		for event in game.report.events:
			if event.kind == "frame" and event.frame == 0 and event.actor == E:
				if event.id in Match.Duel.LOCK_LEAD:actions.append([step, event.id])
			if event.kind in ["hit","block"]:
				contacts.append([step,event.actor,event.kind,event.damage,game.world.values.health(P),game.world.values.health(E)])
		if not game.duel.result.is_empty():break
	print("DUEL period=",period," result=",game.duel.result," step=",game.world.world_step,
			" hp=",game.world.values.health(P),"/",game.world.values.health(E)," contacts=",contacts.size())
	if period == -1:
		check(game.duel.result.is_empty() and game.counter_end < 0 and game.world.values.health(P) == 100
				and game.world.values.health(E) == 450 and actions.size() >= 4
				and actions[0][1] == &"ram" and actions[1][1] == &"crush", "hold guard never rearms")
	else:
		check(game.duel.result == &"loss" and game.world.values.health(E) > 0, "unprotected attack pattern %d" % period)
		if period == 0:
			check(actions.size() >= 3 and actions[0][1] == &"ram" and actions[1][1] == &"ram" and actions[2][1] == &"crush", "two hits lead to heavy")
		var end_step := game.world.world_step
		tick()
		check(game.world.world_step == end_step, "terminal state is stable")
	if record and not output.is_empty():
		var file := FileAccess.open(output.path_join("pattern_%d.json" % period), FileAccess.WRITE)
		file.store_string(JSON.stringify({"attack_period":period, "actions":actions, "contacts":contacts, "result":game.duel.result}))
	return [actions,contacts]


func simultaneous() -> void:
	await fresh()
	game.world.values.commit(P,0,-88)
	game.world.values.commit(E,0,-439)
	until(15)
	tick(&"attack")
	until(25)
	check(game.duel.result == &"draw" and game.world.values.health(P) == 0 and game.world.values.health(E) == 0,
			"simultaneous lethal hits")
	tick()
	check(game.world.world_step == 25, "draw is final")


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--evidence-dir="):
			output = arg.trim_prefix("--evidence-dir=")
			DirAccess.make_dir_recursive_absolute(output)
	root.add_child(game)
	await timing()
	await planted_stagger()
	await pier_contacts()
	await movement()
	await arsenal()
	await simultaneous()
	for move in [&"rise", &"dash", &"air_loop"]:
		await pressure(move)
	for period in [0, -1, 5, 12]:
		var recorded := await endurance(period, true)
		var plain := await endurance(period, false)
		check(recorded == plain, "same actions and contacts without trace")
	print("DUEL checks=",checks," failures=",failures)
	quit(1 if failures else 0)

extends "res://tests/phase9/play_check.gd"
## Both pilots send ordinary keyboard and mouse events through flow_trial.
## Replay Iris with the current planted-riposte route via physical input events.
## Capture one route with -- --movie --case=iris|assassin|greedy --evidence-dir=...
const SHADOW_INPUTS := {
	# Substitute against the ram. Commit to three passes, then land at zero.
	69:["substitute"], 91:["attack"], 108:["launch"], 136:["launch"], 186:["attack"],
	# Two hits into a slip. Re-enter for a full knife chain during the windup.
	239:["attack"], 251:["attack"], 262:["D","slip"], 266:["-D"],
	281:["attack"], 294:["attack"], 308:["attack"],
	# Cross after facing locks. Sweep the legs, wake with a knife, exit the fan.
	330:["A","S","slip"], 335:["-A","-S"], 347:["stealth"], 367:["stealth"],
	408:["attack"], 420:["attack"], 433:["attack"], 455:["slip"],
	478:["A"], 504:["W"], 508:["-A"], 523:["-W"],
	# Break the flurry, insert a knife, exit on the return pass.
	558:["substitute"], 578:["attack"], 593:["attack"], 605:["launch"], 633:["launch"], 660:["attack"],
	# Make distance to draw the leap, slip through, return from the rear.
	712:["attack"], 723:["slip"], 745:["D"], 767:["-D"],
	809:["A","slip"], 813:["-A"], 826:["stealth"], 840:["attack"],
	855:["attack"], 867:["launch"], 895:["launch"], 946:["attack"],
}
const BUTTONS := {"substitute":KEY_2,"stealth":KEY_1,"launch":KEY_F,"slip":KEY_SHIFT}
var routes := ["iris","assassin","greedy"]
var history := []
var slams := []
var attacks := []
var hits := []
var retreat := 0
var covered := false

func _command(action: String) -> void:
	if action == "attack":
		command(action)
		return
	inputs.append([clock,action])
	if BUTTONS.has(action):
		key(BUTTONS[action])
		key(BUTTONS[action],false)
	else:
		key(OS.find_keycode_from_string(action.right(1)),not action.begins_with("-"))

func _snapshot() -> void:
	var g := trial.game
	var hp := g.world.values.health(P)
	var enemy := g.world.values.health(E)
	var gauge := g.world.values.stamina(P)
	var state := [hp,enemy,gauge]
	if history.is_empty() or history.back().slice(1) != state:
		history.append([clock,hp,enemy,gauge])
	for e: Dictionary in g.report.events:
		if e.actor == E and e.kind == "enter" and e.id in Stage.Match.Duel.LOCK_LEAD:
			attacks.append([clock,e.id])
		if e.kind not in ["hit","block"]:continue
		contacts.append([clock,e.actor,e.kind,e.id,e.damage,hp,enemy])
		if e.actor == E:
			if e.id==&"counter_14" and g.duel.opening.is_empty():
				var gap := (g.pos(E)-g.pos(P)).dot(trial._screen_move(Vector3.RIGHT))
				check(absf(gap)>1.6,"riposte keeps space between both silhouettes on screen")
			hits.append(e.id)
			if e.id == &"slam":slams.append([clock,enemy,gauge])
	if g.is_assassin() and g.duel.opening.is_empty():
		if clock == 262:
			check(g.assassin.can_slip() and gauge == 2 and enemy == 314,"same two connected knives")
			check(trial.hud._assassin_hint(gauge,hp,1).contains("Shift"),"link prompt")
		if clock == 266 and g.action == &"dodge":
			covered = hp == 100 and g.duel.frame == g.duel.segment.start_frame
		if clock == 318:check(gauge == 7,"three fresh knives fund five points")
		if clock == 377:check(g.assassin.status(E) == &"paralyzed","whirl controls the elite")
		if clock == 413:check(not g.assassin.held(E) and g.assassin.protection(E)>0,"knife ends paralysis")
		if clock in [263,330,455,723] and g.world.node_for(P) == &"dodge":retreat += 1

func _validate(route_name: String) -> void:
	var g := trial.game
	var hp := g.world.values.health(P)
	var enemy := g.world.values.health(E)
	if route_name == "greedy":
		check(hp == 88 and enemy == 314,"third knife loses to the ram")
		check(not hits.has(&"knife3") and g.world.values.stamina(P)==2,"interrupted knife earns nothing")
		return
	check(g.duel.result == &"win" and enemy == 0,"defeated full elite")
	for move: StringName in Stage.Match.Duel.LOCK_LEAD:
		check(attacks.any(func(a):return a[1]==move),"faced "+move)
	if g.is_assassin():
		check(clock==970 and hp==100 and covered,"dodge on contact through full win")
		check(retreat==4,"all three knife slots offer confirmed exits")
		check(slams==[[210,330,0],[686,129,3],[970,0,1]],"full, early and lethal throw")
		check(hits.count(&"kick1")==3 and hits.count(&"kick2")==3 and hits.count(&"kick3")==2,"3 / 2 / 3")
		check(hits.count(&"whirl")==1 and hits.count(&"backstab")==3,"both control branches")
		check(contacts.any(func(e):return e[3]==&"flurry_left" and e[2]=="block"),"substituted first punch")
		check(not contacts.any(func(e):return e[3]==&"flurry_right"),"second punch interrupted")
	else:
		check(clock==1132 and hp==88 and contacts.size()==30,"planted Iris riposte")
		check(hits.has(&"counter_14") and g.action==&"air2","Iris riposte and air finisher")

func _iris_input(step: int) -> void:
	var route := Stage.DuelRoute
	var intent: StringName=route.IRIS.get(step,&"")
	var axis: Vector3=route.IRIS_MOVE.get(step,Vector3.ZERO)
	if step in route.IRIS_MOVE:
		if Input.is_key_pressed(KEY_A):command("release_left")
		if Input.is_key_pressed(KEY_D):command("release_right")
		if intent==&"dodge":
			command("roll_left" if axis==Vector3.LEFT else "roll_right")
			return
		if axis==Vector3.LEFT:command("left")
		if axis==Vector3.RIGHT:command("right")
	if not intent.is_empty():command("follow" if intent==&"storm" else String(intent))

func _play(route_name: String) -> void:
	var g := trial.game
	inputs.clear()
	contacts.clear()
	hits.clear()
	history.clear()
	attacks.clear()
	slams.clear()
	retreat = 0
	covered = false
	grounded_follow = false
	if g.duel:
		key(KEY_TAB)
		key(KEY_TAB,false)
	if (route_name!="iris") != g.is_assassin():
		key(KEY_J)
		key(KEY_J,false)
	key(KEY_B)
	key(KEY_B,false)
	trial.hud.visible = not movie
	if trial.hud.tips:
		key(KEY_F1)
		key(KEY_F1,false)
	await physics_frame
	check(g.duel.opening.is_empty() and g.world.values.health(P)==100 and g.world.values.health(E)==450,
			"ordinary B duel with full HP")
	var greedy := route_name=="greedy"
	for i in range(1,301 if greedy else 1501):
		clock = i
		if movie:await physics_frame
		if g.is_assassin():
			if greedy and i>=262:
				if i==262:_command("attack")
			else:
				for input: String in SHADOW_INPUTS.get(i,[]):_command(input)
		else:
			_iris_input(i)
		tick()
		_snapshot()
		if not g.duel.result.is_empty():break
	if route_name=="iris":check(inputs.size()==49,"all Iris keyboard and mouse events")
	_validate(route_name)
	print("DUEL ",route_name," step=",clock," contacts=",contacts.size()," HP=",history.back()," actions=",attacks)
	if not output.is_empty():
		var log := FileAccess.open(output.path_join(route_name+".json"),FileAccess.WRITE)
		log.store_string(JSON.stringify({"role":route_name,"step":clock,"result":g.duel.result,"inputs":inputs,
				"values":history,"contacts":contacts,"attacks":attacks,"slams":slams},"\t")+"\n")
		log.close()
	if greedy:return
	var anchor := g.pos(E)
	var foe: Stage.View = trial._views[E]
	for i in 108:
		if movie:await physics_frame
		tick()
		if g.is_assassin() and i in [0,3,21,34]:
			check(foe.position.is_equal_approx(anchor),"no bounce after lethal throw")
			var chest := foe.target._chest
			if i<4:check(chest.basis.y.y<-.99,"inverted during stop")
			else:check(chest.position.y<.5 and absf(chest.basis.y.y)<.05,"stays on deck")
		if i==46:check(trial._views[P]._old_action==&"victory","victory pose")
	check(g.world.world_step==clock and not foe.visible,"end pose does not advance fight")

func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg=="--movie":movie = true
		if arg.begins_with("--case="):routes = [arg.trim_prefix("--case=")]
		if arg.begins_with("--evidence-dir="):
			output = arg.trim_prefix("--evidence-dir=")
			DirAccess.make_dir_recursive_absolute(output)
	trial = Entry.instantiate()
	root.add_child(trial)
	trial.set_physics_process(false)
	await physics_frame
	for route_name: String in routes:await _play(route_name)
	trial.sounds.reset()
	print("DUELS checks=",checks," failures=",failures)
	quit(1 if failures else 0)

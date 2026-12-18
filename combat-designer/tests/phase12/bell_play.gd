extends "res://tests/phase9/play_check.gd"
## Drive the shipping scene, collect actual committed exchanges, and optionally
## record the same three P replays with Godot MovieWriter.
const A := &"fist_1"
const C := &"bell_1"
const Pilot = Stage.BellRoute
const FINISH := 90
const EXPECTED := {"iris":A,"assassin":C,"mage":A}


func _tap(code: Key) -> void:
	key(code)
	key(code,false)


func _show(role: String) -> void:
	var g := trial.game
	if g.encounter:_tap(KEY_TAB)
	if g.mage or g.assassin:_tap(KEY_J)
	if role == "assassin":_tap(KEY_J)
	if role == "mage":_tap(KEY_K)
	_tap(KEY_7)
	_tap(KEY_P)
	await physics_frame
	var start := Engine.get_physics_frames()
	print("START ",role," ",start)
	check(g.config.graph.graph_id == StringName(role) and trial.route is Pilot and trial.hud.watch,"P starts selected class")
	check(g.encounter != null and g.world.world_step == 0 and g.world.values.health(P) == 100
			and g.world.values.health(A) == 120 and g.world.values.health(C) == 90,"fresh mixed encounter")
	var data := {"role":role,"steps":0,"inputs":[],"contacts":[],"warnings":[],"impacts":[],"kills":[]}
	var taps := Pilot.MAGE if g.mage else (Pilot.SHADOW if g.assassin else Pilot.IRIS)
	var axes := Vector3.ZERO
	var keys := []
	var attacks := []
	var statuses := []
	for i in range(1,661):
		if movie:await physics_frame
		tick()
		if movie and not DisplayServer.window_can_draw():RenderingServer.force_draw(false,1./60.)
		var next: Vector3 = trial.route.direction if trial.route is Pilot else Vector3.ZERO
		if taps.has(i) or next != axes:
			axes = next
			data.inputs.append([i,taps.get(i,""),axes.x,axes.z])
		for cue: Dictionary in g.encounter.cues.values():
			if cue.frame in [0,cue.lock,cue.release,cue.first]:
				data.warnings.append([i,cue.move,cue.frame,cue.point])
		for bump: Dictionary in g.push.impacts:
			data.impacts.append([i,bump.kind,bump.target])
		if g.mage and g.mage.victim(C).ice_until > i:statuses.append("ice")
		if g.assassin and g.assassin.status(A) == &"paralyzed":statuses.append("paralyzed")
		for e: Dictionary in g.report.events:
			if e.kind not in ["hit","block"]:continue
			var row := [i,e.source,e.actor,e.id,e.kind,e.damage,g.world.values.health(e.actor)]
			data.contacts.append(row)
			keys.append(e.id)
			if e.actor == P and e.kind == "block":attacks.append(e.source)
			if e.actor != P and g.world.values.health(e.actor) == 0 and not e.actor in data.kills:data.kills.append(e.actor)
			print("CONTACT ",role," ",row)
		if not g.outcome().is_empty():break
	data.steps = g.world.world_step
	data.health = g.world.values.health(P)
	data.result = g.outcome()
	print("END ",role," ",data.steps," ",data.health," ",data.kills," ",data.impacts)
	check(data.result == &"win" and data.health > 0 and data.kills.size() == 2 and not trial.route,"clear both before victory")
	check(data.kills.size() == 2 and data.kills[0] == EXPECTED[role],"distinct first kill")
	check(A in attacks and C not in attacks,"only the fist can be countered")
	if g.mage:
		check(&"bolt_fire" in keys and data.impacts.any(func(row):return row[1] == &"body" and row[2] == C),"fire transfer to ringer")
		check("ice" in statuses and &"riposte" in keys and &"meteor" in keys,"water freeze, ward and aerial finish")
	elif g.assassin:
		check("paralyzed" in statuses and &"whirl" in keys and &"kick3" in keys and &"slam" in keys,"control and lotus")
	else:
		check(keys.count(&"rise_12") == 2 and keys.count(&"pull_16") == 2 and &"counter_14" in keys,"parry and double launch")
	for i in FINISH:
		if movie:await physics_frame
		tick()
		if movie and not DisplayServer.window_can_draw():RenderingServer.force_draw(false,1./60.)
	check(g.world.world_step == data.steps and trial.hud.finish_age == FINISH,"settlement freezes simulation")
	if not output.is_empty():
		var file := FileAccess.open(output.path_join(role+".json"),FileAccess.WRITE)
		file.store_string(JSON.stringify(data,"\t")+"\n")


func _handoff() -> void:
	var g := trial.game
	_tap(KEY_TAB)
	if g.mage or g.assassin:_tap(KEY_J)
	_tap(KEY_H)
	g.golem_resists_parry = true
	_tap(KEY_7)
	_tap(KEY_P)
	await physics_frame
	tick(62)
	check(g.world.values.health(A) == 92 and g.world.node_for(A) == &"stagger","practice flags cannot leak into live parry")
	_tap(KEY_2)
	check(not trial.route and not trial.hud.watch and g.world.world_step == 62,"take over without reset")
	# Take over Iris at the counter, pull early, and use the ground burst
	# instead of the pilot's aerial route. This kills the ringer first.
	var first := &""
	for i in range(63,300):
		if i in [98,115,136]:
			button(true,true)
			button(true,false)
		if i in [161,199]:_tap(KEY_3)
		tick()
		if first.is_empty() and g.alive() == 1:first = C if not g._live(C) else A
		if not g.outcome().is_empty():break
	check(first == C,"player changes Iris first kill")
	check(g.outcome() == &"win","manual branch clears")
	print("HANDOFF iris 62 first=",first," end=",g.world.world_step," result=",g.outcome())
	_tap(KEY_R)
	await physics_frame
	check(g.alive() == 2 and g.encounter.cues.is_empty() and g.world.skills.live.is_empty() and not trial.route,"R resets combat and cues")
	_tap(KEY_H)
	check(g.training.infinite_golem_health,"H ignored in encounter")
	_tap(KEY_TAB)
	check(g.drill == 0 and g.training.infinite_golem_health and not g.encounter,"Tab restores practice state")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	movie = args.has("--movie")
	var roles := ["iris","assassin","mage"]
	for arg in args:
		if arg.begins_with("--only="):roles = [arg.trim_prefix("--only=")]
		if arg.begins_with("--evidence-dir="):
			output = arg.trim_prefix("--evidence-dir=")
			DirAccess.make_dir_recursive_absolute(output)
	trial = Entry.instantiate()
	root.add_child(trial)
	trial.set_physics_process(false)
	await physics_frame
	await physics_frame
	for role: String in roles:await _show(role)
	if not movie:await _handoff()
	trial.sounds.reset()
	trial.free()
	print("BELL_PLAY checks=",checks," failures=",failures)
	quit(1 if failures else 0)

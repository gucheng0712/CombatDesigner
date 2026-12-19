extends "res://tests/phase12/final_play.gd"
## A paired layout comparison, not a target time or damage quota. Only move
## the opening enemy slots at W0. No stat, input or AI overrides after P.
const LAYOUTS := [&"default", &"wide", &"mirror", &"wide_mirror"]
const ROLES := [&"iris", &"assassin", &"mage"]


func _place(layout: StringName) -> Dictionary:
	var g := trial.game
	var positions := {}
	var occupied := [g.pos(P)]
	for id: StringName in g.targets:
		var point: Vector3 = g.encounter.positions[id]
		if id == B and layout in [&"wide",&"wide_mirror"]:point = Vector3(3.8,0,-3.2)
		if layout in [&"mirror",&"wide_mirror"]:point.z = -point.z
		if point != g.encounter.positions[id]:
			g.encounter.positions[id] = point
			g.space.teleport(id,point + Vector3.UP * .008,g.pos(P)-point)
		var body: CharacterBody3D = g.space.bodies[id]
		var free := maxf(absf(point.x),absf(point.z)) < g.LIMIT and not body.test_move(
				body.global_transform,Vector3.ZERO,null,.001,true)
		for other: Vector3 in occupied:
			if g.flat(other-point).length() < .6:free = false
		check(free and g.flat(g.pos(id)).is_equal_approx(point),"legal spawn for %s/%s" % [layout,id])
		occupied.append(point)
		positions[id] = [point.x,point.z]
	return positions


func _sample(layout: StringName, role: StringName) -> Dictionary:
	var g := trial.game
	if g.encounter:_tap(KEY_TAB)
	if g.mage or g.assassin:_tap(KEY_J)
	if role == &"assassin":_tap(KEY_J)
	elif role == &"mage":_tap(KEY_K)
	_tap(KEY_8)
	_tap(KEY_P)
	await physics_frame
	var label := "%s/%s" % [layout,role]
	check(g.drill == g.SQUAD and g.config.graph.graph_id == role and trial.route is Pilot
			and trial.hud.watch and not g.training.practice,"live P route " + label)
	var hp := g.world.values
	check(g.world.world_step == 0 and hp.health(P) == 100 and hp.health(F) == 120
			and hp.health(B) == 90 and hp.health(C) == 300,"full starting health " + label)
	var positions := _place(layout)
	var multi := []
	var transfers := []
	var kills := []
	var hits := []
	var triples := 0
	for step in range(1,4501):
		tick()
		for impact: Dictionary in g.push.impacts:
			if impact.kind == &"body":transfers.append([step,impact.target])
		# Same execution, same segment and same world step. Collateral
		# wall impacts and unrelated contacts must not inflate the count.
		var strikes := {}
		for event: Dictionary in g.report.events:
			if event.kind != "hit":continue
			if event.actor == P:
				hits.append([step,event.id,event.damage,g.action])
			elif event.source == P:
				var key := "%s/%s" % [event.source_execution,event.id]
				if not strikes.has(key):strikes[key] = {}
				strikes[key][event.actor] = true
		for key: String in strikes:
			var count: int = strikes[key].size()
			if count >= 2:multi.append([step,key,count])
			if count == 3:triples += 1
		for id: StringName in g.targets:
			if hp.health(id) <= 0 and id not in kills:kills.append(id)
		if g.outcome():break
	var result := g.outcome()
	check(result in [&"win",&"loss",&"draw"] and not trial.route,
			"settles within the original 4500 step P route " + label)
	check((result == &"win" and kills.size() == 3 and hp.health(P) > 0)
			or (result == &"loss" and kills.size() < 3 and hp.health(P) == 0)
			or (result == &"draw" and kills.size() == 3 and hp.health(P) == 0),"valid settlement " + label)
	var steps := g.world.world_step
	print("BALANCE ",label," ",result," W",steps," HP=",hp.health(P),
			" hits=",hits.size()," multi=",multi.size()," triples=",triples,
			" transfers=",transfers.size()," kills=",kills)
	return {"layout":layout,"role":role,"positions_xz":positions,"result":result,"steps":steps,
			"seconds":snappedf(steps/60.,.01),"body_transfers":transfers,
			"health":hp.health(P),"lost_hp":100-hp.health(P),"hits_taken":hits,"kills":kills,
			"multi":multi,"multi_count":multi.size(),"triple_count":triples}


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--evidence-dir="):output = arg.trim_prefix("--evidence-dir=")
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1920,1080)
		root.content_scale_size = root.size
	trial = Entry.instantiate()
	root.add_child(trial)
	trial.set_physics_process(false)
	await physics_frame
	await physics_frame
	var samples := []
	for layout: StringName in LAYOUTS:
		var formation := {}
		for role: StringName in ROLES:
			var row := await _sample(layout,role)
			if formation.is_empty():formation = row.positions_xz
			else:check(formation == row.positions_xz,"identical opponents for each role")
			samples.append(row)
	_tap(KEY_TAB)
	_tap(KEY_J)
	check(not trial.game.encounter and not trial.hud.watch and trial.game.config.graph.graph_id == &"iris",
			"return to the original practice state")
	if not output.is_empty():
		DirAccess.make_dir_recursive_absolute(output)
		var file := FileAccess.open(output.path_join("balance.json"),FileAccess.WRITE)
		check(file != null,"write layout results")
		if file:file.store_string(JSON.stringify(samples,"\t")+"\n")
	trial.sounds.reset()
	trial.free()
	print("P12 BALANCE checks=",checks," failures=",failures)
	quit(1 if failures else 0)

extends SceneTree
## Exercise the shipping scene with mouse and keyboard events. With --movie
## render a single uninterrupted duel. The game never imports this driver.
const Entry = preload("res://samples/freestyle/flow_trial.tscn")
const Stage = preload("res://samples/freestyle/flow_trial.gd")
const E := &"elite"
const P := &"player"
var trial: Stage
var failures := 0
var checks := 0
var inputs := []
var contacts := []
var finished := {}
var output := ""
var movie := false
var clock := 0
var grounded_follow := false
var replay := {}
var label := "victory"
var silent := false
var pier_replay := false


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, message: String) -> void:
	checks += 1
	if ok:return
	failures += 1
	printerr("FAIL ",message," step=",trial.game.world.world_step)


func key(code: Key, down := true) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func button(left: bool, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT if left else MOUSE_BUTTON_RIGHT
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func tick(n := 1) -> void:
	for i in n:trial._physics_process(1./60.)


func modes() -> void:
	var game := trial.game
	check(game.drill == 0 and game.config == game.BLADE, "default single target")
	for code: Key in [KEY_4,KEY_5,KEY_6]:
		var expected: StringName = {KEY_4:&"sweep",KEY_5:&"leap",KEY_6:&"flurry"}[code]
		key(code)
		await physics_frame
		tick(8)
		check(game.duel and game.duel.cue == expected, "practice opener " + expected)
		check(trial._fan.visible == (code == KEY_4) and trial._danger.visible != trial._fan.visible, "only intended warning visible")
		if code == KEY_5:
			tick(18)
			var mark := trial._danger.position
			tick(13)
			check(trial._danger.position.is_equal_approx(mark) and not game.can_follow, "landing stays fixed without pursuit")
		key(KEY_R)
		await physics_frame
		tick()
		check(game.duel.cue == expected, "repeat practice opener")
		key(KEY_TAB)
		check(game.practice_opening.is_empty() and not trial._danger.visible and not trial._fan.visible, "exit clears opener and decals")
	key(KEY_H)
	key(KEY_B)
	await physics_frame
	check(game.duel != null and game.alive() == 1 and game.config == game.BLADE and game.world.values.health(E) == 450, "B from unlimited")
	key(KEY_H)
	check(trial.hud.practice_notice > 0 and game.training.infinite_golem_health, "ignore training toggle")
	key(KEY_R)
	await physics_frame
	tick(60)
	check(game.duel.cue == &"ram", "first approach")
	check(trial._danger.visible and is_equal_approx(trial._danger.scale.x,1.47), "project ram contact radius")
	check(not game.duel.dodge_ready(game.config) and not trial.hud._duel_prompt().contains("Shift"), "guard opens before a safe dodge")
	tick(8)
	check(game.duel.dodge_ready(game.config) and trial.hud._duel_prompt().contains("Shift"), "dodge covers ram through last frame")
	key(KEY_F1)
	tick()
	check(trial._danger.visible and not trial.hud.tips, "danger survives F1")
	key(KEY_F1)
	key(KEY_R)
	check(game.world.world_step == 0 and game.duel.decision.is_empty(), "reset windup")
	await physics_frame
	tick(67)
	button(false,true)
	button(false,false)
	tick(14)
	check(game.counter_end > 0, "parry")
	key(KEY_R)
	check(game.counter_end < 0 and not game.guard_held and game.duel.previous == &"opening", "reset counter")
	await physics_frame
	tick(67)
	button(false,true)
	button(false,false)
	tick(14)
	button(true,true)
	button(true,false)
	var target := game.pos(E)
	tick(46)
	check(game.push.velocity.is_empty() and game.world.values.health(E)==422 and game.pos(E).distance_to(target)<.01
			and game.world.node_for(E)==&"stagger","finite-health counter preserves stagger in place")
	key(KEY_R)
	check(game.push.velocity.is_empty() and game.world.values.health(E) == 450 and game.combo == 0, "reset counter and damage")
	key(KEY_TAB)
	check(not game.duel and game.drill == 0 and game.training.infinite_golem_health, "Tab restores practice")
	key(KEY_B)
	key(KEY_B)
	check(not game.duel and game.drill == 0, "B exits")
	key(KEY_B)
	key(KEY_T)
	check(game.lineup and not game.duel and game.drill == 2, "T bypasses duel")
	key(KEY_B)
	key(KEY_P)
	check(game.duel and not game.lineup and trial.route is Stage.DuelRoute and trial.hud.watch,
			"P in a duel starts the full encounter")
	key(KEY_B)
	check(not game.duel and not trial.route and not trial.hud.watch, "exit duel demo before training")
	key(KEY_P)
	check(not game.duel and not game.lineup and trial.route != null and game.drill == 0, "training P demo")
	button(true,true)
	button(true,false)
	check(not trial.route and not trial.hud.watch, "manual takeover")
	key(KEY_H)
	key(KEY_B)
	key(KEY_Q)
	key(KEY_F1)
	check(not trial.hud.auto_aim and not trial.hud.tips, "Q and F1")
	key(KEY_F1)
	key(KEY_R)
	await physics_frame
	tick(600)
	check(game.duel.result == &"loss", "loss screen")
	check(trial._views[P]._flash == 0 and trial._views[P]._old_action == &"dead"
			and game.world.world_step == 485, "death pose clears impact without advancing the clock")
	key(KEY_R)
	check(game.duel.result.is_empty() and game.world.values.health(P) == 100, "restart from loss")
	game.space.teleport(E, Vector3(.24,.008,.82), Vector3.FORWARD)
	game.space.teleport(P, Vector3(0,.008,0), Vector3.BACK)
	await physics_frame
	var direction := trial._screen_move(Vector3.BACK)
	tick(14)
	check(trial._overlap > .8 and trial.camera.position.y > 12., "foreground golem raises camera")
	check(direction.is_equal_approx(trial._screen_move(Vector3.BACK)), "fixed movement axes across pitch")
	key(KEY_R)
	check(trial._overlap == 0. and not trial._danger.visible, "clear warning and occlusion on restart")
	key(KEY_TAB)


func command(action: String) -> void:
	inputs.append([clock,action])
	match action:
		"hold":button(false,true)
		"lower":button(false,false)
		"guard":
			button(false,true)
			button(false,false)
		"attack":
			button(true,true)
			button(true,false)
		"side":
			key(KEY_S)
			key(KEY_SHIFT)
			key(KEY_SHIFT,false)
		"release":key(KEY_S,false)
		"roll_left","roll_right":
			key(KEY_A if action=="roll_left" else KEY_D)
			key(KEY_SHIFT)
			key(KEY_SHIFT,false)
		"left":key(KEY_A)
		"right":key(KEY_D)
		"release_left":key(KEY_A,false)
		"release_right":key(KEY_D,false)
		_:
			var code: Key = {"rise":KEY_F, "follow":KEY_E,"jump":KEY_SPACE,"burst":KEY_3}[action]
			key(code)
			key(code, false)


func choose() -> void:
	var game := trial.game
	var duel := game.duel
	if game.guard_held and game.was_blocked:
		command("lower")
		return
	if not duel.cue.is_empty() and game.action == &"idle":
		if (duel.cue == &"sweep" and duel.frame in range(6,14)) or (duel.cue == &"flurry" and duel.frame == 0):
			command("hold")
			return
		if duel.cue == &"flurry" and duel.segment_from > 0 and duel.frame == duel.segment.start_frame - 9:
			command("guard")
			return
		if duel.cue == &"ram" and duel.frame == duel.segment.start_frame - 10:
			command("guard")
			return
		if duel.cue in [&"crush",&"leap"] and duel.dodge_ready(game.config):
			command("roll_left" if duel.cue==&"crush" else "roll_right")
			return
		if duel.cue in [&"crush",&"leap"] and duel.frame >= duel.segment.end_frame + 1 and duel.frame < duel.segment.end_frame + 14:
			command("rise")
			return
	if game.action==&"dodge" and game.frame==4:
		if Input.is_key_pressed(KEY_D):command("release_right")
		if Input.is_key_pressed(KEY_A) and duel.last_move==&"crush":command("release_left")
	if Input.is_key_pressed(KEY_A) and duel.last_move==&"flurry" and game.action==&"idle":
		command("release_left")
	if game.counter_end == game.world.world_step + 49:
		command("attack")
		return
	if game.report.actors[P].freeze > 0:return
	match game.action:
		&"counter":
			if game.frame==34 and not grounded_follow:
				grounded_follow=true
				command("attack")
			elif game.frame==30 and duel.last_move==&"flurry":
				command("roll_left")
		&"cut1", &"cut2":
			if game.frame == 11:command("attack")
		&"rise":
			if game.frame == 16:command("follow")
		&"chase", &"air1", &"air2":
			if game.frame == 11:command("attack")
		&"air3":
			if game.frame == 15:command("jump" if game.world.variable_value(P,&"air_steps_left",0) == 2 else "follow")
		&"step":
			if game.frame == 4:command("attack")
		&"plunge":
			if game.frame == 19:command("burst")
		&"burst":
			if game.frame == 37:command("burst")


func fight() -> void:
	key(KEY_B)
	if silent:key(KEY_F1)
	await physics_frame
	var game := trial.game
	game.world.trace_capacity = 8192
	for i in range(1, 2101):
		clock = i
		if movie:await physics_frame
		if replay.is_empty():
			choose()
		else:
			for action in replay.get(i, []):command(action)
		tick()
		for row in game.report.events:
			if row.kind in ["block","hit"]:
				contacts.append([i,row.actor,row.kind,game.action,row.damage,game.world.values.health(P),game.world.values.health(E)])
		if pier_replay and i == 645:break
		if not game.duel.result.is_empty():break
	var trace := game.world.trace_report()
	game.duel.append_trace(trace, game.elite_config.graph.resource_path)
	finished = {"inputs":inputs, "contacts":contacts, "step":clock,"result":game.duel.result,
			"revision_by_actor":trace.revision_by_actor,
			"exchanges":trace.records.filter(func(r):return r.phase in ["decision","exchange"])}
	print("PLAY ",game.duel.result," step=",clock," HP=",game.world.values.health(P),"/",game.world.values.health(E),
			" contacts=",contacts.size(), " inputs=",inputs.size())
	if not output.is_empty():
		var file := FileAccess.open(output.path_join(label + ".json"),FileAccess.WRITE)
		file.store_string(JSON.stringify(finished))
		file.close()
	if pier_replay:
		# Original movie inputs stop here. After the fourth strike the
		# opponent's next turn is different, so later keys are no longer valid.
		var section := contacts.filter(func(c):return c[0] >= 551)
		var sequence := section.map(func(c):return [c[3],c[4]])
		check(sequence == [[&"air3",16],[&"plunge",25],[&"burst",35],[&"final",85]], "pier route")
		check(game.world.values.health(E) == 107 and game.world.values.stamina(P) == 0, "pier finisher")
		if movie:
			# The short capture cuts away during the last sound's decay.
			trial.sounds.reset()
			for i in 24:await physics_frame
		return
	var reactions := []
	for row in finished.exchanges:
		if row.phase == "exchange" and row.source in [&"sweep",&"flurry",&"leap"]:
			reactions.append([row.segment,row.reason])
	check(reactions.has([&"sweep_strike",&"block"]), "AI punishes a sidestep with sweep")
	check(reactions.has([&"flurry_left",&"block"]) and reactions.has([&"flurry_right",&"parry"]), "block then parry the follow-up")
	check(reactions.has([&"leap_strike",&"miss"]), "evade the committed leap")
	check(game.duel.result == &"win","full victory")
	check(contacts.any(func(c):return c[3] == &"counter"), "counter connects")
	check(contacts.any(func(c):return c[3] == &"chase"), "air pursuit connects")
	check(contacts.any(func(c):return c[3] == &"rise"), "launcher connects")
	check(contacts.any(func(c):return c[3] == &"final"), "finisher connects")
	if game.duel.result == &"win":
		for i in 115:
			if movie:await physics_frame
			tick()
			if i == 46:check(trial._views[P]._old_action == &"victory", "salute after follow-through")
		check(game.world.world_step == clock and not trial._views[E].visible, "settled world, finished fall")
		check(trial._views[P]._old_action == &"idle" and not trial._danger.visible, "settle to idle without warning")


func _run() -> void:
	var reference := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--evidence-dir="):
			output = arg.trim_prefix("--evidence-dir=")
			DirAccess.make_dir_recursive_absolute(output)
		if arg == "--movie":movie = true
		if arg == "--no-tips":silent = true
		if arg.begins_with("--replay=") or arg.begins_with("--pier-replay="):
			pier_replay = arg.begins_with("--pier-replay=")
			label = "pier" if pier_replay else "replay"
			reference = JSON.parse_string(FileAccess.get_file_as_string(arg.split("=",true,1)[1]))
			for entry in reference.inputs:
				replay.get_or_add(int(entry[0]),[]).append(entry[1])
	trial = Entry.instantiate()
	root.add_child(trial)
	trial.set_physics_process(false)
	await physics_frame
	if not movie:await modes()
	await fight()
	if not reference.is_empty() and not pier_replay:
		check(JSON.stringify(JSON.parse_string(JSON.stringify(finished))) == JSON.stringify(reference),"fixed input replay")
	print("PLAY checks=",checks," failures=",failures)
	quit(1 if failures else 0)

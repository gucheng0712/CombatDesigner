extends "duel_check.gd"
## Run the four P demonstrations through the playable scene. MovieWriter
## captures the same steps and real-time audio without the training overlay.
const FLURRY_STEPS := 180
const FINISH_STEPS := 90


func tap(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	trial._input(event)
	event.pressed = false
	trial._input(event)


func present() -> void:
	tick()
	if movie and not DisplayServer.window_can_draw():
		RenderingServer.force_draw(false,1./60.)


func show_role(shadow: bool, flurry: bool) -> void:
	var g := trial.game
	if g.duel:tap(KEY_TAB)
	if g.is_assassin()!=shadow:tap(KEY_J)
	tap(KEY_6 if flurry else KEY_B)
	tap(KEY_P)
	await physics_frame
	var title := "assassin" if shadow else "iris"
	if flurry:title += "_flurry"
	var start := Engine.get_physics_frames()
	print("START ",title," ",start)
	check(trial.route and trial.hud.watch and g.is_assassin()==shadow,"P plays the chosen role")
	check(g.duel and g.duel.opening==(&"flurry" if flurry else &"") and g.world.world_step==0
			and g.world.values.health(E)==450 and g.world.values.health(P)==100,"fresh duel")
	contacts.clear()
	history.clear()
	attacks.clear()
	hits.clear()
	slams.clear()
	retreat = 0
	covered = false
	var actions := []
	for i in range(1,(FLURRY_STEPS if flurry else 1200)+1):
		clock = i
		if movie:await physics_frame
		present()
		_snapshot()
		if actions.is_empty() or actions.back()[1]!=g.action:actions.append([i,g.action])
		if not g.duel.result.is_empty():break
	if flurry:
		check(contacts[0].slice(0,4)==[20,P,"block",&"flurry_left"],"identical first contact")
		if shadow:
			check(hits==[&"backstab",&"launch",&"kick1",&"kick2",&"kick3",&"slam"],"substitute to lotus")
		else:
			check(contacts[1].slice(0,4)==[53,P,"block",&"flurry_right"] and hits[0]==&"counter_14",
					"deflect second punch and riposte")
	else:
		_validate(title)
		check(not trial.route and not trial.hud.watch,"settlement ends demo")
		for i in FINISH_STEPS:
			if movie:await physics_frame
			present()
			if i==46:check(trial._views[P]._old_action==&"victory","victory pose")
		check(g.world.world_step==clock and not trial._views[E].visible,"frozen clock, enemy removed")
	print("END ",title," ",clock," ",history.back()," contacts=",contacts.size())
	if not output.is_empty():
		var file := FileAccess.open(output.path_join(title+".json"),FileAccess.WRITE)
		file.store_string(JSON.stringify({"start":start,"step":clock,"values":history,"contacts":contacts,
				"attacks":attacks,"actions":actions,"slams":slams,"result":g.duel.result},"\t"))


func mouse(left: bool, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT if left else MOUSE_BUTTON_RIGHT
	event.pressed = down
	trial._input(event)


func handoff() -> void:
	var g := trial.game
	tap(KEY_TAB)
	if g.is_assassin():tap(KEY_J)
	tap(KEY_6)
	tap(KEY_P)
	await physics_frame
	tick(21)
	mouse(false,false)
	check(g.guard_held and trial.route,"stale release cannot cut the pilot's guard")
	tap(KEY_W)
	check(not g.guard_held and not trial.route and not trial.hud.watch,"movement cuts the guard")
	tick(38)
	check(g.world.values.health(P)<100,"the pilot does not parry after handoff")
	tap(KEY_P)
	await physics_frame
	mouse(false,true)
	tick(20)
	check(not trial.route and g.guard_held and g.was_blocked,"takeover keeps a new held press")
	mouse(false,false)
	tap(KEY_R)
	check(g.duel.opening==&"flurry" and not g.guard_held and not trial.route,"R keeps the opener only")
	tap(KEY_TAB)
	tap(KEY_J)
	tap(KEY_B)
	tap(KEY_P)
	await physics_frame
	tick(85)
	check(g.assassin.hidden,"substitute committed")
	tap(KEY_1)
	tick(20)
	check(not trial.route and g.assassin.status(E)==&"paralyzed","manual whirl replaces planned backstab")
	tap(KEY_P)
	await physics_frame
	tick(159)
	check(g.assassin.kicks==2,"automatic second pass")
	tap(KEY_J)
	check(g.is_assassin() and trial.route,"no switching in the air")
	mouse(true,true)
	mouse(true,false)
	tick(58)
	check(not trial.route and g.world.values.health(E)==344,"manual two-pass throw replaces third pass")
	tap(KEY_R)
	check(not trial.route and not trial.hud.watch and trial.hud._history.is_empty()
			and trial.fx._active.is_empty() and not trial.impact_camera._active and trial._deaths.is_empty()
			and not g.assassin.hidden and g.assassin.kicks==0 and g.world.values.health(E)==450,
			"restart clears air, impact, trace and HUD state")
	tap(KEY_B)
	tap(KEY_J)
	check(not g.is_assassin() and not g.duel and not g.assassin and g.practice_opening.is_empty()
			and not trial.route and not trial.hud.watch and trial._pressed.is_empty(),"clean return to Iris")
	tap(KEY_P)
	check(trial.route and not g.duel,"Iris training still uses the short route")


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg=="--movie":movie = true
		if arg.begins_with("--evidence-dir="):
			output = arg.trim_prefix("--evidence-dir=")
			DirAccess.make_dir_recursive_absolute(output)
	trial = Entry.instantiate()
	root.add_child(trial)
	trial.set_physics_process(false)
	trial.set_process_input(false)
	trial.hud.visible = not movie
	for flurry in [true,false]:
		for shadow in [false,true]:
			await show_role(shadow,flurry)
	if not movie:await handoff()
	trial.sounds.reset()
	trial.free()
	print("FINALE checks=",checks," failures=",failures)
	quit(1 if failures else 0)

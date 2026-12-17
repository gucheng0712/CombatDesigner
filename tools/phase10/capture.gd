extends SceneTree
## Record from the playable scene, one movie frame per physics step.
## --clip=full, 0, 1, 2, 3, passes, sweep, iris or stealth. The releases are real
## keyboard and mouse events. No edits to actor state, HP, or contact results.
const Trial = preload("res://samples/freestyle/flow_trial.gd")
const Scene = preload("res://samples/freestyle/flow_trial.tscn")
const Pilot = preload("res://samples/freestyle/assassin_route.gd")
var trial: Trial
var clip := "full"
var pilot := Pilot.new()
var frames := 0
var hits := []
var failed := false
var keys := []
var fixed_center := Vector3.ZERO

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--clip="):clip = arg.trim_prefix("--clip=")
	call_deferred("_run")

func _key(code: Key, down := true) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func _mouse(left: bool, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT if left else MOUSE_BUTTON_RIGHT
	e.pressed = down
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func _press(code: Key) -> void:
	_key(code)
	_key(code,false)

func _left() -> void:
	_mouse(true,true)
	_mouse(true,false)

func _iris() -> void:
	var g := trial.game
	if g.guard_held and g.was_blocked:_mouse(false,false)
	elif g.duel.frame==0 and not g.guard_held:_mouse(false,true)
	elif g.duel.frame==41:
		_mouse(false,true)
		_mouse(false,false)
	elif g.counter_end>g._step and not g.parried.is_empty():_left()

func _stealth() -> void:
	# Circle a stationary target using the ordinary screen-relative controls.
	var g := trial.game
	var t := g.world.world_step
	match t:
		1:_key(KEY_W)
		18:
			_key(KEY_W,false)
			_key(KEY_A)
		69:
			_key(KEY_A,false)
			_key(KEY_S)
		83:_key(KEY_S,false)
		91:_press(KEY_1)
		109:_press(KEY_1)

func _step() -> void:
	var g := trial.game
	if clip=="iris":_iris()
	elif clip=="stealth":_stealth()
	else:
		# The fixed shot receives no further input once the flight begins.
		var key := &"" if clip=="passes" and keys.count(&"launch")==2 else pilot.tick(g)
		if key!=&"":keys.append(key)
		match key:
			&"substitute":_press(KEY_2)
			&"attack":_left()
			&"stealth":_press(KEY_1)
			&"launch":_press(KEY_F)
	trial._physics_process(1./60.)
	frames += 1
	if clip=="passes":
		if frames==1:fixed_center = g.flat(g.pos(g.target))+Vector3.UP*2.03
		trial.camera.size = 5.9
		trial.camera.position = fixed_center+Vector3(2.6,2.85,8.5)
		trial.camera.look_at(fixed_center)
	for event: Dictionary in g.report.events:
		if event.kind=="enter" and event.actor==Trial.HERO:
			print("ACTION ",frames," ",event.id," ",g.world.values.stamina(Trial.HERO))
		if event.kind in ["hit","block"]:
			print("CONTACT ",frames," ",event.kind," ",event.id," ",event.damage)
			hits.append(event.id)

func _run() -> void:
	trial = Scene.instantiate()
	root.add_child(trial)
	trial.set_physics_process(false)
	await physics_frame
	if clip!="iris":_press(KEY_J)
	if clip=="stealth":_press(KEY_V)
	else:_press(KEY_6)
	if clip.is_valid_int():pilot.finish_after = clip.to_int()
	pilot.sweep = clip=="sweep"
	if clip!="full":
		trial.hud.visible = false
		trial.hud.tips = false
	await physics_frame
	var duration := 210
	if clip=="passes":duration = 178
	if clip=="iris":duration = 112
	if clip=="stealth":duration = 164
	if clip=="sweep":duration = 101
	var end := -1
	for i in duration:
		_step()
		if hits.has(&"slam") and end<0:end = frames+36
		if end==frames:break
		await physics_frame
	var g := trial.game
	if clip=="iris":
		failed = not hits.has(&"flurry_right") or not hits.has(&"counter_14")
	elif clip=="passes":
		failed = keys!=[&"substitute",&"attack",&"launch",&"launch"] or hits.slice(-3)!=Trial.Match.Assassin.KICKS \
				or hits.has(&"slam") or g._airborne(Trial.HERO) or g._airborne(g.target)
	elif clip in ["stealth","sweep"]:
		failed = not hits.has(&"whirl")
	else:
		failed = keys.count(&"launch")!=(1 if pilot.finish_after==0 else 2) \
				or g.world.values.health(g.target)!=450-34-[54,62,72,86][pilot.finish_after] \
				or hits.count(&"slam")!=1 or g.world.values.stamina(Trial.HERO)!=0
	print("KEYS ",keys)
	print("CAPTURE ",clip," ",frames," ok=",not failed)
	# Keep the final pose while the landing sound decays.
	for i in 26:await physics_frame
	trial.sounds.reset()
	for i in 3:await physics_frame
	quit(int(failed))

extends SceneTree
## Record three practice openers with normal inputs. Pass --respond for the
## defense take. Both takes use exactly the same round boundaries.
const Scene := preload("res://samples/freestyle/flow_trial.tscn")
var trial = Scene.instantiate()
var defend := false
var failures := 0


func _initialize() -> void:
	defend = OS.get_cmdline_user_args().has("--respond")
	call_deferred("_capture")


func press(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	var release := InputEventKey.new()
	release.keycode = code
	release.pressed = false
	Input.parse_input_event(release)
	Input.flush_buffered_events()


func mouse(down: bool, left := false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT if left else MOUSE_BUTTON_RIGHT
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func respond(code: Key, step: int) -> void:
	match code:
		KEY_4:
			if step == 26:mouse(true)
			if step == 38:mouse(false)
			if step == 49:
				mouse(true,true)
				mouse(false,true)
		KEY_5:
			if step == 36:press(KEY_SHIFT)
			if step == 62:press(KEY_F)
		KEY_6:
			if step == 1 or step == 43:mouse(true)
			if step == 21 or step == 54:mouse(false)
			if step == 66:
				mouse(true,true)
				mouse(false,true)


func _capture() -> void:
	root.add_child(trial)
	trial.set_physics_process(false)
	await physics_frame
	for code: Key in [KEY_4,KEY_5,KEY_6]:
		press(code)
		var game = trial.game
		var events := []
		for step in range(1,91):
			await physics_frame
			if defend:respond(code,step)
			trial._physics_process(1./60.)
			for event in game.report.events:
				if event.kind in ["hit","block"]:
					events.append([step,event.actor,event.kind,event.damage])
		var hp: int = game.world.values.health(&"player")
		var expected: int = {KEY_4:86,KEY_5:80,KEY_6:78}[code]
		if hp != (100 if defend else expected):failures += 1
		if defend and game.world.values.health(&"elite") >= 450:failures += 1
		print("OPENER ",game.practice_opening," defend=",defend," hp=",hp," events=",events)
		press(KEY_TAB)
	for i in 18:await physics_frame
	quit(1 if failures else 0)

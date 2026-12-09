extends Node
## Runs the real saved-version arena while a second process replaces the isolated resource.
const Lab = preload("res://samples/phase3/authoring_lab.gd")
var lab: Lab
var folder := ""
var mode := ""
var step := 0
var rows := []
var holding := false

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--probe-out="): folder = arg.trim_prefix("--probe-out=")
		if arg.begins_with("--probe-mode="): mode = arg.trim_prefix("--probe-mode=")
	lab = Lab.new()
	add_child(lab)
	lab.set_physics_process(false)
	lab.set_process_input(false)
	if lab.revision.is_empty():
		get_tree().quit(2)
		return
	lab.replay_path = folder.path_join("recording.json")
	if mode == "record": lab.begin_recording()
	elif not mode.begins_with("dodge") and not lab.play_recording():
		push_error(lab.status)
		get_tree().quit(2)

func _physics_process(_delta: float) -> void:
	if holding and not FileAccess.file_exists(folder.path_join("continue")): return
	holding = false
	step += 1
	if mode == "record" or mode.begins_with("dodge"):
		if step == 1:
			for down: bool in [true,false]:
				var key := InputEventKey.new()
				key.keycode = KEY_Q
				key.physical_keycode = KEY_Q
				key.pressed = down
				lab._input(key)
		if step == 4 or (step == 47 and mode == "record"):
			for down: bool in [true,false]:
				var mouse := InputEventMouseButton.new()
				mouse.position = lab.camera.unproject_position(lab.space.bodies[&"rival"].global_position)
				mouse.button_index = MOUSE_BUTTON_LEFT
				mouse.pressed = down
				lab._input(mouse)
		if step == 47 and mode.begins_with("dodge"):
			for down: bool in [true,false]:
				var key := InputEventKey.new()
				key.keycode = KEY_SHIFT
				key.physical_keycode = KEY_SHIFT
				key.pressed = down
				lab._input(key)
	lab._physics_process(1.0/60.0)
	var snapshot := lab.world.snapshot()
	rows.append({"step":step, "actors":snapshot.actors, "events":lab.world._events.duplicate(true)})
	if mode == "record" and step == 10:
		lab._write(folder.path_join("in-flight.json"),{"step":step, "revision":lab.revision,"state":snapshot.actors.player})
		holding = true
	if step == 96:
		if mode == "record": lab.finish_recording()
		lab._write(folder.path_join(mode+".json"),{"mode":mode,"revision":lab.revision,"recorded_revision":lab.trial.get("revision",""),
			"hint":lab.status, "hud_window":lab.hud.combo_windows[&"light_attack"].start_frame,
			"rules_window":lab.world.definition_for(&"light_attack").find_window(&"follow_window").start_frame,"steps":rows})
		get_tree().quit()

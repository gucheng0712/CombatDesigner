extends SceneTree
## Record a refused chase through the scene's normal recording and input adapters.
const Lab = preload("res://samples/phase5/air/air_lab.gd")
var arena: Lab
var output := ""
var tick := 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
	if output.is_empty():
		quit(2)
	else:
		call_deferred("_enter")


func _enter() -> void:
	arena = Lab.new()
	root.add_child(arena)
	arena.set_physics_process(false)
	arena.set_process_input(false)
	arena.world.trace_capacity = 8192
	physics_frame.connect(_advance)


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	for down in [true,false]:
		event.pressed = down
		arena._input(event)


func _advance() -> void:
	tick += 1
	if tick == 1 or tick == 36:
		_key(KEY_F8)
	if tick == 2 or tick == 24:
		_key(KEY_Q)
	if tick == 4:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.position = arena.camera.unproject_position(arena.space.bodies[&"rival"].position + Vector3.UP)
		for down in [true,false]:
			click.pressed = down
			arena._input(click)
	if tick == 26:
		_key(KEY_E)
	arena._physics_process(1.0/60.0)
	if tick == 36:
		var original := arena.recorder.output_dir.path_join("graph-trace.json")
		var err := DirAccess.copy_absolute(original,output)
		physics_frame.disconnect(_advance)
		quit(int(err != OK))

extends "res://tests/phase10/finale_check.gd"
## Run one of the existing P pilots without cropping, hiding the HUD or
## modifying its input schedule. Keep the phase 10 contact assertions.
func _run() -> void:
	var args:=OS.get_cmdline_user_args()
	movie=args.has("--movie")
	var shadow:=args.has("--assassin")
	for arg in args:
		if arg.begins_with("--evidence-dir="):
			output=arg.trim_prefix("--evidence-dir=")
			DirAccess.make_dir_recursive_absolute(output)
	trial=Entry.instantiate()
	root.add_child(trial)
	trial.set_physics_process(false)
	trial.set_process_input(false)
	await physics_frame
	await physics_frame
	await show_role(shadow,false)
	for hit: Array in contacts:print("CONTACT ",hit)
	check(trial.hud.visible and trial.hud.finish_age==FINISH_STEPS,"HUD through settlement")
	trial.sounds.reset()
	trial.free()
	print("ROLE ", "assassin" if shadow else "iris"," checks=",checks," failures=",failures)
	quit(1 if failures else 0)

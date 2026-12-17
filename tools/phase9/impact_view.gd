extends "res://tests/phase9/play_check.gd"
## Use the same step-indexed commands for both projects. No hit or pose is forced.
## --input=.../victory.json. --quiet disables impulses. --zoom opts into the
## finishing zoom. --training records the two drills instead of the duel.

const DRILL_KEYS := {
	31:&"attack", 46:&"attack", 82:&"attack", 108:&"rise", 133:&"storm",
	145:&"attack", 163:&"attack", 177:&"attack", 204:&"jump", 210:&"attack",
	226:&"attack", 243:&"attack", 264:&"storm", 290:&"burst", 333:&"burst",
}


func _run() -> void:
	var flags := OS.get_cmdline_user_args()
	trial = Entry.instantiate()
	root.add_child(trial)
	trial.set_physics_process(false)
	await physics_frame
	if flags.has("--quiet"):trial.get("impact_camera").level = 0
	if flags.has("--zoom"):trial.get("impact_camera").final_zoom = true
	if flags.has("--training"):
		for mode in [0, 1]:
			trial._reset(mode)
			for i in range(1, 441):
				await physics_frame
				if DRILL_KEYS.has(i):trial._send(DRILL_KEYS[i])
				tick()
				log_contacts(i)
			print("DRILL ",mode," hits=",trial.game._hits)
			check(trial.game._hits == (14 if mode == 0 else 23), "drill contact count")
	else:
		var reference: Dictionary
		for arg in flags:
			if arg.begins_with("--evidence-dir="):
				output = arg.trim_prefix("--evidence-dir=")
				DirAccess.make_dir_recursive_absolute(output)
				label = "fixed"
			if arg.begins_with("--input="):
				var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(arg.trim_prefix("--input=")))
				if not data is Dictionary or not data.has("inputs") or not data.has("contacts"):continue
				reference = data
				for entry in reference.inputs:
					replay.get_or_add(int(entry[0]),[]).append(entry[1])
		if reference.is_empty():
			printerr("Missing --input=path/to/victory.json")
			quit(1)
			return
		movie = true
		await fight()
		# Normalize numbers and StringNames through the same JSON representation.
		var recorded: Dictionary = JSON.parse_string(JSON.stringify(finished))
		check(recorded.contacts == reference.contacts, "unchanged contact steps, results and health")
		check(recorded.inputs == reference.inputs, "replayed all inputs")
	print("IMPACT VIEW checks=",checks," failures=",failures)
	quit(1 if failures else 0)


func log_contacts(step: int) -> void:
	for event: Dictionary in trial.game.report.events:
		if event.kind == "hit":
			print("CONTACT ",step," ",event.actor," ",event.id)

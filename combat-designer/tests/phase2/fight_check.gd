extends Node

const FightSuite = preload("fight_suite.gd")
var ticks := 0


func _ready() -> void:
	call_deferred("_run")


func _physics_process(_delta:float) -> void:
	ticks += 1
	if ticks == 10000:
		printerr("FIGHT FAIL: suite did not finish")
		get_tree().quit(2)


func _run() -> void:
	var suite := FightSuite.new()
	add_child(suite)
	var result: Dictionary = await suite.run()
	var directory := "user://phase2/fight"
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--evidence-dir="):
			directory = arg.trim_prefix("--evidence-dir=")
	var path := ProjectSettings.globalize_path(directory).path_join("fight.json")
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path,FileAccess.WRITE)
	if file == null:
		printerr("Unable to create evidence at ",path)
		get_tree().quit(2)
		return
	file.store_string(JSON.stringify(result))
	file.close()
	print("FIGHT ", "PASS" if result.passed else "FAIL"," ", path, " ", JSON.stringify(result.cases))
	get_tree().quit(0 if result.passed else 1)

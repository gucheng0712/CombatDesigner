extends Node
## Temporary autoload for the scene launched by the Timeline Test button.
var trial: Node


func _ready() -> void:
	call_deferred("_run")


func key(code: Key, shift := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.shift_pressed = shift
	event.pressed = true
	trial._input(event)


func _run() -> void:
	trial = get_tree().current_scene
	if not trial or not trial.game or not trial.game.duel:
		get_tree().quit(1)
		return
	trial.set_physics_process(false)
	await get_tree().physics_frame
	var label := OS.get_cmdline_user_args()[0]
	key(KEY_G, label in ["later","flurry"])
	for i in 90:
		await get_tree().physics_frame
		trial._physics_process(1.0/60)
		if trial._paused:break
	key(KEY_F8)
	trial.sounds.reset()
	for i in 30:await get_tree().physics_frame
	if not trial._paused or trial.game.world.world_step != trial._pause_after + 1:
		get_tree().quit(1)
		return
	if label in ["original", "delayed", "restored", "later","sweep","leap","flurry"]:
		var done := FileAccess.open("user://p9-" + label + ".done", FileAccess.WRITE)
		done.close()
	get_tree().quit()

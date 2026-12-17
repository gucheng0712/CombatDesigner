extends SceneTree
## Render the same close-up on either package. The two fighters are placed
## during an existing windup to isolate the pier from approach decisions.
const Trial = preload("res://samples/freestyle/flow_trial.tscn")


func _initialize() -> void:
	call_deferred("_capture")


func _capture() -> void:
	var scene := Trial.instantiate()
	root.add_child(scene)
	scene.set_physics_process(false)
	var game = scene.game
	game.trial_opening = &"ram"
	scene._reset(game.DUEL)
	await physics_frame
	var hits := []
	for step in range(1, 101):
		if step == 4:
			var foot := Vector3(4.76,.008,-2.2)
			var pier := Vector3(5.07,.648,-.34)
			var facing := Vector3(pier.x-foot.x,0,pier.z-foot.z).normalized()
			game.space.teleport(&"player", foot, facing)
			game.space.teleport(&"elite", pier, -facing)
			scene._look = (foot + pier)*.5 + Vector3.UP*.6
		await physics_frame
		if step == 16:game.queue(&"guard")
		if step == 37:game.queue(&"attack")
		scene._physics_process(1./60.)
		for event in game.report.events:
			if event.kind in ["hit","block"]:hits.append([step,event.actor,event.kind,event.damage])
	scene.sounds.reset()
	for frame in 24:await physics_frame
	print("PIER_VIEW ",hits)
	var expected := [[25,&"player","block",0]]
	if not OS.get_cmdline_user_args().has("--before"):expected.append([51,&"elite","hit",28])
	quit(0 if hits == expected else 1)

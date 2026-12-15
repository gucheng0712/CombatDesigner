extends SceneTree
## Verify the playable entry, its camera, controls, collision and on-screen actors.
const Stage = preload("res://samples/freestyle/flow_trial.gd")
const P := Stage.HERO
var trial := Stage.new()
var errors := 0
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	checks+=1
	if not ok:
		printerr("FAIL ",label," step ",trial.game.world.world_step)
		errors+=1

func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.pressed=true
	event.keycode=code
	trial._input(event)

func click(button: MouseButton) -> void:
	var event := InputEventMouseButton.new()
	event.pressed=true
	event.button_index=button
	trial._input(event)

func tick(n := 1) -> void:
	for i in n: trial._physics_process(1./60.)

func _run() -> void:
	root.add_child(trial)
	trial.set_physics_process(false)
	await physics_frame
	var game := trial.game
	check(CDCharacterConfig.configured_characters().size()==1,"one editable swordsman")
	check(game.config==game.BLADE and game.alive()==1,"entry")
	check(trial._views[game.targets[0]].target is Stage.View.Golem,"training target")
	var pos := game.pos(P)
	for axis: Vector3 in [Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD,Vector3.BACK]:
		var a := trial.camera.unproject_position(pos)
		var b := trial.camera.unproject_position(pos+trial._screen_move(axis))
		check(a.direction_to(b).dot(Vector2(axis.x,axis.z))>.999,"screen input "+str(axis))
	click(MOUSE_BUTTON_LEFT)
	tick(6)
	key(KEY_J)
	check(game.world.world_step==6 and game.action==&"cut1" and game.config==game.BLADE,"J does not reset or change role")
	tick(27)
	check(game._hits==1,"first swing")
	key(KEY_TAB)
	tick()
	check(game.alive()==8 and trial._views.size()==9,"crowd")
	key(KEY_TAB)
	tick(74)
	check(game.alive()==3 and game.report.actors[game.targets[0]].behavior==&"cut1","enemy windup")
	click(MOUSE_BUTTON_RIGHT)
	tick(22)
	check(game.counter_end>game.world.world_step and game.world.values.health(P)==100,"successful parry")
	click(MOUSE_BUTTON_LEFT)
	tick(23)
	check(game._hits>0 and game.action==&"counter","riposte hits")
	key(KEY_TAB)
	await physics_frame
	# Aim along a straight line through the right-hand pier, with the enemy behind.
	game.space.teleport(P,Vector3(2.9,.01,-1.),Vector3.RIGHT)
	game.space.teleport(game.targets[0],Vector3(6.,.01,-1.),Vector3.LEFT)
	key(KEY_1)
	tick(30)
	check(game.pos(P).x>3.5 and game.pos(P).x<4.74,"pier stops a dash")
	key(KEY_P)
	tick(423)
	check(not trial.route and game._hits==14 and game.alive()==0 and game.drill==0,"demo completes without changing role")
	key(KEY_R)
	check(game.alive()==1 and game._hits==0 and game.world.world_step==0,"reset")
	print("COURTYARD checks=",checks," failures=",errors)
	quit(1 if errors else 0)

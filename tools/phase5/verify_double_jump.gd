extends SceneTree
## Run the source project or unmodified PCK at 60 Hz with -- --out=<folder>.
## Add --review-graph=res://samples/phase4/playable_graph.tres for the editor replay.
const Arena = preload("res://samples/phase2/arena.gd")
const SCENES := {
	"courtyard":"res://samples/phase2/arena.tscn",
	"air":"res://samples/phase5/air/air_lab.tscn",
	"mixed":"res://samples/phase5/mixed/air_lab.tscn",
	"free":"res://samples/phase5/free_air/free_air.tscn",
}
const DT := 1.0 / 60.0
var lab: Arena
var out := ""
var results := {}
var failed: Array[String] = []
var replay := false


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="): out = arg.trim_prefix("--out=")
		if arg.begins_with("--review-graph="): replay = true
	if out.is_empty() or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	run.call_deferred()


func _open(path: String) -> void:
	lab = (load(path) as PackedScene).instantiate() as Arena
	root.add_child(lab)
	lab.set_physics_process(false)
	lab.set_process_input(false)


func _key(code: Key, down: bool) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.physical_keycode = code
	key.pressed = down
	lab._input(key)


func _press(button: int) -> void:
	for down: bool in [true,false]:
		if button == MOUSE_BUTTON_LEFT:
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.position = lab.camera.unproject_position(lab.space.bodies[&"rival"].position + Vector3.UP)
			click.pressed = down
			lab._input(click)
		else:
			_key(button as Key, down)


func _check(name: String, valid: bool, value: Variant) -> void:
	results[name] = {"passed":valid, "actual":value}
	if not valid:
		failed.append(name)
		printerr(name, " failed: ", value)


func _route(schedule: Dictionary, ticks := 100) -> Dictionary:
	var entries := []
	var actions := []
	var consumed := []
	var peak := 0.0
	var start_velocity := Vector3.ZERO
	var after_velocity := Vector3.ZERO
	var landings := 0
	var faults := 0
	var was_airborne := false
	for tick in range(1, ticks+1):
		await physics_frame
		if schedule.has(tick):
			match int(schedule[tick]):
				-1: _key(KEY_SPACE, true)
				-2: _key(KEY_SPACE, false)
				-3: _key(KEY_A, true)
				-4: _key(KEY_A, false)
				_: _press(schedule[tick])
		var before: int = lab.world.world_step
		lab._physics_process(DT)
		if lab.world.world_step == before or lab.world.world_step == 0: continue
		var body := lab.space.bodies[&"player"]
		var airborne: bool = not lab.world._actors[&"player"].grounded
		if was_airborne and not airborne: landings += 1
		was_airborne = airborne
		peak = maxf(peak,body.position.y)
		faults += lab.space.faults.size()
		for event: Dictionary in lab.world._events:
			if event.actor != &"player": continue
			if event.kind == "transition":
				entries.append([tick,event.target])
				actions.append(event.target)
				if event.target == &"double_jump": start_velocity = body.velocity
			elif event.kind == "frame" and event.id == &"double_jump" and event.frame == 0:
				after_velocity = body.velocity
			elif event.kind == "input_consume":
				consumed.append([tick,event.id])
	return {"actions":actions, "entries":entries, "consumed":consumed, "peak":peak,
			"before":start_velocity, "after":after_velocity, "landings":landings, "faults":faults,
			"grounded":not was_airborne, "final":lab.world.node_for(&"player")}


func _scene(scene: String) -> void:
	var attack := &"air_attack" if scene == "courtyard" else &"air_first"
	var single := await _route({3:-1, 26:-2})
	_check(scene + "/hold", single.actions == [&"jump",&"fall",&"land",&"idle"] and single.grounded, single)
	lab._restart()
	var moving := await _route({2:-3, 3:KEY_SPACE, 14:-4, 25:KEY_SPACE, 28:KEY_SPACE, 49:KEY_SPACE, 65:KEY_SPACE})
	_check(scene + "/one_relaunch", moving.actions == [&"jump",&"fall",&"double_jump",&"fall",&"land",&"idle"]
			and moving.landings == 1 and moving.faults == 0 and moving.peak > single.peak+0.5
			and moving.before.y < 0 and moving.after.y > 6.0 and moving.grounded, moving)
	var a := Vector2(moving.before.x,moving.before.z)
	var b := Vector2(moving.after.x,moving.after.z)
	_check(scene + "/carry_horizontal", a.length() > 3.0 and a.distance_to(b) < 0.0001, [a,b])
	var again := await _route({3:KEY_SPACE, 12:KEY_SPACE})
	_check(scene + "/recharge_on_landing", again.actions.count(&"double_jump")==1
			and again.entries[1]==[12,&"double_jump"] and again.final == &"idle", again)
	lab._restart()
	var reset := await _route({3:KEY_SPACE, 9:KEY_SPACE, 16:KEY_R, 19:KEY_SPACE, 29:KEY_SPACE})
	_check(scene + "/recharge_on_reset", reset.actions.count(&"double_jump") == 2 and reset.grounded, reset)
	for node: String in ["jump","fall","double_jump"]:
		lab._restart()
		var schedule := {3:KEY_SPACE}
		if node == "double_jump": schedule[10] = KEY_SPACE
		schedule[26 if node == "fall" else 15] = MOUSE_BUTTON_LEFT
		var cut := await _route(schedule,140)
		var index: int = cut.actions.find(attack)
		_check(scene + "/attack_from_" + node, index > 0 and cut.actions[index-1] == node
				and cut.final == &"idle" and cut.faults == 0, cut)
	if scene == "courtyard": return
	lab._restart()
	var chase := await _route({2:KEY_Q,4:MOUSE_BUTTON_LEFT,26:KEY_E,37:KEY_SPACE,60:KEY_SPACE}, 150)
	_check(scene+"/chase", chase.actions.has(&"pursuit") and chase.actions.count(&"double_jump")==1
			and chase.entries[2] == [37,&"double_jump"] and chase.grounded and chase.faults == 0, chase)
	if scene == "free":
		lab._restart()
		var step := await _route({2:KEY_Q,4:MOUSE_BUTTON_LEFT,26:KEY_E,38:MOUSE_BUTTON_LEFT,54:KEY_SPACE}, 160)
		_check(scene+"/step_priority",step.actions.has(&"enemy_step") and not step.actions.has(&"double_jump"),step)


func run() -> void:
	for scene: String in SCENES:
		_open(SCENES[scene])
		await _scene(scene)
		lab.free()
	if replay:
		_open("res://samples/phase3/authoring_lab.tscn")
		var editor: Variant = lab
		editor.replay_path = out.path_join("replay.json")
		editor.begin_recording()
		var first := await _route({3:KEY_SPACE, 24:KEY_SPACE})
		editor.finish_recording()
		var loaded: bool = editor.play_recording()
		var second := await _route({})
		_check("record_and_replay",loaded and first.actions.has(&"double_jump") and first==second, [first,second])
		lab.free()
	var file := FileAccess.open(out.path_join("double-jump.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"passed":failed.is_empty(),"failed":failed,"checks":results},"\t",true,true))
	file.close()
	print("Double jump ",results.size()-failed.size(),"/",results.size()," failed: ",failed)
	quit(0 if failed.is_empty() else 1)

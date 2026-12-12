extends SceneTree
## Run against the source project or the unmodified Windows PCK with
## --headless --fixed-fps 60 --script <path> -- --out=<absolute folder>.
const Lab = preload("res://samples/phase5/free_air/free_air.gd")
const LMB := MOUSE_BUTTON_LEFT
const DT := 1.0 / 60.0
const THIRD := {4:LMB, 26:KEY_E, 38:LMB, 58:LMB, 78:LMB}
const NINE := {4:LMB, 26:KEY_E, 38:LMB, 58:LMB, 73:KEY_SPACE, 81:LMB,
		101:LMB, 116:KEY_SPACE, 124:LMB, 144:LMB, 164:LMB, 181:KEY_E}
var lab: Lab
var output := ""
var failed: Array[String] = []
var results := {}
var current := ""
var frames: Array[Dictionary] = []
var actions := PackedStringArray()
var hits := PackedStringArray()
var denials: Array[Dictionary] = []
var last_landing := 0


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="): output = arg.trim_prefix("--out=")
	if output.is_empty() or DirAccess.make_dir_recursive_absolute(output) != OK:
		printerr("Expected -- --out=<absolute folder>")
		quit(2)
		return
	_run.call_deferred()


func _check(name: String, passed: bool) -> void:
	results[current].checks[name] = passed
	if not passed: failed.append(current + "/" + name)


func _tap(code: int) -> void:
	var button: InputEvent
	if code == LMB:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.position = lab.camera.unproject_position(lab.space.bodies[&"rival"].position + Vector3.UP)
		button = mouse
	else:
		var key := InputEventKey.new()
		key.keycode = code as Key
		key.physical_keycode = code as Key
		button = key
	for down: bool in [true, false]:
		button.set("pressed", down)
		lab._input(button)


func _inspect_locked_state() -> void:
	# The monitor and graph predicates must be read-only, even while paused.
	var before := lab.world.snapshot()
	var trace_size: int = lab.world.trace_report().records.size()
	var panel := lab.hud.monitor
	_tap(KEY_F6)
	_tap(KEY_M)
	_tap(KEY_H)
	lab._physics_process(DT)
	_check("monitor", panel.visible and panel.rows[0].item.visible and not panel.rows[1].item.visible
			and panel.rows[0].value.text == "否" and panel.rows[0].source.text.contains("回锋"))
	results[current].monitor = [panel.title.text, panel.subtitle.text, panel.rows[0].caption.text,
			panel.rows[0].value.text, panel.rows[0].source.text]
	_tap(KEY_N)
	_tap(KEY_H)
	lab._physics_process(DT)
	_check("switch_actor", panel.actor_id == &"rival" and panel.rows[0].value.text == "1")
	_tap(KEY_N)
	_tap(KEY_M)
	lab._physics_process(DT)
	_check("read_only", before == lab.world.snapshot() and trace_size == lab.world.trace_report().records.size())
	_tap(KEY_F7)


func _denied(key: StringName) -> bool:
	for row: Dictionary in denials:
		if row.variable_id == key and row.scope == "entry" and not row.passed:
			return true
	return false


func _route(name: String, schedule: Dictionary, limits: Dictionary = {}, length := 210) -> void:
	if lab != null: lab.free()
	lab = Lab.new()
	# These two tests change only the same default and maximum exposed to authors.
	if not limits.is_empty():
		var copy := lab.fighter_config.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as CDCharacterConfig
		for variable: Resource in copy.graph.variables:
			if limits.has(variable.variable_id):
				variable.default_value = limits[variable.variable_id]
				variable.max_value = variable.default_value
		lab.fighter_config = copy
	root.add_child(lab)
	lab.set_process_input(false)
	lab.set_physics_process(false)
	lab.world.trace_capacity = 16384
	current = name
	actions = PackedStringArray()
	hits = PackedStringArray()
	denials = []
	last_landing = 0
	frames.clear()
	var entries: Array[Dictionary] = []
	var samples: Array[Dictionary] = []
	results[current] = {"checks":{}, "entries":entries, "inputs":samples, "limits":limits}
	var faults := 0
	var airborne := false
	for tick: int in range(1, length + 1):
		await physics_frame
		if current == "lock":
			if tick == 122: _inspect_locked_state()
			if tick == 123: _tap(KEY_F6)
		# Negative tests isolate a third cut missing or a previously hit enemy
		# leaving reach before Space. No direct changes to combat state.
		if (current == "far" and tick == 94) or (current == "whiff" and tick == 86):
			var rival := lab.space.bodies[&"rival"]
			lab.space.teleport(&"rival", rival.position + Vector3.RIGHT * 5.0, Vector3.LEFT)
		if schedule.has(tick): _tap(schedule[tick])
		lab._physics_process(DT)
		var player: Dictionary = lab.world.snapshot().actors.player
		var node := lab.world.node_for(&"player")
		var row := {"step":tick, "node":node, "vars":player.variables, "stamina":player.stamina,
				"hint":lab.hud.feedback.text}
		frames.append(row)
		if current == "lock" and tick == 122: _check("single_step", lab.world.paused and lab.world.world_step == 122)
		if schedule.has(tick):
			row.button = "LMB" if schedule[tick] == LMB else OS.get_keycode_string(schedule[tick])
			samples.append(row)
		faults += lab.space.faults.size()
		var grounded := lab.world._actors[&"player"].grounded as bool
		if airborne and grounded: last_landing = tick
		airborne = not grounded
		for event: Dictionary in lab.world._events:
			if event.actor == &"player" and event.kind == "transition":
				actions.append(String(event.target))
				entries.append(row)
			if event.actor == &"rival" and event.kind == "hit": hits.append(String(event.id))
	var changes: Array[Dictionary] = []
	var trace := lab.world.trace_report()
	for item: Dictionary in trace.records:
		if item.actor != &"player": continue
		if item.phase == "variable": changes.append(item)
		if item.reason == "variable" and not item.passed: denials.append(item)
	results[current].merge({"hits":hits, "changes":changes, "denials":denials, "landing":last_landing})
	_check("clean", faults == 0 and not trace.truncated)
	_check("recovered", last_landing > 0 and not airborne and frames.back().node == &"idle")
	print(name, " ", actions, " hit count ", hits.size(), " landed ", last_landing)


func _check_lock(from_step: int) -> void:
	_check("third_entered", frames[from_step - 1].node == &"air_third" and not frames[from_step - 1].vars.can_air_attack)
	_check("no_reopen", actions.count("air_first") == 1 and frames.slice(from_step - 1, last_landing - 1).all(
			func(row: Dictionary) -> bool: return not row.vars.can_air_attack))
	_check("land_restores", last_landing > from_step and frames[last_landing - 1].vars.can_air_attack)
	_check("no_false_hint", frames.all(func(row: Dictionary) -> bool:
		return row.vars.can_air_attack or row.node not in [&"fall", &"double_jump"] or not row.hint.contains("左键")))


func _run() -> void:
	await _route("lock", THIRD.merged({119:LMB, 125:LMB, 130:LMB}))
	_check_lock(78)
	_check("V01_buffered", not denials.is_empty() and denials[0].world_step == 122
			and denials[0].last_change.source == &"air_third" and denials[0].last_change.world_step == 78)
	_check("V02_fall", _denied(&"can_air_attack") and frames[124].node == &"fall" and frames[124].hint.contains("二段跳"))

	await _route("delay_cancel", {4:LMB, 26:KEY_E, 38:LMB, 68:LMB, 90:LMB, 111:KEY_SHIFT, 115:LMB})
	_check_lock(90)
	_check("V03_cancel", actions.has("air_delay") and frames[110].node == &"fall" and _denied(&"can_air_attack"))

	await _route("after_jump", THIRD.merged({123:KEY_SPACE, 127:LMB, 146:LMB}))
	_check_lock(78)
	_check("V04_double", frames[122].node == &"double_jump" and frames[122].vars.air_jumps_left == 0
			and frames[126].hint.is_empty() and _denied(&"can_air_attack"))

	await _route("step", THIRD.merged({95:KEY_SPACE, 104:LMB}))
	_check("V05_step", frames[94].node == &"enemy_step" and frames[94].vars.air_steps_left == 1
			and frames[94].vars.can_air_attack and frames[103].node == &"air_first"
			and hits.count("first_cut") == 2 and actions.count("enemy_step") == 1)

	for test: String in ["far", "whiff"]:
		await _route(test, THIRD.merged({95:KEY_SPACE, 124:LMB}))
		_check_lock(78)
		_check("V06_rejected", not actions.has("enemy_step") and frames[94].vars.air_steps_left == 2
				and frames[94].stamina == frames[93].stamina and not actions.has("double_jump")
				and hits.has("third_cut") == (test == "far"))

	await _route("plunge", THIRD.merged({101:KEY_E}))
	_check_lock(78)
	_check("V07_slam", actions.has("dive_start") and hits.has("slam_cut") and actions.has("air_land"))

	await _route("limit", {4:LMB, 26:KEY_E, 38:LMB, 54:KEY_SPACE, 62:LMB, 78:KEY_SPACE, 86:LMB, 102:KEY_SPACE})
	_check("V08_limit", actions.count("enemy_step") == 2 and frames[101].vars.air_steps_left == 0
			and not frames[100].hint.contains("踩敌") and _denied(&"air_steps_left"))

	await _route("land", {4:LMB, 26:KEY_E, 38:LMB, 54:KEY_SPACE, 62:LMB, 82:LMB, 102:LMB, 148:KEY_SPACE}, {}, 250)
	_check("V09_land", last_landing > 148 and frames[last_landing - 2].vars ==
			{&"air_jumps_left":0, &"air_steps_left":1, &"can_air_attack":false}
			and frames[last_landing - 1].vars == {&"air_jumps_left":1, &"air_steps_left":2, &"can_air_attack":true})

	await _route("jump", {3:KEY_SPACE, 30:LMB})
	_check("V10_normal", frames[28].node == &"fall" and frames[28].hint.contains("左键") and frames[29].node == &"air_first")

	await _route("triple", {3:KEY_SPACE, 10:KEY_SPACE, 21:KEY_SPACE, 30:KEY_SPACE}, {&"air_jumps_left":2})
	_check("V11_three_jumps", actions.count("double_jump") == 2 and frames[9].vars.air_jumps_left == 1
			and frames[20].vars.air_jumps_left == 0 and frames.back().vars.air_jumps_left == 2 and _denied(&"air_jumps_left"))

	await _route("five_steps", {4:LMB, 26:KEY_E, 38:LMB, 54:KEY_SPACE, 62:LMB, 78:KEY_SPACE, 86:LMB,
			102:KEY_SPACE, 110:LMB, 126:KEY_SPACE, 134:LMB, 150:KEY_SPACE, 158:LMB, 174:KEY_SPACE}, {&"air_steps_left":5}, 300)
	_check("V12_five_steps", actions.count("enemy_step") == 5 and frames[149].vars.air_steps_left == 0
			and frames.back().vars.air_steps_left == 5 and _denied(&"air_steps_left"))

	await _route("nine", NINE, {}, 250)
	_check("V16_nine", hits == PackedStringArray(["lift", "first_cut", "second_cut", "first_cut", "second_cut",
			"first_cut", "second_cut", "third_cut", "slam_cut"]) and actions.count("enemy_step") == 2
			and not lab.devices.locked and frames[180].node == &"dive_start" and not frames[180].vars.can_air_attack)

	var total := 0
	for result: Dictionary in results.values(): total += result.checks.size()
	lab._write(output.path_join("air-variables.json"), {"passed":failed.is_empty(), "failed":failed, "checks":total,
			"cases":results, "source":"GD-SNG, free air, fixed 60 Hz, keyboard and mouse events, no manual lock"})
	print("Air variables ", total - failed.size(), "/", total, " failed ", failed)
	quit(0 if failed.is_empty() else 1)

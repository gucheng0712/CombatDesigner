extends SceneTree
## Replay fixed button timings in the actual lab scenes. Never branch on a hit.
## Run via --headless --fixed-fps 60 --script <this> -- --out=<absolute directory>.
const Lab = preload("res://samples/phase5/air/air_lab.gd")
const Free = preload("res://samples/phase5/free_air/free_air.gd")
const DT := 1.0 / 60.0
const A := MOUSE_BUTTON_LEFT
var arena: Lab
var pending: Array[Dictionary] = []
var output := ""
var run := {}
var tick := 0
var file: FileAccess
var pressed: Dictionary[int, int] = {}
var quick := false
var free_only := false


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--quick": quick = true
		if arg == "--free": free_only = true
		if arg.begins_with("--out="): output = arg.trim_prefix("--out=")
	if output.is_empty() or DirAccess.make_dir_recursive_absolute(output) != OK:
		quit(2)
		return
	file = FileAccess.open(output + "/trials.jsonl", FileAccess.WRITE)
	if not file:
		printerr("Could not create the timing report at ", output)
		quit(2)
		return
	for s: String in ["standard", "mixed"]:
		for lock: bool in [true, false]:
			_append(s, "nominal", lock, [4, 26, 38, 64])
		for wait: int in [5, 9, 12, 16, 20, 24, 26, 29]:
			for gap: int in [18, 26, 34]:
				_append(s, "air_wait", true, [4, 26, 26 + wait, 26 + wait + gap])
		for pursuit: int in [22, 30, 34, 38, 40]:
			for wait: int in [8, 14, 20, 26]:
				_append(s, "chase_wait", true, [4, pursuit, pursuit + wait, pursuit + wait + 26])
	for lock: bool in [true, false]:
		_append("free", "nominal", lock, [4, 26, 38, 58, 73, 81, 101, 116, 124, 144, 164, 181])

	# Keep the launch and first cut fixed, then vary all nine following intervals.
	for extra: int in [-6, -4, -2, 0, 2, 4, 6, 8, 10, 12, 14]:
		var presses := [4, 26, 38]
		for gap: int in [20, 15, 8, 20, 15, 8, 20, 20, 17]:
			presses.append(presses.back() + gap + extra)
		_append("free", "stretched", true, presses)
	for gap: int in [10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 30]:
		var presses := [4, 26, 38]
		for i in 9: presses.append(presses.back() + gap)
		_append("free", "regular", true, presses)
	_start.call_deferred()


func _append(scene: String, group: String, lock: bool, presses: Array) -> void:
	if free_only and scene != "free": return
	if quick and group != "nominal" and presses[1] not in [26, 38, 40]: return
	if quick and group == "air_wait" and (presses[2] != 55 or presses[3] != 81): return
	if quick and group == "chase_wait" and presses[2] - presses[1] != 26: return
	var buttons := [A, KEY_E, A, A, KEY_SPACE, A, A, KEY_SPACE, A, A, A, KEY_E]
	var taps := {}
	if lock: taps[2] = KEY_Q
	for i in presses.size(): taps[presses[i]] = buttons[i]
	pending.append({"scene": scene, "group": group, "lock": lock, "presses": presses, "taps": taps,
			"moves": [], "hits": [], "misses": [], "rejected": {}, "inputs": [], "landed": {}, "faults": [], "expired": [], "window_checks": [], "interrupts": [],
			"ground_contact": [], "peak": 0.0})


func _start() -> void:
	tick = 0
	pressed.clear()
	run = pending.pop_front()
	arena = Free.new() if run.scene == "free" else Lab.new()
	if run.scene == "mixed":
		arena.mixed_fighter = load("res://samples/phase5/mixed/fighter.tres")
	root.add_child(arena)
	arena.set_physics_process(false)
	arena.set_process_input(false)
	arena.world.trace_capacity = 8192
	physics_frame.connect(_advance)


func _tap(code: int) -> void:
	if code == A:
		var click := InputEventMouseButton.new()
		click.button_index = A
		click.position = arena.camera.unproject_position(arena.space.bodies[&"rival"].position + Vector3.UP)
		for down: bool in [true, false]:
			click.pressed = down
			arena._input(click)
	else:
		var key := InputEventKey.new()
		key.keycode = code
		key.physical_keycode = code
		for down: bool in [true, false]:
			key.pressed = down
			arena._input(key)


func _advance() -> void:
	tick += 1
	if run.taps.has(tick):
		_tap(run.taps[tick])
		run.inputs.append([tick, arena.world.node_for(&"player"), arena.world._actors[&"player"].frame])
	arena._physics_process(DT)
	var p := arena.space.bodies[&"player"].position
	var r := arena.space.bodies[&"rival"].position
	var dxz := Vector2(p.x - r.x, p.z - r.z).length()
	var player_grounded := arena.world._actors[&"player"].grounded
	var target_grounded := arena.world._actors[&"rival"].grounded
	run.peak = maxf(run.peak, p.y)
	if tick > int(run.presses[1]) and (player_grounded or target_grounded) and run.ground_contact.is_empty():
		run.ground_contact.append([tick, player_grounded, target_grounded])
	for event: Dictionary in arena.world._events:
		if event.kind == "hit" and event.source == &"player":
			run.hits.append([tick, event.id, p.y, r.y, dxz])
		if event.actor != &"player": continue
		if event.kind == "input" and event.pressed:
			pressed[event.input_id] = tick
		elif event.kind == "input_expire" and pressed.has(event.input_id):
			run.expired.append([pressed[event.input_id], tick, event.id])
		elif event.kind == "input_invalid" and pressed.has(event.input_id):
			run.interrupts.append([pressed[event.input_id], tick, event.reason])
		elif event.kind == "input_consume":
			run.moves.append([tick, event.rule])
		elif event.kind == "segment_end" and event.outcome == "whiff":
			run.misses.append([tick, event.id, p.y, r.y, dxz])
		elif event.kind == "request_rejected":
			var k := "%s/%s" % [event.id, event.reason]
			if not run.rejected.has(k): run.rejected[k] = tick
	for id: StringName in [&"player", &"rival"]:
		if tick > int(run.presses[1]) and arena.world._actors[id].just_landed and not run.landed.has(id):
			run.landed[id] = tick
	if not arena.space.faults.is_empty(): run.faults.append(tick)
	if tick < int(run.presses.back()) + 55: return
	physics_frame.disconnect(_advance)
	_finish()


func _finish() -> void:
	# Relate expiry to the actual window decisions for that button press.
	if not run.expired.is_empty():
		var trace := arena.world.trace_report()
		run.trace_truncated = trace.truncated
		for entry: Dictionary in trace.records:
			if entry.actor != &"player" or entry.phase != "window": continue
			if not pressed.has(entry.input_sequence): continue
			if not run.expired.any(func(e: Array) -> bool: return e[0] == entry.sampled_step): continue
			var reason := [entry.sampled_step, entry.source, entry.window, entry.reason]
			if not run.window_checks.has(reason): run.window_checks.append(reason)
	run.erase("taps")
	file.store_line(JSON.stringify(run))
	file.flush()
	arena.queue_free()
	if pending.is_empty():
		file.close()
		quit(0)
	else:
		_start.call_deferred()

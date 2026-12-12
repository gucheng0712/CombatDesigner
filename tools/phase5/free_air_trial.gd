extends SceneTree
## GD-SNG --headless --fixed-fps 60 --path combat-designer --script <this file>
## -- --out=<absolute directory> [--case=step_slam]. For video, replace
## --headless with --write-movie <file.avi> and select exactly one case.
## The same external driver also accepts --main-pack <release.pck> instead of --path.
## Pass --pace instead of --case to test T / F6 / F7 on actual physics callbacks.
const Lab = preload("res://samples/phase5/free_air/free_air.gd")
const DT := 1.0 / 60.0
const END_STEP := 210
const SECOND_ROUND := 170
const ROUTES := ["normal", "delayed", "step_slam", "first_step", "drop", "cancel",
		"whiff", "lost_lock", "guard", "grounded", "far", "height", "limit",
		"early_edge", "delay_edge", "step_third", "step_delay", "direct_slam", "deep_chain", "deep_delay"]
const NEGATIVE := ["whiff", "guard", "grounded", "far", "height"]
const LONG := ["deep_chain", "deep_delay"]

var arena: Lab
var output := ""
var cases: Array[String] = []
var route := ""
var tick := 0
var rows: Array[Dictionary] = []
var results := {}
var schedule := {}
var failures := PackedStringArray()
var pace := false
var pace_hits: Array = []
var pace_moves: Array = []
var presses: Array = []


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="): output = arg.trim_prefix("--out=")
		if arg.begins_with("--case="): cases.append(arg.trim_prefix("--case="))
		if arg == "--pace": pace = true
	if cases.is_empty(): cases.assign(ROUTES)
	if (output.is_empty() or DirAccess.make_dir_recursive_absolute(output) != OK
			or cases.any(func(name: String) -> bool: return name not in ROUTES)):
		printerr("Use -- --out=<directory> [--case=...], cases ", ROUTES)
		quit(2)
		return
	_start.call_deferred()


func _start() -> void:
	tick = 0
	rows.clear()
	route = cases.pop_front()
	arena = Lab.new()
	root.add_child(arena)
	arena.set_physics_process(false)
	arena.set_process_input(false)
	arena.world.trace_capacity = 8192
	if pace:
		# All ordinary taps begin on a held tick. A second mouse tap on tick
		# 116 must reach the same input batch without paying for a third cut.
		schedule = {1:KEY_T, 3:KEY_Q, 7:MOUSE_BUTTON_LEFT, 51:KEY_E, 75:MOUSE_BUTTON_LEFT,
				115:MOUSE_BUTTON_LEFT, 116:MOUSE_BUTTON_LEFT, 155:MOUSE_BUTTON_LEFT,
				179:KEY_F6, 181:KEY_F7, 184:KEY_F6, 188:KEY_T}
		physics_frame.connect(_pace_tick)
		return
	if route == "guard":
		_tap(KEY_TAB)
		arena._physics_process(DT)
	schedule = {2:KEY_Q, 4:MOUSE_BUTTON_LEFT, 26:KEY_E, 38:MOUSE_BUTTON_LEFT}
	match route:
		"normal": schedule.merge({58:MOUSE_BUTTON_LEFT, 78:MOUSE_BUTTON_LEFT})
		"delayed": schedule[68] = MOUSE_BUTTON_LEFT
		"early_edge": schedule[63] = MOUSE_BUTTON_LEFT
		"delay_edge": schedule[64] = MOUSE_BUTTON_LEFT
		"step_slam": schedule.merge({58:MOUSE_BUTTON_LEFT, 73:KEY_SPACE, 81:MOUSE_BUTTON_LEFT, 98:KEY_E})
		"first_step": schedule.merge({54:KEY_SPACE, 62:MOUSE_BUTTON_LEFT, 79:KEY_E})
		"step_third": schedule.merge({58:MOUSE_BUTTON_LEFT, 78:MOUSE_BUTTON_LEFT, 95:KEY_SPACE})
		"step_delay": schedule.merge({68:MOUSE_BUTTON_LEFT, 85:KEY_SPACE})
		"direct_slam": schedule[56] = KEY_E
		"deep_chain", "deep_delay":
			# Two jump cancels, three separate air strings, an intentional dive.
			var shift := 12 if route == "deep_delay" else 0
			schedule[68 if route == "deep_delay" else 58] = MOUSE_BUTTON_LEFT
			for n: int in [81, 101, 124, 144, 164]: schedule[n + shift] = MOUSE_BUTTON_LEFT
			for n: int in [73, 116]: schedule[n + shift] = KEY_SPACE
			schedule[181 + shift] = KEY_E
		"limit":
			schedule.merge({54:KEY_SPACE, 62:MOUSE_BUTTON_LEFT, 78:KEY_SPACE, 86:MOUSE_BUTTON_LEFT, 102:KEY_SPACE})
			# Re-enter naturally from idle without injecting a reset or restoring stamina.
			for n: int in [4, 26, 38, 54]: schedule[n + SECOND_ROUND] = schedule[n]
		"cancel": schedule[60] = KEY_SHIFT
		"guard": schedule = {2:KEY_Q, 4:MOUSE_BUTTON_LEFT, 26:KEY_E, 30:KEY_SPACE}
		"lost_lock": schedule.merge({53:KEY_Q, 54:KEY_SPACE})
		"whiff", "grounded", "far", "height": schedule[54] = KEY_SPACE
	physics_frame.connect(_advance)


func _tap(code: Key) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.physical_keycode = code
	for down: bool in [true, false]:
		key.pressed = down
		arena._input(key)


func _attack() -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = arena.camera.unproject_position(arena.space.bodies[&"rival"].position + Vector3.UP)
	for down: bool in [true, false]:
		click.pressed = down
		arena._input(click)


func _press() -> String:
	if not schedule.has(tick): return ""
	if schedule[tick] == MOUSE_BUTTON_LEFT:
		_attack()
		return "LMB"
	_tap(schedule[tick])
	return OS.get_keycode_string(schedule[tick])


func _pace_tick() -> void:
	tick += 1
	var before := arena.world.world_step
	var button := _press()
	arena._physics_process(DT)
	var step := arena.world.world_step
	var expected := floori(tick * 0.5)
	if tick >= 179: expected = 89 if tick < 181 else 90
	if tick >= 184: expected = 90 + floori((tick - 183) * 0.5)
	if tick >= 188: expected = tick - 95
	if step != expected or arena.world.paused != (tick >= 179 and tick < 184):
		failures.append("physical tick %d: expected world step %d, got %d" % [tick, expected, step])
	if tick >= 2 and arena.hud.arena_label.text.contains("半速") != (tick < 188):
		failures.append("speed indicator at physical tick %d" % tick)
	if before != step:
		for event: Dictionary in arena.world._events:
			if event.kind == "hit" and event.source == &"player": pace_hits.append([step, event.id])
			if event.kind == "input" and event.id == &"attack" and event.pressed: presses.append(step)
			if event.kind == "transition" and event.actor == &"player" and event.reason in ["free", "active"]:
				pace_moves.append([step, event.id])
	rows.append({"physics_tick":tick, "button":button, "step":step, "expected":expected,
			"paused":arena.world.paused, "speed_label":arena.hud.arena_label.text,
			"node":arena.world.node_for(&"player"), "hits":arena._count.text})
	if tick != 305: return
	physics_frame.disconnect(_pace_tick)
	var checks := {"physical_cadence_and_label":failures.is_empty(), "click_edges":presses == [4, 38, 58, 58, 78],
			"one_move_per_batch":pace_moves == [[4, &"launch"], [26, &"chase"], [38, &"first"], [58, &"second"], [78, &"third"]],
			"four_hits":pace_hits == [[17, &"lift"], [48, &"first_cut"], [67, &"second_cut"], [89, &"third_cut"]],
			"pause_count":rows.slice(177, 187).all(func(r: Dictionary) -> bool: return r.hits.begins_with("04")),
			"recovery":step == END_STEP and arena.world.node_for(&"player") == &"idle" and arena.space.faults.is_empty()}
	var passed := not checks.values().has(false)
	var result := {"passed":passed, "physical_ticks":tick, "world_steps":step, "checks":checks, "failures":failures,
			"presses":presses, "moves":pace_moves, "hits":pace_hits}
	print("Half speed, pause, single step and resume: ", result)
	arena._write(output.path_join("pace-steps.json"), rows)
	arena._write(output.path_join("pace.json"), result)
	quit(0 if passed else 1)


func _steps_left(state: Dictionary) -> int:
	# The same driver must still load the untouched phase-five release.
	if state.get("variables", {}).has(&"air_steps_left"): return state.variables.air_steps_left
	return int(arena.step_gate.call(&"remaining", &"player"))


func _advance() -> void:
	tick += 1
	# Positive cases rely solely on the keyboard/mouse and real body movement.
	# Counterexamples reposition the rival to isolate the failed condition.
	var fixture := ""
	if (route == "whiff" and tick == 42) or (route == "far" and tick == 53):
		fixture = "move_rival_out_of_range"
		var rival := arena.space.bodies[&"rival"]
		arena.space.teleport(&"rival", rival.position + Vector3.RIGHT * 4.0, Vector3.LEFT)
	if route == "whiff" and tick == 53:
		fixture = "restore_nearby_airborne_rival_after_miss"
		arena.space.teleport(&"rival", arena.RIVAL_START + Vector3.UP * arena.space.bodies[&"player"].position.y, Vector3.LEFT)
	if route == "height" and tick == 53:
		fixture = "raise_rival_out_of_reach"
		arena.space.teleport(&"rival", arena.RIVAL_START + Vector3.UP * (arena.space.bodies[&"player"].position.y + 2.0), Vector3.LEFT)
	if route == "grounded" and tick == 53:
		fixture = "put_rival_on_floor"
		arena.space.teleport(&"rival", arena.RIVAL_START, Vector3.LEFT)
	var button := _press()
	arena._physics_process(DT)
	var state := arena.world.snapshot().actors as Dictionary
	var player := arena.space.bodies[&"player"]
	var target := arena.space.bodies[&"rival"]
	var events: Array[Dictionary] = []
	for event: Dictionary in arena.world._events:
		if event.kind in ["input", "input_consume", "request_rejected", "transition", "hit", "block", "cost"]:
			events.append(event.duplicate(true))
	rows.append({"step":tick, "button":button, "fixture":fixture, "locked":arena.devices.locked,
			"node":arena.world.node_for(&"player"), "frame":state.player.frame, "execution":state.player.execution,
			"steps_left":_steps_left(state.player),
			"position":state.player.position, "velocity_y":player.velocity.y, "freeze":state.player.freeze,
			"airborne":not arena.world._actors[&"player"].grounded, "stamina":state.player.stamina,
			"target_node":arena.world.node_for(&"rival"), "target_position":state.rival.position,
			"target_velocity_y":target.velocity.y, "target_health":state.rival.health,
			"target_airborne":not arena.world._actors[&"rival"].grounded, "events":events,
			"chain_display":arena._count.text, "path_display":arena._path.text,
			"feedback":arena.hud.feedback.text, "faults":arena.space.faults.duplicate()})
	if tick == (250 if route in LONG else END_STEP + (SECOND_ROUND if route == "limit" else 0)):
		physics_frame.disconnect(_advance)
		_finish()


func _finish() -> void:
	var nodes: Array[StringName] = []
	var segments: Array[StringName] = []
	var commits: Array = []
	var hits: Array = []
	var blocks: Array = []
	var jump_steps: Array[int] = []
	var reprises: Array[Dictionary] = []
	var reprise_step := 0
	var buttons: Array = []
	var land := 0
	var idle := 0
	var peak := 0.0
	var drift := 0.0
	var faults := 0
	for row: Dictionary in rows:
		if not row.button.is_empty(): buttons.append([row.step, row.button])
		peak = maxf(peak, row.position[1])
		faults += row.faults.size()
		if row.step > 1:
			var prev: Dictionary = rows[row.step-2]
			if prev.freeze > 0:
				drift = maxf(drift, absf(row.position[1] - prev.position[1]))
			if prev.airborne and not row.airborne and land == 0: land = row.step
			if land > 0 and row.node == &"idle" and idle == 0: idle = row.step
		for event: Dictionary in row.events:
			if event.actor == &"player" and event.kind == "input_consume":
				commits.append([row.step, event.rule, row.node])
				nodes.append(row.node)
				if event.id == &"jump": jump_steps.append(row.step)
				if event.rule == &"reprise": reprise_step = row.step
			if event.actor == &"rival" and event.kind == "hit":
				hits.append([row.step, event.id])
				segments.append(event.id)
				if event.id == &"first_cut" and reprise_step > 0:
					var entry_y: float = rows[reprise_step-1].position[1]
					reprises.append({"entry_step":reprise_step, "hit_step":row.step, "entry_y":entry_y,
							"hit_y":row.position[1], "rise_m":row.position[1]-entry_y, "hit_velocity_y":row.velocity_y})
					reprise_step = 0
			if event.actor == &"rival" and event.kind == "block":
				blocks.append([row.step, event.id])
	var checks := {
		"no_spatial_faults":faults == 0,
		"held_during_hit_stop":drift < 0.00001,
		"back_in_control":rows.back().node == &"idle" and not rows.back().airborne,
		"landed":(land > 0 and idle > land) if route != "guard" else (land == 0 and peak < 0.01),
	}
	var decisions := []
	for record: Dictionary in arena.world.trace_report().records:
		if record.actor != &"player" or record.rule != &"step": continue
		if record.reason == "air_step":
			decisions.append([record.world_step, record.result.reason])
		elif record.reason == "variable" and record.variable_id == &"air_steps_left" and not record.passed:
			decisions.append([record.world_step, "step_limit"])
		elif record.phase == "candidate" and record.reason == "required_hit":
			decisions.append([record.world_step, record.reason])
	var goals := [&"launcher", &"pursuit", &"air_first"]
	var hit_ids := [&"lift", &"first_cut"]
	var expected_steps := [17, 48]
	var expected_jumps := []
	match route:
		"normal", "step_third":
			goals.append_array([&"air_second", &"air_third"])
			hit_ids.append_array([&"second_cut", &"third_cut"])
			expected_steps.append_array([67, 89])
			if route == "step_third":
				goals.append(&"enemy_step")
				expected_jumps.append(95)
		"delayed", "step_delay", "delay_edge":
			goals.append(&"air_delay")
			hit_ids.append(&"delay_cut")
			expected_steps.append(75 if route == "delay_edge" else 79)
			if route == "step_delay":
				goals.append(&"enemy_step")
				expected_jumps.append(85)
		"early_edge":
			goals.append(&"air_second")
			hit_ids.append(&"second_cut")
			expected_steps.append(72)
		"direct_slam":
			goals.append(&"dive_start")
			hit_ids.append(&"slam_cut")
			expected_steps.append(63)
		"step_slam", "first_step":
			if route == "step_slam":
				goals.append(&"air_second")
				hit_ids.append(&"second_cut")
				expected_steps.append(67)
			goals.append_array([&"enemy_step", &"air_first", &"dive_start"])
			hit_ids.append_array([&"first_cut", &"slam_cut"])
			expected_steps.append_array([91, 105] if route == "step_slam" else [72, 86])
			expected_jumps.append(73 if route == "step_slam" else 54)
		"deep_chain", "deep_delay":
			var shift := 12 if route == "deep_delay" else 0
			goals.append(&"air_delay" if route == "deep_delay" else &"air_second")
			goals.append_array([&"enemy_step", &"air_first", &"air_second", &"enemy_step",
					&"air_first", &"air_second", &"air_third", &"dive_start"])
			hit_ids.append(&"delay_cut" if route == "deep_delay" else &"second_cut")
			hit_ids.append_array([&"first_cut", &"second_cut", &"first_cut", &"second_cut", &"third_cut", &"slam_cut"])
			for n: int in [67, 91, 110, 134, 153, 175, 188]: expected_steps.append(n + shift)
			expected_jumps = [73 + shift, 116 + shift]
			checks["continuous_airtime"] = rows.slice(26, 188 + shift).all(
					func(row: Dictionary) -> bool: return row.airborne and row.target_airborne)
			checks["display_counts_each_contact"] = expected_steps.all(func(step: int) -> bool:
				return rows[step-1].chain_display.begins_with("%02d" % (expected_steps.find(step) + 1)))
			checks["nine_real_contacts"] = hits.size() == 9 and rows.back().target_health == (27 if route == "deep_delay" else 30)
		"cancel": goals.append(&"fall")
		"limit":
			goals.append_array([&"enemy_step", &"air_first", &"enemy_step", &"air_first"])
			goals.append_array([&"launcher", &"pursuit", &"air_first", &"enemy_step"])
			hit_ids.append_array([&"first_cut", &"first_cut", &"lift", &"first_cut"])
			expected_steps.append_array([72, 96, 17 + SECOND_ROUND, 48 + SECOND_ROUND])
			expected_jumps = [54, 78, 54 + SECOND_ROUND]
			checks["intervening_landing"] = idle > land and idle < SECOND_ROUND and rows[SECOND_ROUND-1].node == &"idle"
			checks["third_step_not_spent"] = rows[101].stamina == rows[100].stamina and rows[101].node == &"air_first"
			checks["two_steps_per_round"] = rows[53].steps_left == 1 and rows[77].steps_left == 0 and rows[101].steps_left == 0 and rows[SECOND_ROUND+53].steps_left == 1
			# A reset command restarts the session without simulating another combat tick.
			_tap(KEY_R)
			arena._physics_process(DT)
			checks["manual_reset"] = arena.world.world_step == 0 and _steps_left(arena.world.snapshot().actors.player) == 2 and not arena.devices.locked
		"lost_lock":
			goals.append(&"enemy_step")
			expected_jumps.append(54)
			checks["soft_step"] = not rows[53].locked and rows[53].node == &"enemy_step"
		"whiff":
			hit_ids.pop_back()
			expected_steps.pop_back()
		"guard":
			goals = [&"launcher"]
			hit_ids.clear()
			expected_steps.clear()
			checks["blocked"] = blocks == [[17, &"lift"]] and rows.back().target_health == 100
	checks["manual_chain"] = nodes == goals
	checks["hit_order"] = segments == hit_ids and hits.map(func(item: Array) -> int: return item[0]) == expected_steps
	checks["only_requested_steps"] = jump_steps == expected_jumps
	if route in LONG or route in ["first_step", "step_slam", "limit"]:
		var wanted := 2 if route in LONG or route == "limit" else 1
		checks["rise_on_each_reprise"] = reprises.size() == wanted and reprises.all(
				func(hit: Dictionary) -> bool: return hit.rise_m > 0.0 and hit.hit_velocity_y >= 0.0)
	if route in ["early_edge", "delay_edge"]:
		var press := 63 if route == "early_edge" else 64
		checks["decision_on_boundary"] = commits.size() == 4 and commits.back()[0] == press and rows[press-2].frame == press-42
	if route in ["direct_slam", "step_slam", "first_step"] or route in LONG:
		var impact: Dictionary = rows[expected_steps.back()-1]
		checks["slam_moves_down"] = impact.node == &"air_slam" and impact.velocity_y < 0.0 and impact.target_velocity_y < 0.0
		checks["slam_landing_recovery"] = land > impact.step and rows[land-1].node == &"air_land"
	var rejection: String = {"whiff":"required_hit", "far":"out_of_range",
			"height":"height_gap", "grounded":"target_grounded", "limit":"step_limit"}.get(route, "")
	if not rejection.is_empty():
		checks["rejection_cause"] = [102 if route == "limit" else 54, rejection] in decisions
	var gates := {}
	for row: Dictionary in rows:
		if row.button != "Space": continue
		var p: Array = row.position
		var t: Array = row.target_position
		var horizontal := Vector2(p[0]-t[0], p[2]-t[2]).length()
		var vertical := absf(p[1]-t[1])
		var charged: int = rows[row.step-2].stamina - row.stamina
		var prior: Dictionary = rows[row.step-2]
		var offered: bool = prior.feedback.contains("踩敌")
		checks["step_hint_%d" % row.step] = (offered == (row.step in expected_jumps)
				and (not offered or prior.feedback.contains("×%d" % prior.steps_left)))
		gates[str(row.step)] = {"locked":row.locked, "airborne":row.airborne, "target_airborne":row.target_airborne,
				"horizontal":horizontal, "vertical":vertical, "stamina_spent":charged, "node":row.node,
				"previous_hint":prior.feedback, "steps_left":row.steps_left}
		var valid: bool = (row.locked or route == "lost_lock") and row.airborne and row.target_airborne and horizontal <= 1.75 and vertical <= 1.25
		if row.step in expected_jumps:
			checks["permitted_step_%d" % row.step] = valid and charged == 16 and row.node == &"enemy_step"
		else:
			checks["no_invalid_step_cost"] = charged == 0
			match route:
				"whiff", "limit": checks["other_gates_open"] = valid
				"grounded": checks["target_on_ground"] = not row.target_airborne
				"far": checks["target_too_far"] = row.target_airborne and horizontal > 1.75 and vertical < 1.25
				"height": checks["target_too_high"] = row.target_airborne and horizontal < 1.75 and vertical > 1.25
	checks["step_requests_recorded"] = gates.size() == (1 if route in NEGATIVE else (4 if route == "limit" else expected_jumps.size()))
	var passed := not checks.values().has(false)
	for key: String in checks:
		if not checks[key]: failures.append(route + ": " + key)
	results[route] = {"passed":passed, "checks":checks, "buttons":buttons, "commits":commits,
			"hits":hits, "blocks":blocks, "jump_steps":jump_steps, "gates":gates, "step_decisions":decisions,
			"reprise_lift":reprises,
			"health_left":rows.back().target_health, "steps":rows.size(),
			"peak_m":peak, "pause_drift_m":drift, "landed_step":land, "idle_step":idle}
	print(route, " ", passed, " ", commits, " ", hits, " landing ", land, " idle ", idle)
	arena._write(output.path_join(route + ".json"), rows)
	if cases.is_empty():
		arena._write(output.path_join("verification.json"), {"passed":failures.is_empty(),
				"source":"GD-SNG game, 60Hz, keyboard and mouse events through the free air scene",
				"engine":Engine.get_version_info().string, "default_steps_per_route":END_STEP,
				"cases":results, "failures":failures})
		if not failures.is_empty(): printerr(failures)
		quit(0 if failures.is_empty() else 1)
		return
	root.remove_child(arena)
	arena.queue_free()
	arena = null
	_start.call_deferred()

extends Node
## Each route uses the playable courtyard, its real collision bodies and its keyboard/mouse adapter.
const Lab = preload("res://samples/phase5/air/air_lab.gd")
const ROUTES := ["normal", "soft_away", "third_camera", "miss", "guard", "lost_lock", "landed_target", "dead_target",
		"late", "air_whiff", "height", "cancel", "recovery", "continue", "special_land", "continue_second"]
const LANDING := ["recovery", "continue", "special_land"]
const FIRST_LANDING_STEP := 49
const RESTART_STEP := 112
const SECOND_RESTART_STEP := 150
var arena: Lab
var active: Array[String] = []
var route := ""
var destination := ""
var tick := 0
var rows: Array[Dictionary] = []
var outcomes: Dictionary = {}
var failures := PackedStringArray()
var mixed := false
var changed_window := false
var hint_before_chase := ""
var false_prompts: Array[int] = []

func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--evidence-dir="): destination = argument.trim_prefix("--evidence-dir=")
		if argument.begins_with("--air-case="): active.append(argument.trim_prefix("--air-case="))
		if argument == "--air-mixed": mixed = true
		if argument == "--air-window-edited": changed_window = true
	if active.is_empty(): active.assign(ROUTES)
	if destination.is_empty():
		get_tree().quit(2)
		return
	DirAccess.make_dir_recursive_absolute(destination)
	_start()

func _start() -> void:
	tick = 0
	false_prompts.clear()
	rows.clear()
	route = active.pop_front()
	arena = Lab.new()
	var source := load("res://samples/phase5/mixed/fighter.tres") as CDCharacterConfig if mixed else Lab.AirFighter
	var config := source.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as CDCharacterConfig
	if route in LANDING:
		var node := config.graph.node_for(&"air_first")
		node.landing_target = {"recovery":&"land", "continue":&"", "special_land":&"air_land"}[route]
		var probe := node.definition.tracks.back().duplicate(true) as CDBehaviorTrack
		probe.track_id = &"landing_probe"
		probe.start_frame = 11
		probe.end_frame = 12
		node.definition.tracks.append(probe)
	if route == "continue_second":
		config.graph.node_for(&"air_second").landing_target = &""
	if route == "dead_target":
		config.graph.node_for(&"launcher").definition.tracks.back().regions[0].damage = 110
	arena.fighter_config = config
	add_child(arena)
	arena.set_physics_process(false)
	arena.set_process_input(false)
	arena.world.trace_capacity = 8192
	arena.preset = 1 if route == "guard" else 0
	if route == "miss":
		arena.space.teleport(&"rival", arena.RIVAL_START + Vector3.RIGHT * 3.0, Vector3.LEFT)
	elif route == "height":
		arena.space.teleport(&"rival", arena.RIVAL_START + Vector3.UP * 5.0, Vector3.LEFT)

func _key(code: Key) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.physical_keycode = code
	for down: bool in [true, false]:
		key.pressed = down
		arena._input(key)

func _attack() -> void:
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	if route == "soft_away" and tick > 4:
		button.position = Vector2(10, 10)
	else:
		button.position = arena.camera.unproject_position(arena.space.bodies[&"rival"].position + Vector3.UP)
	for down: bool in [true, false]:
		button.pressed = down
		arena._input(button)

func _physics_process(_delta: float) -> void:
	if arena == null: return
	tick += 1
	if tick == 2 and route != "soft_away":
		_key(KEY_Q)
		if route == "third_camera": _key(KEY_C)
	if tick == 4: _attack()
	if tick == 24:
		if route == "soft_away":
			var motion := InputEventMouseMotion.new()
			motion.position = Vector2(10, 10)
			arena._input(motion)
		if route == "lost_lock": _key(KEY_Q)
		if route == "landed_target": arena.space.teleport(&"rival", arena.RIVAL_START, Vector3.LEFT)
	if tick == (58 if route == "late" else 26): _key(KEY_E)
	if route in LANDING:
		if tick == 38 or tick == RESTART_STEP: _attack()
		if tick == FIRST_LANDING_STEP:
			# Leave the default node and the complete approach untouched. Bring
			# the pair down for the paired frame-10/frame-11 attack probes.
			arena.space.teleport(&"rival", arena.RIVAL_START, Vector3.LEFT)
			var body := arena.space.bodies[&"player"]
			body.position.y = 0.04
			body.force_update_transform()
			arena.space.set_velocity(&"player", Vector3.DOWN * 4)
	elif route in ["normal", "soft_away", "third_camera", "air_whiff", "cancel", "continue_second"]:
		if tick == 38: _attack()
		if tick == 44 and route == "air_whiff":
			arena.space.teleport(&"rival", arena.RIVAL_START + Vector3.RIGHT * 4, Vector3.LEFT)
		if tick == 64:
			if route == "cancel": _key(KEY_SHIFT)
			else: _attack()
		if tick == SECOND_RESTART_STEP and route == "continue_second": _attack()
	arena._physics_process(1.0 / 60.0)
	var hint := arena.hud.feedback.text
	if tick == 25: hint_before_chase = hint
	if hint.contains("E 追击") and (route in ["guard", "miss", "height", "dead_target"] or
			(route == "landed_target" and tick >= 24) or (route == "late" and tick >= 58)):
		false_prompts.append(tick)
	var states: Dictionary = arena.world.snapshot().actors
	rows.append({"step":tick, "actors":states, "events":arena.world._events.duplicate(true),
			"player_airborne":not arena.world._actors[&"player"].grounded, "rival_airborne":not arena.world._actors[&"rival"].grounded})
	if tick == 165: _finish()

func _expect(ok: bool, description: String) -> void:
	if not ok: failures.append(route + ": " + description)

func _expect_control_restored(restart: int) -> void:
	var prior: Dictionary = rows[restart - 2]
	_expect(prior.actors.player.behavior == &"idle" and not prior.player_airborne, "再次操作前站在地面并回到默认行为")
	_expect(rows[restart - 1].actors.player.behavior == &"launcher", "恢复后能再次按键起招")

func _finish() -> void:
	var hits: Array = []
	var commits: Array = []
	var airborne := false
	var first_execution: int = rows[FIRST_LANDING_STEP - 2].actors.player.execution if route in LANDING else 0
	var landing_step := 0
	var event_on_landing := false
	var next_segment := false
	for row: Dictionary in rows:
		airborne = airborne or (row.player_airborne and row.rival_airborne)
		for event: Dictionary in row.events:
			if event.kind == "hit" and event.actor == &"rival": hits.append(event.id)
			if event.kind == "input_consume" and event.actor == &"player": commits.append(event.rule)
			if row.step == FIRST_LANDING_STEP and event.kind == "event" and event.id == &"first_swing" and event.frame == 10:
				event_on_landing = true
			if event.kind == "attack" and event.id == &"landing_probe" and event.execution == first_execution and event.frame == 11:
				next_segment = true
	if route in LANDING:
		landing_step = FIRST_LANDING_STEP
		var landed: Dictionary = rows[landing_step - 1]
		_expect(rows[landing_step - 2].player_airborne and not landed.player_airborne, "第 10 行为帧触地")
		_expect(event_on_landing and landed.events.any(func(event: Dictionary) -> bool:
			return event.kind == "hit" and event.id == &"first_cut" and event.actor == &"rival"), "触地帧的事件与命中")
		_expect(next_segment == (route == "continue"), "后续段按落地策略执行")
		_expect((landed.actors.player.execution == first_execution) == (route == "continue"), "落地后实例归属")
		_expect(landed.actors.player.behavior == {"recovery":&"land", "continue":&"air_first", "special_land":&"air_land"}[route], "落地去向")
		_expect_control_restored(RESTART_STEP)
		_expect(commits == [&"launch", &"chase", &"first", &"launch"], "落地后只提交明确输入的起招")
	elif route == "continue_second":
		_expect(commits == [&"launch", &"chase", &"first", &"second", &"launch"], "空中二刀续招后再次起招")
		for row: Dictionary in rows:
			if row.actors.player.behavior == &"air_second" and not row.player_airborne and landing_step == 0:
				landing_step = row.step
			if row.actors.player.behavior == &"fall" and not row.player_airborne:
				_expect(false, "已接地不进入下落循环")
				break
		_expect(landing_step > 0, "空中二刀触地后保留剩余帧")
		_expect_control_restored(SECOND_RESTART_STEP)
	elif route == "lost_lock":
		_expect(not arena.devices.locked and commits == [&"launch", &"chase"], "解除手动锁定后追击挑空目标，不恢复手动锁定")
		_expect(airborne and hits == [&"lift"] and rows.back().actors.player.stamina == 96, "软锁定追击离地且不额外造成伤害")
	elif route in ["normal", "soft_away", "third_camera", "air_whiff", "cancel"]:
		if route == "soft_away": _expect(not arena.devices.locked, "追击后不改变手动锁定状态")
		var last := &"cancel" if route == "cancel" else &"second"
		var denied := changed_window and last == &"second"
		var expected_commits: Array = [&"launch", &"chase", &"first"] if denied else [&"launch", &"chase", &"first", last]
		_expect(commits == expected_commits, "各自独立输入提交")
		_expect(airborne, "双人离地")
		var expected_hits: Array = [&"lift"] if route == "air_whiff" else ([&"lift", &"first_cut"] if route == "cancel" or denied else [&"lift", &"first_cut", &"second_cut"])
		_expect(hits == expected_hits, "各段命中清单")
		_expect(rows.back().actors.player.behavior == &"idle" and not rows.back().player_airborne, "恢复到默认行为")
	else:
		_expect(&"chase" not in commits and rows.back().actors.player.stamina == 100, "追击落选免消费及扣费")
		if route in ["miss", "height", "guard"]: _expect(&"lift" not in hits, "挑空段未造成伤害")
	var trace := arena.world.trace_report()
	var reasons: Dictionary = {}
	for item: Dictionary in trace.records:
		if item.rule == &"chase" and item.reason == "air_chase_target":
			var result: Dictionary = item.result
			reasons[result.reason] = true
		elif item.rule == &"chase" and item.phase == "candidate":
			reasons[item.reason] = true
	var required_reason := String({"miss":"required_hit", "height":"required_hit", "guard":"required_hit",
			"landed_target":"target_grounded", "dead_target":"target_invalid"}.get(route, ""))
	if not required_reason.is_empty(): _expect(reasons.has(required_reason), required_reason)
	var expected_hint: String = {"guard":"挑空被格挡，无法追击", "miss":"挑空未命中", "height":"挑空未命中",
			"dead_target":"目标已失效", "lost_lock":"E 追击 · 软锁定", "soft_away":"E 追击 · 软锁定", "landed_target":"目标已落地"}.get(route, "E 追击")
	_expect(hint_before_chase == expected_hint, "第 25 步提示，实际为 " + hint_before_chase)
	_expect(false_prompts.is_empty(), "无效追击提示 " + str(false_prompts))
	outcomes[route] = {"commits":commits, "hits":hits, "both_airborne":airborne, "reasons":reasons,
		"hint_step_25":hint_before_chase, "false_prompts":false_prompts.duplicate(),
		"final":rows.back().actors, "landing_step":landing_step, "entered_execution":first_execution}
	arena._write(destination.path_join(route+".json"), rows)
	arena._write(destination.path_join(route+"-trace.json"), trace)
	if active.is_empty():
		var conflicts := preload("rule_edges.gd").new().run()
		_expect(conflicts.passed, "三角色固定步冲突")
		arena._write(destination.path_join("three-actor.json"), conflicts)
		if outcomes.has("third_camera") and outcomes.has("normal"):
			_expect(outcomes.third_camera == outcomes.normal, "两机位战斗摘要一致")
			var top: Array = JSON.parse_string(FileAccess.get_file_as_string(destination.path_join("normal.json")))
			var shoulder: Array = JSON.parse_string(FileAccess.get_file_as_string(destination.path_join("third_camera.json")))
			_expect(top == shoulder, "两机位固定步状态与事件一致")
		arena._write(destination.path_join("air-results.json"), {"passed":failures.is_empty(), "failures":failures, "routes":outcomes,
				"source":"Godot keyboard/mouse events, actual arena bodies, fixed world steps"})
		get_tree().quit(0 if failures.is_empty() else 1)
	else:
		remove_child(arena)
		arena.queue_free()
		arena = null
		_start.call_deferred()

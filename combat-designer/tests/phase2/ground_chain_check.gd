extends Node
## Exercise the ordinary three-hit chain through the shipping input adapter.
const Arena = preload("res://samples/phase2/arena.gd")
const ArenaScene = preload("res://samples/phase2/arena.tscn")
const ACTIONS := [&"light_attack", &"light_follow", &"light_third"]
const SEGMENTS := [&"strike_a", &"follow_cut", &"third_cut"]
const DAMAGE := [8, 13, 18]
const THIRD_CLIP := &"1H_Melee_Attack_Slice_Diagonal"

var arena: Arena
var checks: Array[Dictionary] = []

func _ready() -> void:
	arena = ArenaScene.instantiate() as Arena
	add_child(arena)
	arena.set_process_input(false)
	arena.set_physics_process(false)
	arena.debug = true
	arena.overlay.hide()
	_run.call_deferred()

func _run() -> void:
	await _case("mouse_hold_through_idle", [4], 1, false, false, 108)
	await _case("two_clicks", [4, 46], 2)
	await _case("three_clicks", [4, 46, 84], 3)
	await _case("three_gamepad_presses", [4, 46, 84], 3, true)
	await _case("whiff_can_chain", [4, 46, 84], 3, false, true)
	await _case("same_batch_only_one_follow", [4, 46, 46], 2)
	await _case("third_press_too_early", [4, 46, 56], 2)
	await _case("fourth_press_during_finisher", [4, 46, 84, 124], 3)
	await _case("fresh_press_after_finisher_starts_new_chain", [4, 46, 84, 159], 4)
	await _special(false)
	await _special(true)
	var passed := checks.all(func(item: Dictionary) -> bool: return item.passed)
	var path := "user://ground-chain-check"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--evidence-dir="): path = arg.trim_prefix("--evidence-dir=")
	path = ProjectSettings.globalize_path(path)
	DirAccess.make_dir_recursive_absolute(path)
	var file := FileAccess.open(path.path_join("ground-chain.json"), FileAccess.WRITE)
	if file == null:
		push_error("Cannot write ground-chain evidence")
		get_tree().quit(2)
		return
	file.store_line(JSON.stringify({"passed":passed, "checks":checks, "physics_hz":60,
			"input":"constructed Godot mouse and gamepad button events into the normal arena",
			"executable":OS.get_executable_path(), "editor_build":OS.has_feature("editor")}, "\t"))
	file.close()
	print("Ground chain checks: ", "PASS" if passed else "FAIL", " (", checks.size(), " cases)")
	get_tree().quit(0 if passed else 1)

func _button(down: bool, gamepad: bool) -> void:
	if gamepad:
		var button := InputEventJoypadButton.new()
		button.device = 0
		button.button_index = JOY_BUTTON_X
		button.pressed = down
		arena._input(button)
	else:
		var foe: Node3D = arena.space.bodies[&"rival"]
		var click := InputEventMouseButton.new()
		click.position = arena.camera.unproject_position(foe.position + Vector3.UP * 0.9).round()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = down
		arena._input(click)

func _reset_case(whiff: bool) -> void:
	arena._restart()
	if whiff:
		var body: CharacterBody3D = arena.space.bodies[&"player"]
		var foe: CharacterBody3D = arena.space.bodies[&"rival"]
		var away := (foe.position - body.position).normalized()
		arena.space.teleport(&"rival", foe.position + away * 3.0, -away)

func _case(label: String, clicks: Array, expected_count: int, gamepad := false,
		whiff := false, release_hold := 0) -> void:
	_reset_case(whiff)
	var body: CharacterBody3D = arena.space.bodies[&"player"]
	if gamepad:
		var lock := InputEventJoypadButton.new()
		lock.device = 0
		lock.button_index = JOY_BUTTON_RIGHT_STICK
		lock.pressed = true
		arena._input(lock)
		lock.pressed = false
		arena._input(lock)
	var view := arena.views[&"player"]
	var swings: Array = []
	var segments: Array = []
	var damage: Array = []
	var presses: Array = []
	var consumed: Array = []
	var commits: Array = []
	var invalidated: Array = []
	var expired: Array = []
	var swing_steps: Array = []
	var settled_health: Array = []
	var third_poses: Array = []
	var third_active: Array = []
	var crossings: Array = []
	var previous_tip := Vector3.ZERO
	var previous_time := -1.0
	var correct_pose := true
	var blade_error_m := 0.0
	var active_travel_m := 0.0
	var idle_step := 0
	for step in range(1, 225 if expected_count == 4 else 166):
		await get_tree().physics_frame
		for repeat in clicks.count(step):
			_button(true, gamepad)
			if release_hold == 0: _button(false, gamepad)
		if step == release_hold: _button(false, gamepad)
		arena._physics_process(1.0 / 60.0)
		for event: Dictionary in arena.world._events:
			if event.actor == &"rival" and event.kind == "hit" and event.source == &"player":
				segments.append(event.id)
				damage.append(event.damage)
				settled_health.append(arena.world.values.health(&"rival"))
			if event.actor != &"player": continue
			match event.kind:
				"input":
					if event.id == &"attack" and event.pressed: presses.append(event.input_id)
				"input_consume":
					consumed.append(event.input_id)
					commits.append(event.frame)
				"input_invalid":
					if event.reason == "same_batch": invalidated.append(event.input_id)
				"input_expire":
					expired.append(event.input_id)
				"event":
					if event.id == &"swing":
						swings.append(event.behavior)
						swing_steps.append(step)
				"enter":
					if event.id == &"idle": idle_step = step
				"frame":
					if event.id != &"light_third": continue
					var pose := view.animation_state()
					var marks := view.motion_landmarks()
					var tip := body.to_local(marks.sword_tip)
					correct_pose = correct_pose and pose.clip == THIRD_CLIP and pose.time > previous_time
					third_poses.append(event.frame)
					if event.frame > 0 and previous_tip.x < 0 and tip.x >= 0:
						crossings.append(event.frame)
					for shape: Dictionary in arena.space.debug_shapes:
						if shape.kind != "attack" or shape.actor != &"player": continue
						var closest := Geometry3D.get_closest_point_to_segment(shape.pos, marks.sword_hand, marks.sword_tip)
						blade_error_m = maxf(blade_error_m, closest.distance_to(shape.pos) - float(shape.radius))
						if not third_active.is_empty(): active_travel_m += tip.distance_to(previous_tip)
						third_active.append(event.frame)
					previous_time = pose.time
					previous_tip = tip
	var expected_actions := ACTIONS.slice(0, expected_count)
	var expected_hits := [] if whiff else SEGMENTS.slice(0, expected_count)
	var expected_damage := [] if whiff else DAMAGE.slice(0, expected_count)
	if expected_count == 4:
		expected_actions.append(ACTIONS[0])
		expected_hits.append(SEGMENTS[0])
		expected_damage.append(DAMAGE[0])
	var passed := swings == expected_actions and segments == expected_hits and damage == expected_damage
	passed = passed and consumed == presses.slice(0, expected_count) and presses.size() == clicks.size()
	passed = passed and idle_step > 0 and arena.world.snapshot().actors[&"player"].behavior == &"idle"
	if release_hold > 0: passed = passed and release_hold > idle_step
	if label == "same_batch_only_one_follow": passed = passed and invalidated.has(presses.back())
	if label in ["third_press_too_early", "fourth_press_during_finisher"]:
		passed = passed and expired.has(presses.back())
	if expected_count >= 2: passed = passed and int(commits[1]) in range(37, 54)
	if expected_count >= 3:
		passed = passed and int(commits[2]) in range(31, 46)
		passed = passed and correct_pose and third_poses == range(62) and third_active == range(20, 27)
		passed = passed and crossings.size() == 1 and int(crossings[0]) in third_active
		passed = passed and blade_error_m <= 0.0001 and active_travel_m > 0.8
	if expected_count == 4: passed = passed and commits[3] == 0
	checks.append({"case":label, "passed":passed, "presses":presses, "consumed":consumed,
			"invalid_same_batch":invalidated, "expired":expired, "commit_source_frames":commits,
			"behaviors_at_swing":swings, "swing_steps":swing_steps, "damage":damage,
			"opponent_health_after_hits":settled_health, "returned_to_idle_at_step":idle_step,
			"third_clip_correct_and_increasing":correct_pose, "third_pose_samples":third_poses.size(),
			"third_active_frames":third_active, "third_forward_cut_crossings":crossings,
			"third_blade_distance_outside_zone_m":blade_error_m, "third_active_tip_travel_m":active_travel_m})

func _special(whiff: bool) -> void:
	_reset_case(whiff)
	var consumed: Array = []
	var swings: Array = []
	var health_after_hits: Array = []
	var missing_first_hit := false
	for step in range(1, 103):
		await get_tree().physics_frame
		if step == 4:
			_button(true, false)
			_button(false, false)
		if step == 46:
			var key := InputEventKey.new()
			key.physical_keycode = KEY_E
			key.pressed = true
			arena._input(key)
			key.pressed = false
			arena._input(key)
		arena._physics_process(1.0 / 60.0)
		for event: Dictionary in arena.world._events:
			if event.actor == &"rival" and event.kind == "hit" and event.source == &"player":
				health_after_hits.append(arena.world.values.health(&"rival"))
			if event.actor != &"player": continue
			match event.kind:
				"input_consume": consumed.append(event.id)
				"event":
					if event.id == &"swing": swings.append(event.behavior)
				"request_rejected":
					if event.id == &"finisher" and event.reason == "required_hit": missing_first_hit = true
	var stamina := arena.world.values.stamina(&"player")
	var expected_inputs := [&"attack"] if whiff else [&"attack", &"special"]
	var expected_swings := [&"light_attack"] if whiff else [&"light_attack", &"special"]
	var passed := consumed == expected_inputs and swings == expected_swings
	passed = passed and stamina == (100 if whiff else 96) and missing_first_hit == whiff
	passed = passed and health_after_hits == ([] if whiff else [92, 72])
	passed = passed and arena.world.snapshot().actors[&"player"].behavior == &"idle"
	checks.append({"case":"special_after_whiff" if whiff else "special_branch_after_first_hit",
			"passed":passed, "consumed":consumed, "behaviors_at_swing":swings,
			"rejected_for_missing_hit":missing_first_hit, "stamina":stamina, "opponent_health_after_hits":health_after_hits})

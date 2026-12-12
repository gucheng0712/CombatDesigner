extends SceneTree
## --headless (--path combat-designer | --main-pack <candidate.pck>) --script <script> -- --out=<folder>
const World = preload("res://addons/combat_designer/world.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Fixture = preload("res://tests/phase2/collision_fixture.gd")
const AirLab = preload("res://samples/phase5/air/air_lab.gd")
const EPS := 0.0001


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
	if out.is_empty() or DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(2)
		return
	if not "air_hold_frames" in World.Definition.new():
		printerr("This package predates the air controls.")
		quit(2)
		return
	var cases := {}
	var checks := {}
	for name: String in ["hold", "disabled", "flat", "diagonal", "held_assist", "no_assist", "close", "wall", "low_wall",
			"out_of_range", "too_high", "grounded", "dead", "missing",
			"thaw_after_landing", "thaw_after_loss", "thaw_after_window", "thaw_after_exit"]:
		cases[name] = await _motion(name)
		checks[name] = cases[name].get("passed", false)
	for name: String in ["pursuit", "no_lift", "no_float", "short_float", "freeze_at_apex", "blocked", "frozen_lift"]:
		cases[name] = await _launcher(name)
	var base: Dictionary = cases.pursuit
	var stopped: Dictionary = cases.freeze_at_apex
	var thaw: Dictionary = cases.frozen_lift
	var duration: int = base.float_frames
	checks.chase = base.target == &"rival" and not base.manual_lock and base.lift > 0
	checks.once = base.vy.size() == 12 and cases.no_lift.vy.size() == 12
	if checks.once:
		for i in 12:
			var difference: float = base.vy[i] - cases.no_lift.vy[i]
			checks.once = checks.once and absf(difference - (0.0 if i == 0 else float(base.lift))) < EPS
	checks.damage = base.hits == 1 and base.health == 92 and cases.no_lift.health == base.health
	checks.frozen_lift = thaw.vy.slice(0, 2) == [base.vy[0], base.vy[0]] and \
			thaw.vy.slice(2) == base.vy.slice(0, 10) and thaw.landed == base.landed + 2 and \
			thaw.health == base.health and thaw.hits == base.hits
	checks.float = duration > 0 and base.held.size() == duration and base.flat and base.fell
	# Zeroing residual upward velocity at the apex also changes the descent by a fraction
	# of a step. Compare two nonzero settings to isolate just the configured duration.
	checks.no_float = cases.no_float.held.is_empty() and cases.no_float.landed > 0 and \
			cases.no_float.landed < base.landed and base.vy == cases.no_float.vy
	checks.short_float = cases.short_float.held.size() == 2 and cases.short_float.flat and \
			base.landed == cases.short_float.landed + duration - 2
	checks.freeze_at_apex = stopped.held.size() == duration and stopped.flat and stopped.fell and \
			stopped.landed == base.landed + 2
	checks.blocked = cases.blocked.blocks == 1 and cases.blocked.target == &"" and cases.blocked.held.is_empty() and \
			cases.blocked.hits == 0 and cases.blocked.landed == -1
	var passed := not checks.values().has(false)
	var file := FileAccess.open(out.path_join("controls.json"), FileAccess.WRITE)
	if file == null:
		quit(2)
		return
	file.store_string(JSON.stringify({"engine":Engine.get_version_info().string, "passed":passed,
			"checks":checks, "cases":cases}, "  ") + "\n")
	file.close()
	print("air controls ", checks)
	quit(int(not passed))


## Isolate the correction from any motion curve, controller input or jump impulse.
func _motion(name: String) -> Dictionary:
	var scene := Node3D.new()
	root.add_child(scene)
	Fixture.floor_body(scene)
	var origin := Vector3.UP * 3.0
	var gap := Vector3(2, 0, 0)
	match name:
		"wall": Fixture.wall(scene, origin + Vector3(1, 0.8, 0), Vector3(0.08, 3, 2))
		"low_wall": Fixture.wall(scene, origin + Vector3(0.55, 0.22, 0), Vector3(0.08, 0.44, 2))
		"diagonal", "held_assist": gap.y = 1.0
		"close": gap.x = 1.08
		"out_of_range": gap.x = 2.41
		"too_high": gap.y = 3.61
		"grounded": gap.y = -3.0
	var body := Fixture.actor(scene, origin)
	var rival := Fixture.actor(scene, origin + gap)
	await physics_frame
	await physics_frame
	var space := Space.new()
	space.register_actor(&"player", body)
	space.register_actor(&"rival", rival)
	var world := World.new()
	world.spatial_step = space.advance
	var hold := name in ["hold", "disabled"]
	var reject := name in ["wall", "out_of_range", "too_high", "grounded", "dead", "missing"]
	var pending := name.begins_with("thaw_after_")
	for id: StringName in [&"player", &"rival"]:
		var action := World.Definition.new()
		action.behavior_id = id
		action.frame_count = 20
		action.loop = true
		action.gravity_scale = 0.0
		if id == &"player":
			if hold:
				body.velocity = Vector3(2, 4, 0)
				action.gravity_scale = 1.0
				action.air_hold_start = 2
				action.air_hold_frames = 3 if name == "hold" else 0
			else:
				action.assist_frames = 0 if name == "no_assist" else 6
				action.assist_speed = 3.0
				action.chase_lift = 1.0 if reject or pending else 0.0
				if name == "held_assist":
					action.air_hold_frames = 6
					body.velocity.y = -4.0
				if name == "thaw_after_exit":
					action.frame_count = 3
					action.assist_frames = 3
					action.loop = false
					action.end_behavior = &"rival"
		world.add_behavior(action)
		world.add_actor(id, id, 100, 100, id, id)
	var actor: World.Actor = world._actors.player
	if not hold:
		actor.motion_target = &"missing" if name == "missing" else &"rival"
	world._actors.rival.defeated = name == "dead"
	if pending: world._actors.rival.freeze = 8 if name == "thaw_after_window" else 3
	var passed := true
	var samples: Array[Dictionary] = []
	var expected := origin
	var vy := body.velocity.y
	for n in range(1, 11):
		if n == 4: actor.freeze = 2
		if n == 3 and name == "out_of_range":
			space.teleport(&"rival", origin + Vector3(2, 0, 0))
		if n == 3 and name == "thaw_after_landing":
			space.teleport(&"rival", Vector3(2, 0, 0))
		if n == 3 and name == "thaw_after_loss":
			world._actors.rival.defeated = true
		var prior := body.position
		world.step()
		var delta := body.position - prior
		var paused := n in [4, 5]
		var frame := n - 1 - clampi(n - 4, 0, 2)
		passed = passed and space.faults.is_empty() and actor.frozen_this_step == paused
		if pending:
			passed = passed and rival.velocity.y <= 0
			if n == 1: passed = passed and body.position.x > 0 and actor.motion_target == &"rival"
			if n > 3 and name != "thaw_after_window":
				passed = passed and actor.motion_target.is_empty() and delta.is_zero_approx()
		if paused:
			passed = passed and delta.is_zero_approx()
		elif hold:
			vy = 0.0 if name == "hold" and frame in [2, 3, 4] else vy - Space.GRAVITY * Space.DT
			expected += Vector3(2, vy, 0) * Space.DT
			passed = passed and expected.distance_to(body.position) < EPS and absf(vy - body.velocity.y) < EPS
		elif reject:
			passed = passed and actor.motion_target.is_empty() and delta.is_zero_approx() and rival.velocity.y <= 0
		else:
			passed = passed and delta.length() <= 3.0 * Space.DT + EPS
			if frame >= 6: passed = passed and delta.is_zero_approx()
		samples.append({"step":n, "frame":actor.frame, "x":body.position.x, "y":body.position.y,
				"vy":body.velocity.y, "target":actor.motion_target, "rival_vy":rival.velocity.y})
	match name:
		"flat", "held_assist": passed = passed and body.position.distance_to(origin + Vector3.RIGHT * 0.3) < EPS
		"no_assist": passed = passed and body.position.is_equal_approx(origin)
		"diagonal": passed = passed and body.position.x > 0.2 and body.position.y > 3.2
		"close": passed = passed and absf(body.position.x - 0.02) < EPS
		"low_wall": passed = passed and body.position.x > 0.1 and body.position.x < 0.20
		"thaw_after_exit": passed = passed and actor.behavior.behavior_id == &"rival"
		"thaw_after_window": passed = passed and absf(body.position.x - 0.3) < EPS
	scene.free()
	return {"passed":passed, "samples":samples}


## Drive the real unlocked launcher and E transition. Only the indicated property changes between trials.
func _launcher(name: String) -> Dictionary:
	var lab := AirLab.new()
	var cfg := AirLab.AirFighter.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as World.Config
	var launcher := cfg.graph.node_for(&"launcher").definition
	var chase := cfg.graph.node_for(&"pursuit").definition
	if name == "no_lift": chase.chase_lift = 0.0
	if name == "no_float": launcher.target_float_frames = 0
	if name == "short_float": launcher.target_float_frames = 2
	lab.fighter_config = cfg
	root.add_child(lab)
	lab.set_physics_process(false)
	lab.set_process_input(false)
	await physics_frame
	await physics_frame
	if name == "blocked": lab.preset = 1
	var result := {"lift":chase.chase_lift, "float_frames":launcher.target_float_frames,
			"vy":[], "held":[], "flat":true, "fell":false, "landed":-1, "hits":0, "blocks":0}
	var target: World.Actor = lab.world._actors.rival
	for n in range(1, 131):
		if n == 4:
			var mouse := InputEventMouseButton.new()
			mouse.button_index = MOUSE_BUTTON_LEFT
			mouse.position = lab.camera.unproject_position(lab.space.bodies.rival.position + Vector3.UP)
			for down: bool in [true, false]:
				mouse.pressed = down
				lab._input(mouse)
		if n == 26:
			var key := InputEventKey.new()
			key.keycode = KEY_E
			key.physical_keycode = KEY_E
			for down: bool in [true, false]:
				key.pressed = down
				lab._input(key)
		var prior := target.position.y
		lab._physics_process(Space.DT)
		if n == 26:
			result.target = lab.world._actors.player.motion_target
			result.manual_lock = lab.devices.locked
			if name == "frozen_lift": target.freeze = 2
		if n >= 26 and n < 38: result.vy.append(target.velocity.y)
		for event: Dictionary in lab.world._events:
			if event.kind == "hit" and event.actor == &"rival": result.hits += 1
			if event.kind == "block" and event.actor == &"rival": result.blocks += 1
		if target.just_landed: result.landed = n
		if not target.grounded and is_zero_approx(target.velocity.y) and not target.frozen_this_step:
			result.held.append(n)
			result.flat = result.flat and absf(target.position.y - prior) < EPS
			if name == "freeze_at_apex" and result.held.size() == 1: target.freeze = 2
		if not result.held.is_empty() and target.velocity.y < 0: result.fell = true
	result.health = lab.world.values.health(&"rival")
	lab.free()
	return result

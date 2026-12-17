extends SceneTree
## Run the actual trial and its editor pause/trace path. All edited attack
## profiles are in-memory copies and no user settings or traces are written.
const Match := preload("res://samples/freestyle/flow_match.gd")
const Camera := preload("res://samples/freestyle/flow_camera.gd")
const Impulse := preload("res://addons/combat_designer/camera_impulse.gd")
const HERO := Match.HERO
const ELITE := Match.Duel.ID
var checks := 0
var failures := 0
var trial := Fixture.new()
var cam: Camera
var game: Match


class Fixture extends "res://samples/freestyle/test_trial.gd":
	func _resolve_selection() -> String:
		_selection = BLADE_CONFIG
		return ""

	func _save_trace() -> void:
		pass


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:return
	failures += 1
	printerr("FAIL camera ", label, " at ", game.world.world_step)


func press(code: Key) -> void:
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = code
	trial._input(event)


func tick(count := 1) -> void:
	for i in count:trial._physics_process(1./60.)


func reset(mode: int, opening := &"", demo := false) -> void:
	game.trial_opening = opening
	trial._paused = false
	trial._reset(mode, demo)
	await physics_frame


# Measure the rendered displacement independently of the animation sampler.
func shift() -> Vector2:
	var delta := cam.base.global_position - trial.camera.global_position
	var axes := cam.base.global_basis
	return Vector2(delta.dot(axes.x), -delta.dot(axes.y)) * 100. / trial.camera.size


func close_to(value: float, expected: float) -> bool:
	return absf(value - expected) < .0001


func defence() -> void:
	await reset(Match.DUEL, &"flurry")
	game.guard_held = true
	game.queue(&"guard")
	tick(20)
	var guard := shift()
	check(close_to(guard.length(), .2), "block strength")
	game.guard_held = false
	tick(22)
	game.queue(&"guard")
	tick(11)
	var parry := shift()
	check(close_to(parry.length(), .75) and guard.normalized().dot(parry.normalized()) < -.99, "parry reverses push")
	var trace := trial._trace_report()
	for phase in ["contact","exchange"]:
		var rows: Array = trace.records.filter(func(r):return r.actor == ELITE and r.phase == phase and r.get("camera_fired", false))
		check(rows.map(func(r):return r.world_step) == [20,53], "two distinct punches in " + phase)
	press(KEY_F6)
	tick(8)
	check(parry.is_equal_approx(shift()), "F6 freezes pulse")
	press(KEY_F7)
	tick(3)
	check(game.world.world_step == 54 and close_to(shift().length(), .75 * .35), "F7 advances by one")
	press(KEY_F6)
	press(KEY_R)
	check(shift().is_zero_approx() and cam.base.size == trial.camera.size, "R clears pulse")
	tick(11)
	game.queue(&"guard")
	tick(50)
	check(game.duel.previous == &"parry" and game.world.values.health(HERO) == 100, "first punch parried")
	trace = trial._trace_report()
	check(trace.records.filter(func(r):return r.phase == "exchange" and r.get("camera_fired", false)).size() == 1, "no ghost second punch")


func landings() -> void:
	await reset(Match.DUEL, &"leap")
	tick(53)
	var slam := shift()
	check(slam.y > .999 and absf(slam.x) < .001, "downward hit replaces landing")
	tick(2)
	check(close_to(shift().y, Impulse.sample(2,10).x), "freeze never replays landing")
	# The duel stops advancing the world once the result has settled.
	game.duel.result = &"win"
	tick(8)
	check(game.world.world_step == 55 and shift().is_zero_approx(), "pulse clears in settled world")
	await reset(Match.DUEL, &"leap")
	tick(35)
	game.queue(&"dodge")
	tick(18)
	check(close_to(shift().y, .2) and game.world.values.health(HERO) == 100, "miss has only ground feedback")
	tick(4)
	check(shift().is_zero_approx(), "landing returns to rest")
	await reset(Match.DUEL, &"leap")
	tick(31)
	game.space.teleport(HERO, Vector3(-5,0,0))
	tick(22)
	check(close_to(shift().y, .2), "empty contact at first active tick")
	game.space.teleport(HERO, game.duel.landing + Vector3.LEFT * .7)
	tick()
	check(close_to(shift().y, 1.) and game.world.values.health(HERO) == 80, "delayed contact replaces aftershock")


func missed_slashes() -> void:
	await reset(0)
	game.world.values.commit(HERO, Match.CHARGE, 0)
	game.queue(&"burst")
	tick()
	# Move the dummy clear of the already locked path in both directions.
	game.space.teleport(game.targets[0], Vector3(4,0,5))
	var peak := 0.
	for i in 68:
		if i == 37:game.queue(&"burst")
		tick()
		peak = maxf(peak, shift().length())
	check(game.action == &"final" and game._hits == 0, "two whiffs")
	check(peak == 0., "no pre-emptive shock on either wake")


func manual(mode: int) -> Array:
	cam.level = mode
	await reset(1)
	trial._locked = true
	press(KEY_Q)
	game.space.teleport(HERO, Vector3.ZERO)
	game.space.teleport(game.targets[0], Vector3(-.7,0,-1.5))
	game.space.teleport(game.targets[1], Vector3(.7,0,-1.5))
	trial._camera()
	var records := []
	var peak := 0.
	# Use a fixed pixel close to the bisector of the two nearest targets.
	var pointer := cam.base.unproject_position(Vector3(.0001, 0., -1.5))
	game.queue(&"attack")
	for i in 23:
		var aim := trial._aim(pointer)
		var direction := trial._screen_move(Vector3(1,0,0))
		game.advance(Vector3.ZERO, aim)
		trial._camera()
		peak = maxf(peak, shift().length())
		records.append([aim, direction, game.target, game._hits, game.world.values.health(game.targets[1])])
	check(not trial._locked and records[0][2] == game.targets[1] and game._hits > 0, "mouse aims across divider")
	check(close_to(peak, [0., .14, .35][mode]), "display strength level " + str(mode))
	return records


func crowd() -> void:
	cam.level = 2
	await reset(1, &"", true)
	tick(410)
	var trace := trial._trace_report()
	for name in [&"burst", &"final"]:
		var hits: Array = trace.records.filter(func(r):return r.phase == "contact" and r.source == name and r.reason == "hit")
		check(hits.size() > 1 and hits.front().world_step != hits.back().world_step, "staggered targets " + name)
		check(hits.filter(func(r):return r.get("camera_fired", false)).size() == 1, "one pulse per " + name)
		check(hits.all(func(r):return r.has("camera_reason")), "trace explains suppression " + name)


func finisher() -> void:
	for zoom in [false, true]:
		if zoom:press(KEY_F3)
		check(cam.final_zoom == zoom, "F3 toggles only the optional finisher push-in")
		await reset(0, &"", true)
		for i in 400:
			tick()
			if game.action == &"final" and game.report.events.any(func(r):return r.kind == "hit"):break
		var first := shift()
		check(close_to(first.length(), 1.2) and trial.camera.size == cam.base.size, "peak at contact")
		tick()
		check(close_to(trial.camera.size / cam.base.size, .982 if zoom else 1.), "opt-in push-in")
		tick(3)
		check((shift() + first * .3).length() < .0001, "reverse at age 4")
		tick(8)
		check(shift().is_zero_approx() and trial.camera.size == cam.base.size, "return at age 12")
	press(KEY_F3)


func custom_profile() -> void:
	var role := Match.ELITE.duplicate() as CDCharacterConfig
	role.graph = Match.ELITE.graph.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL)
	var node := role.graph.node_for(&"flurry")
	node.definition = node.definition.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL)
	var region := node.definition.attack_for(&"flurry_right").regions[0] as CDAttackRegion
	var config := Impulse.new()
	config.direction = Impulse.Direction.UP
	config.strength = 1.1
	config.steps = 8
	config.zoom = 1.
	region.camera_impulse = config
	game.elite_config = role
	await reset(Match.DUEL, &"flurry")
	tick(20)
	check(close_to(shift().length(), .35), "left hand keeps inherited feedback")
	tick(33)
	check(close_to(shift().y, -1.1), "right hand uses authored direction and amplitude")
	tick()
	check(close_to(trial.camera.size / cam.base.size, .99), "authored zoom")
	# Place a head just inside the safe area. This frame's upward impulse
	# must cancel the zoom, then shrink to keep the head in the shot.
	var viewport := root.get_visible_rect().size
	var highest := minf(cam.base.unproject_position(game.pos(HERO) + Vector3.UP * 2.1).y,
			cam.base.unproject_position(game.pos(ELITE) + Vector3.UP * 2.1).y)
	trial.camera.global_transform = cam.base.global_transform
	trial.camera.size = cam.base.size
	trial.camera.global_position += cam.base.global_basis.y * (.036 - highest / viewport.y) * cam.base.size
	cam.apply(game, 0)
	check(trial.camera.size == cam.base.size and close_to(shift().y, -.1), "protect framing at the top edge")
	press(KEY_F2)
	tick()
	check(cam.level == 1 and trial.camera.size == cam.base.size and close_to(shift().y, -.44 * Impulse.sample(2,8).x),
			"low reduces motion and disables authored push-in")
	press(KEY_F2)
	check(cam.level == 0 and shift().is_zero_approx() and trial.camera.size == cam.base.size, "off clears residual and zoom immediately")
	config.enabled = false
	press(KEY_F2)
	check(cam.level == 2 and shift().is_zero_approx(), "standard resumes without an old pulse")
	await reset(Match.DUEL, &"flurry")
	tick(53)
	check(shift().is_zero_approx() and game.world.values.health(HERO) == 78, "disabled contact still deals damage")
	game.elite_config = Match.ELITE


func _run() -> void:
	root.add_child(trial)
	trial.set_physics_process(false)
	game = trial.game
	cam = trial.impact_camera
	await physics_frame
	check(root.get_camera_3d() == trial.camera and not cam.base.current, "only presentation camera is current")
	await defence()
	await landings()
	var baseline := await manual(0)
	for mode in [1,2]:
		var recorded := await manual(mode)
		check(recorded == baseline, "Q, WASD, targeting, hit count and HP unchanged " + str(mode))
	await missed_slashes()
	await crowd()
	await finisher()
	await custom_profile()
	print("IMPACT_CAMERA checks=", checks, " failures=", failures)
	quit(1 if failures else 0)

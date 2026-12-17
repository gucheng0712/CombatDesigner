extends SceneTree
## Exercise the live P route. Count newly emitted effects, so a flash that
## persists through Hit Stop is counted only on its first world step.
const Scene = preload("res://samples/freestyle/flow_trial.tscn")
const Stage = preload("res://samples/freestyle/flow_trial.gd")
const Match = Stage.Match
const KICKS = Match.Assassin.KICKS
var trial: Stage
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label, " at ", trial.game.world.world_step)


func _run() -> void:
	trial = Scene.instantiate()
	root.add_child(trial)
	trial.set_physics_process(false)
	trial.game.loadout = Match.SHADOW
	for count in 4:
		await _play(count)
	trial.hud.tips = false
	await _play(3)
	trial.hud.tips = true
	await _play(0, true)
	trial._reset(0)
	await physics_frame
	trial._send(&"launch")
	trial._physics_process(1. / 60.)
	check(trial.hud._history.size() == 1 and trial.hud._moves.is_empty(), "rejected F appears only as a press")
	trial.game.loadout = Match.BLADE
	trial._reset(0)
	check(trial.hud._moves.is_empty() and trial.hud._air_damage == 0 and trial.hud._combo_damage == 0
			and trial.hud._history.is_empty() and trial.fx._active.is_empty(), "switching back clears assassin feedback")
	_samples()
	print("ASSASSIN PRESENTATION checks=", checks, " failures=", failures)
	quit(1 if failures else 0)


func _play(count: int, sweep := false) -> void:
	trial._reset(0, true)
	await physics_frame
	var route := trial.route as Stage.ShadowRoute
	route.finish_after = count
	route.sweep = sweep
	var game := trial.game
	var hud := trial.hud
	var flashes := {}
	var windows := {}
	var keys := []
	var screen_paths := {}
	var wakes := {}
	var tracks_travel := true
	var pursuit := 0.
	var shade := 0.
	var swap_frames := []
	var model = trial._views[Match.HERO].assassin
	for tick in 220:
		var before := game.pos(Match.HERO)
		trial._physics_process(1. / 60.)
		# The live history ages out after 150 ticks, before the landing recovery ends.
		if not hud._history.is_empty() and hud._history.back().at == game.world.world_step - 1:
			keys.append(hud._history.back().label)
		pursuit = maxf(pursuit,trial._air_focus)
		var mix_amount: float = model.surface.get_shader_parameter("shadow_mix")
		if game.action == &"swap":
			swap_frames.append(game.frame)
			check(is_equal_approx(mix_amount,1.-smoothstep(2,5,game.frame))
					and is_zero_approx(trial._air_focus),"swap fades in on the ground")
		else:
			shade = maxf(shade,mix_amount)
		if game.action in KICKS:
			# Compare rendered torsos in the unshaken camera. A trailing
			# boot, a particle or a turning rig cannot count as a crossing.
			var camera := trial.impact_camera.base
			var player := camera.unproject_position(model.torso.global_position)
			var target := camera.unproject_position(trial._views[Match.Duel.ID].target._chest.global_position)
			var dx := (player.x - target.x) / camera.get_viewport().get_visible_rect().size.x
			if not screen_paths.has(game.action):
				screen_paths[game.action] = [dx, dx]
			screen_paths[game.action][1] = dx
		var kicks := game.assassin.kicks
		if hud._can_grab and not windows.has(kicks):
			windows[kicks] = true
			var hint := hud._assassin_hint(game.world.values.stamina(Match.HERO), 100, 1)
			check(game.assassin.air_steps > 0 and hint.contains("里莲华"), "offer grab after takeoff")
			check(hud._can_kick == (kicks == 0) and hint.contains("F") == (kicks == 0),
					"offer F only at the start of the aerial pursuit")
			check(hint.contains("提前") == (kicks in [1, 2]), "call out both early exits")
			check(hud._assassin_hint(2, 100, 1).contains("差 1 点内力"), "show the cost shortfall")
		for effect in trial.fx._active:
			if effect.age != 1:
				continue
			flashes[effect.kind] = flashes.get(effect.kind, 0) + 1
			if effect.kind == &"wake_kick":
				wakes[game.action] = true
				tracks_travel = tracks_travel and effect.force.is_equal_approx(game.pos(Match.HERO) - before)
			if effect.kind in KICKS:
				check(effect.pos.is_equal_approx(trial._views[Match.HERO].toe_edge(effect.kind)),
						"flash at the striking toe")
			if effect.kind == &"slam":
				check(game.report.spatial.movement[Match.Duel.ID].landed and hud._moves.back().damage == 54,
						"slam effect and score coincide with landing")
		if not trial.route:
			break
	check(flashes.get(&"shadow",0)==(4 if count else 0) and shade==(1. if count else 0.),
			"afterimage follows pursuit only")
	check(wakes.keys() == KICKS.slice(0, count) and tracks_travel,
			"each executed pass leaves a trail along the real displacement")
	check((pursuit>.9)==(count>0) and is_zero_approx(trial._air_focus) and
			is_zero_approx(model.surface.get_shader_parameter("shadow_mix")),"release aerial framing and tint")
	check(route.complete and route.failure.is_empty(), "demo ended normally")
	check(not flashes.has(&"swap") and swap_frames == range(6) and model._log and not model._log.visible,
			"one six-step swap with a solid log, no burst or lingering pieces")
	if sweep:
		check(flashes.get(&"whirl") == 1 and not flashes.has(&"slam") and windows.is_empty()
				and hud._combo_damage == 12, "whirl does not advertise aerial moves")
		return
	var presses := ["2", "左键", "F"]
	if count > 0:presses.append("F")
	presses.append("左键")
	check(keys == presses, "one launch and one pursuit at most, actual presses %s" % [keys])
	check(hud.ASSASSIN_KEYS[&"kick1"] == "F" and hud.ASSASSIN_KEYS[&"kick2"] == "自动"
			and hud.ASSASSIN_KEYS[&"kick3"] == "自动", "automatic hits do not claim extra presses")
	check(windows.size() == count + 1 and flashes.get(&"slam") == 1, "one landing across all exits")
	var moves := [&"substitute", &"backstab", &"launch"]
	for i in 3:
		check(flashes.get(KICKS[i], 0) == (1 if i < count else 0), "one accent per confirmed kick")
		if i < count:
			moves.append(KICKS[i])
			var path: Array = screen_paths.get(KICKS[i], [0., 0.])
			check(path[0] * path[1] < 0. and minf(absf(path[0]),absf(path[1])) > .04,
					"visible crossing on %s, start and end %s" % [KICKS[i], path])
	moves.append(&"grab")
	check(hud._moves.map(func(row: Dictionary): return row.action) == moves, "one row per accepted move")
	check(hud._air_damage == [54, 62, 72, 86][count] and hud._combo_damage == 34 + hud._air_damage,
			"separate aerial and full combo totals")


func _samples() -> void:
	# The headless audio driver skips the bank at startup.
	var sounds := trial.sounds
	sounds._noise.seed = 62753
	for kind in [&"veil", &"swap", &"knife", &"thrust", &"backstab", &"whirl", &"launch", &"kick1", &"kick2", &"kick3", &"spiral", &"slam"]:
		var sample := sounds._synth(kind)
		var data := sample.data
		var peak := 0
		for offset in range(0, data.size(), 2):
			peak = maxi(peak, absi(data.decode_s16(offset)))
		check(sample.stereo and peak > 0 and peak < 32767, "stereo audio range for " + kind)

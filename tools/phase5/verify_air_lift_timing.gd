extends SceneTree
## Run GD-SNG --headless --fixed-fps 60 --path combat-designer
## --script <absolute path to this file> -- --out=<output directory>.
## Exercise the actual air lab and keyboard/mouse adapter without moving either body.
class LiftTrial extends "res://tests/phase5/air/air_check.gd":
	const SECOND_PRESSES := [56, 64, 74, 77]
	const END_STEP := 165
	# Feel targets for these two samples only. Positions are the actors' feet in metres.
	const MIN_RISE := 0.20
	const MAX_PRE_HIT_DROP := 0.02
	const MAX_HEIGHT := 5.0
	var second_press := 0
	var case_index := 0

	func _ready() -> void:
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--out="): destination = arg.trim_prefix("--out=")
		if destination.is_empty() or DirAccess.make_dir_recursive_absolute(destination) != OK:
			printerr("Pass -- --out=<writable directory>")
			get_tree().quit(2)
			return
		_start()

	func _start() -> void:
		mixed = case_index >= SECOND_PRESSES.size()
		second_press = SECOND_PRESSES[case_index % SECOND_PRESSES.size()]
		active.append("normal")
		super._start()
		route = ("mixed" if mixed else "standard") + "_" + str(second_press)

	func _physics_process(_delta: float) -> void:
		if arena == null or tick >= END_STEP: return
		tick += 1
		if tick == 2: _key(KEY_Q)
		if tick == 26: _key(KEY_E)
		if tick in [4, 38, second_press]: _attack()
		arena._physics_process(1.0 / 60.0)
		var states := arena.world.snapshot().actors as Dictionary
		var player := arena.space.bodies[&"player"]
		var rival := arena.space.bodies[&"rival"]
		var facts: Array[Dictionary] = []
		for event: Dictionary in arena.world._events:
			if event.kind in ["hit", "input_consume", "transition", "request_rejected"]:
				facts.append(event.duplicate(true))
		rows.append({"step":tick, "node":states.player.behavior, "frame":states.player.frame,
				"y":player.position.y, "vy":player.velocity.y, "target_y":rival.position.y,
				"target_vy":rival.velocity.y, "frozen_steps_left":states.player.freeze,
				"airborne":not arena.world._actors[&"player"].grounded,
				"target_airborne":not arena.world._actors[&"rival"].grounded,
				"target_health":states.rival.health, "events":facts, "faults":arena.space.faults.duplicate()})
		if tick == END_STEP: _finish()

	func _finish() -> void:
		var commits: Array = []
		var hits: Array = []
		var steps: Array[int] = []
		var input_frame := -1
		var landed := 0
		var idle := 0
		var peak := 0.0
		var target_peak := 0.0
		var pause_drift := 0.0
		var frozen_steps := 0
		var faults := 0
		for row: Dictionary in rows:
			peak = maxf(peak, row.y)
			target_peak = maxf(target_peak, row.target_y)
			faults += row.faults.size()
			if row.step > 1:
				var prior: Dictionary = rows[row.step-2]
				if prior.frozen_steps_left > 0:
					frozen_steps += 1
					pause_drift = maxf(pause_drift, absf(row.y - prior.y))
				if row.step > second_press and landed == 0 and prior.airborne and not row.airborne:
					landed = row.step
			if landed > 0 and idle == 0 and row.node == &"idle": idle = row.step
			for event: Dictionary in row.events:
				if event.actor == &"player" and event.kind == "input_consume":
					commits.append([row.step, event.rule])
					if event.rule == &"second": input_frame = event.frame
				if event.actor == &"rival" and event.kind == "hit":
					hits.append(event.id)
					steps.append(row.step)
		var entry: Dictionary = rows[second_press-1]
		var cut := steps[2] if hits == [&"lift", &"first_cut", &"second_cut"] else 0
		var hit: Dictionary = rows[cut-1] if cut > 0 else {}
		var local_peak: float = entry.y
		for index in range(second_press, cut):
			local_peak = maxf(local_peak, rows[index].y)
		var checks := {
			"fixed_inputs": commits == [[4,&"launch"],[26,&"chase"],[38,&"first"],[second_press,&"second"]],
			"window_frame": input_frame == second_press - 42 and input_frame >= 14 and input_frame < 36,
			"three_hits": cut > 0 and steps == [17, 49, second_press+12] and rows.back().target_health == 70,
			"both_airborne_at_hit": cut > 0 and hit.airborne and hit.target_airborne,
			"rise": cut > 0 and hit.y - entry.y >= MIN_RISE,
			"no_early_drop": cut > 0 and local_peak - hit.y <= MAX_PRE_HIT_DROP,
			"bounded_height": maxf(peak, target_peak) <= MAX_HEIGHT,
			"held_during_hit_stop": frozen_steps > 0 and pause_drift < 0.00001,
			"air_land": landed > second_press and rows[landed-1].node == &"air_land",
			"control_restored": idle > landed and rows.back().node == &"idle" and not rows.back().airborne,
			"no_spatial_faults": faults == 0,
		}
		for key: String in checks: _expect(checks[key], key)
		outcomes[route] = {"passed":not checks.values().has(false), "checks":checks, "commits":commits,
				"hits":hits, "hit_steps":steps, "entry_step":second_press, "entry_y_m":entry.y,
				"first_action_input_frame":input_frame, "frozen_steps":frozen_steps, "pause_drift_m":pause_drift,
				"hit_y_m":hit.get("y"), "target_hit_y_m":hit.get("target_y"),
				"rise_m":hit.y - entry.y if cut > 0 else null, "pre_hit_drop_m":local_peak - hit.y if cut > 0 else null,
				"impact_vy_m_s":hit.get("vy"), "peak_m":peak, "target_peak_m":target_peak,
				"landed_step":landed, "idle_step":idle, "step_file":route + ".json"}
		arena._write(destination.path_join(route + ".json"), rows)
		print(route, " ", hits, " rise ", outcomes[route].rise_m,
				" impact velocity ", hit.get("vy"), " landed ", landed, " idle ", idle)
		case_index += 1
		if case_index == 2 * SECOND_PRESSES.size():
			var passed := failures.is_empty()
			arena._write(destination.path_join("timing.json"), {"passed":passed, "failures":failures,
					"engine":Engine.get_version_info().string, "steps_per_route":END_STEP,
					"source":"Air lab, fixed 60 Hz, generated keyboard and mouse events, measured body positions",
					"thresholds_m":{"min_rise":MIN_RISE, "max_pre_hit_drop":MAX_PRE_HIT_DROP, "max_height":MAX_HEIGHT},
					"cases":outcomes})
			if not passed: printerr(failures)
			get_tree().quit(0 if passed else 1)
			return
		remove_child(arena)
		arena.queue_free()
		arena = null
		_start.call_deferred()

func _initialize() -> void:
	root.add_child.call_deferred(LiftTrial.new())

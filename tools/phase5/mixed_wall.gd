extends SceneTree
## External fixture for the same mixed resources and published input schedule.
## The low wall intercepts the actor's root movement while leaving the target above it attackable.
class WallTrial extends "res://tests/phase5/air/air_check.gd":
	var pass_index := 0
	var evidence: Dictionary = {}
	var movement_rows: Array[Dictionary] = []
	var done := false
	const PLAYER := Vector3(-0.625, 0.008, 0)
	const RIVAL := Vector3(0.625, 0.008, 0)
	const WALL_POSITION := Vector3(-0.22, 0.30, 0)
	const WALL_SIZE := Vector3(0.08, 0.60, 1.8)

	func _ready() -> void:
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--output="): destination = arg.trim_prefix("--output=")
		if destination.is_empty():
			get_tree().quit(2)
			return
		mixed = true
		active.assign(["normal", "normal"])
		_start()

	func _start() -> void:
		super._start()
		movement_rows.clear()
		if pass_index == 1:
			Lab.Art.solid(arena, WALL_POSITION, WALL_SIZE, Lab.Art.material("#c28d64"))
		arena.space.teleport(&"player", PLAYER, Vector3.RIGHT)
		arena.space.teleport(&"rival", RIVAL, Vector3.LEFT)

	func _physics_process(delta: float) -> void:
		if done or arena == null: return
		super._physics_process(delta)
		var path: Dictionary = arena.space._paths[&"player"]
		var row: Dictionary = rows.back()
		var events: Array = []
		for e: Dictionary in row.events:
			if e.kind in ["transition", "hit", "input_consume", "request_rejected"]:
				events.append(e)
		movement_rows.append({"step":tick, "expected":path.expected, "actual":path.actual,
				"player":row.actors.player.behavior, "frame":row.actors.player.frame,
				"rival_position":row.actors.rival.position, "outcomes":events,
				"grounded":not row.player_airborne, "freeze":row.actors.player.freeze})
		if tick == 165: _save_case()

	func _finish() -> void:
		pass # Collect the final post-collision path before switching cases.

	func _complete_chain(trial: Dictionary) -> bool:
		var expected_inputs := [[4, &"launch"], [26, &"chase"], [38, &"first"], [64, &"second"]]
		var expected_hits := [[17, &"lift"], [49, &"first_cut"], [76, &"second_cut"]]
		if trial.commits != expected_inputs or trial.hits != expected_hits:
			return false
		var touchdown: int = trial.landing
		if touchdown <= 76 or touchdown >= trial.steps.size():
			return false
		var prior: Dictionary = trial.steps[touchdown - 2]
		var landed: Dictionary = trial.steps[touchdown - 1]
		return prior.player == &"air_second" and not prior.grounded and landed.grounded and landed.player == &"air_land" \
				and trial.final.player.behavior == &"idle" and trial.steps.back().grounded

	func _save_case() -> void:
		var first_block := {}
		var commits := []
		var hits := []
		var landing := 0
		for item: Dictionary in movement_rows:
			var wanted: Vector3 = item.expected
			var actual: Vector3 = item.actual
			if first_block.is_empty() and wanted.x - actual.x > 0.0001:
				first_block = {"step":item.step,"expected":wanted,"actual":actual,"missing_x_m":wanted.x-actual.x}
			for e: Dictionary in item.outcomes:
				if e.kind == "input_consume" and e.actor == &"player": commits.append([item.step, e.rule])
				if e.kind == "hit" and e.actor == &"rival": hits.append([item.step, e.id])
				if e.kind == "transition" and e.actor == &"player" and e.id == &"landing": landing = item.step
		var name := "open" if pass_index == 0 else "wall"
		evidence[name] = {"source":arena.fighter_config.graph.graph_id, "first_horizontal_block":first_block,
				"commits":commits, "hits":hits, "landing":landing, "final":rows.back().actors,
				"steps":movement_rows.duplicate(true)}
		if pass_index == 0:
			remove_child(arena)
			arena.queue_free()
			arena = null
			pass_index += 1
			_start.call_deferred()
			return
		var blocked: Dictionary = evidence.wall.first_horizontal_block
		var verified := _complete_chain(evidence.open) and _complete_chain(evidence.wall)
		verified = verified and not blocked.is_empty() and blocked.step < 17
		if verified:
			var twin: Dictionary = evidence.open.steps[blocked.step-1]
			verified = twin.actual.x > blocked.actual.x and absf(blocked.actual.x - (WALL_POSITION.x - WALL_SIZE.x/2 - 0.32)) <= 0.002
		arena._write(destination, {"passed":verified, "fixture":"GD-SNG source project, released mixed graph and input adapter, low StaticBody3D", "wall_center":WALL_POSITION, "wall_size":WALL_SIZE,
				"player_start":PLAYER, "rival_start":RIVAL, "scheduled_input":{"Q":2, "left":[4,38,64], "E":26}, "cases":evidence})
		done = true
		get_tree().quit(0 if verified else 1)

func _initialize() -> void:
	root.add_child.call_deferred(WallTrial.new())

extends SceneTree
## External probe. Run against the PCK extracted from the released Windows archive.
## Use the same GD-SNG editor as the release. Supply absolute paths and an existing output directory.
## godot --headless --fixed-fps 60 --main-pack <PCK> --script <this.gd> -- --pack=<PCK> --archive=<ZIP> --output=<JSON> [--single-cut]
const FIRST := &"light_attack"
const FOLLOW := &"light_follow"
const SLICE := &"1H_Melee_Attack_Slice_Horizontal"
const CHOP := &"1H_Melee_Attack_Chop"
var arena: Variant
var viewport: SubViewport
var pack_path: String
var archive_path: String
var output_path: String
var single_cut := false
var cases: Array[Dictionary] = []

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--pack="): pack_path = arg.trim_prefix("--pack=")
		if arg.begins_with("--archive="): archive_path = arg.trim_prefix("--archive=")
		if arg.begins_with("--output="): output_path = arg.trim_prefix("--output=")
		if arg == "--single-cut": single_cut = true
	_run.call_deferred()

func _run() -> void:
	viewport = SubViewport.new()
	viewport.size = Vector2i(1152, 648)
	root.add_child(viewport)
	var scene := load("res://samples/phase2/arena.tscn") as PackedScene
	arena = scene.instantiate()
	viewport.add_child(arena)
	arena.set_physics_process(false)
	arena.set_process_input(false)
	cases.append(await _measure("tap", [4], [5]))
	cases.append(await _measure("hold", [4], [64]))
	if single_cut:
		cases.append(await _measure("tap_again_too_early", [4, 24], [5, 25]))
		cases.append(await _measure("tap_again_buffered_before_window", [4, 40], [5, 41]))
	else:
		cases.append(await _measure("tap_again_in_combo_window", [4, 24], [5, 25]))
	var passed := cases.all(func(row: Dictionary) -> bool: return row.passed)
	var output := FileAccess.open(output_path, FileAccess.WRITE)
	if output == null:
		push_error("Cannot create probe report: " + output_path)
		quit(2)
		return
	output.store_line(JSON.stringify({"passed":passed, "archive":archive_path.get_file(),
			"archive_sha256":FileAccess.get_sha256(archive_path) if archive_path else "",
			"pck_sha256":FileAccess.get_sha256(pack_path) if pack_path else "",
			"engine":Engine.get_version_info().string, "engine_sha":Engine.get_version_info().hash,
			"input":"Constructed left mouse button events through the released arena's normal input adapter",
			"cases":cases}, "\t"))
	output.close()
	print("Input/attack trace: ", "PASS" if passed else "FAIL")
	quit(0 if passed else 1)

func _click(down: bool) -> void:
	var event := InputEventMouseButton.new()
	var foe: Node3D = arena.space.bodies[&"rival"]
	event.position = arena.camera.unproject_position(foe.position + Vector3.UP * 0.9).round()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	arena._input(event)

func _measure(label: String, downs: Array, ups: Array) -> Dictionary:
	arena._restart()
	var inputs: Array[Dictionary] = []
	var consumptions: Array[Dictionary] = []
	var entries: Array[Dictionary] = []
	var hits: Array[Dictionary] = []
	var expired: Array[int] = []
	var timelines := {}
	var active_frames := {}
	for step in range(1, 106):
		await physics_frame
		if step in downs: _click(true)
		if step in ups: _click(false)
		arena._physics_process(1.0/60.0)
		var pose: Dictionary = arena.views[&"player"].animation_state()
		var health: int = arena.world.snapshot().actors[&"rival"].health
		for event: Dictionary in arena.world._events:
			if event.actor == &"player":
				match event.kind:
					"input":
						inputs.append({"step":step, "pressed":event.pressed, "input_id":event.input_id})
					"input_consume":
						consumptions.append({"step":step, "input_id":event.input_id, "rule":event.rule,
								"from":event.behavior, "frame":event.frame, "execution":event.execution})
					"input_expire":
						expired.append(event.input_id)
					"enter":
						if event.id in [FIRST, FOLLOW]:
							entries.append({"step":step, "behavior":event.id, "execution":event.execution})
					"frame":
						if event.id in [FIRST, FOLLOW]:
							_record_sample(timelines, event, pose, step)
					"attack":
						if not active_frames.has(event.id): active_frames[event.id] = []
						active_frames[event.id].append(event.frame)
			elif event.kind == "hit" and event.source == &"player":
				hits.append({"step":step, "execution":event.source_execution, "segment":event.id,
						"source_frame":pose.logic_frame, "clip":pose.clip,
						"damage":event.damage, "remaining_hp":health})
	var pressed: Array = inputs.filter(func(edge: Dictionary) -> bool: return edge.pressed)
	var passed := pressed.size() == downs.size() and inputs.size() == downs.size()+ups.size()
	var row := {"case":label, "pressed_steps":downs, "released_steps":ups,
			"observed_inputs":inputs, "consumed":consumptions, "attack_entries":entries,
			"expired_input_ids":expired, "timelines":timelines,
			"active_frames":active_frames, "settled_hits":hits}
	row.passed = passed and (_check_single_cut(row) if single_cut else _check_previous(row))
	return row

func _record_sample(timelines: Dictionary, event: Dictionary, pose: Dictionary, step: int) -> void:
	if not timelines.has(event.id):
		timelines[event.id] = {"first_frame":event.frame, "first_step":step, "frame_count":0,
				"clips":[], "time_restarts":0}
	var trace: Dictionary = timelines[event.id]
	if trace.clips.is_empty() or trace.clips.back() != pose.clip:
		trace.clips.append(pose.clip)
	elif pose.time < trace.last_clip_time:
		trace.time_restarts += 1
	trace.frame_count += 1
	trace.last_frame = event.frame
	trace.last_step = step
	trace.last_clip_time = pose.time

func _check_previous(row: Dictionary) -> bool:
	var follow: bool = row.pressed_steps.size() == 2
	if row.attack_entries.size() != row.pressed_steps.size() or row.consumed.size() != row.pressed_steps.size():
		return false
	var hits: Array = row.settled_hits
	if hits.size() != 2 or hits[0].segment != &"strike_a" or hits[0].remaining_hp != 92:
		return false
	return (hits[1].segment == (&"follow_cut" if follow else &"strike_b")
			and hits[1].remaining_hp == (79 if follow else 86)
			and ((hits[0].execution != hits[1].execution) == follow))

func _check_single_cut(row: Dictionary) -> bool:
	var follow: bool = row.case == "tap_again_buffered_before_window"
	var too_early: bool = row.case == "tap_again_too_early"
	var count := 2 if follow else 1
	if row.consumed.size() != count or row.attack_entries.size() != count or row.settled_hits.size() != count:
		return false
	if row.consumed[0].input_id != 1 or row.consumed[0].rule != &"start":
		return false
	if too_early and not row.expired_input_ids.has(3):
		return false
	if not _check_execution(row, 0, FIRST, SLICE, &"strike_a", 18, 23, 92, 37 if follow else 53):
		return false
	if not follow:
		return true
	var second: Dictionary = row.consumed[1]
	return (second.input_id == 3 and second.rule == &"follow" and second.from == FIRST
			and second.frame == 37 and second.step > row.pressed_steps[1]
			and row.attack_entries[0].execution != row.attack_entries[1].execution
			and _check_execution(row, 1, FOLLOW, CHOP, &"follow_cut", 14, 21, 79, 45))

func _check_execution(row: Dictionary, index: int, behavior: StringName, animation: StringName,
		segment: StringName, active_start: int, active_end: int, hp: int, last_frame: int) -> bool:
	var entry: Dictionary = row.attack_entries[index]
	var hit: Dictionary = row.settled_hits[index]
	var trace: Dictionary = row.timelines.get(behavior, {})
	if trace.is_empty():
		return false
	return (entry.behavior == behavior and hit.execution == entry.execution
			and hit.segment == segment and hit.remaining_hp == hp
			and hit.source_frame == active_start and hit.clip == animation
			and row.active_frames.get(segment, []) == range(active_start, active_end)
			and trace.first_frame == 0 and trace.last_frame == last_frame
			and trace.frame_count == last_frame + 1
			and trace.clips == [animation] and trace.time_restarts == 0)

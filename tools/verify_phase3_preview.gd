extends SceneTree
## Run with GD-SNG --path combat-designer --script <absolute path to this file>
## -- --evidence-dir=<folder>. Add --images under a graphical renderer for PNGs.
const Def = preload("res://addons/combat_designer/behavior_def.gd")
const Track = preload("res://addons/combat_designer/behavior_track.gd")
const World = preload("res://addons/combat_designer/world.gd")
const Preview = preload("res://addons/combat_designer/editor/pose_preview.gd")
const Lanes = preload("res://addons/combat_designer/editor/frame_lanes.gd")
const Document = preload("res://addons/combat_designer/editor/timeline_document.gd")
const Fighter = preload("res://samples/phase2/fighter_view.gd")
const Arena = preload("res://samples/phase2/arena.gd")
const ArenaScene = preload("res://samples/phase2/arena.tscn")
const Recorder = preload("res://samples/phase2/devices/session_recorder.gd")
const DODGE := preload("res://samples/phase2/actions/dodge.tres")
const LIGHT := preload("res://samples/phase2/actions/playable/light_attack.tres")
const TORSO := preload("res://samples/phase2/actions/rival_torso.tres")
const CLIP := &"1H_Melee_Attack_Slice_Horizontal"
const TOLERANCE := 0.0001
const LIMBS := [&"sword_hand", &"sword_tip", &"shield_hand"]

var preview := Preview.new()
var fighter := Fighter.new()
var checks: Array[Dictionary] = []
var output := "user://phase3-preview"
var images := false

func _initialize() -> void:
	root.unfocusable = true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--evidence-dir="): output = arg.trim_prefix("--evidence-dir=")
		if arg == "--images": images = true
	output = ProjectSettings.globalize_path(output)
	DirAccess.make_dir_recursive_absolute(output)
	_run.call_deferred()

func _run() -> void:
	root.add_child(preview)
	preview.size = Vector2(760, 490)
	root.add_child(fighter)
	fighter.build(true)
	await process_frame
	if preview.model == null:
		_record("项目预览适配器", false, {})
	else:
		_check_sampling()
		_check_event()
		await _check_geometry()
		await _check_arena()
	var passed := checks.all(func(row: Dictionary) -> bool: return row.passed)
	var file := FileAccess.open(output.path_join("pose-preview.json"), FileAccess.WRITE)
	if file == null:
		push_error("证据文件写入失败 " + output)
		quit(2)
		return
	file.store_line(JSON.stringify(Recorder.portable({"passed":passed, "engine":Engine.get_version_info(),
			"renderer":DisplayServer.get_name(), "position_tolerance_m":TOLERANCE, "checks":checks}), "\t"))
	file.close()
	print("Pose preview: ", checks.size(), " checks, ", "PASS" if passed else "FAIL")
	quit(0 if passed else 1)

func _record(label: String, passed: bool, details: Dictionary) -> void:
	checks.append({"case":label, "passed":passed, "details":details})
	if not passed: print("FAIL ", label, " ", details)

func _fixture() -> Def:
	var definition := Def.new()
	definition.behavior_id = &"calibration"
	definition.end_behavior = &"idle"
	definition.frame_count = 40
	definition.animation_clip = CLIP
	definition.animation_end = 1.0
	var marker := Track.new()
	marker.track_id = &"swing"
	marker.start_frame = 10
	marker.end_frame = 11
	definition.tracks.append(marker)
	return definition

func _world(definition: Def) -> World:
	var world := World.new()
	var idle := Def.new()
	idle.behavior_id = &"idle"
	idle.loop = true
	world.add_behavior(idle)
	world.add_behavior(definition)
	world.add_actor(&"player", definition.behavior_id, 10, 100, &"idle", &"idle")
	return world

func _local_limbs(view: Fighter) -> Dictionary:
	var result := {}
	var landmarks := view.motion_landmarks()
	for limb: StringName in LIMBS:
		result[limb] = view.to_local(landmarks[limb])
	return result

func _error(left: Dictionary, right: Dictionary) -> float:
	var error := 0.0
	for limb: StringName in LIMBS:
		var p: Vector3 = left[limb]
		error = maxf(error, p.distance_to(right[limb]))
	return error

func _check_sampling() -> void:
	var original := _fixture()
	for looped in [false, true]:
		for override in [0, 1 if looped else 2]:
			var definition := original.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as Def
			definition.loop = looped
			definition.animation_sampling = override
			var world := _world(definition)
			fighter.reset_pose(Vector3.ZERO)
			var rows: Array = []
			var ok := true
			for i in range(41 if looped else 40):
				var report := world.step()
				for event: Dictionary in report.events:
					if event.kind != "frame": continue
					fighter.pose(event.id, event.frame, false, Vector3.ZERO, Vector3.ZERO, world.definition_for(event.id))
					if event.frame not in [0, 10, 39]: continue
					preview.show_frame(definition, event.frame)
					var observed := preview.observation()
					var pose := fighter.animation_state()
					var expected := float(event.frame) / (40.0 if (override == 2 or (override == 0 and looped)) else 39.0)
					var difference := _error(_local_limbs(fighter), _local_limbs(preview.model as Fighter))
					# When the loop wraps, runtime keeps its prior pose for transitions;
					# compare direct sampling times at the wrap and bones within the first play.
					ok = ok and is_equal_approx(expected, observed.pose.time) and is_equal_approx(expected, pose.time)
					ok = ok and (i == 40 or difference < TOLERANCE) and pose.clip == CLIP and observed.pose.clip == CLIP
					rows.append({"step":world.world_step, "frame":event.frame, "expected_s":expected,
							"preview_s":observed.pose.time, "runtime_s":pose.time, "max_bone_delta_m":difference})
			ok = ok and rows.size() == (4 if looped else 3) and original.animation_sampling == 0
			_record("40帧采样 loop=%s override=%d" % [looped,override], ok, {"rows":rows, "other_clip_sampling":original.animation_sampling})
	for override in [1,2]:
		var single := _fixture()
		single.frame_count = 1
		single.animation_sampling = override
		single.animation_start = 0.4
		single.tracks[0].start_frame = 0
		single.tracks[0].end_frame = 1
		var world := _world(single)
		fighter.reset_pose(Vector3.ZERO)
		var execution: Array = []
		var markers: Array = []
		var runtime_time := -1.0
		for i in 3:
			for event: Dictionary in world.step().events:
				if event.kind == "event" and event.id == &"swing": markers.append(event.frame)
				if event.kind == "frame" and event.id == single.behavior_id:
					fighter.pose(event.id, event.frame, false, Vector3.ZERO, Vector3.ZERO, single)
					runtime_time = fighter.animation_state().time
					execution.append(event.frame)
		preview.show_frame(single, 0)
		var pose := preview.observation()
		_record("单帧裁剪 override=%d" % override, execution == [0] and markers == [0] and
				is_equal_approx(runtime_time, 0.4) and is_equal_approx(pose.pose.time, 0.4),
				{"runtime_s":runtime_time,"preview_s":pose.pose.time,"frames":execution,"events":markers})

func _marker_run(definition: Def, paused: bool) -> Dictionary:
	var world := _world(definition)
	world.set_paused(paused)
	var events: Array = []
	var frames: Array = []
	var executions: Array = []
	var paused_ticks_do_nothing := true
	for i in range(definition.frame_count + 2):
		if paused:
			var before := world.world_step
			paused_ticks_do_nothing = paused_ticks_do_nothing and world.step().is_empty() and world.world_step == before
		var report := world.single_step() if paused else world.step()
		for event: Dictionary in report.events:
			if event.kind == "frame" and event.id == definition.behavior_id: frames.append(event.frame)
			if event.kind == "event" and event.id == &"swing":
				events.append(event.frame)
				executions.append(event.execution)
	return {"frames":frames, "marker_frames":events, "marker_executions":executions,
			"final":world.snapshot(), "paused_ticks_do_nothing":paused_ticks_do_nothing}

func _check_event() -> void:
	var document := Document.new()
	document.apply_snapshot(_fixture())
	var base := _marker_run(document.draft as Def, false)
	var lanes := Lanes.new()
	root.add_child(lanes)
	lanes.size = Vector2(900,100)
	lanes.set_data(document.draft as Def, 0, 0)
	lanes.interval_changed.connect(func(index:int, first:int, last:int) -> void:
		var change := document.snapshot() as Def
		change.tracks[index].start_frame = first
		change.tracks[index].end_frame = last
		document.apply_snapshot(change))
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.position = Vector2(lanes.boundary_x(10)+2.0, lanes.HEADER + lanes.ROW*0.5)
	down.pressed = true
	lanes._gui_input(down)
	var drag := InputEventMouseMotion.new()
	drag.position = Vector2(lanes.boundary_x(12)+2.0, down.position.y)
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	lanes._gui_input(drag)
	down.position = drag.position
	down.pressed = false
	lanes._gui_input(down)
	lanes.queue_free()
	var saved_path := "user://phase3-preview-event-%s.tres" % OS.get_process_id()
	var saved := document.save_file(saved_path)
	var fresh := Document.new()
	var reopened := saved and fresh.open_file(saved_path)
	if not reopened:
		_record("事件区间拖动与重新打开", false, {"message":document.error_message + fresh.error_message})
		return
	var definition := fresh.draft as Def
	var world := _world(definition)
	world.set_paused(true)
	world.single_step()
	var snapshot := world.snapshot()
	var log_before := world._events.duplicate(true)
	var sampled: Array = []
	var same_pose := true
	var earlier := {}
	for frame in [0,10,12,13,11,12,39,0]:
		preview.show_frame(definition, frame)
		var state := preview.observation()
		var bones := _local_limbs(preview.model as Fighter)
		if earlier.has(frame):
			same_pose = same_pose and _error(earlier[frame], bones) < TOLERANCE
		earlier[frame] = bones
		sampled.append({"frame":frame,"time":state.pose.time,"sword_tip":bones.sword_tip})
	var continuous := _marker_run(definition, false)
	var stepped := _marker_run(definition, true)
	var ok: bool = base.marker_frames == [10] and continuous.marker_frames == [12] and continuous.frames == range(40)
	ok = ok and continuous.marker_executions == [1] and stepped == continuous
	ok = ok and snapshot == world.snapshot() and log_before == world._events and same_pose
	_record("事件拖动、磁盘重开、游标往返与战斗单步", ok, {"old_events":base.marker_frames,
			"saved_interval":[definition.tracks[0].start_frame, definition.tracks[0].end_frame],
			"scrub":sampled, "snapshots_equal":snapshot == world.snapshot(), "event_logs_equal":log_before == world._events,
			"repeated_bones_equal":same_pose,"continuous":continuous,"paused_steps":stepped})
	DirAccess.remove_absolute(saved_path)

func _check_geometry() -> void:
	var high := LIGHT.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as Def
	var attack := high.tracks[0] as Track
	attack.regions[0].offset.y = 3.96
	var rows: Array = []
	var good := true
	var camera_transform: Transform3D
	var camera_size := 0.0
	for frame in [17,18,22,23]:
		preview.show_frame(high, frame, TORSO)
		var observed := preview.observation()
		if frame == 17:
			camera_transform = preview.view_camera.transform
			camera_size = preview.view_camera.size
		good = good and camera_transform.is_equal_approx(preview.view_camera.transform) and is_equal_approx(camera_size, preview.view_camera.size)
		good = good and observed.areas.size() == (1 if frame in [18,22] else 0)
		for area: Dictionary in observed.areas:
			good = good and is_equal_approx(area.center.y, 3.96) and is_equal_approx(area.radius, 0.64)
		good = good and observed.target_area.part == TORSO.part and is_equal_approx(observed.target_area.radius, TORSO.radius)
		rows.append({"frame":frame,"attacks":observed.areas,"target":observed.target_area})
		if images and frame == 18:
			await RenderingServer.frame_post_draw
			preview.viewport.get_texture().get_image().save_png(output.path_join("raised-area-18.png"))
	preview.show_frame(null, 0, TORSO)
	var own := preview.observation()
	good = good and own.target_area.center == TORSO.offset and own.areas.is_empty()
	_record("抬高攻击球与角色级受击球", good, {"frames":rows, "standalone_target":own.target_area, "stable_camera_size":camera_size})
	var slower := DODGE.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as Def
	slower.motion_curve.add_point(Vector2(0.5,0.25))
	var midpoints: Array = []
	var endpoints: Array = []
	for definition: Def in [DODGE,slower]:
		preview.show_frame(definition, 7)
		midpoints.append(preview.observation().expected_offset.length())
		preview.show_frame(definition, 15)
		endpoints.append(preview.observation().expected_offset.length())
	_record("闪避累计路径预览", is_equal_approx(midpoints[0],1.2) and is_equal_approx(midpoints[1],0.6)
			and is_equal_approx(endpoints[0],2.4) and is_equal_approx(endpoints[1],2.4),
			{"midpoint_m":midpoints, "endpoint_m":endpoints})

func _check_arena() -> void:
	var arena := ArenaScene.instantiate() as Arena
	root.add_child(arena)
	arena.set_process_input(false)
	arena.set_physics_process(false)
	arena.debug = true
	var definition := arena.world.definition_for(&"light_attack")
	var view := arena.views[&"player"]
	var rows: Array = []
	var active: Array = []
	var hits: Array = []
	var frame_count := 0
	var good := true
	for step in range(1,73):
		await physics_frame
		if step == 4:
			var click := InputEventMouseButton.new()
			var rival := arena.space.bodies[&"rival"]
			click.button_index = MOUSE_BUTTON_LEFT
			click.position = arena.camera.unproject_position(rival.position+Vector3.UP*0.9).round()
			click.pressed = true
			arena._input(click)
			click.pressed = false
			arena._input(click)
		arena._physics_process(1.0/60.0)
		for event: Dictionary in arena.world._events:
			if event.kind == "hit" and event.actor == &"rival": hits.append({"step":step, "damage":event.damage})
			if event.kind != "frame" or event.actor != &"player" or event.id != &"light_attack": continue
			frame_count += 1
			var frame: int = event.frame
			var shapes: Array = arena.space.debug_shapes.filter(func(shape: Dictionary) -> bool:
				return shape.kind == "attack" and shape.actor == &"player")
			if not shapes.is_empty(): active.append(frame)
			if frame not in [0,10,17,18,22,23,39,53]: continue
			preview.show_frame(definition, frame)
			var observed := preview.observation()
			var runtime := view.animation_state()
			var real_bones := _local_limbs(view)
			var preview_bones := _local_limbs(preview.model as Fighter)
			var difference := _error(real_bones, preview_bones)
			var area_pairs: Array = []
			good = good and is_equal_approx(runtime.time, observed.pose.time) and runtime.clip == observed.pose.clip
			# Runtime idle had already advanced three steps at input; startup blending
			# uses that actual prior pose. The cut itself is fully weighted by frame 2.
			good = good and (frame == 0 or difference < TOLERANCE) and shapes.size() == observed.areas.size()
			for i in mini(shapes.size(), observed.areas.size()):
				var center := view.to_local(shapes[i].pos)
				var expected: Vector3 = observed.areas[i].center-observed.expected_offset
				var delta := center.distance_to(expected)
				good = good and delta < TOLERANCE and shapes[i].region == observed.areas[i].region
				good = good and is_equal_approx(shapes[i].radius,observed.areas[i].radius)
				area_pairs.append({"region":shapes[i].region, "runtime_center":center,"preview_center":expected,
						"runtime_radius":shapes[i].radius, "preview_radius":observed.areas[i].radius,"delta_m":delta})
			rows.append({"step":step,"frame":frame,"preview_s":observed.pose.time,"runtime_s":runtime.time,
					"preview_local_bones":preview_bones,"runtime_local_bones":real_bones,
					"max_bone_delta_m":difference,"areas":area_pairs})
			if images and frame in [17,18,22,23]:
				await RenderingServer.frame_post_draw
				preview.viewport.get_texture().get_image().save_png(output.path_join("knight-frame-%02d.png" % frame))
	good = good and rows.size() == 8 and frame_count == 54 and active == [18,19,20,21,22]
	good = good and hits.size() == 1 and hits[0].damage == 8 and arena.world.values.health(&"rival") == 92
	_record("签收近战横斩与项目实战姿态、攻击区", good, {"frames_run":frame_count,"active_frames":active,
			"trace":rows,"hits":hits,"target_health":arena.world.values.health(&"rival"),
			"note":"第 0 帧实战从已推进的待机姿态混合，游标从中立姿态混合，稳定区间比较实际剑尖、剑手和盾手。"})
	arena.free()

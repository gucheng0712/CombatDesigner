extends Node3D

const Catalog = preload("actions/catalog.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Art = preload("courtyard.gd")
const Fighter = preload("fighter_view.gd")
const Hud = preload("arena_hud.gd")
const Controls = preload("devices/arena_input.gd")
const Recorder = preload("devices/session_recorder.gd")
const Overlay = preload("debug_view.gd")
const MODES := ["待机", "举盾", "定时攻击", "横移"]
const PLAYER_START := Vector3(-0.60, 0.008, 0.17)
const RIVAL_START := Vector3(0.60, 0.008, -0.17)

const FIGHTER_CONFIG := preload("res://samples/phase4/fighter.tres")
var fighter_config: CDCharacterConfig = FIGHTER_CONFIG
var world := Catalog.World.new()
var space := Space.new()
var rival_torso: CDHurtRegion = preload("actions/rival_torso.tres")
var devices := Controls.new()
var recorder := Recorder.new()
var camera: Camera3D
var hud: Hud
var overlay: Overlay
var views: Dictionary[StringName, Fighter] = {}
var markers: Dictionary[StringName, MeshInstance3D] = {}
var lock_marker: Node3D
var hover_marker: MeshInstance3D
var mouse_on_rival := false
var preset: int = 0
var third: bool = false
var follow_camera_back := Vector3.ZERO
var debug: bool = false
var single: bool = false
var pause_input: bool = false
var guard_requested: bool = false
var feedback: String = ""
var feedback_until: int = 0
var demo_dir: String = ""
var profile_path: String = ""
var bench_ticks: int = 0
var profile_rows: Array[Dictionary] = []
var profile_trace: FileAccess
var demo_log: Array[Dictionary] = []
var pad_seen: bool = false
var has_air_lab := ResourceLoader.exists("res://samples/phase5/air/air_lab.tscn")
const FREE_AIR_SCENE := "res://samples/phase5/free_air/free_air.tscn"
var has_free_air := ResourceLoader.exists(FREE_AIR_SCENE)
var _jump_press_intent: StringName = &"jump"
# Older sample graphs lack both the counter and the double-jump self edge.
# Keep this empty if the graph owns the jump count.
var _legacy_jump: Dictionary = {}

func _ready() -> void:
	space.limited_jump_actions.assign([&"jump", &"double_jump"])
	for param in OS.get_cmdline_user_args():
		if get_parent() == get_tree().root and param == "--phase5-air" and not _is_air_lab() and not get_tree().has_meta(&"phase5_air_launched"):
			get_tree().set_meta(&"phase5_air_launched", true)
			set_physics_process(false)
			set_process_input(false)
			get_tree().change_scene_to_file.call_deferred("res://samples/phase5/air/air_lab.tscn")
			return
		if get_parent() == get_tree().root and param.begins_with("--phase2-check="):
			var suites := {"fight":"res://tests/phase2/fight_check.tscn",
					"air-combo":"res://tests/phase5/air/air_check.tscn",
					"motion-lab":"res://samples/phase5/motion/motion_lab.tscn",
					"pose-regions":"res://tests/phase5/poses/pose_suite.tscn",
					"graph-routes":"res://tests/phase2/graph_routes.tscn",
					"collision":"res://tests/phase2/collision_suite.tscn",
					"devices":"res://tests/phase2/device_probe.tscn",
					"motion":"res://tests/phase2/motion_check.tscn",
					"ground-chain":"res://tests/phase2/ground_chain_check.tscn",
					"air-rhythm":"res://tests/phase2/air_rhythm_check.tscn",
					"controls":"res://tests/phase2/control_check.tscn",
					"input-motion":"res://tests/phase2/input_motion_check.tscn",
					"pointer":"res://tests/phase2/pointer_check.tscn"}
			var suite := param.trim_prefix("--phase2-check=")
			set_physics_process(false)
			set_process_input(false)
			if suites.has(suite): get_tree().change_scene_to_file.call_deferred(suites[suite])
			else: get_tree().quit(2)
			return
	camera = Camera3D.new()
	hud = Hud.new()
	overlay = Overlay.new()
	var terrain := Node3D.new()
	terrain.name = "Courtyard"
	add_child(terrain)
	Art.courtyard(terrain)
	for id: StringName in [&"player", &"rival"]:
		var body := CharacterBody3D.new()
		body.name = id
		body.collision_layer = 2
		body.collision_mask = 3
		body.position = PLAYER_START if id == &"player" else RIVAL_START
		add_child(body)
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.32
		capsule.height = 1.65
		var collision := CollisionShape3D.new()
		collision.shape = capsule
		collision.position.y = 0.825
		body.add_child(collision)
		var view := Fighter.new()
		body.add_child(view)
		view.build(id == &"player")
		views[id] = view
		var marker_mat := Art.material("#62c8bd" if id == &"player" else "#dea46f")
		marker_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		markers[id] = Art.ring(self, 0.46, 0.035, marker_mat, 0.016)
		if id == &"player":
			Art.facing_indicator(markers[id], marker_mat)
		else:
			lock_marker = Node3D.new()
			markers[id].add_child(lock_marker)
			for index in 3:
				var arc := Art.ring(lock_marker, 0.54, 0.028, marker_mat, 0.002, TAU/6)
				arc.rotation.y = index*TAU/3
			lock_marker.hide()
			var hover_material := Art.material("#f7e6ac")
			hover_material.cull_mode = BaseMaterial3D.CULL_DISABLED
			hover_marker = Art.ring(markers[id], 0.51, 0.025, hover_material, 0.003)
			hover_marker.hide()
		space.register_actor(id, body)
		var config := _config_for(id) if fighter_config != null else null
		if config != null and config.pose_rig != null:
			space.bind_pose_rig(id, config.pose_rig)
		if id == &"rival":
			space.set_hurt_region(id, rival_torso)
		if config != null:
			if not world.add_graph_actor(id, config, 100, 100):
				set_physics_process(false)
				return
		else:
			world.add_actor(id, &"idle", 100, 100)
		if id == &"rival" and rival_torso.reference_mode != 0:
			var definitions: Array[CDBehaviorDef] = []
			if config != null:
				for node: CDBehaviorNode in config.graph.nodes:
					definitions.append(node.definition)
			var issues := space.validate_hurt_regions(id, definitions)
			if not issues.is_empty():
				set_physics_process(false)
				set_process_input(false)
				var message := Label.new()
				message.text = "\n".join(issues)
				add_child(message)
				push_error(message.text)
				return
	hud.bind_windows(world, fighter_config.graph if fighter_config != null else null)
	if fighter_config != null and fighter_config.graph.node_for(&"double_jump") != null \
			and world.variable_value(&"player", &"air_jumps_left") == null:
		_legacy_jump.used = false
	world.spatial_step = space.advance
	world.impact_step = space.set_velocity
	devices.bind_pointer_scene(views[&"player"], views[&"rival"], terrain)
	add_child(camera)
	camera.current = true
	add_child(overlay)
	add_child(hud)
	var capture_path := ""
	var source := "window_input_unattested"
	for param in OS.get_cmdline_user_args():
		if param.begins_with("--arena-capture="): demo_dir = param.trim_prefix("--arena-capture=")
		if param.begins_with("--arena-profile="): profile_path = param.trim_prefix("--arena-profile=")
		if param.begins_with("--device-capture="): capture_path = param.trim_prefix("--device-capture=")
		if param.begins_with("--device-source="): source = param.trim_prefix("--device-source=")
	if not capture_path.is_empty(): recorder.start(capture_path, source)
	if not demo_dir.is_empty(): DirAccess.make_dir_recursive_absolute(demo_dir)
	if not profile_path.is_empty():
		profile_trace = FileAccess.open(profile_path.get_basename()+"-trace.jsonl",FileAccess.WRITE)
	Input.joy_connection_changed.connect(_pad_changed)
	_restart()

func _config_for(_id: StringName) -> CDCharacterConfig:
	return fighter_config

func _is_air_lab() -> bool:
	return false

func _restart() -> void:
	world.reset()
	if not _legacy_jump.is_empty(): _legacy_jump.used = false
	_jump_press_intent = &"jump"
	follow_camera_back = Vector3.ZERO
	mouse_on_rival = false
	guard_requested = false
	feedback = ""
	feedback_until = 0
	var a := PLAYER_START
	var b := RIVAL_START
	devices.reset(b-a)
	space.teleport(&"player", a, (b-a).normalized())
	space.teleport(&"rival", b, (a-b).normalized())
	_update_camera()
	for id: StringName in views:
		views[id].reset_pose(space.bodies[id].position)
	_update_markers(false)

func _pad_changed(id:int, connected:bool) -> void:
	if not connected: devices.disconnect_joy(id)

func _notification(what:int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and devices != null:
		devices.release_all()
	if what == NOTIFICATION_WM_CLOSE_REQUEST and recorder != null:
		recorder.stop()

func _exit_tree() -> void:
	recorder.stop()

func _input(event:InputEvent) -> void:
	if not is_node_ready(): return
	if event is InputEventKey and event.pressed and not event.echo:
		if hud.monitor.handle_key(event.keycode):
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_G and ResourceLoader.exists("res://samples/phase7/multi_lab.tscn"):
			get_tree().change_scene_to_file.call_deferred("res://samples/phase7/multi_lab.tscn")
			return
		if event.keycode == KEY_F10 and has_free_air:
			get_tree().change_scene_to_file.call_deferred(FREE_AIR_SCENE)
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_F4 and has_air_lab:
			get_tree().change_scene_to_file.call_deferred("res://samples/phase2/arena.tscn" if _is_air_lab() else "res://samples/phase5/air/air_lab.tscn")
			return
		if event.keycode == KEY_F6:
			world.set_paused(not world.paused)
			return
		if event.keycode == KEY_F7 and world.paused:
			single = true
			return
		if event.keycode == KEY_F2 and world.paused:
			pause_input = not pause_input
			return
	if world.paused and not pause_input: return
	devices.ingest(event, camera, space.bodies[&"player"].position, space.bodies[&"rival"].position, &"rival")

func _update_camera() -> void:
	var a:Vector3 = space.bodies[&"player"].position
	var b:Vector3 = space.bodies[&"rival"].position
	var mid := (a+b)*0.5
	var gap := Vector2(a.x-b.x, a.z-b.z).length()
	if third:
		# Establish a shoulder view on entry. Orbiting the opponent every tick
		# would turn the input axes while a key or stick direction is held.
		if follow_camera_back.is_zero_approx():
			var away := Vector3(a.x-b.x, 0, a.z-b.z).normalized()
			if away.is_zero_approx(): away = Vector3.BACK
			follow_camera_back = (away + away.cross(Vector3.UP)*0.65).normalized()
		camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		camera.fov = 49.0
		# The usual duel stays at a fixed zoom so backing away also reads as
		# downward travel on screen. Widen only when the fighters separate.
		var distance := maxf(5.6, gap*0.68+0.35)
		var focus := mid+Vector3.UP*0.74
		camera.position = focus + (follow_camera_back+Vector3.UP*0.48)*distance
		camera.look_at(focus)
	else:
		follow_camera_back = Vector3.ZERO
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = maxf(5.9, gap*0.66+3.3)
		var focus := mid+Vector3.UP*0.75
		camera.position = focus + Vector3(2.6, 7.8, 8.5)
		camera.look_at(focus)

func _opponent(inputs:Array, next:int) -> void:
	var pos:Vector3 = space.bodies[&"rival"].position
	var delta_pos:Vector3 = space.bodies[&"player"].position - pos
	delta_pos.y = 0
	var facing := delta_pos.normalized()
	var move := Vector3.ZERO
	if preset == 1 and (not guard_requested or world.snapshot().actors[&"rival"].behavior == &"idle"):
		inputs.append({"actor":&"rival","intent":&"guard","pressed":true})
		guard_requested = true
	elif preset == 2:
		if delta_pos.length() > 1.35: move = facing * 0.75
		if next % 70 == 12: inputs.append({"actor":&"rival","intent":&"attack","pressed":true})
	elif preset == 3:
		move = facing.cross(Vector3.UP) * (0.82 if next % 120 < 60 else -0.82)
	space.drive(&"rival", move, facing)

func _commands(commands:Array) -> bool:
	for command: StringName in commands:
		match command:
			&"preset", &"reset":
				if command == &"preset": preset = (preset+1) % MODES.size()
				_restart()
				return true
			&"camera": third = not third
			&"debug": debug = not debug
			&"help": hud.page_open = not hud.page_open
			&"capture":
				if recorder.active: recorder.stop()
				else: recorder.start()
	return false

func _air_rule(intent: StringName, check_conditions: bool) -> bool:
	if fighter_config == null or fighter_config.graph == null:
		return false
	var node := fighter_config.graph.node_for(world.node_for(&"player"))
	if node == null: return false
	for rule: CDBehaviorTransition in node.rules:
		if rule.intent == intent and (not check_conditions or world.variable_check(&"player", rule)):
			return true
	return false

func has_air_jump() -> bool:
	return not _legacy_jump.get("used", false) and _air_rule(&"air_jump", true)

func _player_packet(next: int, player: Vector3, rival: Vector3) -> Dictionary:
	var packet := devices.sample(&"player", camera, player, rival, &"rival", next)
	# Resolve a press once, before recording. Attack nodes keep the original
	# jump intent for stepping, even when the hit test subsequently fails.
	for edge: Dictionary in packet.inputs:
		if edge.intent != &"jump": continue
		if edge.pressed:
			# A rejected air_jump never becomes a grounded jump. Only the
			# world checks / consumes the configured remaining jumps.
			_jump_press_intent = &"air_jump" if _air_rule(&"air_jump", false) else &"jump"
			if _legacy_jump.get("used", false) and (_jump_press_intent == &"air_jump" or world.node_for(&"player") == &"double_jump"):
				_jump_press_intent = &""
		edge.intent = _jump_press_intent
		if not edge.pressed: _jump_press_intent = &"jump"
	if not _legacy_jump.is_empty():
		for i in range(packet.inputs.size() - 1, -1, -1):
			if packet.inputs[i].intent == &"": packet.inputs.remove_at(i)
	return packet

func _physics_process(_delta:float) -> void:
	var next := world.world_step + 1
	if world.paused and not single:
		_draw_hud(world.snapshot().actors)
		return
	single = false
	var a:Vector3 = space.bodies[&"player"].position
	var b:Vector3 = space.bodies[&"rival"].position
	var packet := _player_packet(next, a, b)
	if _commands(packet.commands): return
	var profiling := not profile_path.is_empty()
	if profiling or not demo_dir.is_empty():
		bench_ticks += 1
		var t := (bench_ticks-1)%150+1
		if t == 1 and bench_ticks > 1:
			_restart()
			next = 1
			a = space.bodies[&"player"].position
			b = space.bodies[&"rival"].position
		packet.aim = (b-a).normalized()
		packet.locked = true
		if t in [3,42,96,106]:
			packet.inputs.append({"actor":&"player","intent":&"jump" if t==96 else &"attack","pressed":true})
		if not demo_dir.is_empty():
			third = bench_ticks>150
			debug = (t>=18 and t<=27) or (t>=55 and t<=63)
		elif profiling: debug = bench_ticks>150
	space.trace_enabled = debug or recorder.active or not demo_dir.is_empty()
	space.drive(&"player", packet.move, packet.aim)
	var inputs:Array = packet.inputs.duplicate()
	_opponent(inputs, next)
	var start := Time.get_ticks_usec()
	var report := world.single_step(inputs) if world.paused else world.step(inputs)
	var rules_us := Time.get_ticks_usec()-start
	var pose_start := Time.get_ticks_usec()
	var states:Dictionary = report.actors
	if not _legacy_jump.is_empty():
		if report.spatial.movement[&"player"].grounded: _legacy_jump.used = false
		elif world.node_for(&"player") == &"double_jump": _legacy_jump.used = true
	for event:Dictionary in report.events:
		if event.kind == "frame":
			var actor_id := StringName(event.actor)
			var motion: Dictionary = report.spatial.movement[actor_id]
			var pose_definition := world.definition_for_node(actor_id, event.get("node", event.id))
			views[actor_id].pose(String(event.id), int(event.frame), false,
					space.bodies[actor_id].position, motion.get("motion_direction", Vector3.ZERO), pose_definition)
		elif event.kind in ["hit", "block", "guard", "segment_end"]:
			if event.kind == "segment_end" and event.get("outcome","") != "whiff": continue
			if event.kind == "block":
				views[StringName(event.actor)].block_impact()
			feedback = {"hit":"命中", "block":"格挡", "guard":"格挡", "segment_end":"挥空"}.get(event.kind,"")
			feedback_until = next+26
	mouse_on_rival = packet.get("aim_target", &"") == &"rival" and packet.device == "keyboard_mouse"
	_update_markers(packet.locked)
	var pose_us := Time.get_ticks_usec()-pose_start
	_update_camera()
	var debug_start := Time.get_ticks_usec()
	overlay.draw_shapes(space.debug_shapes if debug else [])
	var overlay_us := Time.get_ticks_usec()-debug_start
	if next>feedback_until: feedback=""
	if not space.faults.is_empty():
		feedback = "空间查询未覆盖    "+space.faults[0]
		feedback_until = next+120
	pad_seen = packet.device == "joypad"
	_draw_hud(states)
	if recorder.active:
		report["preset"] = MODES[preset]
		report["diagnostics"] = space.last_details
		recorder.record(packet, report, get_viewport())
	if profiling:
		var capture_us := 0
		if debug and profile_trace != null:
			var capture_start := Time.get_ticks_usec()
			profile_trace.store_line(JSON.stringify(Recorder.portable({"packet":packet,"report":report})))
			capture_us = Time.get_ticks_usec()-capture_start
		profile_rows.append({"tick":bench_ticks,"trace":debug,"world_us":rules_us,"pose_us":pose_us,
				"overlay_us":overlay_us,"record_us":capture_us,"space":space.stats.duplicate()})
		if bench_ticks == 300:
			_write(profile_path,profile_rows)
			get_tree().quit()
	if not demo_dir.is_empty():
		if next in [5,19,25,38,60,99,112]:
			demo_log.append({"sample":bench_ticks,"step":next,"camera":"follow" if third else "top","overlay":debug,"actors":states})
			_save_picture.call_deferred(bench_ticks)
		if bench_ticks>=265:
			_write(demo_dir.path_join("observations.json"),demo_log)
			get_tree().quit()

func _update_markers(locked: bool) -> void:
	for id: StringName in markers:
		var body := space.bodies[id]
		markers[id].position = Vector3(body.position.x, 0.018, body.position.z)
		markers[id].rotation.y = body.rotation.y
	lock_marker.visible = locked
	hover_marker.visible = mouse_on_rival and not locked

func _draw_hud(states:Dictionary) -> void:
	var msg := ("步 %d    " % world.world_step if debug or world.paused else "")+feedback
	if world.paused: msg += "    F2 实机输入" + ("开" if pause_input else "关")
	hud.refresh(states,MODES[preset],pad_seen,devices.locked or not demo_dir.is_empty(),third,debug,recorder.active,world.paused,msg,mouse_on_rival,devices.target_relative_locked_movement)
	if hud.monitor.visible:
		hud.monitor.refresh(world, states, _config_for(hud.monitor.actor_id))
	if has_air_lab and not _is_air_lab():
		hud.arena_label.text += "    F4 空战"
		if has_free_air: hud.arena_label.text += "    F10 自由空战    G 三人"

func _write(path:String, data:Variant) -> void:
	var file := FileAccess.open(path,FileAccess.WRITE)
	if file != null: file.store_string(JSON.stringify(Recorder.portable(data),"\t")+"\n")

func _save_picture(step:int) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image != null: image.save_png(demo_dir.path_join("step-%03d.png" % step))

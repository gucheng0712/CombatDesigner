extends "res://samples/phase2/arena.gd"
## A new play process loads a complete, immutable sample world from saved resources.

const REQUEST := "user://combat_designer_timeline_request.json"
const World = preload("res://addons/combat_designer/world.gd")
const Library = preload("res://addons/combat_designer/behavior_library.gd")
var revision := ""
var selected_path := ""
var graph_path := ""
var character_path := ""
var reference_path := ""
var rig_path := ""
var trace_path := "user://combat_designer_graph_trace.json"
var charge_pending: Array[Dictionary] = []
var opponent_config: CDCharacterConfig
const CHARGE_CONFIG := preload("res://samples/phase4/charge/trainee.tres")
const SPARRING_CONFIG := preload("res://samples/phase4/charge/sparring.tres")
const AirChase = preload("res://samples/phase5/air/air_chase_target.gd")
var trial := {}
var playback_packets: Array[Dictionary] = []
var playing := false
var recording := false
var cursor := 0
var status := ""
var replay_path := ""

func _ready() -> void:
	var project_root := ProjectSettings.globalize_path("res://").simplify_path().trim_suffix("/")
	replay_path = "user://timeline-trial-%s.json" % project_root.sha256_text().left(12)
	var request: Variant = JSON.parse_string(FileAccess.get_file_as_string(REQUEST)) if FileAccess.file_exists(REQUEST) else null
	if request is Dictionary and str(request.get("project_path","")).replace("\\","/").simplify_path().trim_suffix("/") == project_root:
		selected_path = str(request.get("resource_path",""))
		graph_path = str(request.get("graph_path", ""))
		character_path = str(request.get("character_path", ""))
		reference_path = str(request.get("reference_path", ""))
		rig_path = str(request.get("rig_path", ""))
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--review-resource="):
			selected_path = option.trim_prefix("--review-resource=")
			graph_path = ""
			character_path = ""
			reference_path = ""
			rig_path = ""
		if option.begins_with("--review-graph="):
			graph_path = option.trim_prefix("--review-graph=")
	if graph_path=="res://samples/phase7/multi_graph.tres" or selected_path.begins_with("res://samples/phase7/"):
		set_physics_process(false)
		set_process_input(false)
		get_tree().change_scene_to_file.call_deferred("res://samples/phase7/multi_lab.tscn")
		return
	var error := _load_selection()
	if not error.is_empty():
		set_physics_process(false)
		set_process_input(false)
		push_error(error)
		var message := Label.new()
		message.text = error
		add_child(message)
		return
	super._ready()
	var light := world.definition_for(&"light_attack")
	var window := light.find_window(&"follow_window") if light != null else null
	print("时间轴试招 ", JSON.stringify({"pid":OS.get_process_id(), "resource":selected_path, "revision":revision,
		"follow_start":window.start_frame if window != null else null}))
	_title()

func _load_selection() -> String:
	if graph_path.is_empty():
		var config := CDCharacterConfig.for_action(selected_path)
		if config != null:
			graph_path = config.graph.resource_path
	if not graph_path.is_empty():
		if not graph_path.begins_with("res://") or not ResourceLoader.exists(graph_path):
			return "找不到已保存的行为图：" + graph_path
		var graph := ResourceLoader.load(graph_path) as CDBehaviorGraph
		if graph == null:
			return "所选文件必须是行为图：" + graph_path
		var role := CDCharacterConfig.for_graph(graph_path)
		if not character_path.is_empty():
			role = ResourceLoader.load(character_path) as CDCharacterConfig
			if role == null: return "找不到已保存的角色配置：" + character_path
		if role == null:
			role = FIGHTER_CONFIG
		fighter_config = role.duplicate() as CDCharacterConfig
		fighter_config.graph = graph
		opponent_config = fighter_config
		if graph.resource_path == CHARGE_CONFIG.graph.resource_path:
			opponent_config = SPARRING_CONFIG.duplicate() as CDCharacterConfig
			opponent_config.graph = graph
		elif role != FIGHTER_CONFIG:
			opponent_config = FIGHTER_CONFIG
		world = World.new()
		var extensions := {}
		var scripts: Dictionary = ProjectSettings.get_setting("combat_designer/authoring/extensions", {})
		for key: Variant in scripts:
			var script := ResourceLoader.load(str(scripts[key])) as Script
			if script != null and script.can_instantiate():
				var implementation := script.new() as CDExtensionType
				if implementation is AirChase:
					implementation.lock_for_actor = func(id: StringName) -> StringName:
						return &"rival" if id == &"player" and devices.locked else &""
				if world.register_extension(key, implementation):
					extensions[key] = implementation
		var issues := fighter_config.validation_errors(extensions)
		issues.append_array(opponent_config.validation_errors(extensions))
		if not issues.is_empty():
			return "\n".join(issues)
		world.trace_capacity = 8192
		revision = graph.revision()
		if selected_path.is_empty(): selected_path = graph_path
		return ""
	fighter_config = null
	if not selected_path.begins_with("res://") or not ResourceLoader.exists(selected_path):
		return "试招需要本工程中已保存的资源。请在时间轴选择资源并重置测试。"
	var selected := ResourceLoader.load(selected_path)
	if not (selected is CDBehaviorDef or selected is CDHurtRegion):
		return "试招只支持行为或角色受击区域。"
	world = World.new()
	var definitions := Catalog.SHARED_ACTIONS + Catalog.PLAYABLE_ACTIONS
	if selected is CDHurtRegion:
		if selected.part == &"" or selected.radius <= 0:
			return "受击部位需要有效标识及正半径。"
		rival_torso = selected
		if rival_torso.reference_mode != 0:
			return _setup_hurt_trial()
	else:
		var behavior := selected as CDBehaviorDef
		var existing := false
		for i in definitions.size():
			if definitions[i].behavior_id == behavior.behavior_id:
				definitions[i] = behavior
				existing = true
				break
		if not existing:
			definitions.append(behavior)
			var idle := definitions[0].duplicate(true) as CDBehaviorDef
			for rule: CDBehaviorTransition in idle.transitions:
				if rule.rule_id == &"start":
					rule.target = behavior.behavior_id
			definitions[0] = idle
	var data := []
	for action: CDBehaviorDef in definitions:
		var error := Library.validation_error(action)
		if not error.is_empty(): return error
		if not world.add_behavior(action): return "行为标识重复：" + str(action.behavior_id)
		data.append(_stored(action))
	data.append(_stored(Space.TORSO))
	data.append(_stored(rival_torso))
	revision = JSON.stringify(data).sha256_text()
	return world.configuration_error()

## A training target repeats the selected pose without firing the original attack or its events.
func _setup_hurt_trial() -> String:
	if reference_path.is_empty() or not ResourceLoader.exists(reference_path):
		return "受击区试招需要已保存的参考行为"
	var reference := ResourceLoader.load(reference_path) as CDBehaviorDef
	if reference == null:
		return "受击区参考资源必须是招式"
	var rig := ResourceLoader.load(rig_path) as CDPoseRig if ResourceLoader.exists(rig_path) else null
	var problem := rival_torso.binding_error(reference, rig)
	if not problem.is_empty():
		return "%s/%s: %s" % [reference.behavior_id, rival_torso.part, problem]
	var pose := reference.duplicate() as CDBehaviorDef
	pose.tracks = []
	pose.transitions = []
	var target := CDBehaviorNode.new()
	target.node_id = pose.behavior_id
	target.definition = pose
	opponent_config = CDCharacterConfig.new()
	opponent_config.pose_rig = rig
	opponent_config.graph = CDBehaviorGraph.new()
	opponent_config.graph.graph_id = &"hurt_preview"
	opponent_config.graph.nodes.append(target)
	opponent_config.initial_node = target.node_id
	opponent_config.hurt_node = target.node_id
	opponent_config.death_node = target.node_id
	var issues := opponent_config.validation_errors()
	if not issues.is_empty():
		return "\n".join(issues)
	fighter_config = FIGHTER_CONFIG
	revision = JSON.stringify([fighter_config.graph.revision(), opponent_config.graph.revision(),
			FileAccess.get_sha256(selected_path), FileAccess.get_sha256(rig_path) if rig != null else ""]).sha256_text()
	return ""


func _config_for(id: StringName) -> CDCharacterConfig:
	return opponent_config if id == &"rival" and opponent_config != null else fighter_config

func _restart() -> void:
	charge_pending.clear()
	super._restart()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_save_graph_trace()

func _exit_tree() -> void:
	_save_graph_trace()
	super._exit_tree()

func _save_graph_trace() -> void:
	if graph_path.is_empty() or world.world_step == 0: return
	var report := world.trace_report()
	report.merge({"schema":1, "project_path":ProjectSettings.globalize_path("res://").simplify_path().trim_suffix("/"),
		"graph_path":graph_path, "revision":revision}, true)
	_write(trace_path, report)

## Fingerprint authored values, including nested curves, independent of serializer-generated subresource IDs.
func _stored(value: Variant) -> Variant:
	if value is Resource:
		var script: Script = value.get_script()
		var result := {"type": script.resource_path if script != null else value.get_class()}
		for field: Dictionary in value.get_property_list():
			var key := String(field.name)
			if key == "trajectories_by_behavior" and value.trajectories_by_behavior.is_empty():
				continue
			if int(field.usage) & PROPERTY_USAGE_STORAGE and key not in ["script","resource_name","resource_local_to_scene","resource_scene_unique_id"]:
				result[key] = _stored(value.get(key))
		return result
	if value is Dictionary:
		var entries := {}
		for key: Variant in value:
			entries[key] = _stored(value[key])
		return entries
	if value is Array:
		var items := []
		for item: Variant in value: items.append(_stored(item))
		return items
	return var_to_str(value)

func _title() -> void:
	get_window().title = "%s · 修订 %s · T 录制/保存试招  Y 重放 · %s" % [selected_path.get_file(), revision.left(12), status]

func _draw_hud(states: Dictionary) -> void:
	super._draw_hud(states)
	hud.recording.text += "    ·    试招 %s    T 录制/保存    Y 重放    %s" % [revision.left(8), status]
	if not graph_path.is_empty():
		hud.recording.text += "    F8 保存追踪"
		if fighter_config.initial_node == &"ready": hud.recording.text += "    按住 C 蓄力，松开释放"

func _input(event: InputEvent) -> void:
	if not is_node_ready(): return
	if event is InputEventKey and not event.echo and event.physical_keycode == KEY_C and not playing \
			and fighter_config != null and fighter_config.initial_node == &"ready":
		if not world.paused or pause_input:
			charge_pending.append({"actor":&"player", "intent":&"charge", "pressed":event.pressed})
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F8 and not graph_path.is_empty():
			_save_graph_trace()
			status = "已导出行为图追踪"
			_title()
			return
		if event.keycode == KEY_T:
			if recording: finish_recording()
			else: begin_recording()
			return
		if event.keycode == KEY_Y:
			play_recording()
			return
	if not playing: super._input(event)

func begin_recording() -> void:
	playing = false
	world.set_paused(false)
	_restart()
	trial = {"format":2, "revision":revision, "resource":selected_path, "preset":preset, "third":third,
		"target_axes":devices.target_relative_locked_movement, "packets":[]}
	recording = true
	status = "正在录制"
	_title()

func finish_recording() -> void:
	recording = false
	var file := FileAccess.open(replay_path,FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(trial) + "\n")
		file.close()
		status = "已保存 %d 步" % trial.packets.size()
	else:
		status = "录制保存失败"
	_title()

func play_recording() -> bool:
	if recording: finish_recording()
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(replay_path)) if FileAccess.file_exists(replay_path) else null
	if not (saved is Dictionary and int(saved.get("format",0)) in [1,2] and saved.get("packets") is Array and not saved.packets.is_empty()
			and saved.get("revision") is String and int(saved.get("preset",-1)) in [0,1,2,3] and saved.get("third") is bool
			and saved.get("target_axes") is bool):
		status = "暂无可重放的试招"
		_title()
		return false
	var decoded: Array[Dictionary] = []
	for item: Variant in saved.packets:
		var packet: Variant = null
		if item is String:
			packet = str_to_var(item) if saved.format == 1 else Marshalls.base64_to_variant(item, false)
		if not (packet is Dictionary and packet.get("move") is Vector3 and packet.get("aim") is Vector3
				and packet.get("inputs") is Array and packet.get("commands") is Array and packet.get("locked") is bool
				and packet.get("device") != null and packet.get("locked_movement_axes") != null):
			status = "试招文件损坏，第 %d 步无法读取" % (decoded.size()+1)
			_title()
			return false
		decoded.append(packet)
	playback_packets = decoded
	trial = saved
	cursor = 0
	preset = int(trial.preset)
	third = bool(trial.third)
	world.set_paused(false)
	_restart()
	devices.target_relative_locked_movement = bool(trial.target_axes)
	playing = true
	status = "同修订重放" if trial.revision == revision else "资源修订不一致：录制 %s，当前 %s" % [str(trial.revision).left(12),revision.left(12)]
	print(status)
	_title()
	return true

func _player_packet(next: int, player: Vector3, rival: Vector3) -> Dictionary:
	if playing and cursor >= playback_packets.size():
		playing = false
		status += " · 重放结束"
		_title()
	if playing:
		var packet := playback_packets[cursor]
		cursor += 1
		devices.locked = bool(packet.locked)
		devices.target_relative_locked_movement = packet.locked_movement_axes == "target"
		return packet
	var packet := super._player_packet(next, player, rival)
	packet.inputs.append_array(charge_pending)
	charge_pending.clear()
	if recording:
		trial.packets.append(Marshalls.variant_to_base64(packet, false))
	return packet

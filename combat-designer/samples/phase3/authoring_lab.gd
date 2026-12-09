extends "res://samples/phase2/arena.gd"
## A new play process loads a complete, immutable sample world from saved resources.

const REQUEST := "user://combat_designer_timeline_request.json"
const World = preload("res://addons/combat_designer/world.gd")
const Library = preload("res://addons/combat_designer/behavior_library.gd")
var revision := ""
var selected_path := ""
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
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--review-resource="):
			selected_path = option.trim_prefix("--review-resource=")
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
	var window := world.definition_for(&"light_attack").find_window(&"follow_window")
	print("时间轴试招 ", JSON.stringify({"pid":OS.get_process_id(), "resource":selected_path, "revision":revision,
		"follow_start":window.start_frame if window != null else null}))
	_title()

func _load_selection() -> String:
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

## Fingerprint authored values, including nested curves, independent of serializer-generated subresource IDs.
func _stored(value: Variant) -> Variant:
	if value is Resource:
		var script: Script = value.get_script()
		var result := {"type": script.resource_path if script != null else value.get_class()}
		for field: Dictionary in value.get_property_list():
			var key := String(field.name)
			if int(field.usage) & PROPERTY_USAGE_STORAGE and key not in ["script","resource_name","resource_local_to_scene","resource_scene_unique_id"]:
				result[key] = _stored(value.get(key))
		return result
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

func _input(event: InputEvent) -> void:
	if not is_node_ready(): return
	if event is InputEventKey and event.pressed and not event.echo:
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
	if recording:
		trial.packets.append(Marshalls.variant_to_base64(packet, false))
	return packet

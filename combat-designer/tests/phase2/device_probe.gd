extends Node
## Replays raw constructed Godot events through both production device adapters.
## Each lane owns its own Jolt space and records actual committed world outcomes.
const Controls = preload("res://samples/phase2/devices/arena_input.gd")
const Recorder = preload("res://samples/phase2/devices/session_recorder.gd")
const Catalog = preload("res://samples/phase2/actions/catalog.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Fixture = preload("collision_fixture.gd")
const World = preload("res://addons/combat_designer/world.gd")
const Definition = preload("res://addons/combat_designer/behavior_def.gd")
const Rule = preload("res://addons/combat_designer/behavior_transition.gd")

const CASES: Dictionary = {"combat": 204, "press_bearing": 26, "decision_bearing": 26, "interrupt": 70}
const PAD_ID: int = 77
var lanes: Array[Dictionary] = []
var tick: int = -3
var errors: Array[String] = []
var checks: Dictionary = {}
var milestones: Dictionary = {}
var compared_pairs: int = 0
var trace: FileAccess
var destination: String = "user://phase2-device-probe"

func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--device-test-out="):
			destination = arg.trim_prefix("--device-test-out=")
	destination = ProjectSettings.globalize_path(destination)
	DirAccess.make_dir_recursive_absolute(destination)
	trace = FileAccess.open(destination.path_join("intent-pairs.jsonl"), FileAccess.WRITE)
	if not trace:
		push_error("Device probe output could not be opened")
		get_tree().quit(2)
		return
	for scenario: String in CASES:
		milestones[scenario] = []
		for is_pad: bool in [false, true]:
			lanes.append(_new_lane(scenario, is_pad))
	_check_analog()

func _new_lane(scenario: String, is_pad: bool) -> Dictionary:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	Fixture.floor_body(viewport)
	var world := Catalog.new_world(Catalog.MULTI_HIT_EXAMPLE)
	var spatial := Space.new()
	var start: StringName = &"idle"
	var bearing_probe := scenario.ends_with("bearing")
	if bearing_probe:
		var action := preload("res://samples/phase2/actions/light_attack.tres").duplicate(true) as Definition
		action.behavior_id = &"direction_probe"
		for element: Resource in action.transitions:
			var rule := element as Rule
			if rule.rule_id == &"finisher":
				rule.required_hit = &""
				rule.required_direction = &"forward"
				rule.direction_at_decision = scenario == "decision_bearing"
		world.add_behavior(action)
		start = action.behavior_id
	var foe := Vector3(3.8, 0.002, 0) if bearing_probe else Vector3(0, 0.002, -1.58)
	world.add_actor(&"player", start, 100)
	world.add_actor(&"rival", &"idle", 100)
	spatial.register_actor(&"player", Fixture.actor(viewport, Vector3(0, 0.002, 0)))
	spatial.register_actor(&"rival", Fixture.actor(viewport, foe, Vector3.BACK))
	world.spatial_step = spatial.advance
	return {"case":scenario, "pad":is_pad, "world":world, "spatial":spatial, "adapter":Controls.new()}

func _physics_process(_delta: float) -> void:
	tick += 1
	if tick < 1:
		return
	for lane_index: int in range(0, lanes.size(), 2):
		var k := lanes[lane_index]
		if tick > int(CASES[k.case]):
			continue
		var key_result := _advance(k)
		var pad_result := _advance(lanes[lane_index + 1])
		compared_pairs += 1
		var match_result: bool = key_result.semantic == pad_result.semantic
		if not match_result and errors.is_empty():
			errors.append("First difference: %s step %d" % [k.case,tick])
		trace.store_line(JSON.stringify(Recorder.portable({"case":k.case, "step":tick, "equal":match_result,
			"keyboard_mouse":key_result, "joypad":pad_result})))
		for event: Dictionary in key_result.semantic.events:
			if event.kind in ["hit","block","cost","transition","request_rejected","input_consume","input_invalid","input_expire"]:
				milestones[k.case].append({"step":tick,"event":event})
		if k.case == "combat":
			if tick in [11,12,13,14]:
				var one_left := false
				for edge: Dictionary in key_result.semantic.actors.player.inputs:
					if edge.intent == &"special" and edge.pressed and edge.remaining == 1:
						one_left = true
				checks["ttl_1_step_%d" % tick] = one_left
			if tick == 13:
				checks["frozen_press_release_order"] = key_result.semantic.inputs.size() == 4 and key_result.semantic.inputs[0].pressed and not key_result.semantic.inputs[1].pressed and key_result.semantic.inputs[2].pressed and not key_result.semantic.inputs[3].pressed
			if tick == int(CASES.combat):
				checks["combat_ends_idle"] = key_result.semantic.actors.player.behavior == &"idle"
	if tick >= int(CASES.combat):
		_finish()

func _advance(lane: Dictionary) -> Dictionary:
	var spatial: Space = lane.spatial
	var world: World = lane.world
	if lane.case != "interrupt" and tick == 1:
		_action(lane, "lock")
	if lane.case == "combat":
		match tick:
			1: _action(lane, "attack")
			4: _action(lane, "special") # TTL=9, one usable step left at first contact.
			13:
				_action(lane, "attack")
				_action(lane, "attack")
			58: _button(lane,"guard",true)
			110: _button(lane,"guard",false)
			116: _action(lane,"dodge")
			139: _action(lane,"jump")
			143: _action(lane,"attack")
	elif lane.case.ends_with("bearing"):
		if tick == 12:
			_move_toward_locked_target(lane, true)
			_action(lane,"special")
			_move_toward_locked_target(lane, false)
		if tick == 13:
			spatial.teleport(&"rival", Vector3(-3.8, 0.002, 0))
	elif lane.case == "interrupt":
		match tick:
			8: _action(lane, "special")
			13: _action(lane, "dodge")
	var controls: Controls = lane.adapter
	var p := spatial.bodies[&"player"].global_position
	var t := spatial.bodies[&"rival"].global_position
	var packet := controls.sample(&"player", null, p, t, &"rival", tick)
	spatial.drive(&"player", packet.move, packet.aim)
	spatial.drive(&"rival", Vector3.ZERO, (p-t).normalized())
	var inputs: Array = packet.inputs.duplicate()
	if (lane.case == "combat" and tick == 60) or (lane.case == "interrupt" and tick == 1):
		inputs.append({"actor":&"rival","intent":&"attack","pressed":true})
	var report := world.step(inputs)
	var actors: Dictionary = report.actors.duplicate(true)
	for state: Dictionary in actors.values():
		state.inputs = _strip_device(state.inputs)
	var semantic := {"inputs":_strip_device(packet.inputs),"move":packet.move,"aim":packet.aim,"guard":packet.guard,
		"locked":packet.locked,"actors":actors,"events":report.events,
		"contacts":report.spatial.contacts,"grounded":report.spatial.movement.player.grounded,
		"landed":report.spatial.movement.player.landed}
	return {"semantic":semantic,"device":packet.device,"device_id":packet.device_id,"raw":packet.raw}

func _strip_device(edges: Array) -> Array:
	var result: Array = edges.duplicate(true)
	for edge: Dictionary in result:
		edge.erase("device")
		edge.erase("device_id")
	return result

func _move_toward_locked_target(lane: Dictionary, down: bool) -> void:
	# The probe places the opponent on screen right, then swaps it to screen left.
	if lane.pad:
		var event := InputEventJoypadMotion.new()
		event.device = PAD_ID
		event.axis = JOY_AXIS_LEFT_X
		event.axis_value = 1.0 if down else 0.0
		_ingest(lane, event)
	else:
		var key := InputEventKey.new()
		key.physical_keycode = KEY_D
		key.pressed = down
		_ingest(lane, key)

func _action(lane: Dictionary, action: String) -> void:
	_button(lane,action,true)
	_button(lane,action,false)

func _button(lane: Dictionary, action: String, down: bool) -> void:
	if lane.pad:
		var pad := InputEventJoypadButton.new()
		pad.device = PAD_ID
		pad.button_index = Controls.PAD_ACTIONS.find_key(StringName(action))
		pad.pressed = down
		_ingest(lane,pad)
	elif action in ["attack","guard"]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT if action == "attack" else MOUSE_BUTTON_RIGHT
		mouse.pressed = down
		_ingest(lane,mouse)
	else:
		var key := InputEventKey.new()
		key.physical_keycode = Controls.KEY_ACTIONS.find_key(StringName(action))
		key.pressed = down
		_ingest(lane,key)

func _ingest(lane: Dictionary, event: InputEvent) -> void:
	var spatial: Space = lane.spatial
	var adapter: Controls = lane.adapter
	adapter.ingest(event,null,spatial.bodies[&"player"].global_position,spatial.bodies[&"rival"].global_position,&"rival")

func _check_analog() -> void:
	var control := Controls.new()
	var sequence: Array[float] = []
	for value: float in [0.11,0.5,1.0,0.0]:
		var axis := InputEventJoypadMotion.new()
		axis.device = PAD_ID
		axis.axis = JOY_AXIS_LEFT_X
		axis.axis_value = value
		control.ingest(axis,null,Vector3.ZERO,Vector3.FORWARD,&"rival")
		if value == 1.0:
			var attack := InputEventJoypadButton.new()
			attack.device = PAD_ID
			attack.button_index = JOY_BUTTON_X
			attack.pressed = true
			control.ingest(attack,null,Vector3.ZERO,Vector3.FORWARD,&"rival")
		if value != 1.0:
			var packet := control.sample(&"player",null,Vector3.ZERO,Vector3.FORWARD,&"rival",1)
			sequence.append(packet.move.length())
			if value == 0.0:
				checks["return_keeps_press_snapshot"] = packet.inputs.size() == 1 and is_equal_approx(packet.inputs[0].strength,1.0)
		else:
			var measured := Controls.new()
			measured.ingest(axis,null,Vector3.ZERO,Vector3.FORWARD,&"rival")
			sequence.append(measured.sample(&"player",null,Vector3.ZERO,Vector3.FORWARD,&"rival",1).move.length())
	checks["deadzone_half_full_center"] = sequence[0] == 0.0 and sequence[1] > 0.0 and sequence[1] < sequence[2] and is_equal_approx(sequence[2],1.0) and sequence[3] == 0.0

	var aim_axis := InputEventJoypadMotion.new()
	aim_axis.device = PAD_ID
	aim_axis.axis = JOY_AXIS_RIGHT_X
	aim_axis.axis_value = 0.72
	control.ingest(aim_axis,null,Vector3.ZERO,Vector3.FORWARD,&"rival")
	var pushed := control.sample(&"player",null,Vector3.ZERO,Vector3.FORWARD,&"rival",2)
	aim_axis.axis_value = 0.0
	control.ingest(aim_axis,null,Vector3.ZERO,Vector3.FORWARD,&"rival")
	var centered := control.sample(&"player",null,Vector3.ZERO,Vector3.FORWARD,&"rival",3)
	checks["right_stick_center_retains_aim"] = pushed.aim.is_equal_approx(Vector3.RIGHT) and centered.aim.is_equal_approx(pushed.aim)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_E
	key.pressed = true
	control.ingest(key,null,Vector3.ZERO,Vector3.FORWARD,&"rival")
	key.echo = true
	control.ingest(key,null,Vector3.ZERO,Vector3.FORWARD,&"rival")
	key.echo = false
	key.pressed = false
	control.ingest(key,null,Vector3.ZERO,Vector3.FORWARD,&"rival")
	var tapped := control.sample(&"player",null,Vector3.ZERO,Vector3.FORWARD,&"rival",4)
	checks["keyboard_auto_repeat_filtered"] = tapped.inputs.size() == 2 and tapped.inputs[0].pressed and not tapped.inputs[1].pressed
func _found(scenario: String, kind: String, id: String = "", key: String = "", value: Variant = null) -> bool:
	for entry: Dictionary in milestones[scenario]:
		var event: Dictionary = entry.event
		if event.kind == kind and (id.is_empty() or event.id == id) and (key.is_empty() or event.get(key) == value):
			return true
	return false

func _finish() -> void:
	set_physics_process(false)
	trace.close()
	for action: String in ["light_follow","guard","dodge","jump","air_attack","fall","land"]:
		checks["entered_" + action] = _found("combat","transition","","target",action)
	checks["actual_hits"] = _found("combat","hit","strike_a")
	checks["actual_block"] = _found("combat","block","strike_a")
	checks["actual_cost"] = _found("combat","cost","dodge","amount",8)
	checks["expired_not_revived"] = _found("combat","input_expire","special") and not _found("combat","input_consume","special")
	checks["one_batch_one_follow"] = _found("combat","input_invalid","attack","reason","same_batch")
	checks["interrupt_invalidated_old"] = _found("interrupt","input_invalid","special","reason","interrupted")
	checks["post_interrupt_new_edge"] = _found("interrupt","input_expire","dodge") or _found("interrupt","input_consume","dodge")
	checks["pressed_before_swap_wins"] = _found("press_bearing","transition","finisher","target","special")
	checks["current_bearing_rejected"] = _found("decision_bearing","request_rejected","finisher","reason","direction") and not _found("decision_bearing","input_consume","special")
	for name: String in checks:
		if not checks[name]:
			errors.append(name)
	var summary := {"pass":errors.is_empty(),"errors":errors,"checks":checks,"cases":CASES,
		"source":"constructed Godot InputEvents; per-device replay, not physical operation",
		"engine":Engine.get_version_info(),"executable":OS.get_executable_path(),
		"pairs_compared":compared_pairs, "milestones":milestones,"gamepads":Controls.joy_inventory()}
	var file := FileAccess.open(destination.path_join("results.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify(Recorder.portable(summary),"\t")+"\n")
	file.close()
	print("I1_DEVICE_EQUIVALENCE pass=", errors.is_empty(), " errors=",errors," output=",destination)
	get_tree().quit(0 if errors.is_empty() else 1)



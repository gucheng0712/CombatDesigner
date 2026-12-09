extends RefCounted
## Captures edges immediately, then hands them to the next physics tick in order.
## Both human devices use the same world-space intent contract.

const STICK_DEADZONE: float = 0.18
const PointerPicker = preload("pointer_picker.gd")
const KEY_ACTIONS: Dictionary = {
	KEY_E: &"special", KEY_SHIFT: &"dodge", KEY_SPACE: &"jump", KEY_Q: &"lock",
	KEY_R: &"reset", KEY_TAB: &"preset", KEY_C: &"camera", KEY_F3: &"debug",
	KEY_F1: &"help", KEY_F8: &"capture", KEY_V: &"lock_axes",
}
const PAD_ACTIONS: Dictionary = {
	JOY_BUTTON_X: &"attack", JOY_BUTTON_Y: &"special", JOY_BUTTON_B: &"dodge",
	JOY_BUTTON_A: &"jump", JOY_BUTTON_LEFT_SHOULDER: &"guard",
	JOY_BUTTON_RIGHT_STICK: &"lock", JOY_BUTTON_START: &"reset",
	JOY_BUTTON_DPAD_RIGHT: &"preset", JOY_BUTTON_DPAD_UP: &"camera",
	JOY_BUTTON_DPAD_DOWN: &"debug", JOY_BUTTON_BACK: &"help", JOY_BUTTON_DPAD_LEFT: &"capture",
	JOY_BUTTON_RIGHT_SHOULDER: &"lock_axes",
}
const COMMANDS: Array[StringName] = [&"reset", &"preset", &"camera", &"debug", &"help", &"capture"]
const MOVEMENT_KEYS: Array[int] = [KEY_W, KEY_A, KEY_S, KEY_D]

var locked: bool = false
var target_relative_locked_movement: bool = ProjectSettings.get_setting(
		"combat_designer/playtest/target_relative_locked_movement", false)
var active_device: String = "keyboard_mouse"
var joy_id: int = -1
var input_lifetime: int = 9
var _pressed_keys: Dictionary = {}
var _held_actions: Dictionary = {}
var _left: Vector2 = Vector2.ZERO
var _right: Vector2 = Vector2.ZERO
var _last_aim: Vector3 = Vector3.FORWARD
var _mouse_position: Vector2
var _mouse_valid: bool = false
var _edges: Array[Dictionary] = []
var _commands: Array[StringName] = []
var _raw: Array[Dictionary] = []
var _sequence: int = 0
var _picker: PointerPicker
var _lock_forward := Vector3.ZERO


func bind_pointer_scene(player_view: Node3D, opponent_view: Node3D, environment: Node3D) -> void:
	_picker = PointerPicker.new(player_view, opponent_view, environment)


static func joy_inventory() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for id: int in Input.get_connected_joypads():
		result.append({"device_id": id, "name": Input.get_joy_name(id), "guid": Input.get_joy_guid(id),
			"info": Input.get_joy_info(id), "mapped": Input.is_joy_known(id)})
	return result


func reset(initial_aim: Vector3 = Vector3.FORWARD) -> void:
	release_all()
	_edges.clear()
	_raw.clear()
	_sequence = 0
	locked = false
	_lock_forward = Vector3.ZERO
	_mouse_valid = false
	_last_aim = initial_aim.normalized()


func release_all() -> void:
	# Losing focus clears continuous movement and synthesizes only the release
	# needed to leave an already-held guard. Pending attacks cannot leak back in.
	var guard_was_down: bool = _guard_down()
	_pressed_keys.clear()
	_held_actions.clear()
	_left = Vector2.ZERO
	_right = Vector2.ZERO
	_commands.clear()
	_edges.clear()
	if guard_was_down:
		_sequence += 1
		_edges.append({"intent": &"guard", "pressed": false, "device": active_device,
			"device_id": joy_id if active_device == "joypad" else -1,
			"world_direction": Vector3.ZERO, "strength": 0.0,
			"target_id": &"", "target_direction": Vector3.ZERO, "edge_sequence": _sequence,
			"ttl": input_lifetime})


func disconnect_joy(id: int) -> void:
	if id == joy_id:
		release_all()
		joy_id = -1
		active_device = "keyboard_mouse"


func ingest(event: InputEvent, camera: Camera3D, player_pos: Vector3, foe_pos: Vector3,
		foe_id: StringName) -> void:
	var intent: StringName
	var pressed: bool = false
	var device: String = "keyboard_mouse"
	var id: int = -1
	var raw: Dictionary = {}
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.echo:
			return
		var code: int = key.physical_keycode if key.physical_keycode else key.keycode
		if code not in MOVEMENT_KEYS and not KEY_ACTIONS.has(code):
			return
		if key.pressed == _pressed_keys.has(code):
			return
		if key.pressed:
			_pressed_keys[code] = true
		else:
			_pressed_keys.erase(code)
		intent = KEY_ACTIONS.get(code, &"")
		pressed = key.pressed
		raw = {"type": "key", "code": code, "down": pressed}
	elif event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		_mouse_position = motion.position
		_mouse_valid = true
		if motion.relative.length_squared() < 0.01:
			return
		raw = {"type": "pointer", "pixel": [motion.position.x, motion.position.y]}
	elif event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
			return
		_mouse_position = button.position
		_mouse_valid = true
		intent = &"attack" if button.button_index == MOUSE_BUTTON_LEFT else &"guard"
		pressed = button.pressed
		raw = {"type": "mouse_button", "button": button.button_index, "down": pressed,
			"pixel": [button.position.x, button.position.y]}
	elif event is InputEventJoypadButton:
		var button := event as InputEventJoypadButton
		if not PAD_ACTIONS.has(button.button_index) or not _select_pad(button.device):
			return
		device = "joypad"
		id = button.device
		intent = PAD_ACTIONS[button.button_index]
		pressed = button.pressed
		raw = {"type": "joy_button", "button": button.button_index, "down": pressed}
	elif event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		if motion.axis not in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]:
			return
		if joy_id >= 0 and joy_id != motion.device:
			return
		match motion.axis:
			JOY_AXIS_LEFT_X: _left.x = motion.axis_value
			JOY_AXIS_LEFT_Y: _left.y = motion.axis_value
			JOY_AXIS_RIGHT_X: _right.x = motion.axis_value
			JOY_AXIS_RIGHT_Y: _right.y = motion.axis_value
		device = "joypad"
		id = motion.device
		raw = {"type": "joy_axis", "axis": motion.axis, "value": motion.axis_value}
		# An idle pad need not steal a mouse-controlled camera or its prompts.
		if _left.length() > STICK_DEADZONE or _right.length() > STICK_DEADZONE:
			_select_pad(id)
			active_device = device
	else:
		return
	raw["device"] = device
	raw["device_id"] = id
	_raw.append(raw)
	if not event is InputEventJoypadMotion:
		active_device = device
	if intent.is_empty():
		return
	var action_key := "%s/%s" % [device, intent]
	if pressed == _held_actions.has(action_key):
		return
	if pressed:
		_held_actions[action_key] = true
	else:
		_held_actions.erase(action_key)
	if intent == &"lock":
		if pressed:
			locked = not locked
			_lock_forward = Vector3.ZERO
		return
	if intent == &"lock_axes":
		if pressed:
			target_relative_locked_movement = not target_relative_locked_movement
			_lock_forward = Vector3.ZERO
		return
	if intent in COMMANDS:
		if pressed:
			_commands.append(intent)
		return
	var move := _move(camera, player_pos, foe_pos, foe_id)
	var target_direction := _horizontal(foe_pos - player_pos).normalized() if locked and foe_id != &"" else Vector3.ZERO
	_sequence += 1
	var edge := {"intent": intent, "pressed": pressed, "device": device, "device_id": id,
		"edge_sequence": _sequence, "world_direction": move.normalized(), "strength": move.length(),
		"target_id": foe_id if locked else &"", "target_direction": target_direction, "ttl": input_lifetime}
	if pressed and not locked and device == "keyboard_mouse" and intent in [&"attack", &"special"] and _mouse_valid:
		var cursor := _mouse_aim(camera, player_pos, foe_pos, foe_id)
		edge["aim_direction"] = cursor.direction
		edge["aim_target"] = cursor.target
	_edges.append(edge)


func _mouse_aim(camera: Camera3D, player_pos: Vector3, foe_pos: Vector3, foe_id: StringName) -> Dictionary:
	var result := {"direction": _last_aim, "target": &""}
	if camera == null or not camera.is_inside_tree():
		return result
	if _picker != null and foe_id != &"" and _picker.hits_opponent(camera, _mouse_position):
		var bearing := _horizontal(foe_pos - player_pos)
		if bearing.length_squared() > 0.00001: result.direction = bearing.normalized()
		result.target = foe_id
		return result
	var origin := camera.project_ray_origin(_mouse_position)
	var ray := camera.project_ray_normal(_mouse_position)
	if absf(ray.y) > 0.0001:
		var travel := (player_pos.y - origin.y) / ray.y
		var toward := _horizontal(origin + ray * travel - player_pos)
		if travel >= 0.0 and toward.length_squared() > 0.00001:
			result.direction = toward.normalized()
	return result


func sample(actor_id: StringName, camera: Camera3D, player_pos: Vector3, foe_pos: Vector3,
		foe_id: StringName, next_world_step: int) -> Dictionary:
	var move := _move(camera, player_pos, foe_pos, foe_id)
	var aim: Vector3 = Vector3.ZERO
	var aim_target: StringName = &""
	if locked and foe_id != &"":
		aim = _horizontal(foe_pos - player_pos)
		aim_target = foe_id
	elif active_device == "joypad":
		aim = _world_axes(_stick(_right), camera)
	elif _mouse_valid:
		var cursor := _mouse_aim(camera, player_pos, foe_pos, foe_id)
		aim = cursor.direction
		aim_target = cursor.target
	if aim.length_squared() > 0.00001:
		_last_aim = aim.normalized()
	for index in range(_edges.size()):
		_edges[index]["actor"] = actor_id
		_edges[index]["sampled_step"] = next_world_step
		_edges[index]["order"] = index
	var packet := {"inputs": _edges, "move": move, "aim": _last_aim, "guard": _guard_down(),
			"locked_movement_axes": "target" if target_relative_locked_movement else "camera",
			"locked": locked, "aim_target": aim_target, "commands": _commands, "device": active_device, "raw": _raw,
		"device_id": joy_id if active_device == "joypad" else -1, "world_step": next_world_step}
	_edges = []
	_commands = []
	_raw = []
	return packet


func _select_pad(id: int) -> bool:
	if joy_id < 0:
		joy_id = id
	return joy_id == id


func _guard_down() -> bool:
	return _held_actions.has("joypad/guard") or _held_actions.has("keyboard_mouse/guard")


func _move(camera: Camera3D, player_pos: Vector3, foe_pos: Vector3, foe_id: StringName) -> Vector3:
	var axis: Vector2
	if active_device == "joypad":
		axis = _stick(_left)
	else:
		axis = Vector2(int(_pressed_keys.has(KEY_D)) - int(_pressed_keys.has(KEY_A)),
			int(_pressed_keys.has(KEY_S)) - int(_pressed_keys.has(KEY_W))).limit_length(1.0)
	if target_relative_locked_movement and locked and foe_id != &"":
		var forward := _horizontal(foe_pos - player_pos)
		if forward.length_squared() > 0.00001: _lock_forward = forward.normalized()
		if not _lock_forward.is_zero_approx():
			return _lock_forward.cross(Vector3.UP) * axis.x - _lock_forward * axis.y
	return _world_axes(axis, camera)


static func _world_axes(axis: Vector2, camera: Camera3D) -> Vector3:
	var right := Vector3.RIGHT
	var forward := Vector3.FORWARD
	if camera != null:
		right = _horizontal(camera.global_transform.basis.x).normalized()
		if right.is_zero_approx():
			right = Vector3.RIGHT
		forward = Vector3.UP.cross(right)
	return right * axis.x - forward * axis.y


static func _horizontal(value: Vector3) -> Vector3:
	return Vector3(value.x, 0.0, value.z)


static func _stick(raw: Vector2) -> Vector2:
	var magnitude := minf(raw.length(), 1.0)
	if magnitude <= STICK_DEADZONE:
		return Vector2.ZERO
	return raw.normalized() * ((magnitude - STICK_DEADZONE) / (1.0 - STICK_DEADZONE))

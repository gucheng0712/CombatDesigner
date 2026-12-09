extends Node
## Exercise the shipping arena with constructed Godot input events and sample the posed rig.
const ArenaScene = preload("res://samples/phase2/arena.tscn")
const Arena = preload("res://samples/phase2/arena.gd")
const Recorder = preload("res://samples/phase2/devices/session_recorder.gd")
const LANES := {
	"triple":165,
	"locomotion":105, "ground_attack":80, "held_attack":96, "combo":112,
	"special":97, "special_miss":85, "air_guard_dodge":157, "guard_impact":126,
}

var arena: Arena
var destination := "user://motion-check"
var lane_index := 0
var tick := -2
var trace: FileAccess

func _ready() -> void:
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--motion-out="):
			destination = option.trim_prefix("--motion-out=")
	destination = ProjectSettings.globalize_path(destination)
	DirAccess.make_dir_recursive_absolute(destination)
	trace = FileAccess.open(destination.path_join("pose-steps.jsonl"), FileAccess.WRITE)
	if trace == null:
		push_error("Could not open motion-check trace")
		get_tree().quit(2)
		return
	arena = ArenaScene.instantiate() as Arena
	add_child(arena)
	arena.set_physics_process(false)
	arena.set_process_input(false)
	arena.debug = true
	arena.overlay.hide()

func _key(code: Key, pressed: bool) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = code
	key.keycode = code
	key.pressed = pressed
	arena._input(key)

func _mouse(button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.position = arena.camera.unproject_position(arena.space.bodies[&"rival"].global_position)
	event.pressed = pressed
	arena._input(event)

func _press_attack() -> void:
	_mouse(MOUSE_BUTTON_LEFT, true)
	_mouse(MOUSE_BUTTON_LEFT, false)

func _supply(lane: String) -> void:
	if tick == 1 and lane != "locomotion":
		_key(KEY_Q, true)
		_key(KEY_Q, false)
	match lane:
		"locomotion":
			match tick:
				4: _key(KEY_A, true)
				24: _key(KEY_A, false)
				35:
					_key(KEY_Q, true)
					_key(KEY_Q, false)
					_key(KEY_A, true)
				65: _key(KEY_A, false)
		"ground_attack":
			if tick == 4: _press_attack()
		"held_attack":
			if tick == 4: _mouse(MOUSE_BUTTON_LEFT, true)
			if tick == 83: _mouse(MOUSE_BUTTON_LEFT, false)
		"combo":
			if tick in [4,47]: _press_attack()
		"triple":
			if tick in [4,46,84]: _press_attack()
		"special", "special_miss":
			if tick == 4: _press_attack()
			if tick == 47:
				_key(KEY_E, true)
				_key(KEY_E, false)
		"guard_impact":
			if tick == 3: _mouse(MOUSE_BUTTON_RIGHT, true)
			if tick == 58: _mouse(MOUSE_BUTTON_RIGHT, false)
		"air_guard_dodge":
			match tick:
				4: _mouse(MOUSE_BUTTON_RIGHT, true)
				30: _mouse(MOUSE_BUTTON_RIGHT, false)
				38: _key(KEY_SPACE, true)
				39: _key(KEY_SPACE, false)
				47: _press_attack()
				109: _key(KEY_SHIFT, true)
				110: _key(KEY_SHIFT, false)

func _physics_process(_delta: float) -> void:
	if arena == null: return
	tick += 1
	if tick < 1: return
	var lane: String = LANES.keys()[lane_index]
	if tick == 1:
		arena.preset = 2 if lane == "guard_impact" else 0
		arena._restart()
		if lane == "special_miss":
			var rival: CharacterBody3D = arena.space.bodies[&"rival"]
			var player: CharacterBody3D = arena.space.bodies[&"player"]
			var away := (rival.position-player.position).normalized()
			arena.space.teleport(&"rival", rival.position + away*2.5, -away)
	_supply(lane)
	arena._physics_process(1.0 / 60.0)
	var body: CharacterBody3D = arena.space.bodies[&"player"]
	var target: CharacterBody3D = arena.space.bodies[&"rival"]
	var view: Node3D = arena.views[&"player"]
	if not view.has_method("motion_landmarks") or not view.has_method("animation_state"):
		push_error("Playable fighter does not expose required pose landmarks")
		get_tree().quit(2)
		return
	var state: Dictionary = arena.world.snapshot().actors[&"player"]
	var anim: Dictionary = view.call("animation_state")
	var marks: Dictionary = view.call("motion_landmarks")
	var local_marks: Dictionary = {}
	for key: Variant in [&"hips", &"sword_hand", &"sword_tip", &"shield_hand", &"left_ankle", &"right_ankle"]:
		var point: Variant = marks.get(key)
		if not point is Vector3:
			push_error("Invalid fighter pose landmark: %s" % key)
			get_tree().quit(2)
			return
		local_marks[key] = body.to_local(point)
	var areas: Array[Dictionary] = []
	for shape: Dictionary in arena.space.debug_shapes:
		if shape.kind == "attack" and shape.actor == &"player":
			areas.append({"region":shape.region, "center":body.to_local(shape.pos), "radius":shape.radius})
	var events: Array[Dictionary] = []
	for event: Dictionary in arena.world._events:
		if event.kind in ["frame", "event", "attack", "input", "input_consume", "hit", "block",
				"transition", "request_rejected", "frozen"]:
			events.append(event)
	var row := {"case":lane, "step":tick, "locked":arena.devices.locked, "state":state,
		"anim":anim, "markers_local":local_marks, "player":body.global_position, "foe":target.global_position,
		"facing":-body.global_basis.z, "areas":areas, "events":events}
	trace.store_line(JSON.stringify(Recorder.portable(row)))
	if tick == int(LANES[lane]):
		lane_index += 1
		tick = 0
		if lane_index >= LANES.size():
			trace.close()
			print("Completed motion captures from the playable arena")
			get_tree().quit()

extends Node
## Drive the same courtyard and input adapter as the executable, with separate graph diagnostics.
const Arena = preload("res://samples/phase2/arena.gd")
const Portable = preload("res://samples/phase2/devices/session_recorder.gd")
const ROUTES := ["near_attack", "near_special", "far_special", "far_attack", "interrupt", "paused", "silent", "truncated"]
const GRAPH_PATH := "res://samples/phase4/playable_graph.tres"
const STEPS := 85

class SparringArena extends Arena:
	var counter := false
	func _opponent(inputs: Array, next: int) -> void:
		super._opponent(inputs, next)
		if counter and next == 29:
			inputs.append({"actor":&"rival", "intent":&"attack", "pressed":true})

var arena := SparringArena.new()
var route_index := 0
var tick := 0
var destination := ""
var rows: Array[Dictionary] = []

func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--evidence-dir="): destination = argument.trim_prefix("--evidence-dir=")
	if destination.is_empty():
		get_tree().quit(2)
		return
	DirAccess.make_dir_recursive_absolute(destination)
	add_child(arena)
	arena.set_physics_process(false)
	arena.set_process_input(false)

func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	for down: bool in [true, false]:
		event.pressed = down
		arena._input(event)

func _attack() -> void:
	var event := InputEventMouseButton.new()
	event.position = arena.camera.unproject_position(arena.space.bodies[&"rival"].position + Vector3.UP * 0.9)
	event.button_index = MOUSE_BUTTON_LEFT
	for down: bool in [true, false]:
		event.pressed = down
		arena._input(event)

func _physics_process(_delta: float) -> void:
	var route: String = ROUTES[route_index]
	tick += 1
	if tick == 1:
		arena._restart()
		arena.counter = route == "interrupt"
		arena.world.trace_capacity = 0 if route == "silent" else (9 if route == "truncated" else 4096)
		if route.begins_with("far") or arena.counter:
			var away := (arena.RIVAL_START - arena.PLAYER_START).normalized()
			arena.space.teleport(&"rival", arena.RIVAL_START + away * 3.0, -away)
		if route == "paused":
			_key(KEY_F6)
			_key(KEY_F2)
	if tick == 44 and arena.counter:
		var body := arena.space.bodies[&"player"]
		var direction := (arena.RIVAL_START-arena.PLAYER_START).normalized()
		arena.space.teleport(&"rival", body.position + direction, -direction)
	if tick == 4: _attack()
	if tick == 47:
		if route.ends_with("special"): _key(KEY_E)
		elif arena.counter: _key(KEY_SHIFT)
		else: _attack()
	if route == "paused": _key(KEY_F7)
	arena._physics_process(1.0 / 60.0)
	rows.append({"step":tick, "state":arena.world.snapshot().actors, "events":arena.world._events.duplicate(true)})
	if tick != STEPS: return
	var trace := arena.world.trace_report()
	trace.merge({"schema":1, "revision":trace.revision_by_actor.get(&"player",""), "graph_path":GRAPH_PATH,
			"project_path":ProjectSettings.globalize_path("res://").simplify_path().trim_suffix("/")})
	arena._write(destination.path_join(route+"-trace.json"), trace)
	arena._write(destination.path_join(route+".json"), rows)
	rows.clear()
	tick = 0
	route_index += 1
	if route_index == ROUTES.size(): get_tree().quit()

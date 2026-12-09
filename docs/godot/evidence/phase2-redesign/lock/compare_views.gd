extends SceneTree
## Read keyboard input and projected foot positions from the arena in --main-pack.
## User arguments: output JSON, extracted PCK, and the originating release ZIP.

var arena: Node
var player: CharacterBody3D
var results: Array[Dictionary] = []

func _initialize() -> void:
	call_deferred("run")

func key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = down
	arena._input(event)

func step() -> void:
	await physics_frame
	arena._physics_process(1.0/60.0)

func run() -> void:
	root.content_scale_size = Vector2i(1152,648)
	root.size = Vector2i(1152,648)
	arena = load("res://samples/phase2/arena.tscn").instantiate()
	root.add_child(arena)
	arena.set_physics_process(false)
	arena.set_process_input(false)
	player = arena.space.bodies[&"player"]
	for follow:bool in [false, true]:
		for direction:Key in [KEY_W,KEY_A,KEY_S,KEY_D]:
			arena.third = follow
			arena._restart()
			for i in 4: await step()
			key(KEY_Q,true)
			key(KEY_Q,false)
			key(direction,true)
			var start := player.position
			var screen_start:Vector2 = arena.camera.unproject_position(start)
			var right: Vector3 = arena.camera.global_basis.x.slide(Vector3.UP).normalized()
			var forward: Vector3 = (-arena.camera.global_basis.z).slide(Vector3.UP).normalized()
			var wanted:Vector3 = {KEY_D:right,KEY_A:-right,KEY_W:forward,KEY_S:-forward}[direction]
			await step()
			var move := (player.position-start).slide(Vector3.UP)
			var error := rad_to_deg(move.angle_to(wanted))
			for i in 7: await step()
			var screen_delta: Vector2 = arena.camera.unproject_position(player.position)-screen_start
			results.append({"camera":"follow" if follow else "top","key":OS.get_keycode_string(direction),
					"first_step_error_deg":error,"eight_step_screen_delta_px":[screen_delta.x,screen_delta.y]})
	var args := OS.get_cmdline_user_args()
	var file := FileAccess.open(args[0], FileAccess.WRITE)
	file.store_string(JSON.stringify({"pack_sha256":FileAccess.get_sha256(args[1]),"release_sha256":FileAccess.get_sha256(args[2]),
			"viewport":[1152,648],"world_hz":60,"steps_per_hold":8,
			"input":"constructed Godot keyboard events through the normal arena, opening positions, Q then one held WASD direction",
			"samples":results},"\t"))
	file.close()
	quit()



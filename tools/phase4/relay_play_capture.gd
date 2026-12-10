extends SceneTree
## Test-only driver installed in an extracted copy. Uses the actual viewport and host input.
const Yard = preload("res://relay_yard.gd")
var yard: Yard
var frames: int = 0

func _initialize() -> void:
	call_deferred("play")

func key(code: Key, down: bool = true) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = down
	root.push_input(event, true)

func tap(code: Key) -> void:
	key(code)
	key(code, false)

func play() -> void:
	yard = load("res://relay_yard.tscn").instantiate()
	root.add_child(yard)
	key(KEY_P)
	key(KEY_P, false)
	for i: int in 165:
		match i:
			15:
				key(KEY_SPACE)
				tap(KEY_PERIOD)
			32:
				key(KEY_SPACE,false)
				key(KEY_ENTER)
				tap(KEY_PERIOD)
			65:
				tap(KEY_T)
			78:
				tap(KEY_R)
				key(KEY_RIGHT)
			96:
				key(KEY_RIGHT,false)
				key(KEY_SPACE)
				tap(KEY_PERIOD)
			105:
				key(KEY_SPACE,false)
				key(KEY_ENTER)
				tap(KEY_PERIOD)
			114,120,126:
				tap(KEY_PERIOD)
			143:
				tap(KEY_H)
				tap(KEY_PERIOD)
		if i >= 78 and i < 96:
			tap(KEY_PERIOD)
		await process_frame
		frames += 1
	print("Relay capture frames ",frames," final node ",yard.world.node_for(&"courier")," health ",yard.world.snapshot().actors.courier.health)
	quit(0 if yard.world.node_for(&"courier") == &"recoil" else 1)

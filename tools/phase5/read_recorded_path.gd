extends SceneTree

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3:
		quit(2)
		return
	var points := preload("res://addons/combat_designer/editor/movement_capture.gd").read(args[0], StringName(args[1]))
	var packed: Array = []
	for value: Vector3 in points:
		packed.append([value.x, value.y, value.z])
	var file := FileAccess.open(args[2], FileAccess.WRITE)
	if file == null or points.is_empty():
		quit(1)
		return
	file.store_string(JSON.stringify(packed))
	quit()

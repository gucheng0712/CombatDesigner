extends SceneTree

const Controls = preload("res://samples/phase2/devices/arena_input.gd")


func _initialize() -> void:
	call_deferred("_report")


func _report() -> void:
	var list := Controls.joy_inventory()
	print("DEVICE_INVENTORY ", JSON.stringify({"engine": Engine.get_version_info(),
		"display": DisplayServer.get_name(), "os": OS.get_name(), "gamepads": list,
		"recorded_at": Time.get_datetime_string_from_system(), "executable": OS.get_executable_path()}))
	quit()

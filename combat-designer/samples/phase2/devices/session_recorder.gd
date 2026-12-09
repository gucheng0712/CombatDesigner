extends RefCounted
## Records the package's device observations without asserting who operated it.

const Controls = preload("arena_input.gd")
var active: bool = false
var output_dir: String
var _trace: FileAccess
var _captured_steps: int = 0
var _capture_enabled: bool = true
var _source: String
var _pending_viewport: Viewport
var _image_log: FileAccess


func start(directory: String = "", source: String = "window_input_unattested") -> bool:
	stop()
	if directory.is_empty():
		directory = "user://captures/" + Time.get_datetime_string_from_system().replace(":", "-") + "-" + str(Time.get_ticks_msec())
	output_dir = ProjectSettings.globalize_path(directory)
	var path := output_dir.path_join("steps.jsonl")
	# Keep independent evidence when the operator reuses an output directory.
	if FileAccess.file_exists(path):
		output_dir = output_dir.path_join("session-" + str(Time.get_unix_time_from_system()).replace(".", "-"))
		path = output_dir.path_join("steps.jsonl")
	if DirAccess.make_dir_recursive_absolute(output_dir) != OK:
		push_error("Could not create capture directory " + output_dir)
		return false
	_trace = FileAccess.open(path, FileAccess.WRITE)
	if _trace == null:
		push_error("Could not create " + path)
		return false
	_image_log = FileAccess.open(output_dir.path_join("images.jsonl"), FileAccess.WRITE)
	_captured_steps = 0
	_source = source
	_capture_enabled = DisplayServer.get_name() != "headless"
	active = true
	_write_json("session.json", {"source": source, "started": Time.get_datetime_string_from_system(),
		"executable": OS.get_executable_path(), "pid": OS.get_process_id(), "engine": Engine.get_version_info(),
		"gamepads": Controls.joy_inventory(), "stick_deadzone": Controls.STICK_DEADZONE,
		"steps_file": "steps.jsonl", "image_interval_steps": 20, "status": "recording"})
	return true


func record(packet: Dictionary, report: Dictionary, viewport: Viewport) -> void:
	if not active:
		return
	_captured_steps += 1
	_trace.store_line(JSON.stringify(portable({"sample": _captured_steps, "ms": Time.get_ticks_msec(),
		"packet": packet, "report": report})))
	if _source == "windows_sendinput":
		_trace.flush()
	if _captured_steps % 20 == 0 or _captured_steps == 1:
		_trace.flush()
		if _capture_enabled and viewport != null:
			_pending_viewport = viewport
			if not RenderingServer.frame_post_draw.is_connected(_save_presented_frame):
				RenderingServer.frame_post_draw.connect(_save_presented_frame, CONNECT_ONE_SHOT)


func _save_presented_frame() -> void:
	if not active or not is_instance_valid(_pending_viewport):
		return
	var texture := _pending_viewport.get_texture()
	_pending_viewport = null
	if texture == null:
		return
	var picture := texture.get_image()
	if picture == null or picture.is_empty():
		return
	picture.resize(640, maxi(1, roundi(640.0 * picture.get_height() / picture.get_width())))
	var name := "frame-%06d.jpg" % _captured_steps
	if picture.save_jpg(output_dir.path_join(name), 0.82) == OK and _image_log != null:
		_image_log.store_line(JSON.stringify({"sample": _captured_steps, "file": name}))
		_image_log.flush()

func stop() -> void:
	if not active:
		return
	_trace.flush()
	_trace.close()
	if RenderingServer.frame_post_draw.is_connected(_save_presented_frame):
		RenderingServer.frame_post_draw.disconnect(_save_presented_frame)
	_pending_viewport = null
	if _image_log != null:
		_image_log.close()
		_image_log = null
	_trace = null
	active = false
	_write_json("completion.json", {"source": _source, "samples": _captured_steps,
		"ended": Time.get_datetime_string_from_system(), "gamepads": Controls.joy_inventory()})


func _write_json(name: String, data: Dictionary) -> void:
	var f := FileAccess.open(output_dir.path_join(name), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(portable(data), "\t") + "\n")
		f.close()


static func portable(value: Variant) -> Variant:
	if value is Vector3:
		return [value.x, value.y, value.z]
	if value is Vector2:
		return [value.x, value.y]
	if value is Dictionary:
		var converted := {}
		for key: Variant in value:
			converted[str(key)] = portable(value[key])
		return converted
	if value is Array:
		var converted: Array = []
		for item: Variant in value:
			converted.append(portable(item))
		return converted
	return value



extends Node
## Run the real arena and its input adapter in a fixed-size game viewport.
const ArenaScene = preload("res://samples/phase2/arena.tscn")
const Arena = preload("res://samples/phase2/arena.gd")
const Recorder = preload("res://samples/phase2/devices/session_recorder.gd")
const DT := 1.0/60.0
const EXPECTED_DODGE_METERS := 2.4

var arena: Arena
var player: CharacterBody3D
var rival: CharacterBody3D
var results: Array[Dictionary] = []

func _ready() -> void:
	var screen := SubViewportContainer.new()
	add_child(screen)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1152,648)
	screen.add_child(viewport)
	arena = ArenaScene.instantiate() as Arena
	viewport.add_child(arena)
	arena.set_physics_process(false)
	arena.set_process_input(false)
	player = arena.space.bodies[&"player"]
	rival = arena.space.bodies[&"rival"]
	_run.call_deferred()

func _step(count:int) -> void:
	for i in count:
		await get_tree().physics_frame
		arena._physics_process(DT)

func _reset(follow:bool, distant:bool = false) -> void:
	arena.third = follow
	arena._restart()
	if distant:
		var toward := _bearing()
		arena.space.teleport(&"rival",player.position+toward*3.5,-toward)
		arena._update_camera()
	await _step(3)

func _key(code:Key, down:bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = down
	arena._input(event)

func _tap(code:Key) -> void:
	_key(code,true)
	_key(code,false)

func _mouse(pixel:Vector2, button:bool = false, down:bool = false) -> void:
	if button:
		var click := InputEventMouseButton.new()
		click.position = pixel
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = down
		arena._input(click)
	else:
		var move := InputEventMouseMotion.new()
		move.position = pixel
		move.relative = Vector2(7,4)
		arena._input(move)

func _pad_button(code:JoyButton, down:bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = 0
	event.button_index = code
	event.pressed = down
	arena._input(event)

func _stick(axis:JoyAxis, value:float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = 0
	event.axis = axis
	event.axis_value = value
	arena._input(event)

func _bearing() -> Vector3:
	return (rival.position-player.position).slide(Vector3.UP).normalized()

func _record(title:String, passed:bool, observations:Dictionary) -> void:
	results.append({"case":title,"passed":passed,"observations":observations})

func _screen_axis(x:int, y:int) -> Vector3:
	var right := arena.camera.global_basis.x.slide(Vector3.UP).normalized()
	var forward := (-arena.camera.global_basis.z).slide(Vector3.UP).normalized()
	return (right*x + forward*y).normalized()

func _controls(x:int, y:int, down:bool, pad:bool) -> void:
	if pad:
		# A partial diagonal must keep its angle and magnitude after the radial dead zone.
		var axes := Vector2(x,-y).normalized()*0.72 if down else Vector2.ZERO
		_stick(JOY_AXIS_LEFT_X, axes.x)
		_stick(JOY_AXIS_LEFT_Y, axes.y)
	else:
		if x: _key(KEY_D if x>0 else KEY_A,down)
		if y: _key(KEY_W if y>0 else KEY_S,down)

func _lock(pad:bool) -> void:
	if pad:
		_pad_button(JOY_BUTTON_RIGHT_STICK,true)
		_pad_button(JOY_BUTTON_RIGHT_STICK,false)
	else:
		_tap(KEY_Q)

func _place_rival(toward:Vector3) -> void:
	arena.space.teleport(&"rival",player.position+toward*4.0,-toward)
	arena._update_camera()

func _dodge(follow:bool, x:int, y:int, pad:bool, target_axes:bool = false, front:bool = false) -> void:
	await _reset(follow,true)
	if front: _place_rival(_screen_axis(0,1))
	if target_axes and follow: _place_rival(-_bearing())
	if target_axes: _tap(KEY_V)
	_lock(pad)
	_controls(x,y,true,pad)
	await _step(2)
	var toward := _bearing()
	var wanted := (toward*y+toward.cross(Vector3.UP)*x).normalized() if target_axes else _screen_axis(x,y)
	var local := Vector2(toward.cross(Vector3.UP).dot(wanted), -toward.dot(wanted))
	var expected_clip: String
	if absf(local.x) > absf(local.y) + 0.0001:
		expected_clip = "Dodge_Right" if local.x > 0 else "Dodge_Left"
	else:
		expected_clip = "Dodge_Backward" if local.y > 0 else "Dodge_Forward"
	var start := player.position
	var before := start.distance_to(rival.position)
	if pad:
		_pad_button(JOY_BUTTON_B,true)
		_pad_button(JOY_BUTTON_B,false)
	else:
		_tap(KEY_SHIFT)
	await _step(1)
	var clip := String(arena.views[&"player"].animation_state().clip)
	_controls(x,y,false,pad)
	if not pad: _key(KEY_W,true)
	var max_angle := 0.0
	var min_pose_dot := 1.0
	for step in 15:
		var pre_step_bearing := _bearing()
		await _step(1)
		min_pose_dot = minf(min_pose_dot,(-player.global_basis.z).dot(pre_step_bearing))
		var displacement := (player.position-start).slide(Vector3.UP)
		if displacement.length() > 0.001:
			max_angle = maxf(max_angle,rad_to_deg(displacement.angle_to(wanted)))
	var delta := (player.position-start).slide(Vector3.UP)
	var range_gain := player.position.distance_to(rival.position)-before
	var valid := absf(delta.length()-EXPECTED_DODGE_METERS)<0.008 and max_angle<0.25 and min_pose_dot>0.995 and clip == expected_clip
	if (target_axes or front) and x==0 and y==-1: valid = valid and absf(range_gain-EXPECTED_DODGE_METERS)<0.008
	_record("dodge_%s_%s_%s_%s%s" % ["follow" if follow else "top","target" if target_axes else "screen","pad" if pad else "keyboard",Vector2i(x,y),"_front" if front else ""], valid,
			{"travel_m":delta.length(),"range_gain_m":range_gain,"max_course_error_deg":max_angle,
			"min_facing_dot":min_pose_dot,"start":start,"end":player.position,"expected_direction":wanted,"clip":clip})
	if target_axes: _tap(KEY_V)

func _movement(follow:bool, locked:bool, pad:bool, axis:Vector2i, side:int) -> void:
	await _reset(follow)
	_place_rival(Vector3.RIGHT*side)
	await _step(2)
	if locked: _lock(pad)
	_controls(axis.x,axis.y,true,pad)
	var travel := 0.0
	var max_error := 0.0
	var min_facing_dot := 1.0
	var screen_start := arena.camera.unproject_position(player.position)
	var foe_start := arena.camera.unproject_position(rival.position)
	for step in 24:
		var desired := _screen_axis(axis.x,axis.y)
		var toward := _bearing()
		var previous := player.position
		await _step(1)
		var delta := (player.position-previous).slide(Vector3.UP)
		travel += delta.length()
		max_error = maxf(max_error,rad_to_deg(delta.angle_to(desired)))
		min_facing_dot = minf(min_facing_dot,(-player.global_basis.z).dot(toward))
	var strength := (0.72-0.18)/(1.0-0.18) if pad else 1.0
	var shift := arena.camera.unproject_position(player.position)-screen_start
	var horizontal := shift.x*axis.x
	var vertical := -shift.y*axis.y
	# Compare visible foot motion after the camera has followed the actors.
	var screen_matches := true
	if axis.x == 0:
		screen_matches = vertical > 10.0*travel and vertical > absf(shift.x)
	elif axis.y == 0:
		screen_matches = horizontal > 17.0*travel and horizontal > absf(shift.y)
	else:
		screen_matches = horizontal > 2.0 and vertical > 2.0
	var valid := max_error<0.20 and absf(travel-24*4.4*DT*strength)<0.005 and screen_matches
	if locked: valid = valid and min_facing_dot>0.999
	_record("move_%s_%s_%s_foe_%s_%s" % ["follow" if follow else "top","lock" if locked else "free","pad" if pad else "keyboard","right" if side>0 else "left",axis],valid,
			{"max_step_heading_error_deg":max_error,"distance_m":travel,"min_facing_dot":min_facing_dot,
			"player_screen_delta_px":shift,"screen_direction_and_travel_pass":screen_matches,"steps":24,
			"rival_screen_delta_px":arena.camera.unproject_position(rival.position)-foe_start})

func _switch_axes() -> void:
	await _reset(false)
	var initial_camera := not arena.devices.target_relative_locked_movement
	_key(KEY_V,true)
	_key(KEY_V,true)
	_key(KEY_V,false)
	var toggled_once := arena.devices.target_relative_locked_movement
	_tap(KEY_R)
	await _step(1)
	var kept_on_reset := arena.devices.target_relative_locked_movement
	_pad_button(JOY_BUTTON_RIGHT_SHOULDER,true)
	_pad_button(JOY_BUTTON_RIGHT_SHOULDER,false)
	_record("lock_axes_switch_and_reset",initial_camera and toggled_once and kept_on_reset and not arena.devices.target_relative_locked_movement,
			{"screen_default":initial_camera,"single_toggle":toggled_once,"kept_on_reset":kept_on_reset,"pad_switched_back":not arena.devices.target_relative_locked_movement})

func _aim(follow:bool, target:String, flick:bool = false, lock_on:bool = false) -> void:
	await _reset(follow)
	var toward := _bearing()
	var ground := player.position - toward*2.0 + toward.cross(Vector3.UP)*1.4
	var body_pixel := arena.camera.unproject_position(rival.position+Vector3.UP*1.55).round()
	var ground_pixel := arena.camera.unproject_position(ground).round()
	var pixel := body_pixel
	if target == "chest": pixel = arena.camera.unproject_position(rival.position+Vector3.UP*0.90).round()
	elif target == "ground": pixel = ground_pixel
	if lock_on: _tap(KEY_Q)
	# A prior hover must not leak from body to ground or vice versa.
	_mouse(body_pixel if target == "ground" else ground_pixel)
	await _step(1)
	_mouse(pixel)
	_mouse(pixel,true,true)
	_mouse(pixel,true,false)
	if flick: _mouse(ground_pixel if target != "ground" else body_pixel)
	var origin := arena.camera.project_ray_origin(pixel)
	var ray := arena.camera.project_ray_normal(pixel)
	var on_plane := origin+ray*((player.position.y-origin.y)/ray.y)
	var expected := toward if target!="ground" or lock_on else (on_plane-player.position).slide(Vector3.UP).normalized()
	await _step(1)
	var error := rad_to_deg((-player.global_basis.z).angle_to(expected))
	var auto_target := arena.mouse_on_rival
	var latched := arena.devices.locked
	var hits := 0
	for step in 65:
		await _step(1)
		for event: Dictionary in arena.world._events:
			if event.kind == "hit" and event.actor == &"rival":
				hits += 1
	var actors: Dictionary = arena.world.snapshot().actors
	var health := int(actors[&"rival"].health)
	var should_hit := target!="ground" or lock_on
	var valid: bool = error<0.75 and latched==lock_on and actors[&"player"].behavior == &"idle"
	valid = valid and hits == (1 if should_hit else 0) and health == (92 if should_hit else 100)
	if not flick and not lock_on:
		valid = valid and auto_target==(target!="ground")
	_record("aim_%s_%s%s%s" % ["follow" if follow else "top",target,"_same_step_flick" if flick else "","_lock" if lock_on else ""],
			valid,{"pixel":pixel,"facing_error_deg":error,"rival_health":health,"hits":hits,"cursor_over_rival":auto_target,"locked":latched})

func _run() -> void:
	await _switch_axes()
	for follow:bool in [false,true]:
		for pad:bool in [false,true]:
			for axis:Vector2i in [Vector2i.UP,Vector2i.DOWN,Vector2i.LEFT,Vector2i.RIGHT,Vector2i(1,-1)]:
				for side:int in [-1,1]:
					await _movement(follow,true,pad,axis,side)
			await _dodge(follow,0,-1,pad)
			await _dodge(follow,1,-1,pad)
		await _dodge(follow,0,-1,false,true)
		await _movement(follow,false,false,Vector2i.RIGHT,1)
		await _aim(follow,"head")
		await _aim(follow,"chest")
		await _aim(follow,"ground")
	await _dodge(false,0,-1,false,false,true)
	await _dodge(false,1,0,false)
	await _dodge(false,-1,0,false)
	await _dodge(false,0,1,false)
	await _aim(false,"head",true)
	await _aim(false,"ground",true)
	await _aim(false,"ground",false,true)
	var passed := results.all(func(item:Dictionary)->bool: return item.passed)
	var directory := "user://control-checks"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--evidence-dir="): directory = arg.trim_prefix("--evidence-dir=")
	directory = ProjectSettings.globalize_path(directory)
	DirAccess.make_dir_recursive_absolute(directory)
	var file := FileAccess.open(directory.path_join("controls.json"),FileAccess.WRITE)
	if file == null:
		push_error("Cannot write control evidence")
		get_tree().quit(2)
		return
	var report := {"passed":passed,"input":"constructed Godot key, mouse and gamepad events",
			"executable":OS.get_executable_path(),"editor_build":OS.has_feature("editor"),"checks":results}
	file.store_string(JSON.stringify(Recorder.portable(report),"\t")+"\n")
	file.close()
	print("PLAYABLE CONTROLS %s (%d cases)" % ["PASS" if passed else "FAIL",results.size()])
	get_tree().quit(0 if passed else 1)

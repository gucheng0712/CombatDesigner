extends Node2D
## A windowed cadence probe. The production world advances only on physics ticks.

const Scenario = preload("res://tests/phase1/rate_scenario.gd")
const WARMUP_USEC: int = 1_000_000
var scenario := Scenario.new()
var steps: Array = []
var output_path: String
var initialized_usec: int
var first_tick_usec: int
var last_tick_usec: int
var rendered: int = 0
var process_frames: int = 0
var measuring: bool = false
var finished: bool = false


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or DisplayServer.get_name() == "headless":
		push_error("Use a window and pass the output file path after --")
		set_physics_process(false)
		get_tree().quit(2)
		return
	output_path = args[0]
	Engine.physics_ticks_per_second = 60
	DisplayServer.window_set_title("CombatDesigner · %d FPS" % Engine.max_fps)
	RenderingServer.frame_post_draw.connect(_on_post_draw)
	scenario.reset()
	initialized_usec = Time.get_ticks_usec()


func _process(_delta: float) -> void:
	if measuring:
		process_frames += 1
	queue_redraw()


func _draw() -> void:
	var size := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, size), Color("#182334"))
	var progress: float = float(steps.size()) / Scenario.STEP_COUNT
	draw_rect(Rect2(16, size.y * 0.48, (size.x - 32) * progress, 8), Color("#86ced1"))


func _on_post_draw() -> void:
	if measuring:
		rendered += 1


func _physics_process(_delta: float) -> void:
	if finished:
		return
	var now := Time.get_ticks_usec()
	if now - initialized_usec < WARMUP_USEC:
		return
	if not measuring:
		measuring = true
		first_tick_usec = now
	if steps.size() < Scenario.STEP_COUNT:
		steps.append(scenario.advance())
		return
	# Stop on the next tick so the measured interval includes exactly STEP_COUNT ticks.
	last_tick_usec = now
	measuring = false
	finished = true
	_write_result()


func _write_result() -> void:
	var errors: Array = scenario.check_run(steps)
	var file := FileAccess.open(output_path, FileAccess.WRITE)
	if file == null:
		push_error("Cannot write " + output_path)
		get_tree().quit(2)
		return
	var elapsed: float = (last_tick_usec - first_tick_usec) / 1_000_000.0
	var report := {
		"target_fps": Engine.max_fps, "physics_hz": Engine.physics_ticks_per_second,
		"rendered_frames": rendered, "process_frames": process_frames,
		"elapsed_seconds": elapsed, "observed_fps": rendered / elapsed,
		"world_steps": steps.size(), "display": DisplayServer.get_name(),
		"renderer": RenderingServer.get_current_rendering_method(),
		"graphics_driver": RenderingServer.get_current_rendering_driver_name(),
		"adapter": RenderingServer.get_video_adapter_name(),
		"engine": Engine.get_version_info().get("string"),
		"scenario_errors": errors, "steps": steps
	}
	file.store_string(JSON.stringify(report))
	file.close()
	print("PHASE1_RENDER target=%d actual=%.3f draws=%d steps=%d" % [
		Engine.max_fps, rendered / elapsed, rendered, steps.size()])
	get_tree().quit(0 if errors.is_empty() else 1)

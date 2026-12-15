extends SceneTree

const World = preload("res://addons/combat_designer/world.gd")
const Timeline = preload("res://addons/combat_designer/editor/timeline_document.gd")
const Config = preload("res://addons/combat_designer/character_config.gd")
const FIXTURE := "res://tests/fixtures/charge/"
var cases: Array[Dictionary] = []
var errors: Array[String] = []
var report_path := ""
var single := false

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	report_path = args[0] if args.size() > 0 else "user://charge-results.json"
	var mode := args[1] if args.size() > 1 else "base"
	if mode == "edit":
		var doc := Timeline.new()
		check(doc.open_file(FIXTURE + "charging.tres"), "open timeline")
		var edited: Resource = doc.snapshot()
		edited.find_window(&"perfect").end_frame = 35
		edited.find_window(&"normal").start_frame = 35
		doc.apply_snapshot(edited)
		check(doc.save_file(), "save edited timeline: " + doc.error_message)
	elif mode == "edited":
		for frame: int in [31,35]:
			boundary(frame, &"perfect_release" if frame == 31 else &"ordinary_release")
	else:
		var traces: Array[Dictionary] = []
		for paused: bool in [false,true]:
			single = paused
			for frame: int in [30,31,35,36]:
				var expected: StringName = &"ready" if frame == 30 else (&"ordinary_release" if frame == 36 else &"perfect_release")
				var probe := boundary(frame, expected)
				if paused:
					check(probe == traces[[30,31,35,36].find(frame)], "single-step differs at " + str(frame))
				else:
					traces.append(probe)
		single = false
		extra_cases()
	if mode == "base":
		verify_repeated_key()
	var file := FileAccess.open(report_path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"mode":mode, "cases":cases, "errors":errors}, "\t"))
	file.close()
	print("Charge ", mode, ": ", cases.size(), " records; ", errors)
	quit(1 if not errors.is_empty() else 0)

func check(ok: bool, message: String) -> void:
	if not ok:
		errors.append(message)

func fresh() -> World:
	var world := World.new()
	world.trace_capacity = 4096
	var config := load(FIXTURE + "trainee.tres") as Config
	check(world.add_graph_actor(&"trainee", config), "register trainee")
	check(world.add_graph_actor(&"sparring", load(FIXTURE + "sparring.tres")), "register sparring")
	world.set_paused(single)
	return world

func advance(world: World, inputs: Array = [], contacts: Array = []) -> Dictionary:
	return world.single_step(inputs,contacts) if single else world.step(inputs,contacts)

func key(down: bool) -> Dictionary:
	return {"actor":&"trainee", "intent":&"charge", "pressed":down, "device":&"synthetic_keyboard"}

func relevant(report: Dictionary) -> Array:
	var events: Array[Dictionary] = []
	for entry: Dictionary in report.get("events", []):
		if entry.actor == &"trainee":
			var event := entry.duplicate(true)
			event["world_step"] = report.step
			events.append(event)
	return events

func boundary(frame: int, expected: StringName) -> Dictionary:
	var world := fresh()
	var first := advance(world,[key(true)])
	for n: int in range(frame-1):
		advance(world)
	var original: Dictionary = world.snapshot().actors.trainee
	var trigger := advance(world,[key(false)])
	var next := advance(world)
	check(original.frame == frame and world.node_for(&"trainee") == expected, "release frame %d expected %s got %s" % [frame,expected,world.node_for(&"trainee")])
	var frame_zero: Array = relevant(next).filter(func(row: Dictionary) -> bool: return row.kind == "frame" and row.id == expected and row.frame == 0)
	check(frame_zero.size() == 1, "new behavior frame zero")
	var result := {"frame":frame, "target":world.node_for(&"trainee"), "press_step":first.step,
			"release_step":trigger.step, "commit_step":trigger.step, "next_frame_zero_step":next.step,
			"press":relevant(first), "release":relevant(trigger), "next_frame":frame_zero}
	cases.append({"case":"boundary", "paused_single_step":single, "result":result})
	return result

func extra_cases() -> void:
	var world := fresh()
	advance(world,[key(true)])
	for n: int in 29:
		advance(world)
	var freeze := advance(world,[],[{"source":&"sparring","target":&"trainee","segment":&"tap","target_freeze":2}])
	var release := advance(world,[key(false)])
	var frozen := advance(world)
	var resume := advance(world)
	check(freeze.actors.trainee.frame == 31 and release.actors.trainee.frame == 31 and frozen.actors.trainee.frame == 31 and world.node_for(&"trainee") == &"perfect_release", "freeze release at frame 31")
	var decisions: Array = relevant(resume).filter(func(row: Dictionary) -> bool: return row.kind == "transition" and row.id == &"perfect_release")
	check(decisions.size() == 1 and resume.actors.trainee.inputs.is_empty(), "freeze release consumed once")
	cases.append({"case":"freeze", "contact":relevant(freeze), "release":relevant(release), "frozen":relevant(frozen), "commit":relevant(resume)})
	world = fresh()
	advance(world,[key(true)])
	var interrupted := advance(world,[],[{"source":&"sparring","target":&"trainee","segment":&"tap","interrupt":true,"damage":1}])
	var old_release := key(false)
	old_release["ttl"] = 48
	var previous := advance(world,[old_release])
	for n: int in 11:
		advance(world)
	var restart := advance(world,[key(true)])
	var still := advance(world)
	check(interrupted.actors.trainee.behavior == &"stagger" and still.actors.trainee.behavior == &"charging", "interrupt invalidates old release")
	advance(world,[key(false)])
	check(world.node_for(&"trainee") == &"ready", "release of new hold valid")
	cases.append({"case":"interrupt_and_old_release","interrupted":relevant(interrupted),"old_release":relevant(previous),"new_press":relevant(restart),"old_rejected":relevant(still)})
	world = fresh()
	var unmatched := key(false)
	unmatched["ttl"] = 48
	advance(world,[unmatched])
	advance(world,[key(true)])
	var past := advance(world)
	check(world.node_for(&"trainee") == &"charging", "earlier release has no matching press")
	for n: int in 43:
		advance(world)
	check(world.node_for(&"trainee") == &"ready", "natural return without valid release")
	var sampled: Array = world.trace_report().records.filter(func(row: Dictionary) -> bool: return row.get("reason","") == "sampled" and row.actor == &"trainee")
	check(sampled.size() == 2, "holding produces no repeat press")
	cases.append({"case":"hold_and_timeout","stale_release":relevant(past), "final_node":world.node_for(&"trainee"), "sampled_inputs":sampled})

func verify_repeated_key() -> void:
	var lab := ChargeInput.new()
	lab.world = fresh()
	root.add_child(lab)
	lab.set_physics_process(false)
	for frame: int in 32:
		var press := InputEventKey.new()
		press.keycode = KEY_F
		press.pressed = true
		press.echo = frame > 0 and frame % 2 == 1
		root.push_input(press, true)
		lab.run_step()
	var release := InputEventKey.new()
	release.keycode = KEY_F
	release.pressed = false
	root.push_input(release, true)
	lab.run_step()
	var rows: Array = lab.world.trace_report().records.filter(func(row: Dictionary) -> bool:
		return row.actor == &"trainee" and row.reason == "sampled")
	check(rows.size() == 2 and lab.world.node_for(&"trainee") == &"perfect_release", "keyboard echo/duplicate down produces only one press")
	cases.append({"case":"viewport_key_repeat","delivered_key_downs":32,"delivered_key_ups":1,"sampled":rows,"target":lab.world.node_for(&"trainee")})
	lab.free()

# Feed only physical press/release edges to the graph through the viewport.
class ChargeInput extends Node:
	var world: World
	var held := false
	var queue: Array[Dictionary] = []

	func _input(event: InputEvent) -> void:
		if event is InputEventKey and event.keycode == KEY_F and not event.echo and event.pressed != held:
			held = event.pressed
			queue.append({"actor":&"trainee","intent":&"charge","pressed":held,"device":&"keyboard"})

	func run_step() -> void:
		world.step(queue)
		queue.clear()

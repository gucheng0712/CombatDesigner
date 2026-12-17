extends SceneTree
## Exercise actual Timeline controls with an in-memory undo stack and a private
## draft. No project assets or user editor history are modified.
const F = preload("res://tests/phase1/fixtures.gd")
const Impulse = preload("res://addons/combat_designer/camera_impulse.gd")
const Document = preload("res://addons/combat_designer/editor/timeline_document.gd")
const Fields = preload("res://addons/combat_designer/editor/timeline_fields.gd")
const Preview = preload("res://addons/combat_designer/editor/pose_preview.gd")
const Trace = preload("res://addons/combat_designer/editor/graph_trace.gd")
const ELITE = preload("res://samples/freestyle/elite.tres")
const FLURRY := "res://samples/freestyle/actions/flurry.tres"
var checks := 0
var failures := 0


class Session extends Node:
	var doc := Document.new()
	var preview := Preview.new()
	var fields := Fields.new()
	var selection := 0
	var region_index := 0
	var history := UndoRedo.new()

	func _ready() -> void:
		selection = doc.draft.tracks.find(doc.draft.attack_for(&"flurry_right"))
		fields.workspace = self
		add_child(preview)
		add_child(fields)
		fields.show_panel(1)
		fields.reveal_section("hit")
		fields.reveal_section("camera")
		refresh()

	func refresh() -> void:
		preview.show_frame(doc.draft, 50, null, &"flurry_right", &"flurry_right_contact")
		fields.rebuild()

	func commit(title: String, after: Resource) -> void:
		history.create_action(title)
		history.add_do_method(_apply.bind(after))
		history.add_undo_method(_apply.bind(doc.snapshot()))
		history.commit_action()

	func _apply(value: Resource) -> void:
		doc.apply_snapshot(value)
		refresh()

	func _stop_play() -> void:
		pass

	func control(key: String) -> Node:
		return fields.form.find_child(key, true, false)

	func profile() -> Impulse:
		return doc.draft.attack_for(&"flurry_right").regions[0].camera_impulse

	func revision() -> String:
		var graph: CDBehaviorGraph = ELITE.graph.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL)
		graph.node_for(&"flurry").definition = doc.draft
		return graph.revision()


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func _touch(target: String, freeze: int, segment := "first") -> Dictionary:
	return F.touch("hero", target, segment, {"region": "edge", "attacker_freeze":freeze,
			"target_freeze":1, "damage":10})


func _ledger(once: bool) -> void:
	var def := F.behavior("pair", 8)
	var first := F.track("first","attack",0,3)
	first.attacker_freeze_once = once
	var second := F.track("second","attack",3,6)
	second.attacker_freeze_once = once
	def.tracks = [first,second]
	var game := F.new_world([def])
	game.trace_capacity = 128
	game.add_actor("hero","pair")
	for target in ["a", "b", "c"]: game.add_actor(target,"idle")
	# Invalid execution and a miss don't consume the first settled step.
	var invalid := _touch("a", 8)
	invalid.execution = -1
	check(game.step([], [invalid]).actors.hero.freeze == 0, "ignore stale contact")
	var block := _touch("a", 2)
	block.blocked = true
	var initial := game.step([], [block, _touch("b", 4)])
	check(initial.actors.hero.freeze == 4, "same step merges maximum")
	check(initial.actors.a.health == 100 and initial.actors.b.health == 90, "block and hit are independent")
	for i in 4: game.step()
	var next := game.step([], [_touch("c", 3)])
	check(next.actors.hero.freeze == (0 if once else 3), "suppress only subsequent attacker stop")
	check(next.actors.c.health == 90 and next.actors.c.freeze == 1, "later target still receives stop")
	var record: Dictionary = game.trace_report().records.filter(func(r: Dictionary):
		return r.phase == "contact" and r.get("target_actor") == "c")[0]
	check(record.attacker_freeze == next.actors.hero.freeze and record.target_freeze == 1 and record.region == "edge",
			"trace reflects actual hit stop")
	var exchange := {"phase":"exchange","actor":record.actor,"execution":record.execution,
			"segment":record.segment,"world_step":record.world_step,"target_actor":"c",
			"camera_fired":false,"camera_reason":"same segment"}
	var label := Trace.feedback_line(exchange, [record])
	check(label.contains("same segment") and label.contains("edge") and label.contains("hero"), "joined camera summary")
	check(Trace.feedback_line(exchange, []).is_empty(), "older traces and missing contacts")
	if not once:
		for i in 3: game.step()
	check(game.step([], [_touch("c", 5, "second")]).actors.hero.freeze == 5, "separate segment, fresh stop")
	game.reset()
	check(game.step([], [_touch("a", 2)]).actors.hero.freeze == 2, "no ledger survives restart")


func _controls(s: Session) -> void:
	var original := s.revision()
	check(s.selection == 2 and original == ELITE.graph.revision(), "unmodified revision")
	s.control("Field_attacker_freeze_once").button_pressed = true
	check(s.doc.draft.attack_for(&"flurry_right").attacker_freeze_once and not s.doc.draft.attack_for(&"flurry_left").attacker_freeze_once,
			"toggle applies to second track only")
	check(s.revision() != original, "freeze choice changes revision")
	s.history.undo()
	check(s.revision() == original, "restore original revision")
	s.control("Field_camera_mode").item_selected.emit(2)
	check(s.profile() != null and s.profile().enabled and s.control("Field_camera_preset").selected == 0,
			"custom profile with all presets selectable")
	var custom := s.revision()
	s.control("Field_camera_preset").item_selected.emit(5)
	var preset := s.revision()
	check(custom != preset and s.profile().strength == 1.2 and s.profile().steps == 12 and s.profile().zoom == 1.8,
			"finisher preset")
	s.history.undo()
	check(s.revision() == custom, "one undo removes entire preset")
	s.history.redo()
	check(s.revision() == preset, "redo restores all fields")
	var before := s.profile()
	s.control("Field_camera_direction").item_selected.emit(Impulse.Direction.DOWN)
	s.control("Field_camera_strength").value = 0.8
	s.control("Field_camera_steps").value = 8
	s.control("Field_camera_zoom").value = 0.5
	check(s.profile().direction == Impulse.Direction.DOWN and is_equal_approx(s.profile().strength,0.8)
			and s.profile().steps == 8 and is_equal_approx(s.profile().zoom,0.5), "edit camera profile")
	check(before.steps == 12 and before.zoom == 1.8, "earlier snapshot untouched")
	check(s.doc.draft.attack_for(&"flurry_left").regions[0].camera_impulse == null, "first punch unchanged")
	check(s.doc.draft.find_window(&"reversal_2").start_frame == 50, "camera cannot change reversal timing")
	var changed := s.revision()
	var baseline := s.preview.observation()
	var cam := s.preview.view_camera
	var size := cam.size
	s.control("CameraPreview_hit").pressed.emit()
	s.preview._process(0.2)
	check(cam.v_offset > 0. and is_zero_approx(cam.h_offset), "preview retains peak after idle editor frame")
	s.preview._sample_impulse(1)
	check(cam.size < size, "preview zoom peak")
	s.preview._sample_impulse(8)
	check(cam.size == size and cam.v_offset == 0., "settle exactly")
	s.control("CameraPreview_block").pressed.emit()
	var blocked := Vector2(cam.h_offset,cam.v_offset)
	s.control("CameraPreview_parry").pressed.emit()
	check(blocked.dot(Vector2(cam.h_offset,cam.v_offset)) < 0., "opposing guard and parry")
	s.control("CameraPreview_stop").pressed.emit()
	check(is_zero_approx(cam.h_offset) and is_zero_approx(cam.v_offset), "stop preview")
	check(s.revision() == changed and s.preview.observation() == baseline, "simulation preserves pose and document")
	s.control("CameraPreview_hit").pressed.emit()
	s.preview.show_frame(s.doc.draft, 15)
	check(s.preview._impulse == null and cam.v_offset == 0., "scrubbing cancels simulation")
	s.control("Field_camera_mode").item_selected.emit(1)
	check(not s.profile().enabled and s.control("CameraPreview_hit") == null, "explicit off")
	s.control("Field_camera_mode").item_selected.emit(0)
	check(s.profile() == null and s.revision() == original, "inherit restores original revision")
	s.history.undo()
	s.history.undo()
	check(s.revision() == changed, "undo both mode edits")


func _storage(s: Session, path: String) -> void:
	var changed := s.revision()
	check(s.doc.save_file(), "save camera profile " + s.doc.error_message)
	var saved := FileAccess.get_sha256(path)
	check(s.doc.open_file(path) and s.doc.saved_test_error().is_empty() and s.revision() == changed, "cold reload")
	var valid := s.doc.snapshot()
	for pair: Array in [["strength",1.5], ["steps",2], ["steps",19], ["zoom",2.1], ["strength",NAN]]:
		s.profile().set(pair[0], pair[1])
		check(not s.doc.save_file() and s.doc.error_message.contains("camera_impulse." + str(pair[0])), "diagnostic " + str(pair))
		s.doc.apply_snapshot(valid)
	check(FileAccess.get_sha256(path) == saved, "invalid save preserves disk")
	var fork := s.doc.fork_behavior(&"duplicate") as CDBehaviorDef
	fork.attack_for(&"duplicate_flurry_right").regions[0].camera_impulse.steps = 11
	check(s.profile().steps == 8, "fork owns an independent camera profile")


func _run() -> void:
	_ledger(true)
	_ledger(false)
	check(Impulse.sample(0,12) == Vector2.RIGHT and is_equal_approx(Impulse.sample(4,12).x, -0.3)
			and Impulse.sample(12,12) == Vector2.ZERO, "deterministic envelope")
	var path := "user://impact-%d-%d.tres" % [OS.get_process_id(),Time.get_ticks_usec()]
	var s := Session.new()
	check(s.doc.open_file(FLURRY) and s.doc.save_file(path), "private draft")
	root.add_child(s)
	await process_frame
	_controls(s)
	_storage(s, path)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	s.history.free()
	s.free()
	await process_frame
	print("IMPACT_EDITOR checks=", checks, " failures=", failures)
	quit(0 if failures == 0 and checks == 53 else 1)

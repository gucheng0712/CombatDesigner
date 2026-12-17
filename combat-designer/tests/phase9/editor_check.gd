extends SceneTree
## Isolated Timeline document round trips. No user trace, request or project
## action is overwritten. Live EditorPlugin verification runs separately.
const Match = preload("res://samples/freestyle/flow_match.gd")
const Document = preload("res://addons/combat_designer/editor/timeline_document.gd")
const Adapter = preload("res://samples/freestyle/preview_adapter.gd")
const RAM := "res://samples/freestyle/actions/ram.tres"
const CRUSH := "res://samples/freestyle/actions/crush.tres"
const E := Match.Duel.ID
const P := Match.HERO
var checks := 0
var failures := 0
var output := ""
var trial := Fixture.new()
var adapter := Adapter.new()


class Fixture extends "res://samples/freestyle/test_trial.gd":
	var request := {}
	var saved := {}

	func _resolve_selection() -> String:
		return _select_request(request)

	func _save_trace() -> void:
		if is_instance_valid(game):
			saved = _trace_report()


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func press(key: Key, shift := false) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	event.shift_pressed = shift
	trial._input(event)


func tick(count := 1) -> void:
	for i in count:trial._physics_process(1./60.)


func selection(role: CDCharacterConfig, file: String) -> Dictionary:
	return {"graph_path":role.graph.resource_path, "revision":role.graph.revision(),
			"character_path":role.resource_path, "resource_path":file}


func save(label: String, rows: Dictionary) -> void:
	if output.is_empty():return
	var file := FileAccess.open(output.path_join(label + ".json"), FileAccess.WRITE)
	rows.erase("project_path")
	file.store_string(JSON.stringify(rows))


func replay(label: String, doc: Document, first: int, shift: bool, parry: bool) -> String:
	var resource := doc.draft as CDBehaviorDef
	var segment := Match.Duel.strike(resource)
	var response := resource.find_window(&"reversal")
	check(segment.start_frame == first and response.start_frame == first and response.end_frame == first + 7,
			label + " synchronized response")
	var sample := adapter.preview_pose(resource, first)
	check(sample.clip == &"ram" and adapter._elite.visible and not adapter._actor.visible
			and adapter._elite.strike == segment and adapter._elite._hands[1].position.z < -1.6, "elite preview")
	var role := Match.ELITE.duplicate() as CDCharacterConfig
	role.graph = Match.ELITE.graph.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL)
	role.graph.node_for(&"ram").definition = resource
	trial.game.elite_config = role
	trial._selection = role
	trial._revision = role.graph.revision()
	press(KEY_G, shift)
	await physics_frame
	tick(first - 18)
	check(trial.hud._duel_prompt().contains("弹反") == false, "no early window")
	tick()
	if not trial.game.guard_held:
		check(trial.hud._duel_prompt().contains("弹反"), "HUD uses current track")
	tick(50)
	check(trial._paused and trial.game.world.world_step == 38, label + " pause after exchange")
	if not parry:check(trial.hud._duel_prompt().contains("普通格挡"),"block cue after contact")
	press(KEY_F8)
	var report := trial.saved
	var records: Array = report.records.filter(func(row: Dictionary):return row.phase == "exchange")
	check(records.size() == 1, label + " one exchange")
	if records.is_empty():return ""
	var row: Dictionary = records[0]
	check(row.world_step == first + 1 and row.reason == ("parry" if parry else "block") and
			row.source == &"ram" and row.track == &"ram_strike" and row.actor == E, label + " exact source, timing and result")
	check(row.defender_action == (&"guard" if parry else &"guard_hold") and row.defender_frame == (17 if parry else 0)
			and row.counter_end == (first + 61 if parry else -1), label + " guard edge and counter deadline")
	check((trial.game.world.node_for(E) == &"stagger") == parry and trial.game.config == Match.BLADE, label + " enemy slot")
	check(row.revision == role.graph.revision() and row.defender_revision == Match.BLADE.graph.revision()
			and row.has("distance") and row.previous == &"opening", label + " provenance")
	check(report.records.all(func(r: Dictionary):return r.actor != P or r.graph_path == Match.BLADE.graph.resource_path), "mixed actor trace")
	print("TIMING ",label," step=",row.world_step," ",row.reason," ",row.defender_action,"/",row.defender_frame,
			" revision=",row.revision.left(10))
	save(label, report)
	return row.revision


func round_trip() -> void:
	var path := "user://phase9-%d-%d.tres" % [OS.get_process_id(),Time.get_ticks_usec()]
	var doc := Document.new()
	check(doc.open_file(RAM) and doc.save_file(path), "save private copy")
	var a := await replay("A", doc, 24, false, true)
	for i in 3:
		var start := 24 if i == 1 else 30
		var next := doc.snapshot() as CDBehaviorDef
		var attack := next.attack_for(&"ram_strike")
		attack.start_frame = start
		attack.end_frame = start + 6
		doc.apply_snapshot(next)
		check(doc.save_file(), "saved linked motion " + doc.error_message)
		doc = Document.new()
		check(doc.open_file(path) and doc.saved_test_error().is_empty(), "reopen from disk")
		if start == 24:
			check(await replay("A_restored", doc, 24, false, true) == a, "recover original revision")
		else:
			var b := await replay("B_later" if i == 2 else "B", doc, 30, i == 2, i == 2)
			check(b != a, "old trace has stale revision")
	var invalid := doc.snapshot() as CDBehaviorDef
	invalid.attack_for(&"ram_strike").end_frame = invalid.frame_count
	doc.apply_snapshot(invalid)
	check(not doc.save_file(), "reject response one frame past duration")
	check(doc.open_file(path), "failed save preserved file")
	var copy := doc.fork_behavior(&"copy") as CDBehaviorDef
	check(copy.find_window(&"copy_reversal").follow_attack == &"copy_ram_strike", "fork retains linked IDs")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func new_openings() -> void:
	for move in [&"sweep",&"leap",&"flurry"]:
		var def := Match.ELITE.graph.node_for(move).definition
		check(trial._select_request(selection(Match.ELITE,def.resource_path)).is_empty() and trial._opening == move, "select " + move)
		trial.game.trial_opening = move
		trial.game.elite_config = trial._selection
		var attack := Match.Duel.strike(def)
		var sample := adapter.preview_pose(def,attack.start_frame)
		check(sample.clip == move and adapter._elite.strike == attack and adapter._elite.visible, "preview " + move)
		if move == &"leap":
			adapter.preview_pose(def,attack.start_frame-15)
			check(adapter._elite.position.y > 1.8, "preview apex")
			adapter.preview_pose(def,attack.start_frame)
			check(adapter._elite.position.y == 0., "preview landing")
		if move == &"flurry":
			adapter.preview_pose(def,50)
			check(adapter._elite.strike.track_id == &"flurry_right", "preview second fist")
			adapter.preview_pose(def,15)
			check(adapter._elite.strike.track_id == &"flurry_left", "scrub back to first fist")
		for alternate in [false,true]:
			press(KEY_G,alternate)
			await physics_frame
			tick(90)
			check(trial._paused, "autopause after " + move)
			press(KEY_F8)
			var rows := []
			for row in trial.saved.records:
				if row.phase=="exchange":rows.append([row.track,row.reason])
			var expect := [[attack.track_id,&"parry"]]
			if alternate:
				expect = [[&"flurry_left",&"block"],[&"flurry_right",&"parry"]] if move == &"flurry" else [[attack.track_id,&"miss"]]
			check(rows == expect and trial.game.world.values.health(P)==100, "G / Shift+G " + move + str(rows))
			check(trial.game.counter_end > 0 if expect.back()[1] == &"parry" else trial.game.counter_end < 0, "counter only on parry")


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--evidence-dir="):
			output = arg.trim_prefix("--evidence-dir=")
			DirAccess.make_dir_recursive_absolute(output)
	var bad := selection(Match.BLADE, RAM)
	check(not trial._select_request(bad).is_empty(), "wrong action")
	bad = selection(Match.ELITE, RAM)
	bad.character_path = Match.BLADE.resource_path
	check(not trial._select_request(bad).is_empty(), "wrong slot")
	bad = selection(Match.ELITE, RAM)
	bad.revision = "old"
	check(not trial._select_request(bad).is_empty(), "wrong revision")
	trial.request = selection(Match.ELITE, CRUSH)
	root.add_child(trial)
	trial.set_physics_process(false)
	root.add_child(adapter)
	adapter.build(true)
	await physics_frame
	tick(3)
	check(trial.game.duel.cue == &"crush" and trial.game.config == Match.BLADE, "test selected heavy in opponent slot")
	press(KEY_F6)
	tick(3)
	check(trial.game.world.world_step == 3, "paused")
	press(KEY_F7)
	tick(3)
	check(trial.game.world.world_step == 4, "single step")
	press(KEY_F6)
	tick(2)
	check(trial.game.world.world_step == 6, "unpause")
	await new_openings()
	trial.game.trial_opening = &"ram"
	await round_trip()
	check(Match.FOE.graph.node_for(&"cut1").definition.find_window(&"reversal").start_frame == 42, "training unchanged")
	check(trial._select_request(selection(Match.BLADE,"res://samples/freestyle/actions/cut1.tres")).is_empty()
			and trial._opening.is_empty(), "Iris selection restored")
	adapter.preview_pose(Match.BLADE.graph.node_for(&"cut1").definition, 9)
	check(not adapter._elite.visible and adapter._actor.visible, "Iris preview restored")
	print("EDITOR_DUEL checks=",checks," failures=",failures)
	quit(1 if failures else 0)

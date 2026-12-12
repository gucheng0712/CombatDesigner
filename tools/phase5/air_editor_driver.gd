@tool
extends EditorPlugin
## Installed only in the isolated copy used by verify_air_authoring.py.
const CONFIG := "res://samples/phase5/air/fighter.tres"
const ACTION := "res://samples/phase5/air/air_first.tres"

func _enter_tree() -> void:
	if not OS.get_environment("CD_AIR_EDITOR_OUT").is_empty(): _run.call_deferred()

func _check_ending(graph: Variant) -> Dictionary:
	graph.select(&"air_second", &"")
	var endings: Array = []
	for row: Dictionary in graph.relations.rows_for_test().outgoing:
		if row.kind == "end": endings.append(row.target)
	var choice: OptionButton = graph.inspector.fields.grounded_end_target
	for index in choice.item_count:
		if str(choice.get_item_metadata(index)) == "land": choice.select(index)
	graph.apply_fields()
	var changed: StringName = graph.doc.draft.node_for(&"air_second").grounded_end_target
	graph.undo(false)
	var restored: StringName = graph.doc.draft.node_for(&"air_second").grounded_end_target
	return {"endings": endings, "changed": changed, "undo": restored,
			"passed": endings == [&"fall", &"air_land"] and changed == &"land" and restored == &"air_land"}

func _check_inheritance(timeline: Variant, previous: int) -> Dictionary:
	timeline._select(3)
	timeline.fields.reveal_section("hit", 1)
	await get_tree().create_timer(0.2).timeout
	var mode: OptionButton = timeline.fields.find_child("Field_impact_mode", true, false)
	var vector_visible: bool = timeline.fields.find_child("Vec_knockback", true, false) != null
	if mode != null: mode.item_selected.emit(CDAttackRegion.ImpactMode.KEEP)
	await get_tree().create_timer(0.2).timeout
	var hidden: bool = timeline.fields.find_child("Vec_knockback", true, false) == null
	var inherited: bool = timeline.doc.draft.tracks[3].regions[0].impact_mode == CDAttackRegion.ImpactMode.KEEP
	var history: UndoRedo = timeline.history.get_history_undo_redo(timeline.history.get_object_history_id(timeline.doc))
	if inherited: history.undo()
	await get_tree().process_frame
	var restored: bool = timeline.doc.draft.tracks[3].regions[0].impact_mode == CDAttackRegion.ImpactMode.AUTO
	timeline._select(previous)
	return {"initial_vector": vector_visible, "inherited": inherited, "hidden": hidden, "undo": restored,
			"passed": vector_visible and hidden and inherited and restored}

func _check_air_fields(timeline: Variant) -> Dictionary:
	var fields: Variant = timeline.fields
	var tab: int = fields.tabs.current_tab
	fields.reveal_section("animation_motion", 2)
	await get_tree().create_timer(0.2).timeout
	var history: UndoRedo = timeline.history.get_history_undo_redo(timeline.history.get_object_history_id(timeline.doc))
	var report := {"passed":true, "checks":{}}
	for key: String in ["gravity_scale", "air_hold_start", "air_hold_frames", "target_float_frames",
			"assist_frames", "assist_speed", "chase_lift"]:
		var spin := fields.find_child("Field_" + key, true, false) as SpinBox
		var before := float(timeline.doc.draft.get(key))
		var changed := false
		if spin != null and is_equal_approx(spin.value, before):
			spin.value = before + 1
			await get_tree().create_timer(0.1).timeout
			changed = is_equal_approx(float(timeline.doc.draft.get(key)), before + 1)
			if changed: history.undo()
			await get_tree().create_timer(0.1).timeout
		var ok := changed and is_equal_approx(float(timeline.doc.draft.get(key)), before)
		report.checks[key] = ok
		report.passed = report.passed and ok
	fields.tabs.current_tab = tab
	await get_tree().process_frame
	return report

func _run() -> void:
	var output := OS.get_environment("CD_AIR_EDITOR_OUT")
	await get_tree().create_timer(2.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await get_tree().process_frame
	var root := EditorInterface.get_base_control()
	var graph: Variant = root.find_child("CombatGraphWorkspace", true, false)
	var timeline: Variant = root.find_child("CombatTimelineWorkspace", true, false)
	EditorInterface.edit_resource(load(CONFIG))
	await get_tree().create_timer(0.5).timeout
	var cold := OS.get_environment("CD_AIR_COLD") == "1"
	var first_miss := {}
	var ending := {}
	if cold:
		graph.trace.open_report(output.path_join("edited/normal-trace.json"))
		for row: Dictionary in graph.trace.report.records:
			if row.world_step == 64 and row.rule == "second" and row.reason == "window_closed":
				first_miss = row
				graph._locate_record(row, true)
				break
	else:
		ending = _check_ending(graph)
		graph.select(&"air_first", &"second")
		graph.open_timeline()
	await get_tree().create_timer(0.5).timeout
	var i: int = timeline.selection
	var inheritance := {}
	var assists := {}
	if not cold:
		assists = await _check_air_fields(timeline)
		inheritance = await _check_inheritance(timeline, i)
	var window := timeline.doc.draft.tracks[i] as CDBehaviorTrack
	var expected := 22 if cold else 36
	var report := {"source":graph.selected_node, "rule":graph.selected_rule, "destination":graph.doc.draft.node_for(&"air_first").rules[0].target,
			"window":window.track_id, "reopened_end":window.end_frame, "path":timeline.doc.path, "passed":false, "located_record":first_miss}
	if report.source == &"air_first" and report.rule == &"second" and report.destination == &"air_second" and report.window == &"second_window" and report.reopened_end == expected and report.path == ACTION:
		report.passed = true
		if not cold:
			var before := FileAccess.get_sha256(ACTION)
			timeline.lanes.interval_changed.emit(i, window.start_frame, 22)
			timeline._save()
			report.edited = (ResourceLoader.load(ACTION, "", ResourceLoader.CACHE_MODE_IGNORE) as CDBehaviorDef).find_window(&"second_window").end_frame
			DirAccess.copy_absolute(ProjectSettings.globalize_path(ACTION), output.path_join("edited.tres"))
			var history: UndoRedo = timeline.history.get_history_undo_redo(timeline.history.get_object_history_id(timeline.doc))
			history.undo()
			await get_tree().process_frame
			timeline._save()
			report.restored_bytes = FileAccess.get_sha256(ACTION) == before
			DirAccess.copy_absolute(ProjectSettings.globalize_path(ACTION), output.path_join("restored.tres"))
			report.ending = ending
			report.air_assists = assists
			report.inheritance = inheritance
			report.passed = report.edited == 22 and report.restored_bytes and ending.passed and inheritance.passed and assists.passed
	await get_tree().create_timer(0.5).timeout
	if DisplayServer.get_name() != "headless":
		get_viewport().get_texture().get_image().save_png(output.path_join("cold.png" if cold else "timeline.png"))
	var f := FileAccess.open(output.path_join("cold.json" if cold else "edit.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "\t"))
	f = null
	if DisplayServer.get_name() == "headless" or not report.passed:
		get_tree().quit(0 if report.passed else 1)
		return
	var close := InputEventKey.new()
	close.keycode = KEY_Q
	close.ctrl_pressed = true
	close.pressed = true
	Input.parse_input_event(close)

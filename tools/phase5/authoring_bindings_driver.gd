@tool
extends EditorPlugin

const ACTION := "res://samples/phase5/mixed/launcher.tres"
const CHARACTER := "res://samples/phase5/mixed/fighter.tres"
const GRAPH := "res://samples/phase5/mixed/air_graph.tres"
const HURT := "res://test_hurt.tres"
const RIG := "res://samples/phase5/poses/knight_pose.tres"
var output := OS.get_environment("CD_BINDING_DIR")
var mode := OS.get_environment("CD_BINDING_MODE")
var checks := {}
var timeline: Variant
var graph: Variant

func _enter_tree() -> void:
	if mode in ["edit", "cold"]:
		_run.call_deferred()

func _run() -> void:
	await get_tree().create_timer(1.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await get_tree().process_frame
	timeline = EditorInterface.get_base_control().find_child("CombatTimelineWorkspace", true, false)
	graph = EditorInterface.get_base_control().find_child("CombatGraphWorkspace", true, false)
	if mode == "edit":
		timeline.open_path(ACTION)
		checks["direct_action_rig"] = timeline.preview.pose_rig == load(RIG)
		checks["direct_action_graph_end"] = not timeline._blocked()
		var changed: Resource = timeline.doc.snapshot()
		changed.tracks[2].regions[0].radius = 0.71
		timeline.commit("调整半径", changed)
		var version: int = timeline.doc.get_meta("timeline_version")
		timeline.preview.set_rig(null)
		timeline.doc.validate_legacy_rules = true
		graph.open_path(CHARACTER)
		graph.select(&"launcher", &"chase")
		graph.open_timeline()
		checks["kept_unsaved_draft"] = is_equal_approx(timeline.doc.draft.tracks[2].regions[0].radius, 0.71)
		checks["kept_history"] = timeline.doc.get_meta("timeline_version") == version and not timeline.undo_button.disabled
		checks["same_doc_rig"] = timeline.preview.pose_rig == load(RIG)
		checks["uses_graph_end"] = not timeline._blocked()
		timeline._reload()
		var fingerprint := FileAccess.get_sha256(ACTION)
		var bad: Resource = timeline.doc.snapshot()
		bad.tracks[2].regions[0].socket_id = &"spelling_error"
		timeline.commit("错误挂点", bad)
		timeline._save()
		checks["invalid_timeline_rejected"] = FileAccess.get_sha256(ACTION) == fingerprint
		graph.save()
		checks["invalid_graph_rejected"] = FileAccess.get_sha256(ACTION) == fingerprint
		checks["kept_invalid_draft"] = timeline.doc.draft.tracks[2].regions[0].socket_id == &"spelling_error"
		var fixed: Resource = timeline.doc.snapshot()
		fixed.tracks[2].regions[0].socket_id = &"weapon_hand"
		fixed.tracks[2].regions[0].radius = 0.73
		timeline.commit("校正挂点", fixed)
		timeline._save()
		checks["valid_edit_saved"] = timeline.doc.get_meta("timeline_saved") == timeline.doc.get_meta("timeline_version")
	graph.open_path(GRAPH)
	graph.select(&"launcher", &"chase")
	graph.open_timeline()
	checks["bare_graph_character"] = graph.test_context().get("character_path", "") == CHARACTER
	checks["bare_graph_rig"] = timeline.preview.pose_rig == load(RIG)
	var disk := ResourceLoader.load(ACTION, "", ResourceLoader.CACHE_MODE_IGNORE)
	checks["saved_socket"] = disk.tracks[2].regions[0].socket_id == &"weapon_hand"
	checks["saved_radius"] = is_equal_approx(disk.tracks[2].regions[0].radius, 0.73)
	if mode == "edit":
		await _save_impact_choices()
		timeline.open_path(HURT)
		var part: Resource = timeline.doc.snapshot()
		part.reference_mode = 1
		part.socket_id = &"weapon_hand"
		timeline.commit("受击挂点", part)
		timeline._save()
		checks["hurt_keeps_rig"] = timeline.preview.pose_rig == load(RIG)
		checks["hurt_trial_validated"] = timeline._hurt_trial_error(timeline.doc.draft).is_empty()
		var request: Dictionary = timeline.trial_request()
		checks["hurt_trial_context"] = request.get("reference_path", "") == ACTION and request.get("rig_path", "") == RIG
		var req := FileAccess.open(output.path_join("request.json"), FileAccess.WRITE)
		req.store_string(JSON.stringify(request, "  "))
		req.close()
		timeline.fields.request_rebuild()
		await get_tree().create_timer(0.3).timeout
		var button := timeline.fields.find_child("ExtractTrajectory", true, false) as Button
		checks["hurt_extraction_available"] = button != null
		if button:
			button.pressed.emit()
			var dialog: ConfirmationDialog = timeline.fields.get_node("ConfirmExtraction")
			dialog.hide()
			dialog.confirmed.emit()
			timeline._save()
			await get_tree().create_timer(0.2).timeout
	else:
		_verify_impact_choices()
	var saved := ResourceLoader.load(HURT, "", ResourceLoader.CACHE_MODE_IGNORE)
	checks["hurt_saved_by_behavior"] = saved.trajectories_by_behavior.has(&"launcher")
	var file := FileAccess.open(output.path_join(mode+".json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"passed":not checks.values().has(false), "checks":checks, "pid":OS.get_process_id()}, "  "))
	file.close()
	get_tree().quit()


func _save_impact_choices() -> void:
	timeline._select(2)
	timeline.fields.reveal_section("hit", 1)
	await get_tree().process_frame
	var menu := timeline.fields.find_child("Field_impact_mode", true, false) as OptionButton
	var choices := {"legacy_auto":menu.item_count == 3 and menu.selected == CDAttackRegion.ImpactMode.AUTO}
	# Keep each serialized choice for the next editor process. Restore AUTO before the trial runs.
	for choice: int in [CDAttackRegion.ImpactMode.KEEP, CDAttackRegion.ImpactMode.SET, CDAttackRegion.ImpactMode.AUTO]:
		menu = timeline.fields.find_child("Field_impact_mode", true, false) as OptionButton
		menu.select(choice)
		menu.item_selected.emit(choice)
		await get_tree().process_frame
		var vector: Node = timeline.fields.find_child("Vec_knockback", true, false)
		choices["visible_vector_%d" % choice] = (vector != null) == (choice != CDAttackRegion.ImpactMode.KEEP)
		timeline._save()
		await get_tree().process_frame
		var copy := FileAccess.open("user://impact_%d.tres" % choice, FileAccess.WRITE)
		copy.store_buffer(FileAccess.get_file_as_bytes(ACTION))
		copy.close()
	var file := FileAccess.open("user://impact_choices.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(choices))
	file.close()


func _verify_impact_choices() -> void:
	var choices: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("user://impact_choices.json"))
	for choice in 3:
		var saved := ResourceLoader.load("user://impact_%d.tres" % choice, "", ResourceLoader.CACHE_MODE_IGNORE)
		var region := saved.tracks[2].regions[0] as CDAttackRegion
		choices["saved_%d" % choice] = region.impact_mode == choice
		choices["nonzero_%d" % choice] = not region.knockback.is_zero_approx() and (
				region.sets_impact_velocity() == (choice != CDAttackRegion.ImpactMode.KEEP))
		region.knockback = Vector3.ZERO
		choices["zero_%d" % choice] = region.sets_impact_velocity() == (choice == CDAttackRegion.ImpactMode.SET)
	var file := FileAccess.open(output.path_join("impact-menu.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"passed":choices.size() == 13 and not choices.values().has(false),
			"checks":choices, "engine":Engine.get_version_info().string, "pid":OS.get_process_id()}, "  "))
	file.close()

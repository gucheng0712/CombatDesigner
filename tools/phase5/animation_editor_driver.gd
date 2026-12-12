@tool
extends EditorPlugin
const ROOT_MOVE := "res://samples/phase5/motion/stride_root.tres"
const SWING := "res://samples/phase5/mixed/launcher.tres"
const RIG = preload("res://samples/phase5/poses/knight_pose.tres")
var output := OS.get_environment("CD_ANIMATION_EVIDENCE")
var checks: Dictionary = {}
var timeline: Variant

func _enter_tree() -> void:
	if not output.is_empty():
		_run.call_deferred()

func _settle() -> void:
	await get_tree().create_timer(0.35).timeout

func _run() -> void:
	await get_tree().create_timer(2.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await get_tree().process_frame
	timeline = EditorInterface.get_base_control().find_child("CombatTimelineWorkspace", true, false)
	timeline.get_parent().make_visible()
	timeline.open_path(ROOT_MOVE)
	timeline.fields.reveal_section("animation_motion", 2)
	await _settle()
	var cold := OS.get_environment("CD_ANIMATION_COLD") == "1"
	if not cold:
		await _extract("ExtractMotion")
		var key: SpinBox = timeline.fields.find_child("MotionKey_forward", true, false).get_child(1)
		key.value += 0.125
		await _settle()
		timeline._save()
		print("Motion save: ",timeline.status.text)
	checks["saved_horizontal_key"] = timeline.doc.draft.motion_source == 2 and is_equal_approx(timeline.doc.draft.extracted_motion.forward.get_point_position(0).y, 0.125)
	if not cold:
		await _decline("ExtractMotion")
		checks["declining_reimport_preserves_key"] = is_equal_approx(timeline.doc.draft.extracted_motion.forward.get_point_position(0).y, 0.125)
		_shot("motion")
	var graph: Variant = EditorInterface.get_base_control().find_child("CombatGraphWorkspace", true, false)
	graph.open_path("res://samples/phase5/mixed/fighter.tres")
	graph.select(&"launcher", &"chase")
	graph.open_timeline()
	await _settle()
	checks["character_rig_loaded_from_graph"] = timeline.doc.path == SWING and timeline.preview.pose_rig == RIG
	timeline._select(2)
	timeline._seek(13)
	await _settle()
	var before: Vector3 = timeline.preview.observation().areas[0].center
	if not cold:
		await _extract("ExtractTrajectory")
		var after: Vector3 = timeline.preview.observation().areas[0].center
		checks["overlay_same_after_extraction"] = before.distance_to(after) < 0.001
		var row: Control = timeline.fields.find_child("TrajectoryKey_positions", true, false)
		var field := row.get_child(0) as SpinBox
		field.value += 0.25
		await _settle()
		checks["overlay_moves_with_edited_key"] = absf(timeline.preview.observation().areas[0].center.x - before.x - 0.25) < 0.001
		timeline._save()
		print("Trajectory save: ",timeline.status.text, " / ",timeline.doc.diagnostics())
		DirAccess.copy_absolute(ProjectSettings.globalize_path(SWING), output.path_join("edited-launcher.tres"))
		_shot("trajectory")
	var def: CDBehaviorDef = timeline.doc.draft
	var area: CDAttackRegion = def.tracks[2].regions[0]
	var source := RIG.extract_trajectory(def, &"weapon_hand")
	print("Reopened mode and position: ", area.reference_mode, " ", area.trajectory.positions[13] if area.trajectory != null else null, " source ", source.trajectory.positions[13])
	checks["saved_trajectory_key"] = area.reference_mode == 2 and absf(area.trajectory.positions[13].x - source.trajectory.positions[13].x - 0.25) < 0.001
	var passed := not checks.values().has(false)
	var file := FileAccess.open(output.path_join("cold.json" if cold else "edit.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"passed":passed, "checks":checks}, "  "))
	file.close()
	if not passed:
		get_tree().quit(1)
	else:
		var close := InputEventKey.new()
		close.keycode = KEY_Q
		close.ctrl_pressed = true
		close.pressed = true
		Input.parse_input_event(close)

func _extract(key: String) -> void:
	var button: Button = timeline.fields.find_child(key, true, false)
	button.pressed.emit()
	await _settle()
	var dialog: ConfirmationDialog = timeline.fields.get_node("ConfirmExtraction")
	dialog.hide()
	dialog.confirmed.emit()
	await _settle()

func _decline(key: String) -> void:
	var button: Button = timeline.fields.find_child(key, true, false)
	button.pressed.emit()
	await _settle()
	var dialog: ConfirmationDialog = timeline.fields.get_node("ConfirmExtraction")
	checks["reimport_shows_difference"] = dialog.dialog_text.contains("0.1250")
	dialog.hide()
	dialog.canceled.emit()
	await _settle()

func _shot(name_key: String) -> void:
	get_viewport().get_texture().get_image().save_png(output.path_join(name_key + ".png"))

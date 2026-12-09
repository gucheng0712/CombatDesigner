@tool
extends EditorPlugin
## Injected only into the unpacked acceptance copy after a clean import and ordinary editor start.

func _enter_tree() -> void:
	inspect.call_deferred()


func inspect() -> void:
	for index: int in 30:
		await get_tree().process_frame
	var checks := {}
	var interface := EditorInterface.get_base_control()
	var workspace: Variant = interface.find_child("CombatTimelineWorkspace", true, false)
	checks.engine_editor = Engine.is_editor_hint()
	checks.plugin_enabled = EditorInterface.is_plugin_enabled("res://addons/combat_designer/editor/plugin.cfg")
	checks.live_workspace = workspace != null
	var sample := "res://samples/phase2/actions/playable/light_attack.tres"
	var sample_hash := FileAccess.get_sha256(sample)
	var observed := {}
	if workspace != null:
		workspace.open_path(sample)
		workspace._seek(18)
		for index: int in 4:
			await get_tree().process_frame
		var preview: Dictionary = workspace.preview.observation()
		observed = {"behavior":workspace.doc.draft.behavior_id, "frames":workspace.doc.draft.frame_count,
			"frame":preview.frame, "clip":preview.pose.get("clip",""), "areas":preview.areas,
			"window_start":workspace.doc.draft.find_window(&"follow_window").start_frame,
			"status":workspace.preview.status.text}
		checks.authored_sample_opened = observed.behavior == &"light_attack" and observed.frames == 54 and observed.window_start == 37
		checks.imported_pose = preview.frame == 18 and not str(observed.clip).is_empty() and preview.pose.get("warning","") == ""
		checks.active_attack_region = preview.areas.size() == 1 and preview.areas[0].region == &"strike_a_edge"
		checks.sample_unchanged = FileAccess.get_sha256(sample) == sample_hash
	checks.playable_scene_resolves = ResourceLoader.load("res://samples/phase2/arena.tscn") is PackedScene
	checks.saved_test_scene_resolves = ResourceLoader.load("res://samples/phase3/authoring_lab.tscn") is PackedScene
	var ok: bool = checks.size() == 9 and checks.values().all(func(value: Variant) -> bool: return value == true)
	var output := FileAccess.open(OS.get_environment("CD_EDITOR_PACKAGE_REPORT"), FileAccess.WRITE)
	output.store_string(JSON.stringify({"passed":ok,"checks":checks,"sample":sample,"observed":observed,
		"display_driver":DisplayServer.get_name(),"pid":OS.get_process_id()},"  ") + "\n")
	output.close()
	print("TIMELINE_PROJECT_REVIEW ",JSON.stringify(checks)," ",JSON.stringify(observed))
	get_tree().quit(0 if ok else 1)

extends SceneTree
## Exercise editor draft operations independently of the editor UI.
const Document = preload("res://addons/combat_designer/editor/timeline_document.gd")
const Behavior = preload("res://addons/combat_designer/behavior_def.gd")
const Track = preload("res://addons/combat_designer/behavior_track.gd")
const Rule = preload("res://addons/combat_designer/behavior_transition.gd")
const LIGHT := "res://samples/phase2/actions/playable/light_attack.tres"
const DODGE := "res://samples/phase2/actions/dodge.tres"
var checks: Array[Dictionary] = []
var scratch: String


func _initialize() -> void:
	scratch = "user://phase3-authoring-%s-%s" % [OS.get_process_id(), Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(scratch)
	var staged := scratch.path_join("light.tres")
	DirAccess.copy_absolute(LIGHT, staged)
	var original := FileAccess.get_sha256(staged)
	var doc := Document.new()
	_check("open_without_writes", doc.open_file(staged) and original == FileAccess.get_sha256(staged), original)
	var original_draft := doc.snapshot() as Behavior
	var reordered := doc.snapshot() as Behavior
	reordered.resource_name = "实验横斩"
	reordered.find_window(&"follow_window").resource_name = "接刀"
	reordered.tracks.reverse()
	doc.apply_snapshot(reordered)
	_check("rename_and_reorder_keep_references", _errors(doc).is_empty() and doc.draft.resource_name == "实验横斩", doc.diagnostics())
	var independent := doc.fork_behavior(&"separate_cut") as Behavior
	_check("independent_ids_and_internal_links", independent != null and independent.find_window(&"separate_cut_follow_window") != null and (independent.transitions[0] as Rule).window_id == &"separate_cut_follow_window" and (independent.transitions[1] as Rule).required_hit == &"separate_cut_strike_a" and (independent.transitions[0] as Rule).target == &"light_follow" and independent.pose_profile == &"light_attack", {"behavior":independent.behavior_id,"window":(independent.transitions[0] as Rule).window_id,"external_target":(independent.transitions[0] as Rule).target})
	for row: Track in independent.tracks:
		if row.kind == &"event":
			_check("copied_event_retains_gameplay_key", row.track_id != &"swing" and row.signal_key() == &"swing", [row.track_id,row.signal_key()])
	var separate_path := scratch.path_join("independent.tres")
	var fork_doc := Document.new()
	fork_doc.new_behavior(&"separate_cut")
	fork_doc.apply_snapshot(independent)
	_check("independent_save",fork_doc.save_file(separate_path),fork_doc.error_message)
	var reopen := Document.new()
	_check("reopen_deep_resource",reopen.open_file(separate_path) and reopen.draft.resource_name == reordered.resource_name and _errors(reopen).is_empty(),reopen.diagnostics())
	var removed := doc.snapshot() as Behavior
	removed.tracks.erase(removed.find_window(&"follow_window"))
	var history := UndoRedo.new()
	history.create_action("删除窗口")
	history.add_do_method(doc.apply_snapshot.bind(removed))
	history.add_undo_method(doc.apply_snapshot.bind(reordered))
	history.commit_action()
	var dangling: Array = _errors(doc)
	var fields := []
	for item: Dictionary in dangling:
		fields.append(item.field)
	_check("two_dangling_rules_block_save_and_test",fields.has("follow.window_id") and fields.has("finisher.window_id") and not doc.save_file() and not doc.saved_test_error().is_empty() and FileAccess.get_sha256(staged) == original,dangling)
	history.undo()
	var undo_valid: bool = _errors(doc).is_empty() and doc.draft.find_window(&"follow_window").start_frame == 37
	history.redo()
	var redo_invalid := _errors(doc).size() == 2
	history.undo()
	_check("atomic_undo_redo_and_restore",undo_valid and redo_invalid and doc.save_file(), doc.diagnostics())
	history.clear_history()
	history.free()
	doc.apply_snapshot(original_draft)
	_check("restore_original_bytes_and_comments",doc.save_file() and FileAccess.get_sha256(staged) == original, {"expected":original,"actual":FileAccess.get_sha256(staged)})
	var malformed := original_draft.duplicate_deep() as Behavior
	malformed.tracks[0].track_id = malformed.tracks[1].track_id
	malformed.tracks[1].end_frame = malformed.tracks[1].start_frame
	malformed.transitions[0].priority = malformed.transitions[1].priority
	doc.apply_snapshot(malformed)
	var invalid: Array = _errors(doc)
	_check("duplicates_empty_interval_priority_and_hit_reference",invalid.size() >= 4 and not doc.save_file(),invalid)
	var warned := original_draft.duplicate_deep() as Behavior
	var extra := Track.new()
	extra.track_id = &"unused"
	extra.kind = &"window"
	warned.tracks.append(extra)
	doc.apply_snapshot(warned)
	_check("unused_window_warns_but_saves",doc.diagnostics().size() == 1 and doc.diagnostics()[0].severity == "warning" and doc.save_file(),doc.diagnostics())
	# The original session and a newly opened one must not overwrite concurrent changes.
	var peer := Document.new()
	peer.open_file(staged)
	var peer_edit := peer.snapshot() as Behavior
	peer_edit.resource_name = "另一个会话"
	peer.apply_snapshot(peer_edit)
	peer.save_file()
	_check("intervening_disk_revision_is_protected",not doc.save_file() and not doc.saved_test_error().is_empty(),doc.error_message)
	var raw := FileAccess.get_file_as_string(LIGHT)
	for scenario: String in ["unknown_version","missing_required_dependency"]:
		var file_path := scratch.path_join(scenario+".tres")
		var altered := raw + "\nschema_version = 45\n" if scenario == "unknown_version" else raw.replace("res://addons/combat_designer/behavior_track.gd","res://missing_phase3_required.gd")
		var file := FileAccess.open(file_path, FileAccess.WRITE)
		file.store_string(altered)
		file.close()
		var before := FileAccess.get_sha256(file_path)
		var guarded := Document.new()
		var refused := not guarded.open_file(file_path) and not guarded.save_file() and not guarded.saved_test_error().is_empty() and not _errors(guarded).is_empty()
		_check(scenario,refused and before == FileAccess.get_sha256(file_path),guarded.diagnostics())
	# An external resource stays a shared reference on a snapshot and on an independent copy.
	var external := Curve.new()
	external.add_point(Vector2.ZERO)
	external.add_point(Vector2.ONE)
	var curve_path := scratch.path_join("shared.tres")
	ResourceSaver.save(external,curve_path)
	var dodge := Document.new()
	dodge.open_file(DODGE)
	dodge.draft.motion_curve = ResourceLoader.load(curve_path)
	var copied_dodge := dodge.fork_behavior(&"sidestep") as Behavior
	_check("preserve_external_curve_and_invulnerability",copied_dodge.motion_curve.resource_path == curve_path and (copied_dodge.tracks[0] as Track).signal_key() == &"invulnerable", {"path":copied_dodge.motion_curve.resource_path,"effect":(copied_dodge.tracks[0] as Track).signal_key()})
	var dependency_doc := Document.new()
	dependency_doc.new_behavior(&"sidestep")
	dependency_doc.apply_snapshot(copied_dodge)
	var dep_path := scratch.path_join("sidestep.tres")
	dependency_doc.save_file(dep_path)
	var dep_hash := FileAccess.get_sha256(dep_path)
	DirAccess.remove_absolute(curve_path)
	var dependency_edit := dependency_doc.snapshot() as Behavior
	dependency_edit.resource_name = "需要曲线"
	dependency_doc.apply_snapshot(dependency_edit)
	var test_guard := dependency_doc.saved_test_error()
	_check("removed_dependency_after_open",not test_guard.is_empty() and not dependency_doc.save_file() and FileAccess.get_sha256(dep_path) == dep_hash,test_guard)
	var fresh := Document.new()
	fresh.new_behavior(&"calibrate")
	_check("blank_behavior",fresh.draft.behavior_id == &"calibrate" and fresh.draft.frame_count == 40 and fresh.diagnostics().is_empty(),fresh.diagnostics())
	for name: String in DirAccess.get_files_at(scratch):
		DirAccess.remove_absolute(scratch.path_join(name))
	DirAccess.remove_absolute(scratch)
	var passed := checks.all(func(x: Dictionary) -> bool: return x.passed)
	var out := ProjectSettings.globalize_path("user://")
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--evidence-dir="): out = arg.trim_prefix("--evidence-dir=")
	DirAccess.make_dir_recursive_absolute(out)
	var evidence := FileAccess.open(out.path_join("document.json"),FileAccess.WRITE)
	evidence.store_string(JSON.stringify({"passed":passed,"engine":Engine.get_version_info().string,"original_sha256":original,"checks":checks},"\t"))
	evidence.close()
	print("Timeline document: ",passed," (",checks.size()," checks)")
	quit(0 if passed else 1)


func _errors(doc: Document) -> Array:
	return doc.diagnostics().filter(func(issue: Dictionary) -> bool: return issue.severity == "error")


func _check(id: String, passed: bool, details: Variant) -> void:
	checks.append({"case":id,"passed":passed,"details":details})
	if not passed: printerr("FAIL ",id," ",details)

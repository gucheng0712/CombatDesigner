extends RefCounted
## Save and reopen an isolated Timeline edit. Never modify a project action,
## the editor's current selection or the player's last saved Trace.
const Document = preload("res://addons/combat_designer/editor/timeline_document.gd")


static func with_end(role: CDCharacterConfig, action: StringName, window: StringName, end: int) -> CDCharacterConfig:
	var doc := Document.new()
	var path := "user://phase10-%d-%d.tres" % [OS.get_process_id(), Time.get_ticks_usec()]
	var source := role.graph.node_for(action).definition
	if not source.resource_path.is_empty():
		if not doc.open_file(source.resource_path):return null
	else:
		doc.apply_snapshot(source)
	var next := doc.snapshot() as CDBehaviorDef
	next.find_window(window).end_frame = end
	doc.apply_snapshot(next)
	if not doc.save_file(path):return null
	var saved := Document.new()
	var valid := saved.open_file(path) and saved.saved_test_error().is_empty()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if not valid:return null
	var copy := role.duplicate() as CDCharacterConfig
	copy.graph = role.graph.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL)
	copy.graph.node_for(action).definition = saved.draft
	return copy

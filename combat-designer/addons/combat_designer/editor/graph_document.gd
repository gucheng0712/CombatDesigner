@tool
extends "timeline_document.gd"

const Graph = preload("../behavior_graph.gd")
const NodeDef = preload("../behavior_node.gd")

var character: CDCharacterConfig
var layout := ConfigFile.new()
var _loaded_layout_path := ""
var saved_revision := ""
var definition_revisions: Dictionary = {}


func _accepts(value: Resource) -> bool:
	return value is Graph


static func extension_registry() -> Dictionary:
	var registry: Dictionary = {}
	var paths: Dictionary = ProjectSettings.get_setting("combat_designer/authoring/extensions", {})
	for key: Variant in paths:
		var path := str(paths[key])
		if not FileAccess.file_exists(path):
			continue
		var script := ResourceLoader.load(path) as Script
		if script != null and script.can_instantiate():
			registry[StringName(key)] = script.new()
	return registry


func validation_errors(candidate: Graph) -> PackedStringArray:
	var extensions := extension_registry()
	if character != null:
		return character.validation_errors(extensions, candidate)
	return candidate.validation_errors(extensions)


func _issues(value: Resource) -> Array[Dictionary]:
	var issues: Array[Dictionary] = []
	if not value is Graph:
		issues.append({"severity":"error", "field":"graph", "message":"Missing graph", "rule_id":&"", "track_id":&""})
		return issues
	for problem: String in validation_errors(value as Graph):
		issues.append({"severity":"error", "field":"graph", "message":problem, "rule_id":&"", "track_id":&""})
	return issues


func open_file(file_path: String) -> bool:
	layout = ConfigFile.new()
	_loaded_layout_path = ""
	if not super.open_file(file_path):
		return false
	_loaded_layout_path = layout_path()
	if FileAccess.file_exists(layout_path()):
		layout.load(layout_path())
	mark_saved()
	return true


func layout_path() -> String:
	return path.get_basename() + ".layout.cfg"


func mark_saved() -> void:
	saved_revision = (draft as Graph).revision()
	definition_revisions.clear()
	for item: Resource in (draft as Graph).nodes:
		var node := item as NodeDef
		if node != null and node.definition != null:
			var file := node.definition.resource_path
			if not file.is_empty():
				definition_revisions[file] = FileAccess.get_sha256(file)


func dependency_error() -> String:
	for key: String in definition_revisions:
		if FileAccess.get_sha256(key) != definition_revisions[key]:
			return "External revision changed / 外部行为已被修改 · " + key
	return ""


func dirty() -> bool:
	return draft != null and (path.is_empty() or (draft as Graph).revision() != saved_revision)


## Validate a linked timeline draft against the graph without changing either document.
func with_behavior(replacement: Behavior, source_path: String) -> Graph:
	var value := snapshot() as Graph
	for item: Resource in value.nodes:
		var node := item as NodeDef
		if node != null and node.definition != null and node.definition.resource_path == source_path:
			node.definition = replacement
	return value


func position_for(id: StringName, index: int) -> Vector2:
	return layout.get_value("nodes", str(id), Vector2(40 + index % 4 * 275, 40 + index / 4 * 205))


func move_node(id: StringName, pos: Vector2) -> bool:
	return edit_layout(func(latest: ConfigFile) -> bool:
		latest.set_value("nodes", str(id), pos)
		return true)


## A second editor can own another layout change. Start from its latest sidecar;
## otherwise moving a node in one window could discard groups made in the other.
func edit_layout(change: Callable) -> bool:
	var next := ConfigFile.new()
	if not path.is_empty() and _loaded_layout_path == layout_path() and FileAccess.file_exists(layout_path()):
		if next.load(layout_path()) != OK:
			return false
	elif next.parse(layout.encode_to_text()) != OK:
		return false
	if not change.call(next):
		return false
	if not path.is_empty() and not _publish_layout(next):
		return false
	layout = next
	return true


## New and Save As graphs acquire their path after their first save.
func flush_layout() -> bool:
	if path.is_empty() or layout.get_sections().is_empty() or layout_path() == _loaded_layout_path:
		return true
	return _publish_layout(layout)


func _publish_layout(next: ConfigFile) -> bool:
	var target := layout_path()
	var staged := target + ".%s-%s.tmp" % [OS.get_process_id(), Time.get_ticks_usec()]
	if next.save(staged) != OK:
		return false
	if DirAccess.rename_absolute(staged, target) != OK:
		DirAccess.remove_absolute(staged)
		return false
	_loaded_layout_path = target
	return true


## Publish the graph and a linked timeline together. Keep both drafts when publication fails.
func save_pair(behavior_doc: RefCounted, target: String = "") -> bool:
	if not dependency_error().is_empty():
		return _failure(dependency_error())
	if behavior_doc == null or not behavior_doc.draft is Behavior or not definition_revisions.has(behavior_doc.path):
		if not save_file(target):
			return false
		mark_saved()
		return true
	var changed_behavior := behavior_doc.draft as Behavior
	var check := with_behavior(changed_behavior, behavior_doc.path)
	var issues := _issues(check)
	if not issues.is_empty():
		return _failure(str(issues.front().message))
	var old_bytes := FileAccess.get_file_as_bytes(behavior_doc.path)
	var old_hash: String = behavior_doc._fingerprint
	if not behavior_doc.save_file():
		return _failure(behavior_doc.error_message)
	var new_hash: String = behavior_doc._fingerprint
	# Give staged validation the exact on-disk definition produced by the first write.
	var fresh := ResourceLoader.load(behavior_doc.path, "", ResourceLoader.CACHE_MODE_REPLACE) as Behavior
	for item: Resource in (draft as Graph).nodes:
		var node := item as NodeDef
		if node.definition != null and node.definition.resource_path == behavior_doc.path:
			node.definition = fresh
	if not save_file(target):
		if old_hash != new_hash and FileAccess.get_sha256(behavior_doc.path) == new_hash:
			var backup: String = behavior_doc.path + ".graph-rollback"
			var f := FileAccess.open(backup, FileAccess.WRITE)
			if f == null:
				return _failure(error_message + " · Rollback failed / 无法还原 " + behavior_doc.path)
			f.store_buffer(old_bytes)
			f.close()
			if DirAccess.rename_absolute(backup, behavior_doc.path) != OK:
				return _failure(error_message + " · Rollback file / 原文件暂存于 " + backup)
			behavior_doc._fingerprint = old_hash
			ResourceLoader.load(behavior_doc.path, "", ResourceLoader.CACHE_MODE_REPLACE)
		return false
	behavior_doc.set_meta("timeline_saved", behavior_doc.get_meta("timeline_version", 0))
	mark_saved()
	return true

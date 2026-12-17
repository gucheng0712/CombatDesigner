@tool
extends RefCounted
## One isolated edit session. Snapshots own embedded data; external references keep their paths.

signal changed
const Behavior = preload("res://addons/combat_designer/behavior_def.gd")
const Track = preload("res://addons/combat_designer/behavior_track.gd")
const Rule = preload("res://addons/combat_designer/behavior_transition.gd")
const Region = preload("res://addons/combat_designer/spatial/attack_region.gd")
const Hurt = preload("res://addons/combat_designer/spatial/hurt_region.gd")
const Library = preload("res://addons/combat_designer/behavior_library.gd")

var draft: Resource
var path: String = ""
var error_message: String = ""
var _fingerprint: String = ""
var _source_error: String = ""
var _source_bytes := PackedByteArray()
var _source_contents: Variant
var validate_legacy_rules := true


func new_behavior(id: StringName) -> void:
	var behavior := Behavior.new()
	behavior.behavior_id = id
	behavior.frame_count = 40
	behavior.end_behavior = &"idle"
	draft = behavior
	_source_bytes.clear()
	_source_contents = null
	path = ""
	_fingerprint = ""
	error_message = ""
	_source_error = ""
	changed.emit()


func open_file(file_path: String) -> bool:
	path = file_path
	draft = null
	_source_bytes.clear()
	_source_contents = null
	_fingerprint = ""
	_source_error = ""
	error_message = ""
	if not FileAccess.file_exists(path):
		_source_error = "找不到资源 %s" % path
	else:
		_source_error = _missing_dependency(path, {})
	if _source_error.is_empty():
		var resource := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if resource != null and "schema_version" in resource and resource.get("schema_version") != 1:
			_source_error = "不支持的格式版本 %d" % resource.get("schema_version")
		elif not _accepts(resource):
			_source_error = "资源缺失或类型不受支持"
		else:
			draft = resource.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL)
			_fingerprint = FileAccess.get_sha256(path)
			_source_bytes = FileAccess.get_file_as_bytes(path)
			_source_contents = _contents(draft, true)
	error_message = _source_error
	changed.emit()
	return _source_error.is_empty()


static func _missing_dependency(file_path: String, visited: Dictionary) -> String:
	if visited.has(file_path):
		return ""
	visited[file_path] = true
	for entry: String in ResourceLoader.get_dependencies(file_path):
		var pieces := entry.split("::")
		var dependency := pieces[0]
		if dependency.begins_with("uid://"):
			var uid := ResourceUID.text_to_id(dependency)
			if ResourceUID.has_id(uid) and FileAccess.file_exists(ResourceUID.get_id_path(uid)):
				dependency = ResourceUID.get_id_path(uid)
			elif pieces.size() >= 3:
				dependency = pieces[2]
		if not FileAccess.file_exists(dependency):
			return "%s 缺少依赖 %s" % [file_path, dependency]
		var problem := _missing_dependency(dependency, visited)
		if not problem.is_empty():
			return problem
	return ""


func snapshot() -> Resource:
	return draft.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) if draft != null else null


func _accepts(value: Resource) -> bool:
	return value is Behavior or value is Hurt


func _issues(value: Resource) -> Array[Dictionary]:
	return Library.diagnostics(value, validate_legacy_rules)


func apply_snapshot(value: Resource) -> void:
	if value == null:
		return
	draft = value.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL)
	# Keep drag, numeric edits and undo in the same snapshot. Never mutate external tracks.
	if draft is Behavior:
		var behavior := draft as Behavior
		for item: Resource in behavior.tracks:
			var window := item as Track
			if not window or window.kind != &"window" or window.follow_attack.is_empty() or not window.is_built_in():
				continue
			var segment := behavior.attack_for(window.follow_attack)
			if segment:
				window.start_frame = segment.start_frame
				window.end_frame = segment.end_frame + 1
	error_message = ""
	changed.emit()


func fork_behavior(new_id: StringName) -> Resource:
	var source := draft as Behavior
	if source == null or new_id.is_empty() or new_id == source.behavior_id:
		error_message = "独立行为需要新的非空标识"
		return null
	var copy := snapshot() as Behavior
	var owned_ids: Dictionary = {}
	copy.behavior_id = new_id
	if copy.pose_profile.is_empty() and copy.animation_clip.is_empty():
		copy.pose_profile = source.behavior_id
	for item: Resource in copy.tracks:
		var track := item as Track
		if track == null or not track.is_built_in():
			continue
		var old_id := track.track_id
		if track.kind in [&"event", &"effect"] and track.signal_id.is_empty():
			track.signal_id = old_id
		track.track_id = StringName("%s_%s" % [new_id, old_id])
		owned_ids[old_id] = track.track_id
		for region_item: Resource in track.regions:
			var region := region_item as Region
			if region != null and region.is_built_in():
				region.region_id = StringName("%s_%s" % [new_id, region.region_id])
	for item: Resource in copy.tracks:
		var track := item as Track
		if track and track.is_built_in() and not track.follow_attack.is_empty():
			track.follow_attack = owned_ids.get(track.follow_attack, track.follow_attack)
	for index: int in copy.transitions.size():
		var rule := copy.transitions[index] as Rule
		if rule == null:
			continue
		if not rule.is_built_in():
			if owned_ids.has(rule.window_id) or owned_ids.has(rule.required_hit) or rule.target == source.behavior_id:
				error_message = "共享规则 %s 引用原行为内嵌条目，复制前请将规则内嵌" % rule.rule_id
				return null
			continue
		rule.rule_id = StringName("%s_%s" % [new_id, rule.rule_id])
		rule.window_id = owned_ids.get(rule.window_id, rule.window_id)
		rule.required_hit = owned_ids.get(rule.required_hit, rule.required_hit)
		if rule.target == source.behavior_id:
			rule.target = new_id
	if copy.end_behavior == source.behavior_id:
		copy.end_behavior = new_id
	if copy.landing_behavior == source.behavior_id:
		copy.landing_behavior = new_id
	return copy


func diagnostics() -> Array[Dictionary]:
	var issues: Array[Dictionary] = []
	if not _source_error.is_empty():
		issues.append({"severity":"error","field":"resource","message":_source_error,"track_id":&"","rule_id":&""})
	else:
		issues = _issues(draft)
	for issue: Dictionary in issues:
		issue.resource = path
		issue.behavior_id = (draft as Behavior).behavior_id if draft is Behavior else &""
	return issues


func saved_test_error() -> String:
	for issue: Dictionary in diagnostics():
		if issue.severity == "error":
			return "%s · %s" % [issue.field, issue.message]
	if path.is_empty() or _fingerprint.is_empty() or not FileAccess.file_exists(path):
		return "请先将当前资源保存到磁盘"
	if FileAccess.get_sha256(path) != _fingerprint:
		return "磁盘修订已更改，请重新打开后试招"
	return _missing_dependency(path, {})


## Godot may assign new textual subresource labels while serializing equivalent data.
## Restoring a draft to its opening values also restores its original bytes and comments.
static func _contents(value: Variant, root: bool = false) -> Variant:
	if value is Resource:
		var resource := value as Resource
		if not root and not resource.is_built_in():
			return ["external", resource.resource_path]
		var fields: Dictionary = {"type":resource.get_class()}
		for field: Dictionary in resource.get_property_list():
			if (int(field.usage) & PROPERTY_USAGE_STORAGE) and field.name != &"resource_scene_unique_id":
				fields[field.name] = _contents(resource.get(field.name))
		return fields
	if value is Array:
		var items: Array = []
		for item: Variant in value:
			items.append(_contents(item))
		return items
	if value is Dictionary:
		var items: Dictionary = {}
		for key: Variant in value:
			items[key] = _contents(value[key])
		return items
	return value


func save_file(destination: String = "") -> bool:
	var target := path if destination.is_empty() else destination
	error_message = ""
	for issue: Dictionary in diagnostics():
		if issue.severity == "error":
			error_message = "%s · %s" % [issue.field, issue.message]
			return false
	if target.is_empty() or target.get_extension().to_lower() != "tres":
		return _failure("请选择 .tres 资源路径")
	var exists := FileAccess.file_exists(target)
	if exists and (target != path or _fingerprint.is_empty() or FileAccess.get_sha256(target) != _fingerprint):
		return _failure("目标已存在或磁盘修订已更改，重新打开后再保存")
	if target == path and not exists and not _fingerprint.is_empty():
		return _failure("原文件已移走，另存到新位置或重新打开")
	var contents: Variant = _contents(draft, true)
	var restore_source: bool = exists and target == path and contents == _source_contents
	if restore_source and FileAccess.get_file_as_bytes(target) == _source_bytes:
		return true
	var stamp := "%s-%s" % [OS.get_process_id(), Time.get_ticks_usec()]
	var staging := target.get_base_dir().path_join(".cd-%s.tres" % stamp)
	var backup := target + ".%s.bak" % stamp
	if restore_source:
		var raw := FileAccess.open(staging, FileAccess.WRITE)
		if raw == null:
			return _failure("无法暂存原始修订")
		raw.store_buffer(_source_bytes)
		raw.close()
	elif ResourceSaver.save(snapshot(), staging) != OK:
		return _failure("无法写入临时资源")
	var old_uid := ResourceLoader.get_resource_uid(target) if exists else ResourceUID.INVALID_ID
	if not restore_source and old_uid != ResourceUID.INVALID_ID and ResourceSaver.set_uid(staging, old_uid) != OK:
		DirAccess.remove_absolute(staging)
		return _failure("无法保留资源标识")
	var missing := _missing_dependency(staging, {})
	if not missing.is_empty():
		DirAccess.remove_absolute(staging)
		return _failure(missing)
	var staged := ResourceLoader.load(staging, "", ResourceLoader.CACHE_MODE_IGNORE)
	for issue: Dictionary in _issues(staged):
		if issue.severity == "error":
			DirAccess.remove_absolute(staging)
			return _failure("临时资源复核失败 · %s" % issue.message)
	if exists and DirAccess.rename_absolute(target, backup) != OK:
		DirAccess.remove_absolute(staging)
		return _failure("无法备份原修订")
	if exists and FileAccess.get_sha256(backup) != _fingerprint:
		DirAccess.remove_absolute(staging)
		if DirAccess.rename_absolute(backup, target) != OK:
			return _failure("磁盘修订已变动，原修订保存在 %s" % backup)
		return _failure("保存期间其他程序已更新资源，重新打开后再保存")
	if DirAccess.rename_absolute(staging, target) != OK:
		DirAccess.remove_absolute(staging)
		if exists and DirAccess.rename_absolute(backup, target) != OK:
			return _failure("写入失败，原修订保存在 %s" % backup)
		return _failure("无法替换目标文件")
	if exists:
		DirAccess.remove_absolute(backup)
	if path != target:
		_source_bytes = FileAccess.get_file_as_bytes(target)
		_source_contents = contents
	path = target
	_fingerprint = FileAccess.get_sha256(path)
	changed.emit()
	return true


func _failure(message: String) -> bool:
	error_message = message
	return false

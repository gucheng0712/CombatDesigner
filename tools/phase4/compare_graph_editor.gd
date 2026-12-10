extends SceneTree
## Compare all persisted graph fields after the editor saves, independently of .tres labels.

func describe(value: Variant) -> Variant:
	if value is Resource:
		var res := value as Resource
		var result: Dictionary = {"class":res.get_class(),"path":res.resource_path if not res.is_built_in() else ""}
		# Root graph files occupy different paths in the acceptance archive.
		if res.has_method("node_for"):
			result.erase("path")
		var script := res.get_script() as Script
		if script != null:
			result.type = script.resource_path
		for field: Dictionary in res.get_property_list():
			var key := str(field.name)
			if int(field.usage) & PROPERTY_USAGE_STORAGE and key not in ["script","resource_scene_unique_id"]:
				result[key] = describe(res.get(key))
		return result
	if value is Array:
		var rows: Array = []
		for item: Variant in value:
			rows.append(describe(item))
		return rows
	if value is Dictionary:
		var fields: Dictionary = {}
		for key: Variant in value:
			fields[key] = describe(value[key])
		return fields
	return value


func differences(a: Variant, b: Variant, path: String, result: Array) -> void:
	if a is Dictionary and b is Dictionary:
		for key: Variant in a.merged(b):
			differences(a.get(key), b.get(key), path + "." + str(key), result)
	elif a is Array and b is Array and a.size() == b.size():
		for i: int in a.size():
			var label := str(i)
			if a[i] is Dictionary:
				for key: String in ["node_id","rule_id","track_id","region_id"]:
					if a[i].has(key):
						label = str(a[i][key])
						break
			differences(a[i], b[i], path + "[" + label + "]", result)
	elif a != b:
		result.append({"field":path, "before":str(a), "after":str(b)})


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		quit(1)
		return
	var snapshots: Dictionary = {}
	var hashes: Dictionary = {}
	var revisions: Dictionary = {}
	for name: String in ["before","edited","restored"]:
		var path := args[0].path_join(name + ".tres")
		var graph := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if graph == null:
			quit(1)
			return
		snapshots[name] = describe(graph)
		hashes[name] = FileAccess.get_sha256(path)
		revisions[name] = graph.revision()
	var edited: Array = []
	var restored: Array = []
	differences(snapshots.before,snapshots.edited,"graph",edited)
	differences(snapshots.before,snapshots.restored,"graph",restored)
	var expected := [{"field":"graph.nodes[light_attack].rules[follow].required_hit","before":"","after":"strike_a"}]
	var ok: bool = edited == expected and restored.is_empty() and hashes.before == hashes.restored
	var f := FileAccess.open(args[0].path_join("resource-differences.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify({"pass":ok,"sha256":hashes,"revision":revisions,"edited":edited,"restored":restored}, "  "))
	f.close()
	quit(0 if ok else 1)

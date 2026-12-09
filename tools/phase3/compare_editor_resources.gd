extends SceneTree
## Compare Godot's loaded storage fields independently of generated .tres labels.

func structure(value:Variant) -> Variant:
	if value is Resource:
		var script:Script = value.get_script()
		var item:Dictionary = {"type":script.resource_path if script != null else value.get_class()}
		for field:Dictionary in value.get_property_list():
			var key:String = field.name
			if int(field.usage) & PROPERTY_USAGE_STORAGE and key not in ["script","resource_scene_unique_id"]:
				item[key] = structure(value.get(key))
		return item
	if value is Array:
		var items:Array = []
		for entry:Variant in value: items.append(structure(entry))
		return items
	return var_to_str(value)

func diff(a:Variant,b:Variant,field:String,found:Array) -> void:
	if typeof(a) == TYPE_DICTIONARY and typeof(b) == TYPE_DICTIONARY:
		for key:String in a:
			if b.has(key): diff(a[key],b[key],field+"."+key,found)
			else: found.append({"field":field+"."+key,"before":a[key],"after":null})
		for key:String in b:
			if not a.has(key): found.append({"field":field+"."+key,"before":null,"after":b[key]})
	elif a is Array and b is Array and a.size() == b.size():
		for i:int in a.size():
			var path := "%s[%s]" % [field,i]
			if a[i] is Dictionary:
				for key:String in ["track_id","rule_id","region_id"]:
					if a[i].has(key): path = "%s[%s]" % [field,a[i][key]]
			diff(a[i],b[i],path,found)
	elif a != b: found.append({"field":field,"before":a,"after":b})

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1: quit(1); return
	var files:Dictionary = {}
	var raw:Dictionary = {}
	for name:String in ["before","variant","restored"]:
		var path := args[0].path_join(name+".tres")
		var resource := ResourceLoader.load(path,"",ResourceLoader.CACHE_MODE_IGNORE)
		if resource == null: quit(1); return
		files[name] = structure(resource)
		raw[name] = FileAccess.get_sha256(path)
	var changed:Array = []
	var restored:Array = []
	diff(files.before,files.variant,"behavior",changed)
	diff(files.before,files.restored,"behavior",restored)
	var passed:bool = changed.size()==1 and changed[0].field.contains("follow_window") and changed[0].before=="37" and changed[0].after=="41" and restored.is_empty()
	var output := {"passed":passed,"sha256":raw,"variant_differences":changed,"restored_differences":restored}
	var f := FileAccess.open(args[0].path_join("resource-differences.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(output,"  "))
	f.close()
	quit(0 if passed else 1)

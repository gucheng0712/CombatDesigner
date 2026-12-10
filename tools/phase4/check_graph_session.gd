extends SceneTree
## Isolated round-trip with the public file formats. Input resources are never opened for writing.
const GraphDoc = preload("res://addons/combat_designer/editor/graph_document.gd")
const TimelineDoc = preload("res://addons/combat_designer/editor/timeline_document.gd")
const Graph = preload("res://addons/combat_designer/behavior_graph.gd")
const Def = preload("res://addons/combat_designer/behavior_def.gd")
const Extension = preload("res://addons/combat_designer/extension_ref.gd")
var rows: Array[Dictionary] = []


func check(title: String, value: Variant, expected: Variant) -> void:
	rows.append({"check":title, "actual":value, "expected":expected, "pass":value == expected})


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1: quit(1); return
	var folder := "user://graph-file-test-%s-%s" % [OS.get_process_id(),Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(folder)
	var action := folder.path_join("cut.tres")
	var file := folder.path_join("graph.tres")
	var original := "res://samples/phase4/playable_graph.tres"
	var base_hash := FileAccess.get_sha256(original)
	var graph := ResourceLoader.load(original,"", ResourceLoader.CACHE_MODE_IGNORE).duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as Graph
	var node := graph.node_for(&"light_attack")
	var source_file := node.definition.resource_path
	var source_hash := FileAccess.get_sha256(source_file)
	DirAccess.copy_absolute(ProjectSettings.globalize_path(source_file),ProjectSettings.globalize_path(action))
	node.definition = ResourceLoader.load(action,"",ResourceLoader.CACHE_MODE_IGNORE)
	ResourceSaver.save(graph,file)
	var work := GraphDoc.new()
	work.open_file(file)
	var timeline := TimelineDoc.new()
	timeline.open_file(action)
	var changed := timeline.snapshot() as Def
	changed.find_window(&"follow_window").start_frame = 38
	timeline.apply_snapshot(changed)
	var graph_change := work.snapshot() as Graph
	graph_change.node_for(&"light_attack").rules[0].required_hit = &"strike_a"
	work.apply_snapshot(graph_change)
	check("Two linked edits published",work.save_pair(timeline),true)
	var cold := ResourceLoader.load(file,"",ResourceLoader.CACHE_MODE_IGNORE_DEEP) as Graph
	var cold_cut := cold.node_for(&"light_attack")
	check("Cold graph points at the changed file",cold_cut.definition.resource_path,action)
	check("Cold graph condition",str(cold_cut.rules[0].required_hit),"strike_a")
	check("Cold action start",cold_cut.definition.find_window(&"follow_window").start_frame,38)
	check("Cold revision matches publish",cold.revision(), work.saved_revision)
	var raw_hash := FileAccess.get_sha256(file)
	var refs := Extension.new()
	refs.type_id = &"absent_extension"
	var broken := work.snapshot() as Graph
	broken.node_for(&"light_attack").rules[0].extensions.append(refs)
	broken.node_for(&"light_attack").rules[1].extensions.append(refs)
	work.apply_snapshot(broken)
	var errors := broken.validation_errors()
	check("Missing required type diagnosed at both edges",str(errors).contains("light_attack/follow/extension") and str(errors).contains("light_attack/finisher/extension"),true)
	check("Missing type cannot overwrite", work.save_file(),false)
	check("Last valid disk graph survives",FileAccess.get_sha256(file),raw_hash)
	cold.schema_version = 2
	var future := folder.path_join("future.tres")
	ResourceSaver.save(cold,future)
	var future_hash := FileAccess.get_sha256(future)
	check("Unknown schema is rejected",work.open_file(future),false)
	check("Unknown version identified",work.error_message.contains("2"),true)
	check("Unknown version left intact",FileAccess.get_sha256(future),future_hash)
	var defs := graph.nodes.map(func(item: Resource) -> Resource: return item.definition)
	var converted := Graph.from_definitions(defs)
	check("Compatibility import yields one node per action",converted.nodes.size(),defs.size())
	check("Compatibility import did not edit graph",FileAccess.get_sha256(original), base_hash)
	check("Compatibility import did not edit legacy action",FileAccess.get_sha256(source_file),source_hash)
	for f: String in [action,file,future]:
		DirAccess.remove_absolute(f)
	DirAccess.remove_absolute(folder)
	var passed: bool = rows.all(func(row: Dictionary) -> bool: return row["pass"])
	var report := FileAccess.open(args[0],FileAccess.WRITE)
	report.store_string(JSON.stringify({"passed":passed,"checks":rows},"  "))
	report.close()
	quit(0 if passed else 1)

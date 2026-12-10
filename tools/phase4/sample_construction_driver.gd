@tool
extends EditorPlugin
## Acceptance driver installed in a temporary copy. Calls the workbench's editor actions.
const Graph = preload("res://addons/combat_designer/behavior_graph.gd")
var graph: Control
var output := OS.get_environment("CD_SAMPLE_OUTPUT")
var sample := OS.get_environment("CD_SAMPLE_NAME")
var steps: Array[Dictionary] = []
var errors: Array[String] = []

func _enter_tree() -> void:
	if not output.is_empty():
		run.call_deferred()

func pause() -> void:
	await get_tree().create_timer(0.30).timeout

func observe(label: String, actual: Variant, expected: Variant) -> void:
	steps.append({"action":label,"actual":actual,"expected":expected,"passed":actual == expected})
	if actual != expected:
		errors.append(label)
		print("Construction mismatch ", steps.back())

func run() -> void:
	await get_tree().create_timer(1.6).timeout
	while EditorInterface.get_resource_filesystem().is_scanning():
		await pause()
	graph = EditorInterface.get_base_control().find_child("CombatGraphWorkspace", true, false)
	EditorInterface.distraction_free_mode = true
	match sample:
		"charge":
			await build_charge()
		"relay":
			await build_relay()
		"charge_edit":
			await edit_charge()
		"relay_edit":
			await edit_relay()
	await pause()
	var image := get_viewport().get_texture().get_image()
	image.save_png(output.path_join("workbench.png"))
	var file := FileAccess.open(output.path_join("construction.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"editor_pid":OS.get_process_id(),"actions":steps,"errors":errors},"\t"))
	file.close()
	get_tree().quit(0 if errors.is_empty() else 1)

func build_charge() -> void:
	var timeline: Control = graph.timeline
	timeline.get_parent().make_visible()
	timeline.copy_mode = false
	timeline.name_field.text = "charging"
	timeline._create()
	timeline.dialog.hide()
	observe("New action starts empty", timeline.doc.draft.tracks.size(), 0)
	timeline.fields._set_value([], "frame_count", 45)
	timeline.fields._set_value([], "end_behavior", &"ready")
	var intervals := [["early",0,31],["perfect",31,36],["normal",36,45]]
	for index: int in intervals.size():
		var row: Array = intervals[index]
		timeline._seek(row[1])
		timeline._add(&"window")
		timeline.fields._set_value(["tracks",index], "track_id", StringName(row[0]))
		timeline._interval(index,row[1],row[2])
		observe("Author window " + row[0], [str(timeline.doc.draft.tracks[index].track_id),
				timeline.doc.draft.tracks[index].start_frame,timeline.doc.draft.tracks[index].end_frame], row)
	timeline._write("res://constructed.tres")
	observe("Save authored action", timeline.doc.path, "res://constructed.tres")
	timeline._select(1)
	timeline._seek(31)
	await pause()

func pick_option(option: OptionButton, key: String) -> bool:
	for index: int in option.item_count:
		if str(option.get_item_metadata(index)) == key:
			option.select(index)
			return true
	return false

func build_relay() -> void:
	graph.get_parent().make_visible()
	graph.new_graph()
	observe("New graph begins with a single blank node", graph.doc.draft.nodes.size(), 1)
	var nodes := ["standby","scan","transmit","ack","recoil","shutdown","emitter"]
	for index: int in nodes.size():
		var id: String = nodes[index]
		if index > 0:
			graph.add_node()
		var placeholder: StringName = graph.doc.draft.nodes[-1].node_id
		graph.select(placeholder,&"")
		graph.inspector.fields.node_id.text = id
		graph.inspector.fields.display_name.text = id
		graph.apply_fields()
		graph.select(StringName(id), &"")
		graph.dialog_action = "definition"
		graph._chosen("res://actions/" + id + ".tres")
		observe("Reference host action " + id, str(graph.doc.draft.node_for(StringName(id)).definition.behavior_id), id)
	for pair: Array in [["scan","standby"],["transmit","standby"],["ack","standby"],["recoil","standby"],["emitter","emitter"]]:
		graph.select(StringName(pair[0]),&"")
		observe("Choose end of " + pair[0],pick_option(graph.inspector.fields.end_target,pair[1]),true)
		graph.apply_fields()
	for edge: Array in [["standby","scan","scan_link","signal",3.0],["scan","transmit","send_link","confirm",1.0]]:
		graph.select(StringName(edge[0]),&"")
		graph._make_rule(StringName(edge[0]),StringName(edge[1]),false)
		var rule: Resource = graph.doc.draft.node_for(StringName(edge[0])).rules[0]
		graph.select(StringName(edge[0]),rule.rule_id)
		var fields: Dictionary = graph.inspector.fields
		fields.rule_id.text = edge[2]
		fields.intent.text = edge[3]
		fields.priority.value = 10
		fields.extensions.text = JSON.stringify([{"type_id":"target_distance","parameters":{"maximum":edge[4],"target_actor":"beacon"}}])
		graph.apply_fields()
		var actual: Resource = graph.doc.draft.node_for(StringName(edge[0])).rules[0]
		observe("Construct edge " + edge[2], [str(actual.rule_id),str(actual.target),actual.extensions[0].parameters.maximum],
				[edge[2],edge[1],edge[4]])
	graph.save("res://actions/constructed.tres")
	observe("Save constructed graph", graph.doc.path,"res://actions/constructed.tres")
	graph.select(&"scan",&"send_link")
	await pause()

func edit_charge() -> void:
	var timeline: Control = graph.timeline
	timeline.get_parent().make_visible()
	timeline.open_path("res://samples/phase4/charge/charging.tres")
	timeline._interval(1,31,35)
	timeline._interval(2,35,45)
	timeline._write(timeline.doc.path)
	var known: Resource = ResourceLoader.load(timeline.doc.path,"",ResourceLoader.CACHE_MODE_IGNORE)
	observe("Change shared release boundary in timeline", [known.tracks[1].end_frame,known.tracks[2].start_frame],[35,35])
	timeline._select(1)
	timeline._seek(35)
	await pause()

func edit_relay() -> void:
	graph.get_parent().make_visible()
	graph.open_path("res://actions/courier.tres")
	graph.select(&"scan",&"send_link")
	graph.inspector.fields.extensions.text = JSON.stringify([{"type_id":"target_distance","parameters":{"maximum":2.5,"target_actor":"beacon"}}])
	graph.apply_fields()
	graph.open_timeline()
	var timeline: Control = graph.timeline
	observe("Jump from selected edge to its source behavior",timeline.doc.path,"res://actions/scan.tres")
	timeline._interval(0,0,9)
	graph.get_parent().make_visible()
	graph.save()
	var loaded: Graph = ResourceLoader.load(graph.doc.path,"",ResourceLoader.CACHE_MODE_IGNORE_DEEP)
	var node := loaded.node_for(&"scan")
	observe("Persist linked host window",node.definition.find_window(&"reach").end_frame,9)
	observe("Persist per-edge parameter",node.rules[0].extensions[0].parameters.maximum,2.5)
	await pause()

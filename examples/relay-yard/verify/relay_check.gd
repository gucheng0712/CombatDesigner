extends SceneTree

const GraphDoc = preload("res://addons/combat_designer/editor/graph_document.gd")
const Timeline = preload("res://addons/combat_designer/editor/timeline_document.gd")
const Yard = preload("res://relay_yard.gd")
const Graph = preload("res://addons/combat_designer/behavior_graph.gd")
const GRAPH_PATH := "res://actions/relay_graph.tres"
var errors: Array[String] = []
var evidence: Dictionary = {}
var yard: Yard
var output := ""

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, label: String) -> void:
	if not condition:
		errors.append(label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	output = args[0]
	var mode := args[1]
	var doc := GraphDoc.new()
	check(doc.open_file(GRAPH_PATH), "open graph: " + doc.error_message)
	var graph := doc.draft as Graph
	var refs: Array[Dictionary] = []
	for node: Resource in graph.nodes:
		for rule: Resource in node.rules:
			for descriptor: Resource in rule.extensions:
				refs.append({"node":node.node_id, "rule":rule.rule_id, "type":descriptor.type_id, "parameters":descriptor.parameters})
	evidence["references"] = refs
	var registry := GraphDoc.extension_registry()
	evidence["issues"] = graph.validation_errors(registry)
	if mode == "missing":
		var messages := "\n".join(graph.validation_errors(registry))
		var hash_before := FileAccess.get_sha256(GRAPH_PATH)
		check(messages.contains("standby/scan_link/extension") and messages.contains("scan/send_link/extension"), "both missing references")
		var test_error := doc.saved_test_error()
		var save_blocked := not doc.save_pair(null)
		check(not test_error.is_empty() and save_blocked, "missing implementation blocks save and test")
		evidence.merge({"test_error":test_error,"save_error":doc.error_message,"saved":not save_blocked,
				"sha256_before":hash_before,"sha256_after":FileAccess.get_sha256(GRAPH_PATH)})
		check(evidence.sha256_before == evidence.sha256_after and refs.size() == 2, "original graph and parameters preserved")
	elif mode == "edit":
		var timeline := Timeline.new()
		check(timeline.open_file("res://actions/scan.tres"), "open local timeline")
		var changed: Resource = timeline.snapshot()
		changed.find_window(&"reach").end_frame = 9
		timeline.apply_snapshot(changed)
		graph.node_for(&"scan").rules[0].extensions[0].parameters["maximum"] = 2.5
		check(doc.save_pair(timeline), "save host graph and window: " + doc.error_message)
	else:
		check(graph.validation_errors(registry).is_empty(), "registered graph")
		yard = load("res://relay_yard.tscn").instantiate()
		root.add_child(yard)
		yard.set_physics_process(false)
		verify_host(mode == "edited", mode == "baseline")
	evidence["mode"] = mode
	evidence["errors"] = errors
	var file := FileAccess.open(output, FileAccess.WRITE)
	file.store_string(JSON.stringify(evidence, "\t"))
	file.close()
	print("Relay ",mode,": ",errors)
	quit(0 if errors.is_empty() else 1)

func key(code: Key, down: bool = true) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = down
	# Deliver to the same input adapter that consumes OS keyboard events.
	root.push_input(event, true)

func tap(code: Key) -> Dictionary:
	key(code)
	var row := yard.advance()
	key(code, false)
	return row

func state() -> Dictionary:
	return yard.world.snapshot().actors.courier

func start_scan(near: bool = false) -> void:
	yard.reset_yard()
	if near:
		key(KEY_RIGHT)
		for n: int in 18:
			yard.advance()
		key(KEY_RIGHT, false)
	tap(KEY_SPACE)
	check(yard.world.node_for(&"courier") == &"scan", "own signal intent enters scan")

func verify_host(edited: bool, publish_trace: bool) -> void:
	check(yard.world.node_for(&"beacon") == &"emitter", "second actor uses beacon entry mapping")
	var marker: RefCounted = yard.instances.relay_marker
	start_scan()
	var first := state()
	var attempted := tap(KEY_ENTER)
	var trace := yard.world.trace_report()
	var comparisons: Array = trace.records.filter(func(r: Dictionary) -> bool: return r.phase == "condition" and r.reason == "target_distance")
	evidence["distance_queries"] = comparisons
	check(comparisons.size() >= 2 and is_equal_approx(comparisons[0].result.distance, 2.0) and comparisons[0].result.passed, "3 m passes at 2 m")
	var last: Dictionary = comparisons.back()
	check(is_equal_approx(last.result.distance, 2.0) and last.result.passed == edited, "second threshold at fixed distance")
	check(yard.world.node_for(&"courier") == (&"transmit" if edited else &"scan"), "edited threshold changes actual transition")
	var data := load("res://actions/scan.tres") as Resource
	check(data.find_window(&"reach").end_frame == (9 if edited else 10), "cold-open edited local window")
	evidence["saved_window_end"] = data.find_window(&"reach").end_frame
	if not edited:
		check(first.stamina == attempted.actors.courier.stamina and marker.active.size() == 2, "failed query leaves resources and active tokens intact")
		key(KEY_T)
		if publish_trace:
			var file := FileAccess.open(output.get_base_dir().path_join("failed-distance-trace.json"), FileAccess.WRITE)
			file.store_string(FileAccess.get_file_as_string(Yard.TRACE_PATH))
			file.close()
		check(not JSON.parse_string(FileAccess.get_file_as_string(Yard.TRACE_PATH)).records.is_empty(), "host T publishes actual trace")
	start_scan(true)
	tap(KEY_ENTER)
	check(yard.world.node_for(&"courier") == &"transmit", "move and send via keyboard")
	for n: int in 3:
		yard.advance()
	check(yard.world.node_for(&"courier") == &"ack", "event enters ack at frame two")
	var events: Array = yard.world.trace_report().records.filter(func(r: Dictionary) -> bool: return r.phase == "script" and r.reason == "requested")
	check(events.size() == 1, "event proposed exactly once")
	evidence["script_request"] = events
	start_scan(true)
	tap(KEY_ENTER)
	yard.advance()
	yard.advance()
	tap(KEY_H)
	check(yard.world.node_for(&"courier") == &"recoil" and state().health == 82, "forced hit wins over event at same frame")
	var disputed: Array = yard.world.trace_report().records.filter(func(r: Dictionary) -> bool: return r.phase == "script")
	check(disputed.size() >= 2 and disputed.back().reason == "forced_hit", "event was evaluated and lost to forced hit")
	evidence["disputed_event"] = disputed
	for route: String in ["natural","interrupted","reset"]:
		start_scan()
		var live_tokens: Array = marker.active.keys()
		check(live_tokens.size() == 2, route + " two owners")
		var start: int = marker.history.size()-2
		match route:
			"natural":
				for n: int in 8:
					yard.advance()
				check(marker.active.size() == 1, "first cleanup preserves second source")
				yard.advance()
				check(yard.world.node_for(&"courier") == &"standby", "natural end returns to standby")
			"interrupted":
				tap(KEY_H)
				check(yard.world.node_for(&"courier") == &"recoil", "host hurt mapping")
			"reset":
				yard.reset_yard()
		var history: Array = marker.history.slice(start)
		var ends: Array = history.filter(func(r: Dictionary) -> bool: return r.kind == "end" and r.owned)
		check(marker.active.is_empty() and history.size() == 4 and ends.size() == 2 and ends[0].token != ends[1].token, route + " cleans each token once")
		evidence["effect_" + route] = history
	yard.reset_yard()
	for n: int in 6:
		tap(KEY_H)
		for frame: int in 6:
			yard.advance()
	check(yard.world.node_for(&"courier") == &"shutdown", "host death mapping")
	evidence["death"] = state()

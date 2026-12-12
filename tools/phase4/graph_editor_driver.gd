@tool
extends EditorPlugin
## Installed only in the isolated editor acceptance project.
const Def = preload("res://addons/combat_designer/behavior_def.gd")
const Graph = preload("res://addons/combat_designer/behavior_graph.gd")
const Doc = preload("res://addons/combat_designer/editor/graph_document.gd")
const BehaviorDoc = preload("res://addons/combat_designer/editor/timeline_document.gd")
var work: Control
var out := OS.get_environment("CD_GRAPH_EDITOR_OUTPUT")
var mode := OS.get_environment("CD_GRAPH_EDITOR_MODE")
var checks: Array[Dictionary] = []
var frames := 0
var elapsed := 0.0
var capture := false


func _enter_tree() -> void:
	if not out.is_empty():
		run.call_deferred()


func _process(delta: float) -> void:
	if capture:
		elapsed += delta
		if elapsed >= 0.20:
			elapsed = 0.0
			screenshot("frames/%05d.jpg" % frames)
			frames += 1


func screenshot(file: String) -> void:
	var img := get_viewport().get_texture().get_image()
	if file.ends_with(".jpg"):
		img.save_jpg(out.path_join(file),0.80)
	else:
		img.save_png(out.path_join(file))


func step(seconds: float = 0.35) -> void:
	await get_tree().create_timer(seconds).timeout


func check(key: String, actual: Variant, expected: Variant) -> bool:
	var ok: bool = actual == expected
	checks.append({"check":key, "actual":actual, "expected":expected, "pass":ok})
	print("GRAPH_GUI ",key, " ",actual," / ",expected)
	if not ok:
		screenshot("failure.png")
		finish(1)
	return ok


func finish(code := 0) -> void:
	capture = false
	var f := FileAccess.open(out.path_join("observations.json"),FileAccess.WRITE)
	f.store_string(JSON.stringify({"pid":OS.get_process_id(),"mode":mode,"checks":checks,"frames":frames}, "  "))
	f.close()
	if mode == "trace" and code == 0:
		# The native graph and timeline docks still own a focused control.
		# Let the editor close them before the viewport exits.
		_close_trace_editor()
		return
	get_tree().quit(code)


func _close_trace_editor() -> void:
	var close := InputEventKey.new()
	close.keycode = KEY_Q
	close.ctrl_pressed = true
	close.pressed = true
	Input.parse_input_event(close)


func click(control: Control) -> void:
	var parent := control.get_parent()
	while parent != null:
		if parent is ScrollContainer:
			(parent as ScrollContainer).ensure_control_visible(control)
		parent = parent.get_parent()
	await step(0.12)
	var p := control.get_global_rect().get_center()
	for down: bool in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = p
		event.global_position = p
		event.button_index = MOUSE_BUTTON_LEFT
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		event.pressed = down
		get_viewport().push_input(event,true)
	await step()


func choose(picker: OptionButton, id: String) -> bool:
	var index := -1
	for i: int in picker.item_count:
		if str(picker.get_item_metadata(i)) == id:
			index = i
			break
	if not check("Control offers " + id, index >= 0, true): return false
	await click(picker)
	var menu := picker.get_popup()
	if not check("Native menu is open",menu.visible,true): return false
	menu.scroll_to_item(index)
	menu.set_focused_item(index)
	# Native OptionButton resolves the choice from its popup's index_pressed signal.
	menu.index_pressed.emit(index)
	menu.hide()
	await step()
	return true


func control(key: String) -> Control:
	return work.find_child(key,true,false) as Control


func copy_graph(name: String) -> void:
	DirAccess.copy_absolute(ProjectSettings.globalize_path(work.doc.path),out.path_join(name))


func gate() -> String:
	var graph := work.doc.draft as Graph
	for rule: Resource in graph.node_for(&"light_attack").rules:
		if rule.rule_id == &"follow":
			return str(rule.required_hit)
	return "missing"


func run() -> void:
	await step(1.8)
	if DisplayServer.get_name() != "headless":
		get_window().mode = Window.MODE_WINDOWED
		get_window().size = Vector2i(1480,900)
	while EditorInterface.get_resource_filesystem().is_scanning(): await step()
	work = EditorInterface.get_base_control().find_child("CombatGraphWorkspace",true,false)
	if not check("Graph workspace loaded", work != null,true): return
	EditorInterface.distraction_free_mode = true
	work.get_parent().make_visible()
	await step()
	capture = DisplayServer.get_name() != "headless"
	await step()
	var graph_path := str(ProjectSettings.get_setting("combat_designer/authoring/graph",""))
	if not check("Host graph open", work.doc.path, graph_path): return
	if not check("Graph validated", work.doc.diagnostics().size(), 0): return
	if mode == "trace":
		await trace_session()
		return
	if mode == "linked":
		await linked_session()
		return
	if mode in ["author","author_cold"]:
		await author_session(graph_path)
		return
	if not await choose(work.node_picker,"light_attack"): return
	if not await choose(work.edge_picker,"follow"): return
	if not check("Window resolves",str(work.inspector.active.window_id),"follow_window"): return
	if mode in ["reopen","restored"]:
		if not check("Cold gate",gate(),"strike_a" if mode == "reopen" else ""): return
		screenshot("graph.png")
		await click(control("GraphTest"))
		await step(2.5)
		if not check("Saved graph test running", EditorInterface.is_playing_scene(), true): return
		screenshot("trial.png")
		EditorInterface.stop_playing_scene()
		await step()
		finish()
		return
	if not check("Original gate",gate(),""): return
	copy_graph("before.tres")
	screenshot("before.png")
	if not await choose(work.inspector.fields.required_hit,"strike_a"): return
	await click(control("Apply"))
	if not check("Applied normal hit gate",gate(),"strike_a"): return
	await click(control("GraphUndo"))
	if not check("Undo", gate(), ""): return
	await click(control("GraphRedo"))
	if not check("Redo", gate(),"strike_a"): return
	await click(control("GraphSave"))
	if not check("Saved valid edit",work.doc.dirty(),false): return
	copy_graph("edited.tres")
	screenshot("edited.png")
	var r1: String = work.doc.saved_revision
	await click(control("GraphUndo"))
	if not check("Same session restore",gate(),""): return
	await click(control("GraphSave"))
	copy_graph("restored.tres")
	if not check("Restore original bytes",FileAccess.get_sha256(out.path_join("restored.tres")),FileAccess.get_sha256(out.path_join("before.tres"))): return
	if not check("Authored revision changed",r1 != work.doc.saved_revision,true): return
	var rev := FileAccess.open(out.path_join("revisions.json"),FileAccess.WRITE)
	rev.store_string(JSON.stringify({"edited":r1,"restored":work.doc.saved_revision}, "  "))
	rev.close()
	screenshot("restored.png")
	finish()


func linked_session() -> void:
	var graph := work.doc.draft as Graph
	var action: String = graph.node_for(&"light_attack").definition.resource_path
	var action_doc := BehaviorDoc.new()
	action_doc.open_file(action)
	var def := action_doc.snapshot() as Def
	var win := def.find_window(&"follow_window")
	def.tracks.erase(win)
	var candidate: Graph = work.doc.with_behavior(def, action)
	var errors := candidate.validation_errors()
	if not check("Both referencing edges diagnosed",[str(errors).contains("light_attack/follow/window_id"),str(errors).contains("light_attack/finisher/window_id")],[true,true]): return
	def = action_doc.snapshot()
	def.find_window(&"follow_window").start_frame -= 1
	action_doc.apply_snapshot(def)
	var before := FileAccess.get_sha256(action)
	var graph_hash := FileAccess.get_sha256(work.doc.path)
	# Existing destination rejects the second file after the valid timeline write.
	var result := bool(work.doc.save_pair(action_doc,action))
	if not check("Injected second write refused", result, false): return
	if not check("First valid then second target collision",work.doc.error_message.contains("目标已存在"),true): return
	if not check("Timeline original restored", FileAccess.get_sha256(action),before): return
	if not check("Graph original restored", FileAccess.get_sha256(work.doc.path),graph_hash): return
	# ResourceSaver reaches a real file creation error in the absent output directory.
	var io_result := bool(work.doc.save_pair(action_doc,"res://samples/phase4/absent_directory/graph.tres"))
	if not check("Second staged file cannot be created",io_result,false): return
	if not check("Staging I/O error diagnostic",work.doc.error_message.contains("无法写入临时资源"),true): return
	if not check("Action survives second I/O failure",FileAccess.get_sha256(action),before): return
	if not check("Graph survives second I/O failure",FileAccess.get_sha256(work.doc.path),graph_hash): return
	var stale := Doc.new()
	stale.open_file(work.doc.path)
	var f := FileAccess.open(work.doc.path,FileAccess.READ_WRITE)
	f.seek_end()
	f.store_string("\n")
	f.close()
	if not check("Externally modified graph refused",stale.save_file(), false): return
	screenshot("diagnostics.png")
	finish()


func trace_session() -> void:
	work.tabs.current_tab = work.TAB_TRACE
	await step()
	var path := OS.get_environment("CD_GRAPH_TRACE")
	if not check("Actual combat trace loaded",work.trace.open_report(path),true): return
	var rules := OS.get_environment("CD_GRAPH_RULES").split(",",false)
	var reason := OS.get_environment("CD_GRAPH_REASON")
	for rule: String in rules:
		var actor := OS.get_environment("CD_GRAPH_ACTOR")
		var source := OS.get_environment("CD_GRAPH_SOURCE")
		(work.trace.filters.rule as LineEdit).text = rule
		(work.trace.filters.actor as LineEdit).text = actor
		work.trace.refresh()
		var match_index := -1
		for i: int in work.trace.rows.item_count:
			var row: Dictionary = work.trace.rows.get_item_metadata(i)
			if (source.is_empty() or str(row.get("source","")) == source) and str(row).to_lower().contains(reason.to_lower()) and not str(row.get("window","")).is_empty():
				match_index = i
				break
		if not check("Filtered real recorded reason " + rule,match_index >= 0,true): return
		work.trace.rows.select(match_index)
		work.trace.rows.ensure_current_is_visible()
		work.trace._select(match_index)
		var record: Dictionary = work.trace.selected.duplicate(true)
		for field: String in ["world_step","execution","input_sequence"]:
			(work.trace.filters[field] as LineEdit).text = str(int(record[field]))
		work.trace.refresh()
		var recovered := -1
		for i: int in work.trace.rows.item_count:
			if work.trace.rows.get_item_metadata(i) == record:
				recovered = i
				break
		if not check("Integer step / execution / input filters",recovered >= 0,true): return
		work.trace.rows.select(recovered)
		work.trace.rows.ensure_current_is_visible()
		work.trace._select(recovered)
		screenshot(rule + "-trace.png")
		await click(control("TraceRule"))
		if not check("Exact recorded rule",str(work.selected_rule),rule): return
		if not check("Exact recorded source",str(work.selected_node),str(record.source)): return
		screenshot(rule + "-located.png")
		work.tabs.current_tab = work.TAB_TRACE
		await step()
		await click(control("TraceWindow"))
		var timeline: Control = work.timeline
		var b := timeline.doc.draft as Def
		if not check("Exact recorded window",str(b.tracks[timeline.selection].track_id),str(record.window)): return
		screenshot(rule + "-window.png")
		var selected := FileAccess.open(out.path_join(rule + "-record.json"),FileAccess.WRITE)
		selected.store_string(JSON.stringify(record,"  "))
		selected.close()
		work.get_parent().make_visible()
		work.tabs.current_tab = work.TAB_TRACE
		await step()
	finish()


func set_choice(option: OptionButton, id: String) -> void:
	for i: int in option.item_count:
		if str(option.get_item_metadata(i)) == id:
			option.select(i)
			return


func author_session(formal_path: String) -> void:
	var path := "res://samples/phase4/charge/gui_charge.tres"
	if mode == "author_cold":
		work.open_path(path)
		await step()
		var graph := work.doc.draft as Graph
		if not check("Cold saved four nodes",graph.nodes.size(),4): return
		if not check("Cold saved three release edges",graph.node_for(&"charging").rules.size(),3): return
		if not check("Saved layout position",str(work.doc.position_for(&"charging",1)),str(Vector2(395,130))): return
		if not check("Same graph charge windows",graph.validation_errors().size(),0): return
		screenshot("cold.png")
		finish()
		return
	# Use the real new-graph command, reference picker, port connection and property controls.
	work.new_graph()
	work.graph_id_field.text = "gui_charge"
	work.graph_id_field.text_submitted.emit("gui_charge")
	var ids := ["ready","charging","perfect_release","ordinary_release"]
	for i: int in ids.size():
		var id: String = ids[i]
		if i > 0: work.add_node()
		work.dialog_action = "definition"
		work.dialog.file_selected.emit("res://samples/phase4/charge/" + id + ".tres")
		work.inspector.fields.node_id.text = id
		work.inspector.fields.display_name.text = id
		if id != "ready": set_choice(work.inspector.fields.end_target,"ready")
		await click(control("Apply"))
		if not check("Referenced node " + id,str((work.doc.draft as Graph).node_for(id).definition.behavior_id),id): return
	var routes := [
		["ready","charging","begin","ready_window"],
		["charging","ready","early_release","early"],
		["charging","perfect_release","perfect_release","perfect"],
		["charging","ordinary_release","ordinary_release","normal"]]
	for route: Array in routes:
		var graph := work.doc.draft as Graph
		var source: String = route[0]
		work.canvas.connection_request.emit(work.graph_names[StringName(source)], graph.node_for(source).rules.size(), work.graph_names[StringName(route[1])], 0)
		work.inspector.fields.rule_id.text = route[2]
		work.inspector.fields.intent.text = "charge"
		set_choice(work.inspector.fields.window_id,route[3])
		work.inspector.fields.on_release.button_pressed = source == "charging"
		work.inspector.fields.pair_with_entry.button_pressed = source == "charging"
		await click(control("Apply"))
		if not check("Connected rule " + str(route[2]),str(work.inspector.active.target),str(route[1])): return
	var graph := work.doc.draft as Graph
	var charged := graph.node_for(&"charging")
	if not check("Three disjoint release windows",graph.validation_errors().size(),0): return
	if not check("All branches pair release with entry",charged.rules.all(func(r: Resource) -> bool: return r.on_release and r.pair_with_entry),true): return
	work.select(&"charging",&"")
	var view: GraphNode = work.canvas.get_node(NodePath(work.graph_names[&"charging"]))
	view.position_offset = Vector2(395,130)
	view.dragged.emit(Vector2(315,40), view.position_offset)
	work.save(path)
	if not check("New graph saved",work.doc.path,path): return
	if not check("Layout saved separately",FileAccess.file_exists(work.doc.layout_path()),true): return
	copy_graph("gui_charge.tres")
	DirAccess.copy_absolute(ProjectSettings.globalize_path(work.doc.layout_path()),out.path_join("gui_charge.layout.cfg"))
	var original_rev: String = work.doc.saved_revision
	work.duplicate_node()
	work.duplicate_node()
	var only_shared := 0
	for n: Resource in (work.doc.draft as Graph).nodes:
		if n.definition.resource_path == charged.definition.resource_path: only_shared += 1
	if not check("Three nodes reference one behavior", only_shared, 3): return
	work.undo(false)
	work.undo(false)
	if not check("Undo both copies preserves authored revision",(work.doc.draft as Graph).revision(),original_rev): return
	screenshot("charge.png")
	work.open_path(formal_path)
	work.select(&"light_attack", &"follow")
	work.open_timeline()
	await step()
	var timeline: Control = work.timeline
	var idx: int = timeline.selection
	var original := timeline.doc.draft as Def
	var track_id: StringName = original.tracks[idx].track_id
	timeline.fields._set_value(["tracks",idx], "resource_name", "Shared follow window")
	timeline._reorder(1)
	timeline._delete()
	var ids_found: Array = []
	for issue: Dictionary in timeline.issues:
		if issue.has("graph_path") and issue.node_id == "light_attack":
			ids_found.append(str(issue.rule_id))
	if not check("Timeline names both graph edges",ids_found,["follow","finisher"]): return
	for expected: String in ["follow","finisher"]:
		for i: int in timeline.issues.size():
			var issue: Dictionary = timeline.issues[i]
			if issue.get("graph_path","") == formal_path and issue.rule_id == expected:
				timeline._locate(i)
				await step()
				if not check("Diagnostic opens graph rule " + expected,str(work.selected_rule),expected): return
				break
	var history: EditorUndoRedoManager = timeline.history
	var stack := history.get_history_undo_redo(history.get_object_history_id(timeline.doc))
	stack.undo()
	stack.undo()
	stack.undo()
	var fixed := timeline.doc.draft as Def
	if not check("Undo delete / reorder / display name retains stable window",str(fixed.tracks[idx].track_id),str(track_id)): return
	if not check("All graph diagnostics repaired",timeline.issues.filter(func(row: Dictionary) -> bool: return row.has("graph_path")).size(),0): return
	# The timeline's independent copy rewrites owned tracks and keeps external resources shared.
	var independent := timeline.doc.fork_behavior(&"graph_independent_cut") as Def
	var isolated := independent.find_window(&"graph_independent_cut_follow_window")
	isolated.start_frame -= 3
	if not check("Fork window is independent",fixed.find_window(&"follow_window").start_frame,37): return
	if not check("Copy has its own window",isolated.start_frame,34): return
	screenshot("repair.png")
	finish()

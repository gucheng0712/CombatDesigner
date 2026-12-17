@tool
extends EditorPlugin
## Installed only by check_editor.py in a private copy. Drive the actual plugin
## and its saved-scene request. Never run edits in the working checkout.
const RAM := "res://samples/freestyle/actions/ram.tres"
const IRIS := "res://samples/freestyle/iris.tres"
const ELITE := "res://samples/freestyle/elite.tres"
var destination := ""
var failures := 0
var checks := 0
var plugin: EditorPlugin
var cursor: Polygon2D
var clip := ""
var index := 0
var trial_label := ""


# Only the private editor copy has this pointer. Capture the real rendered
# lane preview between mouse events, including both edges of a moved track.
func _begin_clip(label: String) -> void:
	clip = label
	index = 0
	if cursor or OS.get_environment("P9_MOVIE") != "1":return
	var overlay := CanvasLayer.new()
	overlay.layer = 120
	add_child(overlay)
	cursor = Polygon2D.new()
	cursor.polygon = PackedVector2Array([Vector2.ZERO,Vector2(9,49),Vector2(19,32),Vector2(40,29)])
	overlay.add_child(cursor)
	var outline := Line2D.new()
	outline.points = cursor.polygon
	outline.closed = true
	outline.width = 3
	outline.default_color = Color("11202b")
	cursor.add_child(outline)


func _point(control: Control, local: Vector2, down := false) -> void:
	if not cursor:return
	cursor.position = control.get_global_transform_with_canvas() * local
	cursor.color = Color("ffbd58") if down else Color("87ffee")
	await _wait(3)
	_capture()


func _capture() -> void:
	var image := get_tree().root.get_texture().get_image()
	var path := destination.path_join("%s-%03d.jpg" % [clip,index])
	if image.save_jpg(path,.96) != OK:check(false, "record " + path)
	index += 1


func _press(control: BaseButton) -> void:
	var center := control.size*.5
	await _point(control,center)
	await _point(control,center,true)
	control.pressed.emit()
	await _wait()
	if cursor:
		cursor.color = Color("87ffee")
		await _wait(2)
		_capture()


func _run_scene(scene: String, args: PackedStringArray) -> PackedStringArray:
	if trial_label.is_empty() or not scene.ends_with("test_trial.tscn"):return args
	args.append_array(["--fixed-fps","60"])
	if OS.get_environment("P9_MOVIE") == "1":
		args.append_array(["--resolution","1280x720","--write-movie",destination.path_join(trial_label + ".avi")])
	else:
		args.append("--headless")
	args.append_array(["--",trial_label])
	return args


func _drag(timeline, first: int) -> void:
	var lanes = timeline.lanes
	var start: int = timeline.doc.draft.attack_for(&"ram_strike").start_frame
	var at := Vector2(lanes.boundary_x(start+3),lanes.HEADER + lanes.ROW*.5)
	var end := Vector2(lanes.boundary_x(first+3),at.y)
	var mouse := InputEventMouseButton.new()
	mouse.position = at
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	await _point(lanes,at)
	lanes._gui_input(mouse)
	check(lanes.drag_mode == "body", "drag whole attack")
	await _point(lanes,at,true)
	for i in range(1,13):
		var motion := InputEventMouseMotion.new()
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		motion.position = at.lerp(end,i/12.)
		lanes._gui_input(motion)
		await _point(lanes,motion.position,true)
	mouse.position = end
	mouse.pressed = false
	lanes._gui_input(mouse)
	await _point(lanes,end)
	check(timeline.doc.draft.attack_for(&"ram_strike").start_frame == first, "mouse release commits")



func _enter_tree() -> void:
	if OS.get_environment("P9_SCRATCH") == ProjectSettings.globalize_path("res://").trim_suffix("/") and FileAccess.file_exists("res://.phase9-scratch"):
		destination = OS.get_environment("P9_EVIDENCE")
		call_deferred("_run")


func _find_plugin(node: Node) -> void:
	if node.get_script() and node.get_script().resource_path == "res://addons/combat_designer/editor/timeline_plugin.gd":
		plugin = node as EditorPlugin
		return
	for child in node.get_children(true):
		if plugin:return
		_find_plugin(child)


func _wait(frames := 6) -> void:
	for i in frames:await get_tree().process_frame


func _shot(file: String) -> void:
	await _wait(10)
	if DisplayServer.get_name() != "headless":
		var image := get_tree().root.get_texture().get_image()
		image.save_png(destination.path_join(file + ".png"))
		await _wait(2)


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func _run() -> void:
	await _wait(50)
	_find_plugin(get_tree().root)
	check(plugin != null, "timeline plugin loaded")
	if not plugin:
		get_tree().quit(1)
		return
	# Keep the attack bars and the full trace visible after the child exits.
	EditorInterface.get_editor_settings().set_setting("run/bottom_panel/action_on_play",0)
	var timeline = plugin.workspace
	var graphs = plugin.graph_workspace
	graphs.open_path(ELITE)
	graphs.select(&"ram", &"")
	plugin._open_timeline(RAM, &"ram_strike")
	await _wait()
	var original: Dictionary = {}
	var extras := {"sweep":[34,37],"leap":[52,53],"flurry":[50,53]}
	for label: String in ["original","delayed","later","restored","sweep","leap","flurry"]:
		var ram := not extras.has(label)
		var action := "ram" if ram else label
		var path := RAM if ram else "res://samples/freestyle/actions/" + label + ".tres"
		var attack := "flurry_right" if action == "flurry" else action + "_strike"
		var response := &"reversal_2" if action == "flurry" else &"reversal"
		var lane := 2 if action == "flurry" else 0
		var first := 30 if label in ["delayed", "later"] else 24
		if not ram:
			first = extras[label][0]
			graphs.select(action,&"")
			plugin._open_timeline(path,attack)
			await _wait()
		print("P9 start ",label)
		_begin_clip(label + "-edit")
		if ram and label in ["delayed","restored"]:
			await _drag(timeline,first)
			if label == "delayed":
				var history: EditorUndoRedoManager = timeline.history
				var undo := history.get_history_undo_redo(history.get_object_history_id(timeline.doc))
				undo.undo()
				check(timeline.doc.draft.find_window(&"reversal").start_frame == 24,"undo restores response")
				undo.redo()
			print("P9 save ",label)
			await _press(timeline.save_button)
			print("P9 saved ",timeline.status.text)
			await _wait()
			await _press(timeline.reload_button)
			await _wait()
		if cursor:
			var begin := first-12 if ram else 0
			var end := first if ram else first+10
			for tick in range(begin,end+1,1 if ram else 2):
				timeline._seek(tick)
				await _point(timeline.lanes,Vector2(timeline.lanes.boundary_x(tick),timeline.lanes.HEADER*.5))
		timeline._seek(first)
		if cursor:cursor.visible = false
		var def: CDBehaviorDef = timeline.doc.draft
		check(def.attack_for(attack).start_frame == first, label + " attack persisted")
		check(def.find_window(response).end_frame == def.attack_for(attack).end_frame + 1, label + " window persisted")
		check(timeline.preview.model._elite.visible and timeline.preview.model._elite.strike.start_frame == first, label + " golem preview")
		await _shot(label + "-timeline")
		if label == "delayed":
			graphs._locate_record(original, true)
			check(graphs.status.text.contains(original.revision),"stale report rejected")
			graphs.status.text = ""
		var request: Dictionary = timeline.trial_request()
		check(request.character_path == ELITE and request.resource_path == path, "request paths")
		trial_label = label
		if cursor:cursor.visible = true
		await _press(timeline.test_button)
		if cursor:cursor.visible = false
		var timeout := Time.get_ticks_msec() + 22000
		var done: String = "user://p9-" + label + ".done"
		while (not FileAccess.file_exists(done) or EditorInterface.is_playing_scene()) and Time.get_ticks_msec() < timeout:
			await get_tree().process_frame
		check(FileAccess.file_exists(done) and not EditorInterface.is_playing_scene(), label + " saved scene")
		if not FileAccess.file_exists(done):break
		var trace = graphs.trace
		trace.filters["phase"].text = "exchange"
		check(trace.open_report("user://combat_designer_graph_trace.json"), "read F8 report")
		var event: Dictionary = {}
		for i in trace.rows.item_count:
			var row: Dictionary = trace.rows.get_item_metadata(i)
			if row.phase == "exchange" and row.segment == attack:
				event = row
				trace.rows.select(i)
				trace._select(i)
				break
		check(not event.is_empty(), label + " exchange captured")
		if event.is_empty():break
		if label == "original":original = event
		var contact: int = first + 1 if ram else extras[label][1]
		check(event.reason == ("block" if label == "delayed" else "parry") and event.world_step == contact, label + " timing")
		check((original.revision == event.revision) == (first == 24 or not ram),label + " revision")
		plugin.graph_dock.make_visible()
		graphs.tabs.current_tab = graphs.TAB_TRACE
		graphs._frame_group()
		await _shot(label + "-trace")
		_begin_clip(label + "-locate")
		if cursor:cursor.visible = true
		var locate := trace.find_child("TraceSegment",true,false) as BaseButton
		check(locate != null, "locate control")
		if not locate:break
		await _press(locate)
		check(timeline.tick == first and timeline.selection == lane, label+" locate via button")
		await _shot(label + "-located")
		# Repeat from a different graph to exercise the cross-graph path.
		graphs.open_path(IRIS)
		await _wait()
		trace.selected = event
		trace._locate_segment()
		check(graphs.config.resource_path == ELITE and graphs.selected_node == action
				and timeline.doc.path == path and timeline.tick == first and timeline.selection == lane, label+" cross-graph locate")
		print("P9_RESULT ",label, " ",event.reason, " ",event.revision.left(12), " frame=",timeline.tick)
		var report: Dictionary = trace.report
		report.erase("project_path")
		var out := FileAccess.open(destination.path_join(label + ".json"), FileAccess.WRITE)
		out.store_string(JSON.stringify(report))
		out.close()
		await _wait()
	plugin._open_timeline("res://samples/freestyle/actions/cut1.tres", &"cut1_09")
	check(timeline.trial_request().character_path == IRIS and timeline.preview.model._actor.visible, "return to Iris")
	EditorInterface.set_main_screen_editor("3D")
	await _wait(15)
	get_tree().root.gui_release_focus()
	await _wait(5)
	print("P9_EDITOR checks=", checks, " failures=", failures)
	get_tree().quit(0 if failures == 0 else 1)

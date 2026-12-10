@tool
extends EditorPlugin
## Isolated acceptance project only. Input traverses the live control tree.
const PATH := "res://samples/phase2/actions/playable/light_attack.tres"
const HURT := "res://samples/phase2/actions/rival_torso.tres"
var work: Variant
var output := OS.get_environment("CD_TIMELINE_OUT")
var mode := OS.get_environment("CD_TIMELINE_MODE")
var checks: Array[Dictionary] = []
var video_index := 0
var elapsed := 0.0
var capturing := false
var failed := false

func _enter_tree() -> void:
	if not output.is_empty() and (DisplayServer.get_name() != "headless" or mode in ["forms","files","cancel"]):
		_run.call_deferred()

func _process(delta:float) -> void:
	if not capturing: return
	elapsed += delta
	if elapsed >= 0.20:
		elapsed = 0
		_shot("frames/%05d.jpg" % video_index)
		video_index += 1

func _shot(file:String) -> void:
	if DisplayServer.get_name() == "headless": return
	var img := get_viewport().get_texture().get_image()
	if img != null and not img.is_empty():
		if file.ends_with(".jpg"): img.save_jpg(output.path_join(file),0.80)
		else: img.save_png(output.path_join(file))

func _step(wait:float=0.48) -> void:
	await get_tree().create_timer(wait).timeout

func _check(title:String, value:Variant, expected:Variant) -> void:
	var passed:bool = value == expected
	if value is float and expected is float: passed = is_equal_approx(value,expected)
	checks.append({"check":title,"actual":value,"expected":expected,"pass":passed})
	print("TIMELINE_GUI ",title," = ",value," / ",expected)
	if not passed:
		failed = true
		_shot("failed.png")
		if mode != "cancel": _finish(1)

func _finish(code:int=0) -> void:
	capturing = false
	var f := FileAccess.open(output.path_join("observations.json"),FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"pid":OS.get_process_id(),"mode":mode,"checks":checks,"video_frames":video_index}, "  "))
	print("TIMELINE_GUI_EXIT ",code)
	if code != 0 or mode in ["forms","files","cancel"]:
		get_tree().quit(code)
		return
	# Let EditorNode unload its plugins while their controls are still in the tree.
	var quit_event := InputEventKey.new()
	quit_event.keycode = KEY_Q
	quit_event.ctrl_pressed = true
	quit_event.pressed = true
	Input.parse_input_event(quit_event)

func _mouse(point:Vector2, down:bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	event.pressed = down
	get_viewport().push_input(event,true)

func _move(point:Vector2,delta:Vector2,down:bool) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	event.relative = delta
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	get_viewport().push_input(event,true)

func _click(control:Control) -> void:
	var pos := control.get_global_rect().get_center()
	if mode == "forms": print("FORM_CLICK ",control.name," ",pos," viewport=",get_viewport().get_visible_rect().size)
	_move(pos,Vector2.ZERO,false)
	_mouse(pos,true)
	_mouse(pos,false)
	await _step()

func _button(key:String) -> Button:
	for node:Node in work.find_children("*","Button",true,false):
		if node is Button and node.is_visible_in_tree() and (node.name == key or node.text == key): return node
	return null

func _add_track(kind_id:int) -> void:
	var btn:Button = work.add_track_menu
	await _click(btn)
	var popup:PopupMenu = work._add_track_popup
	popup.id_pressed.emit(kind_id)
	popup.hide()
	await _step()

func _is_saved(text:String) -> bool:
	return text.begins_with("Saved") or text.begins_with("已保存")

func _is_blocked(text:String) -> bool:
	return text.contains("Fix") or text.contains("修复")

func _drag(first:int,last:int,row:int,trim:bool=true) -> void:
	var lanes:Control = work.lanes
	var y:float = lanes.HEADER + (row+0.5)*lanes.ROW if trim else 12.0
	var start:Vector2 = lanes.get_global_rect().position + Vector2(lanes.boundary_x(first),y)
	var finish:Vector2 = lanes.get_global_rect().position + Vector2(lanes.boundary_x(last),y)
	_move(start,Vector2.ZERO,false)
	_mouse(start,true)
	var prev := start
	for i:int in range(1,5):
		var pos := start.lerp(finish,float(i)/4)
		_move(pos,pos-prev,true)
		prev = pos
		await _step(0.13)
	_mouse(finish,false)
	await _step()

func _row() -> int:
	for i:int in work.doc.draft.tracks.size():
		if work.doc.draft.tracks[i].track_id == &"follow_window": return i
	return -1

func _start() -> int:
	return work.doc.draft.tracks[_row()].start_frame if _row() >= 0 else -1

func _save_copy(name:String) -> void:
	DirAccess.copy_absolute(ProjectSettings.globalize_path(PATH),output.path_join(name+".tres"))

func _history_state(history:UndoRedo) -> Dictionary:
	return {"entries":history.get_history_count(), "current":history.get_current_action(),
		"version":history.get_version(), "undo":history.has_undo(), "redo":history.has_redo()}

func _hold_left_edge() -> Vector2:
	var lanes:Control = work.lanes
	var y:float = lanes.HEADER + (_row()+0.5)*lanes.ROW
	var pos:Vector2 = lanes.global_position + Vector2(lanes.boundary_x(37),y)
	var end:Vector2 = lanes.global_position + Vector2(lanes.boundary_x(41),y)
	_move(pos,Vector2.ZERO,false)
	_mouse(pos,true)
	_move(end,end-pos,true)
	await _step()
	return end

func _cancel_drags() -> void:
	var other := "res://samples/phase2/actions/dodge.tres"
	var first_hash := FileAccess.get_sha256(PATH)
	var other_hash := FileAccess.get_sha256(other)
	var original:Resource = load(other)
	var other_bounds:Array = [original.tracks[0].start_frame, original.tracks[0].end_frame]
	await _drag(37,38,_row())
	await _click(_button("UndoButton"))
	var history:UndoRedo = work.history.get_history_undo_redo(work.history.get_object_history_id(work.doc))
	var before := _history_state(history)
	var stamp_before:int = work.stamp
	_check("pre-existing redo available",before.redo,true)
	for action:String in ["Escape","focus loss","switch resource"]:
		var end:Vector2 = await _hold_left_edge()
		_check(action + ": left handle held",str(work.lanes.drag_mode),"left")
		_check(action + ": provisional left edge",int(work.lanes.drag_start),41)
		_check(action + ": uncommitted draft start",_start(),37)
		if action == "Escape":
			for pressed:bool in [true,false]:
				var key := InputEventKey.new()
				key.keycode = KEY_ESCAPE
				key.pressed = pressed
				get_viewport().push_input(key,true)
		elif action == "focus loss":
			work.cursor.get_line_edit().grab_focus()
			_check("focus passed to frame input",work.cursor.get_line_edit().has_focus(),true)
		else:
			await _open(other)
			_check("different action selected before release",work.doc.path,other)
		_check(action + ": provisional drag cleared before release",str(work.lanes.drag_mode),"")
		_mouse(end,false)
		await _step()
		if action == "switch resource":
			_check("new action interval protected",[work.doc.draft.tracks[0].start_frame,work.doc.draft.tracks[0].end_frame],other_bounds)
			await _open(PATH)
		_check(action + ": source interval after release",[_start(),work.doc.draft.tracks[_row()].end_frame],[37,54])
		_check(action + ": native history preserved",_history_state(history),before)
		_check(action + ": no new document transaction",work.stamp,stamp_before)
	_check("original file unchanged",FileAccess.get_sha256(PATH),first_hash)
	_check("other file unchanged",FileAccess.get_sha256(other),other_hash)
	await _click(_button("RedoButton"))
	_check("the previous redo still performs its original edit",_start(),38)
	_finish(1 if failed else 0)

func _open(path:String) -> void:
	EditorInterface.edit_resource(load(path))
	await _step()
	work.get_parent().make_visible()
	await _step()

func _tab(i:int) -> void:
	var tabs:TabBar = work.fields.tabs
	var pos:Vector2 = tabs.global_position + tabs.get_tab_rect(i).get_center()
	_mouse(pos,true)
	_mouse(pos,false)
	await _step()

func _number(control:SpinBox, text:String) -> void:
	var edit := control.get_line_edit()
	work.fields.scroll.ensure_control_visible(edit)
	edit.grab_focus()
	edit.select_all()
	for ch:String in text:
		var key := InputEventKey.new()
		key.pressed = true
		key.unicode = ch.unicode_at(0)
		get_viewport().push_input(key,true)
	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.pressed = true
	get_viewport().push_input(enter,true)
	await _step()

func _axis(key:String, axis:int) -> SpinBox:
	var vec:Node = work.fields.form.find_child("Vec_" + key, true, false)
	if vec != null and axis < vec.get_child_count():
		return vec.get_child(axis) as SpinBox
	for n:Node in work.fields.form.get_children():
		if n is Label and n.text.begins_with(key):
			return work.fields.form.get_child(n.get_index()+1).get_child(axis) as SpinBox
	return null

func _forms() -> void:
	await _drag(0,18,0,false)
	await _tab(1)
	await _number(_axis("offset",1),"3.96")
	_check("edit attack sphere Y through inspector",snappedf(work.doc.draft.tracks[0].regions[0].offset.y,0.01),3.96)
	await _click(work.save_button)
	_check("numeric edit saved",_is_saved(work.status.text),true)
	_save_copy("high-attack")
	await _click(_button("UndoButton"))
	await _click(work.save_button)
	_check("undo attack sphere Y",snappedf(work.doc.draft.tracks[0].regions[0].offset.y,0.01),0.96)
	var count:int = work.doc.draft.tracks[0].regions.size()
	work.fields.scroll.ensure_control_visible(_button("AddRegionButton"))
	await _click(_button("AddRegionButton"))
	_check("create second owned sphere",work.doc.draft.tracks[0].regions.size(),count+1)
	await _click(_button("DeleteRegionButton"))
	_check("remove selected sphere",work.doc.draft.tracks[0].regions.size(),count)
	await _open(HURT)
	await _number(_axis("offset",1),"3.9")
	_check("edit target-owned torso Y",snappedf(work.doc.draft.offset.y,0.1),3.9)
	await _click(work.save_button)
	DirAccess.copy_absolute(ProjectSettings.globalize_path(HURT),output.path_join("high-target.tres"))
	await _click(_button("UndoButton"))
	await _click(work.save_button)
	_check("undo target torso Y",snappedf(work.doc.draft.offset.y,0.1),0.9)
	var dodge := "res://samples/phase2/actions/dodge.tres"
	await _open(dodge)
	await _tab(2)
	work.fields.scroll.ensure_control_visible(_button("AddCurvePointButton"))
	await _click(_button("AddCurvePointButton"))
	_check("create midpoint",work.doc.draft.motion_curve.point_count,3)
	var mid_row:Node = work.fields.form.find_child("CurvePointRow_1", true, false)
	await _number(mid_row.get_child(1),"0.25")
	_check("edit midpoint Y through inspector",float(work.doc.draft.motion_curve.sample(0.5)),0.25)
	await _click(work.save_button)
	DirAccess.copy_absolute(ProjectSettings.globalize_path(dodge),output.path_join("dodge-midpoint.tres"))
	await _click(_button("UndoButton"))
	await _click(_button("UndoButton"))
	_check("undo curve changes",work.doc.draft.motion_curve.point_count,2)
	await _add_track(0)
	_check("create event from toolbar",str(work.doc.draft.tracks[work.selection].kind),"event")
	var event_id:String = work.doc.draft.tracks[work.selection].track_id
	await _drag(0,2,work.selection)
	_check("event follows integer body drag",work.doc.draft.tracks[work.selection].start_frame,2)
	_check("event is exactly one frame",work.doc.draft.tracks[work.selection].end_frame,3)
	await _click(_button("MoveUpButton"))
	_check("reorder preserves ID",str(work.doc.draft.tracks[0].track_id),event_id)
	await _click(_button("DeleteTrackButton"))
	await _click(_button("UndoButton"))
	_check("undo deletes preserves event ID",str(work.doc.draft.tracks[0].track_id),event_id)
	_finish()

func _new_from_dialog(fork:bool,id:String,path:String) -> void:
	await _click(_button("ForkButton" if fork else "NewButton"))
	_check("identity dialog visible for "+id,work.identity.visible,true)
	work.name_field.text = id
	work.identity.get_ok_button().pressed.emit()
	await _step()
	_check("save dialog for "+id,work.dialog.visible,true)
	work.dialog.current_path = path
	work.dialog.get_ok_button().pressed.emit()
	await _step()
	_check("saved new document "+id,work.doc.path,path)

func _files() -> void:
	var copied := "res://samples/phase2/actions/playable/horizontal_copy.tres"
	await _new_from_dialog(true,"horizontal_copy",copied)
	_check("fork ID",str(work.doc.draft.behavior_id),"horizontal_copy")
	var def:Resource = work.doc.draft
	_check("fork binds both consumers to its window",[str(def.transitions[0].window_id),str(def.transitions[1].window_id)],["horizontal_copy_follow_window","horizontal_copy_follow_window"])
	_check("external target kept",str(def.transitions[0].target),"light_follow")
	var fresh := "res://samples/phase2/actions/playable/calibration.tres"
	await _new_from_dialog(false,"calibration",fresh)
	_check("blank start length",work.doc.draft.frame_count,40)
	await _add_track(2)
	_check("new behavior can author effects",str(work.doc.draft.tracks[0].kind),"effect")
	await _click(work.save_button)
	await _click(_button("ReloadButton"))
	_check("reload from saved file",str(work.doc.draft.tracks[0].kind),"effect")
	await _open(PATH)
	_check("original resource retains own ID",str(work.doc.draft.behavior_id),"light_attack")
	_check("original references retained",str(work.doc.draft.transitions[0].window_id),"follow_window")
	_finish()

func _run() -> void:
	await get_tree().process_frame
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = Vector2i(1480,900)
	await _step(1.0)
	while EditorInterface.get_resource_filesystem().is_scanning():
		await _step(0.3)
	work = EditorInterface.get_base_control().find_child("CombatTimelineWorkspace",true,false)
	if work == null:
		_check("workspace exists",false,true)
		return
	EditorInterface.distraction_free_mode = true
	work.get_parent().make_visible()
	await _step()
	capturing = DisplayServer.get_name() != "headless"
	await _open(PATH)
	_check("opened playable first attack",work.doc.path,PATH)
	if mode == "cancel":
		await _cancel_drags()
		return
	if mode == "forms":
		await _forms()
		return
	if mode == "files":
		await _files()
		return
	if mode == "reopen" or mode == "cold":
		_check("cold disk window",_start(),41 if mode=="reopen" else 37)
		await _drag(0,18,0,false)
		_shot("reopened-frame18.png")
		await _click(work.test_button)
		await _step(2.4)
		_check("explicit test started",EditorInterface.is_playing_scene(),true)
		_shot("trial.png")
		await _step(1.0)
		EditorInterface.stop_playing_scene()
		await _step()
		_finish()
		return
	_check("original window",_start(),37)
	_save_copy("before")
	await _drag(0,18,0,false)
	_check("ruler follows integer",work.tick,18)
	_shot("before.png")
	if mode == "edit":
		await _click(work.test_button)
		await _step(2.5)
		_check("original test started",EditorInterface.is_playing_scene(),true)
		work.get_parent().make_visible()
		await _step()
	await _drag(37,41,_row())
	_check("drag left endpoint",_start(),41)
	_check("one editor action",work.stamp,1)
	await _click(_button("UndoButton"))
	_check("undo drag",_start(),37)
	await _click(_button("RedoButton"))
	_check("redo drag",_start(),41)
	await _click(work.save_button)
	_check("saved via toolbar",_is_saved(work.status.text),true)
	_save_copy("variant")
	_shot("saved.png")
	if mode == "edit":
		_check("old process still runs after save",EditorInterface.is_playing_scene(),true)
		await _step(2)
		EditorInterface.stop_playing_scene()
		work.get_parent().make_visible()
		await _step()
	await _click(_button("UndoButton"))
	_check("undo after save",_start(),37)
	await _click(work.save_button)
	_save_copy("restored")
	_shot("restored.png")
	if mode == "edit":
		await _click(_button("RedoButton"))
		await _click(work.save_button)
		await _click(_button("DeleteTrackButton"))
		_check("deleted selected window",_start(),-1)
		_check("both consumers diagnosed",work.issues.filter(func(d:Dictionary)->bool: return str(d.rule_id) in ["follow","finisher"]).size(),2)
		await _click(work.save_button)
		_check("error prevents save",_is_blocked(work.status.text),true)
		await _click(work.test_button)
		_check("error prevents play",EditorInterface.is_playing_scene(),false)
		var pos:Vector2 = work.diagnostics.get_global_rect().position + Vector2(25,11)
		_mouse(pos,true)
		_mouse(pos,false)
		await _step()
		_shot("diagnostics.png")
		await _click(_button("UndoButton"))
		_check("undo deletion keeps id",_start(),41)
		await _click(_button("RedoButton"))
		_check("redo deletion",_start(),-1)
		await _click(_button("UndoButton"))
		await _click(work.save_button)
		await _open(HURT)
		_check("target-owned body selection",work.doc.path,HURT)
		_shot("target-hurt.png")
		await _open(PATH)
		_check("other document unchanged",_start(),41)
	await _step()
	_finish()

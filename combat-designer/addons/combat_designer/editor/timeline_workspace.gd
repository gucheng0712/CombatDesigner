@tool
extends VBoxContainer

const Doc = preload("timeline_document.gd")
const Lanes = preload("frame_lanes.gd")
const Preview = preload("pose_preview.gd")
const Fields = preload("timeline_fields.gd")
const Def = preload("../behavior_def.gd")
const Track = preload("../behavior_track.gd")
const Hurt = preload("../spatial/hurt_region.gd")

var history: EditorUndoRedoManager
var doc: Doc
var documents: Dictionary = {}
var picker: OptionButton
var lanes: Lanes
var preview: Preview
var fields: Fields
var info: Label
var status: Label
var diagnostics: ItemList
var dialog: EditorFileDialog
var reload_prompt: ConfirmationDialog
var identity: ConfirmationDialog
var name_field: LineEdit
var copy_mode := false
var cursor: SpinBox
var save_button: Button
var test_button: Button
var selection := 0
var region_index := 0
var tick := 0
var stamp := 0
var last_def: Def
var last_hurt: Hurt
var issues: Array[Dictionary] = []

func _ready() -> void:
	name = "CombatTimelineWorkspace"
	size_flags_vertical = SIZE_EXPAND_FILL
	var bar := HFlowContainer.new()
	add_child(bar)
	picker = OptionButton.new()
	picker.name = "BehaviorList"
	picker.custom_minimum_size.x = 165
	picker.fit_to_longest_item = false
	picker.item_selected.connect(_choose_resource)
	bar.add_child(picker)
	btn(bar, "打开…", _open_dialog)
	btn(bar, "重新载入", _request_reload)
	btn(bar, "新建…", _request_id.bind(false))
	btn(bar, "独立副本…", _request_id.bind(true))
	save_button = btn(bar, "保存", _save)
	btn(bar, "撤销", _history_key.bind(false))
	btn(bar, "重做", _history_key.bind(true))
	test_button = btn(bar, "重测试招", _retest)
	info = Label.new()
	info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(info)
	var timebar := HFlowContainer.new()
	add_child(timebar)
	timebar.add_child(label("行为帧"))
	cursor = SpinBox.new()
	cursor.custom_minimum_size.x = 72
	cursor.rounded = true
	cursor.value_changed.connect(func(v:float)->void: _seek(int(v)))
	timebar.add_child(cursor)
	for kind: StringName in [&"event", &"attack", &"effect", &"window"]:
		btn(timebar, "+ " + str({&"event":"事件",&"attack":"攻击",&"effect":"效果",&"window":"窗口"}[kind]), _add.bind(kind))
	btn(timebar, "删除轨道", _delete)
	btn(timebar, "上移", _reorder.bind(-1))
	btn(timebar, "下移", _reorder.bind(1))
	var lane_scroll := ScrollContainer.new()
	lane_scroll.custom_minimum_size.y = 145
	lane_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(lane_scroll)
	lanes = Lanes.new()
	lanes.name = "FrameLanes"
	lanes.seek.connect(_seek)
	lanes.select_track.connect(_select)
	lanes.interval_changed.connect(_interval)
	lane_scroll.add_child(lanes)
	var split := HSplitContainer.new()
	split.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(split)
	preview = Preview.new()
	preview.size_flags_horizontal = SIZE_EXPAND_FILL
	split.add_child(preview)
	fields = Fields.new()
	fields.size_flags_horizontal = SIZE_EXPAND_FILL
	fields.custom_minimum_size.x = 230
	fields.workspace = self
	split.add_child(fields)
	status = Label.new()
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(status)
	diagnostics = ItemList.new()
	diagnostics.custom_minimum_size.y = 62
	diagnostics.item_selected.connect(_locate)
	add_child(diagnostics)
	dialog = EditorFileDialog.new()
	dialog.access = EditorFileDialog.ACCESS_RESOURCES
	dialog.add_filter("*.tres", "文本资源")
	dialog.file_selected.connect(_file_chosen)
	add_child(dialog)
	identity = ConfirmationDialog.new()
	identity.title = "行为标识"
	name_field = LineEdit.new()
	name_field.placeholder_text = "例如 heavy_slash"
	identity.add_child(name_field)
	identity.confirmed.connect(_create)
	add_child(identity)
	reload_prompt = ConfirmationDialog.new()
	reload_prompt.dialog_text = "放弃当前草稿，从磁盘重新载入这份资源？"
	reload_prompt.confirmed.connect(_reload)
	add_child(reload_prompt)
	picker.get_popup().about_to_popup.connect(_catalog)
	_catalog()
	refresh()

func btn(parent:Control, title:String, action:Callable) -> Button:
	var item := Button.new()
	item.text = title
	item.pressed.connect(action)
	parent.add_child(item)
	return item

func label(value:String) -> Label:
	var item := Label.new()
	item.text = value
	return item

func _catalog() -> void:
	var paths := PackedStringArray()
	_scan("res://", paths)
	paths.sort()
	picker.clear()
	picker.add_item("选择行为或受击部位")
	for path: String in paths:
		picker.add_item(path.get_file().get_basename() + " · " + path.get_base_dir().trim_prefix("res://"))
		picker.set_item_metadata(picker.item_count-1,path)
		if doc != null and doc.path == path: picker.select(picker.item_count-1)

func _scan(folder:String, paths:PackedStringArray) -> void:
	for file: String in DirAccess.get_files_at(folder):
		if file.get_extension() != "tres": continue
		var path := folder.path_join(file)
		var f := FileAccess.open(path,FileAccess.READ)
		if f == null: continue
		var head := f.get_buffer(mini(4096,f.get_length())).get_string_from_utf8()
		if head.contains("/behavior_def.gd") or head.contains("/spatial/hurt_region.gd") or head.contains("script_class=\"CDBehaviorDef\"") or head.contains("script_class=\"CDHurtRegion\""):
			paths.append(path)
	for sub: String in DirAccess.get_directories_at(folder):
		if not sub.begins_with("."): _scan(folder.path_join(sub), paths)

func _choose_resource(i:int) -> void:
	if i > 0: open_path(str(picker.get_item_metadata(i)))

func open_path(path:String) -> void:
	if doc != null and doc.path == path: return
	var next:Doc = documents.get(path)
	if next == null:
		next = Doc.new()
		next.open_file(path)
		documents[path] = next
	_activate(next)

func _request_reload() -> void:
	if doc == null or doc.path.is_empty(): return
	if doc.get_meta("timeline_saved") != doc.get_meta("timeline_version"):
		reload_prompt.popup_centered()
	else: _reload()

func _reload() -> void:
	var path := doc.path
	documents.erase(path)
	doc = null
	open_path(path)

func _activate(next:Doc) -> void:
	doc = next
	selection = 0
	region_index = 0
	tick = 0
	if not doc.has_meta("timeline_version"):
		doc.set_meta("timeline_version",0)
		doc.set_meta("timeline_saved",0 if not doc.path.is_empty() else -1)
	for i:int in range(1,picker.item_count):
		if picker.get_item_metadata(i) == doc.path: picker.select(i)
	refresh()

func _request_id(fork:bool) -> void:
	if fork and (doc == null or not doc.draft is Def): return
	copy_mode = fork
	identity.title = "复制为独立招式" if fork else "新建行为"
	name_field.text = (str((doc.draft as Def).behavior_id) + "_copy") if fork else ""
	identity.popup_centered(Vector2i(340,110))
	name_field.grab_focus()

func _create() -> void:
	var id := StringName(name_field.text.strip_edges())
	if id == &"":
		status.text = "请填写行为标识。"
		return
	var next := Doc.new()
	next.new_behavior(id)
	if copy_mode:
		var copied:Resource = doc.fork_behavior(id)
		if copied == null:
			status.text = doc.error_message
			return
		next.apply_snapshot(copied)
	_activate(next)
	_save()

func _open_dialog() -> void:
	dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	dialog.popup_file_dialog()

func _file_chosen(path:String) -> void:
	if dialog.file_mode == EditorFileDialog.FILE_MODE_OPEN_FILE: open_path(path)
	else: _write(path)

func _save() -> void:
	if doc == null: return
	if _blocked(): return
	if doc.path.is_empty():
		dialog.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
		dialog.current_file = str(doc.draft.get("behavior_id")).validate_filename()+".tres"
		dialog.popup_file_dialog()
	else: _write(doc.path)

func _write(path:String) -> void:
	if doc.path != path and FileAccess.file_exists(path):
		status.text = "为独立招式选择尚未使用的资源路径。"
		return
	if not doc.save_file(path):
		status.text = doc.error_message
		return
	doc.set_meta("timeline_saved",doc.get_meta("timeline_version"))
	documents[path] = doc
	EditorInterface.get_resource_filesystem().update_file(path)
	_catalog()
	refresh()
	status.text = "已保存 · " + path

func _blocked() -> bool:
	for issue:Dictionary in doc.diagnostics():
		if issue.severity == "error":
			refresh()
			status.text = "请先修复下方诊断，然后保存或开测。"
			return true
	return false

func _retest() -> void:
	if doc == null or _blocked(): return
	if doc.path.is_empty() or doc.get_meta("timeline_saved") != doc.get_meta("timeline_version"):
		status.text = "请先保存当前草稿，再载入已保存版试招。"
		return
	var problem:String = doc.saved_test_error()
	if not problem.is_empty():
		status.text = problem
		return
	var scene := str(ProjectSettings.get_setting("combat_designer/authoring/test_scene",""))
	if not ResourceLoader.exists(scene):
		status.text = "项目尚未配置有效的 combat_designer/authoring/test_scene。"
		return
	var f := FileAccess.open("user://combat_designer_timeline_request.json",FileAccess.WRITE)
	if f == null:
		status.text = "无法写入试招请求。"
		return
	f.store_string(JSON.stringify({"resource_path":doc.path,"project_path":ProjectSettings.globalize_path("res://")}))
	f.close()
	if EditorInterface.is_playing_scene():
		EditorInterface.stop_playing_scene()
		await get_tree().process_frame
	EditorInterface.play_custom_scene(scene)
	status.text = "已从磁盘启动试招 · " + doc.path

func _history_key(redo:bool) -> void:
	lanes.grab_focus()
	for pressed:bool in [true,false]:
		var key := InputEventKey.new()
		key.keycode = KEY_Z
		key.ctrl_pressed = true
		key.shift_pressed = redo
		key.pressed = pressed
		Input.parse_input_event(key)

func commit(title:String, after:Resource) -> void:
	stamp += 1
	history.create_action("时间轴 · "+title, UndoRedo.MERGE_DISABLE, doc, false, false)
	history.add_do_method(self,"_apply",doc,after,stamp)
	history.add_undo_method(self,"_apply",doc,doc.snapshot(),int(doc.get_meta("timeline_version")))
	history.commit_action()

func _apply(target:Doc, value:Resource, version:int) -> void:
	target.apply_snapshot(value)
	target.set_meta("timeline_version",version)
	if doc == target: refresh()

func _seek(frame:int) -> void:
	tick = frame
	refresh(false)

func _select(index:int) -> void:
	if selection != index:
		selection = index
		region_index = 0
	fields.show_panel(1)
	refresh()

func _interval(index:int, first:int, last:int) -> void:
	var value := doc.snapshot() as Def
	var track := value.tracks[index] as Track
	if track == null or not track.is_built_in():
		status.text = "共享轨道在外部资源中维护。"
		return
	track.start_frame = first
	track.end_frame = last
	commit("移动或调整区间",value)

func _add(kind:StringName) -> void:
	if doc == null or not doc.draft is Def: return
	var value := doc.snapshot() as Def
	var track := Track.new()
	track.kind = kind
	var id := 1
	while true:
		track.track_id = StringName("%s_%d" % [kind,id])
		if value.tracks.all(func(x:Resource)->bool: return x == null or x.get("track_id") != track.track_id): break
		id += 1
	track.start_frame = tick
	track.end_frame = mini(value.frame_count,tick+1)
	value.tracks.append(track)
	selection = value.tracks.size()-1
	fields.show_panel(1)
	commit("新建轨道",value)

func _delete() -> void:
	if doc == null or not doc.draft is Def: return
	var value := doc.snapshot() as Def
	if selection < 0 or selection >= value.tracks.size(): return
	value.tracks.remove_at(selection)
	commit("删除轨道",value)

func _reorder(direction:int) -> void:
	if doc == null or not doc.draft is Def: return
	var value := doc.snapshot() as Def
	var next := selection+direction
	if selection < 0 or next < 0 or next >= value.tracks.size(): return
	var track := value.tracks[selection]
	value.tracks.remove_at(selection)
	value.tracks.insert(next,track)
	selection = next
	commit("重排轨道",value)

func refresh(rebuild:bool=true) -> void:
	if lanes == null: return
	var def := doc.draft as Def if doc != null else null
	if def != null:
		last_def = def
		selection = clampi(selection,0,def.tracks.size()-1) if not def.tracks.is_empty() else -1
		tick = clampi(tick,0,maxi(0,def.frame_count-1))
	elif doc != null and doc.draft is Hurt: last_hurt = doc.draft as Hurt
	cursor.max_value = maxi(0,def.frame_count-1) if def != null else 0
	cursor.set_value_no_signal(tick)
	lanes.set_data(def,selection,tick)
	preview.show_frame(last_def if doc != null and doc.draft != null else null,tick,last_hurt if doc != null and doc.draft != null else null)
	if not rebuild: return
	var dirty:bool = doc != null and doc.get_meta("timeline_saved") != doc.get_meta("timeline_version")
	info.text = (("●  " if dirty else "") + (doc.path if not doc.path.is_empty() else "新建草稿") ) if doc != null else "选择行为资源开始制作，或新建招式。"
	info.tooltip_text = info.text
	status.text = "草稿有未保存改动" if dirty else ""
	issues.clear()
	diagnostics.clear()
	if doc != null:
		issues = doc.diagnostics()
		for issue:Dictionary in issues:
			diagnostics.add_item(("%s · %s · %s" % [("错误" if issue.severity == "error" else "提示"),issue.field,issue.message]))
			diagnostics.set_item_tooltip(diagnostics.item_count-1,doc.path+"\n"+str(issue))
	diagnostics.visible = not issues.is_empty()
	save_button.disabled = doc == null
	test_button.disabled = doc == null
	fields.request_rebuild()

func _locate(i:int) -> void:
	var issue := issues[i]
	var def := doc.draft as Def
	if def != null:
		for n:int in def.tracks.size():
			var track := def.tracks[n] as Track
			if track != null and track.track_id == StringName(issue.track_id):
				_select(n)
				_seek(track.start_frame)
				break
	status.text = "%s · %s · %s · %s" % [doc.path,str(issue.get("rule_id","")),issue.field,issue.message]
	status.tooltip_text = status.text

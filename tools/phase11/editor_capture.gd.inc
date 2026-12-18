

# Runs only in a throwaway editor copy. Capture the actual workspaces and
# their SubViewports, with a pointer, procedure captions and timed holds.
const ROOT := "res://samples/freestyle/"
const RES := Vector2i(1920,1080)
const CAPTION := 92
var port: SubViewport
var holder: Control
var pointer: Control
var caption: Label
var title: Label
var counter: Label
var accent: Color
var deck: String
var cursor_at:=Vector2(140.,90.)
var pressed_at:=false
var line_origin:=Vector2.INF
var current:=0
var ticks:=0
var dry:=false
var mode: String
var rootdir:=OS.get_environment("b")+"/ui/"
var queue: FileAccess
var graph_path:=ROOT+"mage.tres"
var behavior_path:=ROOT+"actions/mage/flare.tres"

func _wait_frames(count:=5) -> void:
	for i in count:await get_tree().process_frame

func _label(x: float,y: float,font_size: int,ink: Color,text: String,bold:=false) -> Label:
	var l:=Label.new()
	l.position=Vector2(x,y)
	var font:=SystemFont.new()
	font.font_names=PackedStringArray(["PingFang SC","Hiragino Sans GB","Helvetica Neue"])
	font.font_weight=650 if bold else 460
	l.add_theme_font_override("font",font)
	l.add_theme_font_size_override("font_size",font_size)
	l.add_theme_color_override("font_color",ink)
	l.text=text
	port.add_child(l)
	return l

func _draw_pointer() -> void:
	var pos:=cursor_at
	if line_origin!=Vector2.INF:
		var curve:=Curve2D.new()
		curve.add_point(line_origin,Vector2.ZERO,Vector2(115,0))
		curve.add_point(pos,Vector2(-115,0),Vector2.ZERO)
		pointer.draw_polyline(curve.get_baked_points(),accent,3.,true)
	if pressed_at:
		pointer.draw_circle(pos,20.,Color(accent,.28))
		pointer.draw_arc(pos,20.,0,TAU,36,accent,3.,true)
	var shape:=PackedVector2Array([pos,pos+Vector2(1,27),pos+Vector2(7,20),pos+Vector2(13,32),
		pos+Vector2(18,29),pos+Vector2(12,18),pos+Vector2(23,18),pos])
	pointer.draw_colored_polygon(shape,accent if pressed_at else Color.WHITE)
	pointer.draw_polyline(shape,Color("132236"),2.2,true)

func _mount(view: Control,which: String,heading: String,ink: Color) -> void:
	deck=which
	accent=ink
	DirAccess.make_dir_recursive_absolute(rootdir+deck)
	queue=FileAccess.open(rootdir+deck+"/frames.txt",FileAccess.WRITE)
	current=0
	ticks=0
	port=SubViewport.new()
	port.size=RES
	port.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	add_child(port)
	var background:=ColorRect.new()
	background.color=Color("101c30")
	background.size=RES
	port.add_child(background)
	var bar:=ColorRect.new()
	bar.position=Vector2(40.,21.)
	bar.color=accent
	bar.size=Vector2(5.,51.)
	port.add_child(bar)
	title=_label(63.,10.,20,accent,"战斗法师   /   "+heading,true)
	caption=_label(62.,37.,29,Color("f8f6eb"),"",true)
	counter=_label(1574,29.,23,accent,"",true)
	_label(1700,31.,21,Color("c6d5e3"),"Editor  操作回放")
	holder=Control.new()
	port.add_child(holder)
	holder.position=Vector2(0,CAPTION)
	holder.size=Vector2(RES.x,RES.y-CAPTION)
	view.reparent(holder,false)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.show()
	pointer=Control.new()
	port.add_child(pointer)
	pointer.size=RES
	pointer.mouse_filter=Control.MOUSE_FILTER_IGNORE
	pointer.draw.connect(_draw_pointer)

func _detach(view: Control,old: Control) -> void:
	port.gui_release_focus()
	view.reparent(old,false)
	port.queue_free()
	queue.close()
	print("CAP completed ",deck," unique=",current," frames=",ticks)

func _write(count:=1,force:=false) -> void:
	if dry and not force:return
	pointer.queue_redraw()
	await get_tree().process_frame
	RenderingServer.force_draw(false,.033)
	var jpg:="snap%04d.jpg"%current
	port.get_texture().get_image().save_jpg(rootdir+deck+"/"+jpg,.96)
	for i in count:queue.store_line(jpg)
	ticks+=count
	current+=1

func _hold(frames:=11) -> void:
	await _wait_frames()
	await _write(frames,true)

func _chapter(n: int,text: String) -> void:
	caption.text=text
	counter.text="%02d  /  06"%n
	print("CAP ",deck," ",current," ",n," ",text)

func _move(dest: Vector2,steps:=6) -> void:
	var from:=cursor_at
	if not dry:
		for i in steps:
			cursor_at=from.lerp(dest,smoothstep(0.,steps,i+1))
			await _write()
	cursor_at=dest

func _tap_at(dest: Vector2) -> void:
	await _move(dest)
	pressed_at=true
	await _write(3)
	pressed_at=false

func _point(control: Control) -> void:
	var box:=control.get_global_rect()
	if not box.intersects(Rect2(Vector2.ZERO,RES)):print("ERR out of bounds ",control.name,box)
	await _tap_at(box.get_center())

func _field(key: String,v: Variant,axis:=-1) -> void:
	await _wait_frames(5)
	var fields:=workspace.fields
	var field: Control=fields.form.find_child(("Field_" if axis<0 else "Vec_")+key,true,false)
	if not field:
		print("ERR field not found ",key)
		return
	if axis>=0:field=field.get_child(axis)
	fields.scroll.ensure_control_visible(field)
	await _wait_frames(3)
	await _point(field)
	await _edit_control(field,v,true)
	await _hold(5)

func _edit_control(field: Control,v: Variant,submit:=false) -> void:
	if field is LineEdit:
		field.grab_focus()
		field.select_all()
		await _write(3)
		for i in str(v).length():
			field.text=str(v).left(i+1)
			field.caret_column=field.text.length()
			await _write()
		if submit:field.text_submitted.emit(field.text)
	elif field is SpinBox:
		field.value=float(v)
	elif field is OptionButton:
		field.select(int(v))
		field.item_selected.emit(int(v))
	elif field is BaseButton:
		field.button_pressed=bool(v)
	else:print("ERR field type ",field)
	await _wait_frames(4)

func _scrub(first: int,last: int,slow:=false) -> void:
	var lanes:=workspace.lanes
	await _move(lanes.global_position+Vector2(lanes.boundary_x(first)+2,lanes.HEADER*.5))
	pressed_at=true
	for f in range(first,last+1):
		cursor_at=lanes.global_position+Vector2(lanes.boundary_x(f)+2,lanes.HEADER*.5)
		lanes.seek.emit(f)
		await _write(2 if slow else 1)
	pressed_at=false

func _track(kind: StringName,key: String,first: int,end: int) -> void:
	var lanes:=workspace.lanes
	await _tap_at(lanes.global_position+Vector2(lanes.boundary_x(first)+2,lanes.HEADER*.5))
	lanes.seek.emit(first)
	await _point(workspace.add_track_menu)
	workspace._add(kind)
	await _hold(6)
	await _field("track_id",key)
	if kind==&"event":return
	var row:=lanes.HEADER+lanes.ROW*(workspace.selection+.5)
	var start:=Vector2(lanes.boundary_x(first+1),row)
	await _move(lanes.global_position+start)
	pressed_at=true
	var down:=InputEventMouseButton.new()
	down.button_index=MOUSE_BUTTON_LEFT
	down.position=start
	down.pressed=true
	lanes._gui_input(down)
	for i in range(first+1,end+1):
		var drag:=InputEventMouseMotion.new()
		drag.position=Vector2(lanes.boundary_x(i)+.1,row)
		drag.button_mask=MOUSE_BUTTON_MASK_LEFT
		cursor_at=lanes.global_position+drag.position
		lanes._gui_input(drag)
		await _write(2 if end-first<6 else 1)
	down.pressed=false
	down.position=cursor_at-lanes.global_position
	lanes._gui_input(down)
	pressed_at=false
	await _hold(9)
	if workspace.doc.draft.tracks.back().end_frame!=end:print("ERR drag ",key," ",workspace.doc.draft.tracks.back().end_frame)

func _section(key: String) -> void:
	var fields:=workspace.fields
	if fields._section_headers.has(key):
		var button: Variant=fields._section_headers[key]
		if button is Control:
			fields.scroll.ensure_control_visible(button)
			await _wait_frames()
			await _point(button)
	fields.reveal_section(key,1)
	await _hold(5)

func _timeline() -> void:
	_mount(workspace,"timeline","01   Combat Timeline",Color("61ebd0"))
	workspace.open_path(behavior_path)
	var before:=JSON.stringify(Graph._content(workspace.doc.draft))
	for i in range(workspace.doc.draft.tracks.size()-1,-1,-1):
		workspace.selection=i
		workspace._delete()
	ResourceSaver.save(workspace.doc.draft,behavior_path)
	ResourceLoader.load(behavior_path,"",ResourceLoader.CACHE_MODE_REPLACE)
	workspace._reload()
	workspace._seek(0)
	workspace.fields.show_panel(0)
	_chapter(1,"赤贯   /   从 38 帧的长枪动作开始，定位前刺的接触帧")
	await _hold(24)
	await _scrub(0,15,true)
	await _hold(10)
	_chapter(2,"添加 Attack 轨道 flare，拖动右边界到第 19 帧，实际判定为 15 – 18 帧")
	await _track(&"attack","flare",15,19)
	_chapter(3,"添加球形判定区   /   枪尖前方 1.35 m，高 0.96 m，半径 0.67 m")
	var add:=workspace.fields.form.find_child("AddRegionButton",true,false) as Button
	await _point(add)
	add.pressed.emit()
	await _hold(9)
	await _field("offset",.96,1)
	await _field("offset",-1.35,2)
	await _field("radius",.67)
	await _hold(11)
	_chapter(3,"打开 Sweep，沿枪尖方向继续扫过 0.42 m")
	await _section("sweep")
	await _field("sweep",true)
	await _field("motion",-.42,2)
	await _scrub(15,19,true)
	await _hold(8)
	_chapter(4,"伤害设为 24，双方 Hit Stop 分别为 4 帧和 5 帧")
	workspace._seek(15)
	await _section("hit")
	await _field("damage",24)
	await _field("block_cost",0)
	await _field("attacker_freeze",4)
	await _field("target_freeze",5)
	await _field("interrupt",false)
	_chapter(4,"自定义 Camera Impulse   /   沿出招方向，7 步回正")
	await _section("camera")
	await _field("camera_mode",2)
	await _field("camera_strength",.72)
	await _field("camera_steps",7)
	await _hold(9)
	_chapter(5,"在第 15 帧添加 seal_fire 事件，标记火闭合。命中后才获得符文")
	await _track(&"event","seal_fire",15,16)
	await _hold(10)
	_chapter(5,"从第 20 帧开放 link，满槽时可以接编织")
	await _track(&"window","link",20,38)
	await _hold(10)
	_chapter(5,"从第 23 帧开放 escape，允许用闪避取消后摇")
	await _track(&"window","escape",23,38)
	await _hold(10)
	_chapter(5,"第 9 至 12 帧开放 charge，长按重击可转天穹挑击")
	await _track(&"window","charge",9,13)
	_chapter(5,"整段开放 cast，持有炫纹并满足命中条件时按 E 可取消前后摇")
	await _track(&"window","cast",0,38)
	_chapter(6,"保存并从磁盘重新载入，检查六条轨道和判定球")
	await _point(workspace.save_button)
	workspace.save_button.pressed.emit()
	await _hold(15)
	print("ui>timeline status ",workspace.status.text," saved=",workspace.doc.get_meta("timeline_saved")," stamp=",workspace.doc.get_meta("timeline_version"))
	var edited:=JSON.stringify(Graph._content(workspace.doc.draft))
	if before!=edited:
		print("ERR edited differs")
		FileAccess.open(rootdir+"before.json",FileAccess.WRITE).store_string(before)
		FileAccess.open(rootdir+"edited.json",FileAccess.WRITE).store_string(edited)
	await _point(workspace.reload_button)
	workspace._reload()
	await _wait_frames()
	workspace._select(0)
	workspace.fields.scroll.scroll_vertical=0
	await _hold(7)
	await _scrub(0,37)
	workspace._seek(15)
	await _hold(23)
	print("ui>timeline reload identical ",before==JSON.stringify(Graph._content(workspace.doc.draft)))
	_detach(workspace,dock)

func _layout() -> void:
	var w:=graph_workspace
	w.groups.focus_group("枪术与闭合")
	await _wait_frames(6)
	w.canvas.zoom=.752
	w.canvas.scroll_offset=Vector2(296,-106)
	await _wait_frames(5)

func _prop(key: String,value: Variant) -> void:
	var w:=graph_workspace
	var inspector:=w.inspector
	var scroll:=inspector.get_parent().get_parent() as ScrollContainer
	var field: Control=inspector.fields[key]
	if key=="footing":
		for entry: Dictionary in inspector._section_defs:
			if entry.id=="input_footing":
				scroll.ensure_control_visible(entry.toggle)
				await _wait_frames(3)
				await _point(entry.toggle)
				inspector._set_section_collapsed(entry,false)
				await _hold(6)
	scroll.ensure_control_visible(field)
	await _wait_frames(4)
	await _point(field)
	await _edit_control(field,value)
	await _hold(7)

func _connect_route(source: StringName,dest: StringName,intent: String,priority: int) -> void:
	var w:=graph_workspace
	var canvas:=w.canvas
	var left:=canvas.get_node(NodePath(w.graph_names[source])) as GraphNode
	var right:=canvas.get_node(NodePath(w.graph_names[dest])) as GraphNode
	var slot:=left.get_output_port_count()-1
	var start:=left.global_position+left.get_output_port_position(slot)*canvas.zoom
	var end:=right.global_position+right.get_input_port_position(0)*canvas.zoom
	print("ui>connecting ",source," to ",dest," ",start," ",end," slot ",slot)
	await _move(start,10)
	pressed_at=true
	line_origin=start
	await _write(4)
	await _move(end,17)
	await _write(4)
	line_origin=Vector2.INF
	pressed_at=false
	canvas.connection_request.emit(left.name,slot,right.name,0)
	await _route_fields(source,dest,intent,priority)

func _route_fields(source: StringName,dest: StringName,intent: String,priority: int) -> void:
	var w:=graph_workspace
	await _hold(15)
	var scroll:=w.inspector.get_parent().get_parent() as ScrollContainer
	scroll.scroll_vertical=0
	await _prop("rule_id",String(source)+"_"+String(dest))
	if dest==&"ward":
		var targets:=w.inspector.fields.target as OptionButton
		for i in targets.item_count:
			if targets.get_item_metadata(i)==dest:
				await _prop("target",i)
				break
		await _prop("required_hit",1)
	await _prop("intent",intent)
	await _prop("priority",priority)
	await _prop("footing",1)
	await _point(w._apply_btn)
	w._apply_btn.pressed.emit()
	scroll.scroll_vertical=0
	await _hold(17)
	print("ui>apply ",w.selected_rule," ",w.status.text)

func _graph() -> void:
	_mount(graph_workspace,"graph","02   Behavior Graph  ·  连招图",Color("ffcc7c"))
	var w:=graph_workspace
	w.open_path(graph_path)
	var baseline:=w.doc.draft.revision() as String
	print("ui>revision ",baseline)
	# The graph revision includes rule order. Recreate the hit-confirmed
	# wards after the light and heavy branches, just as in the saved graph.
	for pair: Array in [[&"arc",&"arc_ward"],[&"point",&"point_ward"],[&"arc",&"arc_flare"],[&"arc",&"arc_reel"],[&"point",&"point_arc"]]:
		w.select(pair[0],pair[1])
		w.delete_selection()
	w.save()
	await _wait_frames(8)
	w._reload()
	w.select(&"point",&"")
	await _layout()
	_chapter(1,"选择「枪术与闭合」分组，给点星和弦月接上轻重派生")
	await _hold(31)
	_chapter(2,"从点星连接到弦月   /   link 窗口接受第二次轻击，优先级 32")
	await _connect_route(&"point",&"arc","light",32)
	_chapter(3,"从弦月接挽花   /   继续按轻击，走向逐式的风闭合路线")
	await _connect_route(&"arc",&"reel","light",32)
	_chapter(4,"从弦月再接赤贯   /   在相同窗口输入 heavy，优先级 33")
	await _connect_route(&"arc",&"flare","heavy",33)
	_chapter(5,"点星和弦月命中后还可以按 F 接战纹，需命中段选当前枪术")
	for source: StringName in [&"point",&"arc"]:
		w.select(source,&"")
		w.add_rule()
		await _route_fields(source,&"ward","ward",80)
	_chapter(5,"检查弦月的两条分支   /   轻击接挽花，重击接赤贯")
	w.select(&"arc",&"")
	await _hold(24)
	w.select(&"arc",&"arc_flare")
	await _hold(17)
	var graph:=w.doc.draft as Graph
	var rules:=graph.global_rules.size()
	for node in graph.nodes:rules+=node.rules.size()
	_chapter(5,"应用并保存，确认全图包含 %d 个动作和 %d 条规则"%[graph.nodes.size(),rules])
	await _point(w._save_btn)
	w._save_btn.pressed.emit()
	await _hold(23)
	print("ui>graph saved ",w.status.text," dirty=",w.doc.dirty()," issues=",w.diagnostics.item_count)
	for i in w.diagnostics.item_count:print("ui>diagnostic ",w.diagnostics.get_item_text(i))
	if baseline!=w.doc.draft.revision():print("ERR graph changed ",w.doc.draft.revision())
	_chapter(6,"从磁盘重新载入，复查 point → arc → flare 的地面重击派生")
	await _point(w._reload_btn)
	w._reload()
	await _layout()
	w.select(&"arc",&"arc_flare")
	await _hold(24)
	print("ui>graph reload identical ",baseline==w.doc.draft.revision()," ",w.doc.draft.revision())
	_chapter(6,"回到赤贯，核对它引用的 Combat Timeline 资源")
	w.select(&"flare",&"")
	await _hold(14)
	w.tabs.current_tab=GraphWorkspace.TAB_PROPERTIES
	await _hold(12)
	await _point(w._timeline_btn)
	# Route navigation to the captured viewport instead of changing main editor focus.
	w.show_timeline.disconnect(_open_timeline)
	w.show_timeline.connect(func(path: String,_window: StringName):
		linked_behavior=path
		workspace.open_path(path))
	w.open_timeline()
	await _wait_frames(8)
	_detach(w,graph_dock)
	_mount(workspace,"return","02   Behavior Graph  ·  连招图",Color("ffcc7c"))
	await _wait_frames(8)
	workspace._select(0)
	workspace._seek(0)
	_chapter(6,"预览重击收尾   /   赤贯在第 15 帧进入命中区间")
	await _hold(10)
	await _scrub(0,15,true)
	await _hold(22)
	await _scrub(16,37)
	await _hold(12)
	print("ui>return ",workspace.doc.path)
	_detach(workspace,dock)

func _capture() -> void:
	await get_tree().create_timer(1.6).timeout
	mode=OS.get_environment("mode")
	dry=mode.begins_with("dry")
	if mode.ends_with("tl"):await _timeline()
	else:await _graph()
	EditorInterface.set_main_screen_editor("3D")
	await get_tree().create_timer(.8).timeout
	print("DONE")
	await _wait_frames()
	get_tree().quit()

@tool
extends VBoxContainer
## Forms edit the draft via one snapshot transaction per submitted field.
const Def = preload("../behavior_def.gd")
const Track = preload("../behavior_track.gd")
const Region = preload("../spatial/attack_region.gd")
const Hurt = preload("../spatial/hurt_region.gd")

var workspace: Variant
var tabs: TabBar
var scroll: ScrollContainer
var form: VBoxContainer
var generation := 0
var refresh_queued := false

func _ready() -> void:
	tabs = TabBar.new()
	for s: String in ["行为","轨道与判定","位移"]: tabs.add_tab(s)
	tabs.tab_changed.connect(func(_i:int)->void: request_rebuild())
	add_child(tabs)
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	add_child(scroll)
	form = VBoxContainer.new()
	form.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(form)

func show_panel(i:int) -> void:
	if tabs != null: tabs.current_tab = i

func request_rebuild() -> void:
	if not refresh_queued:
		refresh_queued = true
		rebuild.call_deferred()

func rebuild() -> void:
	refresh_queued = false
	if form == null: return
	generation += 1
	for node:Node in form.get_children():
		form.remove_child(node)
		node.queue_free()
	if workspace.doc == null: return
	var resource:Resource = workspace.doc.draft
	if resource is Hurt:
		_line("受击部位","part",resource,[])
		_vec("局部偏移","offset",resource,[])
		_number("半径（米）","radius",resource,[],false)
		return
	var def := resource as Def
	if def == null: return
	match tabs.current_tab:
		0:
			form.add_child(_label("行为标识  "+str(def.behavior_id)))
			_line("显示名","resource_name",def,[])
			_number("总帧数","frame_count",def,[],true)
			_bool("循环","loop",def,[])
			_line("结束行为","end_behavior",def,[])
			_line("动画片段","animation_clip",def,[])
			_line("姿态配置","pose_profile",def,[])
			_number("裁剪起点（秒）","animation_start",def,[],false)
			_number("裁剪终点（-1 至片尾）","animation_end",def,[],false)
			var opt := OptionButton.new()
			for title:String in ["按动作类型","首末姿态对齐","帧区间起点"]: opt.add_item(title)
			opt.select(def.animation_sampling)
			opt.item_selected.connect(func(i:int)->void: _set_value([], "animation_sampling",i))
			_row("采样",opt)
		1: _track(def)
		2: _motion(def)

func _label(value:String) -> Label:
	var item := Label.new()
	item.text = value
	item.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return item

func _row(title:String,control:Control) -> void:
	var row := HBoxContainer.new()
	form.add_child(row)
	var caption := _label(title)
	caption.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(caption)
	control.custom_minimum_size.x = 90
	control.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(control)

func _line(title:String, key:String, obj:Resource, path:Array) -> void:
	var field := LineEdit.new()
	field.text = str(obj.get(key))
	var gen := generation
	var submit := func(s:String)->void:
		if gen == generation and s != str(obj.get(key)):
			_set_value(path,key,StringName(s) if typeof(obj.get(key)) == TYPE_STRING_NAME else s)
	field.text_submitted.connect(submit)
	field.focus_exited.connect(func()->void: submit.call(field.text))
	_row(title,field)

func _spin(initial:float, integral:bool) -> SpinBox:
	var field := SpinBox.new()
	field.min_value = -100000
	field.max_value = 100000
	field.step = 1 if integral else 0.001
	field.value = initial
	field.custom_minimum_size.x = 70
	field.size_flags_horizontal = SIZE_EXPAND_FILL
	return field

func _number(title:String, key:String, obj:Resource, path:Array, integral:bool) -> void:
	var field := _spin(float(obj.get(key)),integral)
	field.value_changed.connect(func(v:float)->void: _set_value(path,key,int(v) if integral else v))
	_row(title,field)

func _bool(title:String,key:String,obj:Resource,path:Array) -> void:
	var check := CheckBox.new()
	check.button_pressed = bool(obj.get(key))
	check.toggled.connect(func(v:bool)->void: _set_value(path,key,v))
	_row(title,check)

func _vec(title:String,key:String,obj:Resource,path:Array) -> void:
	form.add_child(_label(title+" · X / Y / Z"))
	var row := HBoxContainer.new()
	form.add_child(row)
	var vector:Vector3 = obj.get(key)
	for axis:int in 3:
		var field := _spin(vector[axis],false)
		field.value_changed.connect(func(v:float)->void:
			var next := vector
			next[axis] = v
			_set_value(path,key,next))
		row.add_child(field)

func _set_value(path:Array,key:String,value:Variant) -> void:
	var draft:Resource = workspace.doc.snapshot()
	var object:Resource = draft
	for i:int in range(0,path.size(),2):
		object = object.get(path[i])[int(path[i+1])]
	if object.get(key) == value: return
	object.set(key,value)
	if object is Track and (object as Track).kind == &"event" and key == "start_frame":
		(object as Track).end_frame = int(value)+1
	workspace.commit("修改 "+key,draft)

func _track(def:Def) -> void:
	var i:int = workspace.selection
	if i < 0 or i >= def.tracks.size(): return
	var t := def.tracks[i] as Track
	if t == null: return
	if not t.is_built_in():
		form.add_child(_label("外部共享轨道 · "+t.resource_path))
		return
	var path := ["tracks",i]
	form.add_child(_label("持久标识  "+str(t.track_id)+"  ·  "+str(t.kind)))
	_line("显示名","resource_name",t,path)
	_line("稳定标识","track_id",t,path)
	if t.kind in [&"event", &"effect"]: _line("触发标识（留空随轨道）","signal_id",t,path)
	_number("起始帧","start_frame",t,path,true)
	if t.kind != &"event": _number("结束边界","end_frame",t,path,true)
	if t.kind == &"effect": _bool("进入行为生效","on_enter",t,path)
	if t.kind == &"window":
		for rule:Resource in def.transitions:
			if rule != null and rule.get("window_id") == t.track_id:
				form.add_child(_label("引用规则  %s · %s → %s" % [rule.get("rule_id"),rule.get("intent"),rule.get("target")]))
	if t.kind != &"attack": return
	var actions := HFlowContainer.new()
	form.add_child(actions)
	workspace.btn(actions,"新增球区",_region_change.bind(true))
	workspace.btn(actions,"删除球区",_region_change.bind(false))
	if t.regions.is_empty(): return
	var pick := OptionButton.new()
	for item:Resource in t.regions:
		pick.add_item(str(item.get("region_id")) if item != null else "缺失区域")
	workspace.region_index = clampi(workspace.region_index,0,t.regions.size()-1)
	pick.select(workspace.region_index)
	pick.item_selected.connect(func(n:int)->void:
		workspace.region_index = n
		rebuild())
	_row("攻击区域",pick)
	var r := t.regions[workspace.region_index] as Region
	if r == null: return
	if not r.is_built_in():
		form.add_child(_label("外部共享区域 · "+r.resource_path))
		return
	var rp := ["tracks",i,"regions",workspace.region_index]
	_line("显示名","resource_name",r,rp)
	_vec("局部偏移","offset",r,rp)
	_number("半径（米）","radius",r,rp,false)
	_bool("逐区路径检测","sweep",r,rp)
	_vec("扫过的局部位移","motion",r,rp)
	_number("起始偏航角","yaw_start_degrees",r,rp,false)
	_number("偏航角变化","yaw_travel_degrees",r,rp,false)

func _region_change(add:bool) -> void:
	var def := workspace.doc.snapshot() as Def
	var t := def.tracks[workspace.selection] as Track
	if not t.is_built_in(): return
	if add:
		var r := Region.new()
		var n := 1
		while true:
			r.region_id = StringName("%s_area_%d" % [t.track_id,n])
			if t.regions.all(func(x:Resource)->bool: return x == null or x.get("region_id") != r.region_id): break
			n += 1
		t.regions.append(r)
		workspace.region_index = t.regions.size()-1
	elif not t.regions.is_empty(): t.regions.remove_at(workspace.region_index)
	else: return
	workspace.commit("编辑攻击球列表",def)

func _motion(def:Def) -> void:
	_vec("角色局部方向","motion_local_direction",def,[])
	_number("总距离（米）","motion_distance",def,[],false)
	_number("起始帧","motion_start_frame",def,[],true)
	_number("结束边界（-1 至招末）","motion_end_frame",def,[],true)
	_bool("跟随输入方向","motion_uses_input",def,[])
	form.add_child(_label("累计曲线 · 横轴为时间比例，纵轴为距离比例"))
	if def.motion_curve != null and not def.motion_curve.is_built_in():
		form.add_child(_label("外部共享曲线 · "+def.motion_curve.resource_path))
		return
	if def.motion_curve != null:
		for i:int in def.motion_curve.point_count:
			var point := def.motion_curve.get_point_position(i)
			var row := HBoxContainer.new()
			form.add_child(row)
			for axis:int in 2:
				var field := _spin(point[axis],false)
				field.value_changed.connect(func(v:float)->void: _move_key(i,axis,v))
				row.add_child(field)
			workspace.btn(row,"移除",_remove_key.bind(i))
	workspace.btn(form,"新增线性关键点",_add_key)

func _move_key(i:int,axis:int,v:float) -> void:
	var def := workspace.doc.snapshot() as Def
	if axis == 0: def.motion_curve.set_point_offset(i,v)
	else: def.motion_curve.set_point_value(i,v)
	workspace.commit("调整累计曲线关键点",def)

func _remove_key(i:int) -> void:
	var def := workspace.doc.snapshot() as Def
	def.motion_curve.remove_point(i)
	workspace.commit("移除累计曲线关键点",def)

func _add_key() -> void:
	var def := workspace.doc.snapshot() as Def
	var c := def.motion_curve
	if c == null:
		c = Curve.new()
		def.motion_curve = c
	if c.point_count == 0:
		c.add_point(Vector2.ZERO,0,0,Curve.TANGENT_LINEAR,Curve.TANGENT_LINEAR)
		c.add_point(Vector2.ONE,0,0,Curve.TANGENT_LINEAR,Curve.TANGENT_LINEAR)
	else:
		var widest := 0.0
		var position := 0.5
		for i:int in range(1,c.point_count):
			var a := c.get_point_position(i-1).x
			var b := c.get_point_position(i).x
			if b-a > widest:
				widest = b-a
				position = (a+b)/2
		c.add_point(Vector2(position,c.sample(position)),0,0,Curve.TANGENT_LINEAR,Curve.TANGENT_LINEAR)
	workspace.commit("新增累计曲线关键点",def)

extends CanvasLayer

const TEAL := Color("#78ddd4")
const AMBER := Color("#f0b57c")
const INK := Color("#121d21e8")
const MUTED := Color("#b0c0bd")
const WHITE := Color("#f0eee3")
const NAMES := {"idle":"自由","light_attack":"一段 · 横斩","light_follow":"二段 · 下劈","light_third":"三段 · 斜斩","special":"派生 · 突刺",
	"guard":"举盾","jump":"起跳","double_jump":"二段跳","fall":"下落","air_attack":"空中斩","land":"落地恢复",
	"air_land":"空斩落地","hurt":"受击","dead":"倒地","dodge":"闪避"}

const World = preload("res://addons/combat_designer/world.gd")
const VariableMonitor = preload("variable_monitor.gd")
var monitor := VariableMonitor.new()
var combo_windows: Dictionary[StringName, CDBehaviorTrack] = {}
var next_cuts: Dictionary[StringName, String] = {}
var _double_jump := false

func bind_windows(world: World, graph: CDBehaviorGraph = null) -> void:
	combo_windows.clear()
	next_cuts.clear()
	_double_jump = graph != null and graph.node_for(&"double_jump") != null
	if graph != null:
		for node: CDBehaviorNode in graph.nodes:
			for rule: CDBehaviorTransition in node.rules:
				var target := graph.node_for(rule.target)
				if target != null and _bind_cut(node.definition, rule, target.definition.behavior_id):
					break
		return
	for id: StringName in world.behavior_ids():
		var action := world.definition_for(id)
		for rule: CDBehaviorTransition in action.transitions:
			if _bind_cut(action, rule, rule.target):
				break

func _bind_cut(action: CDBehaviorDef, rule: CDBehaviorTransition, target: StringName) -> bool:
	if rule.intent != &"attack" or target not in [&"light_follow", &"light_third"]:
		return false
	combo_windows[action.behavior_id] = action.find_window(rule.window_id)
	next_cuts[action.behavior_id] = "下劈" if target == &"light_follow" else "斜斩"
	return true

var play: Dictionary
var opponent: Dictionary
var arena_label: Label
var feedback: Label
var controls: Label
var assists: Label
var recording: Label
var page_open: bool = true

func _style() -> StyleBoxFlat:
	var style:=StyleBoxFlat.new()
	style.bg_color=INK
	style.set_corner_radius_all(4)
	style.content_margin_left=13
	style.content_margin_right=13
	style.content_margin_top=8
	style.content_margin_bottom=9
	return style

func _panel(parent:Control, left:float, right:float, top:float, bottom:float) -> PanelContainer:
	var panel:=PanelContainer.new()
	parent.add_child(panel)
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.offset_left=left
	panel.offset_top=top
	panel.offset_right=right
	panel.offset_bottom=bottom
	panel.add_theme_stylebox_override("panel",_style())
	panel.mouse_filter=Control.MOUSE_FILTER_IGNORE
	return panel

func _label(parent:Control, txt:String, size:int, tint:Color) -> Label:
	var label:=Label.new()
	parent.add_child(label)
	label.text=txt
	label.add_theme_font_size_override("font_size",size)
	label.add_theme_color_override("font_color",tint)
	label.mouse_filter=Control.MOUSE_FILTER_IGNORE
	return label

func _bar(parent:Control, color:Color, height:int) -> ProgressBar:
	var bar:=ProgressBar.new()
	parent.add_child(bar)
	bar.show_percentage=false
	bar.max_value=100
	bar.value=100
	bar.custom_minimum_size=Vector2(0,height)
	var background:=StyleBoxFlat.new()
	background.bg_color=Color("#354247")
	var fill:=StyleBoxFlat.new()
	fill.bg_color=color
	bar.add_theme_stylebox_override("background",background)
	bar.add_theme_stylebox_override("fill",fill)
	return bar

func _card(root:Control, right:bool, name_text:String, accent:Color) -> Dictionary:
	var panel:=_panel(root,-273.0 if right else 22.0,-22.0 if right else 273.0,19,103)
	if right:
		panel.anchor_left=1
		panel.anchor_right=1
	var column:=VBoxContainer.new()
	column.add_theme_constant_override("separation",4)
	panel.add_child(column)
	var row:=HBoxContainer.new()
	column.add_child(row)
	var title:=_label(row,name_text,18,accent)
	title.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var state:=_label(row,"自由",14,WHITE)
	var hp:=_bar(column,accent,8)
	var stamina:=_bar(column,Color("#c3a777"),3)
	var amounts:=_label(column,"",12,MUTED)
	return {"state":state,"hp":hp,"stamina":stamina,"amounts":amounts}

func _ready() -> void:
	var root:=Control.new()
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter=Control.MOUSE_FILTER_IGNORE
	play=_card(root,false,"练习者",TEAL)
	opponent=_card(root,true,"陪练",AMBER)
	var middle:=_panel(root,-140,140,19,65)
	middle.anchor_left=.5
	middle.anchor_right=.5
	arena_label=_label(middle,"演武庭",16,WHITE)
	arena_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	var lower:=_panel(root,22,-22,-102,-17)
	lower.anchor_right=1
	lower.anchor_top=1
	lower.anchor_bottom=1
	var stack:=VBoxContainer.new()
	lower.add_child(stack)
	stack.add_theme_constant_override("separation",3)
	controls=_label(stack,"",16,WHITE)
	assists=_label(stack,"",13,MUTED)
	recording=_label(stack,"",12,TEAL)
	feedback=_label(root,"",19,WHITE)
	feedback.anchor_left=.5
	feedback.anchor_right=.5
	feedback.offset_left=-235
	feedback.offset_right=235
	feedback.offset_top=72
	feedback.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	feedback.add_theme_color_override("font_outline_color",Color("#172227"))
	feedback.add_theme_constant_override("outline_size",4)
	root.add_child(monitor)
	monitor.setup(_style())

func _update_card(card:Dictionary, state:Dictionary) -> void:
	if state.is_empty(): return
	card.state.text=NAMES.get(String(state.behavior),String(state.behavior))
	card.hp.value=state.health
	card.stamina.value=state.stamina
	card.amounts.text="生命 %d    精力 %d    行为帧 %02d%s" % [state.health,state.stamina,state.frame,"    顿帧" if state.freeze>0 else ""]

func refresh(states:Dictionary, mode:String, pad:bool, locked:bool, third:bool, debug:bool, rec:bool, paused:bool, msg:String, mouse_on_rival:bool, target_relative:bool) -> void:
	var player_state: Dictionary = states[&"player"]
	_update_card(play,player_state)
	_update_card(opponent,states.get(&"rival",{}))
	arena_label.text="演武庭    /    "+mode
	feedback.text=msg
	var window: CDBehaviorTrack = combo_windows.get(player_state.behavior)
	if window != null and player_state.frame >= window.start_frame and player_state.frame < window.end_frame:
		var next_cut := next_cuts[player_state.behavior]
		feedback.text = (msg+"    " if not msg.is_empty() else "") + ("X" if pad else "左键") + " 接" + next_cut
	var hint:String
	var utility:String
	if pad:
		hint="左摇杆 移动    右摇杆 瞄准    X 轻攻／空斩    Y 命中派生    LB 举盾    B 闪避    A 跳跃    R3 锁定"
		utility="RB 锁定移动方式    开始 复位    十字右 陪练    十字上 机位    十字下 判定    返回 提示    十字左 录制"
	else:
		hint="WASD 移动    鼠标 瞄准    左键 轻攻／空斩    E 命中派生    右键 举盾    Shift 闪避    空格 跳跃    Q 锁定"
		utility="V 锁定移动方式    R 复位    Tab 陪练    C 机位    F3 判定    F1 提示    F8 录制    F6 暂停    F7 单步"
	if _double_jump: hint = hint.replace("跳跃", "跳跃／二段跳")
	controls.text=hint if page_open else ("返回 显示操作" if pad else "F1 显示操作")
	assists.text=utility if page_open else ""
	assists.visible=page_open
	var aim_label := "自由瞄准"
	if locked:
		aim_label = "已锁定 · 沿敌我方向进退、绕行" if target_relative else "已锁定 · 按画面方向移动、闪避"
	elif mouse_on_rival:
		aim_label = "指向陪练"
	var tags:=PackedStringArray([aim_label,"跟随机位" if third else "斜俯视"])
	if player_state.has("variables") and not monitor.visible: tags.append("M 变量")
	if debug: tags.append("判定显示")
	if paused: tags.append("暂停")
	if rec: tags.append("● 正在录制")
	recording.text="   ·   ".join(tags)

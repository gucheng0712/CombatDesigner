extends CanvasLayer
const Monitor = preload("res://samples/phase2/variable_monitor.gd")
const ACCENT := Color("#80eada")
const GOLD := Color("#ffd59c")
const TEXT := Color("#eff6fa")
const MUTED := Color("#b9c8d2")
const NAMES := {"idle":"自由","sweep":"横扫","special":"突刺","launcher":"挑空","pursuit":"追击",
	"launched":"被挑空","air_first":"空中一刀","air_second":"空中二刀","air_delay":"停顿斩",
	"enemy_step":"踩敌","air_third":"空中三刀","dive_start":"下砸","air_slam":"下砸","hurt":"受击","stagger":"重受击",
	"dead":"倒地","land":"落地","air_land":"落地","dodge":"闪避","fall":"下落","jump":"跳跃","double_jump":"二段跳"}
const REASONS := {"target_grounded":"已落地","expired_lock":"原锁定失效","target_invalid":"目标失效",
	"required_hit":"未命中","different_target":"未命中此人","no_hit":"没有有效命中","out_of_range":"过远",
	"height_gap":"高差过大","occluded":"有遮挡","forced_hit":"被打断","entry_condition":"次数不足或空攻已封锁",
	"insufficient_stamina":"精力不足","window_closed":"窗口关闭","obstructed":"遮挡停止辅助","assist_range":"超出辅助范围"}
# Draw brief contact cues in projected world space. Lifetime follows world
# steps, so pausing or single stepping also pauses the flash.
class ContactFlash extends Control:
	var bursts: Dictionary = {}

	func flash(id: StringName, point: Vector3, step: int, blocked: bool, heavy: bool) -> void:
		bursts[id] = {"point":point, "start":step, "blocked":blocked, "heavy":heavy}

	func update_points(camera: Camera3D, step: int) -> void:
		if bursts.is_empty(): return
		for id: StringName in bursts.keys():
			var effect: Dictionary = bursts[id]
			effect.age = step - effect.start
			if effect.age >= 13 or camera.is_position_behind(effect.point):
				bursts.erase(id)
			else:
				effect.pixel = camera.unproject_position(effect.point)
		queue_redraw()

	func _draw() -> void:
		var scale_factor := clampf(size.y / 648.0, 0.8, 2.0)
		for effect: Dictionary in bursts.values():
			var p: Vector2 = effect.pixel
			var t := float(effect.age) / 13.0
			var color := Color("#76edff") if effect.blocked else Color("#ffc060")
			color.a = 1.0 - t * t
			var radius := scale_factor * (34.0 if effect.heavy else 25.0)
			var spread := 1.0 - pow(1.0 - t, 3)
			if effect.blocked:
				draw_arc(p, radius * (0.5 + spread), 0.0, TAU, 36, color, 3.0*scale_factor*(1.0-t), true)
			for i in 9:
				var axis := Vector2.RIGHT.rotated(i * TAU / 9.0 + 0.3)
				var tip := p + axis * radius * (0.55 + spread) * (1.0 if i%2 else 0.76)
				var start := tip - axis * radius * 0.6 * (1.0-t)
				draw_line(start, tip, color, 2.4*scale_factor*(1.0-t), true)
			if t < 0.4:
				draw_circle(p, 6.0 * scale_factor * (1.0-t*2.5), Color.WHITE, true, -1, true)

var impacts := ContactFlash.new()
var monitor := Monitor.new()
var cards: Array[Label] = []
var title: Label
var stats: Label
var hint: Label
var footer: Label

func _box(parent: Control) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color=Color("#101d29e8")
	style.set_corner_radius_all(8)
	style.content_margin_left=15
	style.content_margin_right=15
	style.content_margin_top=8
	style.content_margin_bottom=8
	panel.add_theme_stylebox_override("panel",style)
	parent.add_child(panel)
	var stack := VBoxContainer.new()
	panel.add_child(stack)
	return stack

func _line(parent: Control,size: int,tint: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size",size)
	label.add_theme_color_override("font_color",tint)
	label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	parent.add_child(label)
	return label

func _ready() -> void:
	var base := Control.new()
	add_child(base)
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base.add_child(impacts)
	impacts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	impacts.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var top := HBoxContainer.new()
	base.add_child(top)
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.offset_left=18
	top.offset_right=-18
	top.offset_top=16
	top.add_theme_constant_override("separation",9)
	for i in 3:
		cards.append(_line(_box(top),16,ACCENT if i==0 else GOLD))
	var bottom := VBoxContainer.new()
	base.add_child(bottom)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.grow_vertical=Control.GROW_DIRECTION_BEGIN
	bottom.offset_left=18
	bottom.offset_right=-18
	bottom.offset_bottom=-15
	var box := _box(bottom)
	title=_line(box,17,ACCENT)
	stats=_line(box,15,TEXT)
	hint=_line(box,15,GOLD)
	footer=_line(box,13,MUTED)
	base.add_child(monitor)
	var style := StyleBoxFlat.new()
	style.bg_color=Color("#101d29f2")
	style.set_content_margin_all(12)
	style.set_corner_radius_all(8)
	monitor.setup(style)

func refresh(lab: Node, states: Dictionary) -> void:
	var ids: Array = lab.ids()
	for i in 3:
		if i >= ids.size():
			cards[i].text="离场"
			continue
		var id: StringName = ids[i]
		var state: Dictionary = states[id]
		var node: StringName = lab.world.node_for(id)
		var name_text: String = lab.display(id)
		if i>0: name_text += "   "+lab.MODES[lab.modes[id]]
		var status: String = NAMES.get(node,node)
		if lab.guarding(id, node):
			status = "挡击" if lab.views[id].animation_state().clip == &"Block_Hit" else "举盾"
		cards[i].text = "%s%s     %s · %d 帧\n生命 %d     精力 %d     命中 %d" % [
				"◎ " if id == lab.locked else "",name_text,status,state.frame,
				state.health,state.stamina,lab.counts.get(id,0) if i>0 else lab.segments.size()]
	var pause := ("暂停 · 实机" if lab.capture_input else "暂停") if lab.world.paused else ("半速" if lab.slow else "原速")
	title.text = "三人试验场    %02d / %02d    %s      ·      %s   W%d" % [lab.preset+1,lab.PRESETS.size(),lab.PRESETS[lab.preset],pause,lab.world.world_step]
	if lab.preset in [1,2]:
		title.text+="    ·    F1 返回练习    【回退测试】" if lab.fallback_demo else "    ·    F1 回退测试"
	stats.text="手动锁定  %s     上次接触  %s     派生依据  %s     行动对象  %s     %s" % [lab.display(lab.locked),lab.last_contact,lab.credit,lab.display(lab.chosen),REASONS.get(lab.reason,lab.reason)]
	hint.text=lab.hint()
	footer.text="G 返回    Tab 预设    R 复位    1 / 2 陪练    Q 锁定    滚轮切换    C 机位    T 半速    F3 判定    F6 暂停    F2 实机    F7 单步    F8 战报    M / N 变量"
	if monitor.visible:
		monitor.refresh(lab.world,states,lab.config)
		monitor.title.text="变量  ·  "+lab.display(monitor.actor_id)+"    W%d" % lab.world.world_step

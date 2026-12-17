extends Control
const Match = preload("flow_match.gd")
const INK := Color("10262b")
const MILK := Color("fff8e8")
const SKILLS := [&"dash",&"pull",&"storm",&"rise",&"burst"]
const KEYS := ["1","2","E","F","3"]
var finish_age := 0
var game: Match
var tips := true
var practice_notice := -1
var watch := false
var auto_aim := true
var last_key: StringName
var pressed_at := -100
var _damage: Array[Dictionary] = []
var _recent_hits := {}
var _camera_level := 2
var _zoom_test := false
var _camera_notice := -1
var _accent := Color("67ffe8")
var _time := 0
var _font: Font
var _heavy: FontVariation

const PRACTICE := ["单靶", "八靶", "迎击"]
const INPUT_LABELS := {
	&"attack":"左键", &"guard":"右键", &"dodge":"Shift", &"jump":"空格",
	&"dash":"1", &"pull":"2", &"storm":"E", &"rise":"F", &"burst":"3",
}
const AIR := [&"chase", &"air1", &"air2", &"air3", &"step", &"double_jump", &"jump", &"fall"]
const PANEL := Color(INK, .87)
var _history: Array[Dictionary] = []

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_font = ThemeDB.fallback_font
	_heavy = FontVariation.new()
	_heavy.base_font = _font
	_heavy.variation_embolden = 0.9

func _txt(s: String, p: Vector2, fs: int, color := MILK, centered := false, strong := false, outline := 4) -> void:
	var font: Font = _heavy if strong else _font
	if centered:p.x-=font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x*.5
	draw_string_outline(font,p.round(),s,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,outline,Color(INK,color.a*.9))
	draw_string(font,p.round(),s,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,color)

func _tile(p: Vector2, w: float, h: float, ink: Color) -> void:
	var points := PackedVector2Array([p+Vector2(7,0),p+Vector2(w,0),p+Vector2(w-7,h),p+Vector2(0,h)])
	draw_colored_polygon(points,ink)

func _glyph(p: Vector2, idx: int, c: Color) -> void:
	for i in 3:
		var x := (i-1)*5.0
		match idx:
			0:
				var q := p+Vector2(x,0)
				draw_colored_polygon(PackedVector2Array([q+Vector2(-9,8),q+Vector2(4,-6),q+Vector2(8,-8),q+Vector2(4,-2)]),c)
			1:
				draw_arc(p,4+i*3,i*2.0,i*2.0+4.2,22,c,1.8,true)
			2:
				var axis := Vector2.from_angle(i*PI/3.0-0.5)*11
				draw_line(p+axis,p-axis,c,1.7,true)
			3:
				draw_polyline(PackedVector2Array([p+Vector2(-7,x+4),p+Vector2(0,x-2),p+Vector2(7,x+4)]),c,1.8,true)
			4:
				var axis := Vector2.from_angle(i*PI/3.0)*12
				draw_colored_polygon(PackedVector2Array([p-axis,p+axis.orthogonal()*.18,p+axis,p-axis.orthogonal()*.18]),c)

func reset() -> void:
	finish_age = 0
	practice_notice = -1
	_damage.clear()
	_recent_hits.clear()
	_camera_notice = -1
	pressed_at=-100
	_time=0
	queue_redraw()
	_history.clear()

func camera_setting(level: int, zoom_test: bool) -> void:
	_camera_level = level
	_zoom_test = zoom_test
	_camera_notice = _time + 100
	queue_redraw()

func key(value: StringName) -> void:
	last_key=value
	pressed_at=game.world.world_step
	if INPUT_LABELS.has(value):
		_history.append({"at": pressed_at, "label": INPUT_LABELS[value]})
		if _history.size() > 5:
			_history.pop_front()

func tick() -> void:
	_time=game.world.world_step
	while not _damage.is_empty() and _time-_damage.front().at>27:_damage.pop_front()
	for e: Dictionary in game.report.events:
		if e.kind!="hit":continue
		var i := game.targets.find(e.actor)
		if i >= 0 and game.drill == 1 and not game.training.infinite_golem_health:
			_recent_hits[e.actor] = [_time,e.damage]
		# Replace the previous popup on rapid hits. Scoring still uses all contacts.
		for at in range(_damage.size()-1,-1,-1):
			if _damage[at].i==i:
				_damage.remove_at(at)
				break
		_damage.append({"at":_time,"i":i,"damage":e.damage,"place":game.pos(e.actor)+Vector3.UP*1.5})
	queue_redraw()
	while not _history.is_empty() and _time - _history[0].at >= 150:
		_history.pop_front()

func _draw() -> void:
	if not game or game.report.is_empty():
		return
	var zoom := minf(size.x / 1280., size.y / 720.)
	if zoom <= 0.:
		return
	var extent := size / zoom
	draw_set_transform(Vector2.ZERO, 0., Vector2.ONE * zoom)
	if game.duel and not game.duel.result.is_empty():
		if finish_age >= 48:
			_finish(extent)
		elif finish_age < 27 and get_viewport().get_camera_3d():
			_contacts(get_viewport().get_camera_3d(), zoom)
		return
	if tips:
		var hp := game.world.values.health(Match.HERO)
		var gauge := game.world.values.stamina(Match.HERO)
		var remaining := game.alive()
		_status(extent, hp, gauge, remaining)
		_controls(extent)
		var center := Vector2(extent.x * .5, extent.y - 50.)
		_shortcuts(center, gauge)
		_prompt(center - Vector2(0, 63), hp, remaining, gauge)
	if game.combo > 0:
		_chain(Vector2(extent.x - 104, extent.y * .43))
	var camera := get_viewport().get_camera_3d()
	if camera:
		_contacts(camera, zoom)
	if _time < _camera_notice:
		var label: String = "镜头冲击  " + ["关闭","低","标准"][_camera_level]
		if _zoom_test:label += "    /    回锋推近" + ("开启" if _camera_level == 2 else "仅标准档生效")
		_tile(Vector2(extent.x*.5-180,extent.y-202),360,38,PANEL)
		_txt(label,Vector2(extent.x*.5,extent.y-176),16,_accent,true,true,1)

func _finish(extent: Vector2) -> void:
	var center := Vector2(extent.x * .5, extent.y * .3)
	var won := game.duel.result == &"win"
	var accent := _accent if won else Color("ffc17e")
	var label: String = {&"win":"胜利", &"draw":"同归于尽", &"loss":"落败"}[game.duel.result]
	_tile(center - Vector2(181, 72), 362, 138, PANEL)
	_tile(center - Vector2(164, 72), 328, 3, accent)
	_txt("精英对决    /    %.1f 秒" % (game.world.world_step / 60.0), center - Vector2(0, 39), 15, MILK, true)
	_txt(label, center + Vector2(0, 7), 36, accent, true, true)
	_txt("R  再战      B  返回训练", center + Vector2(0, 44), 17, MILK, true)


func _duel_prompt() -> String:
	if practice_notice > _time:return "无限生命仅限训练"
	if _time - game.block_step < 18:
		if game.duel.cue == &"flurry" and game.duel.frame < game.duel.segment.start_frame:
			return "挡住第一拳    ·    按住防第二拳"
		return "普通格挡    ·    未触发反击"
	if game.duel.cue.is_empty():return ""
	var name_text: String = Match.Duel.NAMES[game.duel.cue]
	if game.duel.cue == &"flurry":
		name_text = "连拳  2 / 2" if game.duel.segment_from > 0 else "连拳  1 / 2"
	var left := game.duel.segment.start_frame - game.duel.frame
	var guard := game.config.graph.node_for(&"guard")
	if game.duel.frame >= game.duel.segment.end_frame:
		return "收势    ·    靠近后 F 挑空" if game.duel.cue in [&"crush",&"leap"] else "收势    ·    左键抢攻"
	if game.action == &"dodge":return ""
	if left <= 0:return name_text
	if game.action == &"guard_hold":return name_text + "    ·    持续格挡"
	if game.action == &"guard":return name_text + "    ·    架招中"
	if guard and left <= guard.definition.frame_count:
		var evade := "  /  Shift 侧滑" if game.duel.dodge_ready(game.config) else ""
		return name_text + "    ·    右键弹反" + evade
	match game.duel.cue:
		&"sweep":return "横扫    ·    后撤离开弧线"
		&"leap":return "跳砸    ·    起跳后离开落点"
		&"flurry":return name_text + "    ·    连续防守"
		&"crush":return "蓄势重击    ·    等待落臂"
	return "直撞    ·    抬肩蓄势"


func _status(extent: Vector2, hp: int, gauge: int, remaining: int) -> void:
	_tile(Vector2(21, 20), 256, 72, PANEL)
	_tile(Vector2(21, 20), 11, 72, _accent)
	_txt("单手剑剑士", Vector2(46, 46), 18, MILK, false, true, 1)
	_txt("%d / 100" % hp, Vector2(220, 46), 15, MILK, true)
	_tile(Vector2(45, 55), 212, 8, Color("564c53"))
	if hp > 0:
		_tile(Vector2(45, 55), maxf(8., hp * 2.12), 8, Color("8befb1"))
	for j in Match.CHARGE:
		_tile(Vector2(43 + 42 * j, 70), 43, 8, _accent if j < gauge else Color("54656b"))
	var center := Vector2(extent.x * .5, 20)
	_tile(center - Vector2(176, 0), 352, 46, PANEL)
	var status := "精英对决    /    B 或 Tab 返回训练"
	if not game.duel:status = "演武庭    /    %s    ·    Tab 切换练习" % PRACTICE[game.drill]
	if game.lineup:status="反击列阵    /    T 重排    ·    Tab 返回"
	if watch:status = "连招演示中    ·    按战斗键接管"
	_txt(status, center + Vector2(0, 29), 17, _accent if watch else MILK, true, true, 1)
	if not watch and not game.duel:
		_txt("T  反击列阵       B  精英对决",center+Vector2(0,70),16,MILK,true)
		if game.trial_opening.is_empty():
			_txt("指定起手    4 横扫    5 跳砸    6 连拳",center+Vector2(0,94),15,MILK,true)
	elif game.duel and not game.practice_opening.is_empty():
		_txt("%s开局     R 重练" % Match.Duel.NAMES[game.practice_opening],center+Vector2(0,70),16,MILK,true)
	elif game.duel and not game.trial_opening.is_empty():
		var replay := "G  固定架招     Shift + G  晚 6 帧"
		if game.trial_opening in [&"leap",&"sweep"]:replay = "G  弹反     Shift + G  后撤"
		if game.trial_opening == &"flurry":replay = "G  弹反首拳     Shift + G  先挡后反"
		_txt(replay, center+Vector2(0,70),16,MILK,true)
	var x := extent.x - 277.
	var hp_left := game.world.values.health(game.target) if not game.target.is_empty() else 0
	var unlimited := game.training.infinite_golem_health and not game.duel
	var orange := Color("ffbd78")
	_tile(Vector2(x,20),256,72,PANEL)
	_tile(Vector2(x+245,20),11,72,orange)
	_txt("精英魔像" if game.duel else "训练魔像", Vector2(x+21,46),18,MILK,false,true,1)
	var life_text := "无限生命" if unlimited else "%d / %d" % [hp_left,game.target_health]
	_txt(life_text,Vector2(x+186,46),15,_accent if unlimited else MILK,true)
	_tile(Vector2(x+20,55),212,8,Color("564c53"))
	if unlimited:
		_tile(Vector2(x+20,55),212,8,_accent)
	elif hp_left>0:
		_tile(Vector2(x+20,55),maxf(8.,212.*hp_left/game.target_health),8,orange)
	if game.duel:
		var cue := game.duel.cue
		if not cue.is_empty():
			var first := game.duel.segment.start_frame
			var start := game.duel.segment_from
			_tile(Vector2(x+20,71),212,5,Color("564c53"))
			_tile(Vector2(x+20,71),212*clampf(float(game.duel.frame+1-start)/maxi(1,first-start),0,1),5,orange)
		else:
			_txt("一对一    ·    正常生命", Vector2(x+21,83),14,orange)
		return
	_txt("剩余 %d" % remaining,Vector2(x+21,83),14,orange)
	_txt("H  恢复扣血" if unlimited else "H  无限生命",Vector2(x+186,83),14,MILK,true)

func _controls(extent: Vector2) -> void:
	var p := Vector2(28, extent.y - 65)
	# These are presses, not a promise that the corresponding move was accepted.
	if _history.is_empty():
		_txt("WASD  移动      空格  跳跃", p, 16)
	else:
		for i in _history.size():
			var item := _history[i]
			var active: bool = i == _history.size() - 1 and _time - item.at < 22
			var opacity := 1. - smoothstep(111, 150, _time - item.at)
			var w := 38. if item.label.length() == 1 else 59.
			_tile(p - Vector2(1, 23), w, 33, Color(_accent if active else INK, .92 * opacity))
			_txt(item.label, p + Vector2(w * .5 - 1, 0), 16, Color(INK if active else MILK, opacity), true, true, 0)
			p.x += w + 3
	_txt("Shift  滑步      右键  弹反 / 长按格挡", Vector2(28, extent.y - 29), 16)
	var corner := Vector2(extent.x - 159, extent.y - 62)
	_txt("F2  镜头" + ["关闭","低","标准"][_camera_level] + "    F3  回锋推近" + ("开" if _zoom_test else "关"),
			corner - Vector2(0,30),14,_accent,true)
	_txt("Q  自动选敌" if auto_aim else "Q  鼠标选敌", corner, 16, MILK, true)
	_txt("P  演示     R  重置     F1  隐藏", corner + Vector2(0, 32), 15, MILK, true)

func _shortcuts(base: Vector2, gauge: int) -> void:
	if game.action in AIR:
		_air_shortcuts(base)
		return
	var follow := game.can_follow
	var retrace := game.action == &"burst" and game.frame >= 16
	var labels := ["突进", "聚怪", "剪浪", "挑空", "回锋" if retrace else "终结"]
	if follow:
		labels[2] = "追击"
		labels[3] = "追击"
	_tile(base - Vector2(246, 29), 492, 57, PANEL)
	for i in SKILLS.size():
		var p := base + Vector2((i - 2) * 94, 0)
		var active: bool = game.action == SKILLS[i] or (i == 2 and game.action in [&"chase", &"plunge"])
		var c := _accent if active or (last_key == SKILLS[i] and _time - pressed_at < 10) else MILK
		if follow and i in [2, 3]:
			c = _accent
		if game.spent(SKILLS[i]) and not active and not (i == 3 and follow):
			c = Color("a5b2b8")
			labels[i] = "已用"
		if i == 4:
			c = _accent if gauge >= Match.CHARGE or retrace or active else Color("939fa6")
		if active:
			_tile(p - Vector2(45, 24), 90, 47, Color(_accent, .23))
		_glyph(p - Vector2(22, 0), i, c)
		_txt(KEYS[i], p + Vector2(13, -3), 17, c, true, true, 1)
		_txt(labels[i], p + Vector2(13, 17), 15, c, true, false, 1)

func _air_shortcuts(base: Vector2) -> void:
	var step: bool = game.get("can_step")
	var count := int(game.world.variable_value(Match.HERO, &"air_steps_left" if step else &"air_jumps_left", 0))
	var labels := ["空中连斩", "踩敌" if step else "二段跳", "下砸"]
	var keys := ["左键", "空格", "E"]
	var available := [not game.get("air_chain_spent"), count > 0, true]
	_tile(base - Vector2(246, 29), 492, 57, PANEL)
	for i in 3:
		var p := base + Vector2((i - 1) * 148, 0)
		var c := MILK if available[i] else Color("939fa6")
		if i == 1 and step:
			c = _accent
		_glyph(p - Vector2(39, 0), [0, 3, 4][i], c)
		_txt(keys[i], p + Vector2(14, -3), 16, c, true, true, 1)
		_txt(labels[i], p + Vector2(14, 17), 15, c, true, false, 1)

func _prompt(p: Vector2, hp: int, remaining: int, gauge: int) -> void:
	var hint := ""
	var launcher := "本轮已挑空    ·    断连后恢复" if game.spent(&"rise") else "长按 F 挑空追击"
	var urgent := false
	if hp <= 0 or remaining == 0:
		hint = ("倒地" if hp <= 0 else "清场完成") + "     R  重练"
	elif game.counter_end > _time:
		hint = "弹反成功    ·    左键反击"
		urgent = true
	elif game.action in [&"counter",&"idle"] and game.push.in_rebound(game.counter_target):
		hint = "回弹    ·    左键接斩    /    F 或 E 追击" if game.can_follow else "撞墙回弹    ·    左键接斩"
		urgent = true
	elif game.can_follow:
		hint = "目标浮空    ·    按 F 或 E 追击"
		urgent = true
	elif game.duel:
		hint = _duel_prompt()
		urgent = hint.contains("弹反")
		if hint.is_empty() and game.action == &"burst":
			hint = "再按 3    ·    回斩"
		elif hint.is_empty() and game.can_step and game.air_chain_spent:
			hint = "空格踩敌    /    E 下砸"
	elif game.action == &"cut2":
		_beat(p)
		return
	else:
		match game.action:
			&"cut1": hint = "左键接第二刀    ·    第二刀后稍停"
			&"rise":
				if game.frame < 12: hint = "长按 F 可自动追击"
			&"burst":
				if game.frame >= 16:
					hint = "再按 3 回锋    ·    不按则留在落点"
					urgent = true
			&"guard": hint = "高韧性    ·    按住格挡" if not game.duel and game.golem_resists_parry else "弹反    ·    按住转为格挡"
			&"guard_hold":
				hint = "挡住了    ·    继续按住可格挡" if _time-game.block_step<20 else "持续格挡    ·    松开右键解除"
			&"plunge":
				if not game._pending_bounces.is_empty() and not game._chase_spent: hint = "落潮    ·    反弹后可追击"
			&"dodge": hint = "滑步中按方向转弯    ·    左键接斩"
			&"dash", &"pull": hint = "左键起手    ·    " + launcher if not game.spent(&"rise") else launcher
			&"counter": hint = "逆刃    ·    击退沿途目标，撞墙回弹"
			&"cut3", &"break_cut", &"storm":
				hint = "3  终结技就绪" if gauge >= Match.CHARGE else launcher
			&"idle":
				if game.drill == 2:
					hint = "高韧性    ·    按住右键格挡" if game.golem_resists_parry else "看到「弹反」按右键    ·    成功后左键反击"
				elif gauge >= Match.CHARGE:
					hint = "3  终结技就绪" if game.spent(&"rise") else "3  终结技就绪    ·    " + launcher
				else:
					hint = "左键三连    ·    第二刀后稍停再点左键破浪"
			_:
				if game.action in AIR:
					if not game.get("air_chain_spent"):
						hint = "左键空中三连    ·    第三刀后踩敌续连"
					elif game.get("can_step"):
						hint = "空格踩敌续连    ·    E 下砸"
						urgent = true
					elif game.world.variable_value(Match.HERO, &"air_steps_left", 0) > 0:
						hint = "靠近敌人按空格踩敌    ·    E 下砸"
					else:
						hint = "踩敌次数用尽    ·    E 下砸"
	if hint.is_empty():
		return
	_tile(p - Vector2(221, 21), 442, 42, _accent if urgent else PANEL)
	_txt(hint, p + Vector2(0, 6), 18, INK if urgent else MILK, true, true, 0)

func _beat(p: Vector2) -> void:
	var cut := game.world.definition_for_node(Match.HERO, &"cut2")
	var window := cut.find_window(&"delay")
	if not window:
		return
	var start := window.start_frame
	var length := window.end_frame
	var ready_now := game.frame >= start and game.frame < length
	_tile(p - Vector2(221, 28), 442, 51, _accent if ready_now else PANEL)
	var hint := "现在点左键  ·  破浪" if ready_now else "连点接第三刀    ·    稍停出破浪"
	_txt(hint, p + Vector2(0, 1), 20 if ready_now else 18, INK if ready_now else MILK, true, true, 0)
	# Use the currently playing action frame. Hit stop pauses this marker too.
	var a := p + Vector2(-188, 12)
	var b := p + Vector2(188, 12)
	var split := a.lerp(b, float(start) / length)
	var mark := a.lerp(b, float(game.frame) / length)
	draw_line(a, split, Color(INK if ready_now else MILK, .38), 4)
	draw_line(split, b, INK if ready_now else _accent, 4)
	draw_circle(mark, 5, MILK, true, -1, true)

func _chain(p: Vector2) -> void:
	var age := _time - game.last_hit
	_tile(p - Vector2(78, 64), 156, 114, Color(INK, .75))
	var count := str(game.combo)
	var fs := 51 if count.length() < 3 else 40
	_txt(count, p + Vector2(-18, -3), fs + roundi(7 * (1. - smoothstep(0, 9, age))), _accent, true, true, 3)
	_txt("连击", p + Vector2(45, -7), 16, MILK, true, true, 2)
	_txt("变化    %02d" % game.combo_moves.size(), p + Vector2(0, 24), 16, MILK, true, true, 1)
	if game.can_follow:return
	var a := p + Vector2(-55, 37)
	draw_line(a, a + Vector2(110, 0), Color(MILK, .2), 3)
	draw_line(a, a + Vector2(110 * clampf(1. - float(age) / Match.COMBO_TIME, 0., 1.), 0), _accent, 3)

func _stagger_meter(id: StringName, mark: Vector2) -> void:
	_txt("失衡",mark-Vector2(0,9),17,_accent,true,true)
	if game.counter_target==id and game.counter_end>_time:
		var left := float(game.counter_end-_time)/Match.COUNTER_STEPS
		draw_line(mark-Vector2(36,0),mark+Vector2(36,0),INK,8)
		draw_line(mark-Vector2(36,0),mark+Vector2(72*left-36,0),_accent,5)


func _target_bars(camera: Camera3D, zoom: float) -> void:
	# The loss segment catches up after the initial flash. Bars follow the
	# moving targets, while floating numbers stay at the point of impact.
	for id: StringName in _recent_hits:
		var hit: Array = _recent_hits[id]
		var age: int = _time - hit[0]
		if age >= 55:continue
		var hp := game.world.values.health(id)
		if hp <= 0:continue
		var alpha := 1. - smoothstep(34,55,age)
		var anchor := camera.unproject_position(game.pos(id)+Vector3.UP*2.02) / zoom
		var left := (anchor - Vector2(24,5)).round()
		var scale_x := 48. / game.target_health
		var trail := minf(48.,scale_x*(hp+float(hit[1])*(1.-smoothstep(6,22,age))))
		draw_rect(Rect2(left-Vector2.ONE,Vector2(50,6)), Color(INK,.91*alpha))
		draw_rect(Rect2(left,Vector2(trail,4)),Color(MILK,alpha))
		draw_rect(Rect2(left,Vector2(scale_x*hp,4)),Color(Color("ff9958"),alpha))


func _contacts(camera: Camera3D, zoom: float) -> void:
	var bars := tips and game.drill == 1 and not game.training.infinite_golem_health
	if bars:_target_bars(camera,zoom)
	var printed: Array[Vector2] = []
	for row in _damage:
		var age: int = _time + finish_age - row.at
		var p := camera.unproject_position(row.place) / zoom
		if bars:p.y -= 28
		p += Vector2((row.i % 3 - 1) * (9 + age * .59), -age * 1.4 - 9 * (row.i % 2))
		for other in printed:
			if absf(p.x - other.x) < 28 and absf(p.y - other.y) < 21:
				p.y = other.y - 22
		printed.append(p)
		var col := Color("ff9477") if row.i < 0 else (Color("ffe194") if row.damage >= 18 else MILK)
		col.a = 1. - smoothstep(12, 26, age)
		_txt(str(row.damage), p, 21 if row.damage >= 18 else 15, col, true, true, 3)
	if game.duel:
		if tips and game.world.node_for(Match.Duel.ID) == &"stagger":
			var mark := camera.unproject_position(game.pos(Match.Duel.ID) + Vector3.UP*2.25) / zoom
			_stagger_meter(Match.Duel.ID, mark)
		return
	if game.drill != 2:
		return
	for id in game.targets:
		var actor: Dictionary = game.report.actors[id]
		if actor.behavior == &"stagger":
			var mark := camera.unproject_position(game.pos(id) + Vector3.UP * 2.1) / zoom
			_stagger_meter(id, mark)
			continue
		if actor.behavior != &"cut1" or actor.frame > 42:
			continue
		var p := camera.unproject_position(game.pos(id) + Vector3.UP * 2.1) / zoom
		draw_line(p - Vector2(36, 0), p + Vector2(36, 0), INK, 8)
		draw_line(p - Vector2(36, 0), p + Vector2(72 * actor.frame / 42. - 36, 0), Color("ff9962"), 5)
		var prompt := "蓄势"
		var guard := game.config.graph.node_for(&"guard")
		if guard and actor.frame >= 43-guard.definition.frame_count:
			if game.action==&"guard_hold":
				prompt = "格挡中"
			elif game.action==&"guard":
				prompt = "架招中"
			else:
				prompt = "右键格挡" if game.golem_resists_parry else "右键弹反"
		_txt(prompt, p - Vector2(0, 9), 16, Color("ffba78"), true, true)

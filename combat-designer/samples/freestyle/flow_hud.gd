extends Control
const MageHud = preload("mage_hud.gd")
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
var editor_test := false
var auto_aim := true
var last_key: StringName
var last_axes := Vector3.ZERO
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
	&"stealth":"1", &"substitute":"2", &"launch":"F",
}
const AIR := [&"chase", &"air1", &"air2", &"air3", &"step", &"double_jump", &"jump", &"fall"]
const PANEL := Color(INK, .87)
var _history: Array[Dictionary] = []
const ICE := Color("88f6ff")
const ROSE := Color("ff9ac3")
const VIOLET := Color("221d38e8")
const MUTED := Color("a4a2b2")
const ASSASSIN_KEYS := {
	&"stealth":"1", &"substitute":"2", &"whirl":"1", &"backstab":"左键",
	&"knife1":"左键", &"knife2":"左键", &"knife3":"左键", &"launch":"F",
	&"kick1":"F", &"kick2":"自动", &"kick3":"自动", &"grab":"左键",
}
const CONTROL_NAMES := {
	&"stun":"眩晕", &"paralyzed":"瘫痪", &"launched":"浮空",
	&"grabbed":"被抓", &"down":"倒地",
}
var _moves: Array[Dictionary] = []
var _air_damage := 0
var _combo_damage := 0
var _can_kick := false
var _can_grab := false
var _costs: Dictionary[StringName, int] = {}
var _notice := ""
var _notice_until := -1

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
	_notice_until = -1
	_accent = ICE if game.is_assassin() else Color("67ffe8")
	_heavy.variation_embolden = .42 if game.is_assassin() else .9
	_air_damage = 0
	_combo_damage = 0
	_can_kick = false
	_can_grab = false
	_costs.clear()
	if game.is_assassin():
		for node: CDBehaviorNode in game.config.graph.nodes:
			for rule: CDBehaviorTransition in node.rules:
				_costs[rule.intent] = rule.cost
	_moves.clear()
	_damage.clear()
	_recent_hits.clear()
	_camera_notice = -1
	pressed_at=-100
	_time=0
	queue_redraw()
	_history.clear()

func notice(message: String, steps := 90) -> void:
	_notice = message
	_notice_until = _time + steps
	queue_redraw()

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
		if _history.size() > (7 if game.is_assassin() else 5):
			_history.pop_front()

func tick() -> void:
	_time=game.world.world_step
	if game.is_assassin():
		_record_moves()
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
	if (game.is_assassin() or game.mage) and not tips and game.outcome().is_empty():
		return
	var extent := size / zoom
	draw_set_transform(Vector2.ZERO, 0., Vector2.ONE * zoom)
	if not game.outcome().is_empty():
		if finish_age >= 48:
			_finish(extent)
		elif finish_age < 27 and get_viewport().get_camera_3d():
			_contacts(get_viewport().get_camera_3d(), zoom)
		return
	if game.mage:
		MageHud.paint(self,extent)
	elif tips:
		var hp := game.world.values.health(Match.HERO)
		var gauge := game.world.values.stamina(Match.HERO)
		var remaining := game.alive()
		_status(extent, hp, gauge, remaining)
		_controls(extent)
		var center := Vector2(extent.x * .5, extent.y - 50.)
		if game.is_assassin():
			_assassin_panel(center, gauge, hp, remaining)
		else:
			_shortcuts(center, gauge)
			_prompt(center - Vector2(0, 63), hp, remaining, gauge)
	if game.combo > 0:
		_chain(Vector2(extent.x - 104, extent.y * .43))
	var camera := get_viewport().get_camera_3d()
	if camera:
		_contacts(camera, zoom)
	if _time < _notice_until:
		_tile(Vector2(extent.x*.5-220,extent.y-202),440,38,PANEL)
		_txt(_notice,Vector2(extent.x*.5,extent.y-176),16,_accent,true,true,1)
	elif _time < _camera_notice:
		var label: String = "镜头冲击  " + ["关闭","低","标准"][_camera_level]
		if _zoom_test and not game.is_assassin():label += "    /    回锋推近" + ("开启" if _camera_level == 2 else "仅标准档生效")
		_tile(Vector2(extent.x*.5-180,extent.y-202),360,38,PANEL)
		_txt(label,Vector2(extent.x*.5,extent.y-176),16,_accent,true,true,1)

func _finish(extent: Vector2) -> void:
	var center := Vector2(extent.x * .5, extent.y * .3)
	var won := game.outcome() == &"win"
	var accent := _accent if won else Color("ffc17e")
	var label: String = {&"win":"胜利", &"draw":"同归于尽", &"loss":"落败"}[game.outcome()]
	_tile(center - Vector2(181, 72), 362, 138, PANEL)
	_tile(center - Vector2(164, 72), 328, 3, accent)
	_txt("%s    /    %.1f 秒" % [encounter_title() if game.encounter else "精英对决", game.world.world_step / 60.0], center - Vector2(0, 39), 15, MILK, true)
	_txt(label, center + Vector2(0, 7), 36, accent, true, true)
	_txt("R  再战      Tab  返回训练" if game.encounter else "R  再战      B  返回训练", center + Vector2(0, 44), 17, MILK, true)


func threat_hint() -> String:
	var hint := ""
	var source := ""
	var soonest := 10000
	for id: StringName in game.encounter.cues:
		var cue: Dictionary = game.encounter.cues[id]
		if cue.get("preparing",false):continue
		var left: int = cue.first - cue.frame
		if left >= soonest or (left<0 and cue.move!=&"bell"):continue
		soonest = left
		if game.targets.size()>1:
			source = "领队" if id==&"captain" else game.enemy_label(id)
		if cue.move == &"bell":
			if cue.locked:hint = "落钟 · 出圈"
			elif id == Match.Posture.ID and game._step < game.boss.recovery_end:
				hint = "悬钟 · 抗控，准备出圈"
			else:hint = "落钟 · 可打断"
		elif cue.move in [&"ram",&"punch",&"flurry"]:
			hint = {&"ram":"肩撞",&"punch":"直拳",&"flurry":"连拳"}[cue.move] + (" · 替身" if game.assassin else " · 可招架")
		elif cue.move==&"sweep":hint="横扫 · 闪避" if game.assassin else "横扫 · 可招架"
		elif cue.move==&"leap":hint="跳砸 · 离开落点"
		else:hint="碎地 · 侧移"
	return hint if source.is_empty() else source + "  " + hint

func encounter_title() -> String:
	return {Match.MIXED:"钟庭  1v2",Match.SQUAD:"领阵  1v3",Match.BOSS:"裂钟守卫",Match.PAIR:"双拳卫",Match.FIST:"拳卫试招",Match.BELL:"鸣钟手试招"}.get(game.drill,"钟庭")

# The ring is a ground hazard. Report the current footing, not a
# prediction of the dodge, phase transition or shoulder collision.
func echo_hint() -> String:
	var mark: Dictionary = game.encounter.echo
	if mark.is_empty():return ""
	var left: int = maxi(1,mark.due-game._step)
	var seconds := ceilf(left/6.)*.1
	var offset := Match.flat(game.pos(Match.HERO)-mark.point)
	var prompt := "引肩撞入印"
	var shoulder: Dictionary = game.encounter.cues.get(Match.Posture.ID,{})
	var tracking: bool = shoulder.get("move",&"") == &"ram" and not shoulder.locked
	if not tracking and not game.encounter.waiting_for_shoulder(game):
		prompt = "离开旧印" if offset.length() <= mark.radius else "留在圈外"
	return "回响  %.1f s   ·   %s" % [seconds,prompt]


func _boss_status(extent: Vector2) -> void:
	var shield := game.boss
	var enemy := game.encounter
	var hp := game.world.values.health(Match.Posture.ID)
	var mid := extent.x*.5
	var span := minf(490.,extent.x-766.)
	var x := mid-span*.5
	var now := game._step
	var color := Color("ffbd78") if enemy.phase==1 else Color("ff846d")
	var open := shield.broken()
	var signal_text := "破防  %.1f s"%(shield.remaining/60.) if open else "架势  %d"%shield.posture
	if open and not shield.allow_launch():signal_text="追击中"
	_tile(Vector2(x,20),span,76,PANEL)
	_txt("裂钟守卫     "+("I" if enemy.phase==1 else "II"),Vector2(x+16,44),18,color,false,true)
	_txt("%d  /  %d"%[hp,enemy.hp[Match.Posture.ID]],Vector2(mid,44),15,MILK,true)
	_txt(signal_text,Vector2(x+span-69,44),15,ICE if open else MILK,true,true)
	_tile(Vector2(x+16,54),span-32.,11,Color("503948"))
	if hp>0:_tile(Vector2(x+16,54),(span-32.)*hp/enemy.hp[Match.Posture.ID],11,color)
	_tile(Vector2(x+16,74),span-32.,6,Color("55535c"))
	var ratio := shield.remaining/float(Match.Posture.OPEN) if open else shield.posture*.01
	if ratio>0:_tile(Vector2(x+16,74),(span-32.)*ratio,6,ICE if open else Color("ffda83"))
	var cue := threat_hint()
	if shield.armored():cue="碎地霸体   ·   横移避让"
	elif open:
		cue="破防   ·   追击"
		if shield.allow_launch():
			if game.assassin:cue="破防   ·   背刺接挑空"
			elif game.mage:cue="破防   ·   挑空或处决"
			else:cue="破防   ·   F 挑空"
	elif game.world.node_for(Match.Posture.ID)==&"stagger":cue="招架成功   ·   硬直"
	elif cue.is_empty():cue="移动或攻击接管" if watch else "P  实战     Tab  训练"
	var extra := echo_hint()
	if extra.is_empty() and now<shield.notice_until:extra=shield.message
	elif extra.is_empty() and open:extra="追击至落地" if not shield.allow_launch() else "钟甲破碎"
	if enemy.phase==2 and now<enemy.phase_at+enemy.CHANGE_STEPS:extra="钟壳开裂   ·   留意回响"
	_tile(Vector2(extent.x-286,20),263,76,PANEL)
	_txt(cue,Vector2(extent.x-155,49),18,MILK,true,true)
	_txt(extra if extra else ("悬钟将再次回响" if enemy.phase==2 else "反制削势   ·   破甲后追击"),Vector2(extent.x-155,79),15,ICE if open and not enemy.echo else color,true)
	if enemy.echo:
		var fraction := clampf(float(enemy.echo.due-now)/(enemy.echo.due-enemy.echo.birth-1),0.,1.)
		_tile(Vector2(extent.x-274,88),239,3,Color("583043"))
		_tile(Vector2(extent.x-274,88),maxf(8.,239*fraction),3,ROSE if enemy.echo.due-now>20 else Color("ff6949"))

func switch_hint() -> String:
	if game.targets.size()<2:return ""
	if game._live(game.manual_target):
		var pending := "转火 " if game.manual_target != game.target else "锁定 "
		return pending+game.enemy_label(game.manual_target)+"   ·   中键自动"
	return "滚轮切敌    ·    中键自动"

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
	var shadow := game.is_assassin()
	_tile(Vector2(21, 20), 256, 72, VIOLET if shadow else PANEL)
	_tile(Vector2(21, 20), 11, 72, ROSE if shadow else _accent)
	_txt("刺客" if shadow else "单手剑剑士", Vector2(46, 46), 18, MILK, false, true, 1)
	_txt("%d / 100" % hp, Vector2(220, 46), 15, MILK, true)
	_tile(Vector2(45, 55), 212, 8, Color("564c53"))
	if hp > 0:
		_tile(Vector2(45, 55), maxf(8., hp * 2.12), 8, Color("8befb1"))
	if shadow:
		if game.assassin.hidden:
			_txt("隐身 %.1f s" % (ceilf(game.assassin.hidden_steps / 6.) * .1), Vector2(98, 46), 15, ROSE)
		_txt("内力 %d" % gauge, Vector2(44, 83), 14, ICE, false, true, 1)
		for j in 10:
			_tile(Vector2(106 + 15 * j, 72), 16, 10, ICE if j < gauge else Color("514a65"))
	else:
		for j in Match.CHARGE:
			_tile(Vector2(43 + 42 * j, 70), 43, 8, _accent if j < gauge else Color("54656b"))
	if game.boss:
		_boss_status(extent)
		return
	var center := Vector2(extent.x * .5, 20)
	_tile(center - Vector2(176, 0), 352, 46, VIOLET if shadow else PANEL)
	var status := "精英对决    /    B 或 Tab 返回训练"
	if game.encounter:status = encounter_title() + "     ·     Tab 返回训练"
	elif not game.duel:status = "演武庭    /    %s    ·    Tab 切换练习" % PRACTICE[game.drill]
	if game.lineup:status="反击列阵    /    T 重排    ·    Tab 返回"
	if watch:
		var full := game.encounter != null or (game.duel and game.duel.opening.is_empty())
		status = (encounter_title() if game.encounter else ("实战演示中" if full else "连招演示中")) + "    ·    移动或攻击接管"
	_txt(status, center + Vector2(0, 29), 17, _accent if watch else MILK, true, true, 1)
	if game.encounter and (not watch or not game.manual_target.is_empty()):
		_txt(switch_hint(),center+Vector2(0,69),15,ICE,true)
	if not watch and game.training.practice:
		var switch_hint := "" if editor_test else "J  切换职业    K  战斗法师    "
		_txt(switch_hint + "T  反击列阵       B  精英对决",center+Vector2(0,70),16,MILK,true)
		if game.trial_opening.is_empty():
			_txt("4 横扫   5 跳砸   6 连拳     7 钟庭 1v2   8 领阵 1v3   9 守卫",center+Vector2(0,94),15,MILK,true)
	elif game.duel and not game.practice_opening.is_empty():
		_txt("%s开局     R 重练" % Match.Duel.NAMES[game.practice_opening],center+Vector2(0,70),16,MILK,true)
	elif game.duel and not game.trial_opening.is_empty():
		var replay := "G  固定架招     Shift + G  晚 6 帧"
		if game.trial_opening in [&"leap",&"sweep"]:replay = "G  弹反     Shift + G  后撤"
		if game.trial_opening == &"flurry":replay = "G  弹反首拳     Shift + G  先挡后反"
		if not watch:_txt(replay, center+Vector2(0,70),16,MILK,true)
	if editor_test and not watch and not game.encounter:
		_txt("Ctrl + P  完整实战     F8  保存 Trace",center+Vector2(0,118),15,MILK,true)
	var x := extent.x - 277.
	var hp_left := game.world.values.health(game.target) if not game.target.is_empty() else 0
	var unlimited := game.training.infinite_golem_health and game.training.practice
	var maximum: int = game.encounter.hp.get(game.target,1) if game.encounter else game.target_health
	var orange := Color("ffbd78")
	_tile(Vector2(x,20),256,72,VIOLET if shadow else PANEL)
	_tile(Vector2(x+245,20),11,72,orange)
	_txt(game.enemy_label(game.target), Vector2(x+21,46),18,MILK,false,true,1)
	var life_text := "无限生命" if unlimited else "%d / %d" % [hp_left,maximum]
	_txt(life_text,Vector2(x+186,46),15,_accent if unlimited else MILK,true)
	_tile(Vector2(x+20,55),212,8,Color("564c53"))
	if unlimited:
		_tile(Vector2(x+20,55),212,8,_accent)
	elif hp_left>0:
		_tile(Vector2(x+20,55),maxf(8.,212.*hp_left/maximum),8,orange)
	if shadow and hp_left > 0 and (game.assassin.held(game.target) or game.assassin.protection(game.target) > 0):
		_assassin_target(x)
		if game.duel or game.encounter:
			return
	elif game.drill in [0, 1] and not watch:
		_txt("V  恢复跟随" if game.fixed_facing else "V  固定朝向",Vector2(x+128,116),15,MILK,true)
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
	if game.encounter:
		_txt(threat_hint(), Vector2(x+159,83),14,MILK,true)
		return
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
			if game.is_assassin():
				w = 33. if item.label.length() == 1 else 46.
			_tile(p - Vector2(1, 23), w, 33, Color(_accent if active else INK, .92 * opacity))
			_txt(item.label, p + Vector2(w * .5 - 1, 0), 16, Color(INK if active else MILK, opacity), true, true, 0)
			p.x += w + 3
	var action_help := "Shift  错步      挑空后按 F 自动三段" if game.is_assassin() else "Shift  滑步      右键  弹反 / 长按格挡"
	_txt(action_help, Vector2(28, extent.y - 29), 16)
	var corner := Vector2(extent.x - 159, extent.y - 62)
	var camera: String = "F2  镜头" + ["关闭","低","标准"][_camera_level]
	if not game.is_assassin():camera += "    F3  回锋推近" + ("开" if _zoom_test else "关")
	_txt(camera, corner - Vector2(0,30),14,_accent,true)
	_txt("Q  自动选敌" if auto_aim else "Q  鼠标选敌", corner, 16, MILK, true)
	var demo := "P  实战" if game.encounter else "P  连招"
	if game.duel and game.trial_opening.is_empty():
		if game.duel.opening.is_empty():demo = "P  完整实战"
		elif game.duel.opening == &"flurry":demo = "P  连拳应对"
	_txt(demo + "     R  重置     F1  隐藏", corner + Vector2(0, 32), 15, MILK, true)

# Input history at the bottom includes failed presses. The list at the left
# uses executed actions and settled damage, keeping grab and slam on one row.
func _record_moves() -> void:
	# These query physical clearance, so sample them during the physics step.
	_can_kick = game.assassin.can_kick()
	_can_grab = game.assassin.can_grab()
	if not _moves.is_empty() and _time - _moves.back().at > 155:
		_moves.clear()
	if game.combo == 0:
		_air_damage = 0
		_combo_damage = 0
	for event: Dictionary in game.report.events:
		if event.kind == "frame" and event.actor == Match.HERO and event.frame == 0:
			var action: StringName = event.id
			if action == &"slam" and not _moves.is_empty() and _moves.back().action == &"grab":
				_moves.back().execution = event.execution
			if not ASSASSIN_KEYS.has(action):
				continue
			if action in [&"stealth", &"substitute"]:
				_moves.clear()
			if action in [&"stealth", &"substitute", &"launch"]:
				_air_damage = 0
			var title := game.config.graph.node_for(action).display_name
			_moves.append({"at":_time, "action":action, "label":title, "damage":0, "execution":event.execution})
			if _moves.size() > 8:
				_moves.pop_front()
		elif event.kind == "hit" and event.source == Match.HERO and not _moves.is_empty():
			if game.combo == 1:
				_combo_damage = event.damage
			elif game.combo > 1:
				_combo_damage += event.damage
			var row: Dictionary = _moves.back()
			if row.execution != event.source_execution:
				continue
			row.damage += event.damage
			if row.action == &"grab":
				row.label = game.config.graph.node_for(&"slam").display_name
			if row.action in Match.Assassin.KICKS or row.action == &"grab":
				_air_damage += event.damage


func _move_list(top: Vector2) -> void:
	if _moves.is_empty():
		return
	var alpha := 1. - smoothstep(121, 155, _time - _moves.back().at)
	for i in _moves.size():
		var row := _moves[i]
		var active := i == _moves.size() - 1
		var color := ROSE if row.action == &"grab" else ICE
		var p := top + Vector2(0, 33 * i)
		_tile(p, 249, 31, Color(color if active else VIOLET, alpha * .91))
		_tile(p + Vector2(7, 3), 47, 25, Color(VIOLET if active else color, alpha * .92))
		_txt(ASSASSIN_KEYS[row.action], p + Vector2(30, 21), 15, Color(color if active else INK, alpha), true, true, 0)
		_txt(row.label, p + Vector2(62, 21), 16, Color(INK if active else MILK, alpha), false, active, 0)
		if row.damage > 0:
			_txt(str(row.damage), p + Vector2(223, 21), 16, Color(INK if active else color, alpha), true, true, 0)


func _assassin_target(x: float) -> void:
	var state := game.assassin.status(game.target)
	var guard := game.assassin.protection(game.target)
	var steps := guard if guard > 0 else game.assassin.remaining(game.target)
	var title: String = CONTROL_NAMES.get(state, "")
	if guard > 0:
		title = "控制保护"
	if steps > 0:
		title += "    %.1f s" % (ceilf(steps / 6.) * .1)
	var tint := ROSE if state in [&"stun", &"grabbed"] else ICE
	if game.duel:
		_txt(title, Vector2(x + 21, 84), 15, tint, false, true, 0)
	else:
		_tile(Vector2(x + 40, 97), 176, 31, VIOLET)
		_txt(title, Vector2(x + 128, 118), 16, tint, true, true, 0)


func _ready_counter() -> bool:
	return not game.assassin.hidden and game.assassin.cooldown(&"substitute") == 0 \
		and game.world.values.stamina(Match.HERO) >= _costs[&"substitute"]


func _counter_window(steps_to_hit: int) -> bool:
	var counter := game.config.graph.node_for(&"substitute").definition.find_window(&"counter")
	return counter and steps_to_hit >= counter.start_frame and steps_to_hit < counter.end_frame


func _assassin_duel() -> String:
	var duel := game.duel
	if duel.cue.is_empty():
		return ""
	var move: String = Match.Duel.NAMES[duel.cue]
	if duel.frame >= duel.segment.end_frame:
		if game.assassin.cooldown(&"stealth") > 0 or game.assassin.protection(game.target) > 0:
			return "收势    ·    左键短刀回内"
		return "收势    ·    从背后按 1 潜行"
	if duel.cue in [&"ram", &"flurry"] and _ready_counter():
		var left := duel.segment.start_frame - duel.frame - 1
		if _counter_window(left):
			return move + "    ·    按 2 替身术"
		if left >= 0:
			return move + "    ·    等出拳再按 2"
	if duel.cue == &"leap":
		return "跃进重砸    ·    Shift 离开落点"
	if duel.cue == &"sweep":
		return "回身横扫    ·    后撤离开扇面"
	return move + "    ·    Shift 错步绕背"


func _assassin_hint(gauge: int, hp: int, remaining: int) -> String:
	var a := game.assassin
	var state := a.status(game.target)
	if hp <= 0 or remaining == 0:
		return ("倒地" if hp <= 0 else "清场完成") + "     R  重练"
	if practice_notice > _time:
		return "无限生命仅限训练"
	if _can_kick or _can_grab:
		var choices := PackedStringArray()
		if _can_kick:
			choices.append("F  燕飞腿三段")
		if _can_grab:
			var lack := _costs[&"grab"] - gauge
			var grab := "左键  提前接里莲华" if a.kicks in [1, 2] else "左键  里莲华"
			choices.append(grab if lack <= 0 else "里莲华还差 %d 点内力" % lack)
		var label := "已挑空" if a.kicks == 0 else "燕飞腿  %d / 3" % a.kicks
		return label + "     ·     " + "   /   ".join(choices)
	if game.world.node_for(Match.HERO) == &"launch" or game.action in Match.Assassin.KICKS:
		return ""
	if a.can_launch() and a.cooldown(&"launch") == 0:
		if gauge < _costs[&"launch"] + _costs[&"grab"]:
			return "眩晕    ·    左键补一刀回内，再按 F 挑空"
		return "背刺眩晕    ·    按 F 影舞叶挑空"
	if not a.reason.is_empty():
		return a.reason
	if state == &"paralyzed":
		return "瘫痪    ·    可换目标，受击后解除"
	if a.hidden:
		if a.protection(game.target) > 0:
			return "目标处于控制保护"
		if gauge < _costs[&"backstab"]:
			return "内力不足    ·    Shift 破隐后用短刀回内"
		return "隐身    ·    左键背刺眩晕    /    1 木叶旋风瘫痪"
	if game.action == &"substitute":
		var window := game.config.graph.node_for(&"substitute").definition.find_window(&"counter")
		return "替身术    ·    等待接拳" if window and game.frame < window.end_frame else "替身术    ·    反制时间已过"
	if game.action == &"swap":
		return "替身术    ·    换位"
	if game.action in [&"launch", &"grab", &"slam", &"fall", &"jump", &"hurt"]:
		return ""
	if a.can_slip():
		if game.action == &"knife3":
			return "第三刀命中    ·    Shift 错步脱身"
		return "短刀命中    ·    Shift 错步脱身    /    左键继续"
	if game.duel:
		var cue := _assassin_duel()
		if not cue.is_empty():
			return cue
	if game.action in Match.Assassin.KNIVES or gauge == 0:
		return "左键短刀三连    ·    命中回复内力"
	if game.drill == 2:
		return "直拳接近时按 2    ·    替身换位" if _ready_counter() else "Shift 错步避拳    ·    左键回内"
	if a.cooldown(&"stealth") > 0:
		return "潜行冷却中    ·    左键短刀回内"
	if game.drill in [0, 1] and not game.fixed_facing and not watch:
		return "V 固定魔像朝向    ·    绕到背后按 1 潜行"
	return "从背后按 1 潜行    ·    左键背刺"


func _lotus_strip(base: Vector2) -> void:
	var status := game.assassin.status(game.target)
	var label := "合身" if game.action == &"grab" else "翻身下砸"
	if status == &"down" or (not _moves.is_empty() and _moves.back().damage > 0):
		var hits := PackedStringArray()
		for row in _moves:
			if row.action == &"launch":
				hits.clear()
			if row.action in Match.Assassin.KICKS or row.action == &"grab":
				hits.append(str(row.damage))
		var result := "  =  %d" % _air_damage if hits.size() > 1 else ""
		label = "空连伤害    " + " + ".join(hits) + result
	elif status != &"grabbed" and not game.assassin.reason.is_empty():
		label = game.assassin.reason
	if game.action == &"slam" and status == &"grabbed":
		var window := game.config.graph.node_for(&"slam").definition.find_window(&"escape")
		if window:
			var ready := game.frame + Match.Assassin.BUFFER >= window.start_frame
			_tile(base - Vector2(262, 86), 524, 44, ICE if ready else VIOLET)
			_txt("接近落地时按方向 + Shift    ·    命中后错步", base - Vector2(0, 58), 18, INK if ready else MILK, true, true, 0)
	_tile(base - Vector2(263, 29), 526, 58, VIOLET)
	_tile(base - Vector2(263, 29), 121, 58, ROSE)
	_txt("里莲华", base + Vector2(-202, 8), 22, INK, true, true, 0)
	_txt(label, base + Vector2(60, 7), 20, MILK, true, true, 0)


func _assassin_panel(base: Vector2, gauge: int, hp: int, remaining: int) -> void:
	_move_list(Vector2(23, 134))
	var a := game.assassin
	var current := game.world.node_for(Match.HERO)
	if game.action in [&"grab", &"slam"]:
		_lotus_strip(base)
		return
	var air := current in Match.Assassin.KICKS or current == &"launch" or current == &"grab"
	var control := a.protection(game.target) == 0
	var open := not a.hidden and current in [&"idle", &"stealth", &"dodge"]
	var skills := [&"whirl" if a.hidden else &"stealth", &"substitute", &"backstab" if a.hidden else &"knife1", &"launch"]
	var labels := ["木叶旋风" if a.hidden else "潜行", "替身术", "背刺" if a.hidden else "短刀", "影舞叶"]
	var notes := ["瘫痪" if a.hidden else "背后入隐", "迎拳换位", "眩晕" if a.hidden else "命中回内", "眩晕挑空"]
	if current == &"knife2":
		notes[2] = "三段回 3"
	var can_cut := current in [&"knife1", &"knife2", &"backstab"] and not a.hidden
	var enabled := [open or (a.hidden and control), open, open or (a.hidden and control) or can_cut, a.can_launch()]
	if air:
		_tile(base - Vector2(263, 29), 263, 58, VIOLET)
		_txt("燕飞腿", base + Vector2(-199, 7), 18, MILK, true, true, 0)
		_txt("%d / 3" % a.kicks, base + Vector2(-85, -1), 16, ICE, true, true, 0)
		for j in 3:
			_tile(base + Vector2(-143 + j * 40, 9), 39, 8, ICE if j < a.kicks else Color("514a65"))
		skills[2] = &"grab"
		skills[3] = current if current in Match.Assassin.KICKS else &"kick1"
		labels[2] = "里莲华"
		labels[3] = "燕飞腿"
		notes[2] = "抱摔"
		notes[3] = "自动三段"
		if current in Match.Assassin.KICKS:
			notes[3] = ["一段斜穿", "二段折返", "三段反踢"][Match.Assassin.KICKS.find(current)]
		enabled[2] = _can_grab
		enabled[3] = _can_kick
	for i in range(2 if air else 0, skills.size()):
		var key: String = ASSASSIN_KEYS[skills[i]]
		if i == 3 and current in Match.Assassin.KICKS:
			key = "自动"
		var cd := a.cooldown(skills[i])
		var cost: int = _costs.get(skills[i], 0)
		var ready: bool = enabled[i] and cd == 0 and gauge >= cost
		var highlight := ready and (a.hidden or air or i == 3)
		var tint := ROSE if i == 2 and air else ICE
		var color := INK if highlight else (MILK if ready else MUTED)
		var p := base + Vector2((i - 1.5) * 132, 0)
		var note: String = notes[i]
		if cd > 0:
			note = "%.1f s" % (ceilf(cd / 6.) * .1)
		elif cost > 0:
			note = "差 %d 内力" % (cost - gauge) if cost > gauge else "消耗 %d" % cost
		_tile(p - Vector2(65, 29), 131, 58, tint if highlight else VIOLET)
		_txt(key, p + Vector2(-38, 18 if a.hidden and i == 0 else 6), 17, color, true, true, 0)
		_txt(labels[i], p + Vector2(17, -2), 16, color, true, true, 0)
		_txt(note, p + Vector2(17, 18), 14, tint if ready and not highlight else color, true, false, 0)
		if a.hidden and i == 0:
			_glyph(p + Vector2(-38, -11), 1, color)
	var hint := _assassin_hint(gauge, hp, remaining)
	if not hint.is_empty():
		var urgent := _can_kick or (_can_grab and gauge >= _costs[&"grab"]) or hint.contains("按 2 替身术")
		_tile(base - Vector2(262, 86), 524, 44, ICE if urgent else VIOLET)
		_txt(hint, base - Vector2(0, 58), 18, INK if urgent else MILK, true, true, 0)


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
		hint = "完美招架    ·    敌人硬直    /    左键逆刃"
		urgent = true
	elif game.action==&"counter":
		hint = "逆刃    ·    左键接斩    /    F 挑空"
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
			&"guard": hint = "高韧性    ·    按住格挡" if game.training.practice and game.golem_resists_parry else "弹反    ·    按住转为格挡"
			&"guard_hold":
				hint = "挡住了    ·    继续按住可格挡" if _time-game.block_step<20 else "持续格挡    ·    松开右键解除"
			&"plunge":
				if not game._pending_bounces.is_empty() and not game._chase_spent: hint = "落潮    ·    反弹后可追击"
			&"dodge": hint = "滑步中按方向转弯    ·    左键接斩"
			&"dash", &"pull": hint = "左键起手    ·    " + launcher if not game.spent(&"rise") else launcher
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
	_tile(p - Vector2(78, 64), 156, 114, VIOLET if game.is_assassin() else Color(INK, .75))
	var count := str(game.combo)
	var fs := 51 if count.length() < 3 else 40
	_txt(count, p + Vector2(-18, -3), fs + roundi(7 * (1. - smoothstep(0, 9, age))), _accent, true, true, 3)
	_txt("连击", p + Vector2(45, -7), 16, MILK, true, true, 2)
	var detail := "连击伤害   %d" % _combo_damage if game.is_assassin() else "变化    %02d" % game.combo_moves.size()
	_txt(detail, p + Vector2(0, 24), 16, MILK, true, true, 1)
	if game.can_follow:return
	var a := p + Vector2(-55, 37)
	draw_line(a, a + Vector2(110, 0), Color(MILK, .2), 3)
	draw_line(a, a + Vector2(110 * clampf(1. - float(age) / Match.COMBO_TIME, 0., 1.), 0), _accent, 3)

func _stagger_label(id: StringName) -> String:
	# A parry interrupts a strike without necessarily breaking posture.
	return "失衡" if game.mage and game.mage.stunned(id) else "硬直"


func _stagger_meter(id: StringName, mark: Vector2) -> void:
	_txt(_stagger_label(id),mark-Vector2(0,9),17,_accent,true,true)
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


func _training_prompt(left: int) -> String:
	if game.mage:
		return MageHud.guard_prompt(game, left)
	if game.is_assassin() and _counter_window(left):
		return "2  替身术" if _ready_counter() else "Shift  错步"
	var guard := game.config.graph.node_for(&"guard")
	if not guard or left >= guard.definition.frame_count:return "蓄势"
	if game.action==&"guard_hold":return "格挡中"
	if game.action==&"guard":return "架招中"
	return "右键格挡" if game.golem_resists_parry else "右键弹反"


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
	if not tips or game.drill != 2:
		return
	var strike := Match.FOE.graph.node_for(&"cut1").definition.attack_for(&"cut1_42")
	if not strike:
		return
	var impact := strike.start_frame
	for id in game.targets:
		var actor: Dictionary = game.report.actors[id]
		if actor.behavior == &"stagger":
			var mark := camera.unproject_position(game.pos(id) + Vector3.UP * 2.1) / zoom
			_stagger_meter(id, mark)
			continue
		if actor.behavior != &"cut1" or actor.frame > impact:
			continue
		var p := camera.unproject_position(game.pos(id) + Vector3.UP * 2.1) / zoom
		draw_line(p - Vector2(36, 0), p + Vector2(36, 0), INK, 8)
		draw_line(p - Vector2(36, 0), p + Vector2(72. * actor.frame / maxi(1, impact) - 36, 0), Color("ff9962"), 5)
		var prompt := _training_prompt(impact - actor.frame)
		_txt(prompt, p - Vector2(0, 9), 16, Color("ffba78"), true, true)

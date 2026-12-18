extends RefCounted
## A stable five-slot FIFO and two separate opportunities (X / Z).
const Spell = preload("mage_spell.gd")
const Duel = preload("elite_duel.gd")
const DARK := Color("0e1831e9")
const DIM := Color("293959")
const PAPER := Color("fff6da")
const ICE := Color("85ebff")
const GOLD := Color("ffce71")
const MUTED := Color("bed0e4")
const ROSE := Color("ff9e81")
const KEYS := {&"light":"轻", &"heavy":"重",&"ward":"F 战纹",&"dodge":"Shift 闪避",&"infuse":"C 内化",
	&"release":"E 外放",&"weave":"3 编织",&"qte":"X 追击",&"finish":"Z 处决",&"pierce":"1 穿步",
	&"breaker":"2 断环",&"jump":"Space",&"vault":"长按重"}
const ROUTES := ["轻  轻  重","重  轻  轻","重  重","轻  轻  轻  轻"]

static func guard_prompt(g, left: int) -> String:
	# The training target's snapshot points at the next simulated frame.
	var hero: Dictionary = g.report.actors[g.HERO]
	if hero.behavior == &"ward":return "战纹中" if not g.mage.ward_spent else "已格挡"
	var ward: CDBehaviorDef = g.config.graph.node_for(&"ward").definition
	var perfect := ward.find_window(&"perfect")
	for track: CDBehaviorTrack in ward.tracks:
		if track.kind != &"effect" or track.signal_key() != &"guard":continue
		if left < track.start_frame:return "出拳"
		if left >= track.end_frame:continue
		if not g.golem_resists_parry and perfect and left >= perfect.start_frame and left < perfect.end_frame:
			return "F 弹反"
		return "F 格挡"
	return "蓄势"

static func can_release(g) -> bool:
	var m = g.mage
	if m.slots.is_empty() or m.release_end <= g._step + 1 or not m.air.shot.is_empty():return false
	var hero: Dictionary = g.report.actors[g.HERO]
	if g._airborne(g.HERO):return m.air.can_fire(hero.behavior)
	var node: CDBehaviorNode = g.config.graph.node_for(hero.behavior)
	if StringName("all_bolt_" + String(m.slots[0])) in node.blocked_globals:return false
	var cast := node.definition.find_window(&"cast")
	return cast != null and hero.frame >= cast.start_frame and hero.frame < cast.end_frame

static func _bar(h, at: Vector2, w: float, amount: float, ink: Color, height:=6.) -> void:
	h.draw_rect(Rect2(at,Vector2(w,height)),DIM)
	if amount>0.:h.draw_rect(Rect2(at,Vector2(w*clampf(amount,0,1),height)),ink)

static func _plate(h, at: Vector2, label: String, hp: int, maximum: int, posture: int, tint: Color, gray:=0) -> void:
	h._tile(at,342,85,DARK)
	h._tile(at,10,85,tint)
	h._txt(label,at+Vector2(25,28),19,PAPER,false,true,1)
	h._txt("%d  /  %d"%[hp,maximum],at+Vector2(266,27),16,tint,true,true,1)
	_bar(h,at+Vector2(25,37),288,(hp+gray)/float(maximum),MUTED,9.)
	h.draw_rect(Rect2(at+Vector2(25,37),Vector2(288*hp/float(maximum),9)),tint)
	h._txt("架势",at+Vector2(25,70),13,MUTED)
	_bar(h,at+Vector2(62,61),221,posture*.01,GOLD)
	h._txt(str(posture),at+Vector2(302,70),14,GOLD,true)

static func paint(h, extent: Vector2) -> void:
	var g=h.game
	var m=g.mage
	var now: int=g.world.world_step
	var mid:=extent.x*.5
	var left:=Vector2(24,19)
	var right:=Vector2(extent.x-366,19)
	var target: StringName=g.target if g._live(g.target) else g.targets[0]
	_plate(h,left,"战斗法师",g.world.values.health(g.HERO),100,m.posture,ICE,m.gray)
	var name: String = g.enemy_label(target) if g.encounter or g.duel else "训练魔像  %d"%g.alive()
	if g.boss:h._boss_status(extent)
	else:_plate(h,right,name,g.world.values.health(target),
		g.encounter.hp[target] if g.encounter else g.target_health,m.victim(target).posture,ROSE)
	for i in 2:
		_bar(h,left+Vector2(27+66*i,98),60,1. if i<m.charges else (1.-m.recharge/float(m.CHARGE) if i==m.charges else 0.),ICE)
	h._txt("闪避",left+Vector2(164,107),14,PAPER)
	if not m.infused.is_empty():
		h._txt("内化 · %s   %.1f s"%[Spell.label(m.infused),(m.buff_end-now)/60.],left+Vector2(212,107),15,Spell.color(m.infused),false,true)
	var cue: String="移动或攻击接管" if h.watch else ("B  返回训练" if g.duel else "J 换职   B 对决   7 钟庭   8 领阵   9 守卫")
	if g.encounter and not h.watch:cue=h.switch_hint()
	elif h.editor_test and not h.watch:cue="G  架招     Ctrl + P  实战     F6  暂停"
	if not g.boss:h._txt("演武庭    /    "+(h.encounter_title() if g.encounter else ("精英对决" if g.duel else "连招训练")),Vector2(mid,42),19,PAPER,true,true)
	if not g.boss:h._txt(cue,Vector2(mid,72),15,MUTED,true)
	var accent:=ROSE
	var tell: String=""
	var control:=String()
	var v: Dictionary=m.victim(target)
	if v.protected:control="浮空保护"
	elif v.ice_until>now:control="冰封  %.1f s"%((v.ice_until-now)/60.)
	elif v.wind_until>now:control="浮空" if g._airborne(target) else "挑飞"
	elif g.push.in_rebound(target):control="撞墙回弹"
	elif g.push.velocity.has(target):control="火 · 击退"
	elif v.grounded_until>now:control="砸落" if g._airborne(target) else "倒地"
	elif now-v.shattered_at<21:control="碎冰"
	if not control.is_empty():
		tell=control
		accent=ICE
		if m.stunned(target):tell+="   ·   失衡 %.1f s"%(maxi(0,v.broken-now)/60.)
	elif m.stunned(target):
		tell="失衡   %.1f s"%(maxi(0,m.victim(target).broken-now)/60.)
		accent=GOLD
	elif g.world.node_for(target)==&"stagger":
		tell="完美招架   ·   硬直"
		accent=GOLD
	elif g.encounter:tell=h.threat_hint()
	elif g.duel and not g.duel.cue.is_empty() and g.duel.frame<g.duel.segment.end_frame:
		var attack: StringName=g.duel.cue
		tell=Duel.NAMES[attack]+"   ·   "+("不可挡" if attack==&"leap" else ("破势" if attack==&"crush" else "可格挡"))
		accent=Color("ff668d") if attack==&"leap" else (GOLD if attack==&"crush" else PAPER)
	if not g.boss and not tell.is_empty():h._txt(tell,right+Vector2(172,111),18,accent,true,true)
	var bottom:=extent.y-24.
	if g.duel or g.encounter:
		# The live duel leaves the floor open. Keep both reference cards
		# available in practice and show the two contextual prompts below.
		h._tile(Vector2(24,bottom-54),222,55,DARK)
		h._txt("F  战纹      Shift  闪避",Vector2(38,bottom-32),16,PAPER,false,true)
		_skills(h,m,38,bottom-10)
		h._tile(Vector2(extent.x-229,bottom-54),205,55,DARK)
		h._txt("P  实战    Q  切换瞄准" if g.encounter else ("Y 实战  U 空战  I 枪术  O 炫纹" if not h.editor_test else "Y 实战     Ctrl + P 编织"),Vector2(extent.x-216,bottom-32),13,PAPER,false,true)
		h._txt("Tab 训练    R 重置    F1 隐藏" if g.encounter else "B  训练    R  重置    F1  隐藏",Vector2(extent.x-213,bottom-10),13,MUTED,false,true)
	else:
		_reference(h,extent,bottom,m)
	_resources(h,g,m,now,mid,bottom,right,target,v)

static func _skills(h,m,x: float,y: float) -> void:
	for i in 2:
		var key: StringName=[&"pierce",&"breaker"][i]
		var cd: int=m.cooldown(key)
		h._txt(KEYS[key]+("  %.1f"%(cd/60.) if cd else ""),Vector2(x+105*i,y),15,PAPER if cd==0 else MUTED)

static func _reference(h,extent: Vector2,bottom: float,m) -> void:
	h._tile(Vector2(22,bottom-136),274,137,DARK)
	h._txt("左轻   右重    长按右键挑空",Vector2(40,bottom-111),16,PAPER,false,true)
	for i in 4:
		var y:=bottom-85.+i*23
		h._txt(Spell.LABELS[i],Vector2(45,y),16,Spell.INKS[i],false,true,1)
		h._txt(ROUTES[i],Vector2(78,y),15,MUTED)
		h._txt(["赤贯","归潮","镇式","逐式"][i],Vector2(218,y),15,Spell.INKS[i])
	h._tile(Vector2(extent.x-292,bottom-136),270,137,DARK)
	var x:=extent.x-265
	_skills(h,m,x,bottom-109)
	h._txt("F  战纹          Shift  闪避",Vector2(x,bottom-80),16,PAPER)
	h._txt("X  追击     Z  处决     Space  跳",Vector2(x,bottom-52),15,PAPER)
	h._txt("Y 实战  U 空战  I 枪术  O 炫纹  P 编织" if not h.editor_test else "Y 实战     Ctrl + P 编织",Vector2(x,bottom-17),13,MUTED)

static func _resources(h,g,m,now: int,mid: float,bottom: float,right: Vector2,target: StringName,v: Dictionary) -> void:
	var panel:=Vector2(mid-291,bottom-118)
	var compact: bool=g.duel!=null or g.encounter!=null
	if compact:panel.y=bottom-64
	h._tile(panel,582,65 if compact else 119,DARK)
	if compact:panel.y-=10
	var info: String=g.config.graph.node_for(g.action).display_name
	if g.action==&"weave":info=m.form.title
	if g.action==&"idle":info="游身" if not g.move.is_zero_approx() else "蓄势"
	var input: String=KEYS.get(h.last_key,"") if now-h.pressed_at<32 else ""
	if g.action==&"vault" and h.last_key==&"heavy":input="长按重"
	h._txt(info,panel+Vector2(91,35 if compact else 41),18,PAPER,true,true,1)
	if compact:
		var last:=panel+Vector2(596,10)
		h._tile(last,91,65,DARK)
		var dir: Vector3=h.last_axes if input!="" else Vector3.ZERO
		var keys:="W" if dir.z<0. else ("S" if dir.z>0. else "")
		keys+="A" if dir.x<0. else ("D" if dir.x>0. else "")
		h._txt("按键" if keys=="" else "方向  "+keys,last+Vector2(45,23),13,MUTED,true)
		h._txt(input,last+Vector2(45,48),15,ICE,true,true,1)
	else:
		h._txt(input,panel+Vector2(91,66),15,ICE,true,true,1)
	var release:=maxi(0,m.release_end-now) if not m.slots.is_empty() else 0
	for i in 5:
		var p:=panel+Vector2(193+i*49,43)
		var filled: bool=i<m.slots.size()
		var color:=Spell.color(m.slots[i]) if filled else Color("516585")
		var pts:=PackedVector2Array([p+Vector2(-21,0),p+Vector2(0,-23),p+Vector2(21,0),p+Vector2(0,23)])
		h.draw_colored_polygon(pts,color if filled else DIM)
		pts.append(pts[0])
		h.draw_polyline(pts,PAPER if i==0 and release>0 else color,2.,true)
		if filled:h._txt(Spell.label(m.slots[i]),p+Vector2(0,6),17,DARK,true,true,0)
		else:h._txt(str(i+1),p+Vector2(0,5),13,MUTED,true)
	if not compact:h._txt("队首",panel+Vector2(193,82),12,ICE,true)
	var ready := can_release(g)
	var cast: String="穿插" if ready and g.action!=&"idle" else "外放"
	h._txt("E   "+cast+("  %.1f s"%(release/60.) if release else ""),panel+Vector2(488,33),16,ICE if ready else MUTED,true,true,1)
	_bar(h,panel+Vector2(429,42),119,release/120.,ICE,3.)
	h._txt("C   内化",panel+Vector2(488,62 if compact else 70),16,PAPER if not m.slots.is_empty() else MUTED,true)
	if not compact and m.slots.size()>1:h._txt("最新",panel+Vector2(193+(m.slots.size()-1)*49,82),12,MUTED,true)
	var full: bool=m.slots.size()==5
	var spell: String=Spell.new(m.slots).title if full else "编织     %d / 5"%m.slots.size()
	if compact:
		h._txt("3   "+spell,panel+Vector2(91,59),14,GOLD if full else MUTED,true,true,1)
		bottom+=53.
	else:
		h._txt("3    "+spell,panel+Vector2(291,105),17,GOLD if full else MUTED,true,true,1)
	var status: String=m.notice
	if h.practice_notice>now:status="无限生命仅限训练"
	if g.action==&"bolt_wind" and m.can_pursue():status="1  御风砸落"
	if g.action==&"bolt_fire" and v.fire_until>now and m.cooldown(&"pierce")==0:status="1  穿步追击"
	if g.push.in_rebound(target):status="火 · 回弹    左键接枪"
	if g.action==&"bolt_water" and v.ice_until>now and m.cooldown(&"breaker")==0:status="2  断环碎冰"
	if g.training.practice and g.training.infinite_golem_health:h._txt("无限生命",right+Vector2(250,135),14,MUTED,true)
	if g.action==&"weave":status="五符文编织   /   "+m.form.title
	var hints: PackedStringArray=[]
	if m.counter_link():hints.append("1   穿步追枪")
	if m.air.has_return():hints.append("已预输入穿步" if m.air.reserve_pierce else "1  落地穿步")
	if m.air.can_finish():hints.append("右键  赤贯")
	if g.action==&"meteor" and g._airborne(g.HERO) and m.charges>0:
		hints.append("已预输入斜落闪避" if m._pending.has(&"dodge") else "方向 + Shift    命中后斜落闪避")
	if g.action==&"meteor" and not g._airborne(g.HERO) and m._in_window(&"landing") and m._ready_target(m.air.target,5.8) and m.victim(m.air.target).grounded_until>now:
		hints.append("左键  点星")
		if m.cooldown(&"pierce")==0:hints.append("1  穿步")
	if not m.qte.is_empty():
		var who: String=g.enemy_label(m.qte_target) if g.encounter else ("精英" if g.duel else "魔像 %d"%(1+g.targets.find(m.qte_target)))
		if m.qte==&"riposte":
			if m.pursuit_risk(m.qte_target,44):
				hints.append("夹击风险    后 + X 抽身    /    前 + X 挑起")
			else:
				hints.append("X  折镜     向前挑起  /  向后抽身")
		else:
			hints.append("X   "+String(g.config.graph.node_for(m.qte).display_name).split(" · ")[0]+"  ·  "+who)
	if m.air.active(g.action) and m.qte.is_empty() and g.action not in [&"meteor",&"pursue"]:
		if m.pursuit_risk(m.air.target,24):
			hints.append("来袭    右键  流星坠")
			if m.charges>0:hints.append("接 Shift  斜落闪避")
			if g.action!=&"sky_sting":hints.append("左键  续连")
		else:
			if g.action!=&"sky_sting":hints.append("左键  空中枪术")
			hints.append("右键  流星坠")
		if ready:hints.append("E  "+Spell.label(m.slots[0])+"炫纹")
	if not m.execute_target.is_empty() and not g._airborne(g.HERO):
		hints.append("Z   星坠处决"+("  ·  "+g.enemy_label(m.execute_target) if g.encounter else ("  ·  魔像 %d"%(1+g.targets.find(m.execute_target)) if not g.duel else "")))
	if not hints.is_empty():h._txt("       ".join(hints),Vector2(mid,bottom-172),21,GOLD,true,true)
	if not status.is_empty():h._txt(status,Vector2(mid,bottom-139),19,ICE,true,true)

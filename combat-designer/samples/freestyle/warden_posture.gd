extends RefCounted
## One posture meter for every class. Pressure is applied only after a hit
## settles. The launch window and a previously earned pursuit have separate lives.
const ID := &"warden"
const OPEN := 140
const RECOVER := 54
const BREAK_LIMIT := 300
var g
var posture := 100
var remaining := 0
var break_at := -1
var recovery_end := -1
var message := ""
var notice_until := -1
var _pending_break := false
var _spent := false
var _last_launch := -1
var _active := false
var _tick_node: StringName
var _tick_frame := 0
var _armor := false
var can_lift := false
var _bumps := {}


func _init(game) -> void:
	g = game


func broken() -> bool:
	return _active


func busy() -> bool:
	return broken() or _carried()


func _carried() -> bool:
	if g.assassin and g.assassin.held(ID):return true
	if g.mage and (g.mage.controlled(ID) or g.mage._executing == ID):return true
	return g._airborne(ID) or g.push.velocity.has(ID) or g._pending_bounces.has(ID)


func armored() -> bool:
	return not _active and _armor


func _note(text: String, reason: StringName) -> void:
	message = text
	notice_until = g._step + 36
	if g.world.trace_capacity > 0:
		g.encounter._log(g,ID,&"posture",reason,{"posture":posture,"remaining":remaining,
				"summary":text,"source":_tick_node,"frame":_tick_frame})


func damage(amount: int, reason: StringName) -> void:
	if amount <= 0 or _active or not g._live(ID):return
	posture = maxi(0,posture-amount)
	if posture == 0:
		_active = true
		break_at = g._step
		remaining = OPEN
		_spent = false
		# A resisted rising cut can be the blow that breaks the shell.
		# Preserve the combo but give this opening its own launcher.
		g.combo_moves.erase(&"rise")
		_pending_break = true
		var cue: Dictionary = g.encounter.cues.get(ID,{})
		if not cue.has("entity"):g.encounter.cues.erase(ID)
		_note("钟甲破碎 · 可挑空" if reason != &"echo" else "回响破甲 · 可挑空",&"break")
	elif reason == &"echo":
		_note("回响命中守卫 · 架势 −50",reason)
	elif g.world.trace_capacity > 0:
		g.encounter._log(g,ID,&"posture",reason,{"posture":posture,"pressure":amount,
				"source":_tick_node,"frame":_tick_frame})
	_sync()


func _sync() -> void:
	if not g.mage:return
	var state: Dictionary = g.mage.victim(ID)
	state.posture = posture
	state.broken = g._step + max(1,remaining) if _active else 0


func begin_step() -> void:
	_sync()
	_bumps.clear()
	can_lift = _active and (remaining > 0 or _carried())


func allow_launch() -> bool:
	return _active and not _spent and remaining > 0


func motion(actor) -> void:
	_tick_node = actor.behavior.behavior_id
	_tick_frame = actor.frame
	_armor = actor.effects.has(&"armor")
	if not _active or actor.frozen_this_step:return
	if _pending_break:
		_pending_break = false
		actor.script_requests.append({"target":&"stagger","priority":310,"order":0,"track":&"posture"})
	# A blow can break armour on the very last windup frame. Suppress
	# an uncommitted spawn when the actor next leaves hit stop.
	if g.world.skills:
		for item: Dictionary in g.world.skills.pending.duplicate():
			if item.source == ID:g.world.skills.pending.erase(item)


func review(actors: Dictionary, result: Dictionary) -> void:
	var boss = actors[ID]
	_tick_node = boss.behavior.behavior_id
	_tick_frame = boss.frame
	for c: Dictionary in result.contacts:
		if c.target != ID or c.source != g.HERO:continue
		var attack: StringName = c.segment
		if can_lift and not (_spent and attack in [&"launch",&"vault"]):continue
		# Keep damage, hit stop and posture. Only shoulder through light
		# pressure. The bell and the early overhead can still be interrupted.
		var punish := _tick_node == &"bell" or (_tick_node == &"crush" and not armored())
		c.interrupt = punish and not _active and g._step >= recovery_end
		c.reaction = &"hurt"
		c.reaction_type = 0
		c.erase("impact_velocity")
		c.erase("explicit_impact")
		if armored():_bumps[attack] = "铜甲霸体 · 仍削势"
		elif attack in [&"rise_12",&"pull_16",&"pull_26",&"launch",&"vault",&"bolt_wind",&"bolt_earth",&"break_cut_17"]:
			_bumps[attack] = "抗控 · 先击破钟甲"


func _recover() -> void:
	_active = false
	_pending_break = false
	remaining = 0
	posture = 100
	recovery_end = g._step + RECOVER
	_note("钟甲重铸 · 暂时抗控",&"recover")
	_sync()


func settle() -> void:
	if not g._live(ID):return
	for event: Dictionary in g.report.events:
		if event.actor == g.HERO and event.kind == "block" and event.source == ID:
			if g.assassin:damage(12,&"substitute")
			elif not g.mage and g.is_parry(ID):damage(23,&"parry")
		if event.actor != ID or event.kind != "hit" or event.source != g.HERO:continue
		var key: StringName = event.id
		if _bumps.has(key) and not broken():_note(_bumps[key],&"resist")
		# The mage and the two assassin controls settle pressure at
		# contact, where the status duration is decided.
		if not g.mage and key not in [&"backstab",&"whirl"]:
			var pressure := 5
			match g.action:
				&"counter":pressure = 10
				&"knife3",&"cut3",&"rise",&"plunge":pressure = 11
				&"break_cut",&"burst",&"final":pressure = 18
			damage(pressure,g.action)
		if can_lift and (g.action in [&"launch",&"rise"] or key in [&"vault",&"bolt_wind",&"sky_chase"]):
			_last_launch = g._step
			_spent = true
		if key == &"finish" and _active:remaining = 0
	if not _active:return
	if g._step != break_at and not g._frozen and not g.report.events.any(
			func(e: Dictionary) -> bool:return e.actor == ID and e.kind == "frozen"):
		remaining = maxi(0,remaining-1)
	if _spent and g._step > _last_launch+6 and not _carried():remaining = 0
	# Bounded extensions keep the original victim until a throw, plunge,
	# floor bounce or air chain has landed, without authorizing a new opener.
	if remaining == 0 and not _carried() and g.space.bodies[ID].velocity.y < .05:
		_recover()
	elif g._step - break_at > BREAK_LIMIT and not (g.assassin and g.assassin.status(ID) == &"grabbed"):
		g._lifted.erase(ID)
		g._pending_bounces.erase(ID)
		g.lift_target = &""
		if g.mage:g.mage.victim(ID).protected = true
		_recover()
	else:_sync()

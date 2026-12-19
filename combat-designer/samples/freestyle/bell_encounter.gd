extends RefCounted
## Each member proposes its own movement and intent from the last committed
## sample. Only the permission to start a new threat belongs to the group.
const Duel = preload("elite_duel.gd")
const Ring = preload("res://addons/combat_designer/rule_trace.gd")
const Actor = preload("res://addons/combat_designer/actor_state.gd")
const FIST := preload("fist.tres")
const BELL := preload("bell.tres")
const CAPTAIN := preload("captain.tres")
const WARDEN := preload("warden.tres")
const WARDEN_MOVES := [&"ram",&"sweep",&"crush",&"bell"]
const CHANGE_STEPS := 36
const RAM_LEAD := 12
const BELL_COOLDOWN := 245
const HERO := &"player"
const RESPONSE := 30
const RESET_STEPS := 24
const PRESSURE_WINDOW := 120
const FORCED := [&"hurt",&"broken"]
const FLAT := Vector3(1,0,1)
const RANGE := 2.14
const ADVANCE := [0., .55, -.55, 1.05, -1.05]
const CIRCLE := [0., PI, .54, -.54, PI+.54, PI-.54]
const REASONS := {
	&"offscreen":"屏外不发起攻击", &"spacing":"等待上次攻击后的应对间隔", &"yield":"让同伴先出招",
	&"start":"取得出手机会", &"lock":"已锁定方向或落点", &"reschedule":"受击或顿帧压缩了应对间隔，撤回预警",
	&"regroup":"连续被截招，向侧后方重整", &"prepare":"举槌等待近战结果", &"project":"确认时机，出现落点",
	&"approach":"接近目标", &"retreat":"拉开距离", &"obstacle":"绕开障碍", &"opening":"等待指定首招",
	&"controlled":"受控或浮空", &"frozen":"顿帧中", &"busy":"动作未结束", &"cooldown":"重新寻找时机",
	&"defeated":"已倒地", &"interrupted":"出招中断", &"miss":"攻击落空", &"block":"被格挡",
	&"parry":"被完美招架", &"substitute":"触发替身", &"hit":"命中玩家",
	&"win":"已清场", &"loss":"玩家倒地", &"draw":"同归于尽",
	&"phase_change":"钟壳裂开，进入第二阶段", &"echo":"旧钟印回响", &"echo_break":"回响击穿钟甲",
	&"echo_wait":"等待已释放的回响", &"intercept":"拦截通往鸣钟手的路线", &"transition":"阶段切换中",
}

var ids: Array[StringName] = []
var configs := {}
var hp := {}
var positions := {}
var opening: StringName
var first_move: StringName
var phase := 1
var phase_at := -1
var echo := {}
var _next_bell := 0
var _phase_opener := false
var _follow := false
var visible: Callable
var decisions := {}
var cues := {}
var result: StringName
var response_left := 0
var _previous: StringName
var _members := {}
var _interruptions := 0
var _last_interrupt := -PRESSURE_WINDOW
var _reset_left := 0
var _exit_direction := Vector3.ZERO
var _wait_for := {}
var _history := Ring.new()


func _init(mode: int) -> void:
	_history.capacity = 512
	if mode == 9:
		_add(&"warden", WARDEN, Vector3(2.3,0,0))
		return
	if mode != 7:
		_add(&"fist_1", FIST, Vector3(-.22,0,0))
	if mode == 5:
		_add(&"fist_2", FIST, Vector3(-.86,0,-1.53))
	elif mode in [4,7,8]:
		_add(&"bell_1", BELL, Vector3(2.78,0,-.72))
	if mode == 8:
		_add(&"captain", CAPTAIN, Vector3(.84,0,2.58))


func _add(id: StringName, config: CDCharacterConfig, at: Vector3) -> void:
	ids.append(id)
	configs[id] = config
	positions[id] = at
	hp[id] = {&"fist":120,&"bell":90,&"captain":300,&"warden":1000}[config.graph.graph_id]
	var move := &"punch" if config == FIST else (&"bell" if config == BELL else &"ram")
	_members[id] = {"move":move, "wait":0,"last":&"","turn":0,
			"walk":Vector3.ZERO, "steering":Duel.new(), "heading":Vector3.LEFT, "ready":0}


func prepare_spawns(g, actors: Dictionary) -> void:
	# Secondary body impacts can start a launch without dealing damage.
	# Interrupt the graph as well as the cue, including between flurry hits.
	for id in ids:
		var actor: Actor = actors[id]
		if actor.frozen_this_step or actor.defeated:continue
		if id == &"warden" and g.boss.broken():continue
		if actor.behavior.behavior_id == _members[id].move and _controlled(g,id):
			actor.script_requests.append({"target":&"hurt","priority":200,"order":0,"track":&"collision"})
	if not g.world.skills:return
	var pending: Array = g.world.skills.pending
	for i in range(pending.size()-1,-1,-1):
		var spawn: Dictionary = pending[i]
		if spawn.node != &"bell":continue
		var cue: Dictionary = cues.get(spawn.source,{})
		if (spawn.track == &"emit_echo" and phase != 2) or cue.get("execution",-1) != spawn.execution:
			pending.remove_at(i)
		else:
			spawn.point = cue.point


# Read the same authored frames as World; editing the spawn track does not
# move the earlier lock event. Ground skills first sample on the next step.
static func problem(config: CDCharacterConfig) -> String:
	if not config or not config.graph:return "缺少敌人角色或行为图"
	var graph := config.graph.graph_id
	if graph in [&"fist",&"bell"]:return _timeline(config).get("error","")
	if graph not in [&"captain",&"warden"]:return "未识别的遭遇角色 %s" % graph
	if graph == &"captain":
		var missing := Duel.problem(config)
		if not missing.is_empty():return missing
	for key: StringName in (WARDEN_MOVES if graph == &"warden" else Duel.LOCK_LEAD.keys()):
		var error: String = _timeline(config,key).get("error","")
		if not error.is_empty():return error
	return ""


static func _timeline(config: CDCharacterConfig, move: StringName = &"") -> Dictionary:
	if move.is_empty():move = &"bell" if config.graph.graph_id == &"bell" else &"punch"
	var bell := move == &"bell"
	var node := config.graph.node_for(move)
	if not node or not node.definition or node.definition.behavior_id != move:
		return {"error":"敌人缺少招式 %s" % move}
	var definition := node.definition
	if move in Duel.LOCK_LEAD:
		var first := Duel.strike(definition)
		var final := Duel.strike(definition,definition.frame_count-1)
		if not first or not final or first.regions.is_empty() or final.regions.is_empty():
			return {"error":"%s 缺少攻击区域或关联窗口" % move}
		var lead: int = RAM_LEAD if config.graph.graph_id == &"warden" and move == &"ram" else Duel.LOCK_LEAD[move]
		if first.start_frame < lead:return {"error":"%s 蓄势时间不足" % move}
		return {"move":move,"lock":first.start_frame-lead,"track":first.track_id,
				"segment":first.track_id,"first":first.start_frame,"release":first.start_frame,
				"end":final.end_frame,"region":first.regions[0]}
	var hit: CDBehaviorTrack
	var repeat: CDBehaviorTrack
	var lock := -1
	for track: CDBehaviorTrack in definition.tracks:
		if track.track_id == &"emit_echo" and config.graph.graph_id == &"warden":
			repeat = track
			continue
		if track.kind == &"event" and track.track_id == &"lock":lock = track.start_frame
		if track.kind in [&"attack",&"spawn"]:
			if hit:return {"error":"%s 仅支持一个独立的伤害段" % move}
			hit = track
	if not hit or hit.track_id != (&"emit_bell" if bell else &"punch_strike"):
		return {"error":"落钟缺少 emit_bell 生成轨" if bell else "直拳缺少 punch_strike 攻击段"}
	if lock < 1 or lock >= hit.start_frame:return {"error":"lock 事件应在起手后、攻击或生成之前"}
	var windup := definition.find_window(&"windup")
	if not windup or windup.start_frame != 0 or windup.end_frame < lock:
		return {"error":"windup 窗口应覆盖起手至 lock 前的全部帧"}
	var skill := hit.skill
	if bell:
		if hit.kind != &"spawn" or not skill or skill.mode != CDSkillDef.Mode.GROUND or skill.segment != &"bell_drop" or skill.regions.is_empty():
			return {"error":"emit_bell 需生成带攻击区域的地面定点技能 bell_drop"}
		if config.graph.graph_id == &"warden" and (not repeat or repeat.kind != &"spawn" or not repeat.skill
				or repeat.skill.segment != &"bell_echo" or repeat.skill.mode != CDSkillDef.Mode.GROUND
				or repeat.skill.regions.is_empty() or repeat.skill.end_with_source
				or repeat.start_frame != hit.start_frame or repeat.skill.active_from != skill.active_from + 96):
			return {"error":"悬钟需同时生成 emit_bell 和 emit_echo，回响应延迟 96 步"}
	else:
		var reversal := definition.find_window(&"reversal")
		if hit.kind != &"attack" or hit.regions.is_empty() or not reversal or reversal.follow_attack != hit.track_id:
			return {"error":"直拳需具有攻击区域及关联的 reversal 反击窗口"}
	return {"move":move, "lock":lock, "track":hit.track_id,
			"segment":skill.segment if skill else hit.track_id,
			"release":hit.start_frame,
			"first":hit.start_frame + 1 + skill.active_from if skill else hit.start_frame,
			"end":hit.start_frame + 1 + skill.active_until if skill else hit.end_frame,
			"region":skill.regions[0] if skill else hit.regions[0]}


func _timing(id: StringName) -> Dictionary:
	return _timeline(configs[id],_members[id].move)


func _controlled(g, id: StringName) -> bool:
	if id == &"warden" and g.boss.busy():return true
	return g.push.velocity.has(id) or (g.assassin and g.assassin.held(id)) or (g.mage and g.mage.held(id))


# Do not cut through a throw, a hit reaction or the first phase's final
# independent attack. The resource, posture and position all stay live.
func _phase_check(g) -> void:
	if phase != 1 or not ids.has(&"warden"):return
	var actor: Dictionary = g.report.actors[&"warden"]
	var health: int = g.world.values.health(&"warden")
	if health <= 0 or health > hp[&"warden"] / 2 or actor.freeze > 0:return
	if actor.behavior != &"idle" or _controlled(g,&"warden") or g._airborne(&"warden"):return
	if not cues.is_empty() or (g.world.skills and not g.world.skills.live.is_empty()):return
	phase = 2
	phase_at = g._step
	_phase_opener = true
	_log(g,&"warden",&"decision",&"phase_change",{"health":health,"stage_number":phase})


func waiting_for_shoulder(g) -> bool:
	return _follow and not echo.is_empty() and not g.boss.broken() and g._step + _timeline(configs[&"warden"],&"ram").end + RESPONSE <= echo.due


func _bell_ready(g, m: Dictionary, distance: float) -> bool:
	if g._step < _next_bell or m.last in [&"bell",&"crush"]:return false
	# In phase II, punish pressure after a shoulder break by marking the
	# ground during the existing armour recovery. Keep the normal sweep
	# follow-up after a clean shoulder and the overhead after a sweep.
	var counter_pressure: bool = phase == 2 and m.last == &"ram" and g._step < g.boss.recovery_end
	return counter_pressure or distance > 3.4 or m.turn % 4 == 3


func _leader(g, id: StringName, at: Vector3, goal: Vector3, blocked: Dictionary) -> StringName:
	var m: Dictionary = _members[id]
	var distance := at.distance_to(goal)
	var forced: bool = not first_move.is_empty() and (opening.is_empty() or opening == id) and (
			first_move in (WARDEN_MOVES if id == &"warden" else Duel.LOCK_LEAD.keys()))
	var reach := 2.2
	var approach := goal
	if id == &"warden":
		if phase == 2 and g._step < phase_at + CHANGE_STEPS:return &"transition"
		if not echo.is_empty():
			# End the shoulder in time to clear the second bell. Missing the
			# window never postpones the independently ticking area.
			m.move = &"ram"
			if not waiting_for_shoulder(g):
				return &"echo_wait"
		elif _phase_opener:
			m.move = &"bell"
		elif forced:
			m.move = first_move
		elif m.turn == 0:
			m.move = &"ram"
		elif _bell_ready(g,m,distance):
			m.move = &"bell"
		elif distance > 2.6:
			m.move = &"ram"
		elif m.last == &"ram":
			m.move = &"sweep"
		elif m.last == &"sweep":
			m.move = &"crush"
		else:
			m.move = &"ram"
		reach = 6.3 if m.move in [&"ram",&"bell"] else 2.65
	else:
		var solo: bool = g.alive() == 1
		if forced:
			m.move = first_move
		elif solo and distance > 4.2 and m.last != &"leap":
			m.move = &"leap"
		elif solo and _interruptions > 0 and g._step - _last_interrupt <= PRESSURE_WINDOW:
			# A long windup just lost to a close punish. Try the quicker
			# left hook, or cover the player's approach after stepping out.
			m.move = &"flurry" if distance <= 2.2 else &"sweep"
		elif solo:
			m.move = [&"crush",&"ram",&"flurry",&"sweep"][m.turn % 4]
		else:
			m.move = [&"sweep",&"flurry",&"ram"][m.turn % 3]
			if g._live(&"bell_1"):
				var bell: Vector3 = g.pos(&"bell_1") * FLAT
				if goal.distance_to(bell) < 3.7:
					approach = goal.lerp(bell,.45)
					if m.last != &"sweep":m.move = &"sweep"
		reach = 6.9 if m.move == &"leap" else (2.68 if m.move == &"sweep" else 2.2)
	if not blocked.is_empty() or distance > reach:
		var route := Duel.obstruction(g.space,at,approach)
		m.walk = m.steering._steer(at,approach,route) * 1.28
		if id == &"captain" and route.is_empty():
			m.walk = _lane(g,id,goal,m.walk)
		if not blocked.is_empty():return &"obstacle"
		return &"intercept" if approach != goal else &"approach"
	if id == &"captain":
		# Keep working a flank while a partner owns the attack or recovery
		# interval. choose() clears walk when the leader takes the turn.
		var side := at.direction_to(goal).cross(Vector3.UP)
		m.walk = _lane(g,id,goal,side * 1.65,true)
		if not cues.is_empty():
			m.wait += 1
			return &"spacing"
	return &""


# This is ordinary idle movement. Only neutral steps spend the regroup,
# so hit stop, a launch or a throw cannot turn it into a free escape.
func _regroup(g, id: StringName, goal: Vector3) -> bool:
	var away: Vector3 = g.pos(id)*FLAT - goal*FLAT
	if away.length() > 2.65 or g._step - _last_interrupt > PRESSURE_WINDOW:
		_reset_left = 0
		return false
	if _exit_direction.is_zero_approx() or not _clear(g,id,_exit_direction):
		away = away.normalized() if away.length_squared() > .001 else -_members[id].heading
		var side := away.cross(Vector3.UP)
		if side.dot(g.pos(id)) > 0.:side = -side
		_exit_direction = Vector3.ZERO
		for direction: Vector3 in [(away+side).normalized(),(away-side).normalized(),side,-side,away]:
			if _clear(g,id,direction):
				_exit_direction = direction
				break
		if _exit_direction.is_zero_approx():
			_reset_left = 0
			return false
	_members[id].walk = _exit_direction * 3.4
	_reset_left -= 1
	return true


func _available(g, id: StringName, seen: Vector3) -> StringName:
	var m: Dictionary = _members[id]
	var actor: Dictionary = g.report.actors[id]
	m.walk = Vector3.ZERO
	if actor.defeated:return &"defeated"
	if _controlled(g,id) or g._airborne(id):return &"controlled"
	if actor.freeze > 0:return &"frozen"
	if actor.behavior != &"idle":return &"busy"
	if id == &"captain" and _reset_left > 0 and _regroup(g,id,seen):return &"regroup"
	var at: Vector3 = g.pos(id) * FLAT
	var goal := seen * FLAT
	var delta := goal - at
	var distance := delta.length()
	var toward := delta.normalized()
	var blocked := Duel.obstruction(g.space,at,goal)
	var bell: bool = m.move == &"bell"
	if id in [&"warden",&"captain"]:
		var reason := _leader(g,id,at,goal,blocked)
		if not reason.is_empty():return reason
	elif not blocked.is_empty() or distance > (6.0 if bell else RANGE):
		# Following the melee detour around the same pier puts the ringer
		# directly behind the captain. Seek a firing angle on the open
		# inside lane while the front line advances around the corner.
		if bell and g.drill == g.SQUAD and not blocked.is_empty() and distance < 6.:
			var side := toward.cross(Vector3.UP)
			if side.dot(at) > 0.:side = -side
			m.walk = _lane(g,id,goal,side*2.35,true)
			if not m.walk.is_zero_approx():return &"obstacle"
		m.walk = m.steering._steer(at,goal,blocked)
		if blocked.is_empty():m.walk = _lane(g,id,goal,m.walk)
		return &"obstacle" if not blocked.is_empty() else &"approach"
	elif bell:
		# Break away on a diagonal at a pillar. Once cornered, take the
		# next safe cast instead of fleeing tangentially forever.
		if distance < 4.0:
			if g.drill == g.SQUAD or _clear(g,id,-toward):
				m.walk = _lane(g,id,goal,-toward * 2.4)
			if m.walk.dot(-toward) > 1.:return &"retreat"
		if g.drill == g.SQUAD and (distance < 4.0 or (distance < 4.8 and not cues.is_empty())):
			m.walk = _lane(g,id,goal,-toward.cross(Vector3.UP) * 1.3,true)
	else:
		var side := toward.cross(Vector3.UP) * (-1.0 if id == &"fist_2" else 1.0)
		m.walk = _lane(g,id,goal,(side + toward * (distance - 1.9)) * 1.35,true)
	if visible.is_valid() and not visible.call(id):return &"offscreen"
	if g._step < m.ready:return &"cooldown"
	if not opening.is_empty() and id != opening and ids.has(opening) and g._live(opening):
		return &"opening"
	return &""


# Use a short lookahead so moving enemies fan out before they reach the
# body collision radius. Compare both flanks when waiting; when approaching,
# require forward progress. Only use the last position visible to the group.
func _lane(g, id: StringName, goal: Vector3, wish: Vector3, orbit := false) -> Vector3:
	if g.drill != g.SQUAD:
		if orbit and not _clear(g,id,wish.normalized()):return Vector3.ZERO
		return wish
	var m: Dictionary = _members[id]
	var at: Vector3 = g.pos(id) * FLAT
	var right := Vector3(8.5,0,-2.6).normalized() # Fixed court yaw
	var heading := wish.normalized()
	var best := -INF
	var result := Vector3.ZERO
	var radius := 4.7 if id == &"bell_1" else (2.28 if id == &"captain" else 1.88)
	for turn: float in (CIRCLE if orbit else ADVANCE):
		var path := heading.rotated(Vector3.UP,turn)
		if not _clear(g,id,path):continue
		var next := at + path * .75
		# Prefer continuity over changing sides as the target takes a step.
		var score := path.dot(m.get("pace",Vector3.ZERO)) * .6
		if orbit:
			score -= absf(next.distance_to(goal) - radius) * .6
			score += cos(turn) * .33
		else:
			score += cos(turn) * 2.
		for other in ids:
			if other == id or not g._live(other):continue
			var gap: Vector3 = next - g.pos(other) * FLAT
			var distance := gap.length()
			# Keep physical clearance first, then separate nearby silhouettes.
			score -= maxf(0.,1.55-distance)*3.
			score -= maxf(0.,1.08-absf(gap.dot(right))) * (1.-smoothstep(1.2,2.2,distance))
		if score > best:
			best = score
			result = path
	m.pace = result
	return result * wish.length()


func _clear(g, id: StringName, direction: Vector3) -> bool:
	var body: CharacterBody3D = g.space.bodies[id]
	var travel := direction * .42
	var next := body.position + travel
	if maxf(absf(next.x),absf(next.z)) > g.LIMIT or body.test_move(body.global_transform,travel):
		return false
	for other in ids:
		if other != id and g._live(other) and next.distance_to(g.pos(other)) < .95:return false
	return true


# Number of steps from now until another member may connect. A long
# telegraph can overlap a shorter one, but never their damage intervals.
func _earliest(g, before: int) -> int:
	var delay := response_left
	for other: StringName in cues:
		var c: Dictionary = cues[other]
		if c.start >= before:continue
		var freeze := 0 if c.has("entity") else int(g.report.actors[other].freeze)
		delay = maxi(delay, c.end - c.frame - 1 + freeze + RESPONSE)
	var hero: Dictionary = g.report.actors[HERO]
	if hero.behavior in FORCED:
		delay = maxi(delay, RESPONSE + g.config.graph.node_for(hero.behavior).definition.frame_count - int(hero.frame))
	return delay + int(hero.freeze)


func _precedes(a: StringName, b: StringName) -> bool:
	if _members[a].wait != _members[b].wait:return _members[a].wait > _members[b].wait
	if _previous in [a,b]:return b == _previous
	# Establish the close threat before the long warning on the first frame.
	if _members[a].move != _members[b].move and &"punch" in [_members[a].move,_members[b].move]:
		return _members[a].move == &"punch"
	return String(a) < String(b)


func choose(g, inputs: Array) -> void:
	if not result.is_empty():return
	_phase_check(g)
	var candidates: Array[StringName] = []
	var seen: Vector3 = g._seen()
	var earliest := _earliest(g,g._step)
	for id in ids:
		var m: Dictionary = _members[id]
		var reason := _available(g,id,seen)
		if cues.has(id):
			var c: Dictionary = cues[id]
			# A late hit or freeze can consume the margin predicted at startup.
			# Abandon a windup through its graph, never retime a committed hit.
			if id not in [&"captain",&"warden"] and not c.locked and g.report.actors[id].freeze == 0 and c.first - c.frame - 1 < _earliest(g,c.start):
				inputs.append({"actor":id, "intent":&"yield_turn", "ttl":1})
				m.ready = g._step + 12
				if c.has("partner"):_wait_for[c.partner] = true
				reason = &"reschedule"
		elif reason.is_empty():
			m.wait += 1
			# Learn per partner. After a cancelled overlap the ringer waits
			# for that attacker's turn to end until it sees a clean whiff.
			var wait_for_melee: bool = m.move == &"bell" and cues.size() == 1 and _wait_for.has(cues.keys()[0])
			if not wait_for_melee and cues.size() < 2 and _timing(id).first >= earliest:
				candidates.append(id)
				continue
			reason = &"spacing"
		_decide(g,id,reason)
	if candidates.is_empty():return
	candidates.sort_custom(_precedes)
	for id in candidates:
		if id != candidates[0]:
			_decide(g,id,&"yield")
			continue
		var m: Dictionary = _members[id]
		m.walk = Vector3.ZERO
		_decide(g,id,&"start")
		var intent := {"actor":id,"intent":m.move,"ttl":1}
		if m.move == &"bell":intent["ground_point"] = seen * FLAT
		inputs.append(intent)


func _decide(g, id: StringName, reason: StringName) -> void:
	var m: Dictionary = _members[id]
	var changed: bool = decisions.get(id,{}).get("reason",&"") != reason
	decisions[id] = {"world_step":g._step, "reason":reason, "intent":m.move, "wait":m.wait}
	if changed and reason != &"start":_log(g,id,&"decision",reason,{"wait":m.wait})


func _aim(g, id: StringName, c: Dictionary, m: Dictionary, at: Vector3, seen: Vector3) -> void:
	var heading := at.direction_to(seen)
	if heading != Vector3.ZERO:m.heading = heading
	c.point = at + m.heading * c.offset
	if c.move == &"bell":c.point = seen
	if c.move == &"sweep":c.point = at
	if c.move == &"ram" and id == &"warden":
		var travel: Vector3 = m.heading * clampf(at.distance_to(seen) - 1.4,0.,5.)
		var body: CharacterBody3D = g.space.bodies[id]
		var hit := body.move_and_collide(travel,true)
		if hit:travel = hit.get_travel() * FLAT
		c.origin = at
		c.stop = at + travel
		c.point = c.stop + m.heading * c.offset
	if c.frame >= c.lock:
		c.locked = true
		_log(g,id,&"decision",&"lock",{"point":c.point})


func motion(g, id: StringName, actor: Actor) -> Dictionary:
	var m: Dictionary = _members[id]
	if id == &"warden" and g.boss.busy():
		return {"walk":Vector3.ZERO,"facing":-g.space.bodies[id].basis.z}
	var seen: Vector3 = g._seen() * FLAT
	var at: Vector3 = g.pos(id) * FLAT
	var heading := at.direction_to(seen)
	var attacking: bool = actor.behavior.behavior_id == m.move
	if attacking and actor.frame == 0:
		var timing := _timing(id)
		var region: CDAttackRegion = timing.region
		timing.erase("region")
		timing.merge({"frame":0,"start":g._step,"execution":actor.execution,
				"point":seen,"locked":false,"connected":false,
				"offset":-region.offset.z,
				"radius":region.radius + (float(g.space.hurtboxes[HERO][0].radius) if m.move != &"bell" else 0.)})
		if timing.move == &"sweep":
			timing.radius += timing.offset
			timing.yaw_from = region.yaw_start_degrees
			timing.yaw_arc = region.yaw_travel_degrees
		# The ringer may raise its mallet before another actor's turn ends.
		# The floor is still free until the previous danger resolves.
		timing.preparing = timing.move == &"bell" and g.drill == g.SQUAD and cues.size() == 1
		if timing.preparing:timing.partner = cues.keys()[0]
		cues[id] = timing
		_previous = id
		opening = &""
		first_move = &""
		if id == &"warden":
			m.last = m.move
			m.turn += 1
			_phase_opener = false
			_follow = false
			if m.move == &"bell":_next_bell = g._step + BELL_COOLDOWN
		_log(g,id,&"decision",&"start",{"wait":m.wait})
		if timing.preparing:_log(g,id,&"decision",&"prepare")
		m.wait = 0
	if attacking and cues.has(id):
		var c: Dictionary = cues[id]
		if not c.has("entity"):
			c.frame = actor.frame
			if c.preparing and (cues.size() == 1 or c.frame >= maxi(0,c.lock - 7)):
				c.preparing = false
				_log(g,id,&"decision",&"project")
			if id == &"captain" and c.frame >= c.first and not c.has("swung"):
				c.swung = true
				m.last = m.move
				m.turn += 1
				_interruptions = 0
			if c.move == &"flurry":
				var segment := Duel.strike(actor.behavior,actor.frame)
				if segment.track_id != c.segment:
					c.first = segment.start_frame
					c.release = c.first
					c.track = segment.track_id
					c.segment = c.track
					c.lock = c.first - int(Duel.LOCK_LEAD.flurry)
					c.locked = false
					c.offset = -segment.regions[0].offset.z
					c.radius = segment.regions[0].radius + float(g.space.hurtboxes[HERO][0].radius)
					c.connected = false
			if not c.locked:_aim(g,id,c,m,at,seen)
			if c.move == &"leap":
				var speed: Vector3 = m.steering.leap_velocity(g.space.bodies[id],seen-at,actor.frame,actor.behavior)
				c.point = m.steering.landing + m.heading * c.offset
				return {"walk":Vector3.ZERO,"facing":m.heading,"velocity":speed}
			if id == &"warden" and c.move == &"ram" and c.locked and actor.frame < c.first:
				var u := float(actor.frame + 1 - c.lock) / float(c.first - c.lock)
				var speed: Vector3 = (c.origin.lerp(c.stop,smoothstep(0.,1.,u))-at)*60.
				return {"walk":Vector3.ZERO,"facing":m.heading,"velocity":speed}
	elif not attacking and heading != Vector3.ZERO:
		m.heading = heading
	return {"walk":m.walk if actor.behavior.behavior_id == &"idle" else Vector3.ZERO, "facing":m.heading}


func _born(g, event: Dictionary) -> void:
	var e: Dictionary = event.detail
	if e.track == &"emit_echo":
		var skill: CDSkillDef = g.world.skills.live[e.entity].skill
		echo = {"point":e.position,"birth":e.birth,"due":e.birth+1+skill.active_from,
				"entity":e.entity,"execution":e.execution,"frame":e.frame,
				"radius":skill.regions[0].radius,"height":skill.height}
		_follow = true
	elif cues.has(event.actor):
		cues[event.actor].entity = e.entity
		cues[event.actor].birth = e.birth


func _resolve_echo(g) -> void:
	if echo.is_empty():return
	if g._step == echo.due and g._live(&"warden"):
		var feet: Vector3 = g.pos(&"warden")
		var caught: bool = absf(feet.y - echo.point.y) <= echo.height and (feet * FLAT).distance_to(echo.point) <= echo.radius
		caught = caught and Duel.obstruction(g.space,echo.point,feet).is_empty()
		_log(g,&"warden",&"exchange",&"echo_break" if caught else &"echo",{
				"entity":echo.entity,"source":&"bell","segment":&"bell_echo","track":&"emit_echo",
				"execution":echo.execution,"frame":echo.frame,"position":echo.point,"due":echo.due,
				"target_actor":&"warden" if caught else &""})
		if caught:g.boss.damage(50,&"echo")
		response_left = RESPONSE
	if g._step >= echo.due or not g.world.skills.live.has(echo.entity):
		echo.clear()
		_follow = false


func observe(g) -> void:
	var report: Dictionary = g.report
	var hero: Dictionary = report.actors[HERO]
	if not g._frozen and g.action not in FORCED and hero.behavior not in FORCED:
		response_left = maxi(0,response_left-1)
	# After emission, the entity and its last damaging tick advance even if
	# the caster has changed action or entered hit stop.
	for c: Dictionary in cues.values():
		if c.has("entity"):c.frame = c.release + report.step - c.birth
	for event: Dictionary in report.events:
		if event.kind == "entity" and event.detail.reason == "born":_born(g,event)
		if event.actor == HERO and event.kind in ["hit","block"] and cues.has(event.source):
			var c: Dictionary = cues[event.source]
			if event.source_execution != c.execution or event.id != c.segment:continue
			c.connected = true
			var outcome := StringName(event.kind)
			if outcome == &"block":
				if g.is_parry(event.source):outcome = &"parry"
				elif event.behavior == &"substitute":outcome = &"substitute"
			_log(g,event.source,&"exchange",outcome,{"target_actor":HERO,"damage":event.damage,
					"defender_action":event.behavior,"defender_frame":event.frame,"defender_execution":event.execution})
	for id: StringName in cues.keys():
		var c: Dictionary = cues[id]
		var actor: Dictionary = report.actors[id]
		if c.move in [&"punch",&"flurry",&"crush"] or (c.move == &"ram" and id == &"captain"):
			# A sidestepping neighbour can still nudge the fist guard. Only
			# its heading is locked; the hitbox remains attached to the body.
			c.point = g.pos(id) * FLAT + _members[id].heading * c.offset
		elif c.move == &"sweep":c.point = g.pos(id) * FLAT
		var cancelled: bool = actor.defeated or actor.execution != c.execution or _controlled(g,id)
		if c.has("entity"):
			cancelled = not g.world.skills.live.has(c.entity) and c.frame < c.end - 1
		if c.frame >= c.first and c.frame < c.end:response_left = RESPONSE
		if cancelled or c.frame >= c.end - 1:
			if not cancelled and not c.connected:_wait_for.erase(id)
			if id == &"captain" and cancelled and not actor.defeated and not c.has("swung"):
				_interruptions = _interruptions + 1 if report.step - _last_interrupt <= PRESSURE_WINDOW else 1
				_last_interrupt = report.step
				if _interruptions >= 2:
					_reset_left = RESET_STEPS
					_exit_direction = Vector3.ZERO
			if not c.connected:_log(g,id,&"exchange",&"interrupted" if cancelled else &"miss")
			cues.erase(id)
			if cancelled:_members[id].wait = 0
	_resolve_echo(g)
	if hero.defeated or g.alive() == 0:
		result = &"draw" if hero.defeated and g.alive() == 0 else (&"loss" if hero.defeated else &"win")
		for id in ids:_log(g,id,&"decision",result)
		cues.clear()
		echo.clear()
	else:
		_phase_check(g)


func _log(g, id: StringName, phase: StringName, reason: StringName, extra := {}) -> void:
	if g.world.trace_capacity <= 0:return
	var c: Dictionary = cues.get(id,{})
	var row := {"world_step":g._step,"actor":id,"phase":phase,"reason":reason,
			"source":_members[id].move,"frame":c.get("frame",0),"graph_path":configs[id].graph.resource_path}
	row.summary = "第 %d 步    %s    %s" % [g._step, id, REASONS.get(reason,reason)]
	for key in ["execution","segment","track","entity"]:
		if c.has(key):row[key] = c[key]
	if phase == &"exchange":row.outcome = reason
	row.merge(extra,true)
	_history.append(row)


func append_trace(trace: Dictionary) -> void:
	var extra := _history.records()
	for row in extra:
		row["revision"] = trace.revision_by_actor[row.actor]
		if row.has("defender_action"):row["defender_revision"] = trace.revision_by_actor[HERO]
	var merged: Array[Dictionary] = []
	var index := 0
	for row: Dictionary in trace.records:
		while index < extra.size() and extra[index].world_step < row.world_step:
			merged.append(extra[index])
			index += 1
		merged.append(row)
	while index < extra.size():
		merged.append(extra[index])
		index += 1
	trace.records = merged
	trace.truncated = trace.truncated or _history.truncated
	if not merged.is_empty():
		trace.first_step = merged.front().world_step
		trace.last_step = merged.back().world_step

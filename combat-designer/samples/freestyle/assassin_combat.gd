extends RefCounted
## The graph owns actions, attack tracks, windows, cooldowns and costs. This
## adapter owns facts spanning multiple actions and both physical bodies.
const World = preload("res://addons/combat_designer/world.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Ring = preload("res://addons/combat_designer/rule_trace.gd")
const Duel = preload("elite_duel.gd")
const HERO := &"player"
const KICKS := [&"kick1", &"kick2", &"kick3"]
const KNIVES := [&"knife1", &"knife2", &"knife3"]
const REVERSIBLE := [&"punch_strike", &"ram_strike", &"flurry_left", &"flurry_right", &"cut1_42"]
const Lotus = preload("lotus_pose.gd")
const FALL_STEPS := Lotus.IMPACT + 1
const BUFFER := 6
const Air = preload("air_motion.gd")

var g: Node3D
var hidden_steps := 0
var hidden: bool:
	get:return hidden_steps > 0
var reason := ""
var _notice_until := 0
var _seen := Vector3.ZERO
var _anchor: StringName
var _back_entry := false
var swap_ok := false
var _countered: StringName
var _controls := {}
var _protection := {}
var _pending := {}
var _slip_heading := Vector3.ZERO
var _cut_execution := -1
var _sample_execution := -1
var _sample_target: StringName
var _victim: StringName
var launch_execution := -1
var air_steps := 0
var kicks := 0
var _confirmed := -1
var _axis := Vector3.FORWARD
var _entry_y := 0.
var grab_steps := 8
var _fall_origin := {}
var _trace := Ring.new()
var _rear_hit := false
var _launch_hit := false
var _hidden_start := -1

func _init(owner: Node3D) -> void:
	g = owner
	_trace.capacity = 512

func _log(what: String, id: StringName = &"", extra: Dictionary = {}) -> void:
	if g.world.trace_capacity <= 0:return
	var row := {"actor":HERO, "world_step":g._step, "source":g.action, "frame":g.frame,
			"phase":"assassin", "reason":what, "target_actor":id,
			"launch_execution":launch_execution, "air_steps":air_steps, "kicks":kicks,
			"hidden":hidden_steps, "stamina":g.world.values.stamina(HERO)}
	row.merge(extra,true)
	_trace.append(row)

func append_trace(report: Dictionary) -> void:
	for row: Dictionary in _trace.records():
		row.graph_path = g.config.graph.resource_path
		row.revision = report.revision_by_actor[HERO]
		report.records.append(row)
	report.records.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:return a.world_step < b.world_step)
	report.truncated = report.truncated or _trace.truncated

func _notice(text: String) -> void:
	reason = text
	_notice_until = g._step + 50
	_log(text,g.target)

func _def(action: StringName) -> CDBehaviorDef:
	return g.config.graph.node_for(action).definition

func cooldown(action: StringName) -> int:
	return g.report.actors[HERO].cooldowns.get(action,0)

func status(id: StringName) -> StringName:
	return _controls[id].kind if held(id) else &""

func held(id: StringName) -> bool:
	return _controls.has(id)

func remaining(id: StringName) -> int:
	return _controls[id].left if held(id) else 0

func protection(id: StringName) -> int:
	return _protection.get(id,0)

func _control(id: StringName, kind: StringName, duration := 0) -> void:
	_controls[id] = {"kind":kind, "left":duration, "age":0}
	var info := {"duration":duration}
	if kind in [&"stun",&"paralyzed"] or (kind == &"launched" and g.action == &"launch"):
		info.merge({"execution":g._last_action,"segment":g.action,"track":g.action})
		if kind == &"stun":
			info.summary = "背刺命中 %s，眩晕 %d 步。" % [id,duration]
			info.summary += "钟甲仍在，暂不能挑空。" if g.boss and not g.boss.allow_launch() else "可对该目标接影舞叶。"
		elif kind == &"paralyzed":
			info.summary = "木叶旋风命中 %s，瘫痪 %d 步。受伤会醒，无法接影舞叶。" % [id,duration]
		else:
			info.summary = "影舞叶挑空 %s，消耗原目标的眩晕。" % id
	_log(String(kind),id,info)

func _release(id: StringName, why: String) -> void:
	_controls.erase(id)
	_protection[id] = 60
	var info := {"protection":60}
	if why=="awakened":
		info.merge({"execution":g._last_action,"segment":g.action,"track":g.action,
				"summary":"%s 受伤解除瘫痪，进入 60 步控制保护。" % id})
	_log(why,id,info)
	if id == _victim:_unlink()

func _unlink() -> void:
	if status(_victim) == &"grabbed":
		if not g._live(_victim) or not g._airborne(_victim):
			_controls.erase(_victim)
			_protection[_victim] = 60
		else:
			_control(_victim,&"launched")
	_victim = &""
	launch_execution = -1
	_confirmed = -1
	kicks = 0
	air_steps = 0
	_fall_origin.clear()
	_pending.clear()

func visible_position() -> Vector3:
	return _seen if hidden or g.world.node_for(HERO) == &"swap" else g.pos(HERO)

func _reveal() -> void:
	if hidden:_log("revealed",_anchor)
	hidden_steps = 0

func _gain(points: int) -> void:
	g.world.values.commit(HERO,mini(points,10-g.world.values.stamina(HERO)),0)
	g.report.actors[HERO].stamina = g.world.values.stamina(HERO)

func _conceal() -> void:
	hidden_steps = 120
	_hidden_start = g._step
	_log("hidden",_anchor,{"position":g.pos(HERO)})

func _behind(id: StringName) -> bool:
	var away: Vector3 = g.flat(g.pos(HERO)-g.pos(id)).normalized()
	var forward: Vector3 = -g.space.bodies[id].basis.z
	return forward.dot(away) <= -.5

func occluded(source: StringName, target: StringName) -> bool:
	return not Duel.obstruction(g.space,g.pos(source),g.pos(target)).is_empty()

func _gap(id: StringName) -> float:
	return g.flat(g.pos(id)-g.pos(HERO)).length()

func accepts(id: StringName) -> bool:
	if g.action in KICKS or g.action == &"slam":
		return id == _victim and status(id) in [&"launched",&"grabbed"]
	return id == _anchor

func select() -> void:
	var node: StringName = g.world.node_for(HERO)
	# A manual turn may drop a chain, but can never move it to a new victim.
	if g._live(_anchor) and (g.aim.is_zero_approx() or node == &"swap"):
		if hidden or node != &"idle" or (g.manual_target.is_empty() and status(_anchor) == &"stun"):
			g.target = _anchor
	if not _anchor.is_empty() and g.target != _anchor:
		_reveal()
		_pending.clear()
		_unlink()

func can_launch() -> bool:
	if g.boss and not g.boss.allow_launch():return false
	return status(g.target) == &"stun" and g.target == _anchor and g._live(g.target) \
		and g.world.node_for(HERO) in [&"backstab",&"knife1",&"knife2",&"idle"]

func _air_choice(window: StringName) -> bool:
	var hero: Dictionary = g.report.actors[HERO]
	if _victim != g.target or _confirmed != hero.execution or status(_victim) != &"launched":return false
	var def := _def(hero.behavior)
	var link := def.find_window(window)
	if not link or hero.frame >= link.end_frame or hero.frame + BUFFER <= link.start_frame:return false
	if hero.behavior == &"launch":
		var opening := def.find_window(&"airborne")
		if air_steps < 1 or air_steps + 1 >= opening.end_frame or air_steps + BUFFER < opening.start_frame:return false
	elif hero.behavior not in KICKS or not g._airborne(HERO):return false
	for rule: CDBehaviorTransition in g.config.graph.node_for(hero.behavior).rules:
		if rule.window_id==window:
			return (rule.target_distance<=0. or _gap(_victim)<=rule.target_distance) and not occluded(HERO,_victim)
	return false

func can_kick() -> bool:
	return kicks == 0 and g.report.actors[HERO].behavior == &"launch" and _air_choice(&"kick")

func can_grab() -> bool:
	return _air_choice(&"grab")

func can_slip() -> bool:
	var hero: Dictionary = g.report.actors[HERO]
	if hero.behavior not in KNIVES or _cut_execution != hero.execution:return false
	var window := _def(hero.behavior).find_window(&"link")
	return window != null and hero.frame < window.end_frame and hero.frame + BUFFER > window.start_frame

func _input(intent: StringName) -> Dictionary:
	var heading: Vector3 = g.move if intent == &"jump" else Vector3.ZERO
	if intent == &"dodge":heading = _slip_heading
	return {"actor":HERO, "intent":intent, "ttl":1, "aim_direction":heading,
		"aim_target":&"" if intent in [&"dodge",&"jump"] else g.target, "locked_at_press":g.target}

func _map(key: StringName, node: StringName) -> StringName:
	if node == &"launch" or node in KICKS:
		if key == &"attack" and can_grab():return &"grab"
		if key == &"launch" and can_kick():return &"kick1"
		return &""
	match key:
		&"attack":
			if hidden:return &"backstab"
			if node == &"knife1":return &"knife2"
			if node == &"knife2":return &"knife3"
			return &"knife1"
		&"stealth":return &"whirl" if hidden else &"stealth"
		&"substitute":return &"" if hidden else &"substitute"
		&"launch":
			var allowed := can_launch()
			if g.world.trace_capacity > 0:
				var control := status(g.target)
				var why := "目标缺少背刺眩晕"
				if allowed:why = "原目标仍在眩晕，满足挑空前置条件"
				elif control == &"paralyzed":why = "目标处于瘫痪，不能挑空"
				elif control == &"stun":why = "目标或当前招式不允许衔接"
				_log("launch_gate",g.target,{"control":control,"remaining":remaining(g.target),
						"eligible":allowed,"source":node,"execution":g.report.actors[HERO].execution,
						"summary":"F · 影舞叶    %s    %s" % [g.target,why]})
			if allowed:return &"launch"
			_notice("需要背刺眩晕")
		&"dodge",&"jump":return key
	return &""

func clear_buffered_inputs() -> void:
	_pending.clear()

func sample(inputs: Array, keys: Array) -> void:
	if g._step >= _notice_until:reason = ""
	var hero: Dictionary = g.report.actors[HERO]
	if hero.execution != _sample_execution or _sample_target != g.target:
		_pending.clear()
		_sample_execution = hero.execution
		_sample_target = g.target
	for key: StringName in keys:
		var intent := _map(key,hero.behavior)
		if intent.is_empty():continue
		if intent == &"stealth" and (not g._live(g.target) or g._airborne(g.target) or _gap(g.target)>4.5):
			_notice("潜行需要 4.5 m 内的地面目标")
			continue
		if intent in [&"backstab",&"whirl"] and protection(g.target)>0:
			_notice("目标处于控制保护")
			continue
		if cooldown(intent)>0:
			_notice("招式冷却中")
			continue
		var node: CDBehaviorNode = g.config.graph.node_for(hero.behavior)
		for rule: CDBehaviorTransition in node.rules:
			if rule.intent != intent:continue
			if hero.stamina < rule.cost:
				_notice("还差 %d 点内力" % (rule.cost-hero.stamina))
				break
			# Keep the direction of a brief Shift tap across hit stop and
			# the link buffer, including when the stick returns to neutral.
			if intent == &"dodge":
				_slip_heading = -g.face if g.move.is_zero_approx() else g.move
			_pending[intent] = BUFFER
			break
	if hero.freeze>0:return
	# One F commits to the pursuit. A confirmed pass offers its next Graph
	# edge automatically. The higher-priority grab can still win on this tick.
	if hero.behavior in KICKS and kicks in [1,2] and _air_choice(&"kick"):
		var link := _def(hero.behavior).find_window(&"kick")
		if hero.frame >= link.start_frame:
			inputs.append(_input(KICKS[kicks]))
	for intent: StringName in _pending.keys():
		_pending[intent] -= 1
		if _pending[intent] <= 0:_pending.erase(intent)
		if intent in KNIVES and hidden:continue
		if intent == &"launch" and not can_launch():continue
		if intent in [&"backstab",&"whirl"] and not hidden:continue
		if intent == &"grab" and not can_grab():continue
		if intent in KICKS and not can_kick():continue
		if hero.behavior == &"launch":
			var w := _def(&"launch").find_window(&"airborne")
			if air_steps+1 < w.start_frame or air_steps+1 >= w.end_frame:continue
		inputs.append(_input(intent))

# Sweep the actual combat capsule against the scene. Combatants share a
# nonblocking collision layer, so test the third bodies separately.
func _free_path(id: StringName, partner: StringName, to: Vector3) -> bool:
	var body: CharacterBody3D = g.space.bodies[id]
	var p := body.position
	if g.on_deck(to).distance_to(g.flat(to)) > .001:return false
	if body.test_move(body.global_transform,to-p):return false
	for other: StringName in g.targets:
		if other == id or other == partner or not g._live(other):continue
		var q: Vector3 = g.pos(other)
		var nearest := Geometry3D.get_closest_point_to_segment(g.flat(q),g.flat(p),g.flat(to))
		if g.flat(q).distance_to(nearest)<.64 and q.y<maxf(p.y,to.y)+1.52 and q.y>minf(p.y,to.y)-1.52:
			return false
	return true

func _swap_point() -> bool:
	var forward: Vector3 = -g.space.bodies[_anchor].basis.z
	for degrees: float in [0.,35.,-35.]:
		var point: Vector3 = g.pos(_anchor)-forward.rotated(Vector3.UP,deg_to_rad(degrees))*1.15
		if absf(point.y - g.pos(HERO).y)>.1:continue
		point.y = g.pos(HERO).y
		if _free_path(HERO,_anchor,point):
			g.destination = g.flat(point)
			return true
	return false

func begin(actor: World.Actor) -> void:
	var node := actor.behavior.behavior_id
	if node in [&"jump",&"dodge",&"hurt",&"dead"]:_reveal()
	if node == &"idle":return
	if node not in KICKS and node not in [&"grab",&"slam"]:
		_anchor = g.target
	if node == &"swap":swap_ok = false
	if not g._live(_anchor):return
	var toward: Vector3 = g.flat(g.pos(_anchor)-g.pos(HERO))
	if node not in [&"dodge",&"jump"] and not toward.is_zero_approx():g.face = toward.normalized()
	if node == &"stealth":
		_back_entry = _behind(_anchor)
		g.destination = g.start+g.face*maxf(0.,toward.length()-1.15)
	elif node == &"swap":
		swap_ok = _swap_point()
		if not swap_ok:_notice("背后受阻")
	elif node in KNIVES:
		g.destination = g.start+g.face*clampf(toward.length()-1.05,0.,1.45)
	elif node in KICKS:
		_axis = g.face
		_entry_y = g.pos(HERO).y-g.pos(_anchor).y
	elif node == &"grab":
		grab_steps = actor.behavior.find_window(&"close" if kicks>0 else &"direct").end_frame

func _fall(id: StringName) -> Vector3:
	var origin: Vector3 = _fall_origin[id]
	# Let the victim invert at the apex, then accelerate towards the
	# courtyard. Both capsules end their sweep on the same physical tick.
	var goal := origin
	goal.y = Air.drop_height(origin.y,g.frame)
	return (goal-g.pos(id))*60.+Vector3.UP*Space.GRAVITY/60.

func hold(id: StringName) -> void:
	var body: CharacterBody3D = g.space.bodies[id]
	var facing := -body.basis.z
	var velocity := Vector3.UP*body.velocity.y
	if g.action == &"grab" and id == _victim and g.frame<grab_steps:
		var toward: Vector3 = g.flat(g.pos(HERO)-body.position)
		var yaw := facing.signed_angle_to(toward,Vector3.UP)
		facing = facing.rotated(Vector3.UP,yaw / float(grab_steps-g.frame))
	elif status(id) == &"grabbed" and g.action == &"slam" and g.frame<FALL_STEPS:
		facing = g.flat(g.pos(HERO)-g.pos(id)).normalized()
		velocity = _fall(id)
	g.space.drive(id,Vector3.ZERO,facing)
	g.space.set_velocity(id,velocity)

func _break_pair(actor: World.Actor, cause := "unsafe_landing") -> void:
	# The partner immediately resumes its own ballistic fall. No landing
	# strike remains active, even if the interruption happens on the last step.
	_log(cause,_victim)
	_unlink()
	actor.script_requests.append({"target":&"fall","priority":200,"order":0,"track":&"release"})

# Both the playable scene and Editor Test move the real capsule. The locked
# direction survives the crossover, including the instant the gap is zero.
func _pass_point(actor: World.Actor, target: CharacterBody3D) -> Vector3:
	var action: StringName = g.action
	var hit := actor.behavior.attack_for(action).start_frame
	var center := target.position
	center.y += (target.velocity.y-Space.GRAVITY/60.)/60.
	if Air.turns_back(action,g.frame-hit):g.face = -_axis
	return Air.pass_point(action,g.frame,hit,_axis,center,(g.start-g.flat(center)).dot(_axis),_entry_y)

func motion(actor: World.Actor) -> bool:
	var action: StringName = g.action
	if action in [&"idle",&"jump"]:return false
	var body: CharacterBody3D = g.space.bodies[HERO]
	var p := body.position
	var goal: Vector3 = g.flat(p)
	var y := body.velocity.y
	var f: int = g.frame
	if action in [&"stealth",&"swap"] or action in KNIVES:
		var def := _def(action)
		var n := def.frame_count
		if action == &"stealth":n = def.find_window(&"approach").end_frame
		elif action in KNIVES:n = def.attack_for(action).start_frame+1
		goal = g.start.lerp(g.destination,smoothstep(0,n,f+1))
		if action == &"swap" and g._live(_anchor):
			var turn: Vector3 = g.flat(g.pos(_anchor))-goal
			if not turn.is_zero_approx():g.face = turn.normalized()
	elif action == &"dodge":
		goal = g.start + g.evade_heading*2.2*smoothstep(0,13,f+1)
	elif action == &"fall":
		goal += g.move*.035
	elif action == &"slam" and f < FALL_STEPS:
		if not g._live(_victim) or not _safe_landing():
			_break_pair(actor)
			y = minf(y,0.)
		else:
			y = _fall(HERO).y
	elif action == &"slam":
		# Step clear only after the landing stop. The entire release still
		# uses the courtyard capsule, including when our back is against a pier.
		var retreat: Vector3 = g.start-g.face*.41*smoothstep(FALL_STEPS,FALL_STEPS+9,f)
		if _free_path(HERO,_anchor,retreat+Vector3.UP*p.y):goal = retreat
	elif (action in KICKS or action==&"grab") and not g._live(_victim):
		# Losing the target mid-flight must not preserve the scripted takeoff
		# velocity or allow us to retarget a different airborne combatant.
		y = minf(0.,y)
		actor.script_requests.append({"target":&"fall","priority":200,"order":0,"track":&"release"})
	elif action in KICKS:
		var age := f-actor.behavior.attack_for(action).start_frame
		if age>0 and _confirmed!=actor.execution:
			# A miss must release tracking, even if the previous hit was valid.
			y = minf(0.,y)
		elif action==&"kick3" and age>4:
			# Leave the juggle on a ballistic arc unless the player grabs.
			if age==5:y = minf(y,0.)
		else:
			var next := _pass_point(actor,g.space.bodies[_victim])
			if _free_path(HERO,_victim,next):
				goal = g.flat(next)
				y = (next.y-p.y)*60.+Space.GRAVITY/60.
			else:
				_break_pair(actor,"blocked_pass")
				y = minf(0.,y)
	elif action == &"grab":
		var n := grab_steps
		if f<n:
			var other: CharacterBody3D = g.space.bodies[_victim]
			var toward: Vector3 = g.flat(other.position-p)
			if not toward.is_zero_approx():g.face = toward.normalized()
			var next := other.position.y+(other.velocity.y-Space.GRAVITY/60.)/60.
			var point := Air.close_point(p,other.position,next,g.face,n-f)
			goal = g.flat(point)
			y = (point.y-p.y)*60.+Space.GRAVITY/60.
		elif f==n:
			# A missed chase must not carry the last tracking velocity aloft.
			y = minf(y,0.)
	g.space.drive(HERO,Vector3.ZERO,g.face)
	g.space.set_velocity(HERO,(g.on_deck(goal)-g.flat(p))*60.+Vector3.UP*y)
	if not g.face.is_zero_approx():body.rotation.y = atan2(-g.face.x,-g.face.z)
	return true

func _grabbable(movement: Dictionary) -> bool:
	if not g._live(_victim) or status(_victim)!=&"launched":return false
	var a: Vector3 = g.pos(HERO)
	var b: Vector3 = g.pos(_victim)
	if movement[HERO].grounded or movement[_victim].grounded or absf(a.y-b.y)>.35:return false
	if _gap(_victim)>.8 or occluded(HERO,_victim):return false
	return _safe_landing()

func _safe_landing() -> bool:
	# The only common landing surface is the flat courtyard. Reject even
	# partial overlap with a raised pier, well before the pair is bound.
	for id: StringName in [HERO,_victim]:
		if not _free_path(id,_victim,g.flat(g.pos(id))+Vector3.UP*.025):return false
	return true

func _counter(actors: Dictionary, result: Dictionary) -> void:
	var hero: World.Actor = actors[HERO]
	var window := hero.behavior.find_window(&"counter")
	if hero.frame<window.start_frame or hero.frame>=window.end_frame:return
	result.contacts.sort_custom(World.Batch._contact_before)
	for c: Dictionary in result.contacts:
		if c.target != HERO or c.segment not in REVERSIBLE:continue
		if actors[c.source].settled.get(c.segment,{}).has(HERO):continue
		c.substituted = true
		c.attacker_freeze = 0
		c.target_freeze = 0
		_countered = c.source
		if hero.started_this_step:
			# A free start cannot win another normal edge on frame zero.
			hero.script_requests.append({"target":&"swap","priority":200,"order":0,"track":&"counter"})
		else:
			result.inputs = [_input(&"swap")]
		break

func contacts(actors: Dictionary, result: Dictionary) -> void:
	_countered = &""
	if g._frozen:return
	var action: StringName = g.action
	if action == &"substitute":
		_counter(actors,result)
		return
	if action == &"grab" and g.frame == grab_steps-1:
		if _grabbable(result.movement):
			result.inputs = [_input(&"slam")]
		else:
			_notice("抓取落空")
			_unlink()
	var incoming := false
	for c: Dictionary in result.contacts:
		if c.target == HERO and not actors[c.source].settled.get(c.segment,{}).has(HERO):
			incoming = true
			break
	for i: int in range(result.contacts.size()-1,-1,-1):
		var c: Dictionary = result.contacts[i]
		if c.source != HERO:continue
		var id: StringName = c.target
		# Control owns recovery and suppresses decisions while the graph rests.
		if action not in KNIVES:c.reaction = &"idle"
		elif g.encounter:
			# An unarmoured guard can be interrupted during either windup.
			c.interrupt = true
		if action == &"backstab":
			_rear_hit = hidden and not incoming and c.bearing <= -.5 and protection(id)==0
			if not _rear_hit:
				c.damage = 8
				c.interrupt = false
		elif action == &"whirl" and (not hidden or incoming):
			c.interrupt = false
		elif action == &"launch":
			_launch_hit = status(id)==&"stun" and id==_anchor and (not g.boss or g.boss.allow_launch())
			if not _launch_hit:
				c.damage = 6
				c.interrupt = false
				c.erase("impact_velocity")
		elif action in KICKS:
			if result.movement[id].grounded or result.movement[HERO].grounded:
				result.contacts.remove_at(i)
		elif action == &"slam":
			if incoming or status(id)!=&"grabbed" or not result.movement[id].landed:
				result.contacts.remove_at(i)

func _hit(event: Dictionary) -> void:
	var id: StringName = event.actor
	var action: StringName = event.id
	# A lethal throw also has a touchdown. Capture it before releasing
	# the victim, while the original launcher execution is still known.
	if action == &"slam":
		_air_event("touchdown",id,"里莲华首次触地，造成 %d 伤害。" % event.damage)
	if status(id) == &"paralyzed":_release(id,"awakened")
	if action in KNIVES:
		_cut_execution = event.source_execution
		_gain(3 if action == &"knife3" else 1)
		_log("knife_hit",id,{"execution":_cut_execution})
	if not g._live(id):
		_controls.erase(id)
		_reveal()
		_unlink()
		return
	match action:
		&"backstab":
			# Resolve the shell before choosing the duration. The strike
			# that empties posture must earn the complete launcher window.
			if g.boss:g.boss.damage(23 if _rear_hit else 5,action)
			if _rear_hit:
				if not g.boss or g.boss.broken():_control(id,&"stun",32)
				elif not g.boss.armored() and g._step >= g.boss.recovery_end:_control(id,&"stun",16)
			else:_notice("偏离背面")
			_reveal()
		&"whirl":
			if g.boss:g.boss.damage(16,action)
			if hidden and g.world.node_for(HERO) not in [&"hurt",&"dead"]:
				if not g.boss:_control(id,&"paralyzed",60 if g.is_elite(id) else 120)
				elif g.boss.broken():_control(id,&"paralyzed",60)
				elif not g.boss.armored() and g._step>=g.boss.recovery_end:_control(id,&"paralyzed",16)
			_reveal()
		&"launch":
			if not _launch_hit:return
			_victim = id
			launch_execution = event.source_execution
			_confirmed = launch_execution
			air_steps = 0
			kicks = 0
			_control(id,&"launched")
		&"kick1",&"kick2",&"kick3":
			kicks = KICKS.find(action)+1
			_confirmed = event.source_execution
			g.space.set_velocity(HERO,Vector3.UP*g.space.bodies[id].velocity.y)
			_controls[id].age = 0
			_air_event(String(action),id,"燕飞腿第 %d 段命中。" % kicks)
		&"slam":
			_control(id,&"down",24)
			_unlink()

func _air_event(what: String, id: StringName, summary: String) -> void:
	if g.world.trace_capacity<=0:return
	var track: StringName = g.action
	if track == &"grab":track = &"close" if kicks else &"direct"
	var detail := {"execution":g._last_action, "track":track, "summary":summary,
			"position":g.pos(HERO), "target_position":g.pos(id)}
	if what != "catch":
		detail.segment = g.action
	_log(what,id,detail)

func _age_controls() -> void:
	for id: StringName in _protection.keys():
		if g.report.events.any(func(e: Dictionary) -> bool:return e.actor==id and e.kind=="frozen"):continue
		_protection[id] -= 1
		if _protection[id]<=0:_protection.erase(id)
	for id: StringName in _controls.keys():
		if g.report.events.any(func(e: Dictionary) -> bool:return e.actor==id and e.kind=="frozen"):continue
		var state: Dictionary = _controls[id]
		state.age += 1
		if state.kind == &"launched":
			if g.report.spatial.movement[id].landed:_release(id,"landed")
			elif id == _victim and g._airborne(id):air_steps += 1
		elif state.left > 0:
			state.left -= 1
			if state.left == 0:
				if state.kind==&"stun" and g.action==&"launch" and _launch_hit and g.report.events.any(
						func(e: Dictionary) -> bool:return e.actor==id and e.kind=="hit" and e.id==&"launch"):
					continue
				_release(id,"recovered")

func resolve() -> void:
	var node: StringName = g.world.node_for(HERO)
	var action: StringName = g.action
	var interrupted := node in [&"hurt",&"dead"]
	# Age existing controls after this step's contacts have tested them.
	_age_controls()
	for e: Dictionary in g.report.events:
		if e.kind == "hit" and e.source == HERO:_hit(e)
		if e.kind == "block" and e.actor == HERO and e.source == _countered:
			_gain(4)
			_anchor = e.source
			g.target = _anchor
			_seen = g.pos(HERO)
			_log("substitute",_anchor,{"segment":e.id, "track":&"counter", "anchor":_seen,
					"anchor_hold_frames":_def(&"substitute").find_window(&"counter").anchor_hold_frames})
	if interrupted:
		_reveal()
		_unlink()
		return
	if not g._frozen:
		if action == &"stealth" and g.frame == _def(action).find_window(&"approach").end_frame-1:
			if g._live(_anchor) and _gap(_anchor)<=1.21 and not g._airborne(_anchor) and not occluded(HERO,_anchor):
				var rear := _back_entry and _behind(_anchor)
				_gain(4 if rear else 1)
				if rear:
					_seen = g.pos(HERO)
					_conceal()
				else:_notice("正面贴近  +1")
			else:_notice("潜行受阻")
		elif action == &"swap" and node != action and swap_ok and g._live(_anchor):
			if g.flat(g.pos(HERO)).distance_to(g.destination)<.08 and _behind(_anchor):_conceal()
			else:_notice("背后受阻")
		elif action in [&"backstab",&"whirl"] and g.frame >= _def(action).attack_for(action).end_frame-1:
			_reveal()
		elif action == &"grab" and node == &"slam":
			_fall_origin = {HERO:g.pos(HERO),_victim:g.pos(_victim)}
			_control(_victim,&"grabbed")
			_air_event("catch",_victim,"里莲华合身，锁定 %s。" % _victim)
		elif action in KICKS and _confirmed == g._last_action and not _victim.is_empty():
			var age: int = g.frame - _def(action).attack_for(action).start_frame
			if age == Air.exit_steps(action):
				_air_event("pass_exit",_victim,"第 %d 段穿出，沿本段方向越过目标 %.2f m。" %
						[kicks,(g.pos(HERO)-g.pos(_victim)).dot(_axis)])
		elif action == &"slam" and status(_victim)==&"grabbed":
			if g.frame>=FALL_STEPS-1 or g.report.spatial.movement[_victim].landed:
				_release(_victim,"throw_interrupted")
	if hidden and _hidden_start != g._step:
		hidden_steps -= 1
		if hidden_steps==0:_log("stealth_expired",_anchor)
	if g.world.trace_capacity>0 and (hidden or not _victim.is_empty()):
		var events := {"execution":g._last_action, "seen":visible_position(), "inputs":_pending.duplicate(),
				"grounded":g.report.spatial.movement[HERO].grounded, "status":status(_anchor)}
		if g._live(_anchor):
			events.target_grounded = g.report.spatial.movement[_anchor].grounded
			events.target_position = g.pos(_anchor)
		for name in [&"kick",&"grab"]:
			var w := _def(action).find_window(name)
			if w:events[name] = [w.start_frame,w.end_frame]
		_log("tracking",_anchor,events)
	if not _victim.is_empty() and node not in KICKS and node not in [&"launch",&"grab",&"slam"]:
		_unlink()

func pose(id: StringName) -> Array:
	var state: Dictionary = _controls[id]
	if state.kind == &"down" and state.age==0:
		return [&"grabbed",Lotus.IMPACT,FALL_STEPS]
	if state.kind == &"grabbed" and g.action == &"slam":return [&"grabbed",g.frame,FALL_STEPS]
	if state.kind == &"launched" and kicks>0 and id==_victim and state.age<6:
		return [StringName("kick%d_hit"%kicks),state.age,6]
	return [state.kind,state.age,state.age+state.left if state.left>0 else 50]

extends RefCounted
## Cross-action state for the mage. All timing comes from the same 60 Hz world.
## Inputs still compete in Behavior Graph. No ability injects a successful hit.
const Spell = preload("mage_spell.gd")
const Ring = preload("res://addons/combat_designer/rule_trace.gd")
const World = preload("res://addons/combat_designer/world.gd")
const HERO := &"player"
const CHARGE := 90
const RELEASE := 120
const RETAIN := 600
const MASTERY := 480
const BREAK_STEPS := 140
const BOLTS := [&"bolt_fire",&"bolt_water",&"bolt_earth",&"bolt_wind"]
# Only a confirmed attack leaves a place in the spear sequence. Cancelling
# before the impact neither awards its seal nor skips over the missing hit.
const CONTINUE := {
	&"point":{&"light":&"arc"}, &"arc":{&"light":&"reel",&"heavy":&"flare"},
	&"reel":{&"light":&"gale"}, &"weight":{&"light":&"tide",&"heavy":&"stone"},
	&"tide":{&"light":&"flow"}}
const SMASH := [&"weight",&"stone",&"flare",&"breaker",&"finish",&"meteor"]
const Air = preload("mage_air.gd")
var air: Air
const AIR_SPEED := 8.25
const COUNTERS := [&"riposte",&"whorl",&"ascend",&"sky_chase"]
const FOOTWORK := [&"point",&"arc",&"reel",&"gale",&"weight",&"tide",&"flow",&"flare"]
const STEP_IN := {&"pierce":3.9,&"pursue":4.7,&"whorl":3.8,&"finish":3.1,&"gale":2.6,
	&"riposte":2.5,&"ascend":2.8,&"flare":1.55,&"point":1.6,&"weight":1.45,&"flow":1.85}
const PRESSURE := {&"breaker":35,&"stone":23,&"weight":10,&"flare":11,&"riposte":16,
	&"whorl":12,&"ascend":15,&"bolt_earth":15,&"pursue":12,&"vault":10,&"sky_chase":6,&"meteor":22}
var g
var slots: Array[StringName] = []
var charges := 2
var recharge := 0
var posture := 100
var gray := 0
var infused := &""
var buff_end := 0
var release_end := 0
var last_target := &""
var qte := &""
var qte_target := &""
var qte_end := 0
var execute_target := &""
var ward_spent := false
var perfect_step := -99
var deflections := {}
var precise_step := -99
var earned_step := -99
var formed_step := -99
var form := Spell.new([])
var field := Spell.new([])
var field_end := 0
var field_center := Vector3.ZERO
var shield_end := 0
var notice := ""
var notice_end := 0
var _pending := {}
var _input_execution := -1
var _spent_execution := -1
var _attuned := &""
var _activity := 0
var _recover_at := 0
var _broken := false
var _dodge_seen := false
var _victims := {}
var _trace := Ring.new()
var _executing := &""
var _prior_face := Vector3.ZERO
var _wind_target := &""
var _wind_end := 0
var _wind_execution := -1
var _resisted := {}
var _armed_lifts := {}
var _chase_height := 0.
var _stride := 0
var _line := Vector3.ZERO
var _side := Vector3.ZERO
var _anchor := &""
var _confirmed := &""
var _counter_lift := false
var _flank_hit := false
var break_step := -99
var _single_target := &""
var _formed_execution := -1
var _launch_target := &""
var _launch_deadline := 0
var _chain_from := &""

func _init(owner: Node3D) -> void:
	g = owner
	air=Air.new(owner)
	_trace.capacity = 512

func _log(why: String, target := &"") -> void:
	if g.world.trace_capacity <= 0:return
	_trace.append({"actor":HERO, "world_step":g._step, "source":g.action, "frame":g.frame,
		"phase":"mage", "reason":why, "target_actor":target, "runes":slots.duplicate(),
		"posture":posture, "charges":charges, "qte":qte,"buff":infused})

func append_trace(report: Dictionary) -> void:
	# A flying rune settles while a different Timeline is still playing.
	# Locate its attack asset in Graph and keep the concurrent pose for review.
	for row: Dictionary in report.records:
		if row.actor!=HERO or row.get("phase")!="contact":continue
		var segment:=StringName(row.get("segment",""))
		if segment not in BOLTS or row.source==segment:continue
		row.cast_during=row.source
		row.pose_frame=row.frame
		row.source=segment
		row.frame=g.config.graph.node_for(segment).definition.attack_for(segment).start_frame
	for row: Dictionary in _trace.records():
		row.graph_path = g.config.graph.resource_path
		row.revision = report.revision_by_actor[HERO]
		report.records.append(row)
	report.records.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:return a.world_step < b.world_step)
	report.truncated = report.truncated or _trace.truncated

func _say(message: String, target := &"") -> void:
	notice = message
	notice_end = g._step+58
	_log(message,target)

func victim(id: StringName) -> Dictionary:
	if not _victims.has(id):
		_victims[id] = {"posture":100,"broken":0,"recover":0,"push":Vector3.ZERO,
			"brittle":0,"bonus":0,"pressure":0,"delay":0,"burn":0,"burn_damage":0,
			"chaser_at":-100,"chaser_dir":Vector3.ZERO,"ice_until":0,"grounded_until":0,"wind_slam":false,
			"fire_until":0,"wind_until":0,"shattered_at":-100,"resist_at":-100,"recover_control":0,
			"juggle_until":0,"juggle_at":-100,"juggle_push":Vector3.ZERO,"bounce":false,
			"lifts":0,"lift_at":-1,"protected":false,"rest":0}
	return _victims[id]

func stunned(id: StringName) -> bool:
	if g.boss:return g.boss.broken()
	return victim(id).broken > g._step or (id == _executing and not id.is_empty())

# Losing one exchange is distinct from breaking posture. A frozen opponent
# can still lose posture and a launch alone never unlocks execution.
func controlled(id: StringName) -> bool:
	var v:=victim(id)
	return v.ice_until>g._step or v.grounded_until>g._step or g.push.velocity.has(id) or v.wind_until>g._step or v.juggle_until>g._step

func held(id: StringName) -> bool:
	return stunned(id) or controlled(id)

# Advisory only. The manual X follow-up stays available even in a crowd.
func pursuit_risk(focus: StringName, window: int) -> bool:
	if g.drill!=g.SQUAD or not g.encounter:return false
	for cue:Dictionary in g.encounter.cues.values():
		if cue.get("preparing",false):continue
		var due:int=cue.first-cue.frame
		if due>=0 and due<=window:return true
	for id in g.targets:
		if id==focus or id==&"bell_1" or not g._live(id):continue
		if g.flat(g.pos(id)-g.pos(HERO)).length()<1.8 and not held(id) and not g._airborne(id):
			return true
	return false

func chaser_pose(id: StringName) -> Array:
	var v:=victim(id)
	if v.chaser_at==g._step or id==_executing:return []
	var age: int=g._step-v.chaser_at
	if v.ice_until>g._step:return [&"mage_ice",age,v.ice_until-v.chaser_at]
	if v.grounded_until>g._step:return [&"mage_dive" if v.wind_slam else &"mage_ground",age,v.grounded_until-v.chaser_at]
	if v.wind_until>g._step:return [&"mage_wind",age,v.wind_until-v.chaser_at]
	if v.fire_until>g._step:return [&"mage_blast",age,v.fire_until-v.chaser_at]
	if v.juggle_until>g._step and g._airborne(id):return [&"mage_wind",g._step-v.juggle_at,v.juggle_until-v.juggle_at]
	return []

func can_pursue() -> bool:
	return _wind_execution==g._last_action and _wind_end>g._step and _ready_target(_wind_target,6.) and g._airborne(_wind_target) and not victim(_wind_target).protected

func counter_link() -> bool:
	return g.action in [&"riposte",&"whorl"] and _ready_target(_confirmed,5.8) and cooldown(&"pierce")==0

func step_direction() -> Vector2:
	return Vector2(_side.dot(_line.cross(Vector3.UP)),_stride)

func _in_window(key: StringName) -> bool:
	var window: CDBehaviorTrack = g.config.graph.node_for(g.action).definition.find_window(key)
	return window != null and window.start_frame <= g.frame and g.frame < window.end_frame

func _gap(id: StringName) -> float:
	return g.pos(HERO).distance_to(g.pos(id))

func _ready_target(id: StringName, distance: float) -> bool:
	return g._live(id) and _gap(id) <= distance and g._opposing(HERO,id)

func cooldown(action: StringName) -> int:
	# Graph cooldowns are indexed by edge. A skill shares its cost across routes.
	var longest := 0
	var timers: Dictionary = g.report.actors[HERO].cooldowns
	for key: StringName in timers:
		if String(key).ends_with("_"+String(action)):longest = maxi(longest,timers[key])
	return longest

func _intent(key: StringName, node: StringName) -> StringName:
	if node in BOLTS and CONTINUE.get(_chain_from,{}).has(key):
		return StringName("resume_"+String(CONTINUE[_chain_from][key]))
	match key:
		&"release":
			if not air.shot.is_empty():return &""
			if not slots.is_empty() and release_end>g._step:return key
			# E tapped just before the first seal may use that hit. The
			# buffer expires on a miss or a change of execution.
			var def:=g.config.graph.node_for(node).definition as CDBehaviorDef
			if def.find_window(&"cast") and def.attack_for(node):return key
			_say("外放需要符文和有效命中")
		&"infuse":
			if not slots.is_empty():return key
			_say("内化需要一枚符文")
		&"weave":
			if slots.size()==5:return key
			_say("编织还差 %d 枚符文" % (5-slots.size()))
		&"ward":
			if node != &"ward" or ward_spent:return key
		&"dodge":
			if charges > 0:return key
			_say("等待闪避充能")
		&"qte":return qte
		&"finish":
			if not execute_target.is_empty():return key
		&"pierce":
			if node==&"bolt_wind":return &"pursue"
			if cooldown(key)==0:return key
			_say("穿步冷却中")
		&"breaker",&"heavy":
			if key==&"heavy" and node==&"pierce" and air.can_finish():return &"rebound_flare"
			if key==&"heavy" and node!=&"stone":return key
			if cooldown(&"breaker")==0:return key
			_say("断环冷却中")
		&"light":
			if node==&"fall" and air.light_used:return &""
			return key
		&"jump",&"vault":return key
	return &""

func clear_buffered_inputs() -> void:
	_pending.clear()
	air.queued_until=-1
	air.reserve_pierce=false
	air.heavy_held=false

func sample(inputs: Array, keys: Array) -> void:
	_age()
	_prior_face = g.face
	var hero: Dictionary = g.report.actors[HERO]
	# Free actions can start immediately, skipping idle's first pose sample.
	if hero.behavior==&"idle":_chain_from=&""
	air.sample(hero.behavior,keys)
	if hero.execution != _input_execution:
		_pending.clear()
		_input_execution = hero.execution
	for key: StringName in keys:
		var intent := _intent(key,hero.behavior)
		if intent.is_empty():continue
		var heading: Vector3 = g.move
		if intent == &"dodge" and heading.is_zero_approx():heading = -g.face
		# Keep a plunge-start dodge until the first eligible hit confirm.
		# Direction is sampled on the tap. The graph still requires the hit.
		var buffer:=12 if hero.behavior==&"meteor" and intent==&"dodge" else 11
		_pending[intent] = {"left":buffer,"aim":heading}
	if hero.freeze>0:return
	for intent: StringName in _pending.keys():
		var tap: Dictionary = _pending[intent]
		tap.left -= 1
		if tap.left <= 0:_pending.erase(intent)
		if intent in COUNTERS and intent != qte:continue
		if intent==&"vault" and not air.heavy_held:continue
		if intent==&"finish" and execute_target.is_empty():continue
		if intent==&"pursue" and not can_pursue():continue
		if intent==&"rebound_flare" and not air.can_finish():continue
		if intent==&"release":
			if release_end<=g._step or slots.is_empty() or not air.shot.is_empty():continue
			intent=StringName("bolt_"+String(slots[0]))
		if intent==&"weave" and slots.size()!=5:continue
		if intent==&"infuse" and slots.is_empty():continue
		var focus: StringName = g.target
		if intent==&"finish":focus=execute_target
		if intent in COUNTERS:focus=qte_target
		if intent==&"rebound_flare":focus=air.return_thrust
		if intent==&"pierce" and air.has_return():focus=air.rebound_target
		if intent==&"pursue":focus=_wind_target
		if intent==&"pierce" and hero.behavior in [&"riposte",&"whorl"]:
			if not counter_link():continue
			focus=_confirmed
		if String(intent).begins_with("bolt_"):
			focus=last_target if g._live(last_target) else &""
			if not g.aim.is_zero_approx():focus=g.target
		inputs.append({"actor":HERO,"intent":intent,"aim_direction":tap.aim,"aim_target":focus,"ttl":1})

func _face(id: StringName) -> void:
	if g._live(id):
		g.target=id
		var delta: Vector3 = g.flat(g.pos(id))-g.start
		if not delta.is_zero_approx():g.face=delta.normalized()

func begin(actor: World.Actor) -> void:
	var key: StringName = g.action
	if key not in BOLTS and key not in CONTINUE.get(_chain_from,{}).values():
		_chain_from=&""
	var heading: Vector3 = actor.execution_aim_direction
	_attuned = &""
	_single_target = &""
	_chase_height=0.
	var follow:=key==&"pierce" and actor.execution_aim_target==_confirmed and _confirmed!=&""
	_confirmed=&""
	_counter_lift=false
	_flank_hit=false
	_stride=0
	_anchor=&""
	_side=Vector3.ZERO
	if key==&"dodge":
		charges -= 1
		if recharge==0:recharge=CHARGE
		_dodge_seen=false
		g.face = heading.normalized() if not heading.is_zero_approx() else -_prior_face
		g.evade_heading = g.face
	elif key==&"ward":
		ward_spent=false
		_face(g.target)
	elif key==&"weave":
		form=Spell.new(slots)
		_face(g.target)
		_say("编织 · "+form.title)
	elif key==&"infuse":
		_attuned=slots[0]
	elif String(key).begins_with("bolt_"):
		_wind_end=0
		g.face=_prior_face
		_face(actor.execution_aim_target)
		if not heading.is_zero_approx():g.face=heading.normalized()
		_attuned=slots.pop_front()
		release_end=0
		_say(Spell.label(_attuned)+" · 外放",last_target)
	elif key==&"finish":
		_executing=actor.execution_aim_target
		_single_target=_executing
		_face(_executing)
		execute_target=&""
		qte=&""
		_say("星坠 · 处决",_executing)
	elif key in COUNTERS:
		_face(actor.execution_aim_target)
		_single_target=actor.execution_aim_target
		qte=&""
		if key==&"ascend":air.target=g.target
		_say("QTE · "+String(g.config.graph.node_for(key).display_name),g.target)
	elif key==&"pursue":
		_face(actor.execution_aim_target)
		_single_target=actor.execution_aim_target
		qte=&""
		_wind_end=0
	elif follow or (key==&"flare" and air.return_hit and actor.execution_aim_target==air.return_thrust):
		_single_target=actor.execution_aim_target
		_face(_single_target)
	elif key==&"broken":
		_broken=false
		_say("架势崩溃")
	elif key==&"idle":
		g.face=_prior_face
	elif actor.behavior.attack_for(key):
		_face(g.target)
	if key in [&"pursue",&"ascend"] and g._live(_single_target):
		# Lead the falling body by the nine startup frames. No lift if
		# the target has landed or the launch was resisted.
		var body: CharacterBody3D=g.space.bodies[_single_target]
		_chase_height=clampf(body.position.y+body.velocity.y*.15-.23,0.,1.75)
	air.begin(key)
	if actor.behavior.attack_for(key) and not String(key).begins_with("bolt_") and key!=&"weave":
		var gap: float = g.flat(g.pos(g.target)).distance_to(g.start) if g._live(g.target) else 2.
		# A tap samples the screen-relative direction once, including when
		# it is buffered in hit stop. Never steer toward a later target.
		_anchor=g.target
		_line=g.face
		var forward:=heading.dot(_line)
		_stride=1 if forward>.55 else (-1 if forward<-.55 else 0)
		var reach := 1.68
		if key in [&"riposte",&"whorl",&"pierce",&"pursue"]:reach=1.92
		elif key in [&"point",&"weight",&"finish",&"flare"]:reach=1.57
		elif key==&"arc":reach=2.04
		elif key==&"reel":reach=1.43
		elif key==&"tide":reach=2.20
		elif key==&"flow":reach=1.40
		var retreat:=0.
		var limit: float=.32 if key==&"stone" else STEP_IN.get(key,.8)
		if key in FOOTWORK:
			if key in [&"arc",&"tide"]:retreat=.76
			if _stride<0:
				reach=2.12 if key==&"point" else 2.30
				retreat=.94
				limit=0.
			elif _stride>0:
				reach=maxf(1.26,reach-.32)
				limit+=.50
			elif absf(heading.dot(_line.cross(Vector3.UP)))>.55:
				_side=_line.cross(Vector3.UP)*signf(heading.dot(_line.cross(Vector3.UP)))*.76
		if key==&"riposte" and _stride>0:reach=1.48
		var step := clampf(gap-reach,-retreat,limit)
		g.destination = g.on_deck(g.start+g.face*step)
		if key==&"whorl":
			# Cut across the incoming line. With no lateral input, circle
			# toward open ground. The real body still collides with the rim.
			var side: Vector3=g.face.cross(Vector3.UP)
			var input:=side.dot(heading)
			if input<-.18 or (absf(input)<=.18 and side.dot(g.start)>.05):side=-side
			_side=side*minf(1.63 if absf(input)>.55 else .96,gap*.65)
			if absf(input)>.55:
				g.destination=g.on_deck(g.destination+g.face*minf(.72,maxf(0.,gap-step-1.15)))
		if not _side.is_zero_approx():g.destination=g.on_deck(g.destination+_side)
	_log("begin",g.target)

func motion(actor: World.Actor) -> bool:
	var key: StringName = g.action
	var p: Vector3 = g.pos(HERO)
	var goal: Vector3 = g.flat(p)
	var f: int = g.frame
	if air.move(key,f):return true
	match key:
		&"jump",&"fall":return false
		&"idle":
			if not g.move.is_zero_approx():g.face=g.move.normalized()
			goal+=g.move*g.RUN_STEP*(1.32 if infused==&"wind" else 1.)
		&"dodge":
			goal+=g.evade_heading*(.25 if infused==&"wind" else .2)*(1.-smoothstep(4,16,f))
		&"weave":
			if form.travel>0:goal=g.start+g.face*form.travel*smoothstep(23,35,f)
		_:
			var strike := actor.behavior.attack_for(key)
			if strike:
				# Only a fire interception gets the extra lunge distance.
				# Re-sample until contact, including a wall reversal.
				if key==&"pierce" and f<=strike.start_frame and g._live(_anchor):
					if g.push.velocity.has(_anchor) or not _single_target.is_empty():
						var along: float=(g.flat(g.pos(_anchor))-g.start).dot(g.face)
						var reach:=1.68 if not _single_target.is_empty() else 1.92
						var travel:=clampf(along-reach,0.,STEP_IN[key]+(.7 if g.push.velocity.has(_anchor) else 0.))
						g.destination=g.on_deck(g.start+g.face*travel)
				var onset:=strike.start_frame
				var phase:=smoothstep(0,onset,f)
				goal=g.start.lerp(g.destination,phase)
				if not _side.is_zero_approx() and f<=onset and g._live(_anchor):
					# Take the outside of the incoming fist before cutting back.
					goal+=_side*.36*sin(phase*PI)
					var to_target: Vector3=g.flat(g.pos(_anchor))-goal
					if not to_target.is_zero_approx():g.face=to_target.normalized()
				if key==&"flare":
					# Load the back leg, then deliver the closing thrust in
					# the last six frames. The tip still meets on frame 15.
					var drive:=smoothstep(onset-6,onset,f)
					goal=g.start.lerp(g.destination,drive)-_line*.56*smoothstep(0,8,f)*(1.-drive)
				elif key==&"tide":
					goal-=_line*.23*smoothstep(onset,onset+4,f)
				elif key==&"riposte" and _stride<0 and not _confirmed.is_empty():
					goal-=_line*1.34*smoothstep(onset,onset+6,f)
				elif key in [&"reel",&"gale"]:
					goal-=_line*(.44 if key==&"reel" else .24)*smoothstep(onset,onset+5,f)
	var velocity: Vector3 = (g.on_deck(goal)-g.flat(p))*60.
	velocity.y=g.space.bodies[HERO].velocity.y
	# A confirmed plunge can break diagonally into the normal dodge.
	# Keep descending through collision resolution, never snap to ground.
	if key==&"dodge" and g._airborne(HERO):
		velocity.y=minf(velocity.y,-18.)
	if _chase_height>0. and key in [&"pursue",&"ascend"] and f<=14:
		var leap:=smoothstep(0.,8.,f)*(1.-smoothstep(9.,13.,f))
		velocity.y=clampf((_chase_height*leap-p.y)*60.,-30.,22.)+g.Space.GRAVITY/60.
	g.space.drive(HERO,g.move,g.face)
	g.space.set_velocity(HERO,velocity)
	if not g.face.is_zero_approx():g.space.bodies[HERO].rotation.y=atan2(-g.face.x,-g.face.z)
	return true

func _open_qte(key: StringName, id: StringName) -> void:
	if not qte.is_empty() and qte_end>g._step and COUNTERS.find(qte)<COUNTERS.find(key):return
	if not _ready_target(id,4.8):return
	qte=key
	qte_target=id
	qte_end=g._step+46
	_log("open_"+String(key),id)

func _pressure(id: StringName, amount: int) -> void:
	if stunned(id) or not g._live(id):return
	if g.boss:
		g.boss.damage(amount,&"mage")
		return
	var state := victim(id)
	state.posture=maxi(0,state.posture-(amount if g.is_elite(id) else ceili(amount*1.45)))
	state.recover=maxi(state.recover,g._step+108)
	if state.posture==0:
		state.broken=g._step+BREAK_STEPS
		break_step=g._step
		_say("击溃 · 可处决",id)

func _damage_posture(amount: int) -> void:
	if amount<=0 or posture==0:return
	posture=maxi(0,posture-amount)
	_recover_at=g._step+90
	if posture==0:_broken=true

func _heal(amount: int) -> void:
	if not g._live(HERO):return
	var gain := mini(gray,mini(amount,100-g.world.values.health(HERO)))
	if gain<=0:return
	gray-=gain
	g.world.values.commit(HERO,0,gain)
	g.report.actors[HERO].health=g.world.values.health(HERO)

func _in_field(id: StringName) -> bool:
	if field_end<=g._step:return false
	var center: Vector3 = g.pos(HERO) if field.mask==14 else field_center
	return g.pos(id).distance_to(center)<=field.radius

func _age() -> void:
	var now: int = g._step
	if notice_end<=now:notice=""
	if recharge>0:
		recharge-=1
		if recharge==0:
			charges=mini(charges+1,2)
			if charges<2:recharge=CHARGE
	if buff_end<=now:infused=&""
	if posture>0 and _recover_at<=now:posture=mini(100,posture+1)
	if now%20==0:
		if infused==&"water":_heal(1)
		if field.mask==2 and _in_field(HERO):_heal(3)
	if g.training.practice and now-_activity>=RETAIN and not slots.is_empty() and g.world.node_for(HERO)==&"idle":
		slots.clear()
		_say("脱战 · 符文消散")
	if qte_end<=now or not _ready_target(qte_target,5.5) or (qte in [&"ascend",&"sky_chase"] and not g._airborne(qte_target)):
		qte=&""
	# A launch intent is insufficient: wait for actual separation after hit stop.
	if not _launch_target.is_empty():
		if now>_launch_deadline or not g._live(_launch_target):_launch_target=&""
		elif g._airborne(_launch_target):
			_open_qte(&"ascend",_launch_target)
			_launch_target=&""
	execute_target=&""
	for id: StringName in g.targets:
		if not g._live(id):continue
		var state := victim(id)
		if state.wind_until>now and now>state.chaser_at+3 and not g._airborne(id) and g.space.bodies[id].velocity.y<=0.:
			state.wind_until=0
		if state.delay==now:_pressure(id,state.pressure)
		if state.burn>now and now%30==0 and _in_field(id):
			# Persistent field pressure never opens a new hit or release window.
			_pressure(id,state.burn_damage)
		if state.broken>now:
			if g.boss and (not g.boss.allow_launch() or g._airborne(id)):continue
			if _ready_target(id,4.1) and _executing.is_empty() and (execute_target.is_empty() or g.target==id):
				execute_target=id
		elif not g.boss and _executing!=id:
			if state.posture==0:state.posture=100
			if now>=state.recover and now%2==0:state.posture=mini(100,state.posture+1)

func enemy_motion(id: StringName, wish: Vector3) -> Vector3:
	var state := victim(id)
	if controlled(id):
		# Author a bounded horizontal velocity, not an accumulating impulse.
		# The arena still sweeps against walls and owns gravity.
		var age: int=g._step-state.chaser_at
		var speed:=0.
		if state.grounded_until>g._step:
			speed=6.*(1.-smoothstep(2.,11.,age))
		elif state.wind_until>g._step:
			speed=2.5*(1.-smoothstep(2.,16.,age))
		return state.chaser_dir*speed
	if stunned(id):wish=Vector3.ZERO
	if _in_field(id):
		match field.mask:
			3,11:wish*=.55
			6:wish*=.26
			14:wish*=.68
	wish+=state.push
	state.push*=.78
	return wish

func _guard_cost(id: StringName) -> int:
	var attack: StringName = g.report.actors[id].behavior
	return 78 if attack==&"crush" else (34 if attack==&"sweep" else 24)

func _incoming(c: Dictionary, actors: Dictionary) -> void:
	var source: World.Actor = actors[c.source]
	var attack: StringName = source.behavior.behavior_id
	var hero: World.Actor = actors[HERO]
	if source.settled.get(c.segment,{}).has(HERO):return
	c.block_cost=0
	c.guard_damage=0
	c.guardable=c.get("guardable",true) and attack!=&"leap" and not ward_spent and c.get("guard_front",true)
	if shield_end>g._step:
		c.mage_protected=true
		return
	if hero.effects.has(&"invulnerable"):
		if g.action==&"dodge" and not _dodge_seen and _in_window(&"precise"):
			_dodge_seen=true
			precise_step=g._step
			_open_qte(&"whorl",c.source)
			_say("极限闪避",c.source)
		return
	if hero.effects.has(&"guard") and c.guardable:
		# Spend once, including two contacts arriving on the same tick.
		ward_spent=true
		return
	var reduction := .24 if infused==&"earth" else 0.
	if _in_field(HERO):reduction=maxf(reduction,field.protection)
	c.damage=maxi(1,roundi(c.damage*(1.-reduction)))
	if g.action==&"weave" and _formed_execution==g._last_action and attack not in [&"crush",&"leap"]:
		c.interrupt=false
	elif g.action==&"stone" and g.frame in range(8,19) and attack in [&"ram",&"flurry",&"attack",&"punch"]:
		c.interrupt=false
	elif infused==&"earth" and attack in [&"ram",&"flurry",&"attack",&"punch"] and g.action not in [&"weave",&"infuse"]:
		c.interrupt=false
	elif g.action==&"broken":
		c.interrupt=false
	else:c.interrupt=true

func _armoured(actor: World.Actor, id: StringName) -> bool:
	if g.boss:return not g.boss.can_lift
	if not g.is_elite(id) or stunned(id):return false
	if victim(id).recover_control>g._step:return true
	var key:=actor.behavior.behavior_id
	if key==&"leap":return true
	if key!=&"crush":return false
	# The guaranteed armour ends with the final active frame. A correctly
	# dodged overhead is punishable during its recovery.
	return actor.frame<g.Duel.strike(actor.behavior,actor.frame).end_frame

func _outgoing(c: Dictionary, actor: World.Actor) -> bool:
	var key: StringName = c.segment
	var id: StringName = c.target
	var flying: bool=air.impact==g._step and air.impact_key==key
	if not flying and not _single_target.is_empty() and id!=_single_target:return false
	if key==&"sky_chase" and not g._airborne(id):return false
	if key==&"weave":
		if form.mask==0 or _formed_execution!=g._last_action or _gap(id)>form.radius:return false
		if form.mask in [1,9] and g.face.dot(g.pos(HERO).direction_to(g.pos(id)))<.28:return false
		# Keep a single mark even if auto-target picks a survivor during
		# the remaining active frames of this cast.
		if form.mask in [7,10] and _single_target.is_empty():
			if id!=g.target:return false
			_single_target=id
		c.damage=form.damage
		if form.mask==12 and (not g.boss or g.boss.allow_launch()) and not victim(id).protected and (not g.is_elite(id) or form.count[2]>=3 or stunned(id)):
			_armed_lifts[id]=true
			c.interrupt=true
			c.reaction=&"hurt"
			c.impact_velocity=Vector3.UP*8.
			c.explicit_impact=true
	elif key in BOLTS:
		if victim(id).protected or _armoured(actor,id) or (flying and key==&"bolt_wind" and air.renewed):
			_resisted[id]=true
		else:
			c.interrupt=true
			c.reaction=&"hurt"
			c.explicit_impact=true
			c.impact_velocity=Vector3.ZERO
			if key==&"bolt_wind":
				_armed_lifts[id]=true
				c.impact_velocity=Vector3.UP*(7.55 if g.is_elite(id) and not stunned(id) else AIR_SPEED)
				if flying:
					c.impact_velocity=Vector3.UP*sqrt(2.*g.Space.GRAVITY*clampf(Air.MAX_HEIGHT-g.pos(id).y,.1,1.76))
			elif flying and key==&"bolt_fire":
				c.impact_velocity=Vector3.UP*2.8
			elif key==&"bolt_earth":
				c.impact_velocity=Vector3.DOWN*16.
	elif key==&"pursue" and victim(id).wind_until>g._step:
		c.interrupt=true
		c.reaction=&"hurt"
		c.explicit_impact=true
		c.impact_velocity=Vector3.DOWN*15.
	else:
		if key!=&"finish" and infused==&"fire":c.damage=roundi(c.damage*1.30)
		if key in Air.STRIKES or key in [&"vault",&"meteor"]:air.prepare(c,actor)
		# Keep the low pop for grounded 1. Only an explicit X commits to climbing.
		if key==&"riposte" and _stride>0 and not victim(id).protected and not _armoured(actor,id) and not controlled(id) and not g._airborne(id):
			c.interrupt=true
			c.reaction=&"hurt"
			c.explicit_impact=true
			c.impact_velocity=Vector3.UP*5.25
			c.attacker_freeze+=1
			c.target_freeze+=2
			_counter_lift=true
		elif key==&"whorl" and _side.length()>1. and not _armoured(actor,id) and not controlled(id):
			# An outside sweep can catch an overhead in its recovery.
			# A sweep from the front leaves less time to chase.
			_flank_hit=true
			c.interrupt=true
			c.reaction=&"hurt"
			c.attacker_freeze+=1
			c.target_freeze+=3
	if victim(id).ice_until>g._step and key not in BOLTS and key!=&"weave":
		c.damage+=12 if key in SMASH else 5
	if not g.is_elite(id):
		c.interrupt=true
		if key==&"finish" and g.training.practice:c.damage=maxi(c.damage,g.world.values.health(id))
	if stunned(id) and not c.get("explicit_impact",false):c.interrupt=false
	return true

func contacts(actors: Dictionary, result: Dictionary) -> void:
	_resisted.clear()
	_armed_lifts.clear()
	air.sweep(actors,result)
	if g.action==&"bolt_fire" and _single_target.is_empty():
		# The swept projectile stops at the first body. The rest of the
		# line can be moved only by physical contact, never by extra hits.
		var first:=INF
		for c: Dictionary in result.contacts:
			if c.source==HERO and c.segment==&"bolt_fire" and c.time<first:
				first=c.time
				_single_target=c.target
	if _broken and not actors[HERO].defeated and not g._frozen:
		actors[HERO].script_requests.append({"target":&"broken","priority":200,"order":0,"track":&"posture"})
	for id: StringName in g.targets:
		if g.boss or not stunned(id) or actors[id].defeated:continue
		var node: StringName = actors[id].behavior.behavior_id
		if node not in [&"idle",&"hurt",&"stagger",&"dead"]:
			actors[id].script_requests.append({"target":&"stagger" if g.is_elite(id) else &"hurt",
				"priority":200,"order":0,"track":&"posture"})
	var keep := []
	for c: Dictionary in result.contacts:
		if c.source==HERO:
			if not _outgoing(c,actors[c.target]):continue
		elif c.target==HERO:
			if not c.has("entity") and held(c.source):continue
			_incoming(c,actors)
			if c.get("mage_protected",false):continue
		keep.append(c)
	result.contacts=keep

func _form() -> void:
	formed_step=g._step
	_formed_execution=g._last_action
	if g.action==&"infuse" and not slots.is_empty():
		infused=slots.pop_front()
		buff_end=g._step+MASTERY
		_say("内化 · "+Spell.label(infused))
	elif g.action==&"weave" and slots.size()==5:
		slots.clear()
		field=form
		field_center=g.pos(HERO)
		field_end=g._step+form.duration
		_say(form.title)
		if form.mask==15:
			posture=mini(100,posture+18)
			_heal(3*form.count[1])

func _spell_hit(id: StringName, state: Dictionary) -> void:
	var now: int = g._step
	match form.mask:
		2:state.recover=now+190
		5:
			state.burn=now+form.duration
			state.burn_damage=3+form.count[0]*2
		7:
			state.delay=now+45
			state.pressure=22+form.count[2]*9
		10:
			state.brittle=now+form.duration
			state.bonus=14+form.count[1]*7
		12:
			if _armed_lifts.has(id) and g.space.bodies[id].velocity.y>0.:
				_launch_target=id
				_launch_deadline=now+22
	if form.push>0 and (not g.boss or g.boss.can_lift):
		var direction: Vector3=g.face
		if form.mask in [13,15]:
			var radial: Vector3=g.flat(g.pos(id)-g.pos(HERO))
			if not radial.is_zero_approx():direction=radial.normalized()
		state.push=direction*form.push*11.

func _can_transfer_fire(id: StringName) -> bool:
	return not victim(id).protected and (not g.boss or g.boss.can_lift)

func _chaser_hit(key: StringName, id: StringName, state: Dictionary, execution: int) -> void:
	var now: int=g._step
	if key==&"bolt_water":state.recover=now+280
	if _resisted.has(id):
		if g.boss and not g.boss.armored() and now>=g.boss.recovery_end and not state.protected:
			if key==&"bolt_fire":
				state.push=g.face*4.0
				_say("火 · 短推削势",id)
				return
			if key==&"bolt_water":
				state.chaser_at=now
				state.ice_until=now+16
				state.chaser_dir=g.face
				_say("水 · 短冻",id)
				return
		state.resist_at=now
		_say("抗控 · 仍削架势",id)
		return
	var elite: bool=g.is_elite(id) and not stunned(id)
	g.push.stop(id)
	state.push=Vector3.ZERO
	state.chaser_dir=g.face.normalized()
	state.chaser_at=now
	state.wind_slam=false
	state.fire_until=0
	state.ice_until=0
	state.wind_until=0
	state.grounded_until=0
	if elite:state.recover_control=now+72
	match key:
		&"bolt_fire":
			state.fire_until=now+g.push.launch(id,state.chaser_dir,g.pos(HERO),g.LIMIT,elite,_can_transfer_fire)
			_say("火 · 爆退",id)
			notice_end=state.fire_until
		&"bolt_water":
			state.ice_until=now+(39 if elite else 60)
			_say("冰封 · 重击碎冰",id)
			notice_end=state.ice_until
		&"bolt_earth":
			state.grounded_until=now+(27 if elite else 38)
			_say("土 · 震倒",id)
			notice_end=state.grounded_until
		&"bolt_wind":
			if not _armed_lifts.has(id) or g.space.bodies[id].velocity.y<=0.:return
			state.wind_until=now+(51 if elite else 56)
			_launch_target=id
			_launch_deadline=now+15
			_wind_target=id
			_wind_execution=execution
			_wind_end=state.wind_until
			_say("风 · 挑空",id)
			notice_end=state.wind_until

func _hit(e: Dictionary) -> void:
	var id: StringName = e.actor
	var key: StringName = e.id
	var state := victim(id)
	if e.kind=="hit" and key not in BOLTS and g.push.velocity.has(id):
		# A confirmed catch takes over the motion, even mid-return.
		if g.push.in_rebound(id) and (key in FOOTWORK or key in [&"stone",&"pierce",&"breaker"]):
			# With rebound gravity gone, discard its remaining lift so
			# the incoming target settles into the next ground attack.
			g.space.set_velocity(id,Vector3.DOWN*maxf(3.,-g.space.bodies[id].velocity.y))
		g.push.stop(id)
		state.fire_until=0
		state.juggle_until=0
	_activity=g._step
	var shatter: bool=e.kind=="hit" and state.ice_until>g._step and key not in BOLTS and key!=&"weave"
	if shatter:
		state.ice_until=0
		state.shattered_at=g._step
		_say("碎冰 · 强击" if key in SMASH else "碎冰",id)
	if key==&"finish":return
	var amount: int = PRESSURE.get(key,5)
	if shatter:amount+=20 if key in SMASH else 8
	if key==&"weave":
		_spell_hit(id,state)
		amount=form.pressure
	elif key in BOLTS:
		if e.kind=="hit" and g._live(id):
			_chaser_hit(key,id,state,e.source_execution)
			if air.impact==g._step and key==air.impact_key:air.on_bolt(id,key)
	elif key==&"pursue" and e.kind=="hit" and state.wind_until>g._step:
		state.wind_until=0
		state.chaser_at=g._step
		state.grounded_until=g._step+26
		state.wind_slam=true
		_say("御风 · 砸落",id)
		notice_end=state.grounded_until
	elif key!=&"pursue":
		if e.kind=="hit":_chain_from=key if key in CONTINUE else &""
		if e.kind=="hit" and (key in Air.STRIKES or key in [&"vault",&"meteor"]):air.confirmed(id,key)
		if e.kind=="hit" and key==&"pierce" and id==air.return_thrust:
			air.return_hit=true
			_say("落地穿步 · 右键赤贯",id)
		if e.kind=="hit" and key in [&"riposte",&"whorl"] and g._live(id):
			_confirmed=id
			if _counter_lift:
				air.counter(id)
				_say("折镜 · 压步挑起",id)
			elif key==&"riposte" and _stride<0:_say("折镜 · 抽身",id)
		# Resolve recoil only on contact. enemy_motion integrates at 60 Hz.
		if key in [&"riposte",&"whorl",&"flare"]:
			var guarded: bool=g.is_elite(id) and g.report.actors[id].behavior in [&"leap",&"crush"] and not stunned(id)
			if (not guarded or _flank_hit or _counter_lift) and not controlled(id):
				var delta: Vector3=g.flat(g.pos(id)-g.pos(HERO))
				var limit:=2.38 if key==&"riposte" else 2.12
				var travel:=clampf(limit-delta.length(),0.,.58 if key==&"riposte" else .39)
				if _counter_lift:travel=1.85
				elif _flank_hit:travel=1.02
				elif key==&"flare" and _stride>0:travel=1.08
				if travel>0. and (not g.boss or g.boss.can_lift):state.push=delta.normalized()*(travel*60.*(1.-.78))
		# Wind pursuit is part of the spent rune. Only a subsequent,
		# independently entered strike can restart the two-second window.
		last_target=id
		release_end=g._step+RELEASE
		if state.brittle>g._step:
			amount+=state.bonus
			state.brittle=0
		if _attuned in Spell.TYPES and e.source_execution!=_spent_execution:
			_spent_execution=e.source_execution
			if slots.size()<5:
				slots.append(_attuned)
				earned_step=g._step
				_say("闭合 · "+Spell.label(_attuned),id)
			else:_say("五槽已满 · 保留配方",id)
	_pressure(id,amount)

func resolve() -> void:
	air.fire_reactions()
	var node: StringName = g.world.node_for(HERO)
	var interrupted := node in [&"hurt",&"dead",&"broken"]
	for e: Dictionary in g.report.events:
		if e.kind=="event" and e.actor==HERO:
			if String(e.id).begins_with("seal_"):_attuned=StringName(String(e.id).trim_prefix("seal_"))
			if e.id==&"form" and not interrupted:_form()
		if e.kind not in ["hit","block"]:continue
		if e.source==HERO:
			if air.impact!=g._step or e.id!=air.impact_key:_hit(e)
		elif e.actor==HERO:
			_activity=g._step
			if e.kind=="block":
				if _in_window(&"perfect") and (not g.training.practice or not g.golem_resists_parry):
					perfect_step=g._step
					deflections[e.source]=g._step
					_pressure(e.source,18 if g.boss else 30)
					_open_qte(&"riposte",e.source)
					_say("完美招架 · 硬直",e.source)
				else:
					_damage_posture(_guard_cost(e.source))
					_say("战纹格挡",e.source)
			else:
				gray=mini(100-g.world.values.health(HERO),gray+ceili(e.damage*.52))
				var attack: StringName = g.report.actors[e.source].behavior
				if attack in [&"crush",&"leap",&"sweep"]:_damage_posture(35)
	# Same-tick contacts share a pre-impact snapshot. Let the independent
	# bolt own the final reaction, just as it does in the ContactBatch.
	if air.impact==g._step:
		for e: Dictionary in g.report.events:
			if e.kind in ["hit","block"] and e.source==HERO and e.id==air.impact_key:_hit(e)
	if interrupted:
		qte=&""
		_launch_target=&""
	if g.action==&"broken" and node!=&"broken":posture=45
	if g.action==&"finish" and node!=&"finish" and not _executing.is_empty():
		var state := victim(_executing)
		state.broken=0
		state.posture=100
		_executing=&""
		shield_end=g._step+13

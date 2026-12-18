extends RefCounted
## Flight belongs to the bodies. Only a confirmed strike can lend extra height.
## Bolts have their own position and lifetime while the spear Timeline advances.
const HERO := &"player"
const STRIKES := [&"sky_chase",&"sky_arc",&"sky_spin",&"sky_sting"]
const CAST := [&"sky_chase",&"sky_arc",&"sky_spin",&"sky_sting",&"ascend",&"jump",&"fall",&"meteor",&"pursue"]
const MAX_HEIGHT := 3.75
const MAX_LIFTS := 10
const MAX_STEPS := 180
const REST_STEPS := 30
var g
var counter_target := &""
var counter_ascent := false
var rebound_target := &""
var rebound_end := -1
var reserve_pierce := false
var return_thrust := &""
var return_hit := false
var heavy_held := false
var target := &""
var entered_y := 0.
var light_used := false
var renewed := false
var launch_pending := &""
var launcher_step := -100
var shot: Dictionary = {}
var fired := -100
var impact := -100
var impact_key := &""
var released_execution := -1
var queued_until := -1
var floor_hit := -100
var floor_pos := Vector3.ZERO
var wall_normal := Vector3.ZERO
var _previous := {}
var _launching := {}

func _init(owner) -> void:
	g=owner

func active(node: StringName) -> bool:
	return node in CAST and g._airborne(HERO)

# Protection belongs to the victim. Changing targets, jumping again or
# touching the floor for a single tick during a rebound cannot reset it.
func _lift(id: StringName) -> void:
	var state: Dictionary=g.mage.victim(id)
	if state.lifts==0:state.lift_at=g._step
	state.lifts+=1
	state.rest=0

func counter(id: StringName) -> void:
	counter_target=id
	launch_pending=id
	launcher_step=g._step
	_lift(id)

func _protection(id: StringName,state: Dictionary) -> void:
	if state.lifts==0:return
	if g._airborne(id) or state.bounce or g.space.bodies[id].velocity.y>0.:
		state.rest=0
	elif g._step>state.lift_at+5:
		state.rest+=1
		if state.rest>=REST_STEPS:
			state.lifts=0
			state.protected=false
			return
	if state.protected or not g._airborne(id):return
	if state.lifts<MAX_LIFTS and g._step-state.lift_at<MAX_STEPS:return
	state.protected=true
	state.bounce=false
	g.push.stop(id)
	state.juggle_until=0
	state.wind_until=0
	state.fire_until=0
	state.ice_until=0
	state.push=Vector3.ZERO
	if g.mage.qte_target==id and g.mage.qte in [&"sky_chase",&"ascend"]:g.mage.qte=&""
	if launch_pending==id:launch_pending=&""
	if g.mage._launch_target==id:g.mage._launch_target=&""
	if rebound_target==id:_clear_rebound()
	g.mage._say("浮空保护 · 加速落地",id)

func _clear_rebound() -> void:
	rebound_target=&""
	reserve_pierce=false

func has_return() -> bool:
	return not rebound_target.is_empty() and g._step<rebound_end and g.mage._ready_target(rebound_target,5.8) and g.mage.cooldown(&"pierce")==0

func can_finish() -> bool:
	return return_hit and g.action==&"pierce" and g.mage._ready_target(return_thrust,4.5)

func _landing_input(node: StringName,keys: Array) -> void:
	if not has_return() or (node not in CAST and node!=&"idle"):
		_clear_rebound()
		return
	if &"pierce" in keys:
		reserve_pierce=true
		keys.erase(&"pierce")
	elif not keys.is_empty():
		_clear_rebound()
	if reserve_pierce and node==&"idle" and not g._airborne(HERO):
		keys.append(&"pierce")
		reserve_pierce=false

func can_fire(node: StringName) -> bool:
	var m=g.mage
	return active(node) and shot.is_empty() and not m.slots.is_empty() and m.release_end>g._step \
		and released_execution!=g.report.actors[HERO].execution and g._live(m.last_target)

func sample(node: StringName, keys: Array) -> void:
	var m=g.mage
	_previous.clear()
	for id: StringName in g.targets:_previous[id]=g.pos(id)
	if node in [&"weight",&"flare"] and heavy_held:keys.append(&"vault")
	if node in [&"hurt",&"broken",&"dead"]:
		launch_pending=&""
		queued_until=-1
	if node not in CAST:queued_until=-1
	if node in CAST and &"release" in keys and (node not in [&"ascend",&"meteor",&"pursue"] or g._airborne(HERO)):
		keys.erase(&"release")
		if not m.slots.is_empty():queued_until=g._step+7
		else:m._say("空中外放需要炫纹")
	if queued_until>=g._step and can_fire(node):
		_fire(m.last_target)
	for id: StringName in g.targets:
		var state: Dictionary=m.victim(id)
		if not g._live(id):continue
		_protection(id,state)
		if state.juggle_until>g._step and g._step>state.juggle_at+5 and not g._airborne(id) and g.space.bodies[id].velocity.y<=0.:
			state.juggle_until=0
			state.juggle_push=Vector3.ZERO
		if state.bounce and g.report.spatial.movement[id].grounded:
			state.bounce=false
			state.grounded_until=0
			_pop(id)
		if state.fire_until and not g.push.velocity.has(id):state.fire_until=0
	if not launch_pending.is_empty():
		if not m._ready_target(launch_pending,4.8) or g._step>launcher_step+13:
			launch_pending=&""
		elif g._airborne(launch_pending) and g.space.bodies[launch_pending].velocity.y>0.:
			m._open_qte(&"sky_chase",launch_pending)
			launch_pending=&""
	_landing_input(node,keys)

func fire_reactions() -> void:
	# The shared collision solver already applied the impulse. Record the
	# lift once and present the same contact to the HUD, FX and replay.
	for bump: Dictionary in g.push.impacts:
		var id: StringName=bump.target
		if not g.push.in_rebound(id):continue
		var state: Dictionary=g.mage.victim(id)
		_lift(id)
		state.fire_until=0
		state.juggle_at=g._step
		state.juggle_until=g._step+g.push.RETURN_STEPS
		state.juggle_push=Vector3.ZERO
		if bump.kind==&"wall":
			floor_hit=g._step
			floor_pos=g.pos(id)
			wall_normal=bump.direction
			g.mage._say("火 · 撞墙反弹",id)

func _pop(id: StringName) -> void:
	var state: Dictionary=g.mage.victim(id)
	_lift(id)
	rebound_target=id
	rebound_end=g._step+48
	state.juggle_at=g._step
	state.juggle_until=g._step+35
	state.juggle_push=Vector3.ZERO
	g.space.set_velocity(id,Vector3.UP*5.15)
	floor_hit=g._step
	floor_pos=g.pos(id)
	wall_normal=Vector3.ZERO
	g.mage._say("震地反弹",id)

func begin(key: StringName) -> void:
	var m=g.mage
	if not counter_target.is_empty():
		counter_ascent=key==&"sky_chase" and g.target==counter_target
		counter_target=&""
		if not counter_ascent:
			launch_pending=&""
			if m.qte==&"sky_chase":m.qte=&""
	else:counter_ascent=false
	return_hit=false
	return_thrust=&""
	if key==&"pierce" and not rebound_target.is_empty() and g._step<rebound_end:
		return_thrust=rebound_target
		m._single_target=return_thrust
		m._face(return_thrust)
	if key not in CAST and key!=&"idle":_clear_rebound()
	if key==&"jump" or key==&"vault" or (key in [&"sky_chase",&"ascend"] and not g._airborne(HERO)):
		light_used=false
		renewed=false
	if key==&"jump":target=g.target
	if key!=&"vault" and key not in STRIKES and key!=&"meteor":return
	entered_y=g.pos(HERO).y
	if key in [&"vault",&"sky_chase"] or not g._live(target):
		target=g.target
	if key==&"sky_chase":
		light_used=false
	if key==&"sky_arc":light_used=true
	if key==&"meteor":m.qte=&""
	if g._live(target):
		m._single_target=target
		m._face(target)

func move(key: StringName,f: int) -> bool:
	if key not in STRIKES and key not in [&"vault",&"meteor"]:return false
	var p: Vector3=g.pos(HERO)
	var height: float=p.y
	var ref: Vector3=g.pos(target) if g._live(target) else g.start+g.face*1.8
	var gap: float=(g.flat(ref)-g.start).dot(g.face)
	var reach:=1.64
	var limit:=.86
	var impact: int=g.config.graph.node_for(key).definition.attack_for(key).start_frame
	var t:=smoothstep(0.,float(impact),f)
	var vy: float=g.space.bodies[HERO].velocity.y
	if key==&"vault":
		reach=1.49
		limit=1.25
	elif key==&"meteor":
		reach=1.02
		limit=2.3
		t=smoothstep(2.,14.,f)
		# Hang for the wind-up, then accelerate through the target into the deck.
		height=(entered_y+.47*smoothstep(0.,8.,f))*(1.-pow(smoothstep(8.,18.,f),1.45))
		vy=clampf((height-p.y)*60.,-32.,6.)+g.Space.GRAVITY/60. if f<=18 else minf(0.,vy)
	else:
		var chase:=key==&"sky_chase"
		limit=3.65 if chase else 1.02
		if key==&"sky_sting":reach=1.84
		# Never warp vertically to collect a grounded target from high above.
		var y:=clampf(ref.y,.55,MAX_HEIGHT)
		if not chase:y=clampf(y,entered_y-.54,entered_y+.48)
		if f<=impact:
			height=lerpf(entered_y,y,t)+(.16 if chase else .10)*sin(PI*t)
			vy=clampf((height-p.y)*60.,-12.,23.)+g.Space.GRAVITY/60.
		elif f==impact+1:vy=1.6 if p.y<MAX_HEIGHT else 0.
	var goal: Vector3=g.start+g.face*clampf(gap-reach,-.32,limit)*t
	if key==&"sky_spin":goal+=g.face.cross(Vector3.UP)*.43*sin(PI*t)
	if key==&"sky_sting":goal+=g.face*.41*sin(PI*t)
	if f>impact and key!=&"meteor":goal=g.flat(p)
	var v: Vector3=(g.on_deck(goal)-g.flat(p))*60.
	v.y=vy
	g.space.drive(HERO,g.move,g.face)
	g.space.set_velocity(HERO,v)
	return true

func adjust_enemy(id: StringName,v: Vector3) -> Vector3:
	var state: Dictionary=g.mage.victim(id)
	if state.protected and g._airborne(id):
		v.y=minf(v.y,-7.)
		return v
	if state.ice_until>g._step and g.pos(id).y>.04:
		v.y=g.Space.GRAVITY/60.
	if state.juggle_until>g._step:
		# Limit only outward drift. Rebounds from the physical rim may
		# start outside the walking area and must be allowed to return.
		var p: Vector3=g.pos(id)
		v.x=clampf(state.juggle_push.x,minf(0.,-g.LIMIT-p.x)*60.,maxf(0.,g.LIMIT-p.x)*60.)
		v.z=clampf(state.juggle_push.z,minf(0.,-g.LIMIT-p.z)*60.,maxf(0.,g.LIMIT-p.z)*60.)
		state.juggle_push*=.86
	return v

func prepare(c: Dictionary,actor) -> void:
	var id: StringName=c.target
	var key: StringName=c.segment
	var m=g.mage
	var state: Dictionary=m.victim(id)
	# Wind protects the elite against another spell, not against the confirmed
	# pursuit it just opened. The next spear impact takes over the juggle.
	if state.protected and key!=&"meteor":return
	if m._armoured(actor,id) and state.juggle_until<=g._step and state.ice_until<=g._step and state.wind_until<=g._step:return
	if g.boss and not g.boss.can_lift:return
	if key==&"vault" and (g._airborne(id) or m.controlled(id)):return
	if key==&"sky_chase" and not g._airborne(id):return
	var speed:=0.
	match key:
		&"vault":speed=8.94
		&"sky_chase":speed=6.25 if counter_ascent else 2.28
		&"sky_arc":speed=2.15
		&"sky_spin":speed=4.07
		&"sky_sting":speed=1.5
		&"meteor":speed=-18.
	if speed>0.:
		speed=minf(speed,sqrt(2.*g.Space.GRAVITY*maxf(0.,MAX_HEIGHT-g.pos(id).y)))
	# A simultaneous projectile has priority over the shaft's small correction.
	c.interrupt=true
	c.reaction=&"hurt"
	c.explicit_impact=true
	c.impact_velocity=Vector3.UP*speed
	_launching[id]=key

func confirmed(id: StringName,key: StringName) -> void:
	if _launching.get(id)!=key or not g._live(id):return
	var m=g.mage
	var s: Dictionary=m.victim(id)
	if key!=&"meteor":_lift(id)
	s.juggle_at=g._step
	s.juggle_until=g._step+(66 if key==&"vault" else 42)
	s.juggle_push=g.face*(7.1 if key==&"sky_sting" else 1.05)
	s.push=Vector3.ZERO
	s.wind_until=0
	if key==&"vault":
		launcher_step=g._step
		launch_pending=id
		m._say("天穹挑击",id)
	elif key==&"meteor":
		s.juggle_until=0
		s.chaser_at=g._step
		s.grounded_until=g._step+34
		s.chaser_dir=g.face
		s.wind_slam=false
		s.bounce=false
		if s.shattered_at!=g._step:m._say("流星坠",id)

func _fire(id: StringName) -> void:
	var m=g.mage
	var rune: StringName=m.slots.pop_front()
	var key:=StringName("bolt_"+String(rune))
	var track: CDBehaviorTrack=g.config.graph.node_for(key).definition.attack_for(key)
	var region: CDAttackRegion=track.regions[0]
	var origin: Vector3=g.pos(HERO)+Vector3.UP*2.14-g.face*1.05-g.face.cross(Vector3.UP)*.43
	var aim: Vector3=g.pos(id)+Vector3.UP*.93
	var direction:=origin.direction_to(aim)
	var speed:=minf(.243,region.motion.length()/float(track.end_frame-track.start_frame))
	shot={"origin":origin,"head":origin,"target":id,"velocity":direction*speed,"key":key,
		"rune":rune,"region":region,"steps":ceili(region.motion.length()/speed)}
	fired=g._step
	released_execution=g.report.actors[HERO].execution
	m.release_end=0
	queued_until=-1
	m._say("空中外放 · "+m.Spell.label(rune),id)

func sweep(actors: Dictionary,result: Dictionary) -> void:
	_launching.clear()
	if shot.is_empty():return
	var id: StringName=shot.target
	var hero=actors[HERO]
	if hero.defeated or not g._live(id) or not g._opposing(HERO,id) or g._step-fired>=shot.steps:
		shot.clear()
		return
	# Independent swept sphere, relative to the moving target. A miss is spent.
	var start: Vector3=shot.head
	shot.head+=shot.velocity
	var region: CDAttackRegion=shot.region
	var best:=2.
	var hit: Dictionary={}
	for hurt: Dictionary in g.space.hurtboxes[id]:
		var offset: Vector3=g.space.bodies[id].basis*hurt.offset
		var a: Vector3=_previous[id]+offset
		var b: Vector3=g.pos(id)+offset
		var t: float=g.Space._segment_sphere(start-a,shot.velocity-(b-a),region.radius+hurt.radius)
		if t<0. or t>=best:continue
		best=t
		var center:=a.lerp(b,t)
		var point:=center+center.direction_to(start+shot.velocity*t)*float(hurt.radius)
		hit={"source":HERO,"target":id,"execution":hero.execution,"segment":shot.key,"region":region.region_id,
			"part":hurt.part,"time":t,"surface_point":point,"priority":100,"damage":region.damage,
			"block_cost":region.block_cost,"interrupt":false,"attacker_freeze":0,"target_freeze":region.target_freeze}
	if hit.is_empty():return
	hero.attack_segments[shot.key]=true
	result.contacts.append(hit)
	impact=g._step
	impact_key=shot.key
	shot.clear()

func on_bolt(id: StringName,key: StringName) -> void:
	var m=g.mage
	var state: Dictionary=m.victim(id)
	if state.resist_at==g._step:return
	state.juggle_until=0
	state.juggle_push=Vector3.ZERO
	state.bounce=key==&"bolt_earth" and g._airborne(id)
	if key==&"bolt_wind":
		_lift(id)
		renewed=true
		launcher_step=g._step
		launch_pending=id
		m._launch_target=&""
		m._say("风 · 再次挑起",id)

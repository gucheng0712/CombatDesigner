extends Node3D
## This scene owns locomotion and scoring. CombatDesigner owns action arbitration,
## input buffers, hit volumes, hit-stop, blocking and damage for every actor.
const World = preload("res://addons/combat_designer/world.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Courtyard := preload("courtyard.gd")
const FOE := preload("sentinel.tres")
const HERO := &"player"
const CHARGE := 5
const LIMIT := 6.12
const RUN_STEP := .092
var origin := Vector3.ZERO
var evade_heading := Vector3.ZERO
const COMBO_TIME := 105
const SETS := [1,8,3]
const SLOTS := [Vector3(0,0,0),Vector3(1.7,0,-1.65),Vector3(-0.2,0,1.9),
	Vector3(-1.75,0,-1.88),Vector3(3.4,0,0.64),Vector3(-2.6,0,1.12),
	Vector3(2.35,0,2.75),Vector3(0.15,0,-3.35)]
var world: World
var space: Space
var config: CDCharacterConfig
var targets: Array[StringName] = []
var drill := 0
var target_health := 225
var move := Vector3.ZERO
var aim := Vector3.ZERO
var focus := Vector3.ZERO
var face := Vector3.RIGHT
var start := Vector3.ZERO
var destination := Vector3.ZERO
var report := {}
var combo := 0
var last_hit := -500
var counter_end := -1
var target: StringName
var _intents: Array[StringName] = []
var _scored := {}
var _pull := {}
var _last_action := -1
var _crowd_center := Vector3.ZERO
var _lifted := {}
var _hits := 0
var _step := 0
var _frozen := false
var _bodies: Node3D
var action: StringName = &"idle"
var frame := 0
var was_blocked := false

const BLADE := preload("iris.tres")
var loadout: CDCharacterConfig = BLADE
const AIR := [&"air1",&"air2",&"air3",&"chase",&"step",&"double_jump",&"jump",&"fall"]
const CUTS := [&"cut1",&"cut2",&"cut3",&"break_cut",&"air1",&"air2",&"air3"]
const HEIGHT := 1.78
var hold_rise := false
var can_step := false
var air_chain_spent := false
var lift_target: StringName
var _auto_follow := false
var _pinned: StringName
var _pin_end := -1
var _entry_height := 0.0
var _air_anchor := 0.0

func _ready() -> void:
	Courtyard.courtyard(self)

func _body(id: StringName, location: Vector3, direction: Vector3) -> void:
	var body := CharacterBody3D.new()
	body.position = location + Vector3.UP*0.008
	body.collision_layer = 2
	# Dash through targets. Body spacing is applied before the swept queries.
	body.collision_mask = 1
	_bodies.add_child(body)
	var col := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.3
	shape.height = 1.52
	col.shape = shape
	col.position.y = 0.76
	body.add_child(col)
	space.register_actor(id,body)
	space.teleport(id,body.position,direction)

func _setup(mode: int, hp: int) -> void:
	if _bodies:
		remove_child(_bodies)
		_bodies.queue_free()
	_bodies = Node3D.new()
	add_child(_bodies)
	world = World.new()
	space = Space.new()
	world.trace_capacity = 0
	world.impact_step = space.set_velocity
	world.spatial_step = _motion
	space.can_contact = _opposing
	drill = mode
	config = loadout
	targets.clear()
	_intents.clear()
	_pull.clear()
	_lifted.clear()
	_scored.clear()
	_last_action = -1
	was_blocked = false
	_frozen = false
	origin = Vector3.ZERO
	evade_heading = Vector3.ZERO
	start = Vector3.ZERO
	destination = Vector3.ZERO
	_hits = 0
	frame = 0
	_step = 0
	combo = 0
	last_hit = -500
	counter_end = -1
	action = &"idle"
	var spawn: Vector3 = [Vector3(1.04,0,-.52),Vector3(-3.65,0,1.26),Vector3(-1.5,0,0)][mode]
	face = -spawn.normalized()
	aim = Vector3.ZERO
	move = Vector3.ZERO
	focus = Vector3.ZERO
	_body(HERO,spawn,face)
	if not world.add_graph_actor(HERO,config,0,100): push_error("swordsman graph")
	for i: int in SETS[mode]:
		var id := StringName("sentinel_%d"%i)
		targets.append(id)
		var p: Vector3 = -spawn if mode==0 else SLOTS[i]
		if mode==2 and i>0: p = Vector3(3.3,0,-2.9 if i==1 else 2.9)
		_body(id,p,(pos(HERO)-p).normalized())
		if not world.add_graph_actor(id,FOE,100,hp): push_error("training golem graph")
	report = world.snapshot()
	target = targets[0]

func _opposing(source: StringName, victim: StringName) -> bool:
	return (source==HERO) != (victim==HERO)

func pos(id: StringName) -> Vector3:
	return space.bodies[id].position

static func flat(p: Vector3) -> Vector3:
	return Vector3(p.x,0,p.z)

static func on_deck(p: Vector3) -> Vector3:
	return Vector3(clampf(p.x,-LIMIT,LIMIT),0,clampf(p.z,-LIMIT,LIMIT))

func alive() -> int:
	var total := 0
	for id in targets:
		if world.values.health(id)>0: total+=1
	return total

func queue(intent: StringName) -> void:
	_intents.append(intent)

func _nearest_target() -> void:
	target = &""
	var p := flat(pos(HERO))
	var score := INF
	var sum := Vector3.ZERO
	var count := 0
	for id in targets:
		if world.values.health(id)<=0: continue
		var delta := flat(pos(id))-p
		var rank := delta.length()
		if aim!=Vector3.ZERO: rank += 3.2*(1.0-aim.dot(delta.normalized()))
		if rank<score:
			score = rank
			target = id
		if delta.length()<7.8:
			sum += flat(pos(id))
			count += 1
	_crowd_center = sum/count if count>0 else p+face*1.45

func _ground_intent(value: StringName) -> StringName:
	if value in [&"attack",&"storm"] and counter_end >= _step and action in [&"guard",&"idle"]:
		return &"riposte"
	if value==&"burst" and action==&"burst" and frame>=16:return &"retrace"
	return value

func _step_world(move_direction: Vector3, aim_direction: Vector3) -> Dictionary:
	move = flat(move_direction).limit_length(1)
	aim = flat(aim_direction).normalized()
	_step = world.world_step+1
	_select()
	var inputs := []
	for key in _intents:
		var intent := _intent(key)
		var heading := move if intent in [&"dodge",&"jump"] else aim
		if intent==&"dodge" and heading.is_zero_approx(): heading=-face
		var ttl := _lifetime(intent)
		inputs.append({"actor":HERO,"intent":intent,"ttl":ttl,"aim_direction":heading})
	_intents.clear()
	if drill==2 and _step%157==48:
		for id in targets:
			if world.values.health(id)>0 and flat(pos(HERO)-pos(id)).length()<2.35:
				inputs.append({"actor":id,"intent":&"attack","ttl":1})
				break
	report = world.step(inputs)
	if _step-last_hit>=COMBO_TIME: combo=0
	was_blocked = false
	for e: Dictionary in report.events:
		if e.actor==HERO:
			if e.kind=="block":
				if action==&"guard":counter_end = _step+44
				was_blocked = true
			elif e.kind=="hit":
				combo=0
				counter_end=-1
		elif e.kind=="hit" and e.source==HERO:
			_register_hit(e)
	return report

func _score_hit(e: Dictionary) -> void:
	combo+=1
	last_hit=_step
	_hits+=1
	var id: StringName = e.actor
	if not _scored.has(e.id) and action not in [&"burst",&"final"]:
		_scored[e.id]=true
		if world.values.stamina(HERO)<CHARGE:
			world.values.commit(HERO,1,0)
	if action==&"pull":
		# A low staggered front instead of snapping every enemy into a ring.
		var i := targets.find(id)
		var lateral := (float(i%3)-1.0)*1.03+.14*sin(i*1.8)
		var depth := (floorf(i/3.0)-.8)*.86 if targets.size()>4 else .23*cos(i*2.2)
		var point := focus+face.cross(Vector3.UP)*lateral+face*depth
		_pull[id] = {"end":_step+26,"point":on_deck(point)}
	elif action==&"rise":
		_lifted[id] = _step+54
		space.set_velocity(id,Vector3.UP*8.2)
	elif action==&"chase" and pos(id).y>0.2:
		_lifted[id] = _step+12
	elif action==&"final":
		_lifted.erase(id)
		_pull.erase(id)
		space.set_velocity(id,face*4.8+Vector3.UP*2.1)

func _start_action(actor: World.Actor) -> void:
	_last_action = actor.execution
	_scored.clear()
	start = flat(pos(HERO))
	var to := flat(pos(target))-start if not target.is_empty() else face*1.5
	var heading := flat(actor.execution_aim_direction)
	if not to.is_zero_approx(): face = to.normalized()
	if not heading.is_zero_approx() and (action in [&"dodge",&"jump"] or target.is_empty() or heading.dot(face)<0.3):
		face = heading.normalized()
	if action in [&"pull",&"burst",&"storm",&"chase",&"rise"] and start.distance_to(_crowd_center)>0.3:
		face = (_crowd_center-start).normalized()
	focus = on_deck(start+face*1.45)
	destination = start
	var distance := to.length()
	match action:
		&"dash":
			var travel := clampf(distance+2.65,4.75,7.4)
			destination = start+face*travel
		&"dodge":
			evade_heading = face
		&"burst":
			origin = start
			destination = start+face*clampf(start.distance_to(_crowd_center)+2.65,4.8,6.45)
		&"final":
			destination = origin
			if start.distance_to(origin)>.001:face=start.direction_to(origin)
		&"jump":
			destination=start+move*2.8
			space.set_velocity(HERO,Vector3.UP*7.4)
		&"cut1",&"cut2",&"cut3",&"counter":
			destination = start+face*clampf(distance-1.38,0,1.85)
		&"rise",&"pull",&"storm",&"chase":
			destination = start+face*clampf(start.distance_to(_crowd_center)-1.55,0,2.7)
			focus = on_deck(destination+face*1.45)
	destination=on_deck(destination)
	if action==&"burst" and start.distance_to(destination)>.001:
		face=start.direction_to(destination)
	if action not in [&"idle",&"guard"]:counter_end=-1

func _slip() -> Vector3:
	# Spend the impulse immediately. Steering replaces momentum instead of stacking with it.
	var speed := .302*pow(maxf(0,1.0-frame/18.0),.7)
	if move.is_zero_approx():return face*speed
	var blend := smoothstep(4,14,frame)
	var step := evade_heading.lerp(move,blend)*lerpf(speed,RUN_STEP,smoothstep(8,15,frame))
	if step.length_squared()>.0001:face=step.normalized()
	return step

func _move_character(actor: World.Actor) -> void:
	action=actor.behavior.behavior_id
	frame=actor.frame
	_frozen=actor.frozen_this_step
	if _frozen or actor.defeated: return
	if actor.execution!=_last_action:_begin(actor)
	var p := pos(HERO)
	var goal := destination
	var vertical := space.bodies[HERO].velocity.y
	match action:
		&"idle":
			if not move.is_zero_approx(): face=move.normalized()
			goal=flat(p)+move*RUN_STEP
		&"dash":
			goal=start.lerp(destination,smoothstep(7,24,frame))
		&"dodge":goal=flat(p)+_slip()
		&"jump":goal=start.lerp(destination,smoothstep(0,45,frame))
		&"storm",&"chase":
			# Small weight transfers, feet on the deck except during the chase.
			var side := face.cross(Vector3.UP)
			var lean := sin(PI*smoothstep(2,31,frame))-.88*sin(PI*smoothstep(31,60,frame))
			var offset := side*.64*lean
			goal=start.lerp(destination,smoothstep(0,12,frame))+offset
			if action==&"chase" and frame<58:
				var height := 1.68*smoothstep(0,15,frame)*(1.0-smoothstep(46,56,frame))
				vertical = clampf((height-p.y)*60,-14,12)+Space.GRAVITY/60
		&"burst":goal=start.lerp(destination,smoothstep(16,30,frame))
		&"final":goal=start.lerp(destination,smoothstep(8,22,frame))
		_:goal=start.lerp(destination,smoothstep(3,16,frame))
	var direction := face
	var velocity := (on_deck(goal)-flat(p))*60
	velocity.y=vertical
	space.drive(HERO,move,direction)
	space.set_velocity(HERO,velocity)
	# Align the body and the first active frame, even after a turn.
	if not direction.is_zero_approx(): space.bodies[HERO].rotation.y=atan2(-direction.x,-direction.z)

func _move_target(id: StringName, actor: World.Actor) -> void:
	if actor.frozen_this_step or actor.defeated:return
	var p := pos(id)
	var delta := flat(pos(HERO)-p)
	var wish := Vector3.ZERO
	var v := space.bodies[id].velocity
	var node := actor.behavior.behavior_id
	if node==&"idle" and drill==2 and delta.length()>1.88:
		wish = delta.normalized()*1.48
	if _pull.has(id) and _pull[id].end>=_step:
		wish = (Vector3(_pull[id].point)-flat(p))*8.5
	elif node==&"hurt":
		wish = flat(v)*0.88
	for other in targets:
		if id==other or world.values.health(other)<=0: continue
		var away := flat(p-pos(other))
		if away.length()<0.94:wish+=away.normalized()*(0.94-away.length())*9.0
	if _lifted.get(id,0)>=_step and v.y<.32 and p.y>1.38:
		v.y=Space.GRAVITY/60
	var new_p := on_deck(flat(p)+wish.limit_length(10.0)/60)
	var speed := (new_p-flat(p))*60
	speed.y=v.y
	space.drive(id,Vector3.ZERO,delta.normalized())
	space.set_velocity(id,speed)

func _motion(step: int, actors: Dictionary) -> Dictionary:
	_hero_motion(actors[HERO])
	for id in targets: _enemy_motion(id,actors[id])
	return space.advance(step,actors)

func reset(mode: int) -> void:
	target_health = 225 if mode==0 else 175
	_setup(mode,target_health)
	hold_rise=false
	can_step=false
	air_chain_spent=false
	lift_target=&""
	_pinned=&""
	_pin_end=-1
	_auto_follow=false
	_entry_height=0
	_air_anchor=0

func _live(id: StringName) -> bool:
	return not id.is_empty() and world.values.health(id)>0

func _near_lift() -> bool:
	if not _live(lift_target):return false
	var p := pos(HERO)
	var q := pos(lift_target)
	return p.y>.32 and q.y>.18 and absf(q.y-p.y)<1.23 and flat(q-p).length()<=1.96

func _select() -> void:
	_nearest_target()
	if _live(_pinned) and _step<=_pin_end and aim.is_zero_approx() and flat(pos(_pinned)-pos(HERO)).length()<5.8:
		target=_pinned
	if _live(lift_target) and (world.node_for(HERO) in AIR or world.node_for(HERO)==&"rise"):
		target=lift_target

func _lifetime(intent: StringName) -> int:
	match intent:
		&"attack":return 16
		&"dodge":return 12
		&"step":return 10
		&"double_jump":return 6
		&"riposte",&"ignore":return 1
		&"storm":return 23 if world.node_for(HERO)==&"rise" else 16
		_:return 18

func _intent(value: StringName) -> StringName:
	var current := world.node_for(HERO)
	if current in AIR:
		if value==&"jump":
			if can_step:return &"step"
			return &"double_jump"
		if value==&"attack" and air_chain_spent:return &"ignore"
	return _ground_intent(value)

func advance(direction: Vector3, aim_direction: Vector3) -> Dictionary:
	if world.node_for(HERO)==&"rise" and hold_rise and not _auto_follow and _live(lift_target) and pos(lift_target).y>.12:
		_auto_follow=true
		if not _intents.has(&"storm"):_intents.append(&"storm")
	var result := _step_world(direction,aim_direction)
	var state: Dictionary=result.actors[HERO]
	var vars: Dictionary=state.variables
	air_chain_spent=not bool(vars.get(&"can_air_attack",true))
	can_step=state.behavior in AIR and state.behavior!=&"step" and int(vars.get(&"air_steps_left",0))>0 and _near_lift()
	if state.behavior in [&"idle",&"hurt",&"dead"] and pos(HERO).y<.04:
		lift_target=&""
	return result

func _register_hit(event: Dictionary) -> void:
	_score_hit(event)
	var id: StringName = event.actor
	if not _live(id):return
	if id==target or not _live(_pinned) or _pin_end<_step:
		_pinned=id
		_pin_end=_step+70
	match action:
		&"cut1",&"cut2",&"dash":
			# Short glancing recoil gives the next step somewhere to travel.
			var push := 2.62
			space.set_velocity(id,face*push)
		&"cut3":
			space.set_velocity(id,face*10.5+Vector3.UP*2.35)
		&"break_cut":
			_pull.erase(id)
			space.set_velocity(id,face*1.9+Vector3.UP*5.55)
		&"rise":
			if id==target or not _live(lift_target):lift_target=id
			_lifted[id]=_step+66
			_pull.erase(id)
		&"chase",&"air1",&"air2",&"air3":
			if pos(id).y>.12:
				if not _live(lift_target) or id==target:lift_target=id
				_lifted[id]=_step+36
				var response := 3.15 if action==&"air3" else 1.85
				space.set_velocity(id,face*response+Vector3.UP*.95)
		&"plunge":
			_lifted.erase(id)
			space.set_velocity(id,face*7.6+Vector3.DOWN*10.0)

func _begin(actor: World.Actor) -> void:
	_start_action(actor)
	_entry_height=pos(HERO).y
	var to := flat(pos(target))-start if _live(target) else face*1.4
	match action:
		&"rise":
			_auto_follow=false
			lift_target=&""
		&"step":
			if _near_lift():
				_lifted[lift_target]=_step+43
				space.set_velocity(lift_target,Vector3.ZERO)
		&"plunge":
			if _live(lift_target):_lifted.erase(lift_target)
	if action in CUTS or action in [&"dash",&"rise",&"chase",&"plunge",&"step"]:
		if not to.is_zero_approx() and (actor.execution_aim_direction.is_zero_approx() or action in AIR or action==&"plunge"):
			face=to.normalized()
		var reach := 1.75 if action in [&"cut1",&"rise",&"break_cut"] else 1.23
		if action==&"dash":reach=5.85
		if action==&"chase":reach=4.6
		if action==&"step":reach=.22
		var stop := .73 if action==&"plunge" else 1.28
		destination=on_deck(start+face*clampf(to.length()-stop,0,reach))
		focus=on_deck(destination+face*1.16)
		if action==&"dash" and to.length()<1.6:destination=on_deck(start+face*.33)
	if action==&"double_jump":
		destination=on_deck(start+move*1.55)
		space.set_velocity(HERO,Vector3.UP*clampf((2.85-_entry_height)*3.8,2.2,6.65))
	if action==&"chase":
		_air_anchor=HEIGHT
	elif action in [&"air1",&"air2",&"air3",&"step"]:
		_air_anchor=clampf(_entry_height,.55,2.45)
		if _live(lift_target) and pos(lift_target).y>.45:
			_air_anchor=clampf(pos(lift_target).y,1.25,HEIGHT)

func _hero_motion(actor: World.Actor) -> void:
	_move_character(actor)
	if _frozen or actor.defeated:return
	var p := pos(HERO)
	var v := space.bodies[HERO].velocity
	var goal := start
	var height := -1.0
	match action:
		&"dash":
			goal=start.lerp(destination,smoothstep(1,13,frame))
		&"cut1",&"cut2",&"cut3",&"break_cut",&"rise":
			var contact: int={&"cut1":9,&"cut2":10,&"cut3":15,&"break_cut":17,&"rise":12}[action]
			goal=start.lerp(destination,smoothstep(1,contact,frame))
			if frame>contact+9:
				goal=flat(p)+move*RUN_STEP*smoothstep(contact+9,contact+17,frame)*.71
		&"chase":
			goal=start.lerp(destination,smoothstep(0,10,frame))
			if frame<26:height=lerpf(_entry_height,HEIGHT,smoothstep(0,11,frame))
		&"air1",&"air2",&"air3":
			goal=start.lerp(destination,smoothstep(0,9,frame))
			if frame<23:
				height=lerpf(_entry_height,_air_anchor,smoothstep(0,7,frame))-.15*smoothstep(14,23,frame)
		&"step":
			goal=start.lerp(destination,smoothstep(0,6,frame))
			height=lerpf(_entry_height,_air_anchor,smoothstep(0,9,frame))+.31*sin(PI*frame/18.0)
		&"double_jump":goal=start.lerp(destination,smoothstep(0,29,frame))
		&"fall":goal=flat(p)+move*.04
		&"plunge":
			goal=start.lerp(destination,smoothstep(0,12,frame))
			if frame<=14:height=_entry_height*(1.-smoothstep(3,14,frame))
			if _live(lift_target) and frame>=4 and frame<=14:
				space.set_velocity(lift_target,Vector3.DOWN*14)
		_:return
	if height>=0:
		v.y=clampf((height-p.y)*60,-23.0,17.0)+Space.GRAVITY/60
	space.set_velocity(HERO,(on_deck(goal)-flat(p))*60+Vector3.UP*v.y)

func _enemy_motion(id: StringName, actor: World.Actor) -> void:
	_move_target(id,actor)
	if actor.frozen_this_step or actor.defeated or _lifted.get(id,0)<_step:return
	if action in AIR and id==lift_target:
		var p := pos(id)
		var v := space.bodies[id].velocity
		if p.y>1.08:
			v.y=clampf((HEIGHT-p.y)*9,-3.0,3.5)+Space.GRAVITY/60
		var gap:=flat(pos(HERO)-p)
		if gap.length()>1.45 and gap.length()<2.9:
			v+=gap.normalized()*minf((gap.length()-1.45)*6,2.7)
		space.set_velocity(id,v)

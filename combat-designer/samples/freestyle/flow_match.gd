extends Node3D
## This scene owns locomotion and scoring. CombatDesigner owns action arbitration,
## input buffers, hit volumes, hit-stop, blocking and damage for every actor.
const World = preload("res://addons/combat_designer/world.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Courtyard := preload("courtyard.gd")
const CounterPush := preload("counter_push.gd")
const Duel = preload("elite_duel.gd")
const DUEL := 3
const MIXED := 4
const PAIR := 5
const FIST := 6
const BELL := 7
const SQUAD := 8
const BOSS := 9
const Posture = preload("warden_posture.gd")
var boss: Posture
var manual_target: StringName
const Encounter = preload("bell_encounter.gd")
var encounter: Encounter
# Local Editor Test overrides, indexed by actor instance.
var encounter_configs := {}
var encounter_opening: StringName
const ELITE := preload("elite.tres")
var elite_config: CDCharacterConfig = ELITE
var duel: Duel
# The editor owns trial_opening. The training shortcuts only change the
# opener of the next live duel, without enabling the editor replay inputs.
var trial_opening: StringName
var practice_opening: StringName
const FOE := preload("sentinel.tres")
const HERO := &"player"
const CHARGE := 5
const LIMIT := 6.12
const RUN_STEP := .092
var origin := Vector3.ZERO
var evade_heading := Vector3.ZERO
const COMBO_TIME := 105
# This only controls the launcher physics. A falling target is still eligible.
const LAUNCH_HOLD_STEPS := 180
const REBOUND_HOLD_STEPS := 84
const COUNTER_STEPS := 60
const SETS := [1,8,3]
const SLOTS := [Vector3(0,0,0),Vector3(1.7,0,-1.65),Vector3(-0.2,0,1.9),
	Vector3(-1.75,0,-1.88),Vector3(3.4,0,0.64),Vector3(-2.6,0,1.12),
	Vector3(2.35,0,2.75),Vector3(0.15,0,-3.35)]
var world: World
var space: Space
var config: CDCharacterConfig
var targets: Array[StringName] = []
var training := TrainingValues.new()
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
var combo_moves := {}
var _chase_spent := false
var last_hit := -500
var counter_end := -1
var counter_target: StringName
var push := CounterPush.new()
var lineup := false
var guard_held := false
var golem_resists_parry := false
var parried: Array[StringName] = []
var block_step := -100
var _pending_bounces := {}
var bounced: Array[StringName] = []
var target: StringName
var _intents: Array[StringName] = []
var _scored := {}
var _pull := {}
var _gather_slots := {}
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

const Assassin := preload("assassin_combat.gd")
const SHADOW := preload("assassin.tres")
var assassin: Assassin
const Mage := preload("mage_combat.gd")
const MAGE := preload("mage.tres")
var mage: Mage
var fixed_facing := false

func is_assassin() -> bool:
	return assassin != null

func is_parry(source: StringName) -> bool:
	return source in parried

const BLADE := preload("iris.tres")
var loadout: CDCharacterConfig = BLADE
const AIR := [&"air1",&"air2",&"air3",&"chase",&"step",&"double_jump",&"jump",&"fall"]
const CUTS := [&"cut1",&"cut2",&"cut3",&"break_cut",&"air1",&"air2",&"air3"]
const HEIGHT := 1.78
var hold_rise := false
var can_step := false
var air_chain_spent := false
var lift_target: StringName
var can_follow := false
var _chase_rule: CDBehaviorTransition
var _auto_follow := false
var _pinned: StringName
var _pin_end := -1
var _entry_height := 0.0
var _air_anchor := 0.0

class TrainingValues extends "res://addons/combat_designer/value_rules.gd":
	var infinite_golem_health := false
	var practice := true

	func evaluate_contact(contact: Dictionary, available: int, effects: Dictionary) -> Dictionary:
		if contact.get("substituted", false):
			return {"kind":"block", "settles":true, "damage":0, "stamina_cost":0, "interrupt":false}
		var result := super(contact, available, effects)
		if practice and infinite_golem_health and contact.target not in [HERO, Duel.ID] and result.settles:
			result["health_loss"] = 0
		return result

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
	training.reset()
	training.practice = mode < DUEL
	world = World.new(training)
	space = Space.new()
	world.trace_capacity = 0
	world.impact_step = space.set_velocity
	world.spatial_step = _motion
	if encounter:
		world.contact_step = _review_contacts
		world.detailed_targets = true
	space.can_contact = _opposing
	drill = mode
	config = loadout
	mage = Mage.new(self) if config.graph.graph_id == &"mage" else null
	assassin = Assassin.new(self) if config.graph.graph_id == &"assassin" else null
	if assassin:
		space.sample_bearing = true
		world.occluded = assassin.occluded
		world.detailed_targets = true
	_chase_rule = null
	var launcher := config.graph.node_for(&"rise")
	if launcher:
		for rule: CDBehaviorTransition in launcher.rules:
			if rule.target==&"chase":
				_chase_rule = rule
				break
	targets.clear()
	_intents.clear()
	_pull.clear()
	_gather_slots.clear()
	_lifted.clear()
	_pending_bounces.clear()
	bounced.clear()
	parried.clear()
	push=CounterPush.new()
	guard_held = false
	block_step = -100
	counter_target = &""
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
	_clear_combo()
	last_hit = -500
	counter_end = -1
	action = &"idle"
	var spawn := Vector3(-2.3, 0, 0)
	if duel:
		if not duel.opening.is_empty():
			spawn = Vector3(-2.75 if duel.opening == &"leap" else -.85, 0, 0)
	elif not encounter:
		spawn = [Vector3(1.04,0,-.52),Vector3(-3.65,0,1.26),Vector3(-1.5,0,0)][mode]
	if lineup:spawn=Vector3(-1.9,0,-1)
	face = Vector3.RIGHT if lineup else -spawn.normalized()
	aim = Vector3.ZERO
	move = Vector3.ZERO
	focus = Vector3.ZERO
	_body(HERO,spawn,face)
	if not world.add_graph_actor(HERO,config,5 if assassin else 0,100): push_error("player graph")
	var count: int = encounter.ids.size() if encounter else (1 if duel else SETS[mode])
	for i: int in count:
		if encounter:
			var enemy: StringName = encounter.ids[i]
			targets.append(enemy)
			var where: Vector3 = encounter.positions[enemy]
			_body(enemy,where,(pos(HERO)-where).normalized())
			if not world.add_graph_actor(enemy,encounter.configs[enemy],100,encounter.hp[enemy]):
				push_error("Invalid encounter graph for %s" % enemy)
			continue
		var id := Duel.ID if duel else StringName("sentinel_%d"%i)
		targets.append(id)
		var p: Vector3 = -spawn if mode==0 or duel else SLOTS[i]
		if mode==2 and i>0: p = Vector3(3.3,0,-2.9 if i==1 else 2.9)
		if lineup:p=Vector3(-.2+i*1.48,0,-1)
		_body(id,p,(pos(HERO)-p).normalized())
		if not world.add_graph_actor(id,elite_config if duel else FOE,100,hp): push_error("golem graph")
	if encounter and world.skills:
		world.skills.space = space
		world.skills.ground_contact = _ground_contact
	report = world.snapshot()
	target = targets[0]

func outcome() -> StringName:
	if encounter:return encounter.result
	return duel.result if duel else &""

func is_elite(id: StringName) -> bool:
	return id in [Duel.ID, &"captain", Posture.ID]

func switch_target(delta: int) -> void:
	if not encounter or not outcome().is_empty():return
	if delta == 0:
		manual_target = &""
		return
	var start_at := targets.find(manual_target if _live(manual_target) else target)
	for offset in range(1,targets.size()+1):
		var id := targets[posmod(start_at+delta*offset,targets.size())]
		if _live(id):
			manual_target = id
			return

func enemy_label(id: StringName) -> String:
	if id == &"captain":return "领阵魔像"
	if id == Posture.ID:return "裂钟守卫"
	if encounter:
		if id == &"bell_1":return "鸣钟手"
		if drill == PAIR:return "拳卫  " + ("甲" if id == &"fist_1" else "乙")
		return "拳卫"
	return "精英魔像" if duel else "训练魔像"

func _ground_contact(source: StringName, point: Vector3, victim: StringName) -> bool:
	if (source==HERO) == (victim==HERO):return false
	return Duel.obstruction(space,point,pos(victim)).is_empty()

func _opposing(source: StringName, victim: StringName) -> bool:
	if push.velocity.has(source) or (source == Posture.ID and boss and boss.broken()):return false
	if assassin and source == HERO and not assassin.accepts(victim):return false
	if (encounter or duel or assassin or mage) and not Duel.obstruction(space, pos(source), pos(victim)).is_empty():
		return false
	if source==HERO and action==&"counter":return victim==counter_target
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

# Transfer control without cancelling an already committed animation or
# the automatic follow-ups of a confirmed aerial pursuit.
func release_demo_inputs() -> void:
	guard_held = false
	_intents.clear()
	world.clear_buffered_inputs(HERO)
	if assassin:assassin.clear_buffered_inputs()
	if mage:mage.clear_buffered_inputs()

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
	if value in [&"attack",&"storm"] and counter_end >= _step and _live(counter_target) and world.node_for(HERO) in [&"guard",&"guard_hold",&"idle"]:
		return &"riposte"
	if value==&"burst" and action==&"burst" and frame>=16:return &"retrace"
	return value

func _step_world(move_direction: Vector3, aim_direction: Vector3) -> Dictionary:
	move = flat(move_direction).limit_length(1)
	aim = flat(aim_direction).normalized()
	_step = world.world_step+1
	if boss:boss.begin_step()
	_select()
	var inputs := []
	# Both perfect guards interrupt the actual attacker, including a pending
	# second punch. The graph consumes this once on its first unfrozen frame.
	for id in parried:
		inputs.append({"actor":id,"intent":&"parried","ttl":1})
	parried.clear()
	if assassin:
		assassin.sample(inputs, _intents)
	elif mage:
		mage.sample(inputs,_intents)
	else:
		_sword_inputs(inputs)
	_intents.clear()
	if encounter:
		encounter.choose(self,inputs)
	elif duel:
		var busy := push.velocity.has(Duel.ID) or (is_assassin() and assassin.held(Duel.ID))
		duel.choose(report, space, busy or (mage and mage.held(Duel.ID)), inputs, _seen())
	elif drill==2 and _step%157==48:
		for id in targets:
			if push.velocity.has(id) or (assassin and assassin.held(id)) or (mage and mage.held(id)):continue
			if world.node_for(id)==&"idle" and _live(id) and not _airborne(id) and flat(_seen()-pos(id)).length()<2.35:
				inputs.append({"actor":id,"intent":&"attack","ttl":1})
				break
	report = world.step(inputs)
	if assassin:assassin.resolve()
	if mage:mage.resolve()
	for bump in push.impacts:
		var pushed: StringName = bump.target
		_pull.erase(pushed)
		_lifted.erase(pushed)
	if combo>0 and _step-last_hit>=COMBO_TIME and not _airborne(lift_target):
		_clear_combo()
	was_blocked = false
	for e: Dictionary in report.events:
		if e.actor==HERO:
			if e.kind=="block":
				was_blocked = true
				if assassin:continue
				if mage:
					if mage.deflections.get(e.source,-1)==_step and _live(e.source):
						parried.append(e.source)
					continue
				if action==&"guard" and (encounter or duel or not golem_resists_parry) and _live(e.source):
					parried.append(e.source)
					counter_target=e.source
					counter_end=_step+COUNTER_STEPS
				else:
					block_step=_step
			elif e.kind=="hit":
				_clear_combo()
				counter_end=-1
		elif e.kind=="hit" and e.source==HERO:
			_register_hit(e)
	_resolve_bounces()
	if boss:boss.settle()
	if encounter:encounter.observe(self)
	if not manual_target.is_empty() and not _live(manual_target):manual_target = &""
	if duel:
		var deadline := counter_end
		if mage:
			# The trace shows the last valid input step. QTE expiry is exclusive.
			deadline = mage.qte_end - 1 if mage.qte == &"riposte" and mage.qte_target == Duel.ID else -1
		duel.observe(report, elite_config, is_parry(Duel.ID), deadline, world.trace_capacity > 0)
	return report

func _resolve_bounces() -> void:
	bounced.clear()
	for id: StringName in _pending_bounces.keys():
		if not _live(id):
			_pending_bounces.erase(id)
			continue
		if not report.spatial.movement[id].grounded:continue
		# One floor contact per confirmed plunge. A new hit is needed for another bounce.
		var direction: Vector3 = _pending_bounces[id]
		_pending_bounces.erase(id)
		# A bounce starts on the actual contact surface. Keep the same
		# apex over a pier so the next ground strike can still reach it.
		var lift := 7.85
		if duel or encounter:
			lift = sqrt(2.0 * Space.GRAVITY * maxf(.1, 1.58 - pos(id).y))
		space.set_velocity(id,direction*.85+Vector3.UP*lift)
		_lifted[id]=_step+REBOUND_HOLD_STEPS
		bounced.append(id)
		if id==target or not _live(lift_target):lift_target=id

# In the duel, a landed opener is spent for this combo. It can always
# be followed up. Training remains unrestricted.
func spent(skill: StringName) -> bool:
	return (duel != null or encounter != null) and skill in [&"rise", &"dash"] and combo_moves.has(skill)


func _clear_combo() -> void:
	_chase_spent=false
	combo=0
	combo_moves.clear()

# Pick a compact triangle in the fixed arena axes. Only the enemies struck by
# the pull travel to these slots, using the regular collision-limited motion.
# Keep the slots through both hits so a crossing never flips the formation.
func _plan_gather() -> void:
	_gather_slots.clear()
	if drill != SQUAD:return
	var order := targets.filter(_live)
	if order.size() < 2:return
	var back := Vector3(2.6,0,8.5).normalized()
	var axis := Vector3.UP.cross(back)
	order.sort_custom(func(a: StringName, b: StringName) -> bool:
		var d := (pos(a)-pos(b)).dot(axis)
		return d < 0. if absf(d) > .0001 else String(a)<String(b))
	var count := order.size()
	var best := INF
	# Fit against the rim, keep the nearest guard out of the sword hand,
	# and prefer the short path round the group over pulling through it.
	for flip in [-1.,1.]:
		for skew in [-.44,.44]:
			var cost := 0.
			var slots := {}
			for i in count:
				var id: StringName = order[i]
				var side := float(i)-.5*(count-1)
				var depth: float = skew*side + (flip*(.82-1.23*absf(side)) if count==3 else 0.)
				var goal := focus + axis*side*(1.01 if count==3 else 1.58) + back*depth
				# Rotate the near wing towards the centre without compressing
				# the formation behind the sword hand.
				if count==3 and side!=0. and absf(depth)>.4 and goal.distance_to(destination)<1.65:
					goal-=axis*side*.54
					goal+=back*signf(depth)*.35
				var point := on_deck(goal)
				cost += 12.*goal.distance_squared_to(point) + .12*flat(pos(id)).distance_to(point)
				cost += 9.*maxf(0.,1.02-point.distance_to(destination))
				slots[id] = point
			if cost < best:
				best = cost
				_gather_slots = slots


func _score_hit(e: Dictionary) -> void:
	if duel or encounter:
		if action == &"chase":
			_chase_spent = true
		elif action == &"counter" or action == &"rise" or (action == &"plunge" and not combo_moves.has(action)):
			_chase_spent = false
	combo+=1
	combo_moves[e.id if mage else action]=true
	last_hit=_step
	_hits+=1
	var id: StringName = e.actor
	if assassin or mage:return
	if not _scored.has(e.id) and action not in [&"burst",&"final"]:
		_scored[e.id]=true
		if world.values.stamina(HERO)<CHARGE:
			world.values.commit(HERO,1,0)
	if boss and not boss.can_lift:return
	if action==&"pull":
		# A low staggered front instead of snapping every enemy into a ring.
		var i := targets.find(id)
		var lateral := (float(i%3)-1.0)*1.03+.14*sin(i*1.8)
		var depth := (floorf(i/3.0)-.8)*.86 if targets.size()>4 else .23*cos(i*2.2)
		var point := focus+face.cross(Vector3.UP)*lateral+face*depth
		_pull[id] = {"end":_step+26,"point":_gather_slots.get(id,on_deck(point))}
	elif action==&"rise":
		# Stagger the apex of a shared launch by mass. Pursuit still
		# tracks the actual chosen victim and requires a real hit.
		var lift := 8.2
		if drill==SQUAD and alive()>1:
			if id==&"captain":lift=7.55
			if id==&"bell_1":lift=8.85
		space.set_velocity(id,Vector3.UP*lift)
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
	if action!=&"counter" and not heading.is_zero_approx() and (action in [&"dodge",&"jump"] or target.is_empty() or heading.dot(face)<0.3):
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
			# A blocked burst leaves the victim in front of the sword.
			if start.distance_to(origin) > (.4 if duel or encounter else .001):
				face=start.direction_to(origin)
		&"jump":
			destination=start+move*2.8
			space.set_velocity(HERO,Vector3.UP*7.4)
		&"counter":
			# The victim stays planted. Leave room for the blade to pass
			# in front of the torso and for the next cut to step back in.
			destination=start+face*clampf(distance-1.74,-.4,2.3)
		&"cut1",&"cut2",&"cut3":
			destination = start+face*clampf(distance-1.38,0,1.85)
		&"rise",&"pull",&"storm",&"chase":
			destination = start+face*clampf(start.distance_to(_crowd_center)-1.55,0,2.7)
			focus = on_deck(destination+face*1.45)
	destination=on_deck(destination)
	if action==&"pull":_plan_gather()
	if action==&"burst" and start.distance_to(destination)>.001:
		face=start.direction_to(destination)
	if action not in [&"idle",&"guard",&"guard_hold"]:counter_end=-1


func _clamp_travel() -> void:
	# Clamp the entire path once. Repeatedly seeking an unreachable
	# destination used to accumulate speed and slide around the far corner.
	if (encounter or duel) and action in [&"burst", &"final", &"dash"]:
		var body: CharacterBody3D = space.bodies[HERO]
		var hit := body.move_and_collide(destination - start, true)
		if hit and hit.get_normal().dot(Vector3.UP) < .5:
			destination = start + flat(hit.get_travel())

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
	if actor.execution!=_last_action:
		if assassin:
			_start_action(actor)
			assassin.begin(actor)
		elif mage:
			_start_action(actor)
			mage.begin(actor)
		else:
			_begin(actor)
	if assassin and assassin.motion(actor):return
	if mage and mage.motion(actor):return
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
		&"counter":
			goal=start.lerp(destination,smoothstep(5,14,frame))
			goal-=face*.18*sin(PI*smoothstep(0,11,frame))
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

func _seen() -> Vector3:
	return assassin.visible_position() if assassin else pos(HERO)

func _move_target(id: StringName, actor: World.Actor) -> void:
	if actor.frozen_this_step or actor.defeated:return
	var p := pos(id)
	if assassin and assassin.held(id):
		assassin.hold(id)
		return
	var delta := flat(_seen()-p)
	var wish := Vector3.ZERO
	var v := space.bodies[id].velocity
	var node := actor.behavior.behavior_id
	if push.velocity.has(id):
		space.drive(id,Vector3.ZERO,delta.normalized())
		space.set_velocity(id,push.motion_velocity(id,v.y,actor.behavior.gravity_scale))
		return
	var facing := delta.normalized()
	var intent := {}
	if encounter:
		intent = encounter.motion(self,id,actor)
		wish = intent.walk
		facing = intent.facing
	elif duel:
		facing = duel.facing(node, actor.frame, actor.behavior, delta)
		if node == &"idle":
			wish = duel.walk
	elif node==&"idle" and drill==2 and not lineup and delta.length()>1.88:
		wish = delta.normalized()*1.48
	if _pull.has(id) and _pull[id].end>=_step:
		wish = (Vector3(_pull[id].point)-flat(p))*8.5
	elif node==&"hurt" and not mage:
		# The mage integrates hit reactions in enemy_motion() below.
		# Feeding this velocity back into that push would compound it.
		wish = flat(v)*0.88
	for other in targets:
		if id==other or world.values.health(other)<=0: continue
		var away := flat(p-pos(other))
		if away.length()<0.94:wish+=away.normalized()*(0.94-away.length())*9.0
	if _lifted.get(id,0)>=_step and v.y<.32 and p.y>1.38:
		if duel or encounter:
			v.y = maxf(-2.4, v.y - .10) + Space.GRAVITY/60
		else:
			v.y=Space.GRAVITY/60
	if mage:wish=mage.enemy_motion(id,wish)
	var new_p := flat(p)+wish.limit_length(10.)/60
	# Fire can reach the actual rim beyond the normal walking area.
	new_p.x=clampf(new_p.x,minf(-LIMIT,p.x),maxf(LIMIT,p.x))
	new_p.z=clampf(new_p.z,minf(-LIMIT,p.z),maxf(LIMIT,p.z))
	var speed := (new_p-flat(p))*60
	speed.y=v.y
	if mage:speed=mage.air.adjust_enemy(id,speed)
	if drill in [0,1] and fixed_facing:
		facing = -space.bodies[id].basis.z
	if intent.has("velocity"):speed = intent.velocity
	if boss and boss.broken():facing = -space.bodies[id].basis.z
	if boss and boss.busy() and node in [&"ram",&"sweep",&"crush",&"bell"]:
		speed = Vector3.UP * v.y
	if duel and node == &"leap":
		speed = duel.leap_velocity(space.bodies[id],delta,actor.frame,actor.behavior)
	space.drive(id,Vector3.ZERO,facing)
	space.set_velocity(id,speed)

func _motion(step: int, actors: Dictionary) -> Dictionary:
	push.begin_step(space,targets)
	_hero_motion(actors[HERO])
	for id in targets: _enemy_motion(id,actors[id])
	var result := space.advance(step,actors)
	push.resolve(space,targets,actors,result.movement)
	if encounter:
		if boss:boss.motion(actors[Posture.ID])
		encounter.prepare_spawns(self,actors)
	else:
		_apply_combat_rules(actors,result)
	return result

func _review_contacts(actors: Dictionary, contacts: Array, movement: Dictionary) -> Dictionary:
	var result := {"contacts":contacts, "movement":movement}
	for c: Dictionary in contacts:
		if c.segment in [&"bell_drop",&"bell_echo"] or (c.source == Posture.ID and actors[c.source].behavior.behavior_id == &"crush") or (c.source == &"captain" and actors[c.source].behavior.behavior_id == &"leap"):
			c.guardable = false
	_apply_combat_rules(actors,result)
	if boss:boss.review(actors,result)
	return result

func _apply_combat_rules(actors: Dictionary, result: Dictionary) -> void:
	if assassin:assassin.contacts(actors, result)
	if mage:mage.contacts(actors, result)
	elif action==&"counter":
		# A planted riposte still deals its hit and hit-stop, but the short
		# generic hurt reaction must not replace the longer parry opening.
		for contact: Dictionary in result.contacts:
			if contact.source==HERO and actors[contact.target].behavior.behavior_id==&"stagger":
				contact.interrupt=false

func reset(mode: int) -> void:
	if mode!=2:lineup=false
	if mode != DUEL:practice_opening = &""
	var opening := trial_opening if not trial_opening.is_empty() else practice_opening
	duel = Duel.new(opening) if mode == DUEL else null
	manual_target = &""
	boss = Posture.new(self) if mode == BOSS else null
	encounter = Encounter.new(mode) if mode >= MIXED else null
	if encounter:
		encounter.opening = encounter_opening
		for id: StringName in encounter.ids:
			if encounter_configs.has(id):encounter.configs[id] = encounter_configs[id]
	target_health = 450 if duel else (225 if mode==0 else 175)
	_setup(mode,target_health)
	hold_rise=false
	can_step=false
	air_chain_spent=false
	lift_target=&""
	can_follow=false
	_pinned=&""
	_pin_end=-1
	_auto_follow=false
	_entry_height=0
	_air_anchor=0

func _live(id: StringName) -> bool:
	return not id.is_empty() and world.values.health(id)>0

func _airborne(id: StringName) -> bool:
	return _live(id) and report.has("spatial") and not report.spatial.movement[id].grounded

func _near_lift() -> bool:
	if not _live(lift_target):return false
	var p := pos(HERO)
	var q := pos(lift_target)
	return p.y>.32 and q.y>.18 and absf(q.y-p.y)<1.23 and flat(q-p).length()<=1.96

func _select() -> void:
	_nearest_target()
	if _live(manual_target):target = manual_target
	if assassin:
		assassin.select()
		return
	if mage and encounter:
		if _live(mage.air.target) and world.node_for(HERO) in mage.Air.CAST:
			target = mage.air.target
			return
		if _live(mage._executing):
			target = mage._executing
			return
	if manual_target.is_empty() and _live(_pinned) and _step<=_pin_end and aim.is_zero_approx() and flat(pos(_pinned)-pos(HERO)).length()<5.8:
		target=_pinned
	if _live(lift_target) and (world.node_for(HERO) in AIR or world.node_for(HERO)==&"rise"):
		target=lift_target
	if _live(counter_target) and (counter_end>=_step or world.node_for(HERO)==&"counter"):
		target=counter_target

func _lifetime(intent: StringName) -> int:
	match intent:
		&"attack":return 16
		&"dodge":return 12
		&"step":return 10
		&"double_jump":return 6
		&"riposte",&"ignore",&"late_chase":return 1
		&"follow":return 23
		&"storm":return 16
		_:return 18

func _intent(value: StringName) -> StringName:
	var current := world.node_for(HERO)
	if value in [&"rise",&"storm"]:
		# Early taps wait for the graph's confirmed hit. After recovery the
		# ground follow is sampled only while the original victim is airborne.
		if current==&"rise":return &"follow"
		if can_follow:return &"late_chase"
	if spent(value):return &"ignore"
	if current in AIR:
		if value==&"jump":
			if can_step:return &"step"
			return &"double_jump"
		if value==&"attack" and air_chain_spent:return &"ignore"
	return _ground_intent(value)

func advance(direction: Vector3, aim_direction: Vector3) -> Dictionary:
	if not outcome().is_empty():
		return report
	if world.node_for(HERO)==&"rise" and hold_rise and not _auto_follow and _live(lift_target) and pos(lift_target).y>.12:
		_auto_follow=true
		if not _intents.has(&"storm") and not _intents.has(&"rise"):_intents.append(&"storm")
	var result := _step_world(direction,aim_direction)
	if assassin or mage:return result
	var state: Dictionary=result.actors[HERO]
	var vars: Dictionary=state.variables
	air_chain_spent=not bool(vars.get(&"can_air_attack",true))
	can_step=state.behavior in AIR and state.behavior!=&"step" and int(vars.get(&"air_steps_left",0))>0 and _near_lift()
	_update_follow(state)
	return result

func _update_follow(state: Dictionary) -> void:
	can_follow=false
	# Self-propelled flight is not a confirmed launcher or rebound.
	if (duel and world.node_for(Duel.ID) == &"leap") or (lift_target == &"captain" and world.node_for(lift_target) == &"leap"):
		lift_target = &""
		return
	# The last airborne input can commit on the landing step, one step before
	# frame zero of the chase. Keep that already accepted target until entry.
	if state.behavior==&"chase" and state.frame==0 and action!=&"chase":return
	var launcher: bool = state.behavior==&"rise"
	var on_ground: bool = report.spatial.movement[HERO].grounded and state.behavior not in AIR
	if not _airborne(lift_target):
		if _live(lift_target) and (lift_target in bounced or _pending_bounces.has(lift_target) or
				(report.actors[lift_target].freeze>0 and _lifted.get(lift_target,0)>=_step)):return
		# During hit stop the launcher has connected but the impulse hasn't moved the victim yet.
		if launcher and _live(lift_target) and not report.spatial.movement[lift_target].landed:return
		lift_target=&""
		# Other attacks can also send the selected opponent airborne.
		if launcher or not on_ground or not _airborne(target):return
		lift_target=target
	if not on_ground or not _chase_rule or _chase_spent:return
	var node := config.graph.node_for(world.node_for(HERO))
	if not launcher and &"late_chase" in node.blocked_globals:return
	var reach := _chase_rule.target_distance
	if reach>0.0 and flat(pos(HERO)-pos(lift_target)).length()>reach:return
	if (duel or encounter) and not _opposing(HERO, lift_target):return
	var link := node.definition.find_window(_chase_rule.window_id if launcher else &"link")
	can_follow=link!=null and state.frame>=link.start_frame and state.frame<link.end_frame

func _register_hit(event: Dictionary) -> void:
	_score_hit(event)
	if assassin or mage:return
	var id: StringName = event.actor
	push.velocity.erase(id)
	if not _live(id):return
	if boss and not boss.can_lift:return
	if id==target or not _live(_pinned) or _pin_end<_step:
		_pinned=id
		_pin_end=_step+70
	match action:
		&"counter":
			_lifted.erase(id)
			_pull.erase(id)
			space.set_velocity(id,Vector3.ZERO)
		&"cut1",&"cut2",&"dash":
			# Short glancing recoil gives the next step somewhere to travel.
			var push := 2.62
			space.set_velocity(id,face*push)
		&"cut3":
			# The heavier opponent plants its feet after the ground finisher.
			# Dedicated launches and plunges still use their full air routes.
			space.set_velocity(id, face * 4.5 if is_elite(id) else face * 10.5 + Vector3.UP * 2.35)
		&"break_cut":
			_pull.erase(id)
			space.set_velocity(id,face*1.9+Vector3.UP*5.55)
		&"rise":
			if id==target or not _live(lift_target):
				lift_target=id
			_lifted[id]=_step+(42 if duel or encounter else LAUNCH_HOLD_STEPS)
			_pull.erase(id)
		&"chase",&"air1",&"air2",&"air3":
			if pos(id).y>.12:
				if not _live(lift_target) or id==target:lift_target=id
				_lifted[id]=_step+(23 if duel or encounter else 36)
				var response := 3.15 if action==&"air3" else 1.85
				space.set_velocity(id,face*response+Vector3.UP*.95)
		&"plunge":
			_lifted.erase(id)
			_pull.erase(id)
			_pending_bounces[id]=face
			if id==target or not _live(lift_target):lift_target=id
			space.set_velocity(id,Vector3.DOWN*16.0)

func _begin(actor: World.Actor) -> void:
	if actor.behavior.behavior_id==&"chase" and _live(lift_target):
		target=lift_target
		# Carry the victim through the approach even on the last valid press.
		_lifted[target]=maxi(_lifted.get(target,0),_step+12)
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
	if action in CUTS or action in [&"dash",&"rise",&"chase",&"plunge",&"step"]:
		if not to.is_zero_approx() and (actor.execution_aim_direction.is_zero_approx() or action in AIR or action==&"plunge"):
			face=to.normalized()
		var reach := 1.75 if action in [&"cut1",&"rise",&"break_cut"] else 1.23
		if action==&"dash":reach=5.85
		if action==&"chase":reach=4.6
		if action==&"step":reach=.22
		var stop := .73 if action==&"plunge" else 1.28
		var retreat := 0.
		# A single-target dive may cross the near edge of a gathered pack.
		# Land at sword reach so the grounded sweep starts outside the crowd.
		if drill==SQUAD and action==&"plunge" and alive()>1:
			stop = 1.35
		if encounter and action in [&"rise",&"chase",&"air1",&"air2",&"air3"] and alive() > 1:
			# A gathered pair can close in while the sword is rising. Keep
			# the near edge of the arc open instead of entering their bodies.
			stop = 1.62
			retreat = .44 if action == &"chase" else .18
		destination=on_deck(start+face*clampf(to.length()-stop,-retreat,reach))
		focus=on_deck(destination+face*1.16)
		if action==&"dash" and to.length()<1.6:destination=on_deck(start+face*.33)
	_clamp_travel()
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
	if assassin or mage or _frozen or actor.defeated:return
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
		# Catch the last part of the descent before the thrust becomes active.
		if action==&"chase" and frame==0 and v.y<=0.0 and p.y<1.38:
			v.y=minf(9.0,(HEIGHT-p.y)*8.0)+Space.GRAVITY/60
		elif p.y>1.08:
			var anchor := HEIGHT
			if (duel or encounter) and action in [&"air1", &"air2", &"air3"]:
				# Lose height between impacts, lift briefly on contact.
				var age := clampf((_step - last_hit) / 20., 0., 1.)
				anchor += .15*sin(PI*age) - .23*age*age
			v.y=clampf((anchor-p.y)*(12 if duel or encounter else 9),-3.0,3.5)+Space.GRAVITY/60
		var gap:=flat(pos(HERO)-p)
		if not push.velocity.has(id) and gap.length()>1.45 and gap.length()<2.9:
			v+=gap.normalized()*minf((gap.length()-1.45)*6,2.7)
		space.set_velocity(id,v)


func _sword_inputs(inputs: Array) -> void:
	var current := world.node_for(HERO)
	# Holding the button can restore cover after a roll but never rearms a parry.
	if current==&"guard_hold" and not guard_held:
		inputs.append({"actor":HERO,"intent":&"lower_guard","ttl":1})
	elif current==&"idle" and guard_held and not _intents.has(&"guard"):
		inputs.append({"actor":HERO,"intent":&"resume_guard","ttl":1})
	for key in _intents:
		if key==&"guard" and current in [&"guard",&"guard_hold"]:continue
		var intent := _intent(key)
		var heading := move if intent in [&"dodge",&"jump"] else aim
		if intent==&"riposte":heading=Vector3.ZERO
		if intent==&"dodge" and heading.is_zero_approx(): heading=-face
		var ttl := _lifetime(intent)
		inputs.append({"actor":HERO,"intent":intent,"ttl":ttl,"aim_direction":heading})

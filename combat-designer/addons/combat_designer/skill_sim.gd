extends RefCounted
## Instances are owned by the combat world. Presentation only reads this table.
const Actor = preload("actor_state.gd")
const Track = preload("behavior_track.gd")
const Graph = preload("behavior_graph.gd")
const Skill = preload("skill_def.gd")
const Space = preload("spatial/arena_space.gd")
const Region = Skill.Region
var space: Space
var live := {}
var pending: Array[Dictionary] = []
var notices := {}
var events: Array[Dictionary] = []
var faults: Array[Dictionary] = []
var queries := 0
var serial := 0
var step := 0
var ground_valid: Callable
## A released ground strike can have line of sight from its own origin
## even when the caster has since been pushed behind cover.
var ground_contact: Callable
var obstacle_mask: int = 1
var _aim := {}
var _shapes := {}


func remove(id: StringName) -> void:
	for key: int in live.keys():
		if live[key].source == id:
			_log(live[key],"leave")
			live.erase(key)
	_aim.erase(id)


func reset() -> void:
	live.clear()
	pending.clear()
	notices.clear()
	events.clear()
	faults.clear()
	_aim.clear()
	serial = 0
	step = 0


func _eligible(source: StringName, target: StringName, actors: Dictionary) -> bool:
	return target != source and actors.has(target) and not actors[target].defeated and (
		not space or not space.can_contact.is_valid() or space.can_contact.call(source,target))


func validate(actor: Actor, definition: Resource, input: Dictionary, actors: Dictionary) -> String:
	if not definition: return ""
	for track: Track in definition.tracks:
		if track.kind != &"spawn": continue
		var skill := track.skill
		if skill.mode == Skill.Mode.GROUND:
			var point: Vector3 = input.get("ground_point",Vector3.INF)
			if not point.is_finite() or actor.position.distance_to(point) > skill.reach: return "invalid_ground"
			if ground_valid.is_valid() and not ground_valid.call(actor.id,point): return "invalid_ground"
		if skill.mode == Skill.Mode.HOMING or track.direction_policy == 2:
			var target := StringName(input.get("aim_target",&""))
			if not _eligible(actor.id,target,actors) or input.get("expired_lock",false) or actor.position.distance_to(actors[target].position) > skill.reach: return "invalid_skill_target"
	return ""


func remember(actor: Actor, input: Dictionary) -> void:
	_aim[actor.id] = {"execution": actor.execution,"target":input.get("aim_target",&""),"point":input.get("ground_point",Vector3.INF)}


func request(actor: Actor, track: Track, node: StringName, graph_path: String = "") -> void:
	var aim: Dictionary = _aim.get(actor.id,{})
	if aim.get("execution",-1) != actor.execution: aim = {}
	pending.append({"source":actor.id,"node":node,"frame":actor.frame,"execution":actor.execution,
		"revision":actor.revision,"graph":actor.graph.graph_id if actor.graph else &"","graph_path":graph_path,"track":track.track_id,
		"row":track,"target":aim.get("target",&""),"point":aim.get("point",Vector3.INF)})


func _log(e: Dictionary, reason: String, extra: Dictionary = {}) -> void:
	var row := {"world_step":step,"source":e.node,"actor":e.source,"revision":e.revision,"graph":e.graph,"graph_path":e.graph_path,
		"execution":e.execution,"frame":e.frame,"track":e.track,"entity":e.id,"skill":e.skill.skill_id,
		"skill_revision":e.hash,"attack_instance":"%s/%d/%d" % [e.source,e.execution,e.id],
		"segment":e.skill.segment,"pulse":e.pulse,"birth":e.birth,"age":e.age,"origin":e.origin,
		"position":e.position,"direction":e.direction,"distance":e.distance,"original_target":e.target,
		"reason":reason}
	row.merge(extra,true)
	events.append(row)


func _wall(source: StringName, origin: Vector3, motion: Vector3, radius: float) -> float:
	if not space: return INF
	var body: CharacterBody3D = space.bodies[source]
	var direct := body.get_world_3d().direct_space_state
	var q := PhysicsShapeQueryParameters3D.new()
	if not _shapes.has(radius):
		var sphere := SphereShape3D.new()
		sphere.radius = radius
		_shapes[radius] = sphere
	q.shape = _shapes[radius]
	q.transform.origin = origin
	q.collision_mask = obstacle_mask
	q.exclude = [body.get_rid()]
	if not direct.intersect_shape(q,1).is_empty(): return 0.0
	if motion.is_zero_approx(): return INF
	q.motion = motion
	var hit := direct.cast_motion(q)
	return hit[0] if hit.size() == 2 and hit[0] < 1.0 else INF


func _locate(e: Dictionary, actors: Dictionary) -> void:
	var actor: Actor = actors[e.source]
	var row: Track = e.row
	serial += 1
	var skill := row.skill.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as Skill
	var direction := actor.facing
	if row.direction_policy == 1 and not actor.execution_aim_direction.is_zero_approx():
		direction = actor.execution_aim_direction
	if row.direction_policy == 2 and actors.has(e.target):
		var aim: Vector3 = actors[e.target].position - actor.position
		aim.y = 0
		if not aim.is_zero_approx(): direction = aim.normalized()
	e.merge({"id":serial,"birth":step,"skill":skill,"hash":JSON.stringify(Graph._content(skill)).sha256_text(),
		"age":-1,"pulse":0,"ledger":{},"notified":false,"origin":actor.position,"position":actor.position,
		"direction":direction,"distance":0.0,"end":"","tracking":skill.mode == Skill.Mode.HOMING})
	for r: Region in skill.regions: r.sweep = true
	var offset := row.spawn_offset
	if not row.socket.is_empty():
		var pose: Dictionary = space._poses.frames[actor.id].to.get(row.socket,{}) if space else {}
		if not pose.has("transform"):
			e.end = "invalid_socket"
			return
		offset = pose.transform * offset
	e.origin = actor.position + offset.rotated(Vector3.UP,Vector3.FORWARD.signed_angle_to(direction if row.socket.is_empty() else actor.facing,Vector3.UP))
	if skill.mode == Skill.Mode.GROUND:
		if not e.point.is_finite() or (ground_valid.is_valid() and not ground_valid.call(actor.id,e.point)):
			e.end = "invalid_ground"
			return
		e.origin = e.point
	e.position = e.origin
	e.erase("point")
	e.erase("row")
	if skill.mode != Skill.Mode.GROUND:
		for r: Region in skill.regions:
			var start := actor.position + Vector3.UP * offset.y
			if _wall(e.source,start,e.origin + _offset(e,r) - start,r.radius) <= 1: e.end = "blocked_birth"


func _offset(e: Dictionary, r: Region) -> Vector3:
	return r.offset.rotated(Vector3.UP,Vector3.FORWARD.signed_angle_to(e.direction,Vector3.UP))


func _sample(e: Dictionary, r: Region, victim: Actor, motion: Vector3, limit: float, wall: float, contacts: Array) -> void:
	var origin: Vector3 = e.position + _offset(e,r)
	var skill: Skill = e.skill
	var ground := skill.mode == Skill.Mode.GROUND
	var parts: Array = space.hurtboxes[victim.id] if space else [{"part":&"torso","offset":Vector3.UP*0.9,"radius":0.43}]
	for hurt: Dictionary in parts:
		if not (r.mask & int(hurt.get("layer",8))) or not (r.layer & int(hurt.get("mask",4))): continue
		queries += 1
		var time := 1.0
		var target_point := victim.position
		if space:
			space.stats.candidates += 1
			if space.stats.candidates > space.max_candidates:
				_gap(e,r,"candidate budget")
				continue
		if ground:
			var delta := target_point - origin
			if absf(delta.y) > skill.height or Vector2(delta.x,delta.z).length() > r.radius: continue
		elif space:
			var path := {"points":[origin,origin+motion],"times":[0.0,1.0],"yaw0":0.0,"yaw1":0.0}
			var target_path: Dictionary = space._paths[victim.id]
			var before := space.uncovered.size()
			time = space._first_contact(path,target_path,r,Vector3.ZERO,Vector3.ZERO,hurt,e.source,Vector2.ZERO,{},space._hurt_mounts(victim.id,hurt))
			if space.uncovered.size() > before: _gap(e,r,"subdivision budget")
			if time >= 0: target_point = space._foot(target_path,time)
		else:
			time = Space._segment_sphere(origin-target_point-Vector3(hurt.offset),motion,r.radius+float(hurt.radius))
		if time < 0 or time > limit or time >= wall: continue
		var relative := origin + time * motion - target_point
		relative.y = 0
		var c := {"entity":e.id,"source":e.source,"execution":e.execution,"segment":skill.segment,
			"target":victim.id,"part":hurt.part,"region":r.region_id,"step":step,"time":time,"pulse":e.pulse,
			"attack_instance":"%s/%d/%d" % [e.source,e.execution,e.id],"damage":r.damage,"block_cost":r.block_cost,
			"interrupt":r.interrupt,"reaction_type":r.reaction_type,"priority":r.priority,
			"guard_front":victim.facing.dot(relative) >= 0,"target_freeze":r.target_freeze,
			"attacker_freeze":r.attacker_freeze if skill.freeze_source else 0}
		if r.sets_impact_velocity():
			c["impact_velocity"] = r.knockback.rotated(Vector3.UP,Vector3.FORWARD.signed_angle_to(e.direction,Vector3.UP))
			c["explicit_impact"] = true
		contacts.append(c)


func _gap(e: Dictionary, r: Region, reason: String) -> void:
	var item := {"actor":e.source,"entity":e.id,"region":r.region_id,"step":step,"from":0.0,"to":1.0,"reason":reason}
	faults.append(item)
	space.uncovered.append(item)
	_log(e,"uncovered",item)


func _advance(e: Dictionary, actors: Dictionary, contacts: Array) -> void:
	var skill: Skill = e.skill
	e.age += 1
	if e.tracking:
		if not _eligible(e.source,e.target,actors) or actors[e.target].position.distance_to(e.position) > skill.reach:
			e.tracking = false
			_log(e,"lost_target")
			if skill.end_on_loss:
				e.end = "lost"
				return
		else:
			var wanted: Vector3 = actors[e.target].position - e.position
			wanted.y = 0
			var angle := deg_to_rad(skill.turn_degrees)
			var turn := clampf(e.direction.signed_angle_to(wanted,Vector3.UP),-angle,angle)
			e.direction = e.direction.rotated(Vector3.UP,turn).normalized()
	var motion := Vector3.ZERO
	var limit := 1.0
	var wall := INF
	var ground := skill.mode == Skill.Mode.GROUND
	if not ground:
		motion = e.direction * skill.speed / 60.0
		limit = minf(1.0,(skill.reach-e.distance)/motion.length())
		for r: Region in skill.regions:
			wall = minf(wall,_wall(e.source,e.position+_offset(e,r),motion,r.radius))
	var age: int = e.age - skill.active_from
	if age >= 0 and e.age < skill.active_until and (not ground or skill.continuous_ground or age % skill.interval == 0):
		var pulse := floori(float(age)/skill.interval)
		if pulse != e.pulse:
			e.pulse = pulse
			e.ledger.clear()
		for victim: Actor in actors.values():
			if ground and ground_contact.is_valid():
				if victim.defeated or victim.id == e.source or not ground_contact.call(e.source, e.position, victim.id): continue
			elif not _eligible(e.source,victim.id,actors): continue
			for r: Region in skill.regions: _sample(e,r,victim,motion,limit,wall,contacts)
	e.position += motion * minf(limit,wall)
	e.distance += motion.length() * minf(limit,wall)
	if wall <= limit: e.end = "wall"
	elif not ground and e.distance >= skill.reach-0.00001: e.end = "range"
	elif e.age+1 >= skill.lifetime: e.end = "expired"


func collect(now: int, actors: Dictionary, contacts: Array) -> void:
	step = now
	queries = 0
	events.clear()
	for e: Dictionary in live.values(): _advance(e,actors,contacts)
	pending.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
		return a.source < b.source if a.source != b.source else a.track < b.track)
	for e: Dictionary in pending: _locate(e,actors)


func accept(c: Dictionary, result: Dictionary, primary: bool) -> void:
	var e: Dictionary = live[c.entity]
	_log(e,result.kind,{"target_actor":c.target,"main_reaction":primary,"contact":c,"outcome":result.kind})
	if not result.settles: return
	e.ledger[c.target] = true
	if e.ledger.size() >= e.skill.max_targets and e.skill.mode != Skill.Mode.GROUND: e.end = "limit"
	if result.kind == "hit" and e.skill.notify_hit and not e.notified:
		notices[e.id] = e
		e.notified = true


func finish(actors: Dictionary, commit: Callable) -> void:
	for e: Dictionary in live.values() + pending:
		var a: Actor = actors[e.source]
		if a.defeated: e.end = "death"
		elif e.skill.end_with_source and e.execution != a.execution: e.end = "source_end"
		if not e.end.is_empty():
			_log(e,e.end,{"retired":true})
			live.erase(e.id)
		elif e.birth == step:
			live[e.id] = e
			_log(e,"born")
	var ids := notices.keys()
	ids.sort()
	for id: int in ids:
		var e: Dictionary = notices[id]
		var a: Actor = actors[e.source]
		if a.defeated or a.revision != e.revision or not a.variables: continue
		a.variables.stage([e.skill.notify_hit],&"entity",e.track)
		commit.call(a)
		_log(e,"notify")
	pending.clear()
	notices.clear()

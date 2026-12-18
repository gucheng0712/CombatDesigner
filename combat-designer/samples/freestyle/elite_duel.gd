extends RefCounted
## One courtyard opponent. Reads the previous committed state and submits
## ordinary one-step intents. CombatDesigner still owns all contacts.
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Ring = preload("res://addons/combat_designer/rule_trace.gd")
const Court = preload("courtyard.gd")
const ID := &"elite"
const PLAYER := &"player"
const RANGE := 2.2
const SPEED := 2.8
const LOCK_LEAD := {&"ram": 6, &"crush": 18, &"sweep":14, &"leap":28, &"flurry":7}
const LEAP_RANGE := 7.0
const LEAP_HEIGHT := 1.94
const NAMES := {&"ram":"直撞", &"crush":"蓄势重击", &"sweep":"回身横扫", &"leap":"跃进重砸", &"flurry":"左右连拳"}

var result := &""
var previous := &"opening"
var last_move := &""
var straight_hits := 0
var _launches := 0
var _punish_landing := false
var _misses := 0
var _flank_steps := 0
var _flank := Vector3.ZERO
var walk := Vector3.ZERO
var heading := Vector3.RIGHT
var decision := {}
var cue := &""
var frame := -1
var segment: CDBehaviorTrack
var segment_from := 0
var landing := Vector3.ZERO
var _takeoff := Vector3.ZERO
var _connected := false
var _ward_parry := false
var _detour := Vector3.ZERO
var _history := Ring.new()
var opening: StringName


func _init(first_move := &"") -> void:
	opening = first_move
	_history.capacity = 128


static func strike(definition: CDBehaviorDef, tick := 0) -> CDBehaviorTrack:
	var response := definition.find_window(&"reversal")
	var first := definition.attack_for(response.follow_attack) if response else null
	if first and definition.behavior_id == &"flurry" and tick >= first.end_frame:
		var second := definition.find_window(&"reversal_2")
		return definition.attack_for(second.follow_attack) if second else null
	return first


static func leap_progress(first: int, tick: int) -> float:
	var flight := maxi(1, mini(first, LOCK_LEAD[&"leap"]))
	return clampf(float(tick + 1 - first + flight) / flight, 0., 1.)


static func leap_height(u: float) -> float:
	return 4.*LEAP_HEIGHT*u*(1.-u)


# Reproject the destination while winding up, then commit both distance and
# heading. Sweep the full capsule before takeoff, including the pier corners.
func leap_velocity(body: CharacterBody3D, toward: Vector3, tick: int, definition: CDBehaviorDef) -> Vector3:
	var first := strike(definition).start_frame
	var p := body.position
	var floor_pos := Vector3(p.x,0.,p.z)
	if tick == 0 or tick < first - int(LOCK_LEAD[&"leap"]):
		_takeoff = floor_pos
		var region := strike(definition).regions[0] as CDAttackRegion
		var gap := maxf(0.,-region.local_center(0.).z)
		var travel := heading * maxf(0.,minf(toward.length(),LEAP_RANGE) - gap)
		var hit := body.move_and_collide(travel,true)
		if hit:travel = hit.get_travel()
		landing = floor_pos + Vector3(travel.x,0.,travel.z)
	var u := leap_progress(first,tick)
	if u <= 0. or tick >= first:return Vector3(0.,body.velocity.y,0.)
	var goal := _takeoff.lerp(landing,u)
	goal.y = leap_height(u)
	return (goal-p)*60. + Vector3.UP*Space.GRAVITY/60.



static func problem(config: CDCharacterConfig) -> String:
	for action: StringName in LOCK_LEAD:
		var node := config.graph.node_for(action)
		if not node or not node.definition or node.definition.behavior_id != action or not strike(node.definition):
			return "精英招式 %s 缺少关联的攻击段与反击窗口" % action
		var first := strike(node.definition)
		if first.regions.is_empty() or first.start_frame < 1:
			return "%s 需要蓄势时间和攻击区域" % NAMES[action]
		if action == &"flurry":
			var next := strike(node.definition,first.end_frame)
			if not next or next.regions.is_empty() or next.start_frame <= first.end_frame:
				return "第二拳需在第一拳的反击窗口结束后开始"
	return ""


# Ground attacks cannot cross a pier. When a fighter clears its top, use
# the torso line. A floor ray starting inside the support misses its exit
# face and would make contact depend on which fighter attacked first.
static func obstruction(space: Space, from: Vector3, to: Vector3) -> Dictionary:
	var elevated := maxf(from.y, to.y) >= Court.PIER_HEIGHT - .01
	var up := Vector3.UP * (.8 if elevated else .32)
	var ray := PhysicsRayQueryParameters3D.create(from + up, to + up, 1)
	return space.bodies[PLAYER].get_world_3d().direct_space_state.intersect_ray(ray)


# On the next tick dodge frame zero starts. Advertise it only if the
# complete remaining active interval fits in the invulnerable track.
func dodge_ready(config: CDCharacterConfig) -> bool:
	if cue.is_empty() or frame >= segment.start_frame:return false
	var node := config.graph.node_for(&"dodge")
	if not node:return false
	for track: CDBehaviorTrack in node.definition.tracks:
		if track.kind == &"effect" and track.track_id == &"invulnerable":
			return segment.start_frame - frame - 1 >= track.start_frame and segment.end_frame - frame - 1 <= track.end_frame
	return false


func _steer(at: Vector3, goal: Vector3, obstacle: Dictionary) -> Vector3:
	if _detour != Vector3.ZERO and at.distance_to(_detour) < .12:
		_detour = Vector3.ZERO
	if _detour == Vector3.ZERO and not obstacle.is_empty():
		var body := obstacle.collider as StaticBody3D
		var center := body.position * Vector3(1, 0, 1)
		var shape := body.get_child(0) as CollisionShape3D
		var half := (shape.shape as BoxShape3D).size * .5 + Vector3(.43, 0, .43)
		# Go round the inner side if the outside edge borders the arena rim.
		var side := -signf(center.x)
		var end := 1.0 if at.z + goal.z >= 2.0 * center.z else -1.0
		if absf(at.x - center.x) > half.x - .18:
			side = signf(at.x - center.x)
			if absf(at.z - center.z) > half.z - .18:
				side = signf(goal.x - center.x)
		elif absf(at.z - center.z) > half.z - .18:
			end = signf(at.z - center.z)
		_detour = center + Vector3(side * half.x, 0, end * half.z)
	var delta := (goal if _detour == Vector3.ZERO else _detour) - at
	return delta.normalized() * minf(SPEED, delta.length() * 60.0)


func choose(report: Dictionary, space: Space, carried: bool, inputs: Array, seen := Vector3.INF) -> void:
	walk = Vector3.ZERO
	var actor: Dictionary = report.actors[ID]
	if not result.is_empty() or carried or actor.defeated or actor.freeze > 0 or actor.behavior != &"idle":
		return
	if report.has("spatial") and not report.spatial.movement[ID].grounded:
		return
	var feet: Vector3 = space.bodies[ID].position
	var opponent: Vector3 = space.bodies[PLAYER].position if seen == Vector3.INF else seen
	var at := feet * Vector3(1, 0, 1)
	var goal := opponent * Vector3(1, 0, 1)
	var distance := goal.distance_to(at)
	if feet.y > .05:
		# Return to the open deck before starting another windup.
		_detour = Vector3.ZERO
		walk = Vector3(-signf(at.x), 0, 0) * SPEED
		return
	var obstacle := obstruction(space, feet, opponent)
	var long_jump := distance >= 4.2 and distance <= LEAP_RANGE and opponent.y < .05 \
			and (not last_move.is_empty() or opening == &"leap") and last_move != &"leap" \
			and obstacle.is_empty() and not space.bodies[ID].test_move(space.bodies[ID].global_transform,goal-at)
	if (distance > RANGE and not long_jump) or not obstacle.is_empty():
		# Approach on foot even if the other fighter is airborne.
		var path := obstruction(space, at, goal)
		walk = _steer(at, goal, path)
		# Close long, open gaps after knockback. Brake outside windup range.
		if not last_move.is_empty() and path.is_empty() and _detour == Vector3.ZERO:
			walk *= 1. + .85*smoothstep(2.5,5.,distance)
		return
	_detour = Vector3.ZERO
	if _flank_steps > 0 and not long_jump:
		# Change angle toward open space after a whiff. No input prediction.
		if _flank.is_zero_approx():
			_flank = (goal-at).normalized().cross(Vector3.UP)
			if _flank.dot(at)>0.:_flank = -_flank
		_flank_steps -= 1
		var next := at + _flank*.6
		if not _flank.is_zero_approx() and maxf(absf(next.x),absf(next.z)) < 6.1 and obstruction(space,at,next).is_empty():
			walk = _flank*SPEED
			return
		_flank_steps = 0
	var choice := &"ram"
	# Once the stagger ends, the elite can still answer a ward with a flurry.
	var guarded := previous == &"block" or _ward_parry
	if last_move.is_empty() and not opening.is_empty():
		choice = opening
	elif long_jump:
		choice = &"leap"
	elif _punish_landing:
		choice = &"crush"
	elif last_move in [&"crush",&"leap"] and previous == &"miss":
		choice = &"sweep"
	elif last_move == &"sweep" or (last_move in [&"crush",&"leap"] and guarded):
		choice = &"flurry"
	elif last_move == &"ram" and (previous in [&"parry", &"block", &"miss"] or straight_hits >= 2):
		choice = &"crush"
	decision = {"world_step":report.step + 1, "distance":distance, "previous":previous,
			"last_move":last_move, "straight_hits":straight_hits, "misses":_misses,
			"launches":_launches, "punish_landing":_punish_landing, "intent":choice}
	inputs.append({"actor":ID, "intent":choice, "ttl":1})


func facing(action: StringName, tick: int, definition: CDBehaviorDef, toward: Vector3) -> Vector3:
	var track := strike(definition,tick) if LOCK_LEAD.has(action) else null
	if not track or tick == 0 or tick < track.start_frame - int(LOCK_LEAD[action]):
		if not toward.is_zero_approx():
			heading = toward.normalized()
	return heading


func observe(report: Dictionary, config: CDCharacterConfig, parried: bool, counter_end: int, record: bool) -> void:
	var enemy: Dictionary = report.actors[ID]
	var player: Dictionary = report.actors[PLAYER]
	var outcome := &""
	var ward_parry := false
	for event: Dictionary in report.events:
		if event.actor == ID and event.kind == "frame":
			cue = event.id if LOCK_LEAD.has(event.id) else &""
			frame = event.frame
			if not cue.is_empty():
				var current := strike(config.graph.node_for(cue).definition,frame)
				if frame == 0 or segment != current:
					segment = current
					segment_from = frame
					_connected = false
					decision["track"] = segment.track_id
			if frame == 0 and not cue.is_empty():
				last_move = cue
				_punish_landing = false
				decision["execution"] = event.execution
				if record:
					_log(report.step, &"decision", cue, {})
		elif event.actor == ID and event.kind == "hit" and event.source == PLAYER:
			if player.behavior == &"rise":
				_launches += 1
				_punish_landing = _launches >= 2
			elif player.behavior == &"counter":
				_launches = 0
				_punish_landing = false
		elif event.actor == PLAYER and event.kind in ["hit", "block"]:
			outcome = &"parry" if parried and event.kind == "block" else StringName(event.kind)
			ward_parry = outcome == &"parry" and event.behavior == &"ward"
			_connected = true
			if record:
				# Record the defensive choice without changing the AI's last outcome.
				var reaction := &"substitute" if outcome == &"block" and event.behavior == &"substitute" else outcome
				_log(report.step, &"exchange", reaction, {"target_actor":PLAYER,
						"defender_action":event.behavior, "defender_frame":event.frame,
						"defender_execution":event.execution, "damage":event.damage,
						"counter_end":counter_end if outcome == &"parry" else -1})
	if not cue.is_empty() and not _connected:
		if frame >= segment.end_frame - 1:
			outcome = &"miss"
		elif enemy.behavior != cue:
			outcome = &"interrupted"
		if not outcome.is_empty():
			_connected = true
			if record:
				_log(report.step, &"exchange", outcome, {})
	if not outcome.is_empty():
		previous = outcome
		_ward_parry = ward_parry
		_misses = _misses + 1 if outcome == &"miss" else 0
		_flank_steps = mini(18, 9 * _misses)
		_flank = Vector3.ZERO
		straight_hits = straight_hits + 1 if outcome == &"hit" and last_move == &"ram" else 0
	if enemy.behavior != cue:
		cue = &""
	if enemy.defeated or player.defeated:
		result = &"draw" if enemy.defeated and player.defeated else (&"win" if enemy.defeated else &"loss")
		cue = &""


func _log(step: int, phase: StringName, reason: StringName, details: Dictionary) -> void:
	var row := decision.duplicate()
	row["decision_step"] = row.world_step
	row.merge({"actor":ID, "world_step":step, "phase":phase, "reason":reason, "frame":frame,
			"source":last_move, "segment":segment.track_id, "active_from":segment.start_frame,
			"active_until":segment.end_frame}, true)
	row.merge(details)
	if phase == &"exchange":
		row["outcome"] = reason
		var detail := "第 %d 步    %s 第 %d 帧" % [step, NAMES[last_move], frame]
		if last_move == &"flurry":
			detail += "    第二拳" if segment_from > 0 else "    第一拳"
		if details.has("defender_action"):
			detail += "\n%s / %d" % [details.defender_action, details.defender_frame]
			match reason:
				&"parry":
					detail += "    完美弹反" if details.defender_action == &"ward" else "    弹反成功"
					if details.counter_end >= step:detail += "，反击至第 %d 步" % details.counter_end
				&"block":
					detail += "    战纹格挡" if details.defender_action == &"ward" else "    持续格挡，无反击机会"
				&"substitute":detail += "    替身术接住攻击，尝试绕背"
				&"hit":detail += "    受击，扣血 %d" % details.damage
		elif reason == &"interrupted":
			detail += "    出招被打断"
		row["summary"] = detail
	_history.append(row)


func append_trace(trace: Dictionary, graph_path: String) -> void:
	var extra := _history.records()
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
	for row: Dictionary in extra:
		row["revision"] = trace.revision_by_actor[ID]
		row["graph_path"] = graph_path
		if row.has("defender_action"):
			row["defender_revision"] = trace.revision_by_actor[PLAYER]
	trace.records = merged
	trace.truncated = trace.truncated or _history.truncated
	if not merged.is_empty():
		trace.first_step = merged.front().world_step
		trace.last_step = merged.back().world_step

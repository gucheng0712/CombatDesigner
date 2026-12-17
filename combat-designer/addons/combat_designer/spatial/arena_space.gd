class_name CDArenaSpace
extends RefCounted
## CharacterBody3D resolves solid movement in Jolt. Local spherical attack and
## hurt volumes are tested on immutable snapshots of those resolved paths.
const Region = preload("attack_region.gd")
const HurtRegion = preload("hurt_region.gd")
const Track = preload("../behavior_track.gd")
const Definition = preload("../behavior_def.gd")
const Actor = preload("../actor_state.gd")
const TORSO = preload("torso.tres")
const Rig = preload("pose_rig.gd")
const PoseState = preload("region_poses.gd")
const DT: float = 1.0 / 60.0
const GRAVITY: float = 19.0
const SLIDES: int = 5
const EPS: float = 0.00001
const ARC_ERROR: float = 0.002

## Keep the horizontal travel of a running jump independent of extra air time.
var limited_jump_actions: Array[StringName] = []
var can_contact: Callable
var assist_stops: Dictionary = {}
## Full interval for a skipped sweep, endpoint only for a discrete query.
var uncovered: Array[Dictionary] = []

func obstructed(source: StringName, target: StringName) -> bool:
	if not bodies.has(source) or not bodies.has(target): return true
	var body := bodies[source]
	var other := bodies[target]
	var ray := PhysicsRayQueryParameters3D.create(body.global_position+Vector3.UP*0.8,
			other.global_position+Vector3.UP*0.8,body.collision_mask,[body.get_rid(),other.get_rid()])
	return not body.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func unregister_actor(id: StringName) -> void:
	for table: Dictionary in [bodies,hurtboxes,_controls,_motion,_paths,_poses.frames,_poses.bindings]:
		table.erase(id)

var bodies: Dictionary[StringName, CharacterBody3D] = {}
var hurtboxes: Dictionary = {}
var trace_enabled: bool = true
## Dot product at the first swept contact, independent of the guard hemisphere.
var sample_bearing := false
## Optional visual anchor on the struck hurt sphere. Does not affect contact tests.
var sample_impacts := false
var max_subdivisions: int = 128
var max_candidates: int = 65536
var query_batch_size: int = 32
var debug_shapes: Array = []
var last_details: Dictionary = {}
var stats: Dictionary = {}
var faults: Array[String] = []
var _controls: Dictionary = {}
var _motion: Dictionary = {}
var _paths: Dictionary = {}
var _step: int = 0
var _floor_probe := KinematicCollision3D.new()
var _poses := PoseState.new()


func bind_pose_rig(id: StringName, rig: Rig) -> void:
	_poses.bind(id, rig)


func register_actor(id: StringName, body: CharacterBody3D) -> void:
	bodies[id] = body
	set_hurt_region(id, TORSO)
	teleport(id, body.global_position, -body.global_basis.z)


func set_hurt_region(id: StringName, region: HurtRegion) -> void:
	set_hurt_regions(id, [region])


func set_hurt_regions(id: StringName, regions: Array) -> void:
	var parts: Array = []
	for region: HurtRegion in regions:
		var part := {"part":region.part, "offset":region.offset, "radius":region.radius,
				"layer":region.layer, "mask":region.mask}
		if region.reference_mode != 0:
			part["reference"] = region
		parts.append(part)
	set_hurtboxes(id, parts)


func set_hurtboxes(id: StringName, parts: Array) -> void:
	hurtboxes[id] = parts.duplicate(true)


## Validate the target's playable actions, including its forced-reaction actions,
## after binding the rig and regions and before admitting it to a trial.
func validate_hurt_regions(id: StringName, definitions: Array) -> PackedStringArray:
	var errors := PackedStringArray()
	if not hurtboxes.has(id):
		errors.append("%s 缺少受击区配置" % id)
		return errors
	var sampler: Rig.Sampler = _poses.bindings.get(id, {}).get("sampler")
	for part: Dictionary in hurtboxes[id]:
		var region := part.get("reference") as HurtRegion
		if region == null:
			continue
		if definitions.is_empty():
			errors.append("%s/%s 缺少受击参考行为" % [id, region.part])
		for action: Definition in definitions:
			var error: String
			if region.reference_mode == HurtRegion.Mode.SOCKET and sampler != null and action != null:
				error = sampler.sample(action, region.socket_id, 0).get("error", "")
			else:
				error = region.binding_error(action)
			if not error.is_empty():
				errors.append("%s/%s/%s · %s" % [id, action.behavior_id if action else "?", region.part, error])
	return errors


func _hurt_mounts(id: StringName, hurt: Dictionary) -> Dictionary:
	var mounts := _poses.endpoints(id, hurt.get("reference"), false)
	if not mounts.has("error"):
		return mounts
	# Unvalidated hosts must not become immune if a binding is missing.
	# Retain part, radius and collision layers at the local torso until fixed.
	_fault(id, hurt.part, "%s: %s · 已临时回退至角色躯干" % [_poses.frames[id].definition.behavior_id, mounts.error])
	var fallback := Transform3D(Basis.IDENTITY, TORSO.offset - Vector3(hurt.offset))
	return {"first":fallback, "last":fallback}


func teleport(id: StringName, foot_position: Vector3, facing: Vector3 = Vector3.FORWARD) -> void:
	var body := bodies[id]
	body.global_position = foot_position
	body.global_rotation.y = atan2(-facing.x, -facing.z)
	body.force_update_transform()
	body.velocity = Vector3.ZERO
	_controls[id] = {"move":Vector3.ZERO,"facing":Vector3.ZERO}
	_motion[id] = {"grounded":_on_floor(body, 0.03),
			"execution":-1, "prior":null, "curve_direction":Vector3.ZERO,
			"exit_inertia":false, "impulse_pending":false, "discontinuity":true}
	_paths.erase(id)
	_poses.frames.erase(id)


func set_velocity(id: StringName, velocity: Vector3) -> void:
	bodies[id].velocity = velocity
	_motion[id].impulse_pending = true


func drive(id: StringName, move_world: Vector3, facing_world: Vector3) -> void:
	var horizontal := Vector3(move_world.x, 0.0, move_world.z).limit_length(1.0)
	var facing := Vector3(facing_world.x, 0.0, facing_world.z).normalized()
	_controls[id] = {"move": horizontal, "facing": facing}


func advance(step: int, actors: Dictionary) -> Dictionary:
	_step = step
	assist_stops.clear()
	uncovered.clear()
	debug_shapes.clear()
	faults.clear()
	stats = {"step":step, "broad_pairs":0, "candidates":0, "queries":0, "shapes":0,
			"actors":actors.size(), "movement_us":0, "query_us":0,
			"candidate_budget":max_candidates,"subdivision_budget":max_subdivisions,
			"batches":0,"peak_batch":0,"batch_capacity":query_batch_size}
	var start := Time.get_ticks_usec()
	var ids := actors.keys()
	ids.sort_custom(func(left: StringName, right: StringName) -> bool:
		var actor: Actor = actors[left]
		return actor.precedes(actors[right]))
	# A buffered click on a character resolves against everyone's pose at the
	# start of this step, before the first movement body gets advanced.
	var aim_positions: Dictionary[StringName, Vector3] = {}
	for id: StringName in ids:
		if not actors[id].defeated:
			aim_positions[id] = bodies[id].global_position
	var corrections := _air_assists(ids, actors, aim_positions)
	var movement: Dictionary = {}
	for id: StringName in ids:
		movement[id] = _move(id, actors[id], aim_positions, corrections.get(id, Vector3.ZERO))
		_poses.update(id, actors[id])
	stats.movement_us = Time.get_ticks_usec() - start
	start = Time.get_ticks_usec()
	var contacts: Array[Dictionary] = []
	for id: StringName in ids:
		var actor: Actor = actors[id]
		if actor.defeated or actor.frozen_this_step:
			continue
		for item: Resource in actor.behavior.tracks:
			var track := item as Track
			if track.kind != &"attack" or not actor.attack_segments.has(track.track_id):
				continue
			for authored: Resource in track.regions:
				var region := authored as Region
				if region != null:
					_query_region(id, actor, track, region, ids, contacts)
	for id: StringName in ids:
		for hurt: Dictionary in hurtboxes[id]:
			stats.shapes += 1
			var mounts := _hurt_mounts(id, hurt)
			if trace_enabled:
				var center: Vector3 = hurt.offset
				if not mounts.is_empty():
					center = Transform3D(mounts.last) * center
				debug_shapes.append({"kind":"hurt","actor":id,"region":hurt.part,
						"pos":bodies[id].global_transform * center, "radius":hurt.radius})
	stats.query_us = Time.get_ticks_usec() - start
	last_details = {"step":step,"faults":faults.duplicate(),"stats":stats.duplicate()}
	if trace_enabled:
		last_details["paths"] = _paths.duplicate(true)
		last_details["contacts"] = contacts.duplicate(true)
	# Historical area reports always include a measured vector, even for an
	# unconfigured reaction. Keep that wire format for recordings and replay.
	return {"movement":movement,"contacts":contacts,"implicit_zero_impact":true}


## Resolve against the same pre-move snapshot for all actors. No warping through
## a wall, and no reacquisition after a target dies, lands or leaves reach.
func _air_assists(ids: Array, actors: Dictionary, positions: Dictionary[StringName, Vector3]) -> Dictionary:
	var deltas := {}
	var boosts := {}
	var pulls := {}
	for id: StringName in ids:
		var actor: Actor = actors[id]
		var target := actor.motion_target
		if target.is_empty() or actor.defeated: continue
		if id == target or not positions.has(target) or _motion[target].grounded:
			assist_stops[id] = "target_grounded" if positions.has(target) else "target_invalid"
			actor.motion_target = &""
			continue
		var gap := positions[target] - positions[id]
		var flat := Vector3(gap.x, 0, gap.z)
		if flat.length() > actor.behavior.assist_range or absf(gap.y) > 3.6:
			assist_stops[id] = "assist_range"
			actor.motion_target = &""
			continue
		var def := actor.behavior
		if actor.frozen_this_step or actor.frame >= def.assist_frames: continue
		if obstructed(id, target):
			assist_stops[id] = "obstructed"
			actor.motion_target = &""
			continue
		var limit := def.assist_speed * DT
		var delta := flat.normalized() * minf(limit, maxf(0.0, flat.length() - 1.06))
		# Correct small height errors during the wind-up, never replace a jump
		# impulse or drag a grounded actor into the air.
		if def.chase_lift <= 0.0 and not _motion[id].grounded and not def.holds_height(actor.frame):
			delta.y = clampf(signf(gap.y) * maxf(absf(gap.y) - 0.34, 0.0), -limit, limit)
		if def.air_pull_speed > 0.0 and not _motion[id].grounded and not actors[target].frozen_this_step:
			# Share one separation error. The victim never receives two pulls in
			# one step, even if two attackers have confirmed the same target.
			if not pulls.has(target) and (not can_contact.is_valid() or can_contact.call(id, target)):
				var pull := def.air_pull_speed * DT
				var offset := flat.normalized() * maxf(0.0, flat.length() - 1.0)
				offset.y = signf(gap.y) * maxf(absf(gap.y) - 0.30, 0.0)
				var share := offset.limit_length(limit + pull) / (limit + pull)
				pulls[target] = -share * pull
				delta = share * limit
				if def.holds_height(actor.frame): delta.y = 0.0
		deltas[id] = delta.limit_length(limit)
		# The target can outlast the attacker's hitstop. Only mark a lift as
		# spent once both actors can actually move, within this assist window.
		if def.chase_lift > 0.0 and _motion[id].get("lift_execution", -1) != actor.execution and not actors[target].frozen_this_step:
			_motion[id].lift_execution = actor.execution
			boosts[target] = maxf(boosts.get(target, 0.0), def.chase_lift)
	for target: StringName in pulls:
		deltas[target] = Vector3(deltas.get(target, Vector3.ZERO)) + Vector3(pulls[target])
	for target: StringName in boosts:
		bodies[target].velocity.y += boosts[target]
	return deltas


## Adapt only the forward curve of the current execution. Snapshot the
## target once, and spend the correction along the authored easing curve.
## Losing the target disables the assist for the remainder of this action.
func _ground_curve(id: StringName, actor: Actor, positions: Dictionary[StringName, Vector3],
		forward: Vector3, fraction: float, state: Dictionary, path: Dictionary) -> Vector3:
	var def := actor.behavior
	var base := forward * def.motion_distance * fraction
	var target := actor.execution_aim_target
	if state.execution != actor.execution:
		state.warp_disabled = false
		state.warp_budget = def.ground_warp_extra
	if target.is_empty() or state.warp_disabled or target == id:
		return base
	if not state.grounded or not positions.has(target) or (can_contact.is_valid() and not can_contact.call(id, target)):
		state.warp_disabled = true
		return base
	var offset := positions[target] - positions[id]
	var flat := Vector3(offset.x, 0, offset.z)
	var distance := flat.length()
	var reach := def.motion_distance + def.ground_warp_extra + def.ground_warp_stop
	# Use a short falloff band instead of losing the entire extra travel
	# at the outer edge. Never acquire a distant actor after closing the gap.
	var fade := def.ground_warp_extra
	if state.execution != actor.execution:
		state.warp_weight = 1.0 - smoothstep(reach, reach + fade, distance)
	if distance >= reach + fade or absf(offset.y) > 0.75 or forward.dot(flat.normalized()) < 0.866 or obstructed(id, target):
		state.warp_disabled = true
		return base
	if fraction <= 0.0:
		return base
	# Only the remaining part of the curve can close a gap. The same
	# CharacterBody slide resolves this displacement and any solid obstacles.
	var remaining := maxf(fraction, def.motion_fraction_at(def.frame_count) - def.motion_fraction_at(actor.frame))
	var gap := maxf(0.0, distance - def.ground_warp_stop)
	var limit := minf(state.warp_budget, def.ground_warp_extra * fraction * state.warp_weight)
	var desired := flat.normalized() * gap * fraction / remaining
	var delta := (desired - base).limit_length(limit)
	var adjusted := (base + delta).limit_length(gap)
	state.warp_budget = maxf(0.0, state.warp_budget - delta.length())
	path.ground_target = target
	path.ground_adjustment = adjusted - base
	return adjusted


func _move(id: StringName, actor: Actor, aim_positions: Dictionary[StringName, Vector3], correction: Vector3) -> Dictionary:
	var body := bodies[id]
	var state: Dictionary = _motion[id]
	var ctrl: Dictionary = _controls[id]
	var origin := body.global_position
	var yaw := body.global_rotation.y
	var path := {"points":[origin], "times":[0.0], "yaw0":yaw, "yaw1":yaw,
			"expected":origin, "actual":origin}
	var landed := false
	if actor.defeated and not actor.frozen_this_step:
		# Death ends authored movement and lift, not collision or falling.
		# Keep resolving the body even after a non-looping death pose finishes.
		if not state.grounded:
			body.velocity = Vector3.DOWN * (maxf(0.0, -body.velocity.y) + GRAVITY * DT)
			var fall := body.velocity * DT
			path.expected = origin + fall
			landed = _slide(body, fall, path)
			state.grounded = landed
		if state.grounded:
			body.velocity = Vector3.ZERO
	elif not actor.frozen_this_step:
		var definition := actor.behavior
		var entering: bool = state.execution != actor.execution
		var old: Definition = state.prior
		var voluntary_entry := entering and not actor.entered_from_impact
		var carry_exit := voluntary_entry and old != null and old.exit_speed != 0.0
		var wanted: Vector3 = ctrl.facing
		if entering:
			if not actor.execution_aim_direction.is_zero_approx():
				wanted = actor.execution_aim_direction
			var aim_target := actor.execution_aim_target if actor.motion_target.is_empty() else actor.motion_target
			if aim_target != id and aim_positions.has(aim_target):
				var toward := aim_positions[aim_target] - aim_positions[id]
				toward.y = 0
				if not toward.is_zero_approx(): wanted = toward.normalized()
		if (entering or definition.turn_during_action) and not wanted.is_zero_approx():
			body.global_rotation.y = atan2(-wanted.x, -wanted.z)
		body.force_update_transform()
		path.yaw1 = body.global_rotation.y
		var forward := -body.global_basis.z.normalized()
		var exit_direction: Vector3 = state.curve_direction if carry_exit and old.motion_uses_input else forward
		if entering and definition.motion_uses_input:
			var direction := actor.execution_move_direction
			state.curve_direction = forward if direction.is_zero_approx() else direction
		var external_impulse: bool = state.impulse_pending
		if external_impulse:
			state.exit_inertia = true
			state.impulse_pending = false
			carry_exit = false
		elif entering and actor.keep_impact_velocity:
			# Explicit inheritance also preserves a grounded slide.
			state.exit_inertia = true
		elif entering or (definition.ground_speed > 0.0 and not Vector3(ctrl.move).is_zero_approx()):
			state.exit_inertia = carry_exit
		if state.grounded and not state.exit_inertia:
			var velocity: Vector3 = ctrl.move * definition.ground_speed
			body.velocity.x = velocity.x
			body.velocity.z = velocity.z
		if carry_exit:
			exit_direction = old.motion_axis(exit_direction)
			body.velocity.x = exit_direction.x * old.exit_speed
			body.velocity.z = exit_direction.z * old.exit_speed
		if voluntary_entry and definition.launch_speed > 0.0 and state.grounded and not external_impulse:
			body.velocity.y = definition.launch_speed
		if voluntary_entry and not external_impulse:
			if definition.override_horizontal_speed:
				var entry_velocity := forward.cross(Vector3.UP) * definition.entry_horizontal_velocity.x + forward * definition.entry_horizontal_velocity.y
				body.velocity.x = entry_velocity.x
				body.velocity.z = entry_velocity.z
				state.exit_inertia = true
			if definition.override_vertical_speed:
				body.velocity.y = definition.entry_vertical_speed
		if not limited_jump_actions.is_empty():
			_limit_jump_inertia(body, state, definition, voluntary_entry, external_impulse or carry_exit)
		var gravity_delta := GRAVITY * definition.gravity_scale * DT
		if not state.grounded and definition.holds_height(actor.frame) and not external_impulse:
			body.velocity.y = 0.0
		elif actor.apex_remaining > 0 and not state.grounded and body.velocity.y <= gravity_delta:
			body.velocity.y = 0.0
			actor.apex_remaining -= 1
		else:
			body.velocity.y -= gravity_delta
		var request := body.velocity * DT + correction
		if not correction.is_zero_approx():
			path["assist"] = correction
		var wrap := not entering and definition.loop and actor.frame == 0
		if definition.motion_source == 1:
			var root_delta := definition.Motion.root_delta(definition, actor.frame, wrap)
			request += body.global_basis * root_delta
		elif definition.motion_source == 2:
			request += body.global_basis * definition.extracted_motion.delta(actor.frame, definition.frame_count, wrap)
		elif definition.motion_curve != null and definition.motion_distance != 0.0:
			var a := definition.motion_fraction_at(actor.frame)
			var b := definition.motion_fraction_at(actor.frame + 1)
			var axis: Vector3 = state.curve_direction if definition.motion_uses_input else forward
			if definition.ground_warp_extra > 0.0:
				request += _ground_curve(id, actor, aim_positions, forward, b - a, state, path)
			else:
				request += definition.motion_axis(axis) * definition.motion_distance * (b - a)
		path.expected = origin + request
		var on_floor := _slide(body, request, path)
		landed = not bool(state.grounded) and on_floor
		state.grounded = on_floor
		if on_floor: actor.apex_remaining = 0
		state.prior = definition
		state.execution = actor.execution
	if state.discontinuity and trace_enabled:
		debug_shapes.append({"kind":"break","actor":id,"pos":origin,"from":origin,"to":origin})
	state.discontinuity = false
	path.points.append(body.global_position)
	path.times.append(1.0)
	path.actual = body.global_position
	_paths[id] = path
	if trace_enabled:
		debug_shapes.append({"kind":"requested","actor":id,"from":origin,"to":path.expected})
		for i in range(1,path.points.size()):
			debug_shapes.append({"kind":"movement","actor":id,"from":path.points[i-1],"to":path.points[i]})
	var movement := {"position":body.global_position, "velocity":body.velocity,
			"facing":-body.global_basis.z, "grounded":state.grounded, "landed":landed}
	if path.has("wall_normal"):
		movement.wall_normal = path.wall_normal
		movement.wall_point = path.wall_point
	if path.has("ground_target"):
		movement.ground_target = path.ground_target
		movement.ground_adjustment = path.ground_adjustment
	if actor.behavior.motion_uses_input and state.execution == actor.execution:
		movement["motion_direction"] = state.curve_direction
	return movement


## Limit only inherited jump momentum. Authored knockback, entry/exit speed,
## curve displacement and assistance remain independent. Frozen steps never tick.
func _limit_jump_inertia(body: CharacterBody3D, state: Dictionary, def: Definition, entering: bool, impulse: bool) -> void:
	if state.grounded or impulse or (entering and def.override_horizontal_speed):
		state.erase("jump_ticks")
	if impulse: return
	if entering and def.behavior_id in limited_jump_actions and body.velocity.y > 0.0:
		if (state.grounded and def.launch_speed > 0.0) or def.override_vertical_speed:
			state.jump_ticks = ceili(2.0 * body.velocity.y / (GRAVITY * DT)) - 1
	if not state.has("jump_ticks"): return
	var left := int(state.jump_ticks)
	if left <= 0:
		var brake := float(2 + left) / float(3 + left)
		body.velocity.x *= brake
		body.velocity.z *= brake
	if left <= -2: state.erase("jump_ticks")
	else: state.jump_ticks = left - 1


func _slide(body: CharacterBody3D, request: Vector3, path: Dictionary) -> bool:
	var remaining := request
	var t := 0.0
	var grounded := false
	for index in SLIDES:
		if remaining.length_squared() < EPS * EPS:
			break
		var hit := body.move_and_collide(remaining)
		if hit == null:
			path.points.append(body.global_position)
			path.times.append(1.0)
			remaining = Vector3.ZERO
			break
		var normal := hit.get_normal()
		if normal.dot(Vector3.UP) > 0.65:
			grounded = true
		elif absf(normal.y)<.55 and remaining.dot(normal)<-EPS and not path.has("wall_normal"):
			# Expose the first blocking face without changing the default slide response.
			path.wall_normal = normal
			path.wall_point = hit.get_position()
		if body.velocity.dot(normal) < 0.0:
			body.velocity = body.velocity.slide(normal)
		var fraction := clampf(hit.get_travel().dot(remaining) / remaining.length_squared(), 0.0, 1.0)
		t += (1.0-t) * fraction
		path.points.append(body.global_position)
		path.times.append(t)
		var leftover := hit.get_remainder()
		remaining = leftover.slide(normal) if leftover.dot(normal) < 0.0 else leftover
	body.force_update_transform()
	return grounded or (body.velocity.y <= EPS and _on_floor(body, 0.015))


func _on_floor(body: CharacterBody3D, distance: float) -> bool:
	if not body.test_move(body.global_transform, Vector3.DOWN * distance, _floor_probe, 0.001, false, 4):
		return false
	for i: int in _floor_probe.get_collision_count():
		if _floor_probe.get_normal(i).dot(Vector3.UP) > 0.65:
			return true
	return false


func _foot(path: Dictionary, time: float) -> Vector3:
	var times: Array = path.times
	var points: Array = path.points
	for i in range(1,times.size()):
		if time <= float(times[i]):
			var span: float = times[i] - times[i-1]
			if span <= EPS:
				return points[i]
			return Vector3(points[i-1]).lerp(points[i], (time-float(times[i-1]))/span)
	return points.back()


func _point(path: Dictionary, local0: Vector3, local1: Vector3, time: float, spin: Vector2 = Vector2.ZERO, mounts: Dictionary = {}) -> Vector3:
	if not mounts.is_empty():
		var first: Transform3D = mounts.first
		var last: Transform3D = mounts.last
		var pose := first.interpolate_with(last, time)
		var local := local0.lerp(local1, time).rotated(Vector3.UP, lerpf(spin.x, spin.y, time))
		return _foot(path, time) + (pose * local).rotated(Vector3.UP, lerp_angle(path.yaw0, path.yaw1, time))
	var yaw := lerp_angle(path.yaw0,path.yaw1,time) + lerpf(spin.x,spin.y,time)
	return _foot(path,time) + local0.lerp(local1,time).rotated(Vector3.UP,yaw)


func _bounds(path: Dictionary, reach: float) -> AABB:
	var box := AABB(path.points[0], Vector3.ZERO)
	for p: Vector3 in path.points:
		box = box.expand(p)
	return box.grow(reach)


func _query_region(source: StringName, actor: Actor, track: Track, region: Region, ids: Array, contacts: Array[Dictionary]) -> void:
	var path: Dictionary = _paths[source]
	var duration := float(track.end_frame - track.start_frame)
	var start := (actor.frame - track.start_frame) / duration
	var end := (actor.frame + 1 - track.start_frame) / duration
	var local0 := region.local_offset(start)
	var local1 := region.local_offset(end)
	var spin := Vector2(region.yaw_at(start), region.yaw_at(end))
	var mounts := _poses.endpoints(source, region, actor.frame == track.start_frame)
	if mounts.has("error"):
		_fault(source,region.region_id,"%s: %s" % [actor.behavior.behavior_id, mounts.error])
		return
	var endpoint := _point(path,local0,local1,1.0,spin,mounts)
	stats.shapes += 1
	if trace_enabled:
		debug_shapes.append({"kind":"attack", "actor":source, "region":region.region_id, "pos":endpoint,"radius":region.radius})
		if region.sweep:
			_draw_sweep(source,region,path,local0,local1,spin,mounts)
		if actor.frame == track.start_frame:
			var start_point := _point(path,local0,local1,0.0,spin,mounts)
			debug_shapes.append({"kind":"break","actor":source,"region":region.region_id,"pos":start_point,
					"from":start_point,"to":start_point})
	var broad := _bounds(path,_reach(mounts,maxf(local0.length(),local1.length())) + region.radius)
	for target: StringName in ids:
		if target == source or (can_contact.is_valid() and not can_contact.call(source,target)):
			continue
		var parts: Array = hurtboxes[target]
		var capacity := maxi(1,query_batch_size)
		for first: int in range(0,parts.size(),capacity):
			var past_last := mini(first+capacity,parts.size())
			stats.batches += 1
			stats.peak_batch = maxi(stats.peak_batch,past_last-first)
			for index: int in range(first,past_last):
				var hurt: Dictionary = parts[index]
				if (region.mask & int(hurt.get("layer",8))) == 0 or (int(hurt.get("mask",4)) & region.layer) == 0:
					continue
				stats.broad_pairs += 1
				var target_path: Dictionary = _paths[target]
				var offset: Vector3 = hurt.offset
				var defender := _hurt_mounts(target, hurt)
				if not broad.grow(EPS).intersects(_bounds(target_path,_reach(defender,offset.length())+float(hurt.radius))):
					continue
				stats.candidates += 1
				if stats.candidates > max_candidates:
					uncovered.append({"actor":source,"region":region.region_id,"step":_step,"from":0.0 if region.sweep else 1.0,"to":1.0,"reason":"candidate budget"})
					_fault(source,region.region_id,"candidate budget" if mounts.is_empty() and defender.is_empty() else "candidate budget [0,1]")
					return
				var time := _first_contact(path,target_path,region,local0,local1,hurt,source,spin,mounts,defender)
				if time < 0.0:
					continue
				var direction: Vector3 = _foot(path,time) - _foot(target_path,time)
				direction.y = 0
				var defender_forward := Vector3.FORWARD.rotated(Vector3.UP,lerp_angle(target_path.yaw0,target_path.yaw1,time))
				var contact := {"source":source,"target":target,"execution":actor.execution,"segment":track.track_id,
						"region":region.region_id,"part":hurt.part,"step":_step,"attack_instance":"%s/%d" % [source,actor.execution],
						"time":time,"damage":region.damage,"block_cost":region.block_cost,"interrupt":region.interrupt,
						"priority":region.priority,"attacker_freeze":region.attacker_freeze,"target_freeze":region.target_freeze,
						"guard_front": defender_forward.dot(direction.normalized()) >= 0.0}
				if sample_bearing:
					contact["bearing"] = defender_forward.dot(direction.normalized())
				if sample_impacts:
					var center := _point(target_path,offset,offset,time,Vector2.ZERO,defender)
					var normal := _point(path,local0,local1,time,spin,mounts) - center
					if normal.is_zero_approx(): normal = direction if not direction.is_zero_approx() else defender_forward
					contact["surface_point"] = center + normal.normalized() * float(hurt.radius)
				if region.reaction_type != 0:
					contact["reaction_type"] = region.reaction_type
				if region.impact_mode != Region.ImpactMode.KEEP:
					contact["impact_velocity"] = region.knockback.rotated(Vector3.UP,lerp_angle(path.yaw0,path.yaw1,time))
					if region.impact_mode == Region.ImpactMode.SET:
						contact["explicit_impact"] = true
				contacts.append(contact)


func _fault(actor: StringName, region: StringName, message: String) -> void:
	var detail := "step=%d actor=%s region=%s %s" % [_step,actor,region,message]
	if not faults.has(detail):
		faults.append(detail)


func _first_contact(a: Dictionary,b: Dictionary,region: Region,local0: Vector3,local1: Vector3,hurt: Dictionary,source: StringName,spin: Vector2,mounts: Dictionary,defender: Dictionary) -> float:
	var offset: Vector3 = hurt.offset
	var radii: float = region.radius + hurt.radius
	if not region.sweep:
		stats.queries += 1
		return 1.0 if _point(a,local0,local1,1.0,spin,mounts).distance_squared_to(_point(b,offset,offset,1.0,Vector2.ZERO,defender)) <= radii*radii else -1.0
	var curvature := _curvature(a,local0,local1,spin,mounts)
	curvature += _curvature(b,offset,offset,Vector2.ZERO,defender)
	var knots := _knots(a.times,b.times,curvature)
	if knots.is_empty():
		uncovered.append({"actor":source,"region":region.region_id,"step":_step,"from":0.0,"to":1.0,"reason":"subdivision budget"})
		_fault(source,region.region_id,"subdivision budget" if mounts.is_empty() and defender.is_empty() else "subdivision budget [0,1]")
		return -1.0
	for i in range(1,knots.size()):
		var t0 := knots[i-1]
		var t1 := knots[i]
		var a0 := _point(a,local0,local1,t0,spin,mounts)
		var a1 := _point(a,local0,local1,t1,spin,mounts)
		var h0 := _point(b,offset,offset,t0,Vector2.ZERO,defender)
		var h1 := _point(b,offset,offset,t1,Vector2.ZERO,defender)
		stats.queries += 1
		var tolerance := curvature * (t1-t0)*(t1-t0) / 8.0
		var fraction := _segment_sphere(a0-h0,(a1-h1)-(a0-h0),radii+tolerance)
		if fraction >= 0.0:
			return lerpf(t0,t1,fraction)
	return -1.0


# The second derivative of a rotating, linearly extending offset is bounded by
# radius*yaw^2 + 2*travel*abs(yaw). A chord deviates by at most M*h^2/8.
func _reach(mounts: Dictionary, local_reach: float) -> float:
	if mounts.is_empty():
		return local_reach
	var first: Transform3D = mounts.first
	var last: Transform3D = mounts.last
	return maxf(first.origin.length(),last.origin.length()) + local_reach * maxf(_max_scale(first),_max_scale(last))


func _max_scale(pose: Transform3D) -> float:
	var scale := pose.basis.get_scale().abs()
	return scale[scale.max_axis_index()]


func _curvature(path: Dictionary, local0: Vector3, local1: Vector3, spin: Vector2, mounts: Dictionary = {}) -> float:
	if not mounts.is_empty():
		# Bound the second derivative of the nested rotations (actor, socket,
		# region) and the linearly changing offset and socket scale.
		var first: Transform3D = mounts.first
		var last: Transform3D = mounts.last
		var yaw_speed := absf(angle_difference(path.yaw0,path.yaw1))
		var angle := first.basis.get_rotation_quaternion().angle_to(last.basis.get_rotation_quaternion())
		var angular_speed := yaw_speed + angle + absf(spin.y-spin.x)
		var reach := maxf(local0.length(), local1.length())
		var scale := maxf(_max_scale(first),_max_scale(last))
		var scale_rate := first.basis.get_scale().distance_to(last.basis.get_scale())
		var travel := local0.distance_to(local1)
		return (maxf(first.origin.length(), last.origin.length()) * yaw_speed * yaw_speed
				+ 2.0 * first.origin.distance_to(last.origin) * yaw_speed
				+ reach * scale * angular_speed * angular_speed + 2.0 * (travel * scale + reach * scale_rate) * angular_speed
				+ 2.0 * travel * scale_rate)
	var yaw := angle_difference(path.yaw0,path.yaw1) + spin.y-spin.x
	return maxf(local0.length(),local1.length())*yaw*yaw + 2.0*local0.distance_to(local1)*absf(yaw)


func _knots(owner_times: Array, target_times: Array, curvature: float) -> Array[float]:
	var subdivisions := maxi(1,ceili(sqrt(curvature/(8.0*ARC_ERROR))))
	if subdivisions > max_subdivisions:
		return []
	var result: Array[float] = [0.0,1.0]
	for times: Array in [owner_times,target_times]:
		for t: float in times:
			if not result.has(t):
				result.append(t)
	for i: int in range(1,subdivisions):
		var t := float(i)/subdivisions
		if not result.has(t):
			result.append(t)
	if result.size()-1 > max_subdivisions:
		return []
	result.sort()
	return result


func _draw_sweep(source: StringName, region: Region, path: Dictionary, local0: Vector3, local1: Vector3, spin: Vector2,mounts: Dictionary) -> void:
	var knots := _knots(path.times,[],_curvature(path,local0,local1,spin,mounts))
	for i: int in range(1,knots.size()):
		debug_shapes.append({"kind":"sweep","actor":source,"region":region.region_id,
				"from":_point(path,local0,local1,knots[i-1],spin,mounts),
				"to":_point(path,local0,local1,knots[i],spin,mounts)})


static func _segment_sphere(start: Vector3, displacement: Vector3, radius: float) -> float:
	var c := start.length_squared() - radius*radius
	if c <= 0.0:
		return 0.0
	var lensq := displacement.length_squared()
	if lensq <= 0.0000000001:
		return -1.0
	var dot := start.dot(displacement)
	var discriminant := dot*dot-lensq*c
	if dot >= 0 or discriminant < 0:
		return -1.0
	var t := (-dot - sqrt(discriminant)) / lensq
	return t if t <= 1.0 else -1.0

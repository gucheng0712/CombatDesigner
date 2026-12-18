extends RefCounted
## One fire chaser produces a single outward wave. A real wall contact can
## send it back through the same bodies, but never starts a new attack.
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const SPEED := 17.0
const ELITE_SPEED := 16.0
const DRAG := 20.0
const BODY_SPACING := .94
const MIN_TRANSFER := 2.0
const COMBO_GAP := 1.4
const RETURN_STEPS := 28
const RETURN_HEIGHT := 1.27
const FLIGHT_TIME := RETURN_STEPS * Space.DT
const RETURN_GRAVITY := 8.0 * RETURN_HEIGHT / (FLIGHT_TIME * FLIGHT_TIME)
# The arena applies gravity before moving. Compensate by half a tick so
# the peak and the landing coincide with the sampled parabola.
const RETURN_LIFT := .5 * RETURN_GRAVITY * (FLIGHT_TIME + Space.DT)
var velocity: Dictionary[StringName, Vector3] = {}
var impacts: Array[Dictionary] = []
var _outward := {}
var _returned: Dictionary[StringName, int] = {}
var _aloft := {}
var _origin := Vector3.ZERO
var _axis := Vector3.ZERO
var _from: Dictionary[StringName, Vector3] = {}
var _limit := INF
var _can_transfer: Callable

func _clear() -> void:
	velocity.clear()
	_outward.clear()
	_returned.clear()
	_aloft.clear()
	_can_transfer=Callable()

func stop(id: StringName) -> void:
	if not velocity.erase(id):return
	_returned.erase(id)
	_aloft.erase(id)
	# An intercepted body cannot be swept up again by the same wave.
	_outward[id]=false
	if velocity.is_empty():_clear()

func launch(id: StringName, direction: Vector3, origin: Vector3, limit: float, elite: bool, can_transfer: Callable) -> int:
	_clear()
	_can_transfer=can_transfer
	_limit=limit
	_origin=_flat(origin)
	_axis=_flat(direction).normalized()
	_outward[id]=true
	var speed:=ELITE_SPEED if elite else SPEED
	velocity[id]=_axis*speed
	return ceili(speed/(DRAG*Space.DT))

func in_rebound(id: StringName) -> bool:
	return velocity.has(id) and _returned.has(id)

func motion_velocity(id: StringName, vertical: float, gravity_scale: float) -> Vector3:
	if _returned.has(id) and not _aloft.has(id):
		# The shared arena will still integrate its normal gravity this step.
		vertical-=(RETURN_GRAVITY-Space.GRAVITY*gravity_scale)*Space.DT
	# The waist-high scenery is lower than an airborne victim. Keep the
	# playable arena edge solid even above it and resolve that impact below.
	var from:=_from[id]
	var v:=velocity[id]
	v.x=clampf(v.x,minf(0.,-_limit-from.x)/Space.DT,maxf(0.,_limit-from.x)/Space.DT)
	v.z=clampf(v.z,minf(0.,-_limit-from.z)/Space.DT,maxf(0.,_limit-from.z)/Space.DT)
	return v+Vector3.UP*vertical

func _rebound(id: StringName, reflected: Vector3, motion: Dictionary, actors: Dictionary, space: Space) -> Vector3:
	# The origin is fixed at impact. A sidestep never steers a flying golem.
	var pos := _flat(motion[id].position)
	var toward := pos.direction_to(_origin)
	var alignment := reflected.normalized().dot(toward)
	var direction := reflected.normalized().lerp(toward,.92*smoothstep(.2,.65,alignment)).normalized()
	var depth := (pos-_origin).dot(_axis)
	var gap := COMBO_GAP
	var lift:=RETURN_LIFT
	if not motion[id].grounded:
		# Already aloft, keep the lighter aerial pop instead of adding the
		# entire ground rebound arc to the current height.
		_aloft[id]=true
		lift=4.6
		gap=clampf(pos.distance_to(_origin)-.9,.75,COMBO_GAP)
	# Reserve room for nearer members of the same line, never for bystanders.
	for other: StringName in _outward:
		if other==id or not _outward[other] or actors[other].defeated:continue
		var separation := pos-_flat(motion[other].position)
		var ahead := separation.dot(_axis)
		if ahead>0 and ahead<depth and separation.slide(_axis).length()<BODY_SPACING:
			gap+=BODY_SPACING
	var travel := maxf(0.,pos.distance_to(_origin)-gap)
	# Keep moving horizontally through the descent. Grazing contacts deflect
	# along the face without acquiring extra speed from a distant origin.
	var speed := travel/FLIGHT_TIME
	if alignment<.2:speed=minf(speed,reflected.length()*.69)
	var v:=direction*speed
	space.set_velocity(id,v+Vector3.UP*lift)
	return v

func begin_step(space: Space, targets: Array[StringName]) -> void:
	impacts.clear()
	_from.clear()
	if velocity.is_empty():return
	for id in targets:_from[id]=space.bodies[id].position

func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x,0,v.z)

func _touching(source: StringName, other: StringName, motion: Dictionary, v: Vector3) -> bool:
	# Sweep both centres over the actual motion, not a projected range.
	var offset := _from[other]-_from[source]
	var finish: Vector3 = motion[other].position-motion[source].position
	var delta := _flat(finish-offset)
	if offset.dot(v)<=0.0 or delta.dot(v)>=0.0:return false
	var t := clampf(-offset.dot(delta)/maxf(.000001,delta.length_squared()),0.,1.)
	var gap := offset.lerp(finish,t)
	return absf(gap.y)<1.04 and _flat(gap).length_squared()<=BODY_SPACING*BODY_SPACING

func resolve(space: Space, targets: Array[StringName], actors: Dictionary, motion: Dictionary) -> void:
	if velocity.is_empty():return
	var transfers: Dictionary[StringName, Vector3] = {}
	var reflected: Dictionary[StringName, int] = {}
	for id in targets:
		if not velocity.has(id):continue
		if actors[id].defeated:
			velocity.erase(id)
			continue
		if actors[id].frozen_this_step:continue
		var v := velocity[id]
		var step: Dictionary = motion[id]
		var normal := _flat(step.get("wall_normal",Vector3.ZERO))
		if absf(step.position.x)>=_limit-.001 and step.position.x*v.x>0.:normal.x=-signf(step.position.x)
		if absf(step.position.z)>=_limit-.001 and step.position.z*v.z>0.:normal.z=-signf(step.position.z)
		if not normal.is_zero_approx():
			normal=normal.normalized()
			if not _returned.has(id) and v.dot(normal)<-.5:
				v=_rebound(id,v.bounce(normal),motion,actors,space)
				reflected[id]=RETURN_STEPS
				impacts.append({"kind":&"wall","target":id,"point":step.get("wall_point",step.position+Vector3.UP*.78),"direction":normal})
			else:
				v=v.slide(normal)
		elif v.length()>=MIN_TRANSFER:
			for other in targets:
				if id==other or actors[other].defeated or transfers.has(other):continue
				var returning := _returned.has(id)
				if _returned.has(other) or (_outward.has(other) and (not _outward[other] or not returning)):continue
				if motion[other].has("wall_normal"):continue
				if not _touching(id,other,motion,v):continue
				if not _can_transfer.call(other):continue
				# An already moving line yields when its front member rebounds.
				if returning:
					var back := _rebound(other,v,motion,actors,space)
					reflected[other]=RETURN_STEPS
					transfers[other]=back
				else:
					transfers[other]=v*.96
					v*=.88
				var point: Vector3 = step.position.lerp(motion[other].position,.5)+Vector3.UP*.78
				impacts.append({"kind":&"body","target":other,"point":point,"direction":v.normalized()})
		if _returned.has(id):
			_returned[id]-=1
			if step.landed or _returned[id]<=0:
				velocity.erase(id)
				space.set_velocity(id,Vector3.ZERO if step.landed else Vector3.UP*step.velocity.y)
				continue
		elif not reflected.has(id):
			v=v.move_toward(Vector3.ZERO,DRAG*Space.DT)
			if v.length()<.6:
				velocity.erase(id)
				continue
		velocity[id]=v
	# New participants first travel on the next tick, independent of iteration order.
	for id in transfers:_outward[id]=true
	_returned.merge(reflected)
	velocity.merge(transfers,true)
	if velocity.is_empty():_clear()

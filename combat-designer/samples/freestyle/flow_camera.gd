@tool
extends RefCounted
## The host composes the shot first. Only the display camera gets an impulse.
## The base camera remains in the same viewport for projection and input.
const Impulse := preload("res://addons/combat_designer/camera_impulse.gd")
const Dir := Impulse.Direction
const Match := preload("flow_match.gd")
const Ring := preload("res://addons/combat_designer/rule_trace.gd")
const HERO := Match.HERO
const ELITE := Match.Duel.ID

# Direction in the source's basis, displacement in percent of screen height,
# return time in 60 Hz ticks. Push-in is opt-in, even for a heavy strike.
const PRESETS := {
	&"cut1": [Dir.LEFT, 0.35, 5], &"cut2": [Dir.RISE, 0.40, 5],
	&"cut3": [Dir.RIGHT, 0.75, 8], &"break_cut": [Dir.DOWN, 0.75, 8],
	&"rise": [Dir.UP, 0.55, 7], &"plunge": [Dir.DOWN, 0.85, 9],
	&"counter": [Dir.FORWARD, 0.95, 9], &"burst": [Dir.FORWARD, 0.60, 6],
	&"final": [Dir.FORWARD, 1.20, 12], &"dash": [Dir.FORWARD, 0.35, 5],
	&"air1": [Dir.LEFT, 0.25, 4], &"air2": [Dir.RIGHT, 0.25, 4],
	&"air3": [Dir.RIGHT, 0.45, 6], &"pull": [Dir.BACK, 0.25, 4],
	&"storm": [Dir.RIGHT, 0.25, 4], &"storm_30": [Dir.LEFT, 0.25, 4],
	&"ram": [Dir.FORWARD, 0.50, 6], &"sweep": [Dir.SWEEP, 0.60, 7],
	&"punch": [Dir.FORWARD, 0.52, 6], &"bell_drop": [Dir.DOWN, 0.82, 9],
	&"bell_echo": [Dir.DOWN, 1.02, 10],
	&"flurry_left": [Dir.LEFT, 0.35, 5], &"flurry_right": [Dir.RIGHT, 0.60, 7],
	&"crush": [Dir.DOWN, 0.80, 9], &"leap": [Dir.DOWN, 1.00, 10],
	&"block": [Dir.FORWARD, 0.20, 4], &"parry": [Dir.BACK, 0.75, 6],
}

enum Priority { PARRY, RECEIVED, BLOCK, DEALT, ENVIRONMENT }

# Polearm travel in the attacker's basis. Straight thrusts and bolts use the
# default forward axis. Keep these independent of the editable camera tracks.
const MAGE_AXES := {
	&"vault":Vector3(.17,1,-.46), &"sky_chase":Vector3(0,.51,-1),
	&"sky_arc":Vector3(-1,.07,-.2), &"sky_spin":Vector3(1,.86,-.32),
	&"sky_sting":Vector3.FORWARD, &"meteor":Vector3(0,-1,-.17),
	&"bolt_earth": Vector3.DOWN, &"bolt_wind": Vector3(0, 1, -.25),
	&"pursue": Vector3(0, -1, -.38),
	&"arc": Vector3(-1, .12, -.36), &"tide": Vector3(-1, -.15, -.34),
	&"gale": Vector3(-1, .21, -.25), &"reel": Vector3(1, .13, -.32),
	&"flow": Vector3(1, -.15, -.34), &"whorl": Vector3(1, .57, -.4),
	&"riposte": Vector3(-.43, 1, -.77), &"ascend": Vector3(0, 1, -.22),
	&"flare": Vector3(0, .19, -1), &"weight": Vector3(-.3, -1, -.33),
	&"stone": Vector3.DOWN, &"breaker": Vector3(0, -1, -.42),
	&"finish": Vector3(0, -1, -.21),
}

var base: Camera3D
var _display: Camera3D
var final_zoom := false
var level := 2:
	set(value):
		level = clampi(value, 0, 2)
		if level == 0:
			_active = null
			_restore()
var _seen := {}
var _history := Ring.new()
var _active: Pulse
var _clock := -1


class Pulse:
	var direction := Vector2.RIGHT
	var strength := 0.0
	var steps := 0
	var zoom := 0.0
	var started := 0
	var priority := Priority.ENVIRONMENT
	var key := ""
	var record := {}

	func stronger_than(other: Pulse) -> bool:
		if priority != other.priority:return priority < other.priority
		if strength != other.strength:return strength > other.strength
		return key < other.key


static func profile(action: StringName, segment: StringName, outcome := &"hit", custom: Impulse = null) -> Impulse:
	if custom and (not custom.enabled or outcome == &"hit"):
		return custom
	var name := action
	if outcome in [&"block", &"parry"]:
		name = outcome
	elif action in [&"flurry", &"storm"] and PRESETS.has(segment):
		name = segment
	var values: Array = PRESETS.get(name, [Dir.FORWARD, 0.25, 4])
	var preset := Impulse.new()
	preset.direction = values[0]
	preset.strength = values[1]
	preset.steps = values[2]
	return preset


func mount(display: Camera3D) -> void:
	_display = display
	base = Camera3D.new()
	base.projection = display.projection
	base.keep_aspect = display.keep_aspect
	base.size = display.size
	display.get_parent().add_child(base)
	display.make_current()


func cycle() -> String:
	level = (level + 2) % 3
	return ["关闭", "低", "标准"][level]


func _restore() -> void:
	if is_instance_valid(_display):
		_display.global_transform = base.global_transform
		_display.size = base.size


func reset() -> void:
	_seen.clear()
	_history.clear()
	_active = null
	_clock = -1
	_restore()


# A hit's behavior belongs to the victim. Recover the source frame before
# any interruption at the end of this step changes its current graph node.
static func _strike(game: Match, event: Dictionary) -> Dictionary:
	# The caster may have moved or been interrupted since the bell was cast.
	if event.has("entity") and event.id in [&"bell_drop",&"bell_echo"] and game.encounter:
		var config: CDCharacterConfig = game.encounter.configs[event.source]
		for track: CDBehaviorTrack in config.graph.node_for(&"bell").definition.tracks:
			if not track.skill or track.skill.segment != event.id:continue
			for region: CDAttackRegion in track.skill.regions:
				if region.region_id == event.region:
					return {"action":event.id,"custom":region.camera_impulse,"tangent":Vector3.ZERO}
	if game.mage and event.source==HERO and event.id in Match.Mage.BOLTS and game.mage.air.impact==game._step:
		var bolt:=game.config.graph.node_for(event.id).definition.attack_for(event.id)
		return {"action":event.id,"custom":bolt.regions[0].camera_impulse,"tangent":Vector3.ZERO}
	for frame: Dictionary in game.report.events:
		if frame.kind != "frame" or frame.actor != event.source or frame.execution != event.source_execution:
			continue
		var definition := game.world.definition_for_node(frame.actor, frame.get("node", frame.id))
		var attack := definition.attack_for(event.id) if definition else null
		if not attack:break
		for region: CDAttackRegion in attack.regions:
			if region.region_id != event.get("region", &""):continue
			var progress := (int(frame.frame) - attack.start_frame + float(event.get("time", 1.0))) / (attack.end_frame - attack.start_frame)
			var offset := region.local_center(progress)
			var tangent := Vector3.UP.cross(offset) * signf(region.yaw_travel_degrees)
			return {"action":frame.id, "custom":region.camera_impulse, "tangent":tangent}
	return {}


static func _outcome(game: Match, event: Dictionary) -> StringName:
	if event.kind != "block":return &"hit"
	return &"parry" if game.is_parry(event.source) else &"block"


# Shared by hit poses and camera. A designer's visual camera override must
# never change the direction of the target's reaction.
static func contact_direction(game: Match, event: Dictionary) -> Vector3:
	var strike := _strike(game, event)
	var action: StringName = strike.get("action", &"")
	var axes := game.space.bodies[event.source].basis
	if game.mage and event.source == HERO and event.kind == "hit":
		if MAGE_AXES.has(action):
			var axis: Vector3 = MAGE_AXES[action]
			return (axes * axis).normalized()
		if action == &"weave" and game.mage.form.mask == 12 and game.space.bodies[event.actor].velocity.y > 0.:
			return Vector3.UP
	var preset := profile(action, event.id, _outcome(game, event))
	return Impulse.axis(preset.direction, axes, strike.get("tangent", Vector3.ZERO))


func _contact(game: Match, event: Dictionary, candidates: Array[Pulse]) -> void:
	var record := {"key":[_clock, event.source, event.source_execution, event.id, event.actor],
		"camera_fired":false, "camera_reason":"同一步已选其他冲击"}
	if _history.capacity > 0:_history.append(record)
	# Remember one execution and its first contact step per fighter/segment.
	# Simultaneous victims all enter the same arbitration.
	var segments: Dictionary = _seen.get_or_add(event.source, {})
	var first: Vector2i = segments.get(event.id, Vector2i(-1, -1))
	if first.x == event.source_execution and first.y != _clock:
		record.camera_reason = "同段已结算"
		return
	segments[event.id] = Vector2i(event.source_execution, _clock)
	var strike := _strike(game, event)
	if strike.is_empty():
		record.camera_reason = "没有本体攻击段"
		return
	var outcome := _outcome(game, event)
	var config := profile(strike.action, event.id, outcome, strike.custom)
	if level == 0 or not config.enabled:
		record.camera_reason = "镜头冲击已关闭" if level == 0 else "此区域关闭镜头反馈"
		return
	var pulse := Pulse.new()
	pulse.key = "%s/%s/%s/%s" % [event.source, event.id, event.actor, event.get("region", "")]
	pulse.record = record
	pulse.priority = Priority.RECEIVED if event.actor == HERO else Priority.DEALT
	if outcome == &"parry":pulse.priority = Priority.PARRY
	if outcome == &"block":pulse.priority = Priority.BLOCK
	var axis := Impulse.axis(config.direction, game.space.bodies[event.source].basis, strike.tangent)
	pulse.direction = Impulse.project_axis(axis, base.global_basis, game.pos(event.actor) - game.pos(event.source))
	pulse.strength = clampf(config.strength, 0., 1.4)
	pulse.steps = clampi(config.steps, 3, 18)
	pulse.zoom = clampf(config.zoom, 0., 2.)
	if final_zoom and strike.action == &"final" and outcome == &"hit":pulse.zoom = 1.8
	if pulse.strength == 0. and (level == 1 or pulse.zoom == 0.):
		record.camera_reason = "冲击强度为零"
		return
	candidates.append(pulse)


func _collect(game: Match) -> void:
	if _history.capacity != game.world.trace_capacity:_history.capacity = game.world.trace_capacity
	var candidates: Array[Pulse] = []
	var landing := &""
	var landed_on_actor := false
	for event: Dictionary in game.report.events:
		if event.kind in ["hit", "block"]:
			_contact(game, event, candidates)
			if event.source == ELITE:landed_on_actor = true
		elif event.kind == "frame" and event.actor == ELITE and event.id in [&"crush", &"leap"]:
			if event.frame == game.duel.segment.start_frame:landing = event.id
	if level == 0:return
	# Ground and wall are independent physical cues, never proof of a hit.
	for bump in game.push.impacts:
		if bump.kind != &"wall":continue
		var wall := Pulse.new()
		wall.direction = Impulse.project_axis(-bump.direction, base.global_basis)
		wall.strength = 0.45
		wall.steps = 5
		wall.key = str(bump.target)
		candidates.append(wall)
	if not landing.is_empty() and not landed_on_actor:
		var land := Pulse.new()
		land.direction = Vector2.DOWN
		land.strength = 0.20 if landing == &"leap" else 0.12
		land.steps = 4
		land.key = str(landing)
		candidates.append(land)
	if candidates.is_empty():return
	var winner := candidates.front() as Pulse
	for pulse in candidates:
		if pulse.stronger_than(winner):winner = pulse
	if _active:
		var tail := absf(Impulse.sample(_clock - _active.started, _active.steps).x) * _active.strength
		if winner.strength < tail and not (_active.priority == Priority.ENVIRONMENT and winner.priority < Priority.ENVIRONMENT):
			winner.record.camera_reason = "保留更强余震"
			return
	winner.started = _clock
	winner.record.camera_fired = true
	winner.record.camera_reason = "已触发"
	_active = winner


func append_trace(report: Dictionary) -> void:
	var index := {}
	for entry: Dictionary in _history.records():
		index[entry.key] = entry
	for row: Dictionary in report.records:
		if row.phase not in ["contact", "exchange"] or not row.has("target_actor"):continue
		if row.reason not in ["hit", "block", "parry", "substitute"]:continue
		var key := [row.world_step, row.actor, row.execution, row.segment, row.target_actor]
		if index.has(key):
			row.camera_fired = index[key].camera_fired
			row.camera_reason = index[key].camera_reason


# Screen coordinates relative to the unshaken centre, in viewport heights.
# Give up push-in first, then trim translation without changing its axis.
func _bounds(game: Match, viewport: Vector2) -> Rect2:
	var rect := Rect2(Vector2.ZERO, Vector2.ZERO)
	var target := ELITE if game.duel else game.target
	var subjects := [HERO, target]
	if game.encounter:
		for other: StringName in game.targets:
			if other != target and game._live(other):subjects.append(other)
	for id: StringName in subjects:
		if id.is_empty():continue
		for y: float in [0., 2.1]:
			var pixel := base.unproject_position(game.pos(id) + Vector3.UP * y)
			rect = rect.expand((pixel - viewport * .5) / viewport.y)
	if game.duel and game.duel.cue == &"leap":
		var region := game.duel.segment.regions[0] as CDAttackRegion
		var point: Vector3 = game.duel.landing + game.space.bodies[ELITE].basis * region.local_center(0.)
		var pixel := base.unproject_position(Match.flat(point))
		rect = rect.expand((pixel - viewport * .5) / viewport.y)
	return rect.grow(.035)


func _present(game: Match) -> void:
	var weights := Impulse.sample(_clock - _active.started, _active.steps)
	var shift := _active.direction * _active.strength * .01 * weights.x * (.4 if level == 1 else 1.)
	var zoom := _active.zoom * .01 * weights.y if level == 2 else 0.
	var viewport := base.get_viewport().get_visible_rect().size
	if viewport.y <= 0.:return
	var half := viewport / (2. * viewport.y)
	var bounds := _bounds(game, viewport)
	var proposed := Rect2(bounds.position / (1. - zoom) + shift, bounds.size / (1. - zoom))
	if not Rect2(-half, 2.*half).encloses(proposed):zoom = 0.
	var scale := 1.
	if zoom == 0.:
		for i in 2:
			if shift[i] > 0.:scale = minf(scale, (half[i] - bounds.end[i]) / shift[i])
			if shift[i] < 0.:scale = minf(scale, (-half[i] - bounds.position[i]) / shift[i])
	_display.size = base.size * (1. - zoom)
	var offset := base.global_basis.x * shift.x - base.global_basis.y * shift.y
	_display.global_position = base.global_position - offset * _display.size * maxf(0., scale)


func apply(game: Match, finish_age: int) -> void:
	base.global_transform = _display.global_transform
	base.size = _display.size
	var clock := game.world.world_step + finish_age
	if _clock != clock:
		_clock = clock
		if _active and _clock - _active.started >= _active.steps:_active = null
		if finish_age == 0 and clock > 0:_collect(game)
	if _active:_present(game)

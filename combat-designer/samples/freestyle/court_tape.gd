extends RefCounted
## A bounded set of windows around actual contacts, backed by shared samples.
## Keep phase boundaries and the first exchange when a long fight overflows.
const BEFORE := 48
const AFTER := 36
var capacity := 64
var _recent: Array[Dictionary] = []
var _windows: Array[Dictionary] = []
var _clips: Array[Dictionary] = []
var _chapters: Array[Dictionary] = []
var _roles := {}
var _last_pose := {}
var _phase := 0
var _echo := {}
var _lost := 0
var _last_step := 0


func _sample(g) -> Dictionary:
	var frame := {"step":g._step, "actors":{}, "threats":[], "stage":g.encounter.phase}
	for event: Dictionary in g.report.events:
		if event.kind == "frame":
			_last_pose[event.actor] = [event.id,event.frame]
	for id: StringName in g.report.actors:
		var p: Vector3 = g.pos(id)
		var pose: Array = _last_pose.get(id,[&"idle",0])
		frame.actors[id] = {"position":[p.x,p.y,p.z], "yaw":g.space.bodies[id].rotation.y,
			"action":pose[0], "frame":pose[1], "hp":g.world.values.health(id)}
	for id: StringName in g.encounter.cues:
		var cue: Dictionary = g.encounter.cues[id]
		var threat := {"id":id,"x":cue.point.x,"z":cue.point.z,"radius":cue.radius,
				"locked":cue.locked,"move":cue.move,"left":cue.first-cue.frame,
				"charge":clampf(float(cue.frame)/maxi(1,cue.first),0.,1.)}
		if cue.move == &"sweep":
			threat.yaw_from = cue.yaw_from
			threat.yaw_arc = cue.yaw_arc
			threat.offset = cue.offset
			threat.swing = clampf(float(cue.frame+1-cue.first)/maxi(1,cue.end-cue.first),0.,1.)
		frame.threats.append(threat)
	if not g.encounter.echo.is_empty():_echo = g.encounter.echo.duplicate()
	elif not _echo.is_empty() and g._step < _echo.due:_echo.clear()
	if not _echo.is_empty() and _echo.due >= g._step:
		frame.threats.append({"id":&"warden","x":_echo.point.x,"z":_echo.point.z,"move":&"echo",
				"locked":true, "left":_echo.due-g._step, "charge":1.-(_echo.due-g._step)/96., "radius":_echo.get("radius",1.3)})
	if g.boss:
		frame.stage_age = g._step - g.encounter.phase_at
		frame.posture = g.boss.posture
		frame.armored = g.boss.armored()
		frame.broken = g.boss.broken()
	return frame


func _mark(step: int, actor: StringName, target: StringName, segment: StringName, label: String,
		pinned := false) -> void:
	var clip := {"step":step,"actor":actor,"target":target,"segment":segment,"label":label,
			"first":_recent.front().step, "last":step, "stage":_phase}
	_clips.append({"index":clip,"samples":_recent.duplicate(),"pinned":pinned or _clips.size() == 1})
	_windows.append(_clips.back())
	if _clips.size() > capacity:
		var drop := _clips.find_custom(func(c: Dictionary):return not c.pinned)
		if drop < 0:drop = 1
		_windows.erase(_clips[drop])
		_clips.remove_at(drop)
		_lost += 1


func capture(g) -> void:
	var step: int = g.world.world_step
	if _roles.is_empty():
		_roles[g.HERO] = g.config.graph.graph_id
		for id: StringName in g.targets:_roles[id] = g.encounter.configs[id].graph.graph_id
	var sample := _sample(g)
	_last_step = step
	_recent.append(sample)
	if _recent.size() > BEFORE + 1:_recent.pop_front()
	for window in _windows:
		window.samples.append(sample)
		window.index.last = step
	while _windows and step - _windows.front().index.step >= AFTER:_windows.pop_front()
	var result: StringName = g.outcome()
	if g.encounter.phase != _phase or not result.is_empty():
		_phase = g.encounter.phase
		var title: String = "阶段 %d" % _phase if result.is_empty() else g.encounter.REASONS.get(result,result)
		_chapters.append({"step":step,"stage":_phase,"result":result,"label":title})
		_mark(step,g.HERO,g.targets[0],&"",title,true)
	var echo_hit := false
	for event: Dictionary in g.report.events:
		if event.kind not in ["hit","block"]:continue
		var echo: bool = event.id == &"bell_echo"
		echo_hit = echo_hit or echo
		_mark(step,event.source,event.actor,event.id,"%s → %s · %s" % [event.source,event.actor,event.id],echo)
	if not _echo.is_empty() and step == _echo.due:
		if not echo_hit:_mark(step,&"warden",g.HERO,&"bell_echo","回响",true)
		_echo.clear()


func attach(data: Dictionary) -> void:
	var frames := {}
	var clips := []
	var index := {}
	for window in _clips:
		var key: Dictionary = window.index
		index[[key.step,key.actor,key.target,key.segment]] = clips.size()
		clips.append(key)
		for frame: Dictionary in window.samples:
			frames[str(frame.step)] = frame
	for row: Dictionary in data.records:
		if row.phase not in ["contact","entity","exchange"]:continue
		if row.reason not in ["hit","block","echo","echo_break"]:continue
		var target: StringName = &"player" if row.reason in ["echo","echo_break"] else row.target_actor
		var match_key := [row.world_step,row.actor,target,row.segment]
		if index.has(match_key):row.replay_clip = index[match_key]
	data.encounter_replay = {"clips":clips, "frames":frames, "chapters":_chapters, "roles":_roles,
			"last_step":_last_step, "truncated":_lost>0, "omitted":_lost}

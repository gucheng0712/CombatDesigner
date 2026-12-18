@tool
extends Node3D
## F8 stores court-space roots, action frames and warnings, not rendered pixels.
## Only the selected opponents are posed. Other fighters keep their footprints.
const Court = preload("courtyard.gd")
const Golem = preload("training_golem.gd")
var _graphs := {}
var _rigs := {}
var _markers := {}
var _rings: Array[MeshInstance3D] = []
var _hero: Node3D
var _tape := {}


func load_trace(report: Dictionary, hero_type: Script) -> PackedStringArray:
	var names := PackedStringArray()
	var tape: Dictionary = report.get("encounter_replay",{})
	if not tape.has("clips") or not tape.has("roles") or not tape.has("frames"):return names
	var by_role := {}
	for config in CDCharacterConfig.configured_characters():
		by_role[config.graph.graph_id] = config.graph
	for id: StringName in tape.roles:
		var graph: CDBehaviorGraph = by_role.get(tape.roles[id])
		if not graph or report.revision_by_actor.get(id) != graph.revision():return names
		_graphs[id] = graph
	if not _graphs.has(&"player"):return names
	_tape = tape
	var role: StringName = _graphs.player.graph_id
	_hero = hero_type.new()
	add_child(_hero)
	_hero.build(true,0,role == &"assassin",role == &"mage")
	if _hero.assassin:_hero.assassin.scrub = true
	for clip: Dictionary in tape.clips:
		names.append("W%d · %s" % [clip.step,clip.label])
	return names


func samples(choice: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if choice < 0 or choice >= _tape.clips.size():return result
	var clip: Dictionary = _tape.clips[choice]
	var foe: String = clip.actor if clip.target == "player" else clip.target
	if not _graphs.has(foe) or foe == "player":return result
	for step in range(int(clip.first),int(clip.last)+1):
		var key := str(step)
		if not _tape.frames.has(key):return []
		result.append({"court":_tape.frames[key],"foe":foe,"focus":step == clip.step,"cue":clip.label})
	return result


func _rig(id: StringName) -> Golem:
	if not _rigs.has(id):
		var rig := Golem.new()
		add_child(rig)
		rig.build(0)
		var graph: CDBehaviorGraph = _graphs[id]
		match graph.graph_id:
			&"captain":rig.make_captain()
			&"warden":rig.make_warden()
			&"fist":rig.make_guard(graph.node_for(&"punch").definition)
			&"bell":rig.make_guard(graph.node_for(&"bell").definition)
		_rigs[id] = rig
	return _rigs[id]


func _marker(id: StringName) -> Node3D:
	if not _markers.has(id):
		var mark := Node3D.new()
		add_child(mark)
		var ink := Court.material("74ddff" if id == &"player" else "ffce80")
		ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		Court.ring(mark,.45,.052,ink,0.)
		Court.facing_indicator(mark,ink)
		var label := Label3D.new()
		label.name = "ActorName"
		label.text = id
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.font_size = 36
		label.pixel_size = .006
		label.modulate = ink.albedo_color
		label.outline_size = 9
		mark.add_child(label)
		_markers[id] = mark
	return _markers[id]


func _warning(index: int, cue: Dictionary, yaw: float) -> MeshInstance3D:
	if index >= _rings.size():
		var plane := PlaneMesh.new()
		plane.size = Vector2.ONE*2.4
		var shader := ShaderMaterial.new()
		shader.shader = preload("bell_warning.gdshader")
		_rings.append(Court.mesh(self,plane,shader,Vector3.ZERO))
	var ring := _rings[index]
	ring.show()
	var bell: bool = cue.move in ["bell","echo"]
	ring.position = Vector3(cue.x,.045, cue.z)
	ring.rotation.y = 0. if bell else yaw
	ring.scale = Vector3.ONE * float(cue.radius)
	var shader := ring.material_override as ShaderMaterial
	if cue.move == "sweep":
		shader.shader = preload("sweep_warning.gdshader")
		var start := deg_to_rad(cue.yaw_from)
		shader.set_shader_parameter("angles",Vector2(start,start+deg_to_rad(cue.yaw_arc)))
		shader.set_shader_parameter("reach",cue.offset)
		shader.set_shader_parameter("radius",cue.radius-cue.offset)
		shader.set_shader_parameter("swing",cue.swing)
	else:
		shader.shader = preload("bell_warning.gdshader")
		shader.set_shader_parameter("bell",bell)
		shader.set_shader_parameter("echo",cue.move == "echo")
		shader.set_shader_parameter("crush",cue.move == "crush")
		shader.set_shader_parameter("impact",-cue.left/12. if bell else -1.)
	shader.set_shader_parameter("locked",cue.locked)
	shader.set_shader_parameter("charge",cue.charge)
	return ring


func seek(sample: Dictionary) -> Dictionary:
	var row: Dictionary = sample.court
	for rig: Golem in _rigs.values():rig.hide()
	for mark: Node3D in _markers.values():mark.hide()
	for ring in _rings:ring.hide()
	var bounds := AABB()
	var first := true
	for id: StringName in row.actors:
		var info: Dictionary = row.actors[id]
		var focus: bool = id == &"player" or id == sample.foe
		if not focus and info.hp <= 0:continue
		var p := Vector3(info.position[0],info.position[1],info.position[2])
		var mark := _marker(id)
		mark.show()
		mark.position = Vector3(p.x,.05,p.z)
		mark.rotation.y = info.yaw
		(mark.get_node("ActorName") as Label3D).position.y = p.y+2.76 if focus else .25
		var box := AABB(mark.position-Vector3(.75,.05,.75),Vector3(1.5,p.y+3.1,1.5))
		bounds = box if first else bounds.merge(box)
		first = false
		if not focus:continue
		var node: CDBehaviorNode = _graphs[id].node_for(info.action)
		var definition: CDBehaviorDef = (node if node else _graphs[id].node_for(&"idle")).definition
		if id == &"player":
			_hero.sample(definition.behavior_id,info.frame,definition.frame_count)
			_hero.position = p
			_hero.rotation.y = info.yaw
		else:
			var rig := _rig(id)
			rig.show()
			if rig._warden:rig._warden.state(row.stage,row.stage_age,row.armored,row.broken)
			rig.sample(definition,info.frame)
			rig.position = p
			rig.rotation.y = info.yaw
	for i in row.threats.size():
		var cue: Dictionary = row.threats[i]
		var ring := _warning(i,cue,row.actors[cue.id].yaw)
		bounds = bounds.merge(ring.transform * ring.get_aabb())
	var status := "W%d · 阶段 %d · %s ↔ %s" % [row.step,row.stage,"player",sample.foe]
	if row.has("posture"):status += " · 架势 %d" % row.posture
	if sample.focus:status += " · " + str(sample.cue)
	return {"clip":row.actors.player.action,"frame":row.actors.player.frame,"target":sample.foe,
			"label":status,"bounds":bounds,"cue":sample.cue,"step":row.step}

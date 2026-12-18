@tool
extends Node3D
## Editor Test records the actual joint transforms, including Hit Stop.
## Timeline can inspect a short interval on either side of a resolved hit.
const Mage = preload("mage_view.gd")
const Elite = preload("training_golem.gd")
const Role = preload("mage.tres")
const Spell = preload("mage_spell.gd")
const SETTING := "combat_designer/authoring/trace_file"
var hero:=Mage.new()
var foe:=Elite.new()
var bolt:=MeshInstance3D.new()
var bones: Array[Node3D]=[]

static func parts(mage: Node3D,enemy: Node3D) -> Array[Node3D]:
	var nodes: Array[Node3D]=[]
	for actor: Node3D in [mage,enemy]:
		nodes.append(actor)
		nodes.append_array(actor.find_children("*","Node3D",true,false))
	return nodes

static func capture(g, nodes: Array[Node3D],hero: Node3D,foe: Node3D) -> Dictionary:
	var floats:=PackedFloat32Array()
	var center: Vector3=g.flat((hero.global_position+foe.global_position)*.5)
	var delta: Vector3=foe.global_position-hero.global_position
	var side:=Basis(Vector3.UP,atan2(delta.x,-delta.z))
	var plane:=Transform3D(side,side*(-center))
	for node in nodes:
		var pose:=plane*node.global_transform if node==hero or node==foe else node.transform
		for v: Vector3 in [pose.basis.x,pose.basis.y,pose.basis.z,pose.origin]:
			floats.append_array([v.x,v.y,v.z])
	var hits: Array[StringName]=[]
	for e: Dictionary in g.report.events:
		if e.kind in ["hit","block"] and e.source==g.HERO:hits.append(e.id)
	var frame:={"step":g._step,"clip":g.action,"frame":g.frame,"hits":hits,
		"pose":Marshalls.raw_to_base64(floats.to_byte_array())}
	var air=g.mage.air
	if not air.shot.is_empty():
		var at: Vector3=plane*Vector3(air.shot.head)
		frame.bolt=[air.shot.rune,at.x,at.y,at.z]
	if air.floor_hit==g._step:frame.bounce=true
	return frame

static func read(action: StringName,choice: int) -> Array[Dictionary]:
	var path:=str(ProjectSettings.get_setting(SETTING,"user://combat_designer_graph_trace.json"))
	if not FileAccess.file_exists(path):return []
	var data: Variant=JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or data.get("revision")!=Role.graph.revision():return []
	var frames: Array=data.get("mage_poses",[])
	var index:=-1
	for i in frames.size():
		if frames[i] is Dictionary and action in frames[i].get("hits",[]):
			index=i
			if choice==0:break
	if index<0:return []
	var result: Array[Dictionary]=[]
	for i in range(maxi(0,index-65),mini(frames.size(),index+126)):
		result.append(frames[i])
	return result

func build() -> void:
	add_child(hero)
	hero.build()
	add_child(foe)
	foe.build(0)
	foe.make_elite()
	bones=parts(hero,foe)
	var gem:=SphereMesh.new()
	gem.radius=.15
	gem.height=.30
	bolt.mesh=gem
	bolt.material_override=StandardMaterial3D.new()
	add_child(bolt)

func seek(row: Dictionary) -> Dictionary:
	var raw:=Marshalls.base64_to_raw(row.pose).to_float32_array()
	if raw.size()!=12*bones.size():return {}
	for i in bones.size():
		var n:=i*12
		bones[i].transform=Transform3D(Vector3(raw[n],raw[n+1],raw[n+2]),
			Vector3(raw[n+3],raw[n+4],raw[n+5]),Vector3(raw[n+6],raw[n+7],raw[n+8]),
			Vector3(raw[n+9],raw[n+10],raw[n+11]))
	bolt.visible=row.has("bolt")
	if bolt.visible:
		bolt.position=Vector3(row.bolt[1],row.bolt[2],row.bolt[3])
		bolt.material_override.albedo_color=Spell.INKS[Spell.TYPES.find(StringName(row.bolt[0]))]
	var cue:="反弹" if row.get("bounce",false) else ""
	if bolt.visible:cue=Spell.LABELS[Spell.TYPES.find(StringName(row.bolt[0]))]+"炫纹飞行"
	for hit in row.hits:
		var node:=Role.graph.node_for(StringName(hit))
		if node:cue+="  "+node.display_name+"命中"
	var name_:=Role.graph.node_for(StringName(row.clip)).display_name
	return {"clip":row.clip,"frame":row.frame,"cue":cue,"target":&"elite",
		"label":"实战  %d  ·  %s  f%d  %s"%[row.step,name_,row.frame,cue],
		"bounds":AABB(Vector3(-.8,-.1,-3.2),Vector3(1.6,6.2,6.4))}

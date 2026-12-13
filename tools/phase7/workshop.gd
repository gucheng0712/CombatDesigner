extends Node3D
## New graph, different IDs and a host-generated command. No project sample assets.
const World = preload("res://addons/combat_designer/world.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const GRAPH := "res://demonstration.tres"

func make_graph() -> CDBehaviorGraph:
	var graph:=CDBehaviorGraph.new()
	graph.graph_id=&"independent"
	for id: StringName in [&"signal",&"approach",&"rest"]:
		var node:=CDBehaviorNode.new()
		node.node_id=id
		node.definition=CDBehaviorDef.new()
		node.definition.behavior_id=id
		node.definition.frame_count=8
		node.end_target=&"rest"
		graph.nodes.append(node)
	var source:=graph.node_for(&"signal")
	var active:=CDBehaviorTrack.new()
	active.track_id=&"pulse"
	active.kind=&"attack"
	active.end_frame=3
	var region:=CDAttackRegion.new()
	region.region_id=&"wave"
	region.radius=0.96
	region.damage=5
	region.interrupt=false
	region.attacker_freeze=0
	region.target_freeze=0
	active.regions.append(region)
	source.definition.tracks.append(active)
	var open:=CDBehaviorTrack.new()
	open.track_id=&"start"
	open.kind=&"window"
	open.end_frame=3
	source.definition.tracks.append(open)
	var rule:=CDBehaviorTransition.new()
	rule.rule_id=&"seek"
	rule.intent=&"advance"
	rule.window_id=open.track_id
	rule.required_hit=active.track_id
	rule.target_scope=1
	rule.target_alive=true
	rule.target_distance=2
	rule.target=&"approach"
	source.rules.append(rule)
	var next:=graph.node_for(&"approach").definition
	next.assist_frames=6
	next.assist_speed=3.0
	next.gravity_scale=0.0
	return graph

func _ready() -> void:
	var write := not FileAccess.file_exists(GRAPH)
	if write and ResourceSaver.save(make_graph(),GRAPH)!=OK:
		get_tree().quit(2)
		return
	var graph:=ResourceLoader.load(GRAPH,"",ResourceLoader.CACHE_MODE_IGNORE) as CDBehaviorGraph
	var world:=World.new()
	world.trace_capacity=1024
	var space:=Space.new()
	world.spatial_step=space.advance
	var positions:={&"scout":Vector3.ZERO,&"east":Vector3(0.52,0.0,-1.35),&"west":Vector3(-0.52,0.0,-1.35)}
	for id: StringName in positions:
		var body:=CharacterBody3D.new()
		add_child(body)
		body.position=positions[id]
		space.register_actor(id,body)
		var config:=CDCharacterConfig.new()
		config.graph=graph
		config.initial_node=&"signal" if id==&"scout" else &"rest"
		config.death_node=&"rest"
		config.hurt_node=&"rest"
		if not world.add_graph_actor(id,config):
			get_tree().quit(3)
			return
	await get_tree().physics_frame
	var command:={"actor":&"scout","intent":&"advance","device":&"planner","world_direction":Vector3.LEFT}
	var first:=world.step([command])
	for i in 5: world.step()
	var trace:=world.trace_report()
	trace.graph_path=GRAPH
	trace.revision=graph.revision()
	var match_count:=0
	for row: Dictionary in trace.records:
		if row.phase=="commit" and row.rule==&"seek" and row.motion_target==&"west" and row.segment==&"pulse" and row.contributors.size()==2:
			match_count+=1
	var delta:=space.bodies[&"scout"].position
	var ok: bool=match_count==1 and first.actors.east.health==95 and first.actors.west.health==95 and delta.x<0 and not trace.truncated
	var out:=FileAccess.open("user://combat_designer_graph_trace.json",FileAccess.WRITE)
	out.store_string(JSON.stringify(trace,"  "))
	out.close()
	print("WORKSHOP ",ok,"  ",delta)
	if not OS.get_cmdline_user_args().is_empty():
		var f:=FileAccess.open(OS.get_cmdline_user_args()[0],FileAccess.WRITE)
		f.store_string(JSON.stringify({"passed":ok,"created":write,"delta":delta,"trace":trace}))
		f.close()
		get_tree().quit(0 if ok else 1)
	else:
		var label:=Label.new()
		label.text="   独立工程  /  双目标演示\n\n   东侧与西侧各损失 5 点生命。侦察员跟随西侧目标。\n   请在连招图载入最近战报，查找 seek → pulse。\n\n   "+("检查通过" if ok else "检查失败")
		label.add_theme_font_size_override("font_size",21)
		add_child(label)

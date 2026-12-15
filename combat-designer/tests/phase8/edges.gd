extends SceneTree
const Rules = preload("res://addons/combat_designer/world.gd")
const Player = preload("res://tests/fixtures/skills/player.tres")

const Recorder = preload("res://tests/fixtures/portable.gd")
const Space = preload("res://addons/combat_designer/spatial/arena_space.gd")
const Body = preload("res://tests/phase2/collision_fixture.gd")
const H := &"owner"
const A := &"foe"
var ok := true
var report := {}


func _initialize() -> void:
	_run.call_deferred()


func check(name: String, result: bool, evidence: Variant) -> void:
	report[name]={"passed":result,"actual":evidence}
	if not result:
		print("FAIL ",name," ",str(evidence).left(250))
		ok=false


func fresh() -> Rules:
	var w := Rules.new()
	w.add_graph_actor(H,Player,100,100)
	w.add_graph_actor(A,Player,100,100)
	w.trace_capacity=4096
	w._actors[A].position=Vector3.RIGHT*2
	w._actors[H].facing=Vector3.RIGHT
	return w


func _run() -> void:
	for cut: int in [12,13,14]:
		for stop: bool in [true,false]:
			var w:=fresh()
			w.definition_for_node(H,&"cast_wave").tracks[0].skill.end_with_source=stop
			var log := []
			for n: int in range(1,52):
				var contacts := []
				if n==cut:
					w._switch(w._actors[A],&"light_attack",&"fixture","free")
					w._actors[A].frame=18
					contacts.append({"source":A,"target":H,"segment":&"strike_a","damage":1,"interrupt":true})
				w.step([{"actor":H,"intent":&"wave"}] if n==1 else [],contacts)
				for e: Dictionary in w.skills.events: log.append([n,e.reason])
			check("forced_%d_%s"%[cut,stop],w.values.health(H)==99 and w.values.health(A)==(90 if cut>=13 and not stop else 100),log)
	for lost: bool in [false,true]:
		var w:=fresh()
		w.definition_for_node(H,&"cast_orb").tracks[0].skill.end_on_loss=lost
		var events: Array=[]
		for n: int in range(1,65):
			if n==15:
				w.remove_actor(A)
				w.add_graph_actor(&"other",Player)
				w._actors.other.position=Vector3.RIGHT*3
			w.step([{"actor":H,"intent":&"orb","aim_target":A}] if n==1 else [])
			events.append_array(w.skills.events)
		check("gone_"+str(lost),w.values.health(&"other")== (100 if lost else 88) and events.any(func(e:Dictionary)->bool:return e.original_target==A and e.reason=="lost_target"),events)
	# The same step consumes the existing reward and grants a fresh one.
	for old: bool in [false,true]:
		var w:=fresh()
		var owner: RefCounted=w._actors[H]
		owner.variables.values[&"empowered"]=old
		var ledger: Array=[]
		for n: int in range(1,62):
			var inputs: Array=[]
			if n==1: inputs.append({"actor":H,"intent":&"blast","ground_point":Vector3.RIGHT*2})
			if n==31:
				w._switch(owner,&"light_attack",&"fixture","free")
				owner.frame=9
			var contacts: Array=[]
			if n==40: contacts.append({"source":H,"target":A,"segment":&"strike_a","damage":1})
			if n==59: inputs.append({"actor":H,"intent":&"special"})
			w.step(inputs,contacts)
			if n>=58: ledger.append([n,w.node_for(H),w.variable_value(H,&"empowered")])
		check("same_reward_"+str(old),ledger[1][1]==(&"empowered" if old else &"special") and ledger[1][2],ledger)
	# Test homing timeout independently from the ordinary 8 m range limit.
	var time_world:=fresh()
	var orb: Resource=time_world.definition_for_node(H,&"cast_orb").tracks[0].skill
	orb.reach=15.0
	time_world._actors[A].position=Vector3.RIGHT*12
	var timeout: Array=[]
	for n:int in range(1,106):
		time_world.step([{"actor":H,"intent":&"orb","aim_target":A}] if n==1 else [])
		timeout.append_array(time_world.skills.events)
	check("homing_timeout",timeout.size()==2 and timeout[-1].reason=="expired" and timeout[-1].age==89,timeout)
	for name: String in ["wall_tie","thin","range_inside","range_outside"]:
		await _spatial(name)
	ok = ok and report.size()==15
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		var file := FileAccess.open(args[0].path_join("edges.json"),FileAccess.WRITE)
		if not file:
			quit(2)
			return
		file.store_string(JSON.stringify(Recorder.portable({"passed":ok,"checks":report})))
		file.close()
	print("EDGES ",report.size()," passed=",ok)
	quit(0 if ok else 1)


## Keep the original swept-hit boundary cases independent of any playable scene.
func _spatial(name: String) -> void:
	var host := Node3D.new()
	root.add_child(host)
	Body.floor_body(host)
	var w := fresh()
	var space := Space.new()
	w.spatial_step=space.advance
	w.skills.space=space
	w.impact_step=space.set_velocity
	var center: float={"wall_tie":1.11,"thin":-.5,"range_inside":-.851,"range_outside":-.849}[name]
	var radius: float={"wall_tie":.70,"thin":.005}.get(name,.43)
	if name=="wall_tie":
		Body.wall(host,Vector3(.5,.948,0),Vector3(.18,1.9,1.65))
	for id: StringName in [H,A]:
		var p := Vector3(-2.5 if id==H else center,.008,0)
		var facing := Vector3.RIGHT if id==H else Vector3.LEFT
		space.register_actor(id,Body.actor(host,p,facing,false))
		w._actors[id].position=p
		w._actors[id].facing=facing
	space.set_hurtboxes(A,[{"part":&"target","radius":radius,"offset":Vector3.UP*.95}])
	await physics_frame
	var events := []
	for n: int in range(1,51):
		if n==14 and name!="wall_tie":
			w.skills.live[1].skill.speed=240
			if name=="thin":space.set_velocity(A,Vector3(-12,0,0))
			else:w.skills.live[1].skill.reach=1.
		w.step([{"actor":H,"intent":&"wave","aim_direction":Vector3.RIGHT}] if n==1 else [])
		events.append_array(w.skills.events)
	var hp := w.values.health(A)
	var passed := hp==(90 if name in ["thin","range_inside"] else 100)
	if name=="wall_tie":passed=passed and not events.is_empty() and events[-1].reason=="wall"
	if name=="thin":passed=passed and space.bodies[A].position.x<center
	check(name,passed and space.faults.is_empty(),[hp,space.bodies[A].position,events])
	host.free()

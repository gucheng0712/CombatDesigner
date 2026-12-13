extends SceneTree
const Lab = preload("res://samples/phase7/multi_lab.gd")
const HERO := &"player"
const STEPS := {4:"attack",26:"special",38:"attack",58:"attack",73:"jump",81:"attack",101:"attack",116:"jump",124:"attack",144:"attack",164:"attack",181:"special"}
var lab: Lab
var folder := ""
var passed := true
var results := {}
func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	folder=OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(folder)
	lab=Lab.new()
	lab.fallback_demo=true
	root.add_child(lab)
	lab.set_physics_process(false)
	for preset in [0,1,2,3,4,5,6,7,8,9]:
		await _case("preset%d"%preset,preset)
	await _case("manual",1,&"a")
	await _case("switch",1,&"a",true)
	await _case("unlock",1,&"a",true)
	await _case("locked_nine",3,&"a")
	await _case("stepped",0)
	await _case("camera",0)
	await _case("truncated",0)
	await _case("quiet",0)
	await _case("reversed",9)
	await _case("priority",9)
	await _case("no_fallback",1)
	await _case("third_jump",2)
	await _case("third_slam",2)
	await _case("third_cancel",2)
	await _case("third_attack",2)
	for key: String in ["strafe_left","strafe_right","aim_a","aim_b","aim_ground","modes","swap_after","swap_before","old_lock","removed","landed","wall","blocked_lock","dead","freeze","cross","step_exhausted","whiff","unhit","two_down","input","dodge","guarded"]:
		await _edge(key)
	_save("summary",results)
	quit(0 if passed else 1)

func _save(key:String,data:Variant) -> void:
	var f := FileAccess.open(folder.path_join(key+".json"),FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()

func _case(key:String,preset:int,lock:StringName=&"",change:=false) -> void:
	lab.config=load("res://samples/phase7/fighter.tres").duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	if key=="no_fallback": lab.config.graph.node_for(&"launcher").rules[0].target_fallback=false
	if key=="priority":
		for tr: CDBehaviorTrack in lab.config.graph.node_for(&"sweep").definition.tracks:
			for area: CDAttackRegion in tr.regions: area.priority=25
	lab.preset=preset
	lab.third=key=="camera"
	lab.reset_trial()
	await physics_frame
	lab.locked=lock
	if key=="stepped": lab.world.set_paused(true)
	if key=="truncated": lab.world.trace_capacity=4
	if key=="quiet": lab.world.trace_capacity=0
	if key=="reversed": lab.foes.reverse()
	var hits := []
	var moves := []
	var rows := []
	var checks := {}
	var arrivals := {}
	var hero := {}
	var plan := {4:"sweep",28:"special"} if preset==0 else {4:"attack",26:"special"}
	if preset==1: plan={4:"attack",34:"special"}
	if preset==3: plan=STEPS
	if preset==2:
		plan={4:"attack",26:"special",38:"attack",58:"attack",78:"attack",101:"jump"}
		if key=="third_jump": plan={4:"attack",26:"special",38:"attack",58:"attack",78:"attack",123:"air_jump"}
		elif key.begins_with("third_"): plan[101]=key.trim_prefix("third_").replace("cancel","dodge").replace("slam","special")
	if preset==9: plan={1:"attack",13:"special"}
	if preset==7: plan={1:"attack"}
	if preset==8: lab.locked=&"a"
	for tick in range(1,241 if preset in [2,3] else 70):
		var inputs := []
		if tick==23 and change: lab.locked=&"b" if key=="switch" else &""
		if tick in plan:
			var target: StringName=lab.locked if lab.locked!=&"" else &"a"
			inputs.append({"actor":HERO,"intent":StringName(plan[tick]),"ttl":12,"target_id":target,"aim_target":target,"locked_at_press":lab.locked})
		if preset==8 and tick in [27,34]: lab.pending_leave=true
		var report := lab.advance(inputs,Vector3.ZERO,Vector3.RIGHT)
		hero=report.actors.player
		var summary := {"step":tick,"actors":report.actors,"motion":report.spatial.movement,"contacts":report.spatial.contacts,"events":report.events,"chosen":lab.chosen,"reason":lab.reason,"lock":lab.locked,"inputs":inputs}
		rows.append(summary)
		if not lab.space.faults.is_empty(): checks["coverage"]=false
		for event: Dictionary in report.events:
			if event.kind in ["hit","block"]: hits.append([tick,event.actor,event.kind,event.id])
			if event.actor==HERO and event.kind=="transition":
				moves.append([tick,event.target])
				if not arrivals.has(event.target): arrivals[event.target]=summary
		if tick==19 and preset==0: checks.mixed=report.actors.a.health==92 and report.actors.b.health==100
		if tick==34 and preset==1: checks.split=report.spatial.movement.a.grounded and not report.spatial.movement.b.grounded
		if tick==15 and preset==9:
			checks.hp=hero.health==14
			checks.velocity=lab.space.bodies[HERO].velocity==(Vector3(3,0,0) if key=="priority" else Vector3(-1,4,0))
			checks.freeze=hero.freeze==6
			checks.winner=lab.world.node_for(HERO)==(&"hurt" if key=="priority" else &"launched")
		if tick==97 and preset==2:
			checks.sealed=not hero.variables.can_air_attack
			checks.both=lab.counts.get(&"a",0)==4 and lab.counts.get(&"b",0)==4
		if tick==125 and key=="third_jump": checks.double=lab.world.node_for(HERO)==&"double_jump" and not hero.variables.can_air_attack
		if tick==105 and preset==2:
			checks.step=hero.variables.can_air_attack==(key=="preset2")
	if preset in [4,5,6]:
		checks.contacts=hits==[[17,&"a","hit",&"lift"],[17,&"b","hit",&"lift"]]
		checks.pursuit=arrivals.has("pursuit") and arrivals.pursuit.chosen==(&"b" if preset==5 else &"a")
		if preset==5: checks.blocker=arrivals.pursuit.chosen==&"b" and hero.stamina==96
		if preset==6: checks.start=not rows[0].motion.a.grounded and not rows[0].motion.b.grounded
	if preset==0: checks.confirm=arrivals.has("special")
	if preset==1:
		var reject := key in ["manual","no_fallback"]
		checks.select=not arrivals.has("pursuit") if reject else arrivals.has("pursuit") and lab.chosen==&"b"
		checks.fee=hero.stamina==(100 if reject else 96)
	if preset==2 and key=="preset2": checks.near=lab.chosen==&"b" and arrivals.has("enemy_step") and hero.stamina==80
	if preset==2:
		checks.landing=hero.variables.can_air_attack and hero.variables.air_steps_left==2
		if key=="third_slam": checks.plunge=arrivals.has("dive_start")
		if key=="third_cancel": checks.cancel=arrivals.has("fall") and arrivals.fall.step==101
		if key=="third_attack": checks.denied=not moves.has([101,"air_first"])
	if preset==3: checks.nine=lab.counts.get(&"a",0)==9 and lab.segments.size()==9 and hero.stamina==64
	if preset==8: checks.leave=lab.locked==&"" and not lab.space.bodies.has(&"a") and lab.world.values.health(&"a_1")==100
	if preset==7: checks.trade=hero.defeated
	if key in ["stepped","camera","quiet","truncated"]:
		var prior: Array=JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("preset0.json"))).steps
		checks.same=JSON.stringify(prior)==JSON.stringify(JSON.parse_string(JSON.stringify(rows)))
	var trace := lab.world.trace_report()
	checks.truncated=trace.truncated==(key=="truncated")
	var success := not checks.values().has(false)
	passed=passed and success
	results[key]={"passed":success,"hits":hits,"moves":moves,"checks":checks,"target":lab.chosen,"fee":100-hero.stamina,"reason":lab.reason}
	print(key," ",checks," ",hits if not success else []," ",moves if not success else [])
	_save(key,{"steps":rows,"trace":trace})

func _key(code: Key,down:=true) -> void:
	var key:=InputEventKey.new()
	key.keycode=code
	key.pressed=down
	lab._input(key)

func _edge(key:String) -> void:
	lab.config=load("res://samples/phase7/fighter.tres")
	lab.preset=2 if key in ["step_exhausted","whiff","unhit"] else 1
	if key in ["removed","landed","dead","freeze","cross","input","dodge"]: lab.preset=3
	if key in ["wall","blocked_lock"]: lab.preset=5
	if key=="guarded": lab.preset=0
	lab.reset_trial()
	if key=="wall": lab.wall.position.z+=5.0
	if key=="blocked_lock": lab.locked=&"a"
	await physics_frame
	var rows: Array=[]
	var checks: Dictionary={}
	if key=="input":
		_key(KEY_F6)
		_key(KEY_E)
		_key(KEY_F7)
		lab._physics_process(0.0)
		checks.discarded=lab.last_report.actors.player.inputs.is_empty() and lab.world.world_step==1
		_key(KEY_F2)
		_key(KEY_E)
		_key(KEY_E,false)
		lab._physics_process(0.0)
		checks.frozen=lab.world.world_step==1
		_key(KEY_F7)
		lab._physics_process(0.0)
		checks.ordered=lab.last_report.actors.player.inputs.size()==2 and lab.last_report.actors.player.inputs[0].pressed and not lab.last_report.actors.player.inputs[1].pressed and lab.world.world_step==2
		_key(KEY_F6)
	if key.begins_with("strafe"):
		lab.locked=&"a"
		var direction := -1 if key=="strafe_left" else 1
		var code:=KEY_A if direction<0 else KEY_D
		var origin:=lab.space.bodies[HERO].position
		var right:=lab.camera.global_basis.x
		_key(code)
		for i in 7: lab._physics_process(0.0)
		checks.relative=(lab.space.bodies[HERO].position-origin).dot(right)*direction>0.15
		_key(code,false)
	if key=="modes":
		for index in 6:
			_key(KEY_1)
			checks["a%d"%index]=lab.modes.a==(index+1)%6 and lab.modes.b==0
		for index in 6:
			_key(KEY_2)
			checks["b%d"%index]=lab.modes.b==(index+1)%6 and lab.modes.a==0
	if key.begins_with("aim_"):
		var actor:=StringName(key.trim_prefix("aim_"))
		var ground:=key=="aim_ground"
		var here:=lab.space.bodies[HERO].position
		var point:=here+Vector3.LEFT*2 if ground else lab.space.bodies[actor].position+Vector3.UP*1.05
		var event:=InputEventMouseButton.new()
		event.button_index=MOUSE_BUTTON_LEFT
		event.position=lab.camera.unproject_position(point)
		event.pressed=true
		lab._input(event)
		var packet:=lab.devices.sample(HERO,lab.camera,here,here+Vector3.RIGHT,&"",1)
		var dir:=point-here
		dir.y=0
		checks.target=packet.inputs[0].aim_target==(&"" if ground else actor)
		checks.direction=packet.inputs[0].aim_direction.dot(dir.normalized())>0.999
		rows.append({"point":point,"input":packet.inputs[0]})
	if key=="dodge":
		lab.locked=&"a"
		var origin:=lab.space.bodies[HERO].position
		_key(KEY_S)
		_key(KEY_SHIFT)
		for i in 16: lab._physics_process(0.0)
		checks.back=(lab.space.bodies[HERO].position-origin).dot(lab.camera.global_basis.z)>0.3
		_key(KEY_S,false)
		_key(KEY_SHIFT,false)
	if key=="guarded": lab.modes.a=4
	var plan := {4:"attack",34:"special"}
	if lab.preset in [3,5]: plan={4:"attack",26:"special"}
	if lab.preset==2: plan={4:"attack",26:"special",38:"attack",58:"attack",78:"attack",101:"jump"}
	if key=="guarded": plan={4:"sweep",28:"special"}
	if key=="step_exhausted": lab.world._actors[HERO].variables.values[&"air_steps_left"]=0
	if key in ["swap_after","swap_before","old_lock"]: lab.locked=&"a"
	var lifts:=0
	var previous: Vector3
	for tick in range(1,111 if lab.preset==2 else 52):
		var inputs: Array=[]
		if tick in plan:
			inputs.append({"actor":HERO,"intent":StringName(plan[tick]),"ttl":9,"aim_target":&"a","target_id":&"a","locked_at_press":lab.locked})
		if tick==26 and key=="blocked_lock": checks.occluded=lab.reason=="occluded"
		if tick==34 and key.begins_with("swap"):
			var wheel:=InputEventMouseButton.new()
			wheel.button_index=MOUSE_BUTTON_WHEEL_DOWN
			wheel.pressed=true
			if key=="swap_before": lab._input(wheel)
			_key(KEY_E)
			if key=="swap_after": lab._input(wheel)
			var packet:=lab.devices.sample(HERO,lab.camera,Vector3.ZERO,Vector3.RIGHT,&"b",tick)
			inputs=packet.inputs
			checks.press=inputs[0].target_id==(&"b" if key=="swap_before" else &"a")
		if tick==34 and key=="old_lock": lab.pending_leave=true
		if tick==31 and key=="two_down": lab.space.teleport(&"b",Vector3(0.8,0.008,-0.5))
		if tick==85 and key in ["unhit","whiff"]:
			lab.space.teleport(&"b",Vector3(4,3,2))
			if key=="whiff": lab.space.teleport(&"a",Vector3(4,3,0))
		if tick==99 and key=="unhit": lab.space.teleport(&"b",lab.space.bodies[HERO].position+Vector3.RIGHT*0.82)
		if tick==27:
			previous=lab.space.bodies[HERO].position
			match key:
				"wall":
					lab.wall.position.z-=5.0
					await physics_frame
				"removed": lab.pending_leave=true
				"landed": lab.space.teleport(&"a",Vector3(0.7,0.008,0.4))
				"dead": lab.world.values.commit(&"a",0,-100)
				"freeze":
					lab.world._actors[HERO].freeze=3
					lab.world._actors[&"a"].freeze=5
				"cross":
					lab.space.teleport(&"b",Vector3(0.56,1.2,-0.5))
					lab.space.set_velocity(&"b",Vector3(0,1,2))
					lab.space.set_velocity(&"a",Vector3(0,1,-2))
		var row:=lab.advance(inputs,Vector3.ZERO,Vector3.RIGHT)
		if not lab.space.faults.is_empty(): checks.coverage=false
		if tick==26 and key=="blocked_lock": checks.occluded=lab.reason=="occluded"
		if tick==34 and key.begins_with("swap"): checks.lock=lab.locked==&"b" and lab.chosen==&"b"
		if tick==28 and key in ["removed","dead","landed","wall"]:
			checks.stopped=lab.world._actors[HERO].motion_target==&"" and row.actors.player.stamina==96
			if key=="wall": checks.wall=lab.stop_detail.values().has("obstructed")
		if key=="freeze" and tick in [27,28,29]: checks[str(tick)]=lab.space.bodies[HERO].position==previous
		if key=="cross" and tick>=27 and tick<34: checks[str(tick)]=lab.world._actors[HERO].motion_target==&"a"
		if tick>=27 and tick<40 and key=="freeze":
			if lab.space._motion.player.get("lift_execution",-1)>0 and lifts==0: lifts=tick
		rows.append({"tick":tick,"inputs":inputs,"report":row,"action":lab.world._actors[HERO].motion_target,"stop":lab.space.assist_stops.duplicate()})
	if key=="blocked_lock": checks.blocked=lab.chosen==&"" and lab.world.values.stamina(HERO)==100
	if key=="freeze": checks.lift=lifts==32
	if key in ["old_lock","two_down"]: checks.rejected=lab.chosen==&"" and lab.world.values.stamina(HERO)==100
	if key in ["step_exhausted","whiff","unhit"]:
		checks.refused=lab.world.values.stamina(HERO)==96 and not lab.world.variable_value(HERO,&"can_air_attack") and lab.world.node_for(HERO)!=&"double_jump"
	if key=="guarded": checks.immune=lab.world.values.health(&"a")==100 and lab.credit=="—"
	var trace:=lab.world.trace_report()
	checks.complete=not trace.truncated
	var success:=not checks.values().has(false)
	passed=passed and success
	results[key]={"passed":success,"checks":checks,"chosen":lab.chosen,"stops":lab.stop_detail.duplicate(),"reason":lab.reason}
	_save(key,{"steps":rows,"trace":trace,"commands":lab.commands})
	print(key," ",checks," ",lab.reason)

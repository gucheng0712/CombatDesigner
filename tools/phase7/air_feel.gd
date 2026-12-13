extends SceneTree
const Lab = preload("res://samples/phase7/multi_lab.gd")
const HERO := &"player"
var lab: Lab
var summary := {}
var detail := {}
var checks := {}
var camera_samples := {}
var pull_sample := {}
func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	lab = Lab.new()
	root.add_child(lab)
	lab.set_physics_process(false)
	for preset in [1,2,3]:
		for aim: StringName in [&"a",&"b"] if preset!=3 else [&"a"]:
			for steps in [[26,38,58,78,90],[34,46,66,86,100],[31,42,62,82,105],[22,31,50,68,80],[28,50,72,95,121],[39,51,73,97,110]]:
				await _chain(preset, aim, steps)
	for steps in [[22,23,37,51,63],[22,30,63,99,127],[29,60,89,121,153],[34,67,97,127,159],[43,51,77,93,116],[46,55,85,113,148],[46,78,109,143,168],[30,46,66,86,123]]:
		await _chain(3,&"a",steps)
	for offset in [1.8,2.25,2.65,2.95]:
		await _chain(3,&"a",[26,38,58,78,90],offset)
	if "fallback_demo" in lab:
		await _lock_checks()
		await _directional_input()
		await _expiry()
	lab.free()
	for scene: String in ["phase2/arena","phase5/air/air_lab","phase5/mixed/air_lab","phase5/free_air/free_air","phase7/multi_lab"]:
		var node: Node = (load("res://samples/"+scene+".tscn") as PackedScene).instantiate()
		root.add_child(node)
		node.set_physics_process(false)
		await physics_frame
		var distances := {}
		for attack in [-1,6,14,23,32]:
			if node is Lab: node.reset_trial()
			else: node._restart()
			await physics_frame
			var origin: Vector3 = node.space.bodies[HERO].position
			var moves := []
			for n in range(1,161):
				var inputs := []
				if n == 4 or n == attack:
					inputs.append({"actor":HERO,"intent":&"jump" if n == 4 else &"attack","world_direction":Vector3.LEFT,"aim_direction":Vector3.LEFT,"ttl":12})
				node.space.drive(HERO, Vector3.LEFT, Vector3.LEFT)
				var report: Dictionary = node.world.step(inputs)
				for event: Dictionary in report.events:
					if event.actor==HERO and event.kind=="transition": moves.append([n,event.target])
				if n>5 and report.spatial.movement.player.grounded:
					distances[str(attack)]=[snappedf(origin.x-node.space.bodies[HERO].position.x,0.001),n,moves]
					break
		print(scene," ",distances)
		summary[scene]=distances
		node.free()
	if not checks.is_empty():
		for key: String in summary:
			var row: Dictionary=summary[key]
			if "[" in key:
				var target:=key.substr(1,1)
				var hits:Array=row.hits.filter(func(hit:Array)->bool: return hit[1]==target)
				var stepped:bool=row.moves.any(func(move:Array)->bool: return move[1]=="enemy_step" and move[2]==target)
				var chased:bool=row.moves.any(func(move:Array)->bool: return move[1]=="pursuit" and move[2]==target)
				checks[key]=chased and stepped and hits.size()==4 and hits.back()[2]=="third_cut"
				if key.begins_with("2"): checks[key]=checks[key] and row.hits.size()==4
			else:
				checks[key]=row.size()==5
				for when: String in row:
					if when!="-1":
						checks[key]=checks[key] and absf(row[when][0]-row["-1"][0])<=0.16 and row[when][2].any(
							func(move:Array)->bool: return String(move[1]).begins_with("air_") and move[1]!="air_land")
		var quick:Dictionary=summary["2b[26, 38, 58, 78, 90]"]
		checks.fast=quick.hits.back()[0]==89 and quick.moves.back()[0]<=92
		print("Air checks ",checks.size()," failed ",checks.keys().filter(func(key: String) -> bool: return not checks[key]))
	var out := FileAccess.open(OS.get_cmdline_user_args()[0],FileAccess.WRITE)
	out.store_string(JSON.stringify({"summary":summary,"detail":detail,"checks":checks,"camera":camera_samples,"pull":pull_sample}))
	out.close()
	quit(1 if checks.values().has(false) else 0)

func _chain(preset: int, aim: StringName, steps: Array, offset: float=0) -> void:
	lab.preset=preset
	lab.reset_trial()
	await physics_frame
	var hits := []
	var moves := []
	var rows := []
	var stop := ""
	var plan := {4:&"attack", steps[0]:&"special", steps[1]:&"attack", steps[2]:&"attack", steps[3]:&"attack", steps[4]:&"jump"}
	for n in range(1, steps[4]+18):
		var inputs: Array=[]
		if n in plan:
			inputs.append({"actor":HERO,"intent":plan[n],"aim_target":aim,"target_id":aim,"ttl":12})
		if n==38 and offset>0.0:
			var foe:=lab.space.bodies[&"a"]
			foe.position.x=lab.space.bodies[HERO].position.x+offset
			foe.position.z=lab.space.bodies[HERO].position.z
		var rep:=lab.advance(inputs,Vector3.ZERO,Vector3.RIGHT)
		for event: Dictionary in rep.events:
			if event.kind=="hit": hits.append([n,event.actor,event.id])
			if event.kind=="transition" and event.actor==HERO: moves.append([n,event.target,lab.chosen])
		var p: Vector3=lab.space.bodies[HERO].position
		var a: Vector3=lab.space.bodies[&"a"].position
		var b: Vector3=lab.space.bodies[&"b"].position
		if offset==2.95 and n in [38,39,48]:
			pull_sample[str(n)]=[p.x,a.x,b.x]
			if n==48 and "fallback_demo" in lab:
				var start:Array=pull_sample["38"]
				checks.mutual=p.x>start[0] and a.x<start[1] and is_equal_approx(b.x,start[2])
				checks.bounded=p.x-start[0]<=0.601 and start[1]-a.x<=0.701
		rows.append([n,rep.actors.player.behavior,rep.actors.player.frame,rep.actors.player.freeze,p,a,b,lab.chosen,lab.reason,lab.camera.size])
		if n==steps[4]: stop=lab.reason
	var key := "%s%s%s"%[preset+1,aim,steps]
	if offset>0.0: key+=" offset "+str(offset)
	summary[key]={"hits":hits,"moves":moves,"rejection":stop}
	detail[key]=rows
	print(key," ",hits.size()," ",moves," ",stop)

func _lock_checks() -> void:
	lab.preset=2
	lab.reset_trial()
	await physics_frame
	var hero:=lab.space.bodies[HERO].position
	for third in [false,true]:
		lab.third=third
		var mode: String="perspective" if third else "overhead"
		var sizes: Array=[]
		var views: Array=[]
		for sample: Array in [[false,1.0,1.5],[false,7.0,9.0],[true,5.0,1.5],[true,5.0,12.0],[true,6.5,8.0],[true,6.51,1.5]]:
			lab.locked=&"a" if sample[0] else &""
			lab.space.bodies[&"a"].position=hero+Vector3.RIGHT*sample[1]
			lab.space.bodies[&"b"].position=hero+Vector3.FORWARD*sample[2]
			lab._update_camera()
			var center:=hero+Vector3.UP*0.85
			if lab.locked!=&"": center+=Vector3.RIGHT*sample[1]*0.5
			var extent:=lab.camera.position.distance_to(center) if third else lab.camera.size
			sizes.append(extent)
			views.append(lab.camera.position)
		camera_samples[mode]=sizes
		checks[mode+"_fixed"]=is_equal_approx(sizes[0],sizes[1]) and views[0].is_equal_approx(views[1])
		checks[mode+"_lock"]=sizes[2]>sizes[1] and is_equal_approx(sizes[2],sizes[3]) and views[2].is_equal_approx(views[3])
		checks[mode+"_bound"]=sizes[4]>sizes[3] and sizes[4]<sizes[0]*1.26
		checks[mode+"_release"]=lab.locked==&"" and is_equal_approx(sizes[5],sizes[0]) and views[5].is_equal_approx(views[0])
		lab.locked=&"b"
		var wheel:=InputEventMouseButton.new()
		wheel.button_index=MOUSE_BUTTON_WHEEL_DOWN
		wheel.pressed=true
		lab._input(wheel)
		checks[mode+"_cycle"]=lab.locked==&"b"

func _directional_input() -> void:
	lab.third=false
	lab.preset=0
	lab.reset_trial()
	await physics_frame
	var key:=InputEventKey.new()
	key.keycode=KEY_SPACE
	key.pressed=true
	lab._input(key)
	lab._physics_process(0.0)
	key.pressed=false
	lab._input(key)
	for n in range(5): lab._physics_process(0.0)
	var click:=InputEventMouseButton.new()
	click.button_index=MOUSE_BUTTON_LEFT
	click.position=Vector2(300,300)
	click.pressed=true
	lab._input(click)
	lab._physics_process(0.0)
	checks.air_click=lab.world.node_for(HERO)==&"air_first"

	lab.reset_trial()
	await physics_frame
	lab._input(click)
	for n in 4: lab._physics_process(0.0)
	click.pressed=false
	lab._input(click)
	lab._physics_process(0.0)
	checks.sweep_pair=lab.commands.back().action=="sweep-" and not lab.world._actors[HERO].held_by_intent.has(&"sweep")

func _expiry() -> void:
	lab.preset=2
	lab.reset_trial()
	lab.locked=&"a"
	await physics_frame
	for n in range(1,33):
		var inputs: Array=[]
		if n==26: inputs.append({"actor":HERO,"intent":&"special","ttl":12})
		if n==4 or n==18:
			inputs.append({"actor":HERO,"intent":&"attack" if n==4 else &"special","aim_target":&"a","target_id":&"a","locked_at_press":&"a","ttl":12})
		if n==19: lab.space.bodies[&"a"].position.x=7.0
		lab.advance(inputs,Vector3.ZERO,Vector3.RIGHT)
		if n==25:
			checks.expire=lab.locked==&"" and lab.chosen==&"" and lab.world.values.stamina(HERO)==100
		if n==26:
			checks.retry=lab.chosen==&"b" and lab.world.values.stamina(HERO)==96

extends SceneTree
const World = preload("res://addons/combat_designer/world.gd")
const Config = preload("res://tests/fixtures/skills/player.tres")
const Batch = preload("res://addons/combat_designer/contact_batch.gd")
const Recorder = preload("res://tests/fixtures/portable.gd")
const H := &"p"
const CAST := {"actor":H,"intent":&"wave","aim_direction":Vector3.RIGHT}
const EVADE := {"actor":H,"intent":&"dodge","world_direction":Vector3.LEFT}
var checks := {}
var ok := true
var samples := {}


func test(key: String, value: bool, data: Variant) -> void:
	checks[key]={"passed":value,"actual":data}
	if not value:
		ok=false
		print("FAIL ",key," ",str(data).left(240))


func setup(reverse: bool=false) -> World:
	var w := World.new()
	for id: StringName in ([&"z",&"a",H] if reverse else [H,&"a",&"z"]):
		if not w.add_graph_actor(id,Config,100,500):
			ok=false
			return w
		w._actors[id].position=Vector3.RIGHT*({H:0,&"a":4,&"z":2}[id])
		w._actors[id].facing=Vector3.RIGHT if id==H else Vector3.LEFT
	w.trace_capacity=10000
	return w


func _initialize() -> void:
	for key: String in ["early","same","same_end","freeze","pause","loop","twice","again","life","end","removed","lethal","birth_dead","post_hit","post_end","hit_before","immune","block","cap","thaw","paused_age","optin","late","reverse","overlap","reward","death_drop","blocked_blast","landing","charge"]:
		_trial(key)
	_batch()
	_cleanup()
	_invalid()
	# A script error in an individual trial must not turn a partial run green.
	ok = ok and checks.size()==46
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		var output := FileAccess.open(args[0].path_join("rules.json"),FileAccess.WRITE)
		if not output:
			quit(2)
			return
		output.store_string(JSON.stringify(Recorder.portable({"passed":ok,"checks":checks,"examples":samples,"revision":Config.graph.revision()})))
		output.close()
	print("RULES ",checks.size()," passed=",ok)
	quit(0 if ok else 1)


func _trial(key: String) -> void:
	var w := setup(key=="reverse")
	var actor: RefCounted = w._actors[H]
	var def := w.definition_for_node(H,&"cast_wave")
	var row: Resource=def.tracks[0]
	var skill: Resource=row.skill
	skill.end_with_source=key in ["same_end","end","post_end"]
	skill.freeze_source=key in ["optin","late"]
	if key=="loop": def.loop=true
	if key=="cap": skill.max_targets=1
	if key=="life": skill.lifetime=1
	if key=="twice":
		var cp: Resource=row.duplicate()
		cp.track_id=&"twin"
		def.tracks.append(cp)
	var log := []
	var hit := []
	var frames := []
	var frozen := []
	var cost := 0
	var notifications := []
	var reason := ""
	var seconds := 60
	if key in ["reward","death_drop","blocked_blast","landing","charge"]: seconds=63
	for n:int in range(1,seconds+1):
		var inputs := []
		if n==1 or n==33 and key=="again":
			inputs=[CAST] if seconds==60 else [{"actor":H,"intent":&"blast","ground_point":Vector3(3,0,0)}]
		if n==13 and key in ["same","same_end","late"] or n==16 and key=="end": inputs=[EVADE]
		if n==13 and key=="freeze": actor.freeze=5
		if n==14 and key in ["thaw","optin","late","lethal","immune","paused_age"]:
			w._actors.z.position=Vector3.RIGHT*0.8
			if key=="thaw":
				actor.freeze=5
				w._actors.z.freeze=3
		if n==14 and key=="removed":
			w.remove_actor(H)
			w.add_graph_actor(&"replacement",Config)
		if key=="block": w._actors.z.effects[&"guard"]=true
		if key=="blocked_blast":
			w._actors.z.facing=Vector3.RIGHT
			w._actors.z.effects[&"guard"]=true
			w._actors.a.effects[&"guard"]=true
		if key=="immune" and n==14: w._actors.z.effects[&"invulnerable"]=true
		if key=="immune" and n==15: w._actors.z.effects.clear()
		if n==59 and key=="death_drop" or n==13 and key=="birth_dead" or n==14 and key=="lethal":
			w.values.commit(H,0,-500)
		if n==59 and key=="charge": w.values.commit(H,-100,0)
		if n==59 and key=="landing":
			w.spatial_step=func(_n:int,actors:Dictionary)->Dictionary:
				actors[H].just_landed=true
				return {"contacts":[]}
		if n==60 and key=="landing": w.spatial_step=Callable()
		if n==15 and key in ["post_hit","post_end"] or n==12 and key=="hit_before" or n==12 and key=="early":
			w._switch(actor,&"hurt",&"hit",&"forced_hit")
		if n==13 and key=="pause" or n==15 and key=="paused_age":
			w.set_paused(true)
			var age: int=-1 if w.skills.live.is_empty() else w.skills.live[1].age
			for j:int in 30: w.step()
			test(key+"_stop",w.world_step==n-1 and (w.skills.live.is_empty() or w.skills.live[1].age==age),[w.world_step,age])
			w.single_step(inputs)
			w.set_paused(false)
		else: w.step(inputs)
		for e: Dictionary in w.skills.events:
			log.append([n,e.entity,e.reason,e.age,e.execution])
			if e.reason in ["hit","block","immune"]: hit.append([n,e.target_actor,e.reason])
			if e.reason=="notify": notifications.append(n)
			if e.has("retired"): reason=e.reason
		for e: Dictionary in w._events:
			if e.kind=="cost": cost+=e.amount
		frames.append([n,actor.behavior.behavior_id,actor.frame,actor.freeze])
		frozen.append(actor.freeze)
	var births:=log.filter(func(r:Array)->bool:return r[2]=="born")
	var data := [births,hit,reason,cost,notifications]
	samples[key]={"log":log,"frames":frames,"records":w.trace_report().records if key in ["same","lethal","reward"] else []}
	match key:
		"early","hit_before","birth_dead","same_end": test(key,births.is_empty(),data)
		"same","pause","freeze": test(key,births.size()==1 and births[0][0]==(18 if key=="freeze" else 13) and cost==(13 if key=="same" else 5),data)
		"loop","again","twice":
			test(key,births.size()==2 and (births[0][4]!=births[1][4] if key=="again" else births[0][4]==births[1][4]) and (hit.size()==4 if key=="twice" else true),data)
		"life": test(key,reason=="expired" and log[-1][0]==14 and log[-1][3]==0,data)
		"end","post_end": test(key,reason=="source_end" and hit.is_empty(),data)
		"post_hit","reverse": test(key,hit.size()==2 and hit[0][1]==&"z",data)
		"removed": test(key,hit.is_empty() and w.skills.live.is_empty() and not w.variable_value(&"replacement",&"empowered"),data)
		"lethal": test(key,hit.size()==1 and reason=="death",data)
		"block": test(key,hit.size()==2 and hit[0][2]=="block" and w.values.stamina(&"z")==94,data)
		"immune": test(key,hit.size()==3 and hit[0][2]=="immune" and hit[1][2]=="hit",data)
		"cap": test(key,hit.size()==1 and hit[0][1]==&"z",data)
		"thaw","paused_age": test(key,hit[0][0]==14 and (key=="paused_age" or frozen[13]==4),data)
		"optin","late": test(key,frozen[13]==(3 if key=="optin" else 0),frozen.slice(12,18))
		"overlap": test(key,hit.size()==2 and log.any(func(r:Array)->bool: return r[2]=="duplicate"),data)
		"reward","landing","charge": test(key,notifications==[59] and w.variable_value(H,&"empowered") and cost==5,data)
		"blocked_blast","death_drop": test(key,notifications.is_empty() and not w.variable_value(H,&"empowered"),data)


func _batch() -> void:
	for key: String in ["priority","equal","reverse","guard","trade"]:
		var w:=setup()
		w._actors[H].attack_segments[&"cut"]=true
		w._actors.a.attack_segments[&"cut"]=true
		w.values.commit(&"a",-94,-470)
		var melee := {"source":H,"target":&"a","segment":&"cut","damage":12,"priority":1,"interrupt":true,"block_cost":5,"target_freeze":3}
		var shot := melee.duplicate()
		shot.merge({"entity":1,"pulse":0,"execution":1,"damage":4,"priority":1 if key=="equal" else 3,"time":0.3,"target_freeze":7},true)
		var contacts := [melee,shot] if key=="reverse" else [shot,melee]
		if key=="guard": w._actors.a.effects[&"guard"]=true
		if key=="trade":
			w.values.commit(H,0,-499)
			w.values.commit(&"a",0,-29)
			contacts.append({"source":&"a","target":H,"segment":&"cut","damage":1})
		var batch:=Batch.new()
		batch.entities={1:{"ledger":{},"skill":w.definition_for_node(H,&"cast_wave").tracks[0].skill}}
		batch.collect(contacts,w._actors,w.values)
		w._commit_contacts(batch)
		var hp:=w.values.health(&"a")
		var data:=[hp,w.values.health(H),batch.reactions,batch.freezes,batch.spent]
		if key=="trade": test("trade",hp==0 and w.values.health(H)==0,data)
		elif key=="guard": test("guard_cost",hp==26 and w.values.stamina(&"a")==1,data)
		else: test("batch_"+key,hp==14 and batch.reactions.a.has("entity")==(key!="equal") and batch.freezes.a==7,data)


func _cleanup() -> void:
	var w:=setup()
	var def:=w.definition_for_node(H,&"cast_wave")
	for name: String in ["circle","blast","orb"]:
		def.tracks.append(w.definition_for_node(H,StringName("cast_"+name)).tracks[0])
	var seen := []
	var stale := 0
	var peak := 0
	for i: int in 100:
		w.reset()
		w.trace_capacity=[0,4,10000][i%3]
		for id: StringName in [&"a",&"z"]: w._actors[id].position=Vector3.RIGHT*(2 if id==&"a" else 4)
		var sequence := []
		for n: int in [15,59,110][floori(i/3.0) % 3]:
			var r := w.step([{"actor":H,"intent":&"wave","ground_point":Vector3(3,0,0),"aim_target":&"a","aim_direction":Vector3.RIGHT}] if n==0 else [])
			sequence.append([r.actors.p.behavior,w.values.health(&"a"),w.values.health(&"z")])
			peak=maxi(peak,w.skills.live.size())
		if i%3==0: seen=sequence
		elif seen!=sequence: stale+=1
		w.reset()
		stale+=w.skills.live.size()+w.skills.notices.size()+w.skills.pending.size()+w.skills.events.size()
	test("100 resets",stale==0 and peak==4,[stale,peak])


func _invalid() -> void:
	for key:String in ["lifetime","interval","socket","empty","id","range","type","recursive"]:
		var c:=Config.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
		var d:Resource=c.graph.node_for(&"cast_blast").definition
		var t:Resource=d.tracks[0]
		match key:
			"lifetime": t.skill.lifetime=0
			"interval": t.skill.interval=0
			"socket": t.socket=&"missing"
			"empty": t.skill=null
			"id": t.skill.skill_id=&"wave"
			"range": t.start_frame=200
			"type": t.skill.notify_hit.value=2
			"recursive": t.skill.regions.assign([load("res://tests/fixtures/skills/cast_wave.tres")])
		var errors: PackedStringArray=c.validation_errors()
		test("validation_"+key,not errors.is_empty(),errors)

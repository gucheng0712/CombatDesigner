extends "res://tests/phase9/play_check.gd"
## Exercise both new shortcuts in the real trial. Inputs and contacts are
## sampled from the same world that MovieWriter records, including hit stop.
const Pilot = Stage.CourtRoute
const FINISH := 90
const W := &"warden"
const F := &"fist_1"
const B := &"bell_1"
const C := &"captain"

func _tap(code: Key) -> void:
	key(code)
	key(code,false)

func _wheel(which: MouseButton) -> void:
	var press:=InputEventMouseButton.new()
	press.button_index=which
	press.pressed=true
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	press=press.duplicate()
	press.pressed=false
	Input.parse_input_event(press)
	Input.flush_buffered_events()

func _fight(role: String, boss: bool) -> StringName:
	var g:=trial.game
	var chapter:="boss" if boss else "squad"
	if g.encounter:_tap(KEY_TAB)
	if g.mage or g.assassin:_tap(KEY_J)
	if role=="assassin":_tap(KEY_J)
	elif role=="mage":_tap(KEY_K)
	_tap(KEY_9 if boss else KEY_8)
	_tap(KEY_P)
	await physics_frame
	print("START ",chapter," ",Engine.get_physics_frames()," ",role)
	check(g.encounter!=null and g.config.graph.graph_id==StringName(role) and trial.route is Pilot and trial.hud.watch,"P selected encounter and role")
	check(g.world.world_step==0 and g.world.values.health(P)==100,"fresh player")
	if boss:check(g.world.values.health(W)==1000 and g.boss.posture==100 and g.encounter.phase==1,"full phase I")
	else:check(g.world.values.health(F)==120 and g.world.values.health(B)==90 and g.world.values.health(C)==300,"full 1v3")
	var data:={"role":role,"encounter":chapter,"steps":0,"inputs":[],"contacts":[],"warnings":[],"kills":[],"phases":[],"posture":[],"echo":[],"impacts":[]}
	var axes:=Vector3.ZERO
	var held:=false
	var previous:=100
	var phase:=0
	var keys:=[]
	var bell_frozen:=false
	var plunge_step:=-1
	if not boss and g.mage:data["escapes"]=[]
	var pilot:Pilot=trial.route
	for i in range(1,4501):
		if movie:await physics_frame
		var echo:Dictionary=g.encounter.echo.duplicate()
		tick()
		if movie and not DisplayServer.window_can_draw():RenderingServer.force_draw(false,1./60.)
		var heavy:bool=g.mage!=null and i<pilot.hold_end
		if pilot.tap or pilot.direction!=axes or heavy!=held or pilot.cycle:
			axes=pilot.direction
			held=heavy
			data.inputs.append([i,pilot.tap,axes.x,axes.z,held,pilot.cycle])
		for id:StringName in g.encounter.cues:
			var cue:Dictionary=g.encounter.cues[id]
			if cue.frame in [0,cue.lock,cue.release,cue.first]:
				data.warnings.append([i,id,cue.move,cue.frame,cue.point.x,cue.point.z])
		for bump: Dictionary in g.push.impacts:
			data.impacts.append([i,bump.kind,bump.target])
		if boss:
			if phase!=g.encounter.phase:
				phase=g.encounter.phase
				data.phases.append([i,phase,g.world.values.health(W)])
			if echo and echo.due==i:
				data.echo.append([i,echo.point.x,echo.point.z,g.pos(W).x,g.pos(W).z,previous,g.boss.posture])
			if previous!=g.boss.posture:
				data.posture.append([i,g.boss.posture])
				previous=g.boss.posture
		for e:Dictionary in g.report.events:
			if not boss and g.mage:
				if e.kind=="hit" and e.source==P and e.id==&"meteor":plunge_step=i
				if e.kind=="immune" and e.actor==P and e.source==B and e.id==&"bell_drop" and g.mage.precise_step==i:
					data.escapes.append([i,g.action,g.mage.charges,g._airborne(P)])
			if e.kind not in ["hit","block"]:continue
			var row:=[i,e.source,e.actor,e.id,e.kind,e.damage,g.world.values.health(e.actor),g.action,g.frame]
			data.contacts.append(row)
			keys.append(e.id)
			if not boss and g.mage and e.id==&"breaker" and e.actor!=B and g.mage.victim(B).ice_until>i:
				bell_frozen=true
			if e.actor!=P and not g._live(e.actor) and not e.actor in data.kills:data.kills.append(e.actor)
		if g.outcome():break
	data.steps=g.world.world_step
	data.health=g.world.values.health(P)
	data.result=g.outcome()
	print("END ",chapter," ",data.steps," ",data.health," ",data.result," ",data.kills," ",data.phases," ",data.echo)
	check(data.result==&"win" and data.health>0 and data.kills.size()==g.targets.size() and not trial.route,"clear all before victory")
	if boss:
		check(data.phases.size()==2 and data.phases[1][2]<=500 and not data.echo.is_empty(),"phase II and independent echo")
		check(data.posture.any(func(p):return p[1]==0) and data.posture.any(func(p):return p[1]==100),"break and recover")
		var air_counts: Array[int] = []
		var hits := 0
		for row in data.contacts:
			if row[1]!=P:continue
			if row[3] in [&"chase_10",&"launch",&"sky_chase"]:hits=0
			if row[3] in [&"air1_08",&"air2_09",&"air3_12",&"kick1",&"kick2",&"kick3",&"sky_arc",&"sky_spin",&"sky_sting"]:hits+=1
			if row[3] in [&"plunge_14",&"slam",&"meteor"]:air_counts.append(hits)
		check(1 in air_counts and 3 in air_counts,"both early landing and full air string")
		if role=="iris":
			check(6 in air_counts and data.inputs.any(func(r):return r[1]==&"jump"),"step off the broken warden to extend one pursuit")
			check(data.echo.size()>=2 and data.echo[-1][5]==data.echo[-1][6] and not &"bell_echo" in keys,"guard and wait outside the second echo")
			check(&"plunge_14" in keys and &"counter_14" in keys and &"final_08" in keys,"counter, air and burst")
			check(data.echo.any(func(e):return e[5]>0 and e[6]==0),"lure the boss into the echo for a break")
		elif role=="assassin":
			check(&"backstab" in keys and &"kick3" in keys and &"slam" in keys,"backstab to triple kick and throw")
		else:
			check(&"whorl" in keys and &"pierce" in keys and keys.back()==&"finish","flank, re-enter and execute")
			check(&"bolt_fire" in keys and &"bolt_water" in keys and &"meteor" in keys and &"riposte" in keys,"chaser elements, aerial and riposte")
	elif role=="iris":
		check(keys.count(&"pull_16")>=2 and keys.count(&"rise_12")>=2,"multi-target sweep")
		for hit in [&"plunge_14",&"storm_14",&"storm_30",&"storm_46"]:
			check(_group_hit(data.contacts,hit,3),"plunge and sweep hit the gathered trio "+hit)
		check(&"dash_08" in keys and &"burst_16" in keys,"close the gap and spend charge")
	elif role=="assassin":
		check(&"whirl" in keys and &"backstab" in keys and &"slam" in keys,"decoy, switch and grab")
		check(data.kills.front()==B,"cut off the back line first")
		check(not data.contacts.any(func(row):return row[2]==P and row[3]==&"flurry_right" and row[5]>0),
				"commit the throw, evade the second punch")
		var kicks:=[]
		var throws:=[]
		for row in data.contacts:
			if row[3]==&"launch":kicks.clear()
			if row[3] in [&"kick1",&"kick2",&"kick3"]:kicks.append(row[3])
			if row[3]==&"slam":throws.append([row[2],kicks.duplicate()])
		check([F,[&"kick1"]] in throws and [C,[&"kick1",&"kick2",&"kick3"]] in throws,"early throw under pressure and full solo finisher")
	else:
		check(&"bolt_fire" in keys and data.impacts.any(func(b):return b[1]==&"body") and data.impacts.any(func(b):return b[1]==&"wall"),"fire transfers to a second body and rebounds")
		check(&"bolt_water" in keys and bell_frozen and _group_hit(data.contacts,&"breaker",2),"freeze the ringer while striking both melee enemies")
		check(&"whorl" in keys and keys.count(&"riposte")>keys.count(&"sky_chase") and &"pierce" in keys,"ground counters and flank")
		check(keys.count(&"sky_chase")==1 and &"sky_arc" in keys and not &"sky_sting" in keys and keys.count(&"meteor")==1,"one short aerial punish before the drop")
		check(data.escapes.any(func(row):return row[0]>plunge_step and row[0]<=plunge_step+20 and row[1]==&"dodge" and row[3]),"airborne dodge evades the committed bell after meteor")
		check(not data.contacts.any(func(row):return row[0]>plunge_step and row[3]==&"bell_drop" and row[5]>0)
				and data.contacts.any(func(row):return row[0]>plunge_step and row[2]==B and row[3]==&"whorl"),"no delayed damage, counter the ringer")
	for i in FINISH:
		if movie:await physics_frame
		tick()
		if movie and not DisplayServer.window_can_draw():RenderingServer.force_draw(false,1./60.)
	check(g.world.world_step==data.steps and trial.hud.finish_age==FINISH,"result freezes the world")
	if not output.is_empty():
		var file:=FileAccess.open(output.path_join(role+"-"+chapter+".json"),FileAccess.WRITE)
		file.store_string(JSON.stringify(data)+"\n")
	return data.kills[0] if data.kills else &""

func _group_hit(contacts: Array, hit: StringName, count: int) -> bool:
	var victims:={}
	for row in contacts:
		if row[1]!=P or row[3]!=hit or row[4]!="hit":continue
		if not victims.has(row[0]):victims[row[0]]={}
		victims[row[0]][row[2]]=true
		if victims[row[0]].size()>=count:return true
	return false

func _attack(left:=true) -> void:
	button(left,true)
	button(left,false)

func _select_enemy(id: StringName) -> void:
	var g:=trial.game
	for i in 3:
		if g.manual_target==id:return
		_wheel(MOUSE_BUTTON_WHEEL_DOWN)
	check(g.manual_target==id,"cycled through live targets")

func _throw(squad: bool) -> void:
	var g:=trial.game
	_tap(KEY_8 if squad else KEY_7)
	_tap(KEY_P)
	await physics_frame
	tick(36)
	_select_enemy(C if squad else B)
	_attack()
	tick(17)
	check(g.world.values.health(F)==102 and g.world.values.health(B)==90,"backstab belongs to original attacker")
	var airborne:=[]
	var interrupted:=false
	var chased:=false
	var grabbed:=false
	for step in range(54,173):
		if g.assassin.can_launch() and g.action==&"backstab":_tap(KEY_F)
		if not chased and g.assassin.can_kick():
			_select_enemy(B)
			_tap(KEY_F)
			chased=true
		if chased and not grabbed and g.assassin.kicks==1 and g.assassin.can_grab():
			_attack()
			grabbed=true
		tick()
		for e:Dictionary in g.report.events:
			if e.actor==P and e.kind=="hit" and e.source==C and e.id==&"sweep_strike" and g.action==&"slam":
				interrupted=true
			if e.actor!=P and e.kind=="hit":airborne.append([e.id,e.actor])
	print("HANDOFF assassin first pass ",airborne," interrupted=",interrupted)
	check(chased and grabbed and g.world.values.health(B)==90,"wheel cannot steal the throw")
	if squad:
		check(interrupted and airborne==[[&"launch",F],[&"kick1",F]] and not g.assassin.held(F),"captain can punish the throw without leaving a stuck victim")
	else:
		check(airborne==[[&"launch",F],[&"kick1",F],[&"slam",F]],"first kick into early throw")

func _handoff() -> void:
	var g:=trial.game
	if g.encounter:_tap(KEY_TAB)
	if g.mage or g.assassin:_tap(KEY_J)
	_tap(KEY_8)
	_tap(KEY_P)
	await physics_frame
	tick(30)
	_select_enemy(B)
	check(trial.route==null and not trial.hud.watch and g.world.world_step==30,"wheel hands over without reset")
	for step in range(31,51):
		if step==34:_attack()
		tick()
	check(g.world.values.health(F)==92 and g.world.values.health(B)==90 and g.target==F,"queued retarget cannot steal sword riposte")
	_wheel(MOUSE_BUTTON_WHEEL_UP)
	check(g.manual_target==F,"reverse cycle")
	_wheel(MOUSE_BUTTON_MIDDLE)
	check(g.manual_target.is_empty(),"middle button restores auto target")
	_tap(KEY_P)
	await physics_frame
	# Select the ringer while all three are still gathered. A dash
	# through that target and a retraced burst change the first kill.
	tick(122)
	_select_enemy(B)
	var first:=[]
	for step in range(123,240):
		if step==131:_tap(KEY_1)
		if step in [155,194]:_tap(KEY_3)
		tick()
		if g.alive()<3:
			for id in g.targets:
				if not g._live(id):first.append(id)
			break
	print("HANDOFF iris 122 first=",first," step=",g._step)
	check(first==[B] and g.manual_target.is_empty(),"player changes squad first kill and releases dead target")
	_tap(KEY_R)
	await physics_frame
	check(g.alive()==3 and g.manual_target.is_empty() and not g.world.skills.live,"R restores squad")
	_tap(KEY_TAB)
	_tap(KEY_K)
	_tap(KEY_8)
	_tap(KEY_P)
	await physics_frame
	# The HUD is advice. Override its first warning with forward + X,
	# then press X again after the low pop and confirm the same target.
	tick(124)
	check(g.mage.qte==&"riposte" and g.mage.pursuit_risk(C,44),"crowded first deflect warns against pursuit")
	key(KEY_S)
	_tap(KEY_X)
	tick(4)
	key(KEY_S,false)
	var chosen:=false
	var chased:=false
	for i in 52:
		if not chosen and g.mage.qte==&"sky_chase":
			chosen=true
			_tap(KEY_X)
		tick()
		if g.action==&"sky_chase" and g.mage.air.target==C:
			chased=true
			break
	print("HANDOFF mage override ",g.world.world_step," ",g.action)
	check(chosen and chased and not trial.route,"manual forward deflect still allows a pursuit in a crowd")
	_tap(KEY_P)
	await physics_frame
	# Find the launch from play, so the test survives changes to the ground route.
	for i in 1500:
		tick()
		if g.action==&"sky_chase" or g.outcome():break
	check(g.mage.air.target==C and g.action==&"sky_chase","mage committed aerial victim")
	_select_enemy(B)
	var strikes:=[]
	var entered:={}
	var bell_hit:=false
	for i in 65:
		var hero=g.report.actors[P]
		if hero.behavior in [&"sky_chase",&"sky_arc"] and hero.frame>=9 and not entered.has(hero.behavior):
			_attack(hero.behavior==&"sky_chase")
			entered[hero.behavior]=true
		tick()
		for e:Dictionary in g.report.events:
			if e.actor!=P and e.kind=="hit":strikes.append([e.id,e.actor])
			if e.kind=="hit" and e.actor==P and e.id==&"bell_drop":bell_hit=true
	print("HANDOFF mage ",strikes)
	check(strikes==[[&"sky_chase",C],[&"sky_arc",C],[&"meteor",C]],"wheel keeps spear pursuit "+str(strikes))
	check(bell_hit,"without Shift the same bell still punishes the descent")
	# Take over again using actual movement and dodge input, before contact.
	_tap(KEY_P)
	await physics_frame
	for i in 1500:
		tick()
		if g.action==&"meteor" or g.outcome():break
	var charges:int=g.mage.charges
	var connected:=false
	var evaded:=false
	key(KEY_D)
	_tap(KEY_SHIFT)
	tick()
	key(KEY_D,false)
	for i in 32:
		tick()
		for e:Dictionary in g.report.events:
			if e.kind=="hit" and e.actor==C and e.id==&"meteor":connected=true
			if e.kind=="immune" and e.actor==P and e.id==&"bell_drop" and g.action==&"dodge" and connected:
				evaded=true
	check(not trial.route and evaded and g.mage.charges==charges-1,"manual Shift preserves meteor and spends one dodge to clear the bell")
	_tap(KEY_TAB)
	_tap(KEY_J)
	_tap(KEY_J)
	await _throw(true)
	await _throw(false)
	_tap(KEY_9)
	_tap(KEY_P)
	await physics_frame
	# Find the actual armed echo. Different tactics can cross half HP
	# during a throw, rather than on a fixed demonstration frame.
	for step in 4500:
		tick()
		if g.encounter.echo or g.outcome():break
	check(g.encounter.phase==2 and g.encounter.echo and g.world.skills.live,"restart during armed echo")
	check(trial.hud.echo_hint().contains("引肩撞入印"),"prompt to lure before locking the shoulder")
	_tap(KEY_R)
	await physics_frame
	check(g.boss.posture==100 and g.world.values.health(W)==1000 and g.world.values.health(P)==100 and
			g.encounter.phase==1 and not g.encounter.echo and not g.world.skills.live and not g.encounter.cues,"R clears phase, warnings and live echo")
	_tap(KEY_F1)
	_tap(KEY_F2)
	_tap(KEY_F2)
	var muted:=AudioServer.is_bus_mute(0)
	AudioServer.set_bus_mute(0,true)
	tick(21)
	check(not trial.hud.tips and trial.bell_view._tells[W].lane.visible and g.encounter.cues[W].locked,"world telegraph survives F1")
	tick(12)
	check(trial.impact_camera.level==0 and trial.camera.global_transform.is_equal_approx(trial.impact_camera.base.global_transform)
			and g.world.values.health(P)==86,"silent hit with camera impulse off")
	AudioServer.set_bus_mute(0,muted)
	_tap(KEY_F2)
	_tap(KEY_F1)
	_tap(KEY_TAB)
	check(not g.boss and not g.encounter and g.drill==0,"Tab returns to training")


func _run() -> void:
	var args:=OS.get_cmdline_user_args()
	movie=args.has("--movie")
	var squad_only:=args.has("--squad-only")
	var boss_only:=args.has("--boss-only")
	var roles:=["iris","assassin","mage"]
	for arg in args:
		if arg.begins_with("--only="):roles=[arg.trim_prefix("--only=")]
		if arg.begins_with("--evidence-dir="):
			output=arg.trim_prefix("--evidence-dir=")
			DirAccess.make_dir_recursive_absolute(output)
	if boss_only and (squad_only or args.has("--handoff") or roles.size()!=1):
		printerr("--boss-only requires --only=<role> without --squad-only or --handoff")
		quit(2)
		return
	if squad_only and (args.has("--handoff") or roles.size()!=3):
		printerr("--squad-only requires the complete three-class lineup")
		quit(2)
		return
	if args.has("--handoff"):roles=[]
	# Match the MovieWriter viewport. The court uses the display bounds for
	# attack eligibility as well as the base camera for the movement axes.
	if DisplayServer.get_name()=="headless":
		root.size=Vector2i(1920,1080)
		root.content_scale_size=root.size
	trial=Entry.instantiate()
	root.add_child(trial)
	trial.set_physics_process(false)
	await physics_frame
	await physics_frame
	var first:={}
	for role:String in roles:
		if not boss_only:first[await _fight(role,false)]=true
		if not squad_only:await _fight(role,true)
	if roles.size()>1:check(first.size()>=2,"multiple first kills")
	if not movie and not squad_only and not boss_only:await _handoff()
	trial.sounds.reset()
	trial.free()
	print("COURT_PLAY checks=",checks," failures=",failures)
	quit(1 if failures else 0)

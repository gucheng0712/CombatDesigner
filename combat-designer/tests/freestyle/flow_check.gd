extends SceneTree
## Run with --headless --fixed-fps 60 --script res://tests/freestyle/flow_check.gd.
## Supply player inputs only. The real graph, physics and hit events decide the outcome.
const Match = preload("res://samples/freestyle/flow_match.gd")
const Route = preload("res://samples/freestyle/flow_route.gd")
const P := Match.HERO
const AIR_CUTS := [&"air1",&"air2",&"air3"]
const SINGLE := [&"cut1",&"cut2",&"break_cut",&"rise",&"chase",
	&"air1",&"air2",&"air3",&"air1",&"air2",&"air3",&"plunge",&"burst"]
var game := Match.new()
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if ok: return
	failures += 1
	if failures<=25:
		printerr("FAIL ",label," mode=",game.drill,
			" step=",game.world.world_step," last=",game.action,"/",game.frame,
			" next=",game.report.actors[P].behavior,"/",game.report.actors[P].frame)

func fresh(mode: int = 0) -> void:
	game.reset(mode)
	await physics_frame
	check(game.targets.size()==(1 if mode==0 else 8) and game.config==Match.BLADE,"drill setup")
	check(not game.hold_rise and not game.can_step and game.lift_target.is_empty() and not game.can_follow,"clear target and hold")
	check(game.combo==0 and game._hits==0 and game.world.values.stamina(P)==0,"clear scores")
	check(restored(),"air options on reset")

func restored() -> bool:
	var vars: Dictionary = game.report.actors[P].variables
	return vars.can_air_attack and not game.air_chain_spent and vars.air_jumps_left==1 and vars.air_steps_left==2

func tick(key: StringName = &"", aim: Vector3 = Vector3.ZERO) -> Dictionary:
	if not key.is_empty(): game.queue(key)
	return game.advance(Vector3.ZERO,aim)

# The snapshot holds the next frame to execute. game.frame is the frame
# already processed, so using it here would miss the boundary by one.
func before(action: StringName, frame: int = 0) -> bool:
	for i in 130:
		var state: Dictionary = game.report.actors[P]
		if state.behavior==action and state.frame==frame and state.freeze==0: return true
		tick()
	check(false,"did not reach %s/%d"%[action,frame])
	return false

func launch(held: bool, miss: bool) -> int:
	await fresh()
	if miss:
		var away := Match.flat(game.pos(P)-game.pos(game.targets[0])).normalized()
		for i in 37: game.advance(away,Vector3.ZERO)
	game.hold_rise = true
	tick(&"rise")
	game.hold_rise = held
	var hits := []
	var peak := 0.0
	var victim_peak := 0.0
	var chased := false
	var landing_delay := 0
	for i in Match.LAUNCH_HOLD_STEPS+65:
		# Also try an explicit E follow-up on a missed launcher.
		var key := &"storm" if miss and i==22 else &""
		var report := tick(key)
		if not held and report.spatial.movement[game.targets[0]].landed and victim_peak>1.0:
			landing_delay=report.step-game.last_hit
			check(not game.can_follow and game.combo==0,"landing ends follow and expired combo")
		if game.action==&"chase": chased = true
		peak = maxf(peak,game.pos(P).y)
		victim_peak = maxf(victim_peak,game.pos(game.targets[0]).y)
		for e: Dictionary in report.events:
			if e.kind=="hit" and e.source==P: hits.append(game.action)
	var expected := [] if miss else ([&"rise",&"chase"] if held else [&"rise"])
	check(hits==expected,"launch contacts "+str(hits))
	check(chased==(held and not miss),"only confirmed hold auto-follows")
	check(peak>1.4 if chased else peak<.05,"launch height")
	check(victim_peak<.05 if miss else victim_peak>1.1,"victim lift")
	check(game.action==&"idle" and game.lift_target.is_empty(),"launch recovery")
	if not held:
		check(landing_delay>Match.LAUNCH_HOLD_STEPS,"launch has a real descent after the hold")
	print("F held=",held," miss=",miss," hits=",hits," hero_peak=",peak)
	return landing_delay

func delayed_follow(key: StringName, delay: int) -> void:
	await fresh()
	tick(&"rise")
	if not before(&"rise",12):return
	tick()
	var victim := game.lift_target
	check(victim==game.targets[0],"launcher remembers the hit target through hit stop")
	for i in delay-1:tick()
	if delay>Match.COMBO_TIME:
		check(game.can_follow and game.combo==1 and game.combo_moves.size()==1,"floating victim keeps the chain available")
	tick(key)
	if not before(&"chase",11):return
	check(game._hits==2 and game.target==victim and not game.can_follow,"tap follows original victim once")
	tick(&"attack")
	if not before(&"air1",10):return
	check(game.combo==3 and game.combo_moves.size()==3 and game.pos(victim).y>1.4,"late chase connects into aerial attack")
	print("FOLLOW key=",key," delay=",delay," hits=",game._hits)

func after_landing(key: StringName) -> void:
	await fresh()
	tick(&"rise")
	if not before(&"idle"):return
	var victim := game.targets[0]
	for i in Match.LAUNCH_HOLD_STEPS+60:
		if tick().spatial.movement[victim].landed:break
	check(game.report.spatial.movement[victim].grounded and not game.can_follow,"no follow at touchdown")
	tick(key)
	check(game.world.node_for(P)==key,"first press after landing uses the ground action")

func follow_after_recovery() -> void:
	await fresh()
	tick(&"rise")
	if not before(&"rise",23):return
	tick(&"dodge")
	check(not game.can_follow and game.lift_target==game.targets[0],"dodge retains victim without skipping recovery")
	if not before(&"dodge",13):return
	check(game.can_follow,"follow available when the dodge link opens")
	tick(&"storm")
	if not before(&"chase",11):return
	check(game._hits==2,"follow after dodge connects")
	await fresh()
	tick(&"rise")
	if not before(&"idle"):return
	var start := game.pos(P)
	var away := Match.flat(game.pos(P)-game.pos(game.targets[0])).normalized()
	for i in 15:game.advance(away,Vector3.ZERO)
	check(game.can_follow and game.pos(P).distance_to(start)>0.5,"can move before following")
	tick(&"storm")
	if not before(&"chase",11):return
	check(game._hits==2,"follow closes the gap after walking")
	await fresh(1)
	tick(&"rise")
	if not before(&"idle"):return
	var victim := game.lift_target
	check(not victim.is_empty(),"crowd launch confirmed")
	if victim.is_empty():return
	var other := game.targets[0] if victim!=game.targets[0] else game.targets[1]
	var aim := Match.flat(game.pos(other)-game.pos(P)).normalized()
	for i in 20:game.advance(aim,aim)
	check(game.target!=victim,"aim moved to another golem")
	tick(&"rise",aim)
	if not before(&"chase",10):return
	var impact := tick()
	check(game.target==victim and impact.events.any(func(e: Dictionary) -> bool:
		return e.kind=="hit" and e.actor==victim),"late follow stays with the launched golem")

func branch(delay: bool) -> void:
	await fresh()
	tick(&"attack")
	if not before(&"cut1",11): return
	tick(&"attack")
	var split := 22
	var pressed := split if delay else split-1
	if not before(&"cut2",pressed): return
	tick(&"attack")
	var chosen := game.world.node_for(P)
	check(chosen==(&"break_cut" if delay else &"cut3"),"third strike boundary")
	var confirmed := false
	for i in 32:
		for e: Dictionary in tick().events:
			if e.kind=="hit" and e.source==P and game.action==chosen: confirmed = true
	check(confirmed and game._hits==3,"third strike contacts once")
	print("GROUND input_frame=",pressed," result=",chosen)
	if delay:
		check(game.can_follow,"break cut also opens a follow while its target is airborne")
		tick(&"storm")
		if not before(&"chase",11):return
		check(game.combo==4,"follow connects without a separate launcher")

func aerial(finish: StringName) -> void:
	await fresh()
	var free_jump := finish==&"double_jump"
	if free_jump:
		tick(&"jump")
		if not before(&"jump",10): return
	else:
		game.hold_rise = true
		tick(&"rise")
		if not before(&"chase",11): return
		game.hold_rise = false
	for cut: StringName in AIR_CUTS:
		tick(&"attack")
		if not before(cut,16 if cut==&"air3" else 11): return
	check(game.air_chain_spent and not game.report.actors[P].variables.can_air_attack,"third strike spends air chain")
	check(game.can_step!=free_jump,"step requires an airborne victim")
	tick(&"attack")
	check(game.world.node_for(P)==&"air3","fourth press rejected")
	if finish!=&"fall":
		tick(&"storm" if finish==&"plunge" else &"jump")
		if not before(finish,4): return
	var vars: Dictionary = game.report.actors[P].variables
	if finish==&"fall":
		var saw_fall := false
		var locked := true
		for i in 100:
			tick(&"attack")
			if game.action==&"fall": saw_fall=true
			if game.action not in [&"air3",&"fall"]: locked=false
			if game.world.node_for(P)==&"idle": break
			if not game.air_chain_spent: locked=false
		check(locked and saw_fall and game._hits==5,"held-out third strike cannot loop even with repeated inputs")
	elif finish==&"step":
		check(vars.air_steps_left==1 and vars.air_jumps_left==1 and not game.air_chain_spent,"successful step alone resets")
		tick(&"attack")
		check(game.world.node_for(P)==&"air1","cancel step on frame four")
		if not before(&"air1",16): return
		check(game._hits==6,"reset chain hits again")
	elif free_jump:
		check(vars.air_steps_left==2 and vars.air_jumps_left==0 and game.air_chain_spent,"second jump consumes only jump")
		tick(&"attack")
		var blocked := true
		for i in 23:
			tick()
			if game.action in AIR_CUTS or not game.air_chain_spent: blocked=false
		check(blocked,"second jump cannot restart the spent chain")
	else:
		check(game.air_chain_spent and vars.air_steps_left==2,"plunge does not restore in flight")
		if not before(&"plunge",21): return
		check(game._hits==6 and game.pos(P).y<.05,"E lands and connects after third strike")
	if not before(&"idle"): return
	check(restored() and game.pos(P).y<.05,"landing restores both budgets and air attacks")
	tick(&"jump")
	if not before(&"jump",10): return
	tick(&"attack")
	check(game.world.node_for(P)==&"air1","new jump can attack")
	print("AIR after_third=",finish," hits=",game._hits," landed_and_rearmed=",restored())

func rebound(key: StringName) -> void:
	await fresh()
	var id := game.targets[0]
	game.hold_rise=true
	tick(&"rise")
	if not before(&"chase",13):return
	game.hold_rise=false
	tick(&"storm")
	if not before(&"plunge",14):return
	tick()
	check(game._hits==3 and game.pos(id).y>1.0 and game.bounced.is_empty(),"slam confirms in the air before bouncing")
	var rebounds := 0
	for i in 40:
		tick()
		if id in game.bounced:
			rebounds+=1
			check(game.report.spatial.movement[id].grounded and not game.can_follow,"floor contact triggers rebound, not a ground chase")
		if game.can_follow:break
	check(rebounds==1 and game._hits==3 and game.action==&"plunge","one bounce without additional damage before recovery ends")
	check(game.can_follow and game.lift_target==id and game.report.spatial.movement[P].grounded and game._airborne(id),"same victim opens a grounded follow")
	if key.is_empty():
		var peak := 0.0
		for i in 135:
			tick()
			peak=maxf(peak,game.pos(id).y)
			rebounds+=game.bounced.size()
		check(peak>1.35 and peak<1.85 and rebounds==1,"bounded lift, no perpetual bouncing")
		check(not game.can_follow and not game._airborne(id) and game._hits==3,"rebound ends on landing")
		return
	if key==&"storm":
		for i in 89:tick()
		check(game.action==&"idle" and game.can_follow and game.space.bodies[id].velocity.y<0,"rebound can be chased on descent")
	tick(key)
	if not before(&"chase",12):return
	check(game.combo==4 and game.lift_target==id,"relaunch connects with "+str(key))
	tick(&"attack")
	if not before(&"air1",12):return
	check(game.combo==5 and game._hits==5,"air combos resume after a successful slam and chase")

func ground_slam(miss: bool, lethal: bool) -> void:
	await fresh()
	var id := game.targets[0]
	if miss:game.space.teleport(id,Vector3(-5,.01,4))
	if lethal:game.world.values.commit(id,0,1-game.target_health)
	tick(&"jump")
	if not before(&"jump",10):return
	tick(&"storm")
	if not before(&"plunge",14):return
	var rebounds := 0
	var offered := false
	for i in 48:
		tick()
		rebounds+=game.bounced.size()
		offered=offered or game.can_follow
	check(game._hits==(0 if miss else 1),"ground slam hit count")
	check(game._live(id)!=lethal and rebounds==(0 if miss or lethal else 1),"ground impact bounces only surviving contacts")
	check(offered==(not miss and not lethal),"misses and lethal slams cannot be chased")

func counter_follow(layout: String, delay: int, follow: StringName = &"attack") -> void:
	game.lineup=layout!="spar"
	game.reset(2)
	await physics_frame
	var victim := game.targets[0]
	if layout not in ["line","spar"]:
		# Park the other two outside the path of a lone returning golem.
		game.space.teleport(game.targets[1],Vector3(-3,.01,4))
		game.space.teleport(game.targets[2],Vector3(-3,.01,-4))
	if layout=="near":
		game.space.teleport(P,Vector3(2.18,.01,-1),Vector3.RIGHT)
		game.space.teleport(victim,Vector3(3.88,.01,-1),Vector3.LEFT)
	elif layout=="far":
		game.space.teleport(P,Vector3(0,.01,1.7),Vector3.FORWARD)
		game.space.teleport(victim,Vector3(0,.01,0),Vector3.BACK)
	var name := "%s/%s/%d"%[layout,follow,delay]
	var wall := -1
	var hits: Array[StringName] = []
	var origin := Vector3.ZERO
	var axis := Vector3.ZERO
	var nearest := INF
	var peak := 0.
	var arc: Array[Vector3] = []
	var launch := -1
	for t in range(1,265):
		var key := &""
		if t==79:key=&"guard"
		if t==121:key=&"attack"
		if wall>0 and delay>=0 and t==wall+delay+1:
			if follow!=&"attack":check(game.can_follow,"air route open "+name)
			key=follow
		elif game.action in [&"cut1",&"cut2"] and game.frame==11:
			key=&"attack"
		var report := tick(key)
		for impact in game.push.impacts:
			if impact.kind==&"wall" and wall<0:wall=t
			if wall>0 and impact.target==victim and launch<0:launch=t
		if delay<0 and launch>=0 and t-launch<=28:
			arc.append(game.pos(victim))
			check(report.spatial.movement[victim].landed==(t-launch==28),"lands on flight step 28 "+name)
		for e in report.events:
			if e.kind!="hit" or e.actor!=victim:continue
			hits.append(game.action)
			if game.action==&"counter":
				origin=game.pos(P)
				axis=game.face
		if wall>0 and hits.size()==1:
			var gap := Match.flat(game.pos(victim)-origin)
			nearest=minf(nearest,gap.dot(axis))
			peak=maxf(peak,game.pos(victim).y)
		if delay<0 and wall>0 and t==wall+56:break
		if hits.size()==4 or hits.has(&"chase"):break
	check(wall>0 and nearest>.85,"rebound stays in front "+name)
	if delay<0:
		var distance := Match.flat(game.pos(victim)-origin).length()
		check(hits==[&"counter"] and absf(distance-1.4)<.12 and peak>1.15 and peak<1.35,"high rebound settles in sword reach "+name)
		check(arc.size()==29,"full arc "+name)
		if arc.size()==29:
			for i in range(1,28):
				var u := i/28.
				var expected := arc[0].lerp(arc[28],u)+Vector3.UP*(4.*1.27*u*(1.-u))
				check(arc[i].distance_to(expected)<.025,"constant horizontal speed and gravity "+name+" step "+str(i))
		print("RETURN ",layout," gap=",snappedf(distance,.01)," height=",snappedf(peak,.01)," flight=",arc.size()-1)
	elif follow==&"attack":
		check(hits==[&"counter",&"cut1",&"cut2",&"cut3"] and game.combo>=4,"neutral three-hit follow on original victim "+name)
	else:
		check(hits==[&"counter",&"chase"],"chase meets returning victim "+name)

func showcase(mode: int) -> void:
	await fresh(mode)
	var route := Route.new()
	var hits := []
	var peak := 0.0
	var heights: Array[float] = []
	var target_heights: Array[float] = []
	var pinned: StringName
	var stable := true
	var clean := true
	var step_count := 0
	for i in 750:
		var key := route.tick(game)
		# Aim away from the victim once launched to challenge nearest-target selection.
		var aim := Vector3.ZERO
		if mode==1 and not pinned.is_empty() and game.action in Match.AIR:
			var other := game.targets[3] if pinned!=game.targets[3] else game.targets[0]
			aim = Match.flat(game.pos(other)-game.pos(P)).normalized()
		var report := tick(key,aim)
		peak = maxf(peak,game.pos(P).y)
		if game.action==&"step" and game.frame==0: step_count += 1
		if game.action in Match.AIR and not pinned.is_empty():
			if game.target!=pinned or game.lift_target!=pinned: stable = false
		if not game.space.faults.is_empty(): clean=false
		for e: Dictionary in report.events:
			if e.kind!="hit": continue
			if e.source!=P or e.damage<=0 or e.actor not in game.targets: clean=false
			if game.action==&"rise": pinned=game.lift_target
			if game.action==&"chase" or game.action in AIR_CUTS:
				if e.actor!=pinned: stable=false
				heights.append(game.pos(P).y)
				target_heights.append(game.pos(e.actor).y)
			hits.append(game.action)
		if route.complete: break
	check(route.complete and route.failure.is_empty(),"route completion")
	check(clean and hits.size()==game._hits,"real contact count")
	check(not pinned.is_empty() and stable,"same victim through chase and both air chains")
	check(step_count==1 and heights.size()==7,"chase and two full air chains")
	if heights.size()==7:
		check(heights.min()>1.45 and heights.max()-heights.min()<.22 and peak<2.14,"no accumulated air lift")
		check(target_heights.min()>1.4 and target_heights.max()<2.1,"victim remains in the same height band")
	check(game.pos(P).y<.05 and game.action==&"idle" and restored(),"route returns to ground")
	if mode==0:
		var expected := SINGLE.duplicate()
		expected.append(&"final")
		check(hits==expected and game.alive()==0,"every single-target strike connects in order")
		check(game.world.values.stamina(P)==0,"finisher spent charge")
	print("ROUTE mode=",mode," target=",pinned," hits=",hits.size(),
		" air_heights=",heights," peak=",peak," stable=",stable)

func _run() -> void:
	root.add_child(game)
	await physics_frame
	var landing_delay := await launch(false,false)
	await launch(true,false)
	await launch(true,true)
	for key: StringName in [&"rise",&"storm"]:
		for delay in [1,30,46,47,72,120,180,181,landing_delay]:
			await delayed_follow(key,delay)
		await after_landing(key)
	await follow_after_recovery()
	for delay: bool in [false,true]: await branch(delay)
	for finish: StringName in [&"fall",&"step",&"double_jump",&"plunge"]: await aerial(finish)
	for key: StringName in [&"rise",&"storm",&""]:await rebound(key)
	await ground_slam(false,false)
	await ground_slam(true,false)
	await ground_slam(false,true)
	for layout: String in ["solo","line","spar","near","far"]:
		for delay in [-1,0,8,17,30]:await counter_follow(layout,delay)
		await counter_follow(layout,20,&"rise")
		# Last airborne press. In the line, the impulse reaches the first golem two steps later.
		await counter_follow(layout,29 if layout=="line" else 27,&"storm")
		var first := {"solo":1,"spar":1,"line":3,"far":8,"near":11}
		await counter_follow(layout,first[layout],&"storm")
	for mode in [0,1]: await showcase(mode)
	print("FLOW checks=",checks," failures=",failures)
	game.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)

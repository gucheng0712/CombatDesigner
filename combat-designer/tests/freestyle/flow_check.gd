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
	check(not game.hold_rise and not game.can_step and game.lift_target.is_empty(),"clear target and hold")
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

func launch(held: bool, miss: bool) -> void:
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
	for i in 115:
		# Also try an explicit E follow-up on a missed launcher.
		var key := &"storm" if miss and i==22 else &""
		var report := tick(key)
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
	print("F held=",held," miss=",miss," hits=",hits," hero_peak=",peak)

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
	await launch(false,false)
	await launch(true,false)
	await launch(true,true)
	for delay: bool in [false,true]: await branch(delay)
	for finish: StringName in [&"fall",&"step",&"double_jump",&"plunge"]: await aerial(finish)
	for mode in [0,1]: await showcase(mode)
	print("FLOW checks=",checks," failures=",failures)
	game.queue_free()
	await process_frame
	quit(0 if failures==0 else 1)

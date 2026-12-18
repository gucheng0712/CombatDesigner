extends "res://tests/phase11/mage_duel.gd"
## Three separate takes in the shipping arena. No actor or AI state writes.
## The first two differ by five steps of guard timing; neither presses X.
func _run() -> void:
	movie=OS.get_cmdline_user_args().has("--movie")
	trial=Entry.instantiate()
	root.add_child(trial)
	trial.set_physics_process(false)
	await physics_frame
	await physics_frame
	_tap(KEY_K)
	_tap(KEY_B)
	await physics_frame
	for take in 3:
		if take>0:_tap(KEY_R)
		print("TAKE ",take," START ",Engine.get_physics_frames())
		await _run_take(take)
	if not movie:await _training_prompts()
	print("MAGE_RESPONSE checks=",checks," failures=",failures)
	trial.queue_free()
	await process_frame
	quit(1 if failures else 0)

func _run_take(take: int) -> void:
	var g:=trial.game
	var guard:=68 if take==0 else 73
	var perfect:=take!=0
	var saw_block:=false
	var saw_action:=false
	var saw_bolt:=false
	var distance:=0.
	var side:=Vector3.ZERO
	var entry:=Vector3.ZERO
	var wall:=false
	var dealt_break:=false
	var steps:=478 if take==2 else 107
	for step in range(1,steps+1):
		if movie:await physics_frame
		if take<2:
			if step==guard:_tap(KEY_F)
		else:
			var press: StringName=Pilot.TAPS.get(step,&"")
			if press in [&"light",&"heavy"]:
				button(press==&"light",true)
				button(press==&"light",false)
			elif not press.is_empty():_tap(CONTROL[press])
		tick()
		if movie and not DisplayServer.window_can_draw():RenderingServer.force_draw(false,1./60.)
		if g.action==&"whorl" and g.frame==0:
			entry=g.pos(P)
			side=g.face.cross(Vector3.UP)
		if g.action==&"whorl":distance=maxf(distance,absf(side.dot(g.pos(P)-entry)))
		if g.push.in_rebound(E):wall=true
		if wall and g.action==&"weight" and step<202:saw_action=true
		if not dealt_break and g.mage.slots==[&"earth"] and g.mage.stunned(E):
			dealt_break=true
			check(trial.hud._stagger_label(E)=="失衡","broken posture is distinct from parry stagger")
		if take==2 and step in [144,260]:
			check(g.mage.release_end>step and not g.mage.slots.is_empty() and trial.hud.MageHud.can_release(g)==(step==144),
				"highlight E during spear recovery but not during infusion")
		for event: Dictionary in g.report.events:
			if event.kind=="block":
				saw_block=true
				check(g.is_parry(E)==perfect,"guard response matches input time")
				check(g.duel.previous==(&"parry" if perfect else &"block"),"AI exchange agrees")
				var impulse:=trial.impact_camera._active
				check(impulse!=null and is_equal_approx(impulse.strength,.75 if perfect else .20),"camera agrees")
				check(g.mage.slots.is_empty() and g.parried.has(E)==perfect,"only a perfect ward staggers, no free seal")
			if event.kind=="hit" and event.id==&"bolt_fire":saw_bolt=true
			if event.kind in ["hit","block"]:
				print("CONTACT ",step," ",event.id," / ",g.mage.slots)
		if step==90 and take<2:
			check((g.world.node_for(E)==&"stagger")==perfect,"perfect ward leaves the attacker staggered before X")
			check(g.mage.qte==(&"riposte" if perfect else &""),"X is optional and requires a perfect ward")
			check(g.mage.victim(E).posture==(70 if perfect else 100),"posture only on a perfect ward")
			check(g.mage.posture==(100 if perfect else 76),"ordinary ward spends posture")
			if perfect:check(trial.hud._stagger_label(E)=="硬直" and g.mage.execute_target.is_empty(),"parry alone does not offer execution")
	check(saw_block,"one opening punch")
	if take==2:
		check(distance>.65,"dodge follow-up crosses the original attack line")
		check(saw_bolt and wall and saw_action,"fire rebounds and the next thrust meets the returning golem")
		check(dealt_break,"two heavies break posture and earn one earth")
	else:
		check(g.world.values.health(E)==450,"ward alone cannot deal counter damage")

func _training_prompts() -> void:
	var g:=trial.game
	_tap(KEY_B)
	_tap(KEY_T)
	var id:=g.targets[0]
	var impact:=g.FOE.graph.node_for(&"cut1").definition.attack_for(&"cut1_42").start_frame
	for cue in ["F 格挡","F 弹反","右键弹反","2  替身术"]:
		if cue=="F 弹反":_tap(KEY_R)
		if cue in ["右键弹反","2  替身术"]:_tap(KEY_J)
		await physics_frame
		var pressed:=false
		for i in 110:
			var enemy: Dictionary=g.report.actors[id]
			if not pressed and enemy.behavior==&"cut1" and trial.hud._training_prompt(impact-enemy.frame)==cue:
				pressed=true
				if g.mage:_tap(KEY_F)
				elif g.is_assassin():_tap(KEY_2)
				else:
					button(false,true)
					button(false,false)
			tick()
		check(pressed and g.world.values.health(P)==100,"first visible cue works: "+cue)
		if cue.ends_with("弹反"):
			check(g.world.node_for(id)==&"stagger" and trial.hud._stagger_label(id)=="硬直","parry stagger: "+cue)
		elif cue=="F 格挡":
			check(g.mage.posture==76 and g.world.node_for(id)!=&"stagger","early F is a block")

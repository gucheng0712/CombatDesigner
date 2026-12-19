extends "check_ai.gd"
## Exercise real graphs, steering, release ownership, phase gating and
## posture. Only starting HP, prior posture and the test opener are seeded.
const W := &"warden"
const LEAD := &"captain"


func boss_at(health := 1000, move := &"", role := Game.BLADE) -> void:
	await fresh(Game.BOSS,role,W)
	g.encounter.first_move = move
	g.world.values.commit(W,0,health - 1000)
	g.report = g.world.snapshot()


func squad() -> void:
	await fresh(Game.SQUAD)
	check(g.targets == [A,C,LEAD] and g.world.values.health(LEAD) == 300,"three stable instances")
	check(Court.problem(Court.CAPTAIN).is_empty() and Court.CAPTAIN.validation_errors().is_empty(),"captain graph")
	g.switch_target(1)
	check(g.manual_target == C,"select back row")
	g.switch_target(1)
	check(g.manual_target == LEAD,"select captain")
	g.switch_target(0)
	check(g.manual_target.is_empty(),"release manual target")
	var max_warnings := 0
	for i in 180:
		g.advance(Vector3.ZERO,Vector3.ZERO)
		max_warnings = maxi(max_warnings,g.encounter.cues.size())
	var hits := events(&"exchange",&"hit")
	check(max_warnings == 2,"overlapping tells capped at two")
	check(hits.size() == 3 and hits[0].actor == A and hits[1].actor == C and hits[2].actor == LEAD,
			"all three get distinct turns")
	for move: StringName in Game.Duel.LOCK_LEAD:
		await fresh(Game.SQUAD,Game.BLADE,LEAD)
		g.encounter.first_move = move
		for i in 100:
			g.advance(Vector3.ZERO,Vector3.ZERO)
			if g.encounter.cues.has(LEAD):break
		check(g.encounter.cues.has(LEAD) and g.encounter.cues[LEAD].move == move,
				"captain opens with %s" % move)
		if move == &"leap":
			run_to(g._step+37)
			check(g.pos(LEAD).y > 1.,"leap moves the physical body")
		if move == &"flurry":
			run_to(g._step+59)
			var strikes := events(&"exchange",&"hit")
			check(strikes.size() >= 2 and strikes[0].segment == &"flurry_left" and
					strikes[1].segment == &"flurry_right","two strikes attributed to one captain execution")
		if move == &"sweep":
			g.push.launch(LEAD,Vector3.RIGHT,g.pos(P),g.LIMIT,true,func(_id):return true)
			run_to(g._step+1)
			check(g.world.node_for(LEAD) == &"hurt" and not g.encounter.cues.has(LEAD),"body transfer interrupts sweeping captain")


func phase_one() -> void:
	await boss_at()
	check(Court.problem(Court.WARDEN).is_empty() and Court.WARDEN.validation_errors().is_empty(),"warden graph")
	run_to(19)
	var c: Dictionary = g.encounter.cues[W]
	check(c.locked and c.first == 30 and c.end == 36 and c.stop.distance_to(g.pos(P)) > 1.39,
			"shoulder locks direction and stop point before movement")
	run_to(23)
	g.queue(&"guard")
	run_to(35)
	check(g.world.values.health(P) == 100 and g.world.node_for(W) == &"stagger" and
			g.boss.posture < 100 and g.counter_target == W,"reading shoulder gives pressure and counter")
	await boss_at(1000,&"ram",Game.SHADOW)
	run_to(24)
	g.queue(&"substitute")
	run_to(38)
	check(g.assassin.hidden and g.world.values.health(P) == 100 and g.boss.posture < 100,"shoulder substitution")
	await boss_at(1000,&"bell")
	run_to(49)
	check(g.world.skills.live.size() == 1 and g.encounter.echo.is_empty(),"no echo during phase one")
	run_to(54)
	check(g.world.values.health(P) == 84 and g.world.skills.live.is_empty(),"single fixed circle")
	await boss_at(1000,&"crush")
	for i in 100:
		g.advance(Vector3.ZERO,Vector3.ZERO)
		if g.encounter.cues.has(W):break
	var start := g._step
	run_to(start+31)
	check(not g.boss.armored(),"heavy attack vulnerable before frame 32")
	run_to(start+32)
	check(g.boss.armored(),"heavy armour at frame 32")
	run_to(start+47)
	g.queue(&"guard")
	run_to(start+56)
	check(g.world.values.health(P) == 78,"ordinary guard cannot stop overhead")
	await boss_at(1000,&"sweep")
	for i in 100:
		g.advance(Vector3.ZERO,Vector3.ZERO)
		if g.encounter.cues.has(W):break
	c = g.encounter.cues[W]
	check(c.yaw_arc > 180. and c.first == 38 and c.end == 47,"sweep arc and timing read from Timeline")
	run_to(g._step+33)
	g.queue(&"guard")
	run_to(g._step+20)
	check(g.world.node_for(W) == &"stagger" and g.world.values.health(P) == 100,"sweep parry")


func crossing() -> void:
	await boss_at(501)
	run_to(24)
	g.world.values.commit(W,0,-1)
	run_to(36)
	check(g.encounter.phase == 1 and g.world.node_for(W) == &"ram","threshold does not cut a committed attack")
	run_to(70)
	check(g.encounter.phase == 2 and g.world.values.health(W) == 500 and
			events(&"decision",&"phase_change").size() == 1,"one transition preserving health")
	await boss_at(501)
	g.boss.damage(100,&"fixture")
	g.world.values.commit(W,0,-1)
	run_to(125)
	check(g.encounter.phase == 1 and g.boss.broken(),"defer phase throughout broken posture")
	run_to(145)
	check(g.encounter.phase == 2 and g.world.values.health(P) == 100,"phase after recovery, no transition hit")
	await boss_at(501)
	run_to(15)
	g.world.values.commit(W,0,-501)
	run_to(16)
	check(g.outcome() == &"win" and g.encounter.phase_at == -1,"death beats threshold")


func lead_echo(pre_damage: int) -> void:
	await boss_at(500)
	if pre_damage:g.boss.damage(pre_damage,&"fixture")
	run_to(36)
	check(g.encounter.phase_at == 1 and g.encounter.phase == 2 and g.encounter.cues.is_empty(),
			"phase animation before first bell")
	run_to(66)
	var mark: Vector3 = g.encounter.cues[W].point
	var opener: int = g.encounter.cues[W].start
	check(g.encounter.cues[W].locked and g.encounter.cues[W].move == &"bell","phase two opens with bell")
	run_to(84,Vector3.LEFT)
	run_to(85)
	check(g.encounter.echo.point == mark and g.encounter.echo.due == 182 and
			g.world.skills.live.size() == 2,"distinct delayed entity")
	var echo_id: int = g.encounter.echo.entity
	run_to(125)
	check(g.encounter.cues[W].move == &"ram" and g.encounter.cues[W].locked and
			g.encounter.cues[W].stop.distance_to(mark) < 1.3,"player lures locked shoulder into old mark")
	g.queue(&"dodge")
	run_to(136,Vector3.BACK)
	run_to(181)
	check(g.world.values.health(P) == 100 and g.boss.posture == 100-pre_damage and
			g.pos(W).distance_to(mark) < 1.3,"no early damage, position determined by shoulder path")
	run_to(182)
	check(g.world.values.health(P) == 100 and g.boss.posture == maxi(0,50-pre_damage)
			and g.boss.broken() == (pre_damage >= 50),"echo reduces exactly 50 posture, no player contact")
	var rows := events(&"exchange",&"echo_break")
	check(rows.size() == 1 and rows[0].source == &"bell" and rows[0].track == &"emit_echo" and
			rows[0].entity == echo_id and rows[0].world_step == 182,"echo traced to original spawn")
	run_to(190)
	check(g.encounter.echo.is_empty() and g.world.skills.live.is_empty() and
			events(&"exchange",&"echo_break").size() == 1 and g.world.values.health(W) == 500,"single self impact without HP loss")
	if pre_damage > 0:
		# Walk back into melee during the break. At this distance the
		# normal shoulder follow-up is a sweep, not another ground mark.
		run_to(210)
		run_to(230,g.pos(P).direction_to(g.pos(W)))
		check(g.pos(P).distance_to(g.pos(W)) < 2.6 and g.boss.broken(),"pressure the broken warden at close range")
		for i in 150:
			g.advance(Vector3.ZERO,Vector3.ZERO)
			if g.encounter.cues.has(W):break
		var start := g._step
		check(g.encounter.cues.get(W,{}).get("move") == &"bell" and start < g.boss.recovery_end
				and start >= opener + Court.BELL_COOLDOWN,"on recovery, mark the melee player when cooldown permits")
		run_to(start+48)
		check(g.encounter.echo.get("due") == start+49+96,"second bell keeps release and echo timing")
		run_to(start+145)
		check(g.encounter.echo.is_empty() and events(&"entity",&"hit").size() == 2,
				"stationary player still has to leave the second mark")
		run_to(start+180)
		check(g.encounter.cues.get(W,{}).get("move") == &"sweep","resume a blockable attack after the repeat")


func echo_edges() -> void:
	await boss_at(500)
	run_to(120)
	var opener: int = g.encounter.phase_at + Court.CHANGE_STEPS
	g.boss.damage(100,&"fixture")
	run_to(205)
	run_to(238,g.pos(P).direction_to(g.pos(W)))
	for i in 42:
		g.advance(Vector3.ZERO,Vector3.ZERO)
		if g.encounter.cues.has(W):break
	check(g.encounter.cues.get(W,{}).get("move") == &"sweep" and g._step < g.boss.recovery_end
			and g._step < opener + Court.BELL_COOLDOWN,
			"early shoulder break cannot bypass bell cooldown")
	await boss_at(500)
	run_to(182)
	var hits := events(&"entity",&"hit")
	check(hits.size() == 2 and hits[0].skill == &"bell_drop" and hits[1].skill == &"bell_echo"
			and hits[1].world_step - hits[0].world_step == 96,"stationary player hit by both independent attacks")
	check(g.boss.posture == 100 and not g.boss.broken(),"boss outside ring at default shoulder stop")
	await boss_at(500)
	run_to(62)
	g.queue(&"pull")
	run_to(91)
	check(g.world.values.health(W) < 500 and g.world.skills.serial == 0 and
			g.encounter.echo.is_empty(),"interrupt before first release cancels both")
	await boss_at(500)
	run_to(90)
	g.boss.damage(100,&"fixture")
	run_to(182)
	check(g.world.values.health(P) == 66 and events(&"entity",&"hit").size() == 2,
			"break after release cancels shoulder but leaves the echo")
	await boss_at(500)
	run_to(86)
	g.world.values.commit(W,0,-500)
	run_to(87)
	check(g.encounter.echo.is_empty() and g.world.skills.live.is_empty() and g.outcome() == &"win","defeat retires pending echo")
	await boss_at(500)
	run_to(91)
	await boss_at()
	check(g.boss.posture == 100 and g.encounter.phase == 1 and g.encounter.phase_at == -1 and
			g.encounter.echo.is_empty() and g.world.skills.live.is_empty(),"restart during echo clears the phase")


func _run() -> void:
	root.add_child(g)
	await physics_frame
	await squad()
	await phase_one()
	await crossing()
	await lead_echo(0)
	await lead_echo(50)
	await echo_edges()
	g.free()
	print("P12 BOSS checks=",checks," failures=",failures)
	quit(1 if failures else 0)

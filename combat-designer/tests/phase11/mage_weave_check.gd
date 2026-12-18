extends "mage_check.gd"
## mage_check enumerates all 56 recipes. Exercise a signature effect of each
## spell here, including effects that outlive the contact that applied them.

func _test() -> void:
	g=Match.new()
	root.add_child(g)
	await physics_frame
	await physics_frame
	g.loadout=Match.MAGE
	_formation_boundary()
	_delayed_effects()
	_fields()
	_motion()
	_targeting()
	print("MAGE_WEAVE checks=",checks," failures=",failures)
	g.queue_free()
	await process_frame
	quit(1 if failures else 0)

func _weave(recipe: String,title: String,contacts:=1) -> void:
	for label in recipe:
		m.slots.append(Spell.TYPES[Spell.LABELS.find(label)])
	step(&"weave")
	wait_for(44)
	expect(m.field.title==title and m.slots.is_empty(),title+" formed")
	expect(hits(&"weave")==contacts and m.release_end==0,title+" direct contacts only")

func _formation_boundary() -> void:
	fresh()
	m.slots.assign(FULL.slice(0,4))
	step(&"weave")
	expect(g.action==&"idle" and m.slots==FULL.slice(0,4),"four runes cannot start weaving")
	# Ram hits at step 25. Starting on step 1 forms at 24, but starting
	# one tick later takes the hit before the form event can settle.
	fresh(Match.DUEL,&"ram")
	_weave("土土土土土","岩垒阵")
	expect(m.formed_step==24 and g.world.values.health(P)==95,"formed armour reduces the ram and keeps the strike")
	fresh(Match.DUEL,&"ram")
	wait_for(1)
	m.slots.assign(FULL)
	step(&"weave")
	wait_for(43)
	expect(g.world.values.health(P)==88 and m.formed_step<0 and m.slots==FULL and hits(&"weave")==0,
		"same-tick interruption preserves the recipe without a free field")

func _delayed_effects() -> void:
	fresh()
	_weave("火火水土土","蒸压炉印")
	var state:=m.victim(g.target)
	var initial: int=state.posture
	wait_for(g.last_hit+44-g._step)
	expect(state.posture==initial,"furnace waits 45 steps")
	step()
	expect(state.posture<initial and hits(&"weave")==1 and m.release_end==0,"delayed pressure grants no contact")
	fresh()
	_weave("火火土土土","熔岩断带")
	state=m.victim(g.target)
	initial=state.posture
	wait_for(30)
	expect(state.posture<initial,"lava ticks inside the field")
	initial=state.posture
	g.space.teleport(g.target,Vector3(5,.008,5),Vector3.LEFT)
	wait_for(30)
	expect(state.posture==initial and m.release_end==0,"lava stops outside")
	fresh()
	_weave("水水风风风","冰晶脆化")
	state=m.victim(g.target)
	initial=state.posture
	idle()
	route("L")
	var after: int=state.posture
	route("L")
	expect(hits(&"point")==2 and initial-after>after-state.posture and after>state.posture,
		"only the first spear hit receives the brittle bonus")

func _fields() -> void:
	fresh()
	g.world.values.commit(P,0,-20)
	m.gray=5
	_weave("水水水水水","回流阵")
	expect(g.world.values.health(P)==83 and m.gray==2 and m.victim(g.target).recover>g.last_hit+108,
		"water heals inside and delays enemy posture recovery")
	g.space.teleport(P,Vector3(5,.008,5),Vector3.LEFT)
	wait_for(20)
	expect(m.gray==2,"no healing after leaving the field")
	g.space.teleport(P,m.field_center,Vector3.LEFT)
	wait_for(40)
	expect(m.gray==0 and g.world.values.health(P)==85,"healing is capped by recoverable HP")
	for test in [["火火火水水","蒸汽帷幕",.55],["水水土土土","泥沼域",.26],
			["火火水风风","沸流长廊",.55],["水水土土风","回潮壁垒",.68]]:
		fresh()
		var start:=g.pos(P)
		_weave(test[0],test[1])
		if test[1]=="沸流长廊":expect(g.pos(P).distance_to(start)>2.,"corridor carries the caster")
		expect(is_equal_approx(m.enemy_motion(g.target,Vector3.RIGHT).x,test[2]),test[1]+" slows inside")
		g.space.teleport(g.target,Vector3(5,.008,5),Vector3.LEFT)
		expect(m.enemy_motion(g.target,Vector3.RIGHT)==Vector3.RIGHT,test[1]+" full speed outside")
		g.space.teleport(P,Vector3(4,.008,5),Vector3.RIGHT)
		expect((m.enemy_motion(g.target,Vector3.RIGHT).x<1.)==(test[1]=="回潮壁垒"),
			test[1]+" only the bulwark follows the caster")

func _motion() -> void:
	fresh()
	var start:=g.pos(P)
	_weave("风风风风风","风行廊")
	expect(g.pos(P).distance_to(start)>3. and m._gap(g.target)<2.,"wind passes through the target")
	fresh()
	_weave("土土土风风","升岩风柱")
	expect(g._airborne(g.target) and m.qte==&"ascend","column opens the airborne follow-up")
	fresh()
	g.world.values.commit(P,0,-20)
	m.gray=10
	m.posture=40
	m._recover_at=200
	_weave("火水土风水","四相归衡阵")
	expect(g.world.values.health(P)==86 and m.posture==58 and m._gap(g.target)>2.8,
		"balance restores limited HP and posture and pushes away")

func _targeting() -> void:
	# Keep one enemy ahead and one behind the caster in range of every spell.
	for test in [["火火火火火","炎枪阵",1],["火火风风风","爆风冲击",1],
			["火火土土风","崩岩风轮",2],["火水土风水","四相归衡阵",2],
			["火火水土土","蒸压炉印",1],["风风风水水","冰晶脆化",1]]:
		fresh(1)
		g.space.teleport(P,Vector3(0,.008,0),Vector3.RIGHT)
		for i in g.targets.size():
			g.space.teleport(g.targets[i],Vector3(5,.008,i-4),Vector3.LEFT)
		var front:=g.targets[0]
		var rear:=g.targets[1]
		g.space.teleport(front,Vector3(1.3,.008,0),Vector3.LEFT)
		g.space.teleport(rear,Vector3(-2,.008,0),Vector3.RIGHT)
		if test[1] in ["蒸压炉印","冰晶脆化"]:
			g.training.infinite_golem_health=false
			g.world.values.commit(front,0,5-g.world.values.health(front))
		_weave(test[0],test[1],test[2])
		match test[1]:
			"蒸压炉印","冰晶脆化":
				expect(not g._live(front) and g.world.values.health(rear)==g.target_health,
					test[1]+" cannot retarget on kill during the active frames")
			"炎枪阵":
				expect(not records.is_empty() and records[0].actor==front and records[0].damage==80,"front fire burst")
			"爆风冲击":
				expect(m._gap(front)>1.8 and is_equal_approx(m._gap(rear),2.),"forward push excludes rear target")
			_:
				expect(m._gap(front)>1.8 and m._gap(rear)>2.5,test[1]+" pushes both targets away")

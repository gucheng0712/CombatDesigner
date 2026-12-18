extends "res://tests/phase11/mage_check.gd"
## Grounded spear movement and defensive cancels in the live 60 Hz match.
## Directions are sampled on a single input tick, including during hit stop.

func _test() -> void:
	g=Match.new()
	root.add_child(g)
	await physics_frame
	await physics_frame
	g.loadout=Match.MAGE
	_footwork()
	_ward_links()
	_riposte()
	_whorl()
	_limits()
	print("MAGE_GROUND checks=",checks," failures=",failures)
	g.queue_free()
	await process_frame
	quit(1 if failures else 0)

func _attack(key: StringName,move: StringName,heading:=Vector3.ZERO) -> void:
	var prior:=hits(move)
	step(key,heading)
	for i in 34:
		if hits(move)>prior:break
		step()
	expect(hits(move)==prior+1 and g.action==move,"confirmed "+String(move))

func _footwork() -> void:
	# Repeat the same jab with only the sampled direction changed.
	var gaps: Array[float]=[]
	for heading: Vector3 in [Vector3.RIGHT,Vector3.ZERO,Vector3.LEFT,Vector3.BACK]:
		fresh()
		g.space.teleport(P,Vector3(0,.008,2),Vector3.RIGHT)
		g.space.teleport(g.target,Vector3(1.72,.008,2),Vector3.LEFT)
		_attack(&"light",&"point",heading)
		gaps.append(m._gap(g.target))
		if heading==Vector3.BACK:
			expect(g.pos(P).z>2.6 and g.face.dot(g.pos(P).direction_to(g.pos(g.target)))>.98,
				"lateral jab faces its target")
	expect(gaps[0]+.2<gaps[1] and gaps[1]+.4<gaps[2],"press in, neutral and retreat all reach distinct ranges")

	fresh()
	_attack(&"light",&"point")
	_attack(&"light",&"arc")
	_attack(&"light",&"reel")
	var contact:=g.pos(P)
	var line:=g.face
	wait_for(8)
	expect((contact-g.pos(P)).dot(line)>.3,"reel recovers on the rear foot")

	fresh()
	_attack(&"heavy",&"weight")
	var front:=g.pos(P)
	var axis:=g.face
	_attack(&"light",&"tide")
	var back:=g.pos(P)
	_attack(&"light",&"flow")
	var retreat:=(front-back).dot(axis)
	var thrust:=(g.pos(P)-back).dot(axis)
	expect(retreat>.48 and thrust>.68 and m.slots==[&"water"],"tide hits while withdrawn, flow closes for one water")
	print("GROUND jab=",gaps," tide=%.2fm flow=%.2fm"%[retreat,thrust])

	fresh()
	_attack(&"light",&"point")
	_attack(&"light",&"arc")
	var at:=g.pos(P)
	step(&"heavy",g.face)
	var load:=0.
	for i in 30:
		load=maxf(load,(at-g.pos(P)).dot(g.face))
		if hits(&"flare")>0:break
		step()
	expect(load>.43 and (g.pos(P)-at).dot(g.face)>.25,"flare loads the rear foot before thrusting")
	var target:=g.pos(g.target)
	wait_for(22)
	expect(hits(&"flare")==1 and m.slots==[&"fire"] and target.distance_to(g.pos(g.target))>.8,
		"forward flare drives back the victim and grants one fire")

func _ward_links() -> void:
	var lights: Array[StringName]=[&"point",&"arc",&"reel"]
	for index in lights.size():
		for miss: bool in [false,true]:
			fresh()
			if miss:g.space.teleport(g.target,Vector3(6.,.008,5.),Vector3.LEFT)
			for i in index+1:
				step(&"light")
				for j in 22:
					if g.action==lights[i] and g.frame>=7:break
					step()
				expect(g.action==lights[i] and hits(lights[i])==(0 if miss else 1),"prepare "+String(lights[i]))
			var link:=g.config.graph.node_for(g.action).definition.find_window(&"link")
			step(&"ward")
			for j in 12:
				if g.action!=lights[index] or g.frame>=link.start_frame:break
				step()
			expect(g.action==lights[index] and g.frame==link.start_frame,"F respects the link start")
			step()
			if miss:
				wait_for(6)
				expect(g.action==lights[index] and not m.ward_spent,"miss cannot cancel into F")
			else:
				expect(g.action==&"ward" and g.frame==0,"confirmed light cancels into F")
	# A buffered cancel can stop an actual approaching fist.
	fresh(Match.DUEL,&"ram")
	wait_for(10)
	_attack(&"light",&"point")
	step(&"ward")
	wait_for(10)
	expect(m.perfect_step>0 and m.qte==&"riposte" and g.world.values.health(P)==100,
		"jab into F deflects ram")

func _parry() -> void:
	fresh(Match.DUEL,&"ram")
	wait_for(20)
	step(&"ward")
	wait_for(7)
	expect(m.qte==&"riposte" and g.world.values.health(E)==450,"F grants a choice without automatic damage")

func _riposte() -> void:
	_parry()
	_attack(&"qte",&"riposte",Vector3.RIGHT)
	expect(m.counter_link() and not g._airborne(P) and g.space.bodies[E].velocity.y>4.,
		"forward answer applies a real lift")
	var peak:=0.
	var grounded:=true
	var free_wind:=false
	var pursuit:=false
	var at:=g.pos(P)
	step(&"pierce")
	for i in 45:
		step()
		peak=maxf(peak,g.pos(E).y)
		grounded=grounded and not g._airborne(P)
		free_wind=free_wind or m.can_pursue() or m.victim(E).wind_until>g._step
		pursuit=pursuit or (m.qte==&"sky_chase" and g._airborne(E))
		if hits(&"pierce")>0:break
	expect(grounded and g._airborne(E) and peak>.45 and peak<1.,"low float allows grounded interception")
	expect(pursuit and m.qte.is_empty() and not free_wind and m.slots.is_empty() and hits(&"pursue")==0,
		"ground intercept closes the optional X without granting a wind charge")
	expect(hits(&"pierce")==1 and g.pos(P).distance_to(at)>.25 and m.cooldown(&"pierce")>0,
		"buffered 1 closes after the launch and spends the regular cooldown")
	print("GROUND lift=%.2fm chase=%.2fm"%[peak,at.distance_to(g.pos(P))])
	idle()
	expect(g.world.node_for(P)==&"idle" and m.cooldown(&"pierce")>0,"pierce cooldown persists into idle")
	step(&"pierce")
	wait_for(12)
	expect(g.action==&"idle" and hits(&"pierce")==1,"cannot immediately repeat 1 from idle")

	_parry()
	_attack(&"qte",&"riposte",Vector3.LEFT)
	at=g.pos(P)
	wait_for(12)
	expect(not g._airborne(E) and at.x-g.pos(P).x>1.1 and m._gap(E)>3.,
		"backward answer strikes first and withdraws")
	_attack(&"pierce",&"pierce")
	expect(m._gap(E)<2.2 and m.slots.is_empty(),"re-enter with 1 after the withdrawal")

func _whorl() -> void:
	for sign_z: float in [-1.,1.]:
		fresh(Match.DUEL,&"ram")
		wait_for(23)
		step(&"dodge")
		wait_for(5)
		expect(m.qte==&"whorl","precise dodge offers whorl")
		var from:=g.pos(P)
		_attack(&"qte",&"whorl",Vector3.BACK*sign_z)
		expect((g.pos(P).z-from.z)*sign_z>1.2 and m.counter_link(),"cut across the chosen side")
		_attack(&"pierce",&"pierce")
		expect(m.cooldown(&"pierce")>0 and m.charges==1 and m.slots.is_empty(),
			"whorl confirms a normal pierce without refunding dodge")

func _limits() -> void:
	# Move the opponent aside after X has committed. Its new position is
	# well inside follow-up range, but no spear contact has occurred.
	_parry()
	step(&"qte",Vector3.RIGHT)
	wait_for(2)
	expect(g.action==&"riposte" and g.frame<5,"counter committed before the whiff")
	g.space.teleport(E,Vector3(2.,.008,2.7),Vector3.LEFT)
	wait_for(5)
	expect(hits(&"riposte")==0 and not m.counter_link() and not g._airborne(E),
		"a missed answer enables neither the launch nor the chase")
	step(&"pierce")
	wait_for(11)
	expect(g.action==&"riposte" and m.cooldown(&"pierce")==0 and m.release_end==0,
		"whiff cannot spend 1 or grant a release")

	# The new stagger is long enough to deliberately delay a forward answer.
	_parry()
	wait_for(23)
	expect(g.world.node_for(E)==&"stagger" and m.qte==&"riposte","delayed answer still has a staggered target")
	_attack(&"qte",&"riposte",Vector3.RIGHT)
	wait_for(11)
	expect(g._airborne(E) and m.qte==&"sky_chase" and hits(&"riposte")==1,
		"delayed forward answer still enables an aerial pursuit")

	fresh(Match.DUEL,&"sweep")
	_attack(&"pierce",&"pierce")
	idle()
	var start:=Match.Duel.strike(g.elite_config.graph.node_for(&"sweep").definition).start_frame
	for i in 30:
		if g.report.actors[E].frame>=start-1:break
		step()
	step(&"ward")
	wait_for(7)
	_attack(&"qte",&"riposte")
	expect(not m.counter_link() and m.cooldown(&"pierce")>0,"idle pierce cooldown also blocks the counter link")
	step(&"pierce")
	wait_for(12)
	expect(hits(&"pierce")==1 and g.action==&"riposte","counter cannot bypass an active pierce cooldown")

extends "mage_air.gd"
## Use real controls for both route choices. Seed counters immediately
## below the limit to exercise the two independent protection boundaries.
func _test() -> void:
	g=Match.new()
	root.add_child(g)
	await physics_frame
	await physics_frame
	g.loadout=Match.MAGE
	_counters()
	_landings()
	_limits()
	print("MAGE_RETURN checks=",checks," failures=",failures)
	g.queue_free()
	await process_frame
	quit(1 if failures else 0)

func _counters() -> void:
	for heading: Vector3 in [Vector3.LEFT,Vector3.ZERO,Vector3.RIGHT]:
		fresh(Match.DUEL,&"ram")
		wait_for(20)
		step(&"ward")
		wait_for(7)
		step(&"qte",heading)
		for i in 18:
			if hits(&"riposte"):break
			step()
		expect(hits(&"riposte")==1 and m.qte.is_empty(),"no chase before separation")
		wait_for(10)
		if heading==Vector3.RIGHT:
			expect(g._airborne(E) and m.qte==&"sky_chase","forward offers a second X")
			_press(&"qte",&"sky_chase")
			_press(&"light",&"sky_arc")
			expect(g.pos(E).y>1. and g._airborne(P),"second rising hit carries both")
			_press(&"heavy",&"meteor")
		else:
			step(&"qte")
			wait_for(18)
			expect(m.qte.is_empty() and hits(&"sky_chase")==0,"neutral and back cannot chase")

func _landings() -> void:
	for input: StringName in [&"light",&"pierce"]:
		_start()
		_press(&"heavy",&"meteor")
		wait_for(12)
		_press(input,&"point" if input==&"light" else &"pierce")
		expect(not g._airborne(P) and hits(&"meteor")==1,"confirmed landing cancel")
	_stage(0.,5.7)
	step(&"jump")
	wait_for(6)
	step(&"heavy")
	wait_for(23)
	step(&"light")
	wait_for(4)
	expect(hits(&"meteor")==0 and g.action==&"meteor","miss cannot skip recovery")
	_stage()
	_press(&"pierce",&"pierce")
	_press(&"heavy",&"weight")
	expect(hits(&"flare")==0 and m.slots.is_empty(),"normal pierce keeps its original heavy")
	for cancel in [false,true]:
		_cross(&"earth")
		for i in 18:
			if m.air.has_return():break
			step()
		expect(m.air.has_return() and g._airborne(P),"actual ground contact opens catch")
		step(&"pierce")
		expect(m.air.reserve_pierce and m.cooldown(&"pierce")==0,"preinput has no cost")
		if cancel:
			m.clear_buffered_inputs()
			wait_for(58)
			expect(hits(&"pierce")==0 and not m.air.has_return(),"handoff cancels delayed attack")
		else:
			for i in 50:
				if hits(&"pierce"):break
				step()
			expect(hits(&"pierce")==1 and not g._airborne(P) and m.air.can_finish(),"single ground catch")
			_press(&"heavy",&"flare")
			expect(m.slots==[&"fire"] and m.cooldown(&"pierce")>0,"normal fire reward and cooldown")

func _limits() -> void:
	for timeout in [false,true]:
		_start(&"wind")
		var v:=m.victim(g.target)
		expect(v.lifts==2 and not v.protected,"one lift plus pursuit")
		if timeout:v.lift_at=g._step-m.air.MAX_STEPS+1
		else:v.lifts=m.air.MAX_LIFTS-1
		if not timeout:
			_press(&"light",&"sky_arc")
			expect(v.lifts==m.air.MAX_LIFTS,"count confirmed contacts only")
		step()
		expect(v.protected and m.qte.is_empty() and v.juggle_until==0,"protected victim breaks free")
		wait_for(20)
		expect(not g._airborne(g.target) and v.protected,"fall and short recovery")
		wait_for(40)
		expect(not v.protected and v.lifts==0,"grounded rest resets victim")
	_stage()
	var first:=g.target
	var state:=m.victim(first)
	state.protected=true
	state.lifts=m.air.MAX_LIFTS
	_charge()
	expect(hits(&"vault")==1 and not g._airborne(first) and m.qte.is_empty(),"damage still lands without a second launch")
	fresh()
	expect(not m.victim(g.target).protected and m.victim(g.target).lifts==0,"reset clears protection")

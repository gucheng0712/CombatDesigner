extends "mage_check.gd"
## Only the initial inventory is staged. Presses run through the actual Graph,
## including hit stop, seal generation, resource consumption and interruption.
func _test() -> void:
	g=Match.new()
	root.add_child(g)
	await physics_frame
	await physics_frame
	g.loadout=Match.MAGE
	_startup()
	_resume()
	_buffer()
	_locked()
	print("MAGE_INSERT checks=",checks," failures=",failures)
	g.queue_free()
	await process_frame
	quit(1 if failures else 0)

func _until_hit(input: StringName,segment: StringName) -> void:
	var initial:=hits(segment)
	step(input)
	for i in 40:
		if hits(segment)>initial:break
		step()
	expect(hits(segment)==initial+1,"confirmed "+String(segment))

func _startup() -> void:
	for rune: StringName in Spell.TYPES:
		fresh()
		m.slots.assign([rune,&"water"])
		route("L")
		step(&"heavy")
		wait_for(4)
		var bolt:=StringName("bolt_"+String(rune))
		step(&"release")
		expect(g.world.node_for(P)==bolt and g.frame<12,"startup interrupted before heavy "+String(rune))
		step(&"release")
		wait_for(18)
		expect(hits(&"weight")==0 and hits(bolt)==1,"discard old strike and resolve exactly one shot")
		expect(m.slots==[&"water"] and m.release_end==0,"repeat E cannot pay twice")
	fresh()
	m.slots.append(&"water")
	route("L")
	step(&"heavy")
	wait_for(8)
	m.air.heavy_held=true
	step(&"release")
	m.air.heavy_held=false
	wait_for(14)
	expect(hits(&"bolt_water")==1 and hits(&"vault")==0,"deliberate E wins over automatic heavy charge")

func _resume() -> void:
	# Hit, cancel recovery during hit stop, then take the same branch
	# as if the projectile had not been inserted into the combo.
	for sequence in ["LLH","LLLL","HH","HLL"]:
		for insert_at in range(sequence.length()-1):
			fresh()
			m.slots.append(&"water")
			var path: Array={ "LLH":[&"point",&"arc",&"flare"],"LLLL":[&"point",&"arc",&"reel",&"gale"],
				"HH":[&"weight",&"stone"],"HLL":[&"weight",&"tide",&"flow"] }[sequence]
			for index in path.size():
				_until_hit(&"light" if sequence[index]=="L" else &"heavy",path[index])
				if index!=insert_at:continue
				_until_hit(&"release",&"bolt_water")
				expect(m.release_end==0 and m.slots.is_empty(),"one confirmed shot, no new seal")
			var end: StringName={"LLH":&"fire","LLLL":&"wind","HH":&"earth","HLL":&"water"}[sequence]
			expect(m.slots==[end] and hits(&"bolt_water")==1,"closure preserved "+sequence+" at "+str(insert_at))
	# Cancelling the third swing before contact must not complete a recipe.
	fresh()
	m.slots.append(&"water")
	_until_hit(&"light",&"point")
	_until_hit(&"light",&"arc")
	step(&"heavy")
	wait_for(9)
	_until_hit(&"release",&"bolt_water")
	expect(hits(&"flare")==0 and m.slots.is_empty(),"cancelled finisher earns nothing")
	_until_hit(&"heavy",&"flare")
	expect(m.slots==[&"fire"],"re-enter the unspent finisher after ice")

func _buffer() -> void:
	fresh()
	_until_hit(&"heavy",&"weight")
	step(&"heavy")
	for i in 34:
		if g.action==&"stone" and g.frame>=11:break
		step()
	step(&"release")
	wait_for(21)
	expect(hits(&"stone")==1 and hits(&"bolt_earth")==1 and m.slots.is_empty(),"early press waits for first earned seal")
	fresh()
	m.slots.append(&"earth")
	g.space.teleport(P,Vector3(5.,.008,5.),Vector3.RIGHT)
	step(&"heavy")
	wait_for(8)
	step(&"release")
	wait_for(27)
	expect(m.slots==[&"earth"] and hits(&"bolt_earth")==0,"whiff cannot grant a queued shot")

func _locked() -> void:
	for node: StringName in [&"hurt",&"broken",&"dead",&"weave",&"infuse",&"finish"]:
		var locked:=g.config.graph.node_for(node)
		for bolt: StringName in m.BOLTS:
			expect(StringName("all_"+String(bolt)) in locked.blocked_globals,"uninterruptible "+String(node))
	for node: StringName in [&"point",&"arc",&"reel",&"gale",&"weight",&"tide",&"flow",&"stone",
			&"flare",&"pierce",&"breaker",&"riposte",&"whorl",&"vault",&"meteor"]:
		var def:=g.config.graph.node_for(node).definition
		var cast:=def.find_window(&"cast")
		expect(cast and cast.start_frame==0 and cast.end_frame==def.frame_count,"whole cast cancel window "+String(node))

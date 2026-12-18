extends "mage_chaser.gd"
## The fire wave must come from real bolt contact. Formation tests keep
## finite HP so incidental body and wall impacts cannot hide extra damage.
func _test() -> void:
	g=Match.new()
	root.add_child(g)
	await physics_frame
	await physics_frame
	g.loadout=Match.MAGE
	_chain()
	_arc(Vector3(2.18,.01,-1.),Vector3.RIGHT)
	_arc(Vector3(0.,.01,1.7),Vector3.FORWARD)
	_bystanders()
	_intercept()
	_protection()
	print("MAGE_FIRE checks=",checks," failures=",failures)
	g.queue_free()
	await process_frame
	quit(1 if failures else 0)

func _formation() -> void:
	g.lineup=true
	fresh(2)
	g.training.infinite_golem_health=false
	m.slots.assign([&"fire"])
	route("L")
	expect(hits(&"point")==1 and m.last_target==g.targets[0],"first body receives the opening point")

func _chain() -> void:
	# K → T, two taps, a heavy thrust and E during its recovery.
	g.lineup=true
	fresh(2)
	g.training.infinite_golem_health=false
	var a:=g.targets[0]
	var b:=g.targets[1]
	var c:=g.targets[2]
	var taps:={1:&"light",12:&"light",25:&"heavy"}
	for i in range(1,46):step(taps.get(i,&""))
	expect(hits(&"point")==1 and hits(&"arc")==1 and hits(&"flare")==1,"earn fire with three actual hits")
	expect(m.last_target==a and m.slots==[&"fire"],"one fire rune and a confirmed target")
	var hp:=g.world.values.health(a)
	_fire(&"fire")
	var at:=g.pos(a)
	step()
	expect(g.pos(a).is_equal_approx(at) and not g.push.velocity.has(b),"hit stop holds the front body")
	var order: Array[StringName]=[]
	var wall_count:=0
	var sent:=false
	var returned:=false
	for i in 75:
		step()
		if g.push.velocity.size()==3 and g.push.velocity[c].x>0.:sent=true
		for bump: Dictionary in g.push.impacts:
			order.append(bump.target)
			if bump.kind==&"wall":
				wall_count+=1
				expect(bump.target==c and bump.direction.x<-.98 and g.pos(c).x<4.46,
					"only the last golem strikes the near face of the pier")
		if g.push.in_rebound(a) and g.push.velocity[a].x<0.:returned=true
	expect(sent and returned and wall_count==1 and order==[b,c,c,b,a],"one outward wave and one return in impact order")
	expect(g.push.velocity.is_empty() and g.push._returned.is_empty() and g.push._outward.is_empty(),
		"all transfer and reflection state expires after landing")
	expect(hits(&"bolt_fire")==1 and g.world.values.health(a)==hp-20 and g.world.values.health(b)==g.target_health
		and g.world.values.health(c)==g.target_health,"secondary impacts award no damage, hit or rune")
	expect(g._hits==4 and m.slots.is_empty() and m.release_end==0,"the wave cannot renew the shot")

func _arc(start: Vector3,axis: Vector3) -> void:
	fresh()
	g.space.teleport(P,start,axis)
	var id:=g.target
	g.space.teleport(id,start+axis*1.7,-axis)
	m.slots.assign([&"fire"])
	route("L")
	_fire(&"fire")
	var origin:=g.pos(P)
	for i in 55:
		if g.push.in_rebound(id):break
		step()
	expect(g.push.in_rebound(id),"fire reaches the near pier or the far boundary")
	var arc: Array[Vector3]=[g.pos(id)]
	for i in range(1,29):
		step()
		arc.append(g.pos(id))
		expect(g.report.spatial.movement[id].landed==(i==28),"landing on flight step 28")
	for i in range(1,28):
		var u:=i/28.
		var expected:=arc[0].lerp(arc[28],u)+Vector3.UP*(4.*1.27*u*(1.-u))
		expect(arc[i].distance_to(expected)<.025,"continuous return under gravity, sample "+str(i))
	expect(absf((arc[28]-origin).dot(axis)-1.4)<.12 and not m.controlled(id),"returns in front within spear reach")

func _bystanders() -> void:
	_formation()
	var b:=g.targets[1]
	var c:=g.targets[2]
	g.space.teleport(b,Vector3(.65,.01,.4),Vector3.LEFT)
	g.space.teleport(c,Vector3(5.98,.01,-1.),Vector3.LEFT)
	_fire(&"fire")
	var kinds: Array[StringName]=[]
	for i in 70:
		step()
		for bump: Dictionary in g.push.impacts:kinds.append(bump.kind)
	expect(kinds==[&"wall"] and absf(g.pos(b).x-.65)<.02 and absf(g.pos(c).x-5.98)<.02,
		"no push off axis or through the pier")
	_formation()
	_fire(&"fire")
	wait_for(7)
	expect(g.push.velocity.size()==3,"the full line is moving before restart")
	fresh(2)
	expect(g.push.velocity.is_empty() and g.push.impacts.is_empty() and m.air.floor_hit<0,"restart clears the wave")

func _intercept() -> void:
	for delay in [0,12]:
		_open_duel([&"fire"])
		_fire(&"fire")
		wait_for(delay)
		step(&"pierce")
		for i in 28:
			if hits(&"pierce"):break
			step()
		expect(hits(&"pierce")==1 and (m.air.floor_hit>0)==(delay>0),"catch outbound or returning "+str(delay))
		expect(g.push.velocity.is_empty() and not g.push.in_rebound(E) and g.push._returned.is_empty()
			and not m.controlled(E),"a landed thrust releases all fire control")
		var caught:=g.flat(g.pos(E))
		wait_for(16)
		expect(caught.distance_to(g.flat(g.pos(E)))<.1 and not g._airborne(E),"the caught target settles beside the spear")
	# At a close pier the first light can arrive on the rising half of the
	# return. Its normal ground chain must not inherit the rebound's lift.
	fresh()
	var id:=g.target
	g.space.teleport(P,Vector3(2.18,.01,-1.),Vector3.RIGHT)
	g.space.teleport(id,Vector3(3.88,.01,-1.),Vector3.LEFT)
	m.slots.assign([&"fire"])
	route("L")
	_fire(&"fire")
	for i in 20:
		if g.push.in_rebound(id):break
		step()
	step(&"light")
	wait_for(7)
	expect(hits(&"point")==2 and g._airborne(id) and g.space.bodies[id].velocity.y<0.
		and not m.controlled(id),"a light thrust also arrests the returning body")
	step(&"light")
	wait_for(17)
	expect(hits(&"arc")==1 and not g._airborne(id) and g.push._returned.is_empty(),"continue on the ground after the catch")

func _protection() -> void:
	_formation()
	var protected_id:=g.targets[1]
	m.victim(protected_id).protected=true
	_fire(&"fire")
	var transferred:=false
	for i in 60:
		step()
		if g.push.velocity.has(protected_id):transferred=true
	expect(not transferred and m.victim(protected_id).lifts==0,"a protected bystander cannot relay a launch")
	_open_duel([&"fire"],&"crush")
	_fire(&"fire")
	expect(m.victim(E).resist_at==g._step and g.push.velocity.is_empty(),"armour denies the wave at its source")
	_open_duel([&"fire"])
	_fire(&"fire")
	for i in 40:
		if g.push.in_rebound(E) and g._airborne(E):break
		step()
	var v:=m.victim(E)
	expect(v.lifts==1 and g.push.in_rebound(E),"wall lifts count toward protection")
	v.lift_at=g._step-m.air.MAX_STEPS
	step()
	expect(v.protected and g.push.velocity.is_empty() and g.push._returned.is_empty()
		and g.space.bodies[E].velocity.y<0.,"protection ends the return and accelerates descent")

extends "res://tests/phase11/mage_check.gd"
## Ordinary casts earn the rune through its closure. Duel fixtures start with
## runes only, so the opening, release ticket and hit all run on the live clock.
const ROUTES := {&"fire":"LLH", &"water":"HLL", &"earth":"HH", &"wind":"LLLL"}

func _test() -> void:
	g=Match.new()
	root.add_child(g)
	await physics_frame
	await physics_frame
	g.loadout=Match.MAGE
	_blast()
	_ice()
	_slam()
	_wind()
	_wind_earth()
	_resistance()
	_misses()
	print("MAGE_CHASER checks=",checks," failures=",failures)
	g.queue_free()
	await process_frame
	quit(1 if failures else 0)

func _fire(rune: StringName) -> void:
	var bolt:=StringName("bolt_"+String(rune))
	var before:=m.slots.duplicate()
	expect(m.release_end>g._step and not before.is_empty() and before.front()==rune,"qualified release "+String(rune))
	step(&"release")
	for i in 32:
		if hits(bolt)>0:break
		step()
	expect(hits(bolt)==1 and m.slots==before.slice(1) and m.release_end==0,
		"one projectile, one head rune, no renewed ticket "+String(rune))

func _cast_earned(rune: StringName) -> StringName:
	fresh()
	if rune==&"fire":
		# Leave open ground for both the finisher's recoil and the blast.
		g.space.teleport(P,Vector3(4.1,.008,2.),Vector3.LEFT)
		g.space.teleport(g.target,Vector3(2.35,.008,2.),Vector3.RIGHT)
	var origin:=g.pos(g.target)
	route(ROUTES[rune])
	if rune==&"fire":
		var recoil:=origin.distance_to(g.pos(g.target))
		expect(recoil>.1 and recoil<.41,"LLH only gives a short recoil before the rune is spent")
	_fire(rune)
	expect(m.controlled(g.target) and not m.stunned(g.target) and m.execute_target.is_empty(),
		"control without a posture break "+String(rune))
	return g.target

func _open_duel(runes: Array, opening:=&"ram") -> void:
	fresh(Match.DUEL,opening)
	m.slots.assign(runes)
	step(&"light")
	wait_for(6)
	expect(hits(&"point")==1 and g.world.node_for(E)==opening,"real opener against "+String(opening))

func _blast() -> void:
	var id:=_cast_earned(&"fire")
	var start:=g.pos(id)
	var facing:=g.face
	var stayed_grounded:=true
	var first_slide:=0.
	for i in 60:
		step()
		if i==14:first_slide=start.distance_to(g.pos(id))
		stayed_grounded=stayed_grounded and not g._airborne(id)
	var travel:=g.pos(id)-start
	expect(stayed_grounded and travel.dot(facing)>7. and travel.cross(facing).length()<.03,
		"fire carries a practice golem along the shot until friction stops it")
	expect(not m.held(id) and m.chaser_pose(id).is_empty() and g.push.velocity.is_empty()
		and m.air.floor_hit<0,"open ground never fakes a wall rebound")
	id=_cast_earned(&"fire")
	wait_for(9)
	step(&"pierce")
	wait_for(14)
	expect(hits(&"pierce")==1 and g.pos(P).distance_to(g.pos(id))<2.2 and g.push.velocity.is_empty(),
		"pierce catches the golem mid-slide and cancels remaining outward momentum")
	_open_duel([&"fire"])
	_fire(&"fire")
	start=g.pos(E)
	wait_for(15)
	var shorter:=start.distance_to(g.pos(E))
	print("FIRE 15 steps ordinary=%.3fm elite=%.3fm"%[first_slide,shorter])
	expect(shorter>3. and shorter<first_slide,"elite moves more slowly but can still reach a wall")
	var impacts:=0
	var peak:=0.
	for i in 45:
		step()
		peak=maxf(peak,g.pos(E).y)
		if m.air.floor_hit==g._step:
			impacts+=1
			expect(g.push.in_rebound(E) and m.air.wall_normal.x<-.8,"elite reverses on contact")
	expect(impacts==1 and peak>1.2 and peak<1.35 and g.pos(E).distance_to(g.pos(P))<1.6,
		"the elite returns within spear reach along one rebound arc")
	expect(not m.held(E) and g.push.velocity.is_empty() and g.push._returned.is_empty(),"clean rebound landing")

	# The near face of a stone pier sends the golem back before the rim.
	fresh()
	g.space.teleport(P,Vector3(2.,.008,-1.),Vector3.RIGHT)
	g.space.teleport(g.target,Vector3(3.65,.008,-1.),Vector3.LEFT)
	m.slots.assign([&"fire"])
	route("L")
	_fire(&"fire")
	var furthest:=0.
	for i in 38:
		step()
		furthest=maxf(furthest,g.pos(g.target).x)
	expect(furthest>4.3 and furthest<4.5 and m.air.floor_hit>0 and g.pos(g.target).x<furthest-.75,
		"fire rebounds at the pier instead of tunneling through")

func _ice() -> void:
	var id:=_cast_earned(&"water")
	var start:=g.pos(id)
	wait_for(42)
	expect(m.controlled(id) and start.distance_to(g.pos(id))<.01 and g.world.node_for(id)==&"idle",
		"ice outlasts the normal hurt clip without drift")
	wait_for(20)
	expect(not m.held(id) and m.victim(id).shattered_at<0,"natural thaw is not a shatter")

	# When contact is simultaneous, the incoming fist already belongs to
	# this batch. Ice should only deny attacks on subsequent steps.
	_open_duel([&"water"])
	idle()
	_fire(&"water")
	var simultaneous: Array=g.report.events.filter(func(e):return e.kind=="hit")
	expect(simultaneous.size()==2 and g.world.values.health(P)==88 and g.world.node_for(P)==&"hurt"
		and m.victim(E).ice_until>g._step,"ice does not erase a simultaneous enemy hit")

	for heavy: bool in [false,true]:
		_open_duel([&"water"])
		_fire(&"water")
		var state:=m.victim(E)
		expect(g.world.node_for(E)==&"hurt" and g.duel.previous==&"interrupted" and g.duel.cue.is_empty(),
			"ice cancels the telegraphed ram")
		start=g.pos(E)
		wait_for(14)
		expect(g.world.values.health(P)==100 and m.held(E) and start.distance_to(g.pos(E))<.01,
			"interrupted fist stays inactive past its attack frame")
		var hp:=g.world.values.health(E)
		var posture: int=state.posture
		step(&"heavy" if heavy else &"light")
		wait_for(18)
		# Cancelling point into water retains the combo. Light resumes on arc.
		expect(hits(&"weight" if heavy else &"arc")==1 and hp-g.world.values.health(E)==(25 if heavy else 12)
			and posture-state.posture==(30 if heavy else 13),
			"shatter applies once to real damage and posture "+str(heavy))
		expect(not m.held(E) and state.shattered_at>0 and m.release_end>g._step,
			"independent spear hit ends ice and renews release")
		var shattered: int=state.shattered_at
		hp=g.world.values.health(E)
		idle()
		step(&"light")
		wait_for(8)
		expect(hp-g.world.values.health(E)==6 and state.shattered_at==shattered,
			"next point thrust cannot shatter the same ice again")

func _slam() -> void:
	var id:=_cast_earned(&"earth")
	var start:=g.pos(id)
	expect(g.space.bodies[id].velocity.y< -10.,"earth applies a downward impulse")
	wait_for(30)
	var distance:=g.pos(id).distance_to(start)
	expect(not g._airborne(id) and distance>.25 and distance<1. and m.controlled(id)
		and &"mage_ground" in m.chaser_pose(id),"short slide and knockdown persist beyond hurt")
	wait_for(12)
	expect(not m.held(id) and m.chaser_pose(id).is_empty(),"knockdown ends without residual control")

func _wind() -> void:
	var id:=_cast_earned(&"wind")
	expect(not m.can_pursue() and m.qte.is_empty(),"no air prompt during launch hit stop")
	step(&"pierce")
	var offered:=false
	var airborne_hit:=false
	for i in 30:
		step()
		offered=offered or (m.can_pursue() and g._airborne(id))
		if hits(&"pursue")>0:
			airborne_hit=g.pos(id).y>1. and g.pos(P).y>1. and g.space.bodies[id].velocity.y< -10.
			break
	expect(offered and airborne_hit,"buffered 1 waits for lift, rises to the target and spikes it")
	wait_for(13)
	expect(hits(&"pursue")==1 and not g._airborne(P) and not g._airborne(id)
		and m.victim(id).grounded_until>g._step,"both bodies land and the victim stays down")
	expect(m.release_end==0 and m.slots.is_empty() and not m.can_pursue() and m.qte.is_empty(),
		"pursuit cannot recursively open a release or another pursuit")

	id=_cast_earned(&"wind")
	wait_for(8)
	expect(m.can_pursue() and m.qte==&"ascend" and g._airborne(id),"unspent launch opens both airborne routes")
	wait_for(55)
	expect(not g._airborne(id) and not m.held(id) and not m.can_pursue() and m.qte.is_empty(),
		"natural landing closes both routes")
	step(&"qte")
	step(&"pierce")
	wait_for(15)
	expect(hits(&"ascend")==0 and hits(&"pursue")==0 and hits(&"pierce")==1,"1 is ordinary pierce after landing")

	_cast_earned(&"wind")
	wait_for(7)
	g.queue(&"pierce")
	step(&"dodge")
	wait_for(16)
	expect(g.action==&"dodge" and m.charges==1 and hits(&"pursue")==0 and not m.can_pursue(),
		"legal dodge wins over pursuit without a delayed thrust")

func _wind_earth() -> void:
	fresh()
	route("LLLL")
	route("HH")
	expect(m.slots==[&"wind",&"earth"],"store both finishers in order")
	_fire(&"wind")
	wait_for(16)
	step(&"qte")
	wait_for(18)
	expect(hits(&"ascend")==1 and m.slots==[&"earth"] and m.release_end>g._step,"X earns a second release")
	_fire(&"earth")
	var id:=g.target
	expect(g._airborne(id) and g.space.bodies[id].velocity.y< -10.,"earth catches a falling practice target")
	wait_for(12)
	expect(not g._airborne(id) and m.victim(id).grounded_until>g._step and m.slots.is_empty(),
		"earth spends last rune and pins the target on landing")

func _resistance() -> void:
	for rune: StringName in Spell.TYPES:
		_open_duel([rune],&"crush")
		var hp:=g.world.values.health(E)
		var posture: int=m.victim(E).posture
		_fire(rune)
		expect(g.world.values.health(E)<hp and m.victim(E).posture<posture and m.victim(E).resist_at==g._step,
			"armour still takes damage and pressure "+String(rune))
		expect(g.world.node_for(E)==&"crush" and not m.held(E) and not m.can_pursue(),"no control through armour")
		wait_for(42)
		expect(g.world.values.health(P)==82,"the armoured crush completes "+String(rune))

	_open_duel([&"water",&"wind",&"earth"])
	_fire(&"water")
	var expiry: int=m.victim(E).recover_control
	step(&"light")
	wait_for(11)
	_fire(&"wind")
	expect(g._step<expiry and m.victim(E).recover_control==expiry and m.victim(E).resist_at==g._step,
		"second control is resisted without renewing resistance")
	step(&"pierce")
	wait_for(14)
	expect(not m.held(E) and not g._airborne(E) and not m.can_pursue() and m.qte.is_empty()
		and hits(&"pursue")==0,"resisted wind never authorizes an air follow-up")
	wait_for(12)
	idle()
	expect(g.world.values.health(P)==88,"the resumed ram lands through a resisted wind release")
	step(&"light")
	wait_for(7)
	_fire(&"earth")
	expect(g._step>=expiry and m.victim(E).grounded_until>g._step,"control returns after resistance expires")

	# The deliberate leap is already airborne on contact. That motion must
	# never be mistaken for a successful launcher or generate an air QTE.
	fresh(Match.DUEL,&"leap")
	m.slots.assign([&"wind"])
	step(&"pierce")
	wait_for(22)
	_fire(&"wind")
	expect(g._airborne(E) and g.world.node_for(E)==&"leap" and m.victim(E).resist_at==g._step,
		"airborne leap resists wind")
	step(&"pierce")
	wait_for(12)
	expect(not m.can_pursue() and m.qte.is_empty() and hits(&"pursue")==0,
		"enemy flight alone never grants a pursuit")

func _misses() -> void:
	for rune: StringName in Spell.TYPES:
		fresh()
		m.slots.assign([rune])
		route("L")
		var start:=g.pos(g.target)
		step(&"release",-g.face)
		idle()
		expect(m.slots.is_empty() and m.release_end==0 and hits(StringName("bolt_"+String(rune)))==0,
			"miss spends only the original release "+String(rune))
		expect(m.victim(g.target).chaser_at<0 and not m.held(g.target) and start.distance_to(g.pos(g.target))<.01
			and not m.can_pursue() and m.qte.is_empty(),"miss cannot apply control "+String(rune))

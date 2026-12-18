extends "mage_check.gd"
## Spacing and inventory are fixture setup. All strikes require the real
## attack tracks, motion, collision checks and graph to connect.
func _test() -> void:
	g=Match.new()
	root.add_child(g)
	await physics_frame
	await physics_frame
	g.loadout=Match.MAGE
	_controls()
	_free_jump()
	_chase()
	_wind()
	_water()
	_fire()
	_earth()
	_failures()
	print("MAGE_AIR checks=",checks," failures=",failures)
	g.queue_free()
	await process_frame
	quit(1 if failures else 0)

func _stage(x:=0.,gap:=1.66) -> void:
	fresh()
	g.space.teleport(P,Vector3(x,.008,0.),Vector3.RIGHT)
	g.space.teleport(g.target,Vector3(x+gap,.008,0.),Vector3.LEFT)

func _press(key: StringName,attack: StringName,limit:=28) -> void:
	var before:=hits(attack)
	step(key)
	for i in limit:
		if hits(attack)>before:break
		step()
	expect(hits(attack)==before+1,"connected "+String(attack))

func _charge() -> void:
	m.air.heavy_held=true
	step(&"heavy")
	wait_for(16)
	m.air.heavy_held=false
	wait_for(10)

func _controls() -> void:
	_stage()
	_press(&"heavy",&"weight")
	idle()
	expect(hits(&"vault")==0,"tap keeps normal heavy")
	_stage()
	m.air.heavy_held=true
	step(&"heavy")
	wait_for(6)
	m.air.heavy_held=false
	idle()
	expect(hits(&"vault")==0 and hits(&"weight")==1,"release before threshold")
	_stage()
	_press(&"light",&"point")
	_press(&"light",&"arc")
	_charge()
	wait_for(5)
	expect(hits(&"vault")==1 and hits(&"flare")==0 and m.slots.is_empty(),"charge off second light does not earn fire")
	_stage(0.,5.8)
	_charge()
	expect(hits(&"vault")==0 and m.qte.is_empty(),"missed hold grants no pursuit")
	_stage()
	_charge()
	wait_for(74)
	step(&"qte")
	expect(not g._airborne(g.target) and m.qte.is_empty() and g.action!=&"sky_chase","late X expires on landing")

func _free_jump() -> void:
	for key: StringName in [&"light",&"heavy"]:
		_stage()
		step(&"jump")
		wait_for(6)
		expect(g._airborne(P),"jump leaves floor")
		_press(key,&"sky_arc" if key==&"light" else &"meteor")
		idle()
		expect(not g._airborne(P) and m.slots.is_empty(),"jump attack recovers")
	_stage()
	step(&"jump")
	wait_for(35)
	_press(&"heavy",&"meteor")
	_stage(0.,5.75)
	step(&"jump")
	wait_for(7)
	step(&"light")
	wait_for(10)
	step(&"light")
	wait_for(8)
	expect(hits(&"sky_arc")==0 and g.action!=&"sky_spin","missed aerial cannot extend")

func _start(rune:=&"",x:=0.) -> void:
	_stage(x)
	if rune!=&"":m.slots.append(rune)
	_charge()
	expect(hits(&"vault")==1 and g._airborne(g.target) and m.qte==&"sky_chase","confirmed lift opens X")
	_press(&"qte",&"sky_chase")
	expect(g._airborne(P) and g._airborne(g.target),"pursuit catches airborne body")

func _chase() -> void:
	for n in 4:
		_start()
		for index in n:
			var key: StringName=[&"sky_arc",&"sky_spin",&"sky_sting"][index]
			_press(&"light",key)
			expect(g._airborne(P) and g._airborne(g.target),"both stay in the air")
		_press(&"heavy",&"meteor")
		wait_for(28)
		expect(not g._airborne(P) and not g._airborne(g.target),"meteor lands at stage "+str(n))
		expect(hits(&"meteor")==1 and m.slots.is_empty(),"single finish without a rune")
	# Existing ground wind X now also accepts an early airborne light.
	_stage()
	m.slots.append(&"wind")
	_press(&"light",&"point")
	_press(&"release",&"bolt_wind")
	wait_for(10)
	_press(&"qte",&"ascend")
	_press(&"light",&"sky_arc")

func _cross(rune: StringName,x:=0.) -> void:
	_start(rune,x)
	step(&"light")
	wait_for(9)
	expect(g.action==&"sky_arc" and hits(&"sky_arc")==0,"release during startup")
	var before:=g._last_action
	step(&"release")
	expect(not m.air.shot.is_empty() and m.slots.is_empty(),"pay one at launch")
	for i in 17:
		if m.air.impact==g._step:break
		step()
	expect(hits(&"sky_arc")==1 and hits(StringName("bolt_"+String(rune)))==1 and g._last_action==before,"two hits one stroke")
	expect(m.air.impact>m.air.fired and m.air.shot.is_empty(),"spent projectile after travel")

func _wind() -> void:
	_cross(&"wind")
	wait_for(6)
	expect(m.qte==&"sky_chase","wind reopens X")
	_press(&"qte",&"sky_chase")
	expect(g.pos(P).y>2.5,"second ascent")
	_press(&"light",&"sky_arc")
	_press(&"light",&"sky_spin")
	_press(&"light",&"sky_sting")
	_press(&"heavy",&"meteor")
	wait_for(40)
	expect(hits(&"sky_arc")==2 and not g._airborne(P),"wind continues and ends on the ground")

func _water() -> void:
	_cross(&"water")
	var y:=g.pos(g.target).y
	wait_for(9)
	expect(y>1. and absf(g.pos(g.target).y-y)<.015,"ice pins the actual airborne height")
	_press(&"heavy",&"meteor")
	expect(m.victim(g.target).shattered_at==g._step and records.back().damage==35,"heavy shatter bonus once")
	_cross(&"water")
	wait_for(105)
	expect(not g._airborne(g.target) and m.victim(g.target).shattered_at<0,"thawed without a free shatter")

func _fire() -> void:
	_cross(&"fire")
	var p:=g.pos(g.target)
	wait_for(15)
	expect(g.pos(g.target).x-p.x>1.9 and m.air.floor_hit<0,"blast across open ground")
	_cross(&"fire",3.8)
	wait_for(12)
	expect(m.air.floor_hit>0 and g.pos(g.target).x<g.LIMIT-.15,"aerial arena boundary reflects")

func _earth() -> void:
	_cross(&"earth")
	expect(g.space.bodies[g.target].velocity.y< -10. and m.air.floor_hit<0,"descent without early bounce")
	for i in 18:
		if m.air.floor_hit>0:break
		step()
	expect(m.air.floor_hit>0 and m.air.floor_pos.y<.04 and g.space.bodies[g.target].velocity.y>0.,"real floor triggers rebound")
	var at:=m.air.floor_hit
	wait_for(54)
	expect(not g._airborne(g.target) and m.air.floor_hit==at,"no repeated rebound")

func _failures() -> void:
	_start(&"water")
	m.slots.append(&"fire")
	step(&"release")
	step(&"release")
	expect(m.slots==[&"fire"],"no double spend")
	g.space.teleport(g.target,Vector3(0,.01,4.2))
	wait_for(34)
	expect(hits(&"bolt_water")==0 and m.air.shot.is_empty() and m.slots==[&"fire"],"projectile can miss and expires")
	_stage()
	step(&"jump")
	wait_for(5)
	step(&"release")
	expect(m.air.shot.is_empty() and m.slots.is_empty(),"empty E never starts a bolt")
	_stage()
	m.slots.append(&"water")
	step(&"jump")
	wait_for(5)
	step(&"release")
	expect(m.air.shot.is_empty() and m.slots.size()==1,"inventory alone is insufficient")
	fresh(Match.DUEL,&"crush")
	_charge()
	expect(m.qte.is_empty() and not g._airborne(E) and g.world.node_for(E)==&"crush","hold respects elite armour")

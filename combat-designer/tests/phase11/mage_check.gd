extends SceneTree
## Integration fixtures manipulate starting resources or spacing only. Every
## contact, timer, cancel, defence and follow-up uses the production 60 Hz loop.
const Match=preload("res://samples/freestyle/flow_match.gd")
const Spell=preload("res://samples/freestyle/mage_spell.gd")
const P:=&"player"
const E:=&"elite"
const FULL:=[&"fire",&"water",&"wind",&"earth",&"water"]
var g: Match
var m: Match.Mage
var failures:=0
var checks:=0
var records: Array[Dictionary]=[]

func _initialize() -> void:call_deferred("_test")

func expect(ok: bool,reason: String) -> void:
	checks+=1
	if ok:return
	failures+=1
	printerr("FAIL ",reason," step ",g._step," ",g.action," ",g.frame," ",m.slots)

func fresh(mode:=0,opening:=&"") -> void:
	g.practice_opening=opening
	g.reset(mode)
	g.training.infinite_golem_health=true
	m=g.mage
	records.clear()

func step(key:=&"",heading:=Vector3.ZERO) -> void:
	if key!=&"":g.queue(key)
	var report:=g.advance(heading,Vector3.ZERO)
	for e: Dictionary in report.events:
		if e.kind in ["hit","block","immune"]:records.append(e)

func wait_for(n: int) -> void:
	for i in n:step()

func idle() -> void:
	for i in 110:
		if g.report.actors[P].behavior==&"idle":return
		step()
	expect(false,"did not return to idle")

func hits(key: StringName) -> int:
	return records.filter(func(e):return e.source==P and e.id==key and e.kind=="hit").size()

func route(keys: String) -> void:
	for i in keys.length():
		if i>0:
			var actor: Dictionary=g.report.actors[P]
			var window:=g.config.graph.node_for(actor.behavior).definition.find_window(&"link")
			if window:
				for k in 85:
					if actor.frame>=window.start_frame-2:break
					step()
					actor=g.report.actors[P]
		var before: int=g.report.actors[P].execution
		step(&"light" if keys[i]=="L" else &"heavy")
		for j in 17:
			if g.report.actors[P].execution!=before:break
			step()
		expect(g.report.actors[P].execution!=before,"linked "+keys+" index "+str(i))
	idle()

func _economy() -> void:
	fresh()
	route("L")
	expect(m.slots.is_empty() and m.release_end>g._step,"direct hit qualifies without a rune")
	for seq in ["LLH","HLL","HH","LLLL","HH"]:route(seq)
	var held:=m.slots.duplicate()
	expect(held==[&"fire",&"water",&"earth",&"wind",&"earth"],"closure routes fill FIFO in order")
	var activity:=m.release_end
	route("LLH")
	expect(m.slots==held and m.release_end>activity and hits(&"flare")==2,"cap skips generation but not the hit or qualification")
	step(&"release")
	idle()
	expect(m.slots==held.slice(1) and hits(&"bolt_fire")==1 and m.release_end==0,"release spends head and ticket once")
	step(&"release")
	expect(g.action==&"idle" and m.slots.size()==4,"projectile cannot renew qualification")
	step(&"infuse")
	wait_for(17)
	expect(m.slots.size()==4 and m.infused.is_empty(),"formation delayed")
	step()
	expect(m.infused==&"water" and m.slots==held.slice(2),"FIFO on frame 18")
	idle()
	step(&"infuse")
	idle()
	expect(m.infused==&"earth" and m.slots.size()==2,"a different buff replaces the previous one")
	wait_for(m.RETAIN+1)
	expect(m.slots.is_empty() and m.infused.is_empty(),"retention and infusion expire")
	fresh()
	g.space.teleport(P,Vector3(5.8,.008,5.7),Vector3.RIGHT)
	route("LLH")
	expect(m.slots.is_empty() and m.release_end==0 and hits(&"flare")==0,"whiff does not grant anything")
	fresh(1)
	for i in 3:
		g.space.teleport(g.targets[i],Vector3(-1.5,.008,1.26+.48*(i-1)),Vector3.LEFT)
	route("HH")
	expect(m.slots==[&"earth"] and hits(&"stone")>=2,"several targets yield one seal")
	fresh()
	route("LLH")
	g.space.teleport(P,Vector3(5.8,.008,5.7),Vector3.RIGHT)
	step(&"heavy")
	wait_for(8)
	step(&"release",Vector3.FORWARD)
	expect(g.world.node_for(P)==&"bolt_fire","release can cancel a heavy before impact")
	wait_for(10)
	expect(g.action==&"bolt_fire" and m.slots.is_empty() and g.face.dot(Vector3.FORWARD)>.99,
		"earlier ticket cancels startup, tap direction survives buffer")
	fresh()
	route("HH")
	wait_for(m.RELEASE)
	step(&"release")
	expect(g.action==&"idle" and m.slots.size()==1,"qualification timeout")

func _cast() -> void:
	for key: StringName in [&"weave",&"infuse"]:
		fresh()
		m.slots.assign(FULL)
		step(key)
		wait_for(6)
		step(&"dodge")
		step()
		expect(g.action==&"dodge" and m.charges==1 and m.slots==FULL,"voluntary cancel "+String(key))
		fresh(Match.DUEL,&"ram")
		m.slots.assign(FULL)
		wait_for(15)
		step(key)
		wait_for(12)
		expect(g.world.values.health(P)<100 and m.slots==FULL and m.formed_step<0,"interruption before form "+String(key))
	fresh()
	m.slots.assign(FULL)
	m.infused=&"fire"
	m.buff_end=800
	step(&"weave")
	wait_for(22)
	expect(m.slots==FULL,"five intact until frame 23")
	step()
	expect(m.slots.is_empty() and m.infused==&"fire" and m.form.mask==15,"weaving consumes only orbit")
	idle()
	expect(hits(&"weave")==1 and m.slots.is_empty() and m.release_end==0,"no recursive rewards")
	fresh()
	m.slots.assign(FULL)
	g.space.teleport(P,Vector3(5.8,.008,5.7),Vector3.RIGHT)
	step(&"weave")
	idle()
	expect(hits(&"weave")==0 and m.slots.is_empty(),"whiff after cast is not refunded")
	fresh()
	m.slots.assign(FULL)
	g.space.teleport(P,Vector3(5.8,.008,5.7),Vector3.RIGHT)
	step(&"heavy")
	wait_for(14)
	step(&"weave")
	wait_for(8)
	expect(g.action==&"weight" and m.slots==FULL,"no whiff cancel into weave")
	fresh()
	m.slots.assign(FULL)
	step(&"light")
	wait_for(6)
	step(&"weave")
	wait_for(8)
	expect(g.action==&"weave" and m.slots==FULL,"confirmed recovery weave retains startup risk")

func _defense() -> void:
	fresh(Match.DUEL,&"ram")
	wait_for(15)
	step(&"ward")
	step(&"ward")
	wait_for(10)
	expect(g.world.values.health(P)==100 and m.posture==76 and m.qte.is_empty(),"ordinary guard costs only posture, repeat does not refresh")
	expect(g.duel.previous==&"block" and m.deflections.is_empty(),"normal guard has no deflection")
	fresh(Match.DUEL,&"ram")
	wait_for(20)
	step(&"ward")
	wait_for(6)
	expect(m.qte==&"riposte" and m.slots.is_empty() and m.posture==100 and m.victim(E).posture==70,"precise ward")
	expect(g.duel.previous==&"parry" and m.deflections.get(E,-1)==m.perfect_step,"duel reports a ward parry")
	expect(not g.is_parry(E) and g.parried.is_empty(),"a single perfect guard pulse")
	wait_for(2)
	expect(g.world.node_for(E)==&"stagger","stagger persists beyond hit stop")
	step(&"qte")
	wait_for(5)
	var contact:=m._gap(E)
	wait_for(7)
	expect(hits(&"riposte")==1 and m.slots.is_empty() and m.release_end>0,"counter qualifies, does not earn a rune")
	expect(m._gap(E)>contact+.10,"a confirmed rising counter creates physical distance")
	fresh(Match.DUEL,&"ram")
	wait_for(23)
	step(&"dodge")
	wait_for(4)
	expect(m.qte==&"whorl" and m.charges==1 and m.slots.is_empty(),"precise dodge spends charge without refund")
	fresh()
	step(&"dodge")
	wait_for(16)
	step(&"dodge")
	wait_for(20)
	expect(m.charges==0,"two dodges")
	step(&"dodge")
	wait_for(19)
	expect(m.charges==0 and g.action==&"idle","third dodge denied")
	wait_for(38)
	expect(m.charges==1,"recharge serialized")
	wait_for(90)
	expect(m.charges==2,"second charge ready")
	fresh(Match.DUEL,&"flurry")
	wait_for(15)
	step(&"ward")
	wait_for(42)
	expect(records.size()==1 and records[0].kind=="block" and g.world.node_for(E)==&"stagger","perfect ward interrupts the second fist")
	fresh(Match.DUEL,&"flurry")
	wait_for(10)
	step(&"ward")
	wait_for(42)
	expect(records.size()==2 and records[0].kind=="block" and records[1].kind=="hit","a single tap cannot guard the flurry")
	fresh(Match.DUEL,&"flurry")
	wait_for(10)
	step(&"ward")
	wait_for(37)
	step(&"ward")
	wait_for(9)
	expect(records.size()==2 and records[0].kind=="block" and records[1].kind=="block","two independent wards")
	fresh(Match.DUEL,&"ram")
	m.posture=1
	m._recover_at=120
	wait_for(15)
	step(&"ward")
	wait_for(15)
	expect(m.posture==0 and g.action==&"broken" and g.world.values.health(P)==100,"overflow does not damage life")
	step(&"dodge")
	expect(m.charges==2,"cannot escape during break")
	fresh(Match.DUEL,&"leap")
	var at:=Match.Duel.strike(g.elite_config.graph.node_for(&"leap").definition).start_frame
	wait_for(at-4)
	step(&"ward")
	wait_for(9)
	expect(g.world.values.health(P)<100 and m.qte.is_empty(),"leap ignores even perfect ward")
	fresh(Match.DUEL,&"ram")
	m.victim(E).posture=25
	m.victim(E).recover=300
	m.slots.assign(FULL)
	wait_for(20)
	step(&"ward")
	wait_for(7)
	expect(m.qte==&"riposte" and m.execute_target==E and m.slots==FULL,"distinct X and Z prompts at cap")
	var timeout: int=m.victim(E).broken
	step(&"qte")
	wait_for(17)
	expect(m.victim(E).broken==timeout and hits(&"riposte")==1 and m.slots==FULL,"QTE does not extend the break")
	step(&"finish")
	wait_for(68)
	expect(hits(&"finish")==1 and m.victim(E).posture==100 and m.slots==FULL,"execution resets posture, keeps runes")


func _affinities() -> void:
	for rune: StringName in Spell.TYPES:
		fresh()
		m.slots.assign([rune])
		route("L")
		step(&"release")
		wait_for(9)
		var projectile:=StringName("bolt_"+String(rune))
		expect(hits(projectile)==1 and m.slots.is_empty() and m.release_end==0,"distinct release "+String(rune))
		match rune:
			&"water":expect(m.victim(g.target).recover>g._step+240,"water delays posture recovery")
			&"earth":expect(m._gap(g.target)>1.9,"earth creates space")
			&"wind":
				step(&"pierce")
				wait_for(19)
				expect(hits(&"pursue")==1 and m.release_end==0,"wind cannot self-renew with pursuit")
				step(&"light")
				wait_for(11)
				expect(m.release_end>g._step,"a new independent strike can renew after pursuit")
		fresh()
		m.slots.assign([rune,rune])
		step(&"infuse")
		idle()
		var expires:=m.buff_end
		step(&"infuse")
		idle()
		expect(m.slots.is_empty() and m.infused==rune and m.buff_end>expires and m.buff_end<expires+60,
			"same buff refreshes without stacking "+String(rune))
		match rune:
			&"fire":
				route("LLH")
				expect(records.back().damage==31 and m.slots==[&"fire"],"fire boosts physical hit")
				step(&"release")
				idle()
				expect(records.back().damage==20,"fire does not multiply release")
			&"water":
				g.world.values.commit(P,0,-20)
				m.gray=2
				wait_for(65)
				expect(g.world.values.health(P)==82 and m.gray==0,"water heals only recoverable HP")
			&"wind":
				var from:=g.pos(P)
				step(&"",Vector3.FORWARD)
				expect(g.pos(P).distance_to(from)>Match.RUN_STEP*1.2,"wind affects movement")
	fresh()
	step(&"pierce")
	idle()
	expect(hits(&"pierce")==1 and m.cooldown(&"pierce")>0 and m.slots.is_empty(),"gap closer has a cooldown and no seal")
	step(&"pierce")
	expect(g.action==&"idle","cooldown blocks second press")
	fresh()
	route("HHH")
	expect(hits(&"breaker")==1 and m.slots==[&"earth"],"heavy continuation shares the breaker skill")
	step(&"breaker")
	expect(g.action==&"idle","same cooldown on dedicated key")
	fresh()
	m.slots.assign(FULL)
	step(&"light")
	wait_for(7)
	g.queue(&"weave")
	step(&"dodge")
	wait_for(6)
	expect(g.action==&"weave","a later dodge window does not cancel before opening")
	fresh()
	m.slots.assign(FULL)
	step(&"light")
	wait_for(10)
	g.queue(&"weave")
	step(&"dodge")
	wait_for(2)
	expect(g.action==&"dodge" and m.charges==1 and m.slots==FULL,"dodge wins simultaneous legal cancels")
	fresh(Match.DUEL,&"ram")
	m.posture=10
	m._recover_at=80
	wait_for(20)
	step(&"ward")
	wait_for(8)
	expect(m.posture==10 and m._recover_at==80,"perfect guard neither costs nor delays posture")
	fresh(Match.DUEL,&"ram")
	m.slots.assign([&"wind",&"wind",&"wind",&"wind",&"earth"])
	step(&"weave")
	wait_for(47)
	expect(hits(&"weave")==1 and m.qte.is_empty() and not g._airborne(E),"resisted lift has no air prompt")
	fresh()
	m.slots.assign(FULL)
	m.victim(g.targets[0]).broken=3
	m.victim(g.targets[0]).posture=0
	g.training.infinite_golem_health=false
	step(&"finish")
	wait_for(34)
	expect(g.alive()==0 and hits(&"finish")==1 and m.slots==FULL,"confirmed execution outlasts break and finishes ordinary targets")

func _reprise() -> void:
	for rune: StringName in Spell.TYPES:
		var bolt:=StringName("bolt_"+String(rune))
		for input: StringName in [&"light",&"heavy"]:
			fresh()
			m.slots.assign([rune])
			route("L")
			step(&"release")
			wait_for(4)
			step(input)
			wait_for(4)
			var next:=&"point" if input==&"light" else &"weight"
			expect(hits(bolt)==1 and g.action==next,"confirmed early follow-up "+String(bolt)+" "+String(next))
			expect(m.release_end==0 and m.slots.is_empty(),"reprise requires its own hit before another release")
		fresh()
		m.slots.assign([rune])
		route("L")
		step(&"release",-g.face)
		wait_for(5)
		step(&"light")
		wait_for(12)
		expect(hits(bolt)==0 and g.action==bolt,"missed "+String(bolt)+" keeps recovery")

func _recipes() -> void:
	var bodies: Dictionary={}
	var variants: Dictionary={}
	for fire in 6:
		for water in 6-fire:
			for earth in 6-fire-water:
				var slots: Array=[]
				var amounts:=[fire,water,earth,5-fire-water-earth]
				for i in 4:
					for j in amounts[i]:slots.append(Spell.TYPES[i])
				var spell:=Spell.new(slots)
				slots.reverse()
				var reverse:=Spell.new(slots)
				bodies[spell.title]=true
				variants[str(spell.count)]=true
				expect(spell.mask==reverse.mask and spell.count==amounts and spell.damage==reverse.damage,
					"order-independent recipe "+str(amounts))
				fresh()
				m.slots.assign(slots)
				step(&"weave")
				wait_for(40)
				expect(m.form.mask==spell.mask and m.slots.is_empty() and hits(&"weave")==1,
					"real skill resolves "+str(amounts))
	expect(variants.size()==56 and bodies.size()==15,"56 histograms and 15 spell bodies")
	fresh()
	m.slots.assign([&"earth",&"earth",&"earth",&"wind",&"wind"])
	step(&"weave")
	wait_for(41)
	expect(g._airborne(g.target) and m.qte==&"ascend","lift requires a physical launch")
	step(&"qte")
	wait_for(18)
	expect(hits(&"ascend")==1 and m.slots.is_empty(),"air pursuit")
	print("RECIPES ",variants.size()," BODIES ",bodies.size())

func _test() -> void:
	g=Match.new()
	root.add_child(g)
	await physics_frame
	await physics_frame
	g.loadout=Match.MAGE
	fresh()
	var cfg:=g.config
	expect(cfg.validation_errors().is_empty(),"graph validation")
	expect(cfg.graph.reachability_warnings([cfg.initial_node,cfg.hurt_node,cfg.death_node,cfg.heavy_reaction]).is_empty(),"reachability")
	expect(CDCharacterConfig.for_action(cfg.graph.node_for(&"flare").definition.resource_path)==cfg,"Timeline resolves mage")
	_economy()
	_cast()
	_defense()
	_affinities()
	_reprise()
	_recipes()
	print("PHASE11 checks=",checks," failures=",failures)
	g.queue_free()
	await process_frame
	quit(1 if failures else 0)

extends SceneTree
## Compare the fastest four routes on the same opening. No attack event or
## hit is synthesized. All movement, freezes and contacts use ArenaSpace.
const Match = preload("res://samples/freestyle/flow_match.gd")
const P := Match.HERO
const KICKS := Match.Assassin.KICKS
var g := Match.new()
var checks := 0
var failures := 0
var victim: StringName
var hits := []
var transitions := {}
var damage := 0
var label := ""

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if ok:return
	failures += 1
	printerr("FAIL ",label," ",message," at ",g.world.world_step)

func tick(key := &"", aim := Vector3.ZERO) -> void:
	if key!=&"":g.queue(key)
	var report := g.advance(Vector3.ZERO,aim)
	for e: Dictionary in report.events:
		if e.kind == "enter" and e.actor == P:
			transitions[e.id] = report.step
		if e.kind != "hit" or e.source!=P:continue
		hits.append(e.id)
		damage += e.damage
		if e.id==&"slam":
			check(report.spatial.movement[victim].landed, "contact coincides with first touchdown")
			check(report.actors[P].freeze==5 and report.actors[victim].freeze==5, "shared 5/5 stop")
			check(report.step - transitions[&"slam"]==20,"20 active steps to ground")
		elif e.id in KICKS:
			check(is_equal_approx(g.space.bodies[P].velocity.y,4. if e.id==&"kick3" else 2.4),
					"replace vertical speed after a confirmed kick")
			var difference := g.pos(victim)-g.pos(P)
			var upper: bool = e.id==&"kick3"
			check(absf(difference.y-(.55 if upper else 0.))<.05,"contact at authored height")
			check(absf(Match.flat(difference).length()-(.55 if upper else .90))<.05,"instep meets target")

func wait_for(node: StringName, frame: int) -> bool:
	for i in 100:
		var h: Dictionary = g.report.actors[P]
		if h.behavior == node and h.frame == frame and h.freeze == 0:return true
		tick()
	check(false, "missing %s f%d"%[node,frame])
	return false

func start(duel: bool, low := false, mode := 0) -> void:
	g.loadout = Match.SHADOW
	g.practice_opening = &"flurry"
	g.fixed_facing = not duel
	g.reset(Match.DUEL if duel else mode)
	victim = g.targets[0]
	hits.clear()
	transitions.clear()
	damage = 0
	if low:g.world.values.commit(P,-1,0)
	if not duel:
		g.space.teleport(P,Vector3(-1.25,.008,0),Vector3.RIGHT)
		g.space.teleport(victim,Vector3(0,.008,0),Vector3.RIGHT)
	await physics_frame
	if duel:
		for i in 13:tick()
		tick(&"substitute")
		for i in 12:tick()
	else:
		tick(&"stealth")
		for i in 9:tick()
	check(g.assassin.hidden and g.world.values.stamina(P)==(8 if duel else 9)-int(low),"successful approach")
	tick(&"attack")
	if not wait_for(&"backstab",11):return
	tick(&"launch")
	if not wait_for(&"launch",16):return
	check(g.assassin.air_steps==7 and g.assassin.can_grab(),"eighth movement step is eligible")

func chase(count: int) -> void:
	if count>0:tick(&"launch")
	for i in count:
		if not wait_for(KICKS[i],[12,9,9][i]):return
		check(g.assassin.kicks == i+1 and not g.assassin.can_kick(),"single F confirms each strike")

func check_drop() -> void:
	var apex := g.pos(victim).y
	var offset := g.pos(P)-g.pos(victim)
	check(apex>0. and absf(offset.y)<.001,"grab aligns both bodies in the air")
	for frame in 20:
		tick()
		# Hold the apex through inversion at f6, then cover 1/169, 4/169,
		# ... of the fall by f7, f8, ... . Allow floor clearance at f19.
		var progress := maxf(0.,(frame-6)/13.)
		var height := apex*(1.-progress*progress)
		var tolerance := .015 if frame==19 else .001
		check(absf(g.pos(victim).y-height)<tolerance and
				(g.pos(P)-g.pos(victim)).distance_to(offset)<tolerance,"paired descent f%d"%frame)
		var movement: Dictionary = g.report.spatial.movement
		check(movement[P].landed==(frame==19) and movement[victim].landed==(frame==19)
				and g.assassin.held(victim) and g.assassin.pose(victim)==[&"grabbed",frame,20],
				"shared throw frame %d"%frame)
	var landing := g.pos(victim)
	var hero := g.pos(P)
	for i in 5:
		tick()
		check(g.report.actors[P].freeze==4-i and g.report.actors[victim].freeze==4-i
				and g.pos(P).is_equal_approx(hero) and g.pos(victim).is_equal_approx(landing)
				and g.assassin.held(victim) and g.assassin.pose(victim)==[&"grabbed",19,20],
				"hold contact through hit stop %d"%i)

func route(duel: bool, count: int) -> void:
	label = ("elite" if duel else "dummy")+" %d"%count
	await start(duel)
	var first := g.world.world_step+1
	chase(count)
	if count<3:g.queue(&"launch")
	tick(&"attack")
	check(g.world.node_for(P)==&"grab","simultaneous left beats F")
	check(g.world.values.stamina(P)==(0 if duel else 1),"one payment at grab")
	for i in 8 if count==0 else 4:tick()
	var elapsed := g.world.world_step-first
	check(g.assassin.status(victim)==&"grabbed" and elapsed==[8,18,33,49][count],"approach timing")
	check(g.world.values.health(victim)==g.target_health-damage,"no damage on grab")
	check_drop()
	for i in 24:tick()
	check(hits==[&"backstab",&"launch"]+KICKS.slice(0,count)+[&"slam"],"ordered hits, one impact")
	check(damage == 34+[54,62,72,86][count],"air damage")
	check(g.assassin.protection(victim)>0 and not g.assassin.held(victim),"released with protection")
	check(g.world.values.health(P)==100 and g.world.values.stamina(P)==(0 if duel else 1),"no second payment")
	print("ROUTE ",label," elapsed=",elapsed," damage=",damage," stamina=",g.world.values.stamina(P))

func no_finisher(count: int) -> void:
	label = "stop %d"%count
	await start(false)
	# Do not send any input after the single entry press. A held ground
	# launcher cannot start a chain and the last kick never spends stamina.
	g.hold_rise = true
	if count>0:tick(&"launch")
	for i in 108:tick()
	check(hits==[&"backstab",&"launch"]+KICKS.slice(0,count),"automatic strikes only, never auto-grab")
	check(not g._airborne(P) and not g._airborne(victim) and not g.assassin.held(victim),"both landed")
	check(g.world.values.stamina(P)==4,"keep grab cost")

func crossings(duel: bool) -> void:
	label = "three passes"
	await start(duel)
	var axis := Match.flat(g.pos(victim)-g.pos(P)).normalized()
	var origin := Match.flat(g.pos(victim))
	var sign_before := -1.
	var crossings_seen := []
	var exits := []
	var trough := 0.
	var high := 0.
	tick(&"launch")
	for i in 55:
		tick()
		var relative := g.pos(P)-g.pos(victim)
		var along := relative.dot(axis)
		if absf(along)>.04 and signf(along)!=sign_before:
			crossings_seen.append(g.action)
			sign_before = signf(along)
		if g.action==&"kick3":
			trough = minf(trough,relative.y)
			high = maxf(high,relative.y)
		if g.action in KICKS and g.frame==[12,9,9][KICKS.find(g.action)]:
			exits.append(along)
		check(Match.flat(g.pos(victim)).distance_to(origin)<.02,"stationary target in world space")
	check(crossings_seen==KICKS,"real side changes once per strike")
	check(exits.size()==3 and exits[0]>1.94 and exits[1]<-1.94 and exits[2]>1.23,
			"clear separation before the next pass")
	check(trough<-.83 and high>.20,"dive and rise through the target")

func missed_pass() -> void:
	# Remove the victim from the second strike's contact filter. A valid
	# first kick must never authorize the third pass or a deferred grab.
	label = "missed return"
	await start(false)
	chase(1)
	if not wait_for(&"kick2",0):return
	g.space.can_contact = func(_a: StringName, _b: StringName) -> bool:return false
	for i in 8:tick()
	tick(&"attack")
	for i in 75:tick()
	check(not transitions.has(&"kick3") and not transitions.has(&"grab") and
			hits==[&"backstab",&"launch",&"kick1"],"miss cancels both exits")
	check(g.world.values.stamina(P)==4 and not g._airborne(P) and not g._airborne(victim),
			"miss releases both without spending grab cost")

func blocked_pass() -> void:
	label = "crossing blocked"
	await start(false,false,1)
	tick(&"launch")
	if not wait_for(&"kick1",8):return
	# Insert a third body on the exit side at the height of the pursuit.
	var other := g.targets[1]
	g.space.teleport(other,g.pos(victim)+Vector3.RIGHT*1.43,Vector3.LEFT)
	for i in 85:tick()
	check(not transitions.has(&"kick2") and not hits.has(&"slam") and g.pos(P).x<1.,
			"cannot drive through a bystander to finish a pass")
	check(g.world.values.health(other)==g.target_health and not g._airborne(P) and
			not g.assassin.held(victim),"no collateral damage or lingering restraint")

func negative_cases() -> void:
	label = "unfunded"
	await start(true,true)
	g.queue(&"attack")
	tick(&"launch")
	check(g.world.node_for(P)==&"kick1","unfunded grab allows requested kick")
	if not wait_for(&"kick1",11):return
	tick(&"attack")
	for i in 68:tick()
	check(hits.size()==5 and not hits.has(&"slam") and g.world.values.stamina(P)==2,
			"unfunded left cannot consume stamina or suppress automatic strikes")
	label = "buffer"
	await start(false)
	g.queue(&"launch")
	tick(&"launch")
	tick(&"launch")
	for i in 14:tick()
	check(g.assassin.kicks==1 and g.world.node_for(P)==&"kick1","extra presses before contact discarded")
	await start(false)
	tick(&"launch")
	for i in 8:tick()
	check(g.report.actors[P].freeze==1,"first hit stop")
	tick(&"attack")
	for i in 35:tick()
	check(hits.count(&"slam")==1,"confirmed pre-input ages only on active frames")
	label = "manual target"
	await start(false,false,1)
	chase(1)
	tick(&"attack",Vector3.BACK)
	for i in 55:tick()
	check(not hits.has(&"slam") and g.world.values.stamina(P)==4,"switch cannot borrow launch")
	label = "interruption"
	await start(false,false,1)
	tick(&"attack")
	for i in 8:tick()
	check(g.assassin.status(victim)==&"grabbed","entered hold")
	# A third capsule under the landing point breaks the paired descent.
	g.space.teleport(g.targets[1], Vector3(0,.008,0),Vector3.RIGHT)
	for i in 42:tick()
	check(not hits.has(&"slam") and g.world.values.stamina(P)==1,"unsafe landing cancels impact without refund")
	check(not g._airborne(P) and not g._airborne(victim),"release restores gravity")
	label = "active leap"
	g.practice_opening = &"leap"
	g.reset(Match.DUEL)
	await physics_frame
	for i in 37:tick()
	check(g._airborne(g.target) and not g.assassin.can_kick() and not g.assassin.can_grab(),"no borrowed leap")
	tick(&"launch")
	check(g.world.node_for(P)==&"idle","leap rejects F")

func second_opponent(delay: int, opposite := false) -> void:
	# The last crossover now lands on the opposite side. An opponent on
	# that side can still interrupt the descent by delaying its punch.
	for count in [0,3]:
		label = "third actor %d delay %d"%[count,delay]
		await start(false,false,1)
		var opponent := g.targets[1]
		g.space.teleport(opponent,Vector3(.84 if opposite else -1.,.008,-1.6),Vector3.BACK)
		await physics_frame
		tick(&"attack" if count==0 else &"launch")
		for i in delay:tick()
		g.report = g.world.step([{"actor":opponent,"intent":&"attack","ttl":1}])
		g.assassin.resolve()
		check(g.world.node_for(opponent)==&"cut1","independent opponent starts a real attack")
		if count>0:
			if not wait_for(&"kick3",9):return
			tick(&"attack")
		for i in 80:tick()
		var missed: bool = count==3 and not opposite
		check(g.world.values.health(P)==(100 if missed or (opposite and count==0) else 91),"third party punch reach")
		check(hits.count(&"slam")==int(count==0 or missed),"only a late punch interrupts the long route")
		check(g.world.values.stamina(P)==1 and g.world.values.health(opponent)==g.target_health,
				"no refund and no collateral damage")
		check(not g.assassin.held(victim) and not g._airborne(P) and not g._airborne(victim),
				"no stale hold after interruption")


func _run() -> void:
	root.add_child(g)
	for count in 4:
		await route(false,count)
		await route(true,count)
		if count in [0,3]:await no_finisher(count)
	await crossings(false)
	await crossings(true)
	await missed_pass()
	await blocked_pass()
	await negative_cases()
	await second_opponent(0)
	await second_opponent(8)
	await second_opponent(18,true)
	print("ASSASSIN AIR checks=",checks," failures=",failures)
	quit(int(failures>0))

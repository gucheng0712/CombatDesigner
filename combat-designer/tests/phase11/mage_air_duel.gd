extends "mage_duel.gd"
## Same match through U, real keyboard/mouse events, or MovieWriter.
const Flight = preload("res://samples/freestyle/mage_air_route.gd")
var volleys: Array[StringName]=[]
var heights: Array[float]=[]
var chains:=0
var peak:=0.
var airborne_since:=-1
var longest:=0
var ice_y:=-1.
var ice_steps:=0
var shatter:=0
var bounced:=false
var renewed:=false
var fired_in: Array[StringName]=[]
var casting_execution:=-1
var contact:=-1
var fire_branch:=false
var rebound_at:=-1
var caught:=false

func _run() -> void:
	# Optional second ending for the comparison. Earn fire instead of earth
	# using mouse events in the same fight, then jump to catch the return.
	fire_branch=OS.get_cmdline_user_args().has("--fire")
	if fire_branch:
		var presses:=Flight.TAPS.duplicate()
		for t in presses.keys():
			if t>=727:presses.erase(t)
		presses.merge({727:&"light",739:&"light",752:&"heavy",798:&"heavy",828:&"qte",
			847:&"light",851:&"release",892:&"jump",900:&"light",915:&"light",933:&"light",949:&"heavy"})
		var holds:=Flight.HOLDS.duplicate()
		holds.erase(796)
		holds[798]=17
		await _play(KEY_U,presses,{752:Vector3.RIGHT},holds,3)
		return
	await _play(KEY_U,Flight.TAPS,{},Flight.HOLDS)

func _observe(step: int) -> void:
	var g:=trial.game
	if step==1 and OS.get_cmdline_user_args().has("--clean"):_tap(KEY_F1)
	var m:=g.mage
	var v:=m.victim(E)
	if g._airborne(P):
		if airborne_since<0:airborne_since=step
		longest=maxi(longest,step-airborne_since+1)
	else:airborne_since=-1
	peak=maxf(peak,g.pos(P).y)
	if m.air.fired==step:
		fired_in.append(g.action)
		casting_execution=g._last_action
		print("CAST ",step," ",g.action," ",m.air.shot.get("rune",&"")," y=%.2f"%g.pos(P).y)
	if v.ice_until>step:
		if ice_y<0.:ice_y=g.pos(E).y
		if absf(g.pos(E).y-ice_y)<.012:ice_steps+=1
	if m.air.floor_hit==step:
		rebound_at=step
		# This route lands on a stone pier. Use the collision report, not
		# a zero-height assumption that only holds on the training floor.
		bounced=not m.air.wall_normal.is_zero_approx() if fire_branch else m.air.wall_normal.is_zero_approx() and absf(m.air.floor_pos.y-g.Courtyard.PIER_HEIGHT)<.02
		print("REBOUND ",step," world=",m.air.floor_pos," normal=",m.air.wall_normal)
	for e: Dictionary in g.report.events:
		if e.kind!=&"hit" or e.source!=P:continue
		if e.id in MatchAir.BOLTS:
			volleys.append(e.id)
			check(g._airborne(P) and g.action not in MatchAir.BOLTS,"projectile does not replace airborne action")
			check(casting_execution==g._last_action and m.air.fired<contact and contact<step,"launch, spear, rune in the same execution")
		else:contact=step
		if e.id==&"sky_chase":
			heights.append(g.pos(E).y)
			if m.air.renewed and g.pos(P).y>3.:renewed=true
		if e.id==&"sky_sting":chains+=1
		if rebound_at>0 and e.id==&"sky_arc" and g._airborne(P) and g._airborne(E):caught=true
		if e.id==&"meteor" and v.shattered_at==step:shatter=e.damage
		print("HIT ",step," ",e.id," action=",g.action," y=%.2f/%.2f damage=%d hp=%d"%[g.pos(P).y,g.pos(E).y,e.damage,g.world.values.health(E)])

const MatchAir = preload("res://samples/freestyle/mage_combat.gd")

func _verify(actions: Array[StringName],chain: Array[StringName]) -> void:
	for move in [&"vault",&"sky_chase",&"sky_arc",&"sky_spin",&"sky_sting",&"meteor"]:
		check(move in chain,"confirmed "+String(move))
	check(&"jump" in actions and chains>=2,"free jump and complete air strings")
	if fire_branch:
		check(volleys==[&"bolt_wind",&"bolt_water",&"bolt_fire"] and caught,"fire wall return into a free jump")
	else:
		check(volleys==[&"bolt_wind",&"bolt_water",&"bolt_earth",&"bolt_fire"],"four airborne affinities")
		check(fired_in==[&"sky_spin",&"sky_arc",&"sky_arc",&"sky_arc"],"launch concurrent with each stroke")
	check(ice_y>1. and ice_steps>=16 and shatter==35,"midair freeze stays put until early meteor")
	check(bounced,"rebound from the expected surface")
	check(renewed and longest>120 and heights.size()>=5,"wind earns a second ascent in one flight")
	print("AIR peak=%.2f longest=%d ice=%.2f hold=%d shatter=%d rebound="%[peak,longest,ice_y,ice_steps,shatter],bounced)

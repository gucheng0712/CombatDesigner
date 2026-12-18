extends "mage_duel.gd"
## Y and independent controller events both have to earn the four runes.
const Final = preload("res://samples/freestyle/mage_final_route.gd")
var parries:=0
var counters:=0
var rebound:=-1
var queued:=-1
var caught:=-1
var close_hit:=-1
var landing:=0
var previous:=&""
var shatter:=0
var peak:=0.
var rim:=0.

func _run() -> void:
	await _play(KEY_Y,Final.TAPS,Final.MOVES,Final.HOLDS)

func _observe(step: int) -> void:
	var g:=trial.game
	var m:=g.mage
	var air:=m.air
	var p:=g.pos(E)
	peak=maxf(peak,p.y)
	rim=maxf(rim,maxf(absf(p.x),absf(p.z)))
	if m.perfect_step==step:parries+=1
	if g.action!=previous:
		if previous==&"riposte" and g.action==&"sky_chase":
			check(g._airborne(E),"counter follows a real lift")
			counters+=1
		if previous==&"meteor" and g.action in [&"point",&"pierce"]:
			check(not g._airborne(P),"landing input starts on the floor")
			landing+=1
		previous=g.action
	if air.floor_hit==step and air.wall_normal.is_zero_approx():
		rebound=step
		print("BOUNCE ",step," ",air.floor_pos)
	if air.reserve_pierce and queued<0 and g._airborne(P):queued=step
	if air.fired==step:print("CAST ",step," ",g.action," ",air.shot.get("rune",&""))
	for e: Dictionary in g.report.events:
		if e.kind not in ["hit","block"]:continue
		if e.id==&"pierce" and air.return_hit and g._airborne(E):caught=step
		if e.id==&"flare" and caught>0:close_hit=step
		if m.victim(E).shattered_at==step and e.id==&"meteor":shatter=e.damage
		print("CONTACT ",step," ",e.kind," ",e.id," hp=",g.world.values.health(P),"/",g.world.values.health(E))

func _verify(_actions: Array[StringName],chain: Array[StringName]) -> void:
	for key in [&"stone",&"riposte",&"sky_chase",&"sky_arc",&"sky_spin",&"sky_sting",&"meteor",
			&"bolt_earth",&"pierce",&"flare",&"bolt_fire",&"gale",&"whorl",&"vault",&"bolt_wind",
			&"flow",&"bolt_water",&"finish"]:
		check(key in chain,"confirmed "+String(key))
	check(parries==2 and counters==2 and chain.count(&"sky_chase")==4,"two counter ascents and wind renewal")
	check(rebound>0 and queued>rebound and queued<caught and close_hit>caught,"reserve during rebound, catch, close")
	check(landing==2 and shatter==35,"two meteor follow-ups and a shatter")
	check(peak>3.4 and rim<=Stage.Match.LIMIT+.01,"bounded aerial motion")
	print("RETURN parries=",parries," counters=",counters," queued=",queued," caught=",caught,
		" flare=",close_hit," shatter=",shatter," peak=",peak," rim=",rim)

extends "mage_duel.gd"
## Same 450 HP duel, full scene and controls as mage_duel. No injected status.
const Chaser = preload("res://samples/freestyle/mage_chaser_route.gd")
var peak := 0.
var launch := 0.
var pursuit := 0.
var fire_gap := 0.
var closest := INF
var fire_travel := 0.
var fire_start := Vector3.ZERO
var previous := &""
var ice := 0
var shatter := 0
var countered := false
var down := false
var second_cast := false
var falling := false
var landed := false
var resist_step := 0
var punished := false
var intercepted := false

func _run() -> void:
	await _play(KEY_O,Chaser.TAPS)

func _observe(step: int) -> void:
	var g:=trial.game
	var v:=g.mage.victim(E)
	var gap:=g.pos(E).distance_to(g.pos(P))
	if v.wind_until>step:peak=maxf(peak,g.pos(E).y)
	if v.fire_until>step:
		if v.chaser_at==step:fire_start=g.pos(E)
		fire_gap=maxf(fire_gap,gap)
		fire_travel=maxf(fire_travel,g.pos(E).distance_to(fire_start))
	if v.ice_until>step and v.chaser_at==step:
		ice=step
		countered=previous==&"sweep"
	if v.shattered_at==step:shatter=step
	if v.resist_at==step and g.report.actors[E].behavior==&"crush":resist_step=step
	if v.grounded_until>step and g.action==&"bolt_earth":down=true
	if falling and not g._airborne(E) and v.grounded_until>step:landed=true
	for e: Dictionary in g.report.events:
		if e.kind==&"hit" and e.id==&"crush_strike" and e.actor==P and resist_step>0:
			punished=step-resist_step in range(1,8) and e.damage==18
		if e.kind!=&"hit" or e.source!=P:continue
		if e.id==&"pursue":
			launch=g.pos(E).y
			pursuit=g.pos(P).y
		if e.id==&"pierce":
			closest=minf(closest,gap)
			intercepted=fire_travel>2.8 and not g.push.velocity.has(E) and g.mage.air.wall_normal.is_zero_approx()
		if e.id==&"ascend":
			second_cast=g._airborne(P) and g.mage.slots==[&"earth"] and g.mage.release_end>step
		if second_cast and e.id==&"bolt_earth":
			falling=g.pos(E).y>.9 and g.space.bodies[E].velocity.y < -10. and g.mage.slots.is_empty()
		print("CONTACT ",step," ",e.id," gap=",snappedf(gap,.01)," hp=",g.world.values.health(E),
				" height=",snappedf(g.pos(E).y,.01)," posture=",v.posture)
	previous=g.report.actors[E].behavior

func _verify(_actions: Array[StringName],chain: Array[StringName]) -> void:
	for move in [&"riposte",&"whorl",&"bolt_fire",&"pierce",&"bolt_wind",&"pursue",&"ascend",
			&"bolt_earth",&"bolt_water",&"breaker",&"finish"]:
		check(move in chain,"confirmed "+String(move))
	check(launch>1. and pursuit>1.,"pursuit contacts above ground")
	check(peak>1.5,"second launch reaches full height")
	check(down,"earth pins target")
	check(second_cast and falling and landed,"wind then X earns release, earth catches the descent and grounds the elite")
	check(fire_gap>4. and fire_travel>2.8 and closest<2.1 and intercepted,"fire opens and pierce arrests the slide")
	check(countered and shatter>ice and shatter-ice<39,"freeze interrupts sweep then shatters")
	check(punished and &"hurt" in _actions,"crush punishes a resisted shot")
	print("RESULT peak=%.2f air=%.2f/%.2f gap=%.2f travel=%.2f contact=%.2f ice=%d break=%d" % [
			peak,launch,pursuit,fire_gap,fire_travel,closest,ice,shatter])

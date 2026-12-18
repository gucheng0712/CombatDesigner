extends "mage_duel.gd"
## Both paths drive the same full scene, including the screen-relative camera.
const Ground = preload("res://samples/freestyle/mage_ground_route.gd")
var lift := 0.
var draw := 0.
var orbit := 0.
var guards := 0
var parries := 0
var evades := 0
var thrusts := 0
var tide := 0.
var returning := 0.
var last := &""
var previous := &""
var last_frame := 0
var ice_cancel := false
var fire_cancel := false
var rebound_height := 0.

func _run() -> void:
	await _play(KEY_I,Ground.TAPS,Ground.MOVES)

func _observe(step: int) -> void:
	var g:=trial.game
	if Ground.TAPS.has(step):
		var axes: Vector3=Ground.MOVES.get(step,Vector3.ZERO)
		check(trial.hud.last_axes.is_equal_approx(axes.limit_length(1)),"input direction at step "+str(step))
	var gap:=g.pos(P).distance_to(g.pos(E))
	if g.push.in_rebound(E):rebound_height=maxf(rebound_height,g.pos(E).y)
	if g.action!=last:
		previous=last
		last=g.action
		if g.action==&"ward" and previous in [&"point",&"arc",&"reel"]:guards+=1
		if g.action==&"bolt_water" and previous==&"weight":
			var track:=g.config.graph.node_for(previous).definition.attack_for(previous)
			ice_cancel=last_frame<track.start_frame
		if g.action==&"bolt_fire" and previous==&"whorl":
			var track:=g.config.graph.node_for(previous).definition.attack_for(previous)
			fire_cancel=last_frame>=track.end_frame
	last_frame=g.frame
	if g.mage.perfect_step==step:parries+=1
	if g.mage.precise_step==step:evades+=1
	if g.action==&"riposte" and g.mage.step_direction().y<0:draw=maxf(draw,gap)
	for event: Dictionary in g.report.events:
		if event.kind!=&"hit" or event.source!=P:continue
		if event.id==&"pierce" and previous==&"riposte":
			lift=maxf(lift,g.pos(E).y)
			thrusts+=1
			if g.pos(E).y>.5:
				var tip: Vector3=trial._views[P].mage.blade_tip()
				check(tip.y>g.pos(E).y+.43,"pursuing thrust clears the feet of the raised target")
		if event.id in [&"pierce",&"flare"]:
			var edge: Vector3=trial._views[P].mage.blade_tip()
			var spark: Vector3=trial.rune_fx.sparks.back().p
			check(edge.distance_to(spark)<.51,"light on the striking edge "+str(step))
		if event.id==&"whorl":
			orbit=maxf(orbit,absf((g.pos(P)-g.start).dot(g.mage._line.cross(Vector3.UP))))
		if event.id==&"tide":tide=gap
		if event.id==&"flow":returning=gap
		print("HIT ",step," ",event.id," gap=%.2f lift=%.2f hp=%d"%[gap,g.pos(E).y,g.world.values.health(E)])

func _verify(_actions: Array[StringName],chain: Array[StringName]) -> void:
	for move in [&"point",&"arc",&"reel",&"gale",&"flare",&"flow",&"stone",&"riposte",&"whorl",
			&"bolt_fire",&"bolt_earth",&"bolt_wind",&"bolt_water",&"breaker",&"finish"]:
		check(move in chain,"confirmed "+String(move))
	print("GROUND guards=%d parries=%d evades=%d returns=%d lift=%.2f draw=%.2f orbit=%.2f tide=%.2f flow=%.2f"%[
		guards,parries,evades,thrusts,lift,draw,orbit,tide,returning])
	check(guards>=2 and parries==3,"attack guard cancels and perfect wards")
	check(evades==2 and orbit>1.4,"evade into a flank sweep")
	check(thrusts==2 and lift>.52 and draw>3.3,"thrust catches both compressed and extended answers")
	check(tide>2. and returning>1.2 and tide-returning>.65,"withdraw then return")
	check(ice_cancel and fire_cancel,"ice cancels heavy startup and fire cancels sweep recovery")
	check(rebound_height>1.,"fire knocks the elite into the boundary and back into the air")

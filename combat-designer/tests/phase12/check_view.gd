extends SceneTree
## Sample the actual live view on both sides of the key Timeline boundaries.
const Trial := preload("res://samples/freestyle/flow_trial.gd")
const Match := Trial.Match
var trial := Trial.new()
var checks := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:return
	failures += 1
	printerr("FAIL ",label," step=",trial.game.world.world_step)


func tick(count := 1) -> void:
	for i in count:trial._physics_process(1./60.)


func impulse() -> Vector2:
	var base := trial.impact_camera.base
	var delta := (base.global_position-trial.camera.global_position)*100./trial.camera.size
	return Vector2(delta.dot(base.global_basis.x), -delta.dot(base.global_basis.y))


func leaders() -> void:
	var view := trial.bell_view
	var game := trial.game
	trial._reset(Match.SQUAD)
	await physics_frame
	check(view._tells.size() == 3 and view._tells.captain.hp == 300
			and trial._views.captain.target._mantle != null, "captain armour and HP")
	var screen := Vector2(1280,720)
	check(not view.Bars.edge(screen*.5,screen).is_finite()
			and view.Bars.edge(Vector2(1440,360),screen).x > 1200., "edge cue only outside safe area")
	for i in 190:
		tick()
		if view._tells.captain.fan:break
	var fan: ShaderMaterial = view._tells.captain.fan
	check(fan != null and fan.get_shader_parameter("angles").y > PI*.5, "fan reflects authored sweep arc")
	trial._reset(Match.BOSS)
	await physics_frame
	var rig = trial._views.warden.target._warden
	var tell = view._tells.warden
	check(not rig._core.visible and not view._echo.visible,"intact shell before half health")
	tick(19)
	check(tell.lane.visible and tell.lock and not tell.bell, "locked shoulder lane")
	tick(12)
	check(tell.struck == 31 and rig.beat.track_id == &"ram_strike","shoulder follows Timeline")
	var hammer: Vector3 = rig._hammer.position
	tick(7)
	check(not tell.visible and rig._hammer.position.is_finite() and hammer.is_finite(),"shoulder recovery")
	for i in 220:
		tick()
		if game.boss.armored():break
	check(game.boss.armored() and rig._vow.emission.r > 1. and tell.heavy, "overhead guard flashes at armour onset")
	trial._reset(Match.BOSS)
	await physics_frame
	game.world.values.commit(&"warden",0,-500)
	game.report = game.world.snapshot()
	rig = trial._views.warden.target._warden
	tick(7)
	var brace: float = trial._views.warden.target._chest.position.y
	check(not rig._core.visible and not view._rupture.visible, "warden braces before the bell splits")
	tick()
	var split = view._rupture
	check(split.visible and not split.broken and split.birth == game.encounter.phase_at+7,
			"bronze fracture starts on the split beat")
	var fragment: Vector3 = split.pieces[0].position
	tick(12)
	check(rig._core.visible and rig._plates[1].position.z > .05, "second phase exposes the inner bell")
	check(trial._views.warden.target._chest.position.y > brace+.18
			and split.pieces[0].position.x < fragment.x-.3, "warden rises as the band flies apart")
	tick(70)
	var follow: Dictionary = game.encounter.echo
	check(not follow.is_empty() and view._echo.visible, "separate echo projection")
	var due: int = follow.due
	var point := view._echo.position
	for step in 60:
		var shoulder: Dictionary = game.encounter.cues.get(&"warden",{})
		if shoulder.get("move") == &"ram" and shoulder.locked:break
		tick()
	check(game.encounter.cues.get(&"warden",{}).get("locked",false) and not trial.hud.echo_hint().contains("引肩撞"),
			"shoulder is committed, prompt for actual ring position")
	tick(due-game.world.world_step-21)
	check(not split.visible and not view._echo.lock and view._echo.warning.get_shader_parameter("echo"),
			"transition fragments cleared before the echo countdown")
	tick()
	check(view._echo.lock and is_equal_approx(view._echo.warning.get_shader_parameter("charge"),76./96.),
			"echo closes inward for its last twenty steps")
	check(trial.hud.echo_hint().contains("离开旧印"), "warn while inside the mark")
	tick(19)
	check(trial.hud.echo_hint().contains("0.1 s"), "never announce zero before the hit")
	check(view._echo.position == point and view._echo.lock and view._echo.struck < 0,"echo stays anchored")
	tick()
	check(trial.hud.echo_hint().is_empty(), "no stale prompt after the hit")
	check(view._echo.struck == due and game.encounter.echo.is_empty()
			and impulse().is_equal_approx(Vector2(0,1.02)), "one echo feedback on entity retirement")
	trial._reset(Match.BOSS)
	await physics_frame
	check(not view._echo.visible and not trial._views.warden.target._warden._core.visible
			and not view._rupture.visible and impulse().is_zero_approx(), "restart clears the crack and echo")
	trial._reset(Match.BOSS,true)
	await physics_frame
	for i in 360:
		tick()
		if game.boss.broken():break
	check(game.boss.broken() and view._rupture.visible and view._rupture.broken
			and view._rupture.birth == game.boss.break_at, "cyan fracture follows a real posture break")
	var at := view._rupture.position
	tick(21)
	check(not view._rupture.visible and view._rupture.position == at, "fracture stays behind and clears")
	for i in 400:
		tick()
		if game.encounter.cues.get(&"warden",{}).get("move") == &"bell":break
	check(game._step < game.boss.recovery_end and trial.hud.threat_hint().contains("抗控"),
			"do not advise interrupting the protected bell after armour recovery")


func squad() -> void:
	var view := trial.bell_view
	var game := trial.game
	trial._reset(Match.SQUAD,true)
	await physics_frame
	var base := trial.impact_camera.base
	var pitch := base.rotation.x
	var previous := base.size
	var worst_zoom := 0.
	var worst_pitch := 0.
	var launched := {}
	var least_gap := INF
	var hero_gap := INF
	var faded_piece := false
	var clear_after := false
	var frame_ok := true
	var screen := trial.get_viewport().get_visible_rect().size
	for step in range(1,254):
		tick()
		worst_zoom = maxf(worst_zoom,absf(base.size-previous))
		worst_pitch = maxf(worst_pitch,absf(base.rotation.x-pitch))
		previous = base.size
		var mid := base.unproject_position(game.pos(Match.HERO)+Vector3.UP)/screen
		frame_ok = frame_ok and Rect2(.1,.16,.8,.68).has_point(mid)
		if step==12:
			check(game.encounter.cues.bell_1.preparing and not view._tells.bell_1.visible
					and not trial.hud.threat_hint().contains("落钟"),"preparation is not a floor warning")
		if step==36:
			check(trial.hud.threat_hint().contains("领队") and game.target==&"fist_1",
					"attacker is identified separately from selected target")
		for hit: Dictionary in game.report.events:
			if hit.kind=="hit" and hit.id==&"rise_12":launched[hit.actor]=true
		if step>=110:
			var origin := base.unproject_position(game.pos(Match.HERO))
			for id in game.targets:
				var gap := origin.distance_to(base.unproject_position(game.pos(id)))
				hero_gap = minf(hero_gap,gap/screen.y)
			var partial := view._foreground.any(func(p):return p.transparency>.1)
			if partial:faded_piece=true
			elif faded_piece:clear_after=true
		if step==152:
			for id in game.targets:
				for other in game.targets:
					if id == other:continue
					var delta := base.unproject_position(game.pos(id))-base.unproject_position(game.pos(other))
					least_gap = minf(least_gap,delta.length()/screen.y)
			check(game.pos(&"bell_1").y>game.pos(&"captain").y+.15,"different launch arcs")
	print("SQUAD closest root gap as a fraction of screen height ",hero_gap)
	check(hero_gap>.105,"gather and plunge preserve the near side of the group")
	check(faded_piece and clear_after,"crossing armour clears the sword helmet and returns to opaque")
	check(launched.size()==3 and least_gap>.10,"three distinct airborne roots from real hits")
	check(worst_pitch<.001 and worst_zoom<.043,"stable pitch and bounded framing speed")
	check(frame_ok,"hero stays in the playable area during the side step, pull and chase")
	trial._reset(Match.MIXED)
	check(view._foreground.is_empty() and view._hold_size==0 and game._gather_slots.is_empty(),"framing hold and slots reset")


func _run() -> void:
	root.add_child(trial)
	trial.set_physics_process(false)
	var view := trial.bell_view
	var game := trial.game
	trial._reset(Match.MIXED)
	await physics_frame
	var fist: Node3D = view._tells.fist_1
	var bell: Node3D = view._tells.bell_1
	check(view._bars.visible and fist.hp == 120 and bell.hp == 90, "per-instance HP")
	tick(12)
	check(fist.visible and bell.visible and not fist.bell and bell.bell, "two simultaneous tells")
	check(is_equal_approx(fist.scale.x, game.encounter.cues.fist_1.radius)
			and is_equal_approx(bell.scale.x, 1.3), "distinct danger boundaries")
	tick(13)
	check(fist.struck == 25 and absf(impulse().length()-.52)<.001, "punch contact and shake")
	tick()
	check(not bell.visible and bell.struck < 0, "rescheduled bell leaves no projected hazard")
	trial._reset(Match.BELL)
	await physics_frame
	bell = view._tells.bell_1
	tick(24)
	check(not bell.warning.get_shader_parameter("locked"), "dashed ring before lock")
	tick()
	var locked := bell.position
	check(bell.warning.get_shader_parameter("locked"), "solid ring at lock")
	game.space.teleport(Match.HERO,Match.flat(locked)+Vector3(.74,.008,0),Vector3.RIGHT)
	tick(24)
	check(bell.position == locked and bell.shell.visible, "fixed point after caster commits")
	check(bell.struck < 0 and impulse().is_zero_approx(), "no shake on birth")
	tick()
	check(bell.struck == 50 and is_zero_approx(bell.warning.get_shader_parameter("impact")),
			"impact and first skill sample coincide")
	check(impulse().is_equal_approx(Vector2(0,.82)), "independent skill shakes downwards")
	trial._reset(Match.MIXED)
	await physics_frame
	check(not view._tells.bell_1.visible and impulse().is_zero_approx(), "restart clears residuals")
	game.queue(&"attack")
	tick(12)
	fist = view._tells.fist_1
	check(fist.hp < 120 and fist.hp == game.world.values.health(&"fist_1")
			and view._tells.bell_1.hp == 90, "only the struck target loses HP")
	check(not fist.visible, "interrupt clears punch warning")
	await leaders()
	await squad()
	trial._reset(0)
	check(view._tells.is_empty() and not view._bars.visible, "return to training removes overlay")
	trial.free()
	await process_frame
	print("P12 VIEW checks=",checks," failures=",failures)
	quit(1 if failures else 0)

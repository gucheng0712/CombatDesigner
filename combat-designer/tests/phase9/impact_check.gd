extends SceneTree
## Rendering inputs come from the same fixed physics loop as the sample.
const Scene = preload("res://samples/freestyle/flow_trial.tscn")
const Stage = preload("res://samples/freestyle/flow_trial.gd")
const Hero := Stage.HERO
var trial: Stage
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, message: String) -> void:
	checks += 1
	if ok:return
	failures += 1
	printerr("FAIL ",message," at ",trial.game.world.world_step)


func _run() -> void:
	trial = Scene.instantiate()
	root.add_child(trial)
	trial.set_physics_process(false)
	await physics_frame
	poses()
	for mode in [0,1]:
		trial._reset(mode,true)
		await physics_frame
		drill(mode)
	trial._reset(0)
	check(trial.fx._active.is_empty() and trial.fx._blade.is_empty() and not trial.fx._bow, "reset effects")
	check(trial.hud._recent_hits.is_empty() and trial._last_accent.is_empty(), "reset target bars and audio")
	interruption()
	print("IMPACT checks=",checks," failures=",failures)
	quit(1 if failures else 0)


func poses() -> void:
	var view: Stage.View = trial._views[Hero]
	var marks := Stage.View.CONTACT.duplicate()
	marks.merge({&"counter":14, &"burst":16, &"final":8})
	for action: StringName in marks:
		var last: int = marks[action]
		var duration := trial.game.config.graph.node_for(action).definition.frame_count
		for frame in range(last+1):
			view.pose(action,frame,duration,Vector3.FORWARD,false)
		# On contact the sword should be in front, not still loading at the hip.
		var tip := view.to_local(view.sword_edge())
		check(tip.z < -1.4 and absf(tip.x)<.42 and tip.y>.30, "blade at contact " + action)


func drill(mode: int) -> void:
	var game := trial.game
	var fx := trial.fx
	var stop := {&"burst":0, &"final":0}
	var count := {&"burst":0, &"final":0}
	var stop_error := 0.
	var max_gap := 0.
	var previous := Vector3.ZERO
	var hits := 0
	var anchors := 0
	var last_bow: Stage.FX.Effect
	var samples := 0
	var crosses := 0
	var full_crosses := 0
	var contact_frames := 0
	var seen := {}
	for i in 430:
		trial._physics_process(1./60.)
		var view: Stage.View = trial._views[Hero]
		var tip := view.sword_edge()
		if game._frozen:
			stop_error = maxf(stop_error,previous.distance_to(tip))
			if stop.has(game.action):stop[game.action]+=1
		previous = tip
		if fx._bow and game.action in stop and fx._bow.execution==game.report.actors[Hero].execution:
			last_bow = fx._bow
			var distance := (view.position-last_bow.pos).dot(last_bow.facing)
			max_gap = maxf(max_gap,absf(last_bow.head-distance))
			samples += 1
		for effect in fx._active:
			if effect.kind == &"finish" and effect.age == 1:
				crosses+=1
				if effect.variant==0:full_crosses+=1
		for event: Dictionary in game.report.events:
			if event.kind!="hit" or event.source!=Hero:continue
			hits+=1
			if count.has(game.action):
				count[game.action]+=1
				if not seen.has(game.action):
					seen[game.action]=game.world.world_step
					check(game.report.actors[Hero].freeze==(2 if game.action==&"burst" else 5), "first contact "+game.action)
				if game.report.actors[event.actor].freeze==1:contact_frames+=1
			if not event.has("surface_point"): continue
			for effect in fx._active:
				if effect.age==1 and effect.kind in [&"hit",&"finish"] and effect.pos.is_equal_approx(event.surface_point):
					anchors+=1
					break
	check(hits==(14 if mode==0 else 23) and anchors==hits,"a surface accent for every hit")
	check(samples>=30 and max_gap<.0001,"bow follows actual travel")
	check(stop_error<.0001,"sword tip stays still throughout hit stop")
	check(stop[&"burst"]==2 and stop[&"final"]==5,"exactly one attacker stop per segment")
	check(crosses==count[&"final"] and full_crosses==1,"one full cross, independent smaller crosses")
	check(contact_frames==count[&"burst"]+count[&"final"],"all struck targets keep their freeze")
	check(trial.hud._recent_hits.is_empty()==(mode==0),"additional damage bars only in the crowd")
	print("DRILL mode=",mode," hits=",hits," freezesteps=",stop," samples=",samples," max_gap=",max_gap," tip_drift=",stop_error)


func interruption() -> void:
	var fx := trial.fx
	fx.wake(Vector3.ZERO,Vector3.RIGHT,41)
	fx.follow_wake(41,Vector3.RIGHT*.65)
	var wake := fx._bow
	fx.follow_wake(42,Vector3.RIGHT*4.)
	fx.tick()
	check(not fx._bow and is_equal_approx(wake.head,.65) and wake.age==1,"detached wake fades where interrupted")
	check(not trial.impact_camera._active, "a trail alone cannot trigger shake")

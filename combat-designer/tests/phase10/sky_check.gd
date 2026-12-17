extends "assassin_presentation_check.gd"
## Match the real P route against the Timeline reference, including all stops.
## MovieWriter only records the playable scene, with the ordinary combat SFX.
const P := Match.HERO
const E := Match.Duel.ID
const Timeline = preload("res://addons/combat_designer/editor/pose_preview.gd")
const Lotus = Stage.Lotus
var movie := false
var output := ""
var timeline: Timeline


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--movie":movie = true
		if arg.begins_with("--evidence-dir="):
			output = arg.trim_prefix("--evidence-dir=")
			DirAccess.make_dir_recursive_absolute(output)
	trial = Scene.instantiate()
	root.add_child(trial)
	trial.set_physics_process(false)
	trial.set_process_input(false)
	trial.game.loadout = Match.SHADOW
	if not movie:
		timeline = Timeline.new()
		root.add_child(timeline)
		test_actions()
	for count in [3,0,1,2]:
		await shoot(count)
	if not movie:
		await interrupt_throw()
		timeline.free()
	trial.sounds.reset()
	trial.free()
	print("SKY checks=",checks," failures=",failures)
	quit(1 if failures else 0)


func test_actions() -> void:
	var model = timeline.model
	for action: StringName in [&"launch",&"kick1",&"kick2",&"kick3"]:
		var def := Match.SHADOW.graph.node_for(action).definition
		var hit := def.attack_for(action).start_frame
		timeline.show_frame(def,hit)
		var head: Transform3D = model._elite._head.global_transform
		check(model._elite.visible and timeline.observation().pose.get("cue")=="命中","paired local contact")
		timeline.show_frame(def,hit+5)
		if action in KICKS:
			check(model._elite.position.z>0.,"target behind the exit on the original strike axis")
		timeline.show_frame(def,hit)
		check(head.is_equal_approx(model._elite._head.global_transform),"scrub restores reaction")
	timeline.show_frame(Match.BLADE.graph.node_for(&"idle").definition,0)
	check(not model._elite.visible and not timeline._pair_row.visible,"no stale partner on Iris")


func compare(samples: Array[Dictionary], index: int) -> void:
	var game := trial.game
	var row := samples[index]
	var p := game.pos(P)
	var v := game.pos(E)
	var delta := p-Match.flat(v)
	check(row.clip==game.action and delta.distance_to(row.hero)<.014 and absf(v.y-row.foe.y)<.014,
			"%s f%d relative position including hit stop" % [row.clip,row.frame])
	var slider := timeline._pair_step
	slider.value = index
	var model = timeline.model
	var world := Basis(Vector3.UP,PI*.5)
	check(model._assassin.position.distance_to(world*delta)<.014 and
			model._elite.position.distance_to(Vector3.UP*v.y)<.014,"both preview roots")
	check(model._assassin.basis.z.dot(world*trial._views[P].basis.z)>.999 and
			model._elite.basis.z.dot(world*trial._views[E].target.basis.z)>.999,
			"%s f%d pair facing"%[row.clip,row.frame])
	check(trial.impact_camera.base.global_basis.x.dot(Vector3.RIGHT)>.9,"fixed camera yaw")
	if row.cue == "首次触地":
		check(model._elite._chest.global_basis.y.y<-.98 and
				trial._views[E].target._chest.global_basis.y.y<-.98,"inverted at impact")


func shoot(count: int) -> void:
	trial._reset(0, true)
	var route := trial.route as Stage.ShadowRoute
	route.finish_after = count
	var game := trial.game
	game.world.trace_capacity = 8192
	trial.hud.visible = false
	trial.hud.tips = false
	await physics_frame
	var samples: Array[Dictionary] = []
	if timeline:
		timeline.show_frame(game.config.graph.node_for(&"launch").definition,0)
		timeline._pair_choice.select(count+1)
		timeline._pair_choice.item_selected.emit(count+1)
		timeline._pair_step.value = 0
		samples = timeline._samples
		check(samples.size()>40,"whole combo preview")
	print("START ",count," ",Engine.get_physics_frames())
	var records := []
	var first := -1
	var impacts := 0
	var peak := 0.
	for i in 220:
		if movie:await physics_frame
		trial._physics_process(1./60.)
		if movie and not DisplayServer.window_can_draw():
			RenderingServer.force_draw(false,1./60.)
		if game.action==&"launch" and first<0:first=game._step
		if first>=0 and game._step-first < samples.size():compare(samples,game._step-first)
		for ev: Dictionary in game.report.events:
			if ev.kind != "hit":continue
			records.append([game._step,ev.id,ev.damage])
			var pulse := trial.impact_camera._active
			if ev.id==&"slam":
				impacts += 1
				check(game.report.spatial.movement[E].landed and pulse and pulse.strength>peak,
						"first touchdown alone has the strongest shake")
				check(game.report.actors[P].freeze==5 and game.report.actors[E].freeze==5,"shared stop")
			elif pulse:peak=maxf(peak,pulse.strength)
		if not trial.route:break
	check(route.complete and route.failure.is_empty() and impacts==1,"complete route, one touchdown")
	check(trial.hud._air_damage==[54,62,72,86][count],"unchanged aerial damage")
	var report := trial.build_trace(game.config.graph,game.config.graph.revision())
	var beats := []
	for row: Dictionary in report.records:
		if row.phase=="assassin" and row.reason in ["launched","kick1","kick2","kick3","pass_exit","catch","touchdown"]:
			check(row.target_actor==E and row.launch_execution>0 and row.has("track"),"trace origin and target")
			beats.append(row.world_step-first)
	check(beats.size()==3+count*2,"launch, hits, exits, catch, touchdown")
	if timeline and not samples.is_empty():
		var cues := []
		for j in samples.size():
			if j>0 and is_same(samples[j],samples[j-1]):continue
			if samples[j].cue in ["命中","穿出","锁定","首次触地"]:cues.append(j)
		check(cues==beats,"sampled markers match actual trace %s vs %s"%[cues,beats])
		var slider := timeline._pair_step
		var model = timeline.model
		slider.value = beats[-1]
		var helmet: Transform3D = model._elite._head.global_transform
		slider.value = 0
		slider.value = beats[-1]
		check(helmet.is_equal_approx(model._elite._head.global_transform) and timeline.observation().areas.is_empty(),
				"rewind to contact without single-action hitboxes")
	print("END ",count," ",game.world.world_step," ",records)
	if not output.is_empty():
		var log := FileAccess.open(output.path_join(str(count)+".json"),FileAccess.WRITE)
		report.hits = records
		log.store_string(JSON.stringify(report)+"\n")


func interrupt_throw() -> void:
	trial._reset(0,true)
	await physics_frame
	var game := trial.game
	game.world.trace_capacity = 8192
	var wall := StaticBody3D.new()
	var box := CollisionShape3D.new()
	box.shape = BoxShape3D.new()
	wall.add_child(box)
	var bursts := 0
	for i in 190:
		trial._physics_process(1./60.)
		if game.action==&"slam" and game.frame==Lotus.INVERT:
			wall.position = Match.flat(game.pos(E))
			trial.add_child(wall)
			await physics_frame
		for effect in trial.fx._active:
			if effect.kind==&"slam":bursts+=1
		if wall.is_inside_tree() and game.action==&"fall":break
	check(wall.is_inside_tree() and game.action==&"fall","new obstacle interrupts a descending pair")
	wall.free()
	for i in 45:
		trial._physics_process(1./60.)
		for effect in trial.fx._active:
			if effect.kind in [&"slam",&"vortex"]:bursts+=1
	var report := trial.build_trace(game.config.graph,game.config.graph.revision())
	check(bursts==0 and not report.records.any(func(r):return r.get("reason")=="touchdown" or (r.get("segment")==&"slam" and r.get("camera_fired",false))),"no false impact, vortex or shake")

extends "ground_check.gd"
## Change only presentation in a private copy and replay the original flurry.
const Session = preload("anchor_session.gd")
const Document = Session.Document
const FX = Stage.FX


func edit(role: CDCharacterConfig, action: StringName, duration: int) -> CDCharacterConfig:
	var session := Session.new()
	var definition: CDBehaviorDef = role.graph.node_for(action).definition
	session.track_id = &"guard"
	check(session.doc.open_file(definition.resource_path),"open guard track")
	root.add_child(session)
	var view := session.preview
	var toggle := view.find_child("AnchorPreview",true,false) as Button
	var slider := view.find_child("AnchorStep",true,false) as HSlider
	var spin := session.fields.form.find_child("Field_anchor_hold_frames",true,false) as SpinBox
	check(spin and spin.value == duration,"authored spark lifetime")
	toggle.button_pressed = true
	var model = view.model
	var spark = model._clash
	slider.value = 3
	var first: Vector3 = view.observation().pose.anchor
	var pose: Transform3D = model._actor._body.transform
	check(spark._active.size()==1 and spark._active[0].pos==first and
			spark._active[0].kind==(&"parry" if action==&"guard" else &"guard"),"clash variant and fixed point")
	slider.value = duration
	check(spark._active.is_empty(),"seek to the first step after the effect")
	slider.value = 3
	check(spark._active.size()==1 and spark._active[0].pos==first and
			pose.is_equal_approx(model._actor._body.transform),"seeking backwards does not accumulate sparks or blend poses")
	spin.value = 0
	check(session.duration()==0 and spark._active.is_empty(),"turn off selected effect")
	session.history.undo()
	check(session.duration()==duration and spark._active.size()==1,"Undo restores effect")
	session.history.redo()
	check(session.duration()==0 and spark._active.is_empty(),"Redo clears effect")
	var file := "user://ground-%d-%d.tres" % [OS.get_process_id(),Time.get_ticks_usec()]
	check(session.doc.save_file(file),"save isolated draft")
	var saved := Document.new()
	check(saved.open_file(file) and saved.saved_test_error().is_empty(),"reopen saved guard")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	var copy := role.duplicate() as CDCharacterConfig
	copy.graph = role.graph.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL)
	copy.graph.node_for(action).definition = saved.draft
	check(FX.clash_track(saved.draft).anchor_hold_frames==0 and role.graph.revision()!=copy.graph.revision(),
			"effect data survives and identifies the new revision")
	view.show_frame(definition,1,null,&"link")
	check(not toggle.button_pressed and spark._active.is_empty() and not model._elite.visible,
			"leaving the track clears the preview")
	session.history.free()
	session.free()
	return copy


func _run() -> void:
	trial = GroundTrial.new()
	root.add_child(trial)
	trial.set_physics_process(false)
	await physics_frame
	var blade := edit(Match.BLADE,&"guard_hold",10)
	blade = edit(blade,&"guard",17)
	trial.game.loadout = blade
	tap(KEY_6)
	await physics_frame
	for step in range(1,91):
		pilot("iris",step)
		tick()
		if step in [20,53]:
			check(trial.game.was_blocked and (E in trial.game.parried)==(step==53),"same guard and parry steps")
			check(not trial.fx._active.any(func(e):return e.kind in [&"parry",&"guard"]),"saved zero duration")
	check(trial.game.world.values.health(P)==100 and trial.game.world.values.health(E)==422,
			"same riposte damage without sparks")
	trial.free()
	print("GROUND_EDITOR checks=",checks," failures=",failures)
	quit(1 if failures else 0)

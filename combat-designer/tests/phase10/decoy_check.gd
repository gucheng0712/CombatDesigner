extends "test_trial_check.gd"
## Exercise the real Timeline field, seek, Undo/Redo and Test. All edits
## and saves are made to a private copy, never to the production resource.
const Document = preload("res://addons/combat_designer/editor/timeline_document.gd")
const AnchorSession = preload("anchor_session.gd")


func edit_role() -> CDCharacterConfig:
	var panel := AnchorSession.new()
	var role := Match.SHADOW
	var source: CDBehaviorDef = role.graph.node_for(&"substitute").definition
	check(panel.doc.open_file(source.resource_path),"open substitute")
	root.add_child(panel)
	var preview := panel.preview
	var toggle := preview.find_child("AnchorPreview",true,false) as Button
	var slider := preview.find_child("AnchorStep",true,false) as HSlider
	var field := panel.fields.form.find_child("Field_anchor_hold_frames",true,false) as SpinBox
	check(field != null and field.value == 15. and not toggle.button_pressed,"original hold, normal pose by default")
	toggle.button_pressed = true
	slider.value = 0
	var model := preview.model
	var wood = model._assassin.assassin._log
	var start: Vector3 = wood.trunk.global_position
	check(wood.visible and start.y > .95 and not model._assassin.assassin.rig.visible,"waist-height contact")
	slider.value = 6
	var behind: Vector3 = model._assassin.position
	check(behind.z > 1. and wood.trunk.global_position.y < start.y,"character already behind as wood falls")
	slider.value = 13
	check(is_equal_approx(wood.trunk.position.y,.29),"land on contact +13")
	slider.value = 28
	check(wood.visible and is_equal_approx(wood.trunk.material_override.get_shader_parameter("opacity"),1.),
			"original holds until +28")
	field.value = 9
	check(panel.duration() == 9 and not wood.visible and slider.max_value == 28,"shorter hold in live preview")
	panel.history.undo()
	check(panel.duration() == 15 and wood.visible and slider.max_value == 34,"undo restores pose at same age")
	panel.history.redo()
	check(panel.duration() == 9 and not wood.visible,"redo")
	slider.value = 0
	check(wood.visible and wood.trunk.global_position.is_equal_approx(start),"backward seek starts fresh")
	slider.value = 6
	check(model._assassin.position.is_equal_approx(behind),"same swap endpoint after edit")
	preview.show_frame(panel.doc.draft,2,null,&"link")
	check(not wood.visible and not toggle.button_pressed and not model._elite.visible
			and not model._assassin.assassin.hidden_stance,"no leftover effect or invisibility")
	var file := "user://decoy-%d-%d.tres" % [OS.get_process_id(),Time.get_ticks_usec()]
	check(panel.doc.save_file(file),"save temporary resource")
	var saved := Document.new()
	check(saved.open_file(file) and saved.saved_test_error().is_empty(),"reload valid edit")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	var copy := role.duplicate() as CDCharacterConfig
	copy.graph = role.graph.duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL)
	copy.graph.node_for(&"substitute").definition = saved.draft
	check(copy.graph.revision() != role.graph.revision() and source.find_window(&"counter").anchor_hold_frames == 15,
			"revision identifies isolated edit")
	panel.history.free()
	panel.free()
	return copy


func exchange(role: CDCharacterConfig, hold: int, wall := false) -> Array:
	trial._selection = role
	trial._revision = role.graph.revision()
	var game := trial.game
	game.loadout = role
	press(KEY_G)
	if wall:
		game.space.teleport(P, Vector3(0,.008,-4.24), Vector3.FORWARD)
		game.space.teleport(E, Vector3(0,.008,-5.94), Vector3.BACK)
	await physics_frame
	var rig = trial._views[P].assassin
	tick(24)
	check(not rig._log,"no log before impact")
	tick(1)
	var start := game.pos(P)
	var wood = rig._log
	if hold < 0:
		check(not wood and game.world.values.health(P)==88,"expired counter has no effect")
		return []
	check(wood and wood.age == 0 and wood.global_position == start,"impact fixes the world origin")
	tick(6)
	check(game.assassin.hidden != wall and rig.hidden_stance != wall and rig.rig.visible,
			"only a valid rear slot grants concealment")
	if wall:check(game.pos(P).distance_to(start)<.01,"blocked caster returns to the same side")
	tick(7)
	check(trial._paused and wood.age == 13,"G paused on landing")
	tick(10)
	check(wood.age == 13,"frozen preview does not advance the drop")
	for age in range(14,35):
		press(KEY_F7)
		tick(1)
		check(wood.age == mini(age,13+hold+6) and wood.global_position == start
				and wood.visible == (age < 13+hold+6),"one step per F7, including after swap")
	var rows: Array = trial._trace_report().records.filter(func(row: Dictionary) -> bool:
		return row.phase == "assassin" and row.reason == "substitute")
	check(rows.size()==1 and rows[0].world_step==25 and rows[0].segment==&"ram_strike"
			and rows[0].anchor == start and rows[0].anchor_hold_frames==hold,"actual counter and anchor in Trace")
	return [game.world.world_step,game.pos(P),game.pos(E),game.world.values.health(P),
			game.world.values.stamina(P),game.assassin.hidden_steps]


func _run() -> void:
	var shorter := edit_role()
	var role := Match.SHADOW
	trial.request = {"graph_path":role.graph.resource_path, "character_path":role.resource_path,
			"resource_path":role.graph.node_for(&"substitute").definition.resource_path,"revision":role.graph.revision()}
	root.add_child(trial)
	trial.set_physics_process(false)
	var original := await exchange(role,15)
	var changed := await exchange(shorter,9)
	check(original == changed and changed[3] == 100 and changed[4] == 8,"edit changes only the lifetime")
	await exchange(role,15,true)
	await exchange(Timeline.with_end(role,&"substitute",&"counter",8),-1)
	trial.game.loadout = role
	trial.game.trial_opening = &"sweep"
	trial._reset(Match.DUEL)
	await physics_frame
	tick(29)
	press(KEY_2)
	tick(8)
	check(trial.game.world.values.health(P) < 100 and not trial._views[P].assassin._log,
			"an in-window sweep cannot summon the log")
	trial.free()
	print("DECOY checks=",checks," failures=",failures)
	quit(1 if failures else 0)

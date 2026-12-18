extends SceneTree
## Runtime side of tools/phase12/check_editor.sh. Can run alone on the shipped
## actions. Exercise the actual Test scene without changing the user's trace.
const Match = preload("res://samples/freestyle/flow_match.gd")
const Preview = preload("res://samples/freestyle/preview_adapter.gd")
const Trace = preload("res://addons/combat_designer/editor/graph_trace.gd")
const TRACE := "combat_designer/authoring/trace_file"
const BELL := Match.Encounter.BELL
const FIST := Match.Encounter.FIST

class Trial extends "res://samples/freestyle/test_trial.gd":
	var role := Match.Encounter.BELL
	var move := &"bell"

	func _resolve_selection() -> String:
		return _select_request({"character_path":role.resource_path, "graph_path":role.graph.resource_path,
			"revision":role.graph.revision(), "resource_path":role.graph.node_for(move).definition.resource_path})

var trial := Trial.new()
var checks := 0
var failures := 0
var release := 48
var output := ""


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--release="):release = arg.trim_prefix("--release=").to_int()
		if arg.begins_with("--out="):output = arg.trim_prefix("--out=")
	call_deferred("_run")


func check(ok: bool, note: String) -> void:
	checks += 1
	if ok:return
	printerr("FAIL ", note)
	failures += 1


func press(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	trial._input(event)
	event.pressed = false
	trial._input(event)


func tick(count := 1) -> void:
	for i in count:trial._physics_process(1./60.)


func preview() -> void:
	var view := Preview.new()
	root.add_child(view)
	view.build(true)
	var bell := BELL.graph.node_for(&"bell").definition
	var fist := FIST.graph.node_for(&"punch").definition
	check(CDCharacterConfig.for_action(bell.resource_path) == BELL, "Timeline resolves the caster")
	check(CDCharacterConfig.for_action(fist.resource_path) == FIST, "Timeline resolves the guard")
	view.preview_pose(bell,23)
	var warning := view._bell_ring.material_override as ShaderMaterial
	check(not warning.get_shader_parameter("locked") and view._guards.bell.visible, "bell tracks before lock")
	view.preview_pose(bell,24)
	check(warning.get_shader_parameter("locked"), "lock follows independent event")
	view.preview_pose(bell,release)
	check(warning.get_shader_parameter("impact") < 0., "birth is harmless")
	var hand := view._guards.bell._hands[0].transform
	view.preview_pose(bell,release+1)
	check(is_zero_approx(warning.get_shader_parameter("impact")), "ring closes on first sample")
	view.preview_pose(fist,24)
	check(view._guards.punch.visible and not view._guards.bell.visible and not view._bell_ring.visible,
			"switching guard hides bronze gear and warning")
	view.preview_pose(bell,release)
	check(hand.is_equal_approx(view._guards.bell._hands[0].transform), "deterministic rewind")
	view.reset_pose(Vector3.ZERO)
	check(view._actor.visible and not view._guards.bell.visible and not view._bell_ring.visible, "clear test pose")
	view.free()


func export_trace(label: String) -> Dictionary:
	press(KEY_F8)
	var text := FileAccess.get_file_as_string(ProjectSettings.get_setting(TRACE))
	if not output.is_empty():
		var file := FileAccess.open(output.path_join(label+".json"), FileAccess.WRITE)
		file.store_string(text)
	var trace: Dictionary = JSON.parse_string(text)
	check(not trace.truncated and trace.last_step == trial.game.world.world_step, "complete F8 capture")
	for row: Dictionary in trace.records:
		if not Trace.resolved_contact(row):continue
		var role: CDCharacterConfig = trial.game.encounter.configs[row.actor]
		check(row.graph_path == role.graph.resource_path and row.revision == role.graph.revision(),
				"per-instance graph and revision")
		check(row.target_actor == "player" and row.attack_instance.begins_with(row.actor + "/"),
				"attacker, victim and execution")
	return trace


func _run() -> void:
	preview()
	var path := "user://guard-%d-%d.json" % [OS.get_process_id(), Time.get_ticks_usec()]
	ProjectSettings.set_setting(TRACE,path)
	root.add_child(trial)
	trial.set_physics_process(false)
	trial.set_process_input(false)
	await physics_frame
	await physics_frame
	var g := trial.game
	check(g.drill == Match.MIXED and g.config == Match.BLADE and g.encounter_opening == &"bell_1",
			"enemy occupies its own slot and takes initiative")
	press(KEY_G)
	await physics_frame
	tick(24)
	var tell = trial.bell_view._tells[&"bell_1"]
	check(not g.encounter.cues.bell_1.locked and not tell.warning.get_shader_parameter("locked"), "no early lock")
	tick()
	check(g.encounter.cues.bell_1.release == release and tell.warning.get_shader_parameter("locked"), "live warning W25")
	check(trial._enemy_state(&"bell_1").contains("锁定") and trial._enemy_state(&"fist_1").contains("等待"),
			"two independently explained decisions")
	tick(release - 24)
	check(g.world.values.health(Match.HERO) == 100 and g.world.skills.live.size() == 1, "no birth damage")
	check(tell.warning.get_shader_parameter("charge") < 1., "live ring still closing at birth")
	tick(10)
	check(trial._paused and g.world.world_step == release+2 and g.world.values.health(Match.HERO) == 84,
			"G pauses after committed contact")
	check(tell.warning.get_shader_parameter("charge") == 1. and is_zero_approx(tell.warning.get_shader_parameter("impact")),
			"real warning closes with first damage")
	var trace := export_trace("bell")
	var hits: Array = trace.records.filter(Trace.resolved_contact)
	check(hits.size() == 1, "one independent contact")
	if not hits.is_empty():
		var row: Dictionary = hits[0]
		check(row.actor == "bell_1" and row.source == "bell" and row.track == "emit_bell" and row.segment == "bell_drop"
				and row.birth == release+1 and row.world_step == release+2 and row.entity > 0, "locatable spawn")
	check(trace.records.any(func(row):
		return row.phase == "decision" and row.reason == "lock" and row.world_step == 25 and row.actor == "bell_1"
	), "record lock independently")
	print("P12 BELL lock=25 birth=",release+1," hit=",release+2," revision=",trace.revision)
	press(KEY_F7)
	tick(5)
	check(trial._paused and g.world.world_step == release+3, "one world step after F7")
	press(KEY_BRACKETRIGHT)
	check(g.drill == Match.PAIR and g.encounter_opening == &"fist_1", "pair selected")
	press(KEY_N)
	check(g.encounter_opening == &"fist_2", "second instance selected")
	await physics_frame
	tick(160)
	trace = export_trace("pair")
	hits = trace.records.filter(Trace.resolved_contact)
	check(not hits.is_empty() and hits[0].actor == "fist_2", "second guard strikes first")
	check(hits.any(func(row):return row.actor == "fist_1"), "first guard can also land a hit")
	check(trace.revision_by_actor.fist_1 == trace.revision_by_actor.fist_2, "same graph, distinct instances")
	press(KEY_BRACKETRIGHT)
	check(g.targets == [&"fist_1"], "solo fist")
	press(KEY_BRACKETRIGHT)
	check(g.targets == [&"bell_1"], "solo bell")
	press(KEY_BRACKETRIGHT)
	check(g.drill == Match.MIXED, "back to mixed")
	for role: CDCharacterConfig in [Match.SHADOW, Match.MAGE]:
		press(KEY_TAB)
		check(not g.encounter, "Tab returns to training")
		g.loadout = role
		press(KEY_7)
		await physics_frame
		tick(26)
		check(g.drill == Match.MIXED and g.config == role and g.encounter.cues.bell_1.locked,
				"7 preserves the player class while testing a mixed encounter")
	root.remove_child(trial)
	trial.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	await process_frame
	print("P12 EDITOR checks=",checks," failures=",failures)
	quit(1 if failures else 0)

extends SceneTree
## Use the actual Editor Test scene and F8 serializer. Keep the test request
## in memory and redirect the Trace to a unique file for this process only.
const Match = preload("res://samples/freestyle/flow_match.gd")
const Timeline = preload("timeline_case.gd")
const TRACE_SETTING := "combat_designer/authoring/trace_file"
const P := Match.HERO
const E := Match.Duel.ID
var trial := Fixture.new()
var path := "user://phase10-test-%d-%d.json" % [OS.get_process_id(),Time.get_ticks_usec()]
var checks := 0
var failures := 0


class Fixture extends "res://samples/freestyle/test_trial.gd":
	var request := {}

	func _resolve_selection() -> String:
		return _select_request(request)


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ",label)


func press(code: Key, shift := false) -> void:
	var input := InputEventKey.new()
	input.keycode = code
	input.pressed = true
	input.shift_pressed = shift
	trial._input(input)


func tick(count: int) -> void:
	for i in count:trial._physics_process(1./60.)


func release_f() -> void:
	var input := InputEventKey.new()
	input.keycode = KEY_F
	trial._input(input)


func aerial_input() -> void:
	# Continue from G's successful counter using the actual Editor Test inputs.
	press(KEY_F6)
	var game := trial.game
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	trial._input(mouse)
	mouse.pressed = false
	trial._input(mouse)
	for i in 25:
		if game.assassin.can_launch():break
		tick(1)
	check(game.assassin.can_launch(), "ram counter exposes the launcher")
	press(KEY_F)
	press(KEY_F6)
	release_f()
	press(KEY_F6)
	for i in 45:
		if game.assassin.can_kick():break
		tick(1)
	check(game.assassin.can_kick(), "launch press survives pause and key release")
	press(KEY_F)
	release_f()
	for i in 65:
		if game.assassin.kicks == 3:break
		tick(1)
	check(game.assassin.kicks == 3 and not game.assassin.can_kick() and game.assassin.can_grab(),
			"one more F runs all three strikes after F6")


func replay(role: CDCharacterConfig, alternate: bool, success: bool) -> void:
	trial._selection = role
	trial._revision = role.graph.revision()
	trial.game.loadout = role
	press(KEY_G,alternate)
	await physics_frame
	tick(48)
	var game := trial.game
	check(trial._paused and game.world.world_step == 38, "G pauses after the first exchange")
	check(game.world.values.health(P) == (100 if success else 88)
			and game.world.values.stamina(P) == (8 if success else 4) and game.assassin.hidden == success,
			"counter outcome and inner energy")
	press(KEY_F8)
	check(FileAccess.file_exists(path), "F8 created an isolated Trace")
	if not FileAccess.file_exists(path):return
	var report: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	check(report.revision == trial._revision and report.revision_by_actor[P] == trial._revision
			and report.revision_by_actor[E] == Match.ELITE.graph.revision(), "F8 records both revisions")
	var entries: Array = report.records.filter(func(row: Dictionary) -> bool:
		return row.actor == P and row.phase == "commit" and row.target == "substitute")
	check(entries.size() == 1 and entries[0].world_step == (19 if alternate else 15)
			and entries[0].cost == 1, "G and Shift+G submit a single counter at S+14 and S+18")
	var hits: Array = report.records.filter(func(row: Dictionary) -> bool:
		return row.actor == E and row.phase == "contact" and row.reason in ["block","hit"])
	check(hits.size() == 1 and hits[0].world_step == 25 and hits[0].track == "ram_strike"
			and hits[0].reason == ("block" if success else "hit"), "S+24 ram contact and decision")
	var concealed: Array = report.records.filter(func(row: Dictionary) -> bool:
		return row.actor == P and row.phase == "assassin" and row.reason == "hidden")
	check(concealed.size() == (1 if success else 0), "trace includes only committed stealth")
	if role == Match.SHADOW:
		check(report.graph_path == Match.SHADOW.graph.resource_path, "trace links to the selected assassin graph")


func comparison() -> void:
	var original := Match.SHADOW
	var shorter := Timeline.with_end(original,&"substitute",&"counter",8)
	if not shorter:
		check(false,"save the shortened counter window")
		return
	var restored := Timeline.with_end(shorter,&"substitute",&"counter",12)
	check(restored != null and restored.graph.revision() == original.graph.revision(), "restore original graph revision")
	if not restored:return
	await replay(original,false,true)
	await replay(shorter,false,false)
	await replay(shorter,true,true)
	await replay(restored,false,true)


func finish_replay() -> void:
	for count in 4:
		press(KEY_P)
		trial.route.finish_after = count
		await physics_frame
		tick(158)
		press(KEY_F8)
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		var moments := []
		for row in data.records:
			if row.phase != "assassin" or row.reason not in ["launched","pass_exit","catch","touchdown"]:continue
			check(row.target_actor == E and row.launch_execution>0,"F8 preserves the original victim and launcher")
			moments.append(int(row.world_step))
		var impact: int = [107,117,132,153][count]
		check(moments==[60]+[93,108,124].slice(0,count)+[impact-20,impact],"F8 pairs the P route with Timeline")
		check(trial.game.trial_opening==&"ram","G keeps its original opening")


func _run() -> void:
	var previous: Variant = ProjectSettings.get_setting(TRACE_SETTING)
	ProjectSettings.set_setting(TRACE_SETTING,path)
	var role := Match.SHADOW
	trial.request = {"graph_path":role.graph.resource_path, "character_path":role.resource_path,
			"resource_path":role.graph.node_for(&"substitute").definition.resource_path, "revision":role.graph.revision()}
	var stale := trial.request.duplicate()
	stale.revision = "stale"
	check(not trial._select_request(stale).is_empty(), "reject outdated graph")
	root.add_child(trial)
	trial.set_physics_process(false)
	await physics_frame
	tick(3)
	check(trial.hud.editor_test and trial.game.is_assassin() and trial.game.duel.cue == &"ram"
			and trial.game.elite_config == Match.ELITE, "assassin Test opens against the elite ram")
	press(KEY_J)
	check(trial.game.is_assassin() and trial.game.world.world_step == 3, "no role switch in Editor Test")
	press(KEY_F6)
	tick(3)
	check(trial.game.world.world_step == 3, "F6 freezes the entire world")
	press(KEY_F7)
	tick(3)
	check(trial.game.world.world_step == 4 and trial._paused, "F7 advances just one step")
	press(KEY_F6)
	tick(2)
	check(trial.game.world.world_step == 6, "F6 resumes")
	await finish_replay()
	await comparison()
	aerial_input()
	trial.free()
	if FileAccess.file_exists(path):DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	ProjectSettings.set_setting(TRACE_SETTING,previous)
	print("ASSASSIN TEST checks=",checks," failures=",failures)
	quit(1 if failures else 0)

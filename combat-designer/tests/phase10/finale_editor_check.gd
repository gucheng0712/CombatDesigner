extends "test_trial_check.gd"
## Play both roles with the Editor's own Ctrl+P and F8. Keep the user's
## selection, trace file and game settings outside this process untouched.
const Workspace = preload("res://addons/combat_designer/editor/graph_workspace.gd")
var workspace: Workspace
var opened := []
var output := ""


func full_demo() -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_P
	event.pressed = true
	event.ctrl_pressed = true
	trial._input(event)


func run_duel(traced: bool) -> Array:
	full_demo()
	await physics_frame
	var g := trial.game
	check(g.duel.opening.is_empty() and trial.route and g.world.world_step==0,"fresh full duel")
	if not traced:g.world.trace_capacity = 0
	var frames := []
	for i in 1200:
		tick(1)
		var row := []
		for id in [P,E]:
			var actor: Dictionary = g.report.actors[id]
			row.append([actor.behavior,actor.frame,actor.freeze,g.pos(id),actor.stamina,g.world.values.health(id)])
		for event: Dictionary in g.report.events:
			if event.kind in ["hit","block"]:row.append([event.actor,event.kind,event.id,event.damage])
		frames.append(row)
		if not g.duel.result.is_empty():break
	check(g.duel.result==&"win" and frames.size()==(970 if g.is_assassin() else 1132),"full win")
	return frames


func verify_trace(role: CDCharacterConfig) -> void:
	press(KEY_F8)
	check(FileAccess.file_exists(path),"F8 saved the current duel")
	if not FileAccess.file_exists(path):return
	var json := FileAccess.get_file_as_string(path)
	if not output.is_empty():
		var file := FileAccess.open(output.path_join(str(role.graph.graph_id)+"_trace.json"),FileAccess.WRITE)
		file.store_string(json)
	var data: Dictionary = JSON.parse_string(json)
	print("TRACE ",role.graph.graph_id," rows=",data.records.size()," steps=",data.first_step,"-",data.last_step," truncated=",data.truncated)
	check(not data.truncated and data.first_step==1 and data.last_step==trial.game.world.world_step,
			"all steps retained through settlement")
	check(data.revision==role.graph.revision() and data.graph_path==role.graph.resource_path,"current graph and revision")
	var seen := []
	for row: Dictionary in data.records:
		if not Workspace.Trace.resolved_contact(row):continue
		var graph := role.graph if row.actor==P else Match.ELITE.graph
		var node := graph.node_for(row.source)
		check(row.graph_path==graph.resource_path and row.revision==graph.revision()
				and node and node.definition.attack_for(row.track)!=null,"source of %s / %s"%[row.source,row.track])
		seen.append(row.track)
	if workspace:locate_contacts(seen)
	check(seen.size()==(31 if role==Match.SHADOW else 30),"one segment per resolved contact")


# --editor provides EditorFileDialog plus the actual Graph and Timeline signal.
func locate_contacts(expected: Array) -> void:
	var view := workspace.trace
	view.contacts_only.button_pressed = true
	view.load_latest()
	check(view.rows.item_count==expected.size(),"only confirmed contacts displayed")
	for i in view.rows.item_count:
		view._select(i)
		var row := view.selected
		opened.clear()
		view._locate_segment()
		var graph := load(row.graph_path) as CDBehaviorGraph
		var def := graph.node_for(row.source).definition
		check(workspace.doc.path==row.graph_path and workspace.selected_node==row.source
				and opened==[[def.resource_path,StringName(expected[i])]],"locate actual action and segment %s"%row.segment)
	print("LOCATED ",view.rows.item_count," contacts")


func inspect(role: CDCharacterConfig) -> void:
	trial.request = {"graph_path":role.graph.resource_path,"character_path":role.resource_path,
			"revision":role.graph.revision()}
	root.add_child(trial)
	trial.set_physics_process(false)
	trial.set_process_input(false)
	var reference := await run_duel(true)
	verify_trace(role)
	var comparison_frames := await run_duel(false)
	check(reference==comparison_frames,"identical poses, freeze, movement, resources and contacts with Trace off")
	var muted := AudioServer.is_bus_mute(0)
	AudioServer.set_bus_mute(0,true)
	press(KEY_R)
	press(KEY_F1)
	press(KEY_F2)
	press(KEY_F2)
	var minimal := await run_duel(false)
	AudioServer.set_bus_mute(0,muted)
	check(not trial.hud.tips and trial.impact_camera.level==0 and not trial.impact_camera._active,
			"F1 and F2 persist through the replay")
	check(minimal==reference,"same timing and hit stop without sound, prompts or camera pulses")
	press(KEY_R)
	check(not trial.route and not trial.hud.watch and trial.game.world.world_step==0,"R releases the pilot")
	tick(2)
	press(KEY_F8)
	var fresh: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(fresh.last_step==2 and fresh.records.all(func(r):return r.world_step<=2),"F8 after R only saves this duel")
	if role==Match.SHADOW:
		press(KEY_G)
		tick(40)
		check(trial.game.duel.opening==&"ram" and trial._paused and trial.game.assassin.hidden,"G retains its counter drill")
	trial.free()


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--evidence-dir="):
			output = arg.trim_prefix("--evidence-dir=")
			DirAccess.make_dir_recursive_absolute(output)
	var previous: Variant = ProjectSettings.get_setting(TRACE_SETTING)
	ProjectSettings.set_setting(TRACE_SETTING,path)
	if Engine.is_editor_hint():
		workspace = Workspace.new()
		root.add_child(workspace)
		workspace.show_timeline.connect(func(file: String, track: StringName):opened.append([file,track]))
	await inspect(Match.BLADE)
	trial = Fixture.new()
	await inspect(Match.SHADOW)
	if workspace:workspace.free()
	if FileAccess.file_exists(path):DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	ProjectSettings.set_setting(TRACE_SETTING,previous)
	print("FINALE EDITOR checks=",checks," failures=",failures)
	quit(1 if failures else 0)

extends "mage_editor.gd"
## Real Timeline and Graph documents, the Y Test, F8 and paired playback.
const GraphDocument=preload("res://addons/combat_designer/editor/graph_document.gd")
const TimelineDocument=preload("res://addons/combat_designer/editor/timeline_document.gd")
const Workspace=preload("res://addons/combat_designer/editor/graph_workspace.gd")
const LINKS:={
	&"riposte_sky_chase":[&"riposte",&"pursuit",&"sky_chase",9,23],
	&"pierce_flare":[&"pierce",&"rebound",&"flare",12,24],
	&"meteor_point":[&"meteor",&"landing",&"point",21,34],
	&"meteor_pierce":[&"meteor",&"landing",&"pierce",21,34]}
var opened:=[]

func _documents() -> void:
	var doc:=GraphDocument.new()
	doc.character=Match.MAGE
	check(doc.open_file(Match.MAGE.graph.resource_path) and doc.diagnostics().is_empty(),"open graph")
	var graph:=doc.draft as CDBehaviorGraph
	for name in LINKS:
		var spec: Array=LINKS[name]
		var node:=graph.node_for(spec[0])
		var timeline:=TimelineDocument.new()
		timeline.validate_legacy_rules=false  # Graph supplies the end target.
		check(timeline.open_file(node.definition.resource_path) and timeline.diagnostics().is_empty(),"open "+str(name))
		var rule: CDBehaviorTransition
		for edge in node.rules:
			if edge.rule_id==name:rule=edge
		check(rule and rule.window_id==spec[1] and rule.target==spec[2] and rule.required_hit==spec[0] and rule.footing==1,
			"confirmed grounded transition "+str(name))
		var draft:=timeline.draft as CDBehaviorDef
		var track:=draft.find_window(spec[1])
		check(track and track.start_frame==spec[3] and track.end_frame==spec[4],"frame window "+str(name))
		track.start_frame+=1
		var changed:=doc.with_behavior(draft,timeline.path)
		check(changed.revision()!=graph.revision() and doc.validation_errors(changed).is_empty(),"draft revises graph")
		check(node.definition.find_window(spec[1]).start_frame==spec[3],"isolated draft")

func _inspect_trace(path: String) -> void:
	var data: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path))
	check(not data.truncated and data.first_step==1 and data.last_step==971,"complete trace")
	check(data.mage_poses.size()==971 and data.revision==Match.MAGE.graph.revision(),"all pose samples")
	var resolved:=0
	var parallel:=0
	for row: Dictionary in data.records:
		if not Workspace.Trace.resolved_contact(row):continue
		var graph:=Match.MAGE.graph if row.actor==HERO else Match.ELITE.graph
		var node:=graph.node_for(row.source)
		check(node and node.definition.attack_for(row.track)!=null,"actual attack for "+str(row.track))
		if row.has("cast_during"):
			parallel+=1
			check(row.cast_during in ["sky_arc","sky_spin"] and row.source==row.track,"independent rune track")
		resolved+=1
	check(parallel==3 and resolved>35,"three independent airborne contacts")
	print("TRACE revision=",data.revision," contacts=",resolved," parallel=",parallel," samples=",data.mage_poses.size())
	if Engine.is_editor_hint():
		var workspace:=Workspace.new()
		root.add_child(workspace)
		workspace.show_timeline.connect(func(file: String, track: StringName):opened.append([file,track]))
		var view:=workspace.trace
		view.contacts_only.button_pressed=true
		view.load_latest()
		check(view.rows.item_count==resolved,"contact filter")
		for i in view.rows.item_count:
			view._select(i)
			var row:=view.selected
			opened.clear()
			view._locate_segment()
			var graph:=load(row.graph_path) as CDBehaviorGraph
			var def:=graph.node_for(row.source).definition
			check(workspace.selected_node==row.source and opened==[[def.resource_path,StringName(row.track)]],
				"Graph to Timeline "+str(row.track))
		print("LOCATED ",view.rows.item_count)
		workspace.free()

func _pairs() -> void:
	var preview:=Preview.new()
	root.add_child(preview)
	preview.build(true)
	for id in [&"riposte",&"bolt_earth",&"pierce",&"flare",&"bolt_wind",&"meteor",&"bolt_water"]:
		var def:=Match.MAGE.graph.node_for(id).definition
		check(preview.pair_options(def).size()==2,"paired replay available")
		var frames:=preview.pair_samples(def,0)
		check(not frames.is_empty(),"real frames for "+String(id))
		if frames.is_empty():continue
		var hit:=frames.find_custom(func(row):return id in row.hits)
		check(hit>=0 and hit+2<frames.size(),"matching strike")
		if hit<0:continue
		var pose:=preview.preview_pair(frames[hit])
		check(pose.get("cue","").contains("命中"),"hit cue")
		var tip:=preview._pair.hero.blade_tip()
		preview.preview_pair(frames[hit+2])
		preview.preview_pair(frames[hit])
		check(tip.is_equal_approx(preview._pair.hero.blade_tip()),"rewind stable")
		if id==&"bolt_earth":
			preview.preview_pair(frames[hit-1])
			check(preview._pair.bolt.visible and frames[hit].step==182,"projectile advances in parallel")
			check(frames.any(func(row):return row.get("bounce",false)),"real rebound recorded")
		preview.preview_pose(def,0)
		check(not preview._pair.visible and preview._mage.visible,"back to draft pose")
	var last:=preview.pair_samples(Match.MAGE.graph.node_for(&"riposte").definition,1)
	check(last.any(func(row):return row.step==829 and "riposte" in row.hits),"last occurrence")
	preview.free()

func _run() -> void:
	var path:="user://mage-final-%d.json"%OS.get_process_id()
	ProjectSettings.set_setting(TRACE,path)
	_documents()
	root.add_child(trial)
	trial.set_physics_process(false)
	trial.set_process_input(false)
	await physics_frame
	await physics_frame
	key(KEY_G)
	tick(46)
	check(trial._paused,"paused guard test")
	key(KEY_Y)
	await physics_frame
	tick(975)
	check(trial.game.duel.result==&"win" and not trial._paused,"Y replays the final route")
	key(KEY_F8)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--evidence-dir="):
			var output:=arg.trim_prefix("--evidence-dir=")
			DirAccess.make_dir_recursive_absolute(output)
			check(DirAccess.copy_absolute(ProjectSettings.globalize_path(path),output.path_join("mage-trace.json"))==OK,"trace export")
	_inspect_trace(path)
	_pairs()
	key(KEY_Y)
	await physics_frame
	tick(197)
	check(trial.game.mage.air.reserve_pierce,"landing intent buffered")
	key(KEY_W)
	check(not trial.route and not trial.game.mage.air.reserve_pierce,"takeover clears planned input")
	key(KEY_R)
	tick(2)
	key(KEY_F8)
	check(trial._poses.records().size()==2 and trial.game.mage.air.rebound_target.is_empty(),"reset clears pose history")
	check(Preview.MageReplay.read(&"riposte",0).is_empty(),"no stale replay")
	trial.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	await process_frame
	print("FINAL_EDITOR checks=",checks," failures=",failures)
	quit(1 if failures else 0)

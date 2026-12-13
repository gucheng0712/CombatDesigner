@tool
extends EditorPlugin
const PATH := "res://samples/phase7/fighter.tres"
var work: Variant
var checks := {}
var dest := ""
var mode := ""
var located := []

func _enter_tree() -> void:
	dest=OS.get_environment("P7_OUT")
	mode=OS.get_environment("P7_MODE")
	if mode!="": _run.call_deferred()

func _shot(label: String) -> void:
	if DisplayServer.get_name()=="headless": return
	await get_tree().create_timer(0.4).timeout
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(dest.path_join(label+".png"))

func _rule() -> CDBehaviorTransition:
	return work.doc.draft.node_for(&"launcher").rules[0]

func _run() -> void:
	await get_tree().create_timer(1.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await get_tree().process_frame
	work=EditorInterface.get_base_control().find_child("CombatGraphWorkspace",true,false)
	work.open_path(PATH)
	await get_tree().process_frame
	work.get_parent().make_visible()
	work.select(&"launcher",&"chase")
	work.tabs.current_tab=work.TAB_PROPERTIES
	var initial: String=work.doc.draft.revision()
	checks.opened=_rule().target_scope==1 and _rule().target_airborne and _rule().target_fallback==(mode!="restore")
	checks.distance=work.doc.draft.node_for(&"air_third").rules[0].target_distance==1.75
	if mode=="edit":
		var fields: Dictionary=work.inspector.fields
		fields.target_fallback.button_pressed=false
		await _shot("target")
		work.apply_fields()
		checks.applied=not _rule().target_fallback and work.doc.dirty()
		work.undo(false)
		checks.undo=initial==work.doc.draft.revision()
		work.undo(true)
		checks.redo=not _rule().target_fallback
		work.save("")
		checks.saved=not work.doc.dirty()
	elif mode=="restore":
		work.inspector.fields.target_fallback.button_pressed=true
		work.apply_fields()
		work.save("")
		checks.restored=not work.doc.dirty() and _rule().target_fallback
	elif mode=="locate":
		work.show_timeline.connect(func(path: String,track: StringName)->void: located.append([path,track]))
		var trace: Variant=work.trace
		work.tabs.current_tab=work.TAB_TRACE
		for key: String in ["soft","strict","sweep","interrupt"]:
			checks[key]=trace.open_report(dest.path_join(key+".json"))
			checks[key+"_revision"]=trace.report.revision==initial
		trace.open_report(dest.path_join("strict.json"))
		print("filtering")
		var selected := {}
		for row: Dictionary in trace.report.records:
			if row.phase=="selection" and row.outcome=="target_grounded":
				selected=row
				break
		if not selected.is_empty():
			for name: String in ["attack_instance","segment","target_actor","outcome"]: trace.filters[name].text=str(selected[name])
			trace.refresh()
			checks.filter=trace.rows.item_count>0 and trace.rows.get_item_metadata(0).rule=="chase"
			trace.rows.select(0)
			trace._select(0)
			await _shot("filter")
			trace._locate(false)
			await get_tree().create_timer(0.3).timeout
			print("link")
			checks.link=work.selected_node==&"launcher" and work.selected_rule==&"chase"
			work._locate_record(selected,true)
			await get_tree().create_timer(0.6).timeout
			print("window")
			trace._locate_segment()
			await get_tree().create_timer(0.5).timeout
			print("segment")
			checks.window=located.size()==2 and located[0][1]==&"chase_window" and located[1][1]==&"lift"
			print("back link")
			work.from_timeline(located[0][0],&"lift")
			checks.back=work.selected_rule==&"chase"
			print("backlink done")
		else: checks.filter=false
		print("clear")
		trace._clear_filters()
		checks.old=trace.open_report(dest.path_join("legacy.json")) and trace.rows.item_count>0
		trace._select(0)
		checks.absent=trace.detail.text.contains("未记录") or trace.detail.text.contains("Not recorded")
		print("diagnostics")
		var draft: CDBehaviorGraph=work.doc.draft.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
		var node:=draft.node_for(&"launcher")
		var win:=node.definition.find_window(&"chase_window")
		win.start_frame=0
		win.end_frame=1
		var entries := [&"idle",&"hurt",&"launched",&"dead"]
		var issues:=draft.reachability_warnings(entries)
		checks.warning="launcher/chase/chase_window" in str(issues)
		win.start_frame=13
		win.end_frame=14
		checks.fixed=not "launcher/chase/chase_window" in str(draft.reachability_warnings(entries))
		var r:=node.rules[0] as CDBehaviorTransition
		r.target_distance=-0.5
		checks.range_error="target_distance" in str(work.doc.validation_errors(draft))
		r.required_hit=&"deleted"
		r.target=&"unknown"
		var errors:=str(work.doc.validation_errors(draft))
		checks.reference="required_hit" in errors and "unknown" in errors
		var role: CDCharacterConfig=load(PATH).duplicate()
		role.launch_reaction=&""
		checks.mapping="reaction_type" in str(role.validation_errors())
		work.timeline.fields.reveal_section("hit",1)
		await get_tree().create_timer(0.45).timeout
		await get_tree().process_frame
		print("reaction")
		var priority: SpinBox=work.timeline.find_child("Field_priority",true,false)
		var reaction: OptionButton=work.timeline.find_child("Field_reaction_type",true,false)
		checks.timeline=priority!=null and reaction!=null and priority.value==10 and reaction.selected==2
		if priority and reaction:
			priority.value=23
			await get_tree().create_timer(0.35).timeout
			reaction=work.timeline.find_child("Field_reaction_type",true,false)
			reaction.select(1)
			reaction.item_selected.emit(1)
			await get_tree().create_timer(0.4).timeout
			var region: CDAttackRegion=work.timeline.doc.draft.tracks[2].regions[0]
			checks.reaction_edit=region.priority==23 and region.reaction_type==1
			print("edited reaction")
			await _shot("reaction")
			print("reaction captured")
	var output:=FileAccess.open(dest.path_join(mode+".json"),FileAccess.WRITE)
	var ok:=not checks.values().has(false)
	output.store_string(JSON.stringify({"passed":ok,"checks":checks,"initial":initial,"revision":work.doc.draft.revision(),"located":located},"  "))
	output.close()
	EditorInterface.set_main_screen_editor("3D")
	await get_tree().create_timer(0.6).timeout
	print("completed")
	get_tree().quit(0 if ok else 1)

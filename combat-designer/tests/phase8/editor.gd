extends SceneTree
## Exercise the variable inspector and both document models in memory.
## No editor plugin registration, sample level or writes to the source tree.
const GraphDocument = preload("res://addons/combat_designer/editor/graph_document.gd")
const Timeline = preload("res://addons/combat_designer/editor/timeline_document.gd")
const Variables = preload("res://addons/combat_designer/editor/graph_variables.gd")
const GRAPH := "res://tests/fixtures/skills/skill_graph.tres"
const WAVE := "res://tests/fixtures/skills/cast_wave.tres"
var graph := GraphDocument.new()
var checks := 0
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(value: bool, label: String) -> void:
	checks+=1
	if not value:
		failures+=1
		printerr("FAIL ",label)

func _run() -> void:
	if not graph.open_file(GRAPH):
		printerr(graph.error_message)
		quit(1)
		return
	var original := graph.snapshot()
	check(not graph.dirty() and graph.validation_errors(graph.draft).is_empty(),"load graph")
	_variables()
	graph.apply_snapshot(original)
	_selection()
	graph.apply_snapshot(original)
	_skills()
	check(not graph.dirty() and graph.dependency_error().is_empty(),"no side effects")
	await process_frame
	print("EDITOR checks=",checks," failures=",failures)
	quit(0 if failures==0 and checks==18 else 1)

func _variables() -> void:
	var panel := Variables.new()
	root.add_child(panel)
	panel.committed.connect(func(next: CDBehaviorGraph,_label: String)->void:
		graph.apply_snapshot(next)
		panel.present(graph.draft))
	panel.present(graph.draft)
	panel.select_variable(&"empowered")
	check(panel.fields.kind.disabled and panel.refs.size()>=2,"referenced field locked")
	panel._remove()
	check(not graph.dirty(),"referenced variable cannot be removed")
	panel._add(false)
	panel.fields.variable_id.text="permit"
	panel.fields.bool_value.button_pressed=true
	panel.apply()
	check(graph.draft.variable_for(&"permit").default_value==true,"boolean edit")
	panel._add(true)
	check(graph.draft.variable_for(&"permit_1")!=null,"duplicate")
	panel._remove()
	check(graph.draft.variable_for(&"permit_1")==null,"delete unreferenced")
	panel._add(false)
	panel.fields.kind.select(1)
	panel.fields.variable_id.text="charges"
	panel.fields.int_value.text="9223372036854775808"
	panel.apply()
	check(graph.draft.variable_for(&"charges")==null,"integer overflow")
	panel.fields.int_value.text="3"
	panel.fields.reset_on_land.button_pressed=true
	panel.apply()
	var count: CDVariableDefinition=graph.draft.variable_for(&"charges")
	check(count.kind==&"int" and count.default_value==3 and count.reset_on_land,"counter and landing")
	panel.queue_free()

func _selection() -> void:
	var saved := graph.snapshot()
	var draft := graph.snapshot() as CDBehaviorGraph
	var rule: CDBehaviorTransition=draft.node_for(&"light_attack").rules[0]
	rule.target_scope=1
	rule.target_fallback=false
	rule.target_airborne=true
	rule.target_distance=1.75
	graph.apply_snapshot(draft)
	check(graph.dirty() and graph.validation_errors(graph.draft).is_empty(),"target filters")
	graph.apply_snapshot(saved)
	check(not graph.dirty(),"restore previous revision")
	graph.apply_snapshot(draft)
	var copy: CDBehaviorTransition=graph.draft.node_for(&"light_attack").rules[0]
	check(copy.target_airborne and not copy.target_fallback and copy.target_distance==1.75,"redo filters")

func _skills() -> void:
	var timeline := Timeline.new()
	if not timeline.open_file(WAVE):
		check(false,timeline.error_message)
		return
	var track: CDBehaviorTrack=timeline.draft.tracks[0]
	check(track.start_frame==12 and track.skill.resource_path==WAVE.get_base_dir()+"/wave.tres","external skill")
	var fork := timeline.fork_behavior(&"other_wave") as CDBehaviorDef
	var separate: CDBehaviorTrack=fork.tracks[0]
	check(separate.skill==track.skill and separate.track_id!=track.track_id,"fork shares skill")
	separate.skill=separate.skill.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	separate.skill.regions[0].damage=99
	check(track.skill.regions[0].damage==10,"detach skill")
	track.start_frame=18
	track.end_frame=19
	var preview := graph.with_behavior(timeline.draft,WAVE)
	check(preview.node_for(&"cast_wave").definition.tracks[0].start_frame==18,"preview in graph")
	check(graph.draft.node_for(&"cast_wave").definition.tracks[0].start_frame==12,"unmodified source")
	track.skill=null
	check(not graph.validation_errors(graph.with_behavior(timeline.draft,WAVE)).is_empty(),"missing skill diagnostics")

extends SceneTree
## Editor Test shares the production trial. Keep its request and trace isolated.
const Match=preload("res://samples/freestyle/flow_match.gd")
const Preview=preload("res://samples/freestyle/preview_adapter.gd")
const TRACE:="combat_designer/authoring/trace_file"
const HERO:=Match.HERO
var failures:=0
var checks:=0
var trial:=EditorTrial.new()

class EditorTrial extends "res://samples/freestyle/test_trial.gd":
	func _resolve_selection() -> String:
		var config:=Match.MAGE
		return _select_request({"character_path":config.resource_path,"graph_path":config.graph.resource_path,
			"revision":config.graph.revision(),"resource_path":config.graph.node_for(&"flare").definition.resource_path})

func _initialize() -> void:call_deferred("_run")

func check(ok: bool,note: String) -> void:
	checks+=1
	if ok:return
	failures+=1
	printerr("FAIL ",note)

func key(code: Key,ctrl:=false,shift:=false) -> void:
	var event:=InputEventKey.new()
	event.keycode=code
	event.ctrl_pressed=ctrl
	event.shift_pressed=shift
	event.pressed=true
	trial._input(event)
	event.pressed=false
	trial._input(event)

func tick(n: int) -> void:
	for i in n:trial._physics_process(1./60.)

func _run() -> void:
	var path:="user://mage-editor-%d-%d.json"%[OS.get_process_id(),Time.get_ticks_usec()]
	ProjectSettings.set_setting(TRACE,path)
	var view:=Preview.new()
	root.add_child(view)
	view.build(true)
	var graph:=Match.MAGE.graph
	var flare:=graph.node_for(&"flare").definition
	var selected:=view.preview_pose(flare,15)
	check(selected.get("clip")==&"flare" and view._mage.visible and not view._actor.visible,"mage profile selected in Timeline")
	var point:=view._mage.sword_edge()
	view.preview_pose(flare,2)
	check(point.distance_to(view._mage.sword_edge())>.3,"spear travels during startup")
	view.preview_pose(flare,15)
	check(point.is_equal_approx(view._mage.sword_edge()),"seek independent of previous frame")
	view.preview_pose(Match.SHADOW.graph.node_for(&"knife1").definition,3)
	check(not view._mage.visible and view._assassin.visible,"switching roles hides mage")
	view.preview_pose(flare,19)
	view.reset_pose(Vector3.ZERO)
	check(not view._mage.visible and view._actor.visible,"reset restores Iris preview")
	view.queue_free()
	root.add_child(trial)
	trial.set_physics_process(false)
	await physics_frame
	await physics_frame
	var g:=trial.game
	check(g.mage!=null and g.duel.opening==&"ram" and trial.hud.editor_test,"mage Editor Test launch")
	key(KEY_J)
	check(g.mage!=null,"role locked to requested graph")
	key(KEY_G)
	tick(50)
	check(trial._paused and g.mage.perfect_step>0 and g.world.values.health(HERO)==100,"G reproduces perfect ward and pauses")
	key(KEY_G,false,true)
	tick(50)
	check(trial._paused and g.mage.posture<100 and g.world.values.health(HERO)==100,"Shift+G demonstrates ordinary ward")
	key(KEY_P,true)
	await physics_frame
	tick(465)
	check(trial.route!=null and g.action==&"whorl","Ctrl+P plays chosen graph")
	key(KEY_W)
	check(trial.route==null and g.mage._pending.is_empty(),"manual takeover clears buffered route taps")
	key(KEY_P,true)
	await physics_frame
	tick(1080)
	check(g.duel.result==&"win" and g._step==1035,"Editor uses same combat route")
	key(KEY_F8)
	var trace: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path))
	check(trace.revision==graph.revision(),"Trace contains the correct revision")
	var rows: Array=trace.records.filter(func(row):return row.get("phase")=="mage")
	check(rows.any(func(row):return row.get("reason")=="四相归衡阵" and row.runes.is_empty()),"Trace includes spent recipe")
	check(rows.any(func(row):return row.get("reason")=="星坠 · 处决"),"Trace includes execution")
	print("MAGE_EDITOR revision=",graph.revision()," rows=",rows.size()," checks=",checks," failures=",failures)
	root.remove_child(trial)
	trial.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	await process_frame
	quit(1 if failures else 0)

extends SceneTree
## Writes isolated, authored variants for a separate physics process.
const Document = preload("res://addons/combat_designer/editor/timeline_document.gd")
const Behavior = preload("res://addons/combat_designer/behavior_def.gd")
const Track = preload("res://addons/combat_designer/behavior_track.gd")
const Attack = preload("res://addons/combat_designer/spatial/attack_region.gd")
const Hurt = preload("res://addons/combat_designer/spatial/hurt_region.gd")
const LIGHT := "res://samples/phase2/actions/playable/light_attack.tres"
const DODGE := "res://samples/phase2/actions/dodge.tres"
const TORSO := "res://samples/phase2/actions/rival_torso.tres"
var destination: String
var failed := false


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--fixtures="): destination = arg.trim_prefix("--fixtures=")
	if destination.is_empty():
		printerr("Supply --fixtures=<new directory>")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(destination)
	var doc := Document.new()
	doc.new_behavior(&"calibrate")
	var cal := doc.draft as Behavior
	cal.motion_distance = 0.8
	cal.motion_start_frame = 2
	cal.motion_end_frame = 10
	cal.motion_curve = Curve.new()
	cal.motion_curve.add_point(Vector2.ZERO, 1.0, 1.0)
	cal.motion_curve.add_point(Vector2.ONE, 1.0, 1.0)
	_save(doc, "calibration")
	doc.open_file(DODGE)
	var dodge := doc.snapshot() as Behavior
	dodge.motion_curve.add_point(Vector2(0.5, 0.25))
	doc.apply_snapshot(dodge)
	_save(doc,"dodge_midpoint")
	doc.open_file(LIGHT)
	var original := doc.snapshot()
	var raised := doc.snapshot() as Behavior
	var region := (raised.tracks[0] as Track).regions[0] as Attack
	region.offset.y += 3.0
	doc.apply_snapshot(raised)
	_save(doc, "raised_edge")
	var roundtrip := Document.new()
	roundtrip.open_file(LIGHT)
	var restored_path := destination.path_join("restored_edge.tres")
	_save(roundtrip,"restored_edge")
	var history := UndoRedo.new()
	history.create_action("抬高攻击球")
	history.add_do_method(roundtrip.apply_snapshot.bind(raised))
	history.add_undo_method(roundtrip.apply_snapshot.bind(original))
	history.commit_action()
	if not roundtrip.save_file(): failed = true
	history.undo()
	if not roundtrip.save_file() or roundtrip.path != restored_path: failed = true
	history.clear_history()
	history.free()
	var double := original.duplicate_deep() as Behavior
	var row := double.tracks[0] as Track
	var second := row.regions[0].duplicate_deep() as Attack
	second.region_id = &"strike_a_swept"
	second.sweep = true
	row.regions.append(second)
	doc.apply_snapshot(double)
	_save(doc,"two_regions")
	doc.open_file(TORSO)
	var hurt := doc.snapshot() as Hurt
	hurt.offset.y += 3.0
	doc.apply_snapshot(hurt)
	_save(doc,"raised_torso")
	quit(1 if failed else 0)


func _save(doc: Document, name: String) -> void:
	if not doc.save_file(destination.path_join(name+".tres")):
		failed = true
		printerr("Cannot save ", name, " ", doc.error_message)

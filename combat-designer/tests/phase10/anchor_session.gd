extends Node
## A private Timeline draft with the real field controls and an in-memory UndoRedo.
const Document = preload("res://addons/combat_designer/editor/timeline_document.gd")
const Fields = preload("res://addons/combat_designer/editor/timeline_fields.gd")
const Preview = preload("res://addons/combat_designer/editor/pose_preview.gd")


var doc := Document.new()
var history := UndoRedo.new()
var preview := Preview.new()
var fields := Fields.new()
var track_id := &"counter"
var selection := 0
var region_index := 0

func _ready() -> void:
	for i in doc.draft.tracks.size():
		if doc.draft.tracks[i].track_id == track_id:
			selection = i
			break
	fields.workspace = self
	add_child(preview)
	add_child(fields)
	fields.show_panel(1)
	refresh()

func displayed_rules(_definition: CDBehaviorDef) -> Array:
	return []

func refresh() -> void:
	preview.show_frame(doc.draft,0,null,track_id)
	fields.rebuild()

func commit(title: String, value: Resource) -> void:
	history.create_action(title)
	history.add_do_method(apply.bind(value))
	history.add_undo_method(apply.bind(doc.snapshot()))
	history.commit_action()

func apply(value: Resource) -> void:
	doc.apply_snapshot(value)
	refresh()

func duration() -> int:
	return doc.draft.tracks[selection].anchor_hold_frames

func _stop_play() -> void:
	pass

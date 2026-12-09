extends ColorRect

const BehaviorLibrary = preload("res://addons/combat_designer/behavior_library.gd")

@export_file("*.tres") var behavior_path: String
@onready var heading: Label = %Heading
@onready var details: Label = %Details


func _ready() -> void:
	var behavior := BehaviorLibrary.load_behavior(behavior_path)
	if behavior == null:
		heading.text = "行为资源加载失败"
		details.text = behavior_path
		push_error("Unable to load combat behavior: %s" % behavior_path)
		return

	heading.text = String(behavior.behavior_id)
	details.text = "行为帧数   %d\n格式版本   %d" % [behavior.frame_count, behavior.schema_version]
	print("COMBAT_RESOURCE ", JSON.stringify({
		"behavior_id": String(behavior.behavior_id),
		"frame_count": behavior.frame_count,
		"schema_version": behavior.schema_version,
		"resource_path": behavior.resource_path,
		"executable": OS.get_executable_path(),
		"pid": OS.get_process_id()
	}))

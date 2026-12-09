@tool
extends EditorPlugin

const Workspace = preload("timeline_workspace.gd")
const Def = preload("../behavior_def.gd")
const Hurt = preload("../spatial/hurt_region.gd")
var dock: EditorDock
var workspace: Workspace

func _enter_tree() -> void:
	dock = EditorDock.new()
	dock.title = "战斗时间轴"
	dock.layout_key = "CombatDesignerTimeline"
	dock.icon_name = "Animation"
	dock.default_slot = EditorDock.DOCK_SLOT_MAIN_SCREEN
	dock.available_layouts = EditorDock.DOCK_LAYOUT_MAIN_SCREEN | EditorDock.DOCK_LAYOUT_FLOATING
	workspace = Workspace.new()
	workspace.history = get_undo_redo()
	dock.add_child(workspace)
	add_dock(dock)
	add_tool_menu_item("战斗时间轴", dock.make_visible)

func _handles(object: Object) -> bool:
	return object is Def or object is Hurt

func _edit(object: Object) -> void:
	if _handles(object) and not (object as Resource).resource_path.is_empty():
		workspace.open_path((object as Resource).resource_path)
		dock.make_visible()

func _exit_tree() -> void:
	remove_tool_menu_item("战斗时间轴")
	remove_dock(dock)
	dock.queue_free()

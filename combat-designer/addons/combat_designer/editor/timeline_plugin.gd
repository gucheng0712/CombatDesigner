@tool
extends EditorPlugin

const Workspace = preload("timeline_workspace.gd")
const I18n = preload("timeline_i18n.gd")
const Def = preload("../behavior_def.gd")
const Hurt = preload("../spatial/hurt_region.gd")
const GraphWorkspace = preload("graph_workspace.gd")
const Graph = preload("../behavior_graph.gd")
const Character = preload("../character_config.gd")

var dock: EditorDock
var workspace: Workspace
var graph_dock: EditorDock
var graph_workspace: GraphWorkspace
var linked_behavior := ""
var _menu_title := ""


func _enter_tree() -> void:
	_menu_title = I18n.t("dock_title")
	dock = EditorDock.new()
	dock.title = _menu_title
	dock.layout_key = "CombatDesignerTimeline"
	dock.allow_switch_screen = true
	dock.icon_name = "Animation"
	dock.default_slot = EditorDock.DOCK_SLOT_MAIN_SCREEN
	dock.available_layouts = EditorDock.DOCK_LAYOUT_MAIN_SCREEN | EditorDock.DOCK_LAYOUT_FLOATING
	workspace = Workspace.new()
	workspace.history = get_undo_redo()
	dock.add_child(workspace)
	add_dock(dock)
	add_tool_menu_item(_menu_title, dock.make_visible)
	graph_dock = EditorDock.new()
	graph_dock.title = I18n.t("combo_graph")
	graph_dock.layout_key = "CombatDesignerGraph"
	graph_dock.allow_switch_screen = true
	graph_dock.icon_name = "GraphEdit"
	graph_dock.default_slot = EditorDock.DOCK_SLOT_MAIN_SCREEN
	graph_dock.available_layouts = EditorDock.DOCK_LAYOUT_MAIN_SCREEN | EditorDock.DOCK_LAYOUT_FLOATING
	graph_workspace = GraphWorkspace.new()
	graph_workspace.history = get_undo_redo()
	graph_workspace.timeline = workspace
	graph_dock.add_child(graph_workspace)
	add_dock(graph_dock)
	add_tool_menu_item(graph_dock.title, graph_dock.make_visible)
	graph_workspace.show_timeline.connect(_open_timeline)
	workspace.graph_requested.connect(_open_graph)
	workspace.graph_validation = _validate_timeline
	workspace.graph_issues = _graph_issues
	workspace.graph_context = _graph_context
	workspace.graph_test_error = _linked_test_error
	workspace.graph_rules = _graph_rules
	workspace.graph_issue_requested.connect(_locate_graph_issue)
	workspace.behavior_saved.connect(_sync_graph)


func _handles(object: Object) -> bool:
	return object is Def or object is Hurt or object is Graph or object is Character


func _edit(object: Object) -> void:
	if (object is Graph or object is Character) and not (object as Resource).resource_path.is_empty():
		graph_workspace.open_path((object as Resource).resource_path)
		graph_dock.make_visible()
	elif _handles(object) and not (object as Resource).resource_path.is_empty():
		workspace.open_path((object as Resource).resource_path)
		dock.make_visible()


func _open_timeline(path: String, window: StringName) -> void:
	linked_behavior = path
	workspace.open_path(path)
	var behavior := workspace.doc.draft as Def
	if behavior != null:
		for i: int in behavior.tracks.size():
			if behavior.tracks[i].track_id == window:
				workspace._select(i)
				workspace._seek(behavior.tracks[i].start_frame)
				break
	dock.make_visible()


func _open_graph(path: String, window: StringName) -> void:
	graph_workspace.from_timeline(path, window)
	graph_dock.make_visible()


func _validate_timeline(path: String, def: Def) -> String:
	var linked := false
	for session: RefCounted in graph_workspace.documents.values():
		if session.definition_revisions.has(path):
			linked = true
			var graph: Graph = session.with_behavior(def, path)
			var errors: PackedStringArray = session.validation_errors(graph)
			if not errors.is_empty():
				return "\n".join(errors)
			if session.dirty():
				return "Save linked changes from Combo Graph / 请从连招图保存关联改动"
	if not linked:
		var role := Character.for_action(path)
		if role != null:
			var reference := GraphWorkspace.Doc.new()
			reference.draft = role.graph
			reference.character = role
			return "\n".join(reference.validation_errors(reference.with_behavior(def, path)))
	return ""


func _graph_context(path: String) -> Dictionary:
	var session := graph_workspace.doc
	if session != null and session.definition_revisions.has(path):
		return graph_workspace.test_context()
	var role := Character.for_action(path)
	if role != null:
		return {"graph_path": role.graph.resource_path, "character_path": role.resource_path, "revision": role.graph.revision()}
	return {}


func _linked_test_error(path: String) -> String:
	if path != linked_behavior or not graph_workspace.doc.definition_revisions.has(path):
		return ""
	if graph_workspace.doc.dirty():
		return "Save the linked graph / 请先保存关联的连招图"
	var problem := graph_workspace.doc.saved_test_error()
	return graph_workspace.doc.dependency_error() if problem.is_empty() else problem


func _graph_rules(path: String) -> Variant:
	var graph := graph_workspace.doc.draft as Graph
	var node := graph.node_for(graph_workspace.selected_node) if graph != null and path == linked_behavior else null
	if node == null or node.definition == null or node.definition.resource_path != path:
		var role := Character.for_action(path)
		if role == null:
			return null
		graph = role.graph
		node = null
		for candidate: Graph.BehaviorNode in graph.nodes:
			if candidate != null and candidate.definition != null and candidate.definition.resource_path == path:
				if not candidate.definition.loop and candidate.definition.end_behavior.is_empty():
					node = candidate
				break
		if node == null:
			return null
	var result: Array[Resource] = node.rules.duplicate()
	var masked: Array[StringName] = node.blocked_globals.duplicate()
	for rule: Resource in node.rules:
		if rule.replace_global: masked.append(rule.overrides_global)
	for rule: Resource in graph.global_rules:
		if not masked.has(rule.rule_id): result.append(rule)
	return result


func _graph_issues(path: String, def: Def) -> Array[Dictionary]:
	var issues: Array[Dictionary] = []
	if path != linked_behavior:
		return issues
	for session: RefCounted in graph_workspace.documents.values():
		if not session.definition_revisions.has(path):
			continue
		var graph: Graph = session.with_behavior(def, path)
		for problem: String in session.validation_errors(graph):
			var location := problem.get_slice(":", 0).split("/")
			if location.size() >= 2:
				issues.append({"severity":"error","field":problem.get_slice(":",0),"message":problem,"graph_path":session.path,
					"node_id":location[0],"rule_id":location[1],"track_id":&""})
	return issues


func _locate_graph_issue(issue: Dictionary) -> void:
	graph_workspace.open_path(issue.graph_path)
	graph_workspace.select(issue.node_id,issue.rule_id)
	graph_workspace.tabs.current_tab = GraphWorkspace.TAB_PROPERTIES
	graph_dock.make_visible()


func _sync_graph(path: String) -> void:
	# Refresh even if this action was opened directly without a graph tab.
	ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)
	for session: RefCounted in graph_workspace.documents.values():
		if session.definition_revisions.has(path):
			session.mark_saved()
			if session == graph_workspace.doc:
				graph_workspace.refresh()


func _exit_tree() -> void:
	remove_tool_menu_item(graph_dock.title)
	remove_dock(graph_dock)
	graph_dock.queue_free()
	remove_tool_menu_item(_menu_title)
	remove_dock(dock)
	dock.queue_free()

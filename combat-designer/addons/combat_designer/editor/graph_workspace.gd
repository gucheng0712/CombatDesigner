@tool
extends VBoxContainer

const Doc = preload("graph_document.gd")
const UI = preload("graph_inspector.gd")
const Trace = preload("graph_trace.gd")
const Graph = preload("../behavior_graph.gd")
const NodeDef = preload("../behavior_node.gd")
const Rule = preload("../behavior_transition.gd")
const Def = preload("../behavior_def.gd")
const Config = preload("../character_config.gd")
const Relations = preload("graph_relations.gd")
const TaskGroups = preload("graph_task_groups.gd")

enum { TAB_RELATIONS, TAB_PROPERTIES, TAB_TRACE, TAB_DIAGNOSTICS }

signal show_timeline(path: String, window: StringName)
var history: EditorUndoRedoManager
var timeline: Control
var doc := Doc.new()
var documents: Dictionary = {}
var config: Config
var canvas := GraphEdit.new()
var inspector := UI.new()
var trace := Trace.new()
var tabs := TabContainer.new()
var relations := Relations.new()
var groups := TaskGroups.new()
var groups_toggle := Button.new()
var node_picker := OptionButton.new()
var edge_picker := OptionButton.new()
var diagnostics := ItemList.new()
var status := Label.new()
var reactions := Label.new()
var dialog := EditorFileDialog.new()
var reload_confirm := ConfirmationDialog.new()
var graph_id_field := LineEdit.new()
var selected_node: StringName
var selected_rule: StringName
var global_mode := false
var selection_is_rule := false
var dialog_action := ""
var graph_names: Dictionary = {}
var syncing_canvas := false
var camera_request := 0


func _ready() -> void:
	name = "CombatGraphWorkspace"
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var bar := HFlowContainer.new()
	add_child(bar)
	groups_toggle.name = "ToggleTaskGroups"
	groups_toggle.text = UI.t("Groups","分组")
	groups_toggle.tooltip_text = UI.t("Show or hide task groups","展开或收起制作分组目录")
	groups_toggle.toggle_mode = true
	groups_toggle.button_pressed = true
	groups_toggle.toggled.connect(func(show_groups: bool) -> void: groups.visible = show_groups)
	bar.add_child(groups_toggle)
	UI.button(bar, UI.t("Open graph","打开图"), file_dialog.bind("open"), "OpenGraph")
	UI.button(bar, UI.t("Reload","重新载入"), _request_reload)
	UI.button(bar, UI.t("New graph","新建图"), new_graph)
	UI.button(bar, UI.t("Import old actions","导入旧招式"), file_dialog.bind("legacy"))
	UI.button(bar, UI.t("Undo","撤销"), undo.bind(false), "GraphUndo")
	UI.button(bar, UI.t("Redo","重做"), undo.bind(true), "GraphRedo")
	UI.button(bar, UI.t("Save","保存"), save.bind(""), "GraphSave")
	UI.button(bar, UI.t("Test saved graph","试招已保存图"), retest, "GraphTest")
	graph_id_field.placeholder_text = UI.t("Graph ID","图标识")
	graph_id_field.tooltip_text = UI.t("Graph ID · Enter to apply","图标识 · 回车应用")
	graph_id_field.custom_minimum_size.x = 110
	graph_id_field.text_submitted.connect(_rename_graph)
	bar.add_child(graph_id_field)
	var layout := HSplitContainer.new()
	layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(layout)
	groups.name = "TaskGroups"
	layout.add_child(groups)
	groups.view_changed.connect(_group_changed)
	groups.node_requested.connect(_browse_node)
	groups.message.connect(notice)
	var main := HSplitContainer.new()
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.add_child(main)
	canvas.name = "BehaviorCanvas"
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.size_flags_stretch_ratio = 1.35
	canvas.right_disconnects = true
	canvas.node_selected.connect(_canvas_selected)
	canvas.connection_request.connect(_connect_nodes)
	canvas.disconnection_request.connect(_disconnect_nodes)
	canvas.gui_input.connect(_canvas_input)
	main.add_child(canvas)
	var details := VBoxContainer.new()
	details.custom_minimum_size.x = 325
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(details)
	details.add_child(node_picker)
	node_picker.fit_to_longest_item = false
	node_picker.item_selected.connect(_pick_node)
	details.add_child(edge_picker)
	edge_picker.fit_to_longest_item = false
	edge_picker.item_selected.connect(_pick_edge)
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details.add_child(tabs)
	relations.name = "NodeRelations"
	relations.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_child(relations)
	tabs.set_tab_title(TAB_RELATIONS, UI.t("Relations","节点关系"))
	relations.navigate.connect(_navigate_relation)
	relations.locate_window.connect(_locate_window)
	var edit := VBoxContainer.new()
	edit.name = "Properties"
	tabs.add_child(edit)
	tabs.set_tab_title(TAB_PROPERTIES, UI.t("Properties","图属性"))
	var actions := HFlowContainer.new()
	edit.add_child(actions)
	UI.button(actions, UI.t("+ Node","+ 节点"), add_node)
	UI.button(actions, UI.t("Duplicate","复制节点"), duplicate_node)
	UI.button(actions, UI.t("+ Rule","+ 规则"), add_rule)
	UI.button(actions, UI.t("Delete","删除"), delete_selection)
	reactions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	edit.add_child(reactions)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	edit.add_child(scroll)
	inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(inspector)
	inspector.applied.connect(apply_fields)
	inspector.timeline_requested.connect(open_timeline)
	inspector.definition_requested.connect(file_dialog.bind("definition"))
	trace.name = "Trace"
	tabs.add_child(trace)
	tabs.set_tab_title(TAB_TRACE, UI.t("Trace","实战记录"))
	trace.locate.connect(_locate_record)
	trace.message.connect(notice)
	diagnostics.name = "Diagnostics"
	diagnostics.item_selected.connect(_locate_diagnostic)
	tabs.add_child(diagnostics)
	tabs.set_tab_title(TAB_DIAGNOSTICS, UI.t("Issues","诊断"))
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(status)
	dialog.access = EditorFileDialog.ACCESS_RESOURCES
	dialog.filters = PackedStringArray(["*.tres ; Resources"])
	dialog.file_selected.connect(_chosen)
	dialog.files_selected.connect(_legacy)
	add_child(dialog)
	reload_confirm.dialog_text = UI.t("Discard graph edits and reopen the saved version?", "丢弃当前图草稿并重新读取磁盘版本？")
	reload_confirm.confirmed.connect(_reload)
	add_child(reload_confirm)
	var initial := str(ProjectSettings.get_setting("combat_designer/authoring/graph", ""))
	if not initial.is_empty() and ResourceLoader.exists(initial):
		open_path(initial)
	else:
		refresh()


func notice(value: String) -> void:
	status.text = value
	status.tooltip_text = value


func _request_reload() -> void:
	if doc.path.is_empty(): return
	if doc.dirty():
		reload_confirm.popup_centered()
	else:
		_reload()


func _reload() -> void:
	var path := doc.path
	var target := config.resource_path if config != null else path
	documents.erase(path)
	# Refresh external files that the engine previously cached before recreating the draft.
	for dependency: String in doc.definition_revisions:
		if FileAccess.file_exists(dependency):
			ResourceLoader.load(dependency, "", ResourceLoader.CACHE_MODE_REPLACE)
	open_path(target)


func _rename_graph(id: String) -> void:
	var graph := doc.snapshot() as Graph
	if graph != null and not id.strip_edges().is_empty():
		graph.graph_id = StringName(id.strip_edges())
		commit(graph,UI.t("Rename graph ID","修改图标识"))


func file_dialog(action: String) -> void:
	dialog_action = action
	dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	if action == "legacy":
		dialog.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILES
	if action == "save":
		dialog.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
		dialog.current_file = str((doc.draft as Graph).graph_id) + ".tres"
	dialog.popup_file_dialog()


func _chosen(path: String) -> void:
	match dialog_action:
		"open": open_path(path)
		"save": save(path)
		"definition":
			var def := ResourceLoader.load(path) as Def
			var value := doc.snapshot() as Graph
			if def == null or value == null or value.node_for(selected_node) == null:
				notice(UI.t("Choose a behavior resource","请选择行为资源"))
				return
			value.node_for(selected_node).definition = def
			commit(value, UI.t("Reference behavior","引用行为"))


func _legacy(paths: PackedStringArray) -> void:
	var defs: Array[Resource] = []
	for path: String in paths:
		var value := ResourceLoader.load(path) as Def
		if value == null:
			notice(UI.t("Expected a behavior · ","请选择行为资源 · ") + path)
			return
		defs.append(value)
	if not defs.is_empty():
		doc = Doc.new()
		config = null
		doc.draft = Graph.from_definitions(defs)
		selected_node = defs.front().behavior_id
		selected_rule = &""
		global_mode = false
		selection_is_rule = false
		refresh()


func new_graph() -> void:
	doc = Doc.new()
	doc.draft = Graph.new()
	(doc.draft as Graph).graph_id = &"behavior_graph"
	config = null
	selected_node = &""
	selected_rule = &""
	global_mode = false
	selection_is_rule = false
	add_node()


func open_path(path: String) -> void:
	if path.is_empty() or not FileAccess.file_exists(path):
		notice(UI.t("Missing file · ","文件不存在 · ") + path)
		return
	var resource := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	var target := path
	var opened_config := resource as Config
	if opened_config != null:
		if opened_config.graph == null:
			notice(UI.t("Character has no graph", "角色配置缺少行为图"))
			return
		target = opened_config.graph.resource_path
	var next := documents.get(target) as Doc
	if next == null:
		next = Doc.new()
		next.open_file(target)
		if next.draft != null:
			documents[target] = next
	doc = next
	config = opened_config
	if config == null:
		var host_config := str(ProjectSettings.get_setting("combat_designer/authoring/character", ""))
		if not host_config.is_empty() and ResourceLoader.exists(host_config):
			var c := ResourceLoader.load(host_config) as Config
			if c != null and c.graph != null and c.graph.resource_path == target:
				config = c
	selected_node = &""
	selected_rule = &""
	global_mode = false
	selection_is_rule = false
	tabs.current_tab = TAB_RELATIONS
	refresh()
	_frame_group()


func _show_selection() -> void:
	var graph := doc.draft as Graph
	var node := graph.node_for(selected_node) if graph != null else null
	node_picker.clear()
	edge_picker.clear()
	relations.present(graph, selected_node if not global_mode else &"", config)
	groups.present(doc, selected_node if not global_mode else &"")
	_mark_canvas_selection()
	if graph == null:
		inspector.present(null, [], null)
		return
	node_picker.add_item(UI.t("Global rules","全局规则"))
	node_picker.set_item_metadata(0, "")
	var ids: Array = []
	for item: NodeDef in graph.nodes:
		if item == null:
			continue
		ids.append(str(item.node_id))
		node_picker.add_item("%s   %s" % [item.node_id, item.display_name])
		node_picker.set_item_metadata(node_picker.item_count - 1, item.node_id)
		if not global_mode and item.node_id == selected_node:
			node_picker.select(node_picker.item_count - 1)
	if global_mode:
		node_picker.select(0)
	edge_picker.add_item(UI.t("Node properties","节点属性") if not global_mode else UI.t("Choose global rule","选择全局规则"))
	edge_picker.set_item_metadata(0, "")
	var rules: Array = graph.global_rules if global_mode else (node.rules if node != null else [])
	var active: Resource = null if global_mode else node
	for rule: Rule in rules:
		if rule == null:
			continue
		edge_picker.add_item("%s → %s" % [rule.rule_id, rule.target])
		edge_picker.set_item_metadata(edge_picker.item_count - 1, rule.rule_id)
		if selection_is_rule and rule.rule_id == selected_rule:
			edge_picker.select(edge_picker.item_count - 1)
			active = rule
	inspector.present(active, ids, null if global_mode else node)
	if config != null:
		reactions.text = "%s  %s / %s / %s" % [UI.t("Entry / hurt / death", "入口／受击／死亡"), config.initial_node, config.hurt_node, config.death_node]
	elif node != null and not global_mode:
		var globals: Array[String] = []
		for g: Rule in graph.global_rules:
			globals.append(str(g.rule_id))
		reactions.text = UI.t("Global rules: ", "全局规则　") + ", ".join(globals) if not globals.is_empty() else ""
	else:
		reactions.text = ""


func _pick_node(i: int) -> void:
	if i == 0:
		select(&"", &"", true)
	else:
		_browse_node(StringName(node_picker.get_item_metadata(i)))


func _pick_edge(i: int) -> void:
	select(selected_node, StringName(edge_picker.get_item_metadata(i)), global_mode)
	tabs.current_tab = TAB_PROPERTIES


func _canvas_selected(raw: Node) -> void:
	if not syncing_canvas and raw.has_meta("node_id"):
		select(raw.get_meta("node_id"), &"")


func _canvas_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	var link := canvas.get_closest_connection_at_point(click.position, 7)
	if not link.is_empty():
		var source := canvas.get_node(NodePath(link.from_node)) as GraphNode
		var node := (doc.draft as Graph).node_for(source.get_meta("node_id"))
		var index := int(link.from_port)
		if index < node.rules.size():
			select(node.node_id, node.rules[index].rule_id)


func select(node_id: StringName, rule_id: StringName, is_global := false) -> void:
	camera_request += 1
	selected_node = node_id
	selected_rule = rule_id
	global_mode = is_global
	selection_is_rule = not rule_id.is_empty()
	tabs.current_tab = TAB_PROPERTIES if selection_is_rule or is_global else TAB_RELATIONS
	var graph := doc.draft as Graph
	if graph != null and graph.node_for(node_id) != null and groups.reveal(node_id):
		_rebuild_canvas()
	_show_selection()


func _browse_node(id: StringName) -> void:
	select(id, &"")
	_focus_node(id)


func _navigate_relation(id: StringName, rule_id: StringName, is_global: bool) -> void:
	select(id, rule_id, is_global)
	_focus_node(id)


func _locate_window(id: StringName, window: StringName) -> void:
	var graph := doc.draft as Graph
	var node := graph.node_for(id) if graph != null else null
	if node != null and node.definition != null:
		select(id, &"")
		show_timeline.emit(node.definition.resource_path, window)


func _mark_canvas_selection() -> void:
	syncing_canvas = true
	var selected: GraphNode = canvas.get_node_or_null(NodePath(graph_names[selected_node])) if graph_names.has(selected_node) else null
	canvas.set_selected(selected)
	syncing_canvas = false


func _focus_node(id: StringName) -> void:
	var request := camera_request
	await get_tree().process_frame
	if request != camera_request or selected_node != id or not graph_names.has(id):
		return
	var view := canvas.get_node(NodePath(graph_names[id])) as GraphNode
	# Keep an individually chosen node legible after fitting a large group.
	if canvas.zoom < 0.85:
		canvas.zoom = 0.85
	var rect := Rect2(view.position_offset * canvas.zoom, view.size * canvas.zoom)
	var usable := _canvas_content_rect()
	if not Rect2(canvas.scroll_offset + usable.position, usable.size).encloses(rect):
		canvas.scroll_offset = rect.get_center() - usable.get_center()


func _canvas_content_rect() -> Rect2:
	var inset := Vector2(16, canvas.get_menu_hbox().size.y + 16)
	return Rect2(inset, (canvas.size - inset - Vector2(16, 24)).max(Vector2.ONE))


func _group_changed() -> void:
	var graph := doc.draft as Graph
	if graph == null: return
	if not groups.shown(selected_node) or global_mode:
		selected_node = &""
		selected_rule = &""
		selection_is_rule = false
		global_mode = false
		for n: NodeDef in graph.nodes:
			if n != null and groups.shown(n.node_id):
				selected_node = n.node_id
				break
	tabs.current_tab = TAB_RELATIONS
	_rebuild_canvas()
	_show_selection()
	_frame_group()


func _frame_group() -> void:
	camera_request += 1
	var request := camera_request
	await get_tree().process_frame
	if request != camera_request or graph_names.is_empty() or not canvas.is_visible_in_tree():
		return
	var bounds := Rect2()
	for key: StringName in graph_names:
		var view := canvas.get_node(NodePath(graph_names[key])) as GraphNode
		var rect := Rect2(view.position_offset, view.size)
		bounds = bounds.merge(rect) if bounds.has_area() else rect
	if not bounds.has_area(): return
	var usable := _canvas_content_rect()
	var fit := minf(usable.size.x / bounds.size.x, usable.size.y / bounds.size.y)
	canvas.zoom = clampf(fit, maxf(canvas.zoom_min, 0.60), minf(canvas.zoom_max, 1.0))
	canvas.scroll_offset = bounds.get_center() * canvas.zoom - usable.get_center()


func _rule(graph: Graph) -> Rule:
	var node := graph.node_for(selected_node)
	var rules: Array = graph.global_rules if global_mode else (node.rules if node != null else [])
	for r: Rule in rules:
		if r != null and r.rule_id == selected_rule:
			return r
	return null


func refresh() -> void:
	var graph := doc.draft as Graph
	graph_id_field.text = str(graph.graph_id) if graph != null else ""
	groups.present(doc, selected_node)
	if graph != null and not global_mode:
		if graph.node_for(selected_node) != null:
			groups.reveal(selected_node)
		else:
			selected_node = &""
			for n: NodeDef in graph.nodes:
				if n != null and groups.shown(n.node_id):
					selected_node = n.node_id
					break
	_rebuild_canvas()
	_show_selection()
	refresh_diagnostics()
	notice(doc.error_message if not doc.error_message.is_empty() else ("%s  %s" % ["●" if doc.dirty() else "", doc.path if not doc.path.is_empty() else UI.t("Draft","草稿")]))


func _rebuild_canvas() -> void:
	var graph := doc.draft as Graph
	canvas.clear_connections()
	for c: Node in canvas.get_children():
		if c is GraphNode:
			canvas.remove_child(c)
			c.queue_free()
	graph_names.clear()
	if graph != null:
		for i: int in graph.nodes.size():
			var node := graph.nodes[i] as NodeDef
			if node == null or not groups.shown(node.node_id):
				continue
			var view := GraphNode.new()
			view.name = "N%d" % i
			view.set_meta("node_id", node.node_id)
			view.title = str(node.node_id) if node.display_name.is_empty() else "%s · %s" % [node.display_name, node.node_id]
			view.position_offset = doc.position_for(node.node_id, i)
			view.dragged.connect(func(_old: Vector2, next: Vector2) -> void:
				if not doc.move_node(node.node_id, next):
					notice(UI.t("Could not save layout","布局保存失败")))
			for r: Rule in node.rules:
				if r != null and not groups.shown(r.target) and graph.node_for(r.target) != null:
					var link := LinkButton.new()
					link.text = "%s → %s" % [r.rule_id, r.target]
					link.tooltip_text = UI.t("Open destination in its group","在对应分组中查看目标")
					link.pressed.connect(_browse_node.bind(r.target))
					view.add_child(link)
				else:
					var label := Label.new()
					label.text = str(r.rule_id) if r != null else "?"
					view.add_child(label)
			var plus := Label.new()
			plus.text = UI.t("+ Connect", "+ 连接")
			view.add_child(plus)
			for j: int in view.get_child_count():
				view.set_slot(j, j == 0, 0, Color.SKY_BLUE, true, 0, Color.LIGHT_GREEN)
			canvas.add_child(view)
			graph_names[node.node_id] = view.name
		for n: NodeDef in graph.nodes:
			if n == null or not graph_names.has(n.node_id):
				continue
			for j: int in n.rules.size():
				var r := n.rules[j] as Rule
				if r != null and graph_names.has(r.target):
					canvas.connect_node(graph_names[n.node_id], j, graph_names[r.target], 0)


func refresh_diagnostics() -> void:
	diagnostics.clear()
	var graph := doc.draft as Graph
	if graph == null:
		if not doc.error_message.is_empty():
			diagnostics.add_item(doc.error_message)
		return
	var errs := graph.validation_errors(Doc.extension_registry())
	if config != null:
		for role: String in ["initial_node","hurt_node","death_node"]:
			if graph.node_for(config.get(role)) == null:
				errs.append("%s: %s" % [role, config.get(role)])
		errs.append_array(graph.reachability_warnings([config.initial_node,config.hurt_node,config.death_node]))
	for error: String in errs:
		diagnostics.add_item(error)
	var referenced: Dictionary = {}
	for n: NodeDef in graph.nodes:
		if n == null: continue
		for id: StringName in [n.end_target,n.landing_target]:
			referenced[id] = true
		for r: Rule in n.rules:
			if r != null: referenced[r.target] = true
	for r: Rule in graph.global_rules:
		if r != null: referenced[r.target] = true
	for n: NodeDef in graph.nodes:
		if config == null and n != null and not referenced.has(n.node_id):
			diagnostics.add_item("%s: %s" % [n.node_id, UI.t("No incoming rule; may be a scripted entry","未发现入边，可能由脚本进入")])
	tabs.set_tab_title(TAB_DIAGNOSTICS, "%s (%d)" % [UI.t("Issues","诊断"), diagnostics.item_count])


func _locate_diagnostic(index: int) -> void:
	var location := diagnostics.get_item_text(index).get_slice(":",0).split("/")
	var graph := doc.draft as Graph
	if location.is_empty() or graph == null or graph.node_for(location[0]) == null:
		return
	var rule_id := StringName(location[1]) if location.size() > 1 else &""
	select(location[0], rule_id)
	tabs.current_tab = TAB_PROPERTIES
	_focus_node(selected_node)


func commit(value: Graph, title: String) -> void:
	history.create_action(title, UndoRedo.MERGE_DISABLE, doc, false, false)
	history.add_do_method(self, "_apply", doc, value)
	history.add_undo_method(self, "_apply", doc, doc.snapshot())
	history.commit_action()


func _apply(target: Doc, value: Graph) -> void:
	target.apply_snapshot(value)
	if doc == target:
		refresh()


func undo(redo: bool) -> void:
	var stack := history.get_history_undo_redo(history.get_object_history_id(doc))
	if redo and stack.has_redo():
		stack.redo()
	elif not redo and stack.has_undo():
		stack.undo()


func apply_fields() -> void:
	var graph := doc.snapshot() as Graph
	if graph == null or inspector.active == null:
		return
	var target: Resource = _rule(graph) if selection_is_rule else graph.node_for(selected_node)
	if target == null or not inspector.write_into(target):
		notice(inspector.form_error)
		return
	if target is NodeDef:
		selected_node = target.node_id
	else:
		selected_rule = target.rule_id
	commit(graph, UI.t("Edit graph properties","修改图属性"))


func _new_id(ids: Array, stem: String) -> StringName:
	var i := 1
	while ids.has(StringName("%s_%d" % [stem,i])):
		i += 1
	return StringName("%s_%d" % [stem,i])


func add_node() -> void:
	var graph := doc.snapshot() as Graph
	if graph == null: return
	var node := NodeDef.new()
	var ids := graph.nodes.map(func(item: Resource) -> StringName: return item.node_id)
	node.node_id = _new_id(ids,"node")
	graph.nodes.append(node)
	select(node.node_id, &"")
	commit(graph, UI.t("Add node","添加节点"))
	tabs.current_tab = TAB_PROPERTIES


func duplicate_node() -> void:
	var graph := doc.snapshot() as Graph
	if graph == null or graph.node_for(selected_node) == null: return
	var node := graph.node_for(selected_node).duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as NodeDef
	node.node_id = _new_id(graph.nodes.map(func(item: Resource) -> StringName: return item.node_id), str(node.node_id))
	graph.nodes.append(node)
	select(node.node_id, &"")
	commit(graph, UI.t("Duplicate shared node","复制共享节点"))
	tabs.current_tab = TAB_PROPERTIES


func add_rule() -> void:
	_make_rule(selected_node,selected_node,global_mode)


func _make_rule(source: StringName, destination: StringName, global: bool) -> void:
	var graph := doc.snapshot() as Graph
	if graph == null or (not global and graph.node_for(source) == null): return
	var owner := graph.node_for(source)
	var rules: Array = graph.global_rules if global else owner.rules
	var r := Rule.new()
	r.rule_id = _new_id(rules.map(func(item: Resource) -> StringName: return item.rule_id), "rule")
	r.target = destination
	r.intent = &"attack"
	if owner != null and owner.definition != null:
		for track: Resource in owner.definition.tracks:
			if track.kind == &"window":
				r.window_id = track.track_id
				break
	rules.append(r)
	select(source,r.rule_id,global)
	commit(graph, UI.t("Add rule","添加规则"))


func delete_selection() -> void:
	var graph := doc.snapshot() as Graph
	if graph == null: return
	var node := graph.node_for(selected_node)
	if selection_is_rule:
		var rules: Array = graph.global_rules if global_mode else node.rules
		rules.erase(_rule(graph))
		selected_rule = &""
		selection_is_rule = false
	elif node != null:
		graph.nodes.erase(node)
	commit(graph, UI.t("Delete selection","删除选中项"))


func _connect_nodes(from: StringName, port: int, to: StringName, _input: int) -> void:
	var graph := doc.snapshot() as Graph
	var source := StringName(canvas.get_node(NodePath(from)).get_meta("node_id"))
	var dest := StringName(canvas.get_node(NodePath(to)).get_meta("node_id"))
	var node := graph.node_for(source)
	if port >= node.rules.size():
		_make_rule(source, dest, false)
	else:
		var rule := node.rules[port] as Rule
		rule.target = dest
		select(source, rule.rule_id)
		commit(graph, UI.t("Change destination","修改目标节点"))


func _disconnect_nodes(from: StringName, port: int, _to: StringName, _input: int) -> void:
	var source := StringName(canvas.get_node(NodePath(from)).get_meta("node_id"))
	var node := (doc.draft as Graph).node_for(source)
	select(source,node.rules[port].rule_id)
	delete_selection()


func open_timeline() -> void:
	var graph := doc.draft as Graph
	var node := graph.node_for(selected_node) if graph != null else null
	if node != null and node.definition != null:
		var r := _rule(graph) if selection_is_rule else null
		show_timeline.emit(node.definition.resource_path, r.window_id if r != null else &"")


func from_timeline(path: String, window: StringName) -> void:
	var graph := doc.draft as Graph
	if graph == null: return
	for node: NodeDef in graph.nodes:
		if node.definition != null and node.definition.resource_path == path:
			for rule: Rule in node.rules:
				if rule.window_id == window:
					select(node.node_id, rule.rule_id)
					_focus_node(node.node_id)
					return
			select(node.node_id, &"")
			_focus_node(node.node_id)
			return
	notice(UI.t("Behavior has no node in the open graph","当前图中没有节点引用此行为"))


func save(target: String = "") -> void:
	if doc.draft == null: return
	if doc.path.is_empty() and target.is_empty():
		file_dialog("save")
		return
	var linked: RefCounted = null
	if timeline != null and timeline.doc != null and timeline.doc.get_meta("timeline_saved",-1) != timeline.doc.get_meta("timeline_version",-1):
		linked = timeline.doc
	if config != null:
		var g := doc.draft as Graph
		for key: String in ["initial_node","hurt_node","death_node"]:
			if g.node_for(config.get(key)) == null:
				notice(UI.t("Missing reaction · ","缺少角色映射 · ") + key)
				return
	if not doc.save_pair(linked, target):
		notice(doc.error_message)
		return
	documents[doc.path] = doc
	if not doc.flush_layout():
		notice(UI.t("Graph saved; layout write failed","行为图已保存，布局写入失败"))
		return
	EditorInterface.get_resource_filesystem().update_file(doc.path)
	if linked != null and timeline != null:
		timeline.refresh()
	refresh()
	notice(UI.t("Saved · ","已保存 · ") + doc.path)


func retest() -> void:
	var problem := doc.saved_test_error()
	if timeline != null:
		for session: RefCounted in timeline.documents.values():
			if doc.definition_revisions.has(session.path) and session.get_meta("timeline_saved",-1) != session.get_meta("timeline_version",-1):
				problem = UI.t("Save the linked timeline · ","请先保存关联的时间轴 · ") + session.path
	if config != null:
		for key: String in ["initial_node","hurt_node","death_node"]:
			if (doc.draft as Graph).node_for(config.get(key)) == null:
				problem = UI.t("Missing reaction · ","缺少角色映射 · ") + key
	if not problem.is_empty() or doc.dirty() or not doc.dependency_error().is_empty():
		notice(problem if not problem.is_empty() else UI.t("Save or reload the graph first","请先保存或重新打开行为图"))
		return
	var node := (doc.draft as Graph).node_for(selected_node)
	var scene := str(ProjectSettings.get_setting("combat_designer/authoring/test_scene", ""))
	if not ResourceLoader.exists(scene) or node == null or node.definition == null:
		notice(UI.t("Choose a source node and configure test_scene","请选择来源节点并配置试招场景"))
		return
	var f := FileAccess.open("user://combat_designer_timeline_request.json",FileAccess.WRITE)
	if f == null: return
	var request := test_context()
	request["resource_path"] = node.definition.resource_path
	request["project_path"] = ProjectSettings.globalize_path("res://")
	f.store_string(JSON.stringify(request))
	f.close()
	if EditorInterface.is_playing_scene():
		EditorInterface.stop_playing_scene()
		await get_tree().process_frame
	EditorInterface.play_custom_scene(scene)
	notice(UI.t("Testing saved graph · ","正在试招已保存图 · ") + doc.path)


func test_context() -> Dictionary:
	var result := {"graph_path":doc.path,"revision":doc.saved_revision}
	if config != null:
		result.character_path = config.resource_path
	return result


func _locate_record(record: Dictionary, jump_window: bool) -> void:
	var project := str(trace.report.get("project_path",""))
	var moved := not project.is_empty() and ProjectSettings.globalize_path("res://").simplify_path() != project.simplify_path()
	var path := str(trace.report.get("graph_path", doc.path))
	if path != doc.path and FileAccess.file_exists(path):
		open_path(path)
	var graph := doc.draft as Graph
	var rev := str(record.get("revision", trace.report.get("revision", "")))
	if graph == null or (moved and (rev.is_empty() or path != doc.path)) or (not rev.is_empty() and rev != graph.revision()):
		notice(UI.t("Trace revision differs from this graph · ","记录与当前图修订不同 · ") + rev)
		return
	var source := StringName(record.get("source",""))
	var rule := StringName(record.get("rule",""))
	var node := graph.node_for(source)
	if node == null:
		notice(UI.t("Recorded node is missing · ","记录中的节点已不存在 · ") + str(source))
		return
	select(source, rule)
	if _rule(graph) == null and not rule.is_empty():
		select(source, rule, true)
	if jump_window and node.definition != null:
		show_timeline.emit(node.definition.resource_path,StringName(record.get("window","")))
	else:
		tabs.current_tab = TAB_PROPERTIES
		_focus_node(source)
	var revision_note := UI.t(" · Exact revision in relocated project"," · 已在迁移的工程中匹配同一修订") if moved else ""
	notice("%s / %s · %s%s" % [source, rule,record.get("reason",""), revision_note])

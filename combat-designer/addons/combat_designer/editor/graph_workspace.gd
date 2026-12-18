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
const VariablePanel = preload("graph_variables.gd")

enum { TAB_RELATIONS, TAB_PROPERTIES, TAB_VARIABLES, TAB_TRACE, TAB_DIAGNOSTICS }

const PORT_IN := Color("#6ea4d8")
const PORT_OUT := Color("#6ec49c")
const PORT_ADD := Color("#5c6e66")

const ROLE_DEFAULT_ACCENT := Color("#5b89b8")
const ROLE_ATTACK_ACCENT := Color("#c4764c")
const ROLE_REACTION_ACCENT := Color("#b85c5c")
const ROLE_NEUTRAL_ACCENT := Color("#565d66")

signal show_timeline(path: String, window: StringName)
var history: EditorUndoRedoManager
var timeline: Control
var doc := Doc.new()
var documents: Dictionary = {}
var config: Config
var canvas := GraphEdit.new()
var inspector := UI.new()
var trace := Trace.new()
var variables := VariablePanel.new()
var tabs := TabContainer.new()
var relations := Relations.new()
var groups := TaskGroups.new()
var groups_toggle := Button.new()
var node_picker := OptionButton.new()
var edge_picker := OptionButton.new()
var diagnostics := ItemList.new()
var status := Label.new()
var meta_label := Label.new()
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
var canvas_selection_pending := false
var camera_request := 0

var _reload_btn: Button
var _undo_btn: Button
var _redo_btn: Button
var _save_btn: Button
var _test_btn: Button
var _apply_btn: Button
var _timeline_btn: Button
var _fold_all_btn: Button
var _dup_node_btn: Button
var _add_rule_btn: Button
var _del_sel_btn: Button


func _ready() -> void:
	name = "CombatGraphWorkspace"
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 4)

	# 1. Unified Borderless Top Command Bar (matching Combat Timeline)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 3)
	add_child(bar)

	groups_toggle.name = "ToggleTaskGroups"
	groups_toggle.flat = true
	groups_toggle.theme_type_variation = &"FlatButton"
	groups_toggle.focus_mode = Control.FOCUS_NONE
	groups_toggle.toggle_mode = true
	groups_toggle.button_pressed = true
	groups_toggle.tooltip_text = UI.t("Show or hide task groups", "展开或收起制作分组目录")
	var tree_ic := _safe_icon("FileTree")
	if tree_ic != null:
		groups_toggle.icon = tree_ic
	else:
		groups_toggle.text = UI.t("Groups", "分组")
	groups_toggle.toggled.connect(func(show_groups: bool) -> void:
		groups.visible = show_groups
		_sync_groups_toggle_tint())
	bar.add_child(groups_toggle)
	_sync_groups_toggle_tint()

	bar.add_child(VSeparator.new())

	var graph_ic := _safe_icon("GraphEdit")
	if graph_ic != null:
		var badge := TextureRect.new()
		badge.texture = graph_ic
		badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var sz := maxi(14, get_theme_default_font_size())
		badge.custom_minimum_size = Vector2(sz, sz)
		badge.size_flags_vertical = SIZE_SHRINK_CENTER
		bar.add_child(badge)

	graph_id_field.name = "GraphIdField"
	graph_id_field.placeholder_text = UI.t("Graph ID", "图标识")
	graph_id_field.tooltip_text = UI.t("Graph ID · Enter to apply", "图标识 · 回车应用")
	graph_id_field.custom_minimum_size.x = 136
	graph_id_field.text_submitted.connect(_rename_graph)
	bar.add_child(graph_id_field)

	bar.add_child(VSeparator.new())

	UI.icon_button(bar, "Load", UI.t("Open", "打开"), UI.t("Open combo graph or character config…", "打开连招图或角色配置…"), file_dialog.bind("open"), "OpenGraph")
	_reload_btn = UI.icon_button(bar, "Reload", UI.t("Reload", "重载"), UI.t("Reload graph from disk", "从磁盘重新载入"), _request_reload, "ReloadGraph")
	UI.icon_button(bar, "New", UI.t("New", "新建"), UI.t("New empty combo graph", "新建空白连招图"), new_graph, "NewGraph")
	UI.icon_button(bar, "Folder", UI.t("Import", "导入"), UI.t("Import legacy action files…", "导入旧招式…"), file_dialog.bind("legacy"), "ImportLegacy")

	bar.add_child(VSeparator.new())

	_undo_btn = UI.icon_button(bar, "UndoRedo", UI.t("Undo", "撤销"), UI.t("Undo", "撤销"), undo.bind(false), "GraphUndo")
	_redo_btn = UI.icon_button(bar, "Redo", UI.t("Redo", "重做"), UI.t("Redo", "重做"), undo.bind(true), "GraphRedo")

	meta_label.name = "GraphMetaLabel"
	meta_label.size_flags_horizontal = SIZE_EXPAND_FILL
	meta_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	meta_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	meta_label.add_theme_color_override("font_color", _muted_color())
	bar.add_child(meta_label)

	bar.add_child(VSeparator.new())

	_save_btn = _cta_btn(bar, "GraphSave", UI.t("Save", "保存"), "Save", UI.t("Save combo graph (Ctrl+S)", "保存连招图 (Ctrl+S)"), save.bind(""))
	_test_btn = _cta_btn(bar, "GraphTest", UI.t("Test", "试招"), "Play", UI.t("Launch saved combo graph in Arena", "用已保存连招图启动演武庭试招"), retest)

	add_child(HSeparator.new())

	# 2. Main Split Layout: Groups | Canvas | Inspector Dock
	var layout := HSplitContainer.new()
	layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_theme_constant_override("separation", 6)
	add_child(layout)

	var ed_scale := EditorInterface.get_editor_scale()
	groups.name = "TaskGroups"
	groups.custom_minimum_size.x = int(134.0 * ed_scale)
	layout.add_child(groups)
	groups.view_changed.connect(_group_changed)
	groups.node_requested.connect(_browse_node)
	groups.message.connect(notice)

	var main := HSplitContainer.new()
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 6)
	layout.add_child(main)

	canvas.name = "BehaviorCanvas"
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.size_flags_stretch_ratio = 1.4
	canvas.right_disconnects = true
	canvas.node_selected.connect(_queue_canvas_selection)
	canvas.node_deselected.connect(_queue_canvas_selection)
	canvas.connection_request.connect(_connect_nodes)
	canvas.disconnection_request.connect(_disconnect_nodes)
	canvas.end_node_move.connect(func() -> void: _update_canvas_connections.call_deferred())
	canvas.gui_input.connect(_canvas_input)
	main.add_child(canvas)

	var details := VBoxContainer.new()
	details.custom_minimum_size.x = int(252.0 * ed_scale)
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.add_theme_constant_override("separation", 4)
	main.add_child(details)

	# Compact single-row Node › Rule context selector
	var nav_row := HBoxContainer.new()
	nav_row.add_theme_constant_override("separation", 4)
	details.add_child(nav_row)

	node_picker.fit_to_longest_item = false
	node_picker.size_flags_horizontal = SIZE_EXPAND_FILL
	node_picker.size_flags_stretch_ratio = 0.85
	node_picker.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	node_picker.tooltip_text = UI.t("Select node or global rules", "切换节点或全局规则")
	node_picker.item_selected.connect(_pick_node)
	nav_row.add_child(node_picker)

	var sep_lbl := Label.new()
	sep_lbl.text = "›"
	sep_lbl.add_theme_color_override("font_color", _muted_color())
	sep_lbl.size_flags_vertical = SIZE_SHRINK_CENTER
	nav_row.add_child(sep_lbl)

	edge_picker.fit_to_longest_item = false
	edge_picker.size_flags_horizontal = SIZE_EXPAND_FILL
	edge_picker.size_flags_stretch_ratio = 1.15
	edge_picker.tooltip_text = UI.t("Inspect node properties or choose a transition rule", "切换节点属性或选择一条转移规则")
	edge_picker.item_selected.connect(_pick_edge)
	nav_row.add_child(edge_picker)

	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details.add_child(tabs)

	# Tab 0: Node Relations
	relations.name = "NodeRelations"
	relations.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_child(relations)
	tabs.set_tab_title(TAB_RELATIONS, UI.t("Relations", "节点关系"))
	relations.navigate.connect(_navigate_relation)
	relations.locate_window.connect(_locate_window)

	# Tab 1: Properties (Sticky unified toolbar + collapsible scroll form)
	var edit := VBoxContainer.new()
	edit.name = "Properties"
	edit.add_theme_constant_override("separation", 3)
	tabs.add_child(edit)
	tabs.set_tab_title(TAB_PROPERTIES, UI.t("Properties", "图属性"))

	var prop_bar := HBoxContainer.new()
	prop_bar.add_theme_constant_override("separation", 2)
	edit.add_child(prop_bar)
	UI.icon_button(prop_bar, "Add", UI.t("+ Node", "+ 节点"), UI.t("Add new node", "添加新节点"), add_node, "AddNodeButton")
	_dup_node_btn = UI.icon_button(prop_bar, "Duplicate", UI.t("Dup", "复制"), UI.t("Duplicate node (shared behavior)", "复制节点（共享行为引用）"), duplicate_node, "DuplicateNodeButton")
	_add_rule_btn = UI.icon_button(prop_bar, "CurveCreate", UI.t("+ Rule", "+ 规则"), UI.t("Add transition rule", "添加转移规则"), add_rule, "AddRuleButton")
	_del_sel_btn = UI.icon_button(prop_bar, "Remove", UI.t("Del", "删除"), UI.t("Delete selected node or rule", "删除选中节点或规则"), delete_selection, "DeleteSelectionButton")

	var prop_spacer := Control.new()
	prop_spacer.size_flags_horizontal = SIZE_EXPAND_FILL
	prop_bar.add_child(prop_spacer)

	_timeline_btn = UI.icon_button(prop_bar, "Animation", UI.t("Timeline", "时间轴"), UI.t("Locate behavior / window in Combat Timeline", "在战斗时间轴中定位行为或窗口"), open_timeline, "Timeline")
	_fold_all_btn = UI.icon_button(prop_bar, "GuiTreeArrowDown", "▾", UI.t("Expand / collapse sections", "一键展开或收起次要分组"), _toggle_inspector_fold, "GraphFoldAll")
	_apply_btn = UI.button(prop_bar, UI.t("Apply", "应用"), apply_fields, "Apply")
	_apply_btn.tooltip_text = UI.t("Apply property edits to graph draft", "将表单修改应用到连招图草稿")

	edit.add_child(HSeparator.new())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	edit.add_child(scroll)

	var scroll_margin := MarginContainer.new()
	scroll_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_margin.add_theme_constant_override("margin_left", 4)
	scroll_margin.add_theme_constant_override("margin_right", 6)
	scroll_margin.add_theme_constant_override("margin_top", 2)
	scroll_margin.add_theme_constant_override("margin_bottom", 8)
	scroll.add_child(scroll_margin)

	inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_margin.add_child(inspector)
	inspector.applied.connect(apply_fields)
	inspector.timeline_requested.connect(open_timeline)
	inspector.definition_requested.connect(file_dialog.bind("definition"))
	inspector.fold_state_changed.connect(_sync_fold_all_btn)
	inspector.variables_requested.connect(_open_variables)

	reactions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reactions.add_theme_color_override("font_color", _muted_color())
	reactions.visible = false
	edit.add_child(reactions)

	# Tab 2: Variable definitions and graph events
	variables.name = "GraphVariables"
	tabs.add_child(variables)
	tabs.set_tab_title(TAB_VARIABLES, UI.t("Variables", "变量"))
	variables.committed.connect(commit)
	variables.locate.connect(_locate_variable)
	variables.message.connect(notice)
	tabs.get_tab_bar().clip_tabs = true

	# Tab 3: Combat Trace
	trace.name = "Trace"
	tabs.add_child(trace)
	tabs.set_tab_title(TAB_TRACE, UI.t("Trace", "实战记录"))
	trace.locate.connect(_locate_record)
	trace.message.connect(notice)

	# Tab 4: Diagnostics
	diagnostics.name = "Diagnostics"
	diagnostics.item_selected.connect(_locate_diagnostic)
	var diag_st := StyleBoxFlat.new()
	diag_st.bg_color = _editor_color("dark_color_2", Color("#1c1e21"))
	diag_st.border_color = Color(1, 1, 1, 0.10)
	diag_st.set_border_width_all(1)
	diag_st.set_corner_radius_all(2)
	diagnostics.add_theme_stylebox_override("panel", diag_st)
	tabs.add_child(diagnostics)
	tabs.set_tab_title(TAB_DIAGNOSTICS, UI.t("Issues", "诊断"))

	# 3. Clean Borderless Footer Status Strip
	add_child(HSeparator.new())
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	add_child(foot)

	status.size_flags_horizontal = SIZE_EXPAND_FILL
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status.add_theme_color_override("font_color", _muted_color())
	foot.add_child(status)

	var hint := Label.new()
	hint.text = UI.t("Drag port to connect · Click wire to edit · Ctrl+S Save", "拖出端口连线 · 点击连线编辑 · Ctrl+S 保存")
	hint.add_theme_color_override("font_color", _muted_color())
	foot.add_child(hint)

	# Dialogs
	dialog.access = EditorFileDialog.ACCESS_RESOURCES
	dialog.filters = PackedStringArray(["*.tres ; Resources"])
	dialog.file_selected.connect(_chosen)
	dialog.files_selected.connect(_legacy)
	add_child(dialog)
	reload_confirm.dialog_text = UI.t("Discard graph edits and reopen the saved version?", "丢弃当前图草稿并重新读取磁盘版本？")
	reload_confirm.confirmed.connect(_reload)
	add_child(reload_confirm)

	if history != null and history.has_signal("history_changed"):
		history.history_changed.connect(_update_history_buttons)

	var initial := str(ProjectSettings.get_setting("combat_designer/authoring/graph", ""))
	if not initial.is_empty() and ResourceLoader.exists(initial):
		open_path(initial)
	else:
		refresh()


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.ctrl_pressed and not key.alt_pressed and key.keycode == KEY_S:
		save("")
		get_viewport().set_input_as_handled()


func _editor_color(name_key: String, fallback: Color) -> Color:
	if has_theme_color(name_key, "Editor"):
		return get_theme_color(name_key, "Editor")
	return fallback


func _muted_color() -> Color:
	var c := _editor_color("font_color", Color("#e0e0e0"))
	return Color(c.r, c.g, c.b, 0.65)


func _safe_icon(icon_name: String) -> Texture2D:
	if has_theme_icon(icon_name, "EditorIcons"):
		return get_theme_icon(icon_name, "EditorIcons")
	return null


func _cta_btn(parent: Control, btn_name: String, title: String, icon_name: String, tip: String, action: Callable) -> Button:
	var b := UI.button(parent, title, action, btn_name)
	b.tooltip_text = tip
	var ic := _safe_icon(icon_name)
	if ic != null:
		b.icon = ic
	return b


func _sync_groups_toggle_tint() -> void:
	if groups_toggle == null:
		return
	if groups_toggle.button_pressed:
		groups_toggle.add_theme_color_override("icon_pressed_color", _editor_color("accent_color", Color("#6ea8dc")))
	else:
		groups_toggle.remove_theme_color_override("icon_pressed_color")


func _toggle_inspector_fold() -> void:
	inspector.toggle_fold_all()


func _sync_fold_all_btn() -> void:
	if _fold_all_btn == null:
		return
	var expand_mode := inspector.any_collapsed()
	var ic := _safe_icon("GuiTreeArrowDown" if expand_mode else "GuiTreeArrowRight")
	if ic != null:
		_fold_all_btn.icon = ic
		_fold_all_btn.text = ""
	else:
		_fold_all_btn.text = "▾" if expand_mode else "▸"
	_fold_all_btn.tooltip_text = UI.t("Expand all sections", "展开全部分组") if expand_mode else UI.t("Collapse secondary sections", "收起次要分组")


func _update_history_buttons() -> void:
	if _undo_btn == null or _redo_btn == null:
		return
	if history == null or doc == null:
		_undo_btn.disabled = true
		_redo_btn.disabled = true
		return
	var hid := history.get_object_history_id(doc)
	var ur := history.get_history_undo_redo(hid)
	if ur == null:
		_undo_btn.disabled = true
		_redo_btn.disabled = true
		return
	_undo_btn.disabled = not ur.has_undo()
	_redo_btn.disabled = not ur.has_redo()
	_undo_btn.tooltip_text = (UI.t("Undo: %s", "撤销：%s") % ur.get_current_action_name()) if ur.has_undo() else UI.t("Nothing to undo", "无可撤销操作")
	_redo_btn.tooltip_text = UI.t("Redo", "重做") if ur.has_redo() else UI.t("Nothing to redo", "无可重做操作")


func notice(value: String, color: Color = Color.TRANSPARENT) -> void:
	status.text = value
	status.tooltip_text = value
	if color == Color.TRANSPARENT:
		status.add_theme_color_override("font_color", _muted_color())
	else:
		status.add_theme_color_override("font_color", color)


func _request_reload() -> void:
	if doc.path.is_empty():
		return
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
		commit(graph, UI.t("Rename graph ID", "修改图标识"))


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
				notice(UI.t("Choose a behavior resource", "请选择行为资源"), _editor_color("warning_color", Color("#d9b45b")))
				return
			value.node_for(selected_node).definition = def
			commit(value, UI.t("Reference behavior", "引用行为"))


func _legacy(paths: PackedStringArray) -> void:
	var defs: Array[Resource] = []
	for path: String in paths:
		var value := ResourceLoader.load(path) as Def
		if value == null:
			notice(UI.t("Expected a behavior · ", "请选择行为资源 · ") + path, _editor_color("error_color", Color("#d96b6b")))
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
		notice(UI.t("Missing file · ", "文件不存在 · ") + path, _editor_color("error_color", Color("#d96b6b")))
		return
	var resource := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	var target := path
	var opened_config := resource as Config
	if opened_config != null:
		if opened_config.graph == null:
			notice(UI.t("Character has no combo graph", "角色配置缺少连招图"), _editor_color("error_color", Color("#d96b6b")))
			return
		target = opened_config.graph.resource_path
	var next := documents.get(target) as Doc
	if next == null:
		next = Doc.new()
		next.open_file(target)
		if next.draft != null:
			documents[target] = next
	doc = next
	config = opened_config if opened_config != null else Config.for_graph(target)
	doc.character = config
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
	var default_node := _default_node()
	node_picker.clear()
	edge_picker.clear()
	relations.present(graph, selected_node if not global_mode else &"", config)
	groups.present(doc, selected_node if not global_mode else &"", default_node)
	if graph == null:
		inspector.present(null, {}, null)
		_sync_property_buttons(null, null)
		reactions.visible = false
		return

	var grp_ic := _safe_icon("Groups")
	var anim_ic := _safe_icon("Animation")
	var edit_ic := _safe_icon("Edit")
	var arrow_ic := _safe_icon("Forward")

	if grp_ic != null:
		node_picker.add_icon_item(grp_ic, UI.t("Global rules", "全局规则"))
	else:
		node_picker.add_item(UI.t("Global rules", "全局规则"))
	node_picker.set_item_metadata(0, "")

	var labels: Dictionary = {}
	for item: NodeDef in graph.nodes:
		if item == null:
			continue
		var label := UI.node_label(item, default_node)
		labels[str(item.node_id)] = label
		if anim_ic != null:
			node_picker.add_icon_item(anim_ic, label)
		else:
			node_picker.add_item(label)
		node_picker.set_item_metadata(node_picker.item_count - 1, item.node_id)
		if not global_mode and item.node_id == selected_node:
			node_picker.select(node_picker.item_count - 1)
	if global_mode:
		node_picker.select(0)
	elif node == null:
		node_picker.select(-1)

	var edge_zero_title := UI.t("Node properties", "节点属性") if not global_mode else UI.t("Choose global rule", "选择全局规则")
	if edit_ic != null:
		edge_picker.add_icon_item(edit_ic, edge_zero_title)
	else:
		edge_picker.add_item(edge_zero_title)
	edge_picker.set_item_metadata(0, "")

	var rules: Array = graph.global_rules if global_mode else (node.rules if node != null else [])
	var active: Resource = null if global_mode else node
	for rule: Rule in rules:
		if rule == null:
			continue
		var caption := "%s → %s" % [rule.rule_id, rule.target]
		if arrow_ic != null:
			edge_picker.add_icon_item(arrow_ic, caption)
		else:
			edge_picker.add_item(caption)
		edge_picker.set_item_metadata(edge_picker.item_count - 1, rule.rule_id)
		if selection_is_rule and rule.rule_id == selected_rule:
			edge_picker.select(edge_picker.item_count - 1)
			active = rule

	inspector.present(active, labels, null if global_mode else node, graph)
	_sync_property_buttons(active, node)

	if config != null:
		reactions.text = "%s: %s · %s · %s" % [
			UI.t("Roles", "角色映射"),
			labels.get(str(default_node), default_node),
			config.hurt_node,
			config.death_node,
		]
		reactions.tooltip_text = UI.t("Default / Hurt / Death", "默认 / 受击 / 死亡")
		reactions.visible = true
	elif node != null and not global_mode and not graph.global_rules.is_empty():
		var globals: Array[String] = []
		for g: Rule in graph.global_rules:
			if g != null:
				globals.append(str(g.rule_id))
		reactions.text = UI.t("Global rules: ", "全局规则：") + ", ".join(globals)
		reactions.visible = not globals.is_empty()
	else:
		reactions.text = ""
		reactions.visible = false


func _sync_property_buttons(active: Resource, node: NodeDef) -> void:
	if _apply_btn != null:
		_apply_btn.disabled = active == null
	if _timeline_btn != null:
		_timeline_btn.disabled = node == null or node.definition == null or global_mode
	if _dup_node_btn != null:
		_dup_node_btn.disabled = node == null or global_mode
	if _add_rule_btn != null:
		_add_rule_btn.disabled = doc.draft == null or (not global_mode and node == null)
	if _del_sel_btn != null:
		_del_sel_btn.disabled = active == null
	_sync_fold_all_btn()


func _pick_node(i: int) -> void:
	if i == 0:
		select(&"", &"", true)
	else:
		_browse_node(StringName(node_picker.get_item_metadata(i)))


func _pick_edge(i: int) -> void:
	select(selected_node, StringName(edge_picker.get_item_metadata(i)), global_mode)
	tabs.current_tab = TAB_PROPERTIES


func _queue_canvas_selection(_view: Node) -> void:
	if syncing_canvas or canvas_selection_pending:
		return
	# A box gesture emits a signal per node. Read the result of the whole gesture update.
	canvas_selection_pending = true
	_read_canvas_selection.call_deferred()


func _read_canvas_selection() -> void:
	if not canvas_selection_pending:
		return
	canvas_selection_pending = false
	var primary := &""
	for child: Node in canvas.get_children():
		if child is GraphNode and child.selected:
			var id := StringName(child.get_meta("node_id"))
			if primary.is_empty() or id == selected_node:
				primary = id
	if primary == selected_node and not selection_is_rule and not global_mode:
		return
	_set_inspector_selection(primary, &"", false)
	_show_selection()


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
			canvas.accept_event()
			select(node.node_id, node.rules[index].rule_id)


func select(node_id: StringName, rule_id: StringName, is_global := false) -> void:
	_set_inspector_selection(node_id, rule_id, is_global)
	var graph := doc.draft as Graph
	if graph != null and graph.node_for(node_id) != null and groups.reveal(node_id):
		_rebuild_canvas()
	_mark_canvas_selection()
	_show_selection()


func _set_inspector_selection(node_id: StringName, rule_id: StringName, is_global: bool) -> void:
	camera_request += 1
	selected_node = node_id
	selected_rule = rule_id
	global_mode = is_global
	selection_is_rule = not rule_id.is_empty()
	tabs.current_tab = TAB_PROPERTIES if selection_is_rule or is_global else TAB_RELATIONS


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
	canvas_selection_pending = false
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
	if graph == null:
		return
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
	_mark_canvas_selection()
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
	if not bounds.has_area():
		return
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
	variables.present(graph)
	graph_id_field.text = str(graph.graph_id) if graph != null else ""
	groups.present(doc, selected_node, _default_node())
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
	_mark_canvas_selection()
	_show_selection()
	refresh_diagnostics()
	_sync_header_meta(graph)
	_update_history_buttons()
	_update_history_buttons.call_deferred()
	if not doc.error_message.is_empty():
		notice(doc.error_message, _editor_color("error_color", Color("#d96b6b")))
	else:
		var dirty := doc.dirty()
		var path_str := doc.path if not doc.path.is_empty() else UI.t("Unsaved draft", "新建草稿")
		notice(("%s %s" % ["●" if dirty else "", path_str]).strip_edges(), _editor_color("warning_color", Color("#d9b45b")) if dirty else Color.TRANSPARENT)


func _sync_header_meta(graph: Graph) -> void:
	var dirty := doc.dirty()
	if _reload_btn != null:
		_reload_btn.disabled = doc.path.is_empty()
	if _save_btn != null:
		_save_btn.disabled = graph == null
		if dirty:
			_save_btn.add_theme_color_override("icon_normal_color", _editor_color("accent_color", Color("#6ea8dc")))
		else:
			_save_btn.remove_theme_color_override("icon_normal_color")
	if _test_btn != null:
		_test_btn.disabled = graph == null
	if graph == null:
		meta_label.text = UI.t("No graph loaded", "未加载连招图")
		meta_label.tooltip_text = meta_label.text
		return
	var rule_count := graph.global_rules.size()
	for n: NodeDef in graph.nodes:
		if n != null:
			rule_count += n.rules.size()
	var dirty_prefix := "● " if dirty else ""
	meta_label.text = dirty_prefix + UI.t("%d nodes · %d rules", "%d 节点 · %d 规则") % [graph.nodes.size(), rule_count]
	var path_tip := doc.path if not doc.path.is_empty() else UI.t("Unsaved draft", "新建草稿")
	meta_label.tooltip_text = "%s\n%s" % [path_tip, meta_label.text]


func _default_node() -> StringName:
	return config.initial_node if config != null else &""


func _node_accent(node: NodeDef, default_node: StringName) -> Color:
	if node.node_id == default_node and not default_node.is_empty():
		return ROLE_DEFAULT_ACCENT
	if config != null and (node.node_id == config.hurt_node or node.node_id == config.death_node):
		return ROLE_REACTION_ACCENT
	if node.definition != null:
		for tr: Resource in node.definition.tracks:
			if tr != null and tr.get("kind") == &"attack":
				return ROLE_ATTACK_ACCENT
	return ROLE_NEUTRAL_ACCENT


func _style_graph_node(view: GraphNode, accent: Color) -> void:
	var bg := _editor_color("dark_color_1", Color("#25272b"))
	var panel := StyleBoxFlat.new()
	panel.bg_color = bg
	panel.border_color = Color(1, 1, 1, 0.14)
	panel.set_border_width_all(1)
	panel.border_width_top = 0
	panel.corner_radius_bottom_left = 4
	panel.corner_radius_bottom_right = 4
	panel.content_margin_left = 10
	panel.content_margin_right = 10
	panel.content_margin_top = 6
	panel.content_margin_bottom = 6
	view.add_theme_stylebox_override("panel", panel)

	var sel_col := _editor_color("accent_color", Color("#6ea8dc"))
	var panel_sel := panel.duplicate() as StyleBoxFlat
	panel_sel.border_color = sel_col
	panel_sel.set_border_width_all(2)
	panel_sel.border_width_top = 0
	view.add_theme_stylebox_override("panel_selected", panel_sel)

	var title := StyleBoxFlat.new()
	title.bg_color = Color(bg.r, bg.g, bg.b, 1.0).lightened(0.06)
	title.border_color = accent
	title.border_width_top = 2
	title.border_width_left = 1
	title.border_width_right = 1
	title.corner_radius_top_left = 4
	title.corner_radius_top_right = 4
	title.content_margin_left = 10
	title.content_margin_right = 10
	title.content_margin_top = 4
	title.content_margin_bottom = 4
	view.add_theme_stylebox_override("titlebar", title)

	var title_sel := title.duplicate() as StyleBoxFlat
	title_sel.border_color = sel_col
	title_sel.border_width_top = 2
	title_sel.border_width_left = 2
	title_sel.border_width_right = 2
	view.add_theme_stylebox_override("titlebar_selected", title_sel)


func _rebuild_canvas() -> void:
	var graph := doc.draft as Graph
	canvas.clear_connections()
	for c: Node in canvas.get_children():
		if c is GraphNode:
			canvas.remove_child(c)
			c.queue_free()
	graph_names.clear()
	if graph == null:
		return
	var default_node := _default_node()
	var default_definition := graph.node_for(default_node)
	var muted := _muted_color()
	for i: int in graph.nodes.size():
		var node := graph.nodes[i] as NodeDef
		if node == null or not groups.shown(node.node_id):
			continue
		var view := GraphNode.new()
		view.name = "N%d" % i
		view.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		view.set_meta("node_id", node.node_id)
		view.title = UI.node_label(node, default_node)
		view.position_offset = doc.position_for(node.node_id, i)
		_style_graph_node(view, _node_accent(node, default_node))
		view.dragged.connect(func(_old: Vector2, next: Vector2) -> void:
			if not doc.move_node(node.node_id, next):
				notice(UI.t("Could not save layout", "布局保存失败"), _editor_color("warning_color", Color("#d9b45b"))))

		if node.node_id != default_node:
			var entry := Label.new()
			entry.name = "Entry"
			entry.text = UI.t("Entry", "入口")
			entry.tooltip_text = str(node.node_id)
			entry.mouse_filter = Control.MOUSE_FILTER_PASS
			entry.add_theme_color_override("font_color", Color(muted.r, muted.g, muted.b, 0.58))
			view.add_child(entry)
			view.set_slot(entry.get_index(), true, 0, PORT_IN, false, 0, Color.WHITE)
		var width := 132.0 * EditorInterface.get_editor_scale()
		for j: int in node.rules.size():
			var rule := node.rules[j] as Rule
			var button := Button.new()
			button.name = "Rule%d" % j
			button.flat = true
			button.theme_type_variation = &"FlatButton"
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.clip_text = true
			button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			button.custom_minimum_size.x = width
			button.disabled = rule == null
			if rule != null:
				if default_definition != null and rule.target == default_node:
					button.clip_text = false
					button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
					button.text = _route_caption(rule.rule_id, "→", UI.node_label(default_definition, default_node))
				button.pressed.connect(_canvas_rule_pressed.bind(node.node_id, rule.rule_id, button))
			view.add_child(button)
			view.set_slot(button.get_index(), false, 0, Color.WHITE, true, 0, PORT_OUT)
		var plus := Label.new()
		plus.text = UI.t("+ Connect", "+ 连接")
		plus.add_theme_color_override("font_color", Color(muted.r, muted.g, muted.b, 0.50))
		view.add_child(plus)
		view.set_slot(plus.get_index(), false, 0, Color.WHITE, true, 0, PORT_ADD)
		canvas.add_child(view)
		graph_names[node.node_id] = view.name
	_update_canvas_connections()


func _rule_canvas_tooltip(rule: Rule, dest_label: String, is_link: bool) -> String:
	var parts := PackedStringArray()
	if is_link:
		parts.append(UI.t("Rule %s · Open %s", "规则 %s · 前往 %s") % [rule.rule_id, dest_label])
	else:
		parts.append("%s · %s → %s" % [rule.rule_id, rule.intent, dest_label])
	var meta := PackedStringArray()
	if not rule.window_id.is_empty():
		meta.append(str(rule.window_id))
	if not rule.required_hit.is_empty():
		meta.append(UI.t("hit %s", "命中 %s") % rule.required_hit)
	if rule.cost > 0:
		meta.append("-%d" % rule.cost)
	meta.append("P%d" % rule.priority)
	parts.append(" · ".join(meta))
	return "\n".join(parts)


func _update_canvas_connections() -> void:
	canvas.clear_connections()
	var graph := doc.draft as Graph
	if graph == null:
		return
	var clearance := 24.0 * EditorInterface.get_editor_scale()
	var default_node := _default_node()
	for n: NodeDef in graph.nodes:
		if n == null or not graph_names.has(n.node_id):
			continue
		var source := canvas.get_node(NodePath(graph_names[n.node_id])) as GraphNode
		var right := source.position_offset.x + maxf(source.size.x, source.get_combined_minimum_size().x)
		for j: int in n.rules.size():
			var row := source.get_node("Rule%d" % j) as Button
			var rule := n.rules[j] as Rule
			row.remove_theme_color_override("font_color")
			row.set_meta("destination", &"")
			row.text = str(rule.rule_id) if rule != null else "?"
			row.tooltip_text = row.text
			if rule == null:
				continue
			var destination := graph.node_for(rule.target)
			var dest_label := UI.node_label(destination, default_node) if destination != null else str(rule.target)
			var target := canvas.get_node_or_null(NodePath(graph_names.get(rule.target, &""))) as GraphNode
			if rule.target != default_node and target != null and target.position_offset.x >= right + clearance:
				canvas.connect_node(source.name, j, target.name, 0)
				row.tooltip_text = _rule_canvas_tooltip(rule, dest_label, false)
			elif destination != null:
				var arrow := "↩" if target != null and rule.target != default_node else "→"
				row.text = _route_caption(rule.rule_id, arrow, dest_label)
				row.tooltip_text = _rule_canvas_tooltip(rule, dest_label, true)
				row.add_theme_color_override("font_color", _editor_color("accent_color", Color("#6ea8dc")))
				row.set_meta("destination", rule.target)


func _route_caption(rule_id: StringName, arrow: String, label: String) -> String:
	return "%s %s" % [arrow, label] if str(rule_id) == label else "%s %s %s" % [rule_id, arrow, label]


func _canvas_rule_pressed(source: StringName, rule: StringName, button: Button) -> void:
	var destination := StringName(button.get_meta("destination", &""))
	if destination.is_empty():
		select(source, rule)
	else:
		_browse_node(destination)


func refresh_diagnostics() -> void:
	diagnostics.clear()
	var err_ic := _safe_icon("StatusError")
	var warn_ic := _safe_icon("StatusWarning")
	var err_col := _editor_color("error_color", Color("#d96b6b"))
	var warn_col := _editor_color("warning_color", Color("#d9b45b"))

	var graph := doc.draft as Graph
	if graph == null:
		if not doc.error_message.is_empty():
			var idx := diagnostics.add_item(doc.error_message, err_ic)
			diagnostics.set_item_custom_fg_color(idx, err_col)
		tabs.set_tab_title(TAB_DIAGNOSTICS, "%s (%d)" % [UI.t("Issues", "诊断"), diagnostics.item_count])
		return

	var errs := doc.validation_errors(graph)
	for error: String in errs:
		var idx := diagnostics.add_item(error, err_ic)
		diagnostics.set_item_custom_fg_color(idx, err_col)
		diagnostics.set_item_tooltip(idx, error)

	var warnings: Array[String] = []
	if config != null:
		warnings.append_array(graph.reachability_warnings([config.initial_node, config.hurt_node, config.death_node, config.normal_reaction, config.launch_reaction, config.heavy_reaction]))
	var referenced: Dictionary = {}
	for n: NodeDef in graph.nodes:
		if n == null:
			continue
		for id: StringName in [n.end_target, n.landing_target, n.grounded_end_target]:
			referenced[id] = true
		for r: Rule in n.rules:
			if r != null:
				referenced[r.target] = true
	for r: Rule in graph.global_rules:
		if r != null:
			referenced[r.target] = true
	for n: NodeDef in graph.nodes:
		if config == null and n != null and not referenced.has(n.node_id):
			warnings.append("%s: %s" % [n.node_id, UI.t("No incoming rule; may be a scripted entry", "未发现入边，可能由脚本进入")])
	for warning: String in warnings:
		var idx := diagnostics.add_item(warning, warn_ic)
		diagnostics.set_item_custom_fg_color(idx, warn_col)
		diagnostics.set_item_tooltip(idx, warning)

	tabs.set_tab_title(TAB_DIAGNOSTICS, "%s (%d)" % [UI.t("Issues", "诊断"), diagnostics.item_count])


func _locate_diagnostic(index: int) -> void:
	var location := diagnostics.get_item_text(index).get_slice(":", 0).split("/")
	var graph := doc.draft as Graph
	if graph != null and location.size() >= 2:
		if location.size()>=4 and location[3]=="reaction_type" and graph.node_for(location[0])!=null:
			show_timeline.emit(graph.node_for(location[0]).definition.resource_path,StringName(location[1]))
			return
		if location[0] == "variables":
			_open_variables()
			variables.reveal(location[1])
			return
		for i: int in range(1, mini(3, location.size())):
			if location[i] in ["entry_conditions", "variable_conditions", "variable_operations", "variable_events"]:
				_locate_variable({"node":"" if location[0] == "global" else location[0],
						"rule":location[1] if i == 2 else "", "field":location[i]})
				return
	if location.is_empty() or graph == null or graph.node_for(location[0]) == null:
		return
	var rule_id := StringName(location[1]) if location.size() > 1 else &""
	select(location[0], rule_id)
	tabs.current_tab = TAB_PROPERTIES
	_focus_node(selected_node)


func _open_variables() -> void:
	tabs.current_tab = TAB_VARIABLES
	variables.show_events(false)


func _locate_variable(ref: Dictionary) -> void:
	var id := StringName(ref.node)
	var rule := StringName(ref.rule)
	if id.is_empty() and rule.is_empty():
		_open_variables()
		variables.show_events(true)
		return
	select(id, rule, id.is_empty())
	tabs.current_tab = TAB_PROPERTIES
	inspector.reveal_variable_section(str(ref.field).get_slice("/", 0))
	if not id.is_empty(): _focus_node(id)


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
		notice(inspector.form_error, _editor_color("error_color", Color("#d96b6b")))
		return
	if target is NodeDef:
		selected_node = target.node_id
	else:
		selected_rule = target.rule_id
	commit(graph, UI.t("Edit graph properties", "修改图属性"))


func _new_id(ids: Array, stem: String) -> StringName:
	var i := 1
	while ids.has(StringName("%s_%d" % [stem, i])):
		i += 1
	return StringName("%s_%d" % [stem, i])


func add_node() -> void:
	var graph := doc.snapshot() as Graph
	if graph == null:
		return
	var node := NodeDef.new()
	var ids := graph.nodes.map(func(item: Resource) -> StringName: return item.node_id)
	node.node_id = _new_id(ids, "node")
	graph.nodes.append(node)
	select(node.node_id, &"")
	commit(graph, UI.t("Add node", "添加节点"))
	tabs.current_tab = TAB_PROPERTIES


func duplicate_node() -> void:
	var graph := doc.snapshot() as Graph
	if graph == null or graph.node_for(selected_node) == null:
		return
	var node := graph.node_for(selected_node).duplicate_deep(Resource.DEEP_DUPLICATE_INTERNAL) as NodeDef
	node.node_id = _new_id(graph.nodes.map(func(item: Resource) -> StringName: return item.node_id), str(node.node_id))
	graph.nodes.append(node)
	select(node.node_id, &"")
	commit(graph, UI.t("Duplicate shared node", "复制共享节点"))
	tabs.current_tab = TAB_PROPERTIES


func add_rule() -> void:
	_make_rule(selected_node, selected_node, global_mode)


func _make_rule(source: StringName, destination: StringName, global: bool) -> void:
	var graph := doc.snapshot() as Graph
	if graph == null or (not global and graph.node_for(source) == null):
		return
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
	select(source, r.rule_id, global)
	commit(graph, UI.t("Add rule", "添加规则"))


func delete_selection() -> void:
	var graph := doc.snapshot() as Graph
	if graph == null:
		return
	var node := graph.node_for(selected_node)
	if selection_is_rule:
		var rules: Array = graph.global_rules if global_mode else node.rules
		rules.erase(_rule(graph))
		selected_rule = &""
		selection_is_rule = false
	elif node != null:
		graph.nodes.erase(node)
	commit(graph, UI.t("Delete selection", "删除选中项"))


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
		commit(graph, UI.t("Change destination", "修改目标节点"))


func _disconnect_nodes(from: StringName, port: int, _to: StringName, _input: int) -> void:
	var source := StringName(canvas.get_node(NodePath(from)).get_meta("node_id"))
	var node := (doc.draft as Graph).node_for(source)
	select(source, node.rules[port].rule_id)
	delete_selection()


func open_timeline() -> void:
	var graph := doc.draft as Graph
	var node := graph.node_for(selected_node) if graph != null else null
	if node != null and node.definition != null:
		var r := _rule(graph) if selection_is_rule else null
		show_timeline.emit(node.definition.resource_path, r.window_id if r != null else &"")


func from_timeline(path: String, window: StringName) -> void:
	var graph := doc.draft as Graph
	if graph == null:
		return
	for node: NodeDef in graph.nodes:
		if node.definition != null and node.definition.resource_path == path:
			for rule: Rule in node.rules:
				if rule.window_id == window or not window.is_empty() and rule.required_hit==window:
					select(node.node_id, rule.rule_id)
					_focus_node(node.node_id)
					return
			select(node.node_id, &"")
			_focus_node(node.node_id)
			return
	notice(UI.t("Behavior has no node in the open graph", "当前图中没有节点引用此行为"), _editor_color("warning_color", Color("#d9b45b")))


func save(target: String = "") -> void:
	if doc.draft == null:
		return
	if doc.path.is_empty() and target.is_empty():
		file_dialog("save")
		return
	var linked: RefCounted = null
	if timeline != null and timeline.doc != null and timeline.doc.get_meta("timeline_saved", -1) != timeline.doc.get_meta("timeline_version", -1):
		linked = timeline.doc
	if config != null:
		var g := doc.draft as Graph
		for key: String in ["initial_node", "hurt_node", "death_node"]:
			if g.node_for(config.get(key)) == null:
				notice(UI.t("Missing reaction · ", "缺少角色映射 · ") + key, _editor_color("error_color", Color("#d96b6b")))
				return
	if not doc.save_pair(linked, target):
		notice(doc.error_message, _editor_color("error_color", Color("#d96b6b")))
		return
	documents[doc.path] = doc
	if not doc.flush_layout():
		notice(UI.t("Graph saved; layout write failed", "连招图已保存，布局写入失败"), _editor_color("warning_color", Color("#d9b45b")))
		return
	EditorInterface.get_resource_filesystem().update_file(doc.path)
	if linked != null and timeline != null:
		timeline.refresh()
	refresh()
	notice(UI.t("Saved · ", "已保存 · ") + doc.path, _editor_color("success_color", Color("#7ac789")))


func retest() -> void:
	var problem := doc.saved_test_error()
	if timeline != null:
		for session: RefCounted in timeline.documents.values():
			if doc.definition_revisions.has(session.path) and session.get_meta("timeline_saved", -1) != session.get_meta("timeline_version", -1):
				problem = UI.t("Save the linked timeline · ", "请先保存关联的时间轴 · ") + session.path
	if config != null:
		for key: String in ["initial_node", "hurt_node", "death_node"]:
			if (doc.draft as Graph).node_for(config.get(key)) == null:
				problem = UI.t("Missing reaction · ", "缺少角色映射 · ") + key
	if not problem.is_empty() or doc.dirty() or not doc.dependency_error().is_empty():
		notice(problem if not problem.is_empty() else UI.t("Save or reload the graph first", "请先保存或重新打开连招图"), _editor_color("warning_color", Color("#d9b45b")))
		return
	var node := (doc.draft as Graph).node_for(selected_node)
	var scene := str(ProjectSettings.get_setting("combat_designer/authoring/test_scene", ""))
	if not ResourceLoader.exists(scene) or node == null or node.definition == null:
		notice(UI.t("Choose a source node and configure test_scene", "请选择来源节点并配置试招场景"), _editor_color("warning_color", Color("#d9b45b")))
		return
	var f := FileAccess.open("user://combat_designer_timeline_request.json", FileAccess.WRITE)
	if f == null:
		return
	var request := test_context()
	request["resource_path"] = node.definition.resource_path
	request["project_path"] = ProjectSettings.globalize_path("res://")
	f.store_string(JSON.stringify(request))
	f.close()
	if EditorInterface.is_playing_scene():
		EditorInterface.stop_playing_scene()
		await get_tree().process_frame
	EditorInterface.play_custom_scene(scene)
	notice(UI.t("Testing saved graph · ", "正在试招已保存图 · ") + doc.path, _editor_color("success_color", Color("#7ac789")))


func test_context() -> Dictionary:
	var result := {"graph_path": doc.path, "revision": doc.saved_revision}
	if config != null:
		result.character_path = config.resource_path
	return result


func _locate_record(record: Dictionary, jump_window: bool) -> void:
	var project := str(trace.report.get("project_path", ""))
	var moved := not project.is_empty() and ProjectSettings.globalize_path("res://").simplify_path() != project.simplify_path()
	var path := str(record.get("graph_path",trace.report.get("graph_path", doc.path)))
	if path != doc.path and FileAccess.file_exists(path):
		open_path(path)
	var graph := doc.draft as Graph
	var rev := str(record.get("revision", trace.report.get("revision", "")))
	if graph == null or path != doc.path or (moved and rev.is_empty()) or (not rev.is_empty() and rev != graph.revision()):
		notice(UI.t("Trace revision differs from this graph · ", "记录与当前图修订不同 · ") + rev, _editor_color("warning_color", Color("#d9b45b")))
		return
	var source := StringName(record.get("source", ""))
	var rule := StringName(record.get("rule", ""))
	if not jump_window and record.has("variable_id"):
		var reason := str(record.get("reason", ""))
		if reason == "initial":
			_open_variables()
			variables.reveal(record.variable_id)
			return
		var field := "variable_events"
		if reason in ["land", "interrupted"]:
			source = &""
		elif record.get("scope", "") == "entry":
			source = record.target
			rule = &""
			field = "entry_conditions"
		elif not rule.is_empty():
			field = "variable_conditions" if reason == "variable" else "variable_operations"
			var owner_node := graph.node_for(source)
			if owner_node == null or not owner_node.rules.any(func(r: Resource) -> bool: return r.rule_id == rule):
				source = &""
		_locate_variable({"node":source, "rule":rule, "field":field})
		return
	var node := graph.node_for(source)
	if node == null:
		notice(UI.t("Recorded node is missing · ", "记录中的节点已不存在 · ") + str(source), _editor_color("error_color", Color("#d96b6b")))
		return
	select(source, rule)
	if _rule(graph) == null and not rule.is_empty():
		select(source, rule, true)
	if jump_window and node.definition != null:
		show_timeline.emit(node.definition.resource_path, StringName(record.get("track",record.get("window", ""))))
		if record.get("playback",false) and timeline != null:
			if not timeline.preview.show_replay(trace.report,int(record.replay_clip)):
				notice(UI.t("Clip missing or roster changed", "片段缺失或参战角色修订已变化"), _editor_color("warning_color", Color("#d9b45b")))
				return
	else:
		tabs.current_tab = TAB_PROPERTIES
		_focus_node(source)
	var revision_note := UI.t(" · Exact revision in relocated project", " · 已在迁移的工程中匹配同一修订") if moved else ""
	notice("%s / %s · %s%s" % [source, rule, record.get("reason", ""), revision_note])

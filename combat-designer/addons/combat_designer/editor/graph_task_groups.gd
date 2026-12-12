@tool
extends VBoxContainer
## A local authoring view. Membership is keyed by stable node ID in .layout.cfg.

const Document = preload("graph_document.gd")
const Graph = preload("../behavior_graph.gd")
const GraphNodeDef = preload("../behavior_node.gd")
const UI = preload("graph_inspector.gd")
const UNGROUPED := "@ungrouped"
const SECTION := "task_groups"

signal view_changed
signal node_requested(node_id: StringName)
signal message(text: String)

var active_group := ""
var tree := Tree.new()
var doc: Document
var selected_node: StringName
var _all_item: TreeItem
var _group_items: Dictionary = {}
var _node_items: Dictionary = {}
var _model: Array = []
var _updating := false
var _new_button := Button.new()
var _move_button := MenuButton.new()
var _name_dialog := ConfirmationDialog.new()
var _name_input := LineEdit.new()
var _group_error := Label.new()


func _ready() -> void:
	add_theme_constant_override("separation", 3)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 2)
	add_child(bar)
	var title := Label.new()
	title.text = UI.t("Groups", "制作分组")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if has_theme_font("bold", "EditorFonts"):
		title.add_theme_font_override("font", get_theme_font("bold", "EditorFonts"))
	bar.add_child(title)
	_new_button.name = "NewTaskGroup"
	_new_button.flat = true
	_new_button.theme_type_variation = &"FlatButton"
	_new_button.focus_mode = Control.FOCUS_NONE
	if has_theme_icon("Add", "EditorIcons"):
		_new_button.icon = get_theme_icon("Add", "EditorIcons")
		_new_button.text = ""
	else:
		_new_button.text = "+"
	_new_button.tooltip_text = UI.t("Create a task group", "新建制作分组")
	_new_button.pressed.connect(_open_new)
	bar.add_child(_new_button)
	_move_button.name = "MoveToTaskGroup"
	_move_button.flat = true
	_move_button.focus_mode = Control.FOCUS_NONE
	if has_theme_icon("MoveRight", "EditorIcons"):
		_move_button.icon = get_theme_icon("MoveRight", "EditorIcons")
		_move_button.text = ""
	else:
		_move_button.text = UI.t("Move…", "移至…")
	_move_button.tooltip_text = UI.t("Assign the selected node to a group", "将选中节点归入制作分组")
	_move_button.about_to_popup.connect(_refresh_menu)
	_move_button.get_popup().id_pressed.connect(_move_chosen)
	bar.add_child(_move_button)
	tree.name = "TaskGroupsTree"
	tree.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	tree.hide_root = true
	tree.allow_reselect = true
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.item_selected.connect(_on_selected)
	tree.item_collapsed.connect(_on_collapsed)
	var tree_st := StyleBoxFlat.new()
	tree_st.bg_color = get_theme_color("dark_color_2", "Editor") if has_theme_color("dark_color_2", "Editor") else Color("#1c1e21")
	tree_st.border_color = Color(1, 1, 1, 0.10)
	tree_st.set_border_width_all(1)
	tree_st.set_corner_radius_all(2)
	tree_st.content_margin_left = 2
	tree_st.content_margin_right = 2
	tree_st.content_margin_top = 2
	tree_st.content_margin_bottom = 2
	tree.add_theme_stylebox_override("panel", tree_st)
	add_child(tree)
	_name_dialog.title = UI.t("New task group", "新建制作分组")
	_name_dialog.dialog_hide_on_ok = false
	var fields := VBoxContainer.new()
	fields.custom_minimum_size.x = 220
	_name_input.placeholder_text = UI.t("Group name", "分组名称")
	fields.add_child(_name_input)
	_group_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fields.add_child(_group_error)
	_name_dialog.add_child(fields)
	_name_input.text_submitted.connect(func(_value: String) -> void: _confirm_name())
	_name_dialog.confirmed.connect(_confirm_name)
	add_child(_name_dialog)
	present(doc, selected_node)


func _names(layout: ConfigFile) -> PackedStringArray:
	return layout.get_value(SECTION, "names", PackedStringArray())


func _members(layout: ConfigFile) -> Dictionary:
	return layout.get_value(SECTION, "members", {})


func group_for(node_id: StringName) -> String:
	if doc == null: return UNGROUPED
	var key := str(_members(doc.layout).get(str(node_id), UNGROUPED))
	return key if key in _names(doc.layout) else UNGROUPED


func shown(node_id: StringName) -> bool:
	if node_id == &"": return false
	var key := group_for(node_id)
	return key not in _folded() and (active_group.is_empty() or active_group == key)


func group_title(key: String) -> String:
	if key == "": return UI.t("All nodes","全部节点")
	if key == UNGROUPED: return UI.t("Ungrouped","未分组")
	var english: Dictionary = doc.layout.get_value(SECTION, "english_names", {}) if doc != null else {}
	return UI.t(str(english.get(key, key)), key)


func present(next_doc: Document, node_id: StringName, default_node: StringName = &"") -> void:
	if doc != next_doc:
		active_group = ""
		_model.clear()
	doc = next_doc
	selected_node = node_id
	if not is_node_ready(): return
	var graph := doc.draft as Graph if doc != null else null
	_new_button.disabled = graph == null
	_move_button.disabled = graph == null or graph.node_for(node_id) == null
	var names := _names(doc.layout) if doc != null else PackedStringArray()
	var members := _members(doc.layout) if doc != null else {}
	var folded := _folded()
	if active_group != "" and active_group != UNGROUPED and active_group not in names:
		active_group = ""
	var model := [graph, names, members, default_node]
	_updating = true
	if model != _model or _all_item == null:
		_model = model
		_build_tree(graph, names, default_node)
	for key: String in _group_items:
		var item: TreeItem = _group_items[key]
		item.collapsed = key in folded
		if key == active_group:
			item.set_custom_color(0, get_theme_color("accent_color", "Editor"))
		else:
			item.clear_custom_color(0)
	if not _group_items.has(active_group):
		_all_item.set_custom_color(0, get_theme_color("accent_color", "Editor"))
	else:
		_all_item.clear_custom_color(0)
	var selection: TreeItem = _node_items.get(selected_node)
	if selection == null or selection.get_parent().collapsed or not shown(selected_node):
		selection = _group_items.get(active_group, _all_item)
	selection.select(0)
	_updating = false


func _build_tree(graph: Graph, names: PackedStringArray, default_node: StringName) -> void:
	_group_items.clear()
	_node_items.clear()
	tree.clear()
	var root := tree.create_item()
	_all_item = tree.create_item(root)
	_all_item.set_metadata(0, {"kind":"group", "id":""})
	_all_item.set_text(0, "%s (%d)" % [group_title(""), graph.nodes.size() if graph != null else 0])
	if has_theme_icon("Groups", "EditorIcons"):
		_all_item.set_icon(0, get_theme_icon("Groups", "EditorIcons"))
	_all_item.set_tooltip_text(0, UI.t("Show all expanded groups", "在画布中显示所有已展开的分组"))
	if graph == null: return
	for key: String in names:
		_create_group(root, key)
	var node_ic := get_theme_icon("Animation", "EditorIcons") if has_theme_icon("Animation", "EditorIcons") else null
	for node: GraphNodeDef in graph.nodes:
		if node == null: continue
		var key := group_for(node.node_id)
		if not _group_items.has(key):
			_create_group(root, key)
		var child := tree.create_item(_group_items[key])
		child.set_metadata(0, {"kind":"node", "id":node.node_id})
		child.set_text(0, UI.node_label(node, default_node))
		if node_ic != null:
			child.set_icon(0, node_ic)
		child.set_tooltip_text(0, str(node.node_id))
		_node_items[node.node_id] = child
	for key: String in _group_items:
		var item: TreeItem = _group_items[key]
		item.set_text(0, "%s (%d)" % [group_title(key), item.get_child_count()])


func _create_group(root: TreeItem, key: String) -> void:
	var item := tree.create_item(root)
	item.set_metadata(0, {"kind":"group", "id":key})
	if has_theme_icon("Folder", "EditorIcons"):
		item.set_icon(0, get_theme_icon("Folder", "EditorIcons"))
	item.set_tooltip_text(0, UI.t("Select to focus this group. Its arrow folds or unfolds its nodes on the canvas.",
			"点组名聚焦该组，点箭头收起或展开画布上的这组节点。"))
	_group_items[key] = item


func _on_selected() -> void:
	if _updating or tree.get_selected() == null: return
	var info: Dictionary = tree.get_selected().get_metadata(0)
	if info.kind == "group":
		focus_group(info.id)
	else:
		node_requested.emit.call_deferred(StringName(info.id))


func focus_group(key: String) -> void:
	if doc == null or (key not in ["", UNGROUPED] and key not in _names(doc.layout)): return
	var folded := key in _folded()
	if folded and not set_group_collapsed(key, false, false): return
	if active_group == key and not folded: return
	active_group = key
	view_changed.emit.call_deferred()


func _folded() -> PackedStringArray:
	if doc == null: return PackedStringArray()
	return doc.layout.get_value(SECTION, "folded", PackedStringArray())


func _on_collapsed(item: TreeItem) -> void:
	if _updating: return
	var info: Variant = item.get_metadata(0)
	if info is Dictionary and info.kind == "group" and info.id != "":
		set_group_collapsed(info.id, item.collapsed)


func set_group_collapsed(key: String, folded: bool, notify_view := true) -> bool:
	if doc == null or key.is_empty(): return false
	if (key in _folded()) == folded: return true
	var ok := doc.edit_layout(func(latest: ConfigFile) -> bool:
		var values: PackedStringArray = latest.get_value(SECTION, "folded", PackedStringArray())
		if folded and key not in values: values.append(key)
		if not folded: values.erase(key)
		latest.set_value(SECTION, "folded", values)
		return true)
	if _group_items.has(key):
		_updating = true
		_group_items[key].collapsed = key in _folded()
		_updating = false
	if not ok:
		_write_error()
		return false
	if folded and active_group == key:
		active_group = ""
	if notify_view:
		view_changed.emit.call_deferred()
	return true


## Programmatic navigation (trace, relation, or picker) can cross a focused group.
## The caller controls the ensuing canvas refresh.
func reveal(node_id: StringName) -> bool:
	if doc == null or node_id == &"": return false
	var key := group_for(node_id)
	var folded := key in _folded()
	if folded and not set_group_collapsed(key, false, false): return false
	var changed := not active_group.is_empty() and active_group != key
	if changed: active_group = key
	return changed or folded


func _open_new() -> void:
	_name_input.clear()
	_group_error.text = ""
	_name_dialog.popup_centered()
	_name_input.grab_focus()


func _confirm_name() -> void:
	if add_group(_name_input.text):
		_name_dialog.hide()
	else:
		_group_error.text = UI.t("Use a unique name and check that the layout is writable.",
				"请使用非空且唯一的名称，并确认布局文件可写。")


func add_group(raw_name: String) -> bool:
	var key := raw_name.strip_edges()
	if doc == null or key in ["", UNGROUPED] or key in _names(doc.layout): return false
	var ok := doc.edit_layout(func(latest: ConfigFile) -> bool:
		var names := _names(latest)
		if key in names: return false
		names.append(key)
		latest.set_value(SECTION, "names", names)
		return true)
	if not ok:
		_write_error()
		return false
	view_changed.emit.call_deferred()
	return true


func _refresh_menu() -> void:
	var menu := _move_button.get_popup()
	menu.clear()
	if doc == null or selected_node == &"": return
	var choices := _names(doc.layout)
	choices.append(UNGROUPED)
	var current := group_for(selected_node)
	for key: String in choices:
		menu.add_check_item(group_title(key))
		var index := menu.item_count - 1
		menu.set_item_metadata(index, key)
		menu.set_item_checked(index, key == current)


func _move_chosen(id: int) -> void:
	var menu := _move_button.get_popup()
	move_node_to(selected_node, str(menu.get_item_metadata(menu.get_item_index(id))))


func move_node_to(node_id: StringName, key: String) -> bool:
	if doc == null or doc.draft == null or (doc.draft as Graph).node_for(node_id) == null: return false
	if key != UNGROUPED and key not in _names(doc.layout): return false
	var ok := doc.edit_layout(func(latest: ConfigFile) -> bool:
		if key != UNGROUPED and key not in _names(latest): return false
		var members := _members(latest)
		if key == UNGROUPED:
			members.erase(str(node_id))
		else:
			members[str(node_id)] = key
		latest.set_value(SECTION, "members", members)
		return true)
	if not ok:
		_write_error()
		return false
	if not active_group.is_empty() and node_id == selected_node:
		active_group = key
	set_group_collapsed(key, false, false)
	view_changed.emit.call_deferred()
	return true


func _write_error() -> void:
	message.emit(UI.t("Could not update the task groups in the layout file.",
			"制作分组未能写入布局文件。"))

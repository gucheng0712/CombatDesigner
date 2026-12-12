@tool
extends EditorPlugin
## Installed in a disposable project only, by editor_variables.py.
const PATH := "res://samples/phase5/free_air/fighter.tres"
const Form = preload("res://addons/combat_designer/editor/graph_variable_form.gd")
var results := {}
var work: Variant
var panel: Variant
var dest := ""


func _enter_tree() -> void:
	dest = OS.get_environment("CD_VARIABLE_OUT")
	if not dest.is_empty(): _run.call_deferred()


func _check(label: String, ok: bool) -> void:
	results[label] = ok
	if not ok: printerr("Variable editor check failed: ", label)


func _pick(root: Node, control: String, value: Variant) -> void:
	var menu := root.find_child(control, true, false) as OptionButton
	for i: int in menu.item_count:
		if menu.get_item_metadata(i) == value:
			menu.select(i)
			menu.item_selected.emit(i)
			return
	_check("choice %s / %s" % [control, value], false)


func _press(parent: Node, key: String) -> void:
	var button := parent.find_child(key, true, false) as Button
	if button == null or button.disabled:
		_check("button " + key, false)
		return
	button.pressed.emit()


func _events(form: Form, count: int) -> void:
	for i: int in count:
		var menu := form.find_child("AddEvent", true, false) as MenuButton
		menu.get_popup().id_pressed.emit(0)
		var row := form.find_child("Event_" + str(i), true, false)
		_pick(row, "Variable", &"charges")
		row = form.find_child("Event_" + str(i), true, false)
		_pick(row, "Operation", &"add")
	_check("exhausted unique events / " + str(count), form.find_child("AddEvent", true, false) == null)


func _form(key: String) -> Form:
	work.inspector.reveal_variable_section(key)
	return work.inspector.find_child("VariableForm_" + key, true, false) as Form


func _create() -> void:
	work.open_path("res://samples/phase4/charge/trainee.tres")
	var original := str(work.doc.draft.revision())
	work.select(&"ready", &"")
	_press(work, "Apply")
	work.select(&"ready", &"start_charge")
	_press(work, "Apply")
	_check("unchanged legacy graph", not work.doc.dirty() and work.doc.draft.revision() == original
			and work.doc.draft.node_for(&"ready").entry_conditions == null
			and work.doc.draft.node_for(&"ready").rules[0].variable_conditions == null and work.doc.draft.variables.is_empty())
	work.open_path(PATH)
	work.tabs.current_tab = work.TAB_VARIABLES
	_press(panel, "NewVariable")
	panel.fields.variable_id.text = "permit"
	panel.fields.display_name.text = "允许出招"
	panel.fields.group.text = "测试组"
	panel.fields.bool_value.button_pressed = true
	_press(panel, "ApplyVariables")
	_check("create bool", work.doc.draft.variable_for(&"permit").default_value == true)
	_press(panel, "DuplicateVariable")
	_check("duplicate", work.doc.draft.variable_for(&"permit_1") != null)
	_press(panel, "DeleteVariable")
	_check("delete", work.doc.draft.variable_for(&"permit_1") == null)
	_press(panel, "NewVariable")
	panel.fields.variable_id.text = "charges"
	panel.fields.display_name.text = "剩余次数"
	panel.fields.group.text = "测试组"
	panel.fields.description.text = "编辑器试验"
	panel.fields.kind.select(1)
	panel.fields.kind.item_selected.emit(1)
	panel.fields.has_min.button_pressed = true
	panel.fields.has_max.button_pressed = true
	panel.fields.min_value.text = "0"
	panel.fields.max_value.text = "10"
	panel.fields.int_value.text = "11"
	_press(panel, "ApplyVariables")
	_check("reject out of bounds", work.doc.draft.variable_for(&"charges") == null)
	panel.fields.int_value.text = "6"
	panel.fields.reset_on_land.button_pressed = true
	_press(panel, "ApplyVariables")
	_check("integer bounds", work.doc.draft.variable_for(&"charges").default_value == 6)
	_check("exact int64", Form.valid_int("-9223372036854775808") and Form.valid_int("9223372036854775807")
			and not Form.valid_int("9223372036854775808") and not Form.valid_int("1.2"))
	panel.search.text = "测试组"
	panel.search.text_changed.emit("测试组")
	_check("search group", panel.list.get_root().get_child_count() == 1 and panel.list.get_root().get_first_child().get_child_count() == 2)
	panel.search.text = ""
	_press(panel, "GraphEvents")
	_events(panel.events, 2)
	_press(panel, "ApplyVariables")
	_check("graph events", work.doc.draft.variable_events.size() == 2)
	work.select(&"launcher", &"")
	var conditions := _form("entry_conditions")
	_press(conditions, "AddCondition")
	_pick(conditions, "Variable", &"permit")
	_press(conditions, "AddGroup")
	var group := conditions.find_child("Group_1", true, false)
	_pick(group, "Variable", &"charges")
	_pick(conditions.find_child("Group_1", true, false), "Comparator", &">=")
	var operand := conditions.find_child("Group_1", true, false).find_child("Value", true, false) as LineEdit
	operand.text = "5"
	operand.text_changed.emit("5")
	_events(_form("variable_events"), 4)
	_press(work, "Apply")
	_check("node events", work.doc.draft.node_for(&"launcher").variable_events.size() == 4)
	var active: Variant = work.doc.draft.node_for(&"launcher").entry_conditions
	_check("nested all and any", active.mode == &"all" and active.conditions[1].mode == &"any" and active.conditions[1].conditions[0].value == 5)
	work.select(&"idle", &"launch")
	var predicates := _form("variable_conditions")
	_press(predicates, "AddCondition")
	_pick(predicates, "Variable", &"permit")
	var ops := _form("variable_operations")
	_press(ops, "AddOperation")
	_pick(ops, "Variable", &"charges")
	_pick(ops, "Operation", &"subtract")
	_press(ops, "AddOperation")
	_pick(ops.find_child("Operation_1", true, false), "Variable", &"permit")
	_pick(ops.find_child("Operation_1", true, false), "Value", false)
	_press(ops.find_child("Operation_1", true, false), "Up")
	_press(work, "Apply")
	var launch: Variant = work.doc.draft.node_for(&"idle").rules[0]
	_check("commit operation order", launch.variable_operations[0].variable_id == &"permit" and launch.variable_operations[1].operation == &"subtract")
	var summary := ""
	for row: Dictionary in work.relations.rows_for_test().outgoing:
		if row.rule == &"launch": summary = row.condition
	_check("relation summary", summary.contains("剩余次数") and summary.contains("允许出招"))
	work.tabs.current_tab = work.TAB_VARIABLES
	panel.reveal(&"charges")
	_check("references", panel.refs.size() == 8 and panel.find_child("DeleteVariable", true, false).disabled)
	panel.fields.variable_id.text = "permit"
	_press(panel, "ApplyVariables")
	_check("reject duplicate id", work.doc.draft.variable_for(&"charges") != null)
	panel.fields.variable_id.text = "remaining"
	_press(panel, "ApplyVariables")
	_check("rename references", work.doc.draft.variable_references(&"remaining").size() == 8 and work.doc.draft.variable_references(&"charges").is_empty())
	work.undo(false)
	_check("undo rename", work.doc.draft.variable_references(&"charges").size() == 8)
	work.undo(true)
	_check("redo rename", work.doc.draft.variable_references(&"remaining").size() == 8)
	panel.reveal(&"remaining")
	_press(panel, "Reference_0")
	_check("locate graph event", panel._showing_events)
	panel.reveal(&"remaining")
	var node_index: int = panel.refs.find_custom(func(r: Dictionary) -> bool: return r.node == &"launcher")
	_press(panel, "Reference_" + str(node_index))
	_check("locate node", work.selected_node == &"launcher" and work.tabs.current_tab == work.TAB_PROPERTIES)
	work.tabs.current_tab = work.TAB_VARIABLES
	panel.reveal(&"remaining")
	var rule_index: int = panel.refs.find_custom(func(r: Dictionary) -> bool: return r.rule == &"launch")
	_press(panel, "Reference_" + str(rule_index))
	_check("locate rule", work.selected_node == &"idle" and work.selected_rule == &"launch")
	work.save("")
	_check("save", not work.doc.dirty() and work.doc.validation_errors(work.doc.draft).is_empty())


func _cold() -> void:
	var graph: Variant = work.doc.draft
	var def: Variant = graph.variable_for(&"remaining")
	_check("integer roundtrip", def.default_value is int and def.default_value == 6 and def.max_value == 10 and def.reset_on_land)
	_check("text roundtrip", def.group == "测试组" and def.description == "编辑器试验")
	_check("references roundtrip", graph.variable_references(&"remaining").size() == 8)
	_check("event bindings", graph.node_for(&"launcher").variable_events[2].track_id == &"lift_swing" and graph.node_for(&"launcher").variable_events[3].track_id == &"lift")
	_check("rule condition", graph.node_for(&"idle").rules[0].variable_conditions.conditions[0].value == true)
	var flag: Variant = graph.node_for(&"idle").rules[0].variable_operations[0].value
	var zero: Variant = graph.node_for(&"enemy_step").entry_conditions.conditions[0].value
	_check("false true zero roundtrip", flag is bool and flag == false and graph.variable_for(&"permit").default_value == true
			and zero is int and zero == 0)
	var trace: Variant = work.trace
	_check("trace load", trace.open_report(dest.path_join("trace.json")))
	trace.filters.variable_id.text = "permit"
	trace.refresh()
	var failure := -1
	for i: int in trace.rows.item_count:
		var row: Dictionary = trace.rows.get_item_metadata(i)
		if row.get("scope") == "rule" and not row.passed:
			failure = i
			break
	_check("find rejected rule", failure >= 0)
	if failure >= 0:
		trace._select(failure)
		_check("condition details", trace.detail.text.contains("permit ==") and trace.detail.text.contains("idle"))
		trace._locate(false)
		_check("condition navigation", work.selected_node == &"idle" and work.selected_rule == &"launch")
	trace.monitor_toggle.button_pressed = true
	var monitor: Variant = trace.monitor
	_check("actor and step switch", monitor.actor.item_count == 2 and monitor.step.item_count > 1)
	monitor._advance(-1)
	monitor._advance(1)
	var found := false
	for i: int in monitor.list.item_count:
		var change: Dictionary = monitor.list.get_item_metadata(i)
		if change.get("variable_id") == "permit":
			monitor._locate(i)
			found = work.selected_node == &"idle" and work.selected_rule == &"launch"
	_check("locate last write", found)


func _capture() -> void:
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = Vector2i(1480, 900)
	EditorInterface.distraction_free_mode = true
	work.get_parent().make_visible()
	await get_tree().create_timer(0.5).timeout
	work._browse_node(&"air_first")
	work.tabs.current_tab = work.TAB_VARIABLES
	panel.reveal(&"air_steps_left")
	await get_tree().create_timer(0.55).timeout
	get_viewport().get_texture().get_image().save_png(dest.path_join("variables.png"))
	work.tabs.current_tab = work.TAB_PROPERTIES
	work.inspector.reveal_variable_section("entry_conditions")
	await get_tree().create_timer(0.5).timeout
	get_viewport().get_texture().get_image().save_png(dest.path_join("conditions.png"))
	EditorInterface.get_dock_by_name("2D").make_visible()
	await get_tree().process_frame


func _run() -> void:
	await get_tree().create_timer(1.0).timeout
	while EditorInterface.get_resource_filesystem().is_scanning(): await get_tree().process_frame
	work = EditorInterface.get_base_control().find_child("CombatGraphWorkspace", true, false)
	work.open_path(PATH)
	await get_tree().process_frame
	panel = work.variables
	if DisplayServer.get_name() != "headless": await _capture()
	var cold := OS.get_environment("CD_VARIABLE_COLD") == "1"
	if cold: _cold()
	else: _create()
	await get_tree().create_timer(0.2).timeout
	var passed := not results.is_empty() and not results.values().has(false)
	var report := {"checks":results, "passed":passed, "revision":work.doc.draft.revision()}
	var out := FileAccess.open(dest.path_join("cold.json" if cold else "edit.json"), FileAccess.WRITE)
	out.store_string(JSON.stringify(report, "  "))
	out.close()
	get_tree().quit(0 if passed else 1)


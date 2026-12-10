@tool
extends "res://addons/graph_acceptance/base.gd"
## Installed only in the temporary GD-SNG editor project.

var tree: Tree
var panel: Control
var source_hash: String
var source_revision: String


func run() -> void:
	await step(1.8)
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = Vector2i(1480, 900)
	while EditorInterface.get_resource_filesystem().is_scanning():
		await step()
	work = EditorInterface.get_base_control().find_child("CombatGraphWorkspace", true, false)
	if not check("Graph editor loaded", is_instance_valid(work), true): return
	EditorInterface.distraction_free_mode = true
	work.get_parent().make_visible()
	await step()
	tree = control("TaskGroupsTree") as Tree
	panel = control("NodeRelations")
	if not check("Task navigation and relations present", tree != null and panel != null, true): return
	if not check("Chinese editor labels loaded", TranslationServer.get_tool_locale().begins_with("zh"), true): return
	source_hash = FileAccess.get_sha256(work.doc.path)
	source_revision = work.doc.draft.revision()
	if not await jump_session(): return
	if not await chain_session(): return
	if not await fold_session(): return
	if not check("Layout navigation preserved graph revision", work.doc.draft.revision(), source_revision): return
	if not check("Layout navigation preserved graph source", FileAccess.get_sha256(work.doc.path), source_hash): return
	if not check("Navigation left graph clean", work.doc.dirty(), false): return
	if not await edit_session(): return
	# Leave the tested plugin before tearing down the isolated editor's focused controls.
	EditorInterface.get_dock_by_name("2D").make_visible()
	await step()
	finish()


func groups() -> Array[TreeItem]:
	return tree.get_root().get_children()


func group_item(id: String) -> TreeItem:
	for group: TreeItem in groups():
		var data: Dictionary = group.get_metadata(0)
		if data.get("id", "") == id:
			return group
	return null


func node_item(id: String) -> TreeItem:
	for group: TreeItem in groups():
		for node: TreeItem in group.get_children():
			var data: Dictionary = node.get_metadata(0)
			if data.get("id", "") == id:
				return node
	return null


func click_at(p: Vector2) -> void:
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.global_position = p
		event.position = p
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		get_viewport().push_input(event, true)
	await step()


func tree_click(item: TreeItem) -> bool:
	if not is_instance_valid(item):
		return check("Requested directory item exists", false, true)
	tree.scroll_to_item(item)
	await step(0.12)
	var local := tree.get_item_area_rect(item, 0).get_center()
	if not check("Visible directory row: " + item.get_text(0), tree.get_item_at_position(local) == item, true): return false
	await click_at(tree.get_global_transform() * local)
	return true


func canvas_nodes() -> Array[String]:
	var result: Array[String] = []
	for node: Node in work.canvas.get_children():
		if node is GraphNode and node.is_visible_in_tree() and node.has_meta("node_id"):
			result.append(str(node.get_meta("node_id")))
	result.sort()
	return result


func relation(direction: String, kind: String, source: String, target: String, rule: String = "") -> Control:
	for c: Node in panel.find_children("*", "Control", true, false):
		if c.is_queued_for_deletion() or c.get_meta("direction", "") != direction: continue
		var row: Dictionary = c.get_meta("relation", {})
		if row.get("kind") == kind and row.get("source") == source and row.get("target") == target and row.get("rule", "") == rule:
			return c as Control
	return null


func row_check(direction: String, kind: String, source: String, target: String, rule: String = "") -> bool:
	var row := relation(direction, kind, source, target, rule)
	var label := "%s: %s → %s (%s/%s)" % [direction, source, target, kind, rule]
	if not check(label, row != null, true): return false
	var condition := row.find_child("TriggerLabel", true, false) as Label
	if not check(label + " has visible trigger", condition != null and condition.is_visible_in_tree() and not condition.text.is_empty(), true): return false
	checks.back()["trigger"] = condition.text
	return true


func link(row: Control, button: String) -> bool:
	var target := row.find_child(button, true, false) as BaseButton
	if not check("Link available: " + button, target != null and not target.disabled, true): return false
	var pressed: Array[bool] = [false]
	target.pressed.connect(func() -> void: pressed[0] = true, CONNECT_ONE_SHOT)
	await click(target)
	return check("Native link received the click: " + button, pressed[0], true)


func jump_session() -> bool:
	if not await tree_click(group_item("空中动作")): return false
	if not await tree_click(node_item("jump")): return false
	var jump_card: GraphNode = work.canvas.get_node(NodePath(work.graph_names[&"jump"]))
	var title_point := jump_card.get_global_transform() * Vector2(jump_card.size.x * 0.5, 12)
	if not check("Jump card is in the canvas viewport", work.canvas.get_global_rect().has_point(title_point), true): return false
	if not check("Directory navigation keeps jump clear of the graph toolbar", title_point.y > work.canvas.get_menu_hbox().get_global_rect().end.y, true): return false
	if not check("Directory navigation brings the selected node to readable scale", work.canvas.zoom >= 0.849, true): return false
	# Change selection without panning, then verify the actual mouse hit selects this card.
	work.select(&"fall", &"")
	await click_at(title_point)
	if not check("Selected jump", str(work.selected_node), "jump"): return false
	if not check("Selecting a node presents relations", panel.is_visible_in_tree(), true): return false
	if not row_check("incoming", "input", "idle", "jump", "jump"): return false
	if not row_check("outgoing", "end", "jump", "fall"): return false
	if not row_check("outgoing", "landing", "jump", "land"): return false
	if not row_check("outgoing", "input", "jump", "air_attack", "air"): return false
	var end_text: String = relation("outgoing", "end", "jump", "fall").find_child("TriggerLabel", true, false).text
	if not check("Natural exit explains the final zero-based frame of the 21-frame action", end_text.contains("20"), true): return false
	var air_text: String = relation("outgoing", "input", "jump", "air_attack", "air").find_child("TriggerLabel", true, false).text
	if not check("Aerial attack requires attack, airborne footing and the full window", air_text.contains("attack") and air_text.contains("在空中") and air_text.contains("[0, 21)"), true): return false
	var expected: Array[String] = ["air_attack", "air_land", "fall", "jump", "land"]
	if not check("Air task filters canvas", canvas_nodes(), expected): return false
	screenshot("jump.png")
	if not await link(relation("outgoing", "end", "jump", "fall"), "NodeLink"): return false
	if not check("Natural exit opens fall", str(work.selected_node), "fall"): return false
	if not row_check("incoming", "end", "jump", "fall"): return false
	return true


func chain_session() -> bool:
	if not await tree_click(group_item("地面连段")): return false
	if not await tree_click(node_item("light_attack")): return false
	var expected: Array[String] = ["light_attack", "light_follow", "light_third", "special"]
	if not check("Ground task filters canvas", canvas_nodes(), expected): return false
	if not row_check("outgoing", "input", "light_attack", "light_follow", "follow"): return false
	if not row_check("outgoing", "input", "light_attack", "special", "finisher"): return false
	if not row_check("outgoing", "input", "light_attack", "dodge", "dodge"): return false
	var description: String = relation("outgoing", "input", "light_attack", "special", "finisher").find_child("TriggerLabel", true, false).text
	if not check("Special gate includes hit segment and cost", description.contains("strike_a") and description.contains("4"), true): return false
	screenshot("ground-chain.png")
	if not await link(relation("outgoing", "input", "light_attack", "light_follow", "follow"), "NodeLink"): return false
	if not check("Second attack opens", str(work.selected_node), "light_follow"): return false
	if not row_check("incoming", "input", "light_attack", "light_follow", "follow"): return false
	if not row_check("outgoing", "input", "light_follow", "light_third", "third_cut"): return false
	if not await link(relation("outgoing", "input", "light_follow", "light_third", "third_cut"), "NodeLink"): return false
	if not check("Third attack opens", str(work.selected_node), "light_third"): return false
	if not row_check("outgoing", "end", "light_third", "idle"): return false
	if not await tree_click(node_item("light_attack")): return false
	if not await link(relation("outgoing", "input", "light_attack", "dodge", "dodge"), "NodeLink"): return false
	if not check("Cross-group jump selects dodge", str(work.selected_node), "dodge"): return false
	if not check("Cross-group target visible on focused canvas", canvas_nodes().has("dodge"), true): return false
	if not await tree_click(group_item("")): return false
	if not check("All graph nodes available", canvas_nodes().size(), work.doc.draft.nodes.size()): return false
	return true


func toggle_group(key: String) -> bool:
	var item := group_item(key)
	tree.scroll_to_item(item)
	await step(0.12)
	var rect := tree.get_item_area_rect(item, 0)
	var fold_point := Vector2(tree.get_theme_constant("item_margin") * 0.5 + 3.0, rect.get_center().y)
	var state := item.collapsed
	await click_at(tree.get_global_transform() * fold_point)
	return check("Task disclosure arrow toggles: " + key, group_item(key).collapsed, not state)


func fold_session() -> bool:
	var initial := canvas_nodes()
	var ground_nodes := ["light_attack", "light_follow", "light_third", "special"]
	if not await toggle_group("地面连段"): return false
	var remaining := canvas_nodes()
	if not check("Fold hides only the four ground nodes from the overview", initial.filter(func(id: String) -> bool: return id not in ground_nodes), remaining): return false
	if not await toggle_group("地面连段"): return false
	if not check("Expanding restores all four ground nodes", canvas_nodes(), initial): return false
	var names := ["基础移动", "地面连段", "空中动作", "防御与闪避", "受击与死亡"]
	for group: String in names:
		if not await toggle_group(group): return false
	if not check("Folding every group clears the overview canvas", canvas_nodes().size(), 0): return false
	for group: String in names:
		if not await toggle_group(group): return false
	return check("Expanding every group restores the full graph", canvas_nodes(), initial)


func edit_session() -> bool:
	if not await tree_click(group_item("空中动作")): return false
	if not await tree_click(group_item("地面连段")): return false
	var first := node_item("light_attack")
	if first.get_parent().collapsed:
		first.get_parent().collapsed = false
		await step()
	if not await tree_click(first): return false
	var row := relation("outgoing", "input", "light_attack", "light_follow", "follow")
	var request := []
	work.show_timeline.connect(func(path: String, window: StringName) -> void: request.assign([path, str(window)]), CONNECT_ONE_SHOT)
	if not await link(row, "WindowLink"): return false
	var timeline: Control = work.timeline
	if not check("Window link requests the exact source action and window", request, ["res://samples/phase2/actions/playable/light_attack.tres", "follow_window"]): return false
	var action := timeline.doc.draft as Def
	if not check("Window link locates the actual timeline track", str(action.tracks[timeline.selection].track_id), "follow_window"): return false
	if not check("Transition window opens its timeline", timeline.is_visible_in_tree(), true): return false
	work.get_parent().make_visible()
	await step()
	row = relation("outgoing", "input", "light_attack", "light_follow", "follow")
	if not await link(row, "RuleLink"): return false
	if not check("Rule navigation selects existing authored rule", str(work.selected_rule), "follow"): return false
	if not check("Property form for selected edge is visible", work.inspector.is_visible_in_tree(), true): return false
	if not await tree_click(node_item("light_attack")): return false
	var canvas: GraphEdit = work.canvas
	var start: GraphNode = canvas.get_node(NodePath(work.graph_names[&"light_attack"]))
	var destination: GraphNode = canvas.get_node(NodePath(work.graph_names[&"light_follow"]))
	var a := (start.position_offset + start.get_output_port_position(0)) * canvas.zoom
	var b := (destination.position_offset + destination.get_input_port_position(0)) * canvas.zoom
	var curve := canvas.get_connection_line(a, b)
	var point := curve[curve.size() / 2] - canvas.scroll_offset
	var connection := canvas.get_closest_connection_at_point(point)
	if not check("Native graph resolves the displayed combo edge", connection.get("to_node", &""), destination.name): return false
	await click_at(canvas.get_global_transform() * point)
	if not check("Clicking the edge opens its property form", work.selected_rule == &"follow" and work.inspector.is_visible_in_tree(), true): return false
	if not await choose(work.inspector.fields.required_hit, "strike_a"): return false
	await click(control("Apply"))
	if not check("Existing rule form still applies changes", gate(), "strike_a"): return false
	await click(control("GraphUndo"))
	return check("Undo restored the initial rule", gate(), "")

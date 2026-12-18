@tool
extends VBoxContainer
## Compact icon-first combat decision trace viewer & locator.

const UI = preload("graph_inspector.gd")
const Monitor = preload("graph_variable_monitor.gd")
const VariableForm = preload("graph_variable_form.gd")

signal locate(record: Dictionary, timeline: bool)
signal message(text: String)

var filters: Dictionary = {}
var rows := ItemList.new()
var detail := TextEdit.new()
var range_label := Label.new()
var report: Dictionary = {}
var selected: Dictionary = {}
var dialog := EditorFileDialog.new()
var monitor := Monitor.new()
var monitor_toggle := CheckButton.new()
var contacts_only := CheckButton.new()
var filterbar := HFlowContainer.new()
var actor_menu := MenuButton.new()
var target_menu := MenuButton.new()
var stages := MenuButton.new()
var replay_button: Button


func _ready() -> void:
	add_theme_constant_override("separation", 4)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 2)
	add_child(bar)
	UI.icon_button(bar, "Reload", UI.t("Latest", "最近"), UI.t("Load latest combat trace", "载入最近实战记录"), load_latest, "LatestTrace")
	UI.icon_button(bar, "Load", UI.t("Open", "打开"), UI.t("Open trace report JSON…", "打开实战记录文件…"), pick_file.bind(false), "OpenTrace")
	UI.icon_button(bar, "Save", UI.t("Export", "导出"), UI.t("Export trace report JSON…", "导出实战记录文件…"), pick_file.bind(true), "ExportTrace")
	bar.add_child(VSeparator.new())
	UI.icon_button(bar, "GraphEdit", UI.t("Rule", "规则"), UI.t("Locate selected decision's rule in Combo Graph", "在连招图中定位所选记录的规则"), _locate.bind(false), "TraceRule")
	UI.icon_button(bar, "Animation", UI.t("Window", "窗口"), UI.t("Locate selected decision's window in Combat Timeline", "在战斗时间轴中定位所选记录的窗口"), _locate.bind(true), "TraceWindow")

	UI.icon_button(bar,"CollisionShape3D",UI.t("Segment","攻击段"),UI.t("Locate attack segment","定位实际攻击段"),_locate_segment,"TraceSegment")
	range_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	range_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	range_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if has_theme_color("font_color", "Editor"):
		var fc := get_theme_color("font_color", "Editor")
		range_label.add_theme_color_override("font_color", Color(fc.r, fc.g, fc.b, 0.68))
	bar.add_child(range_label)

	UI.icon_button(bar, "Clear", "×", UI.t("Clear all filters", "清空筛选条件"), _clear_filters, "ClearTraceFilters")

	monitor_toggle.name = "MonitorVariables"
	monitor_toggle.text = UI.t("Variable monitor", "变量监视")
	monitor_toggle.toggled.connect(_toggle_monitor)
	var options := HFlowContainer.new()
	add_child(options)
	options.add_child(monitor_toggle)
	contacts_only.name = "ResolvedContacts"
	contacts_only.text = UI.t("Resolved contacts", "关键接触")
	contacts_only.tooltip_text = UI.t("Show hits and blocks only, then locate the attack segment", "只看已结算的命中和防御，选中后可定位攻击段")
	contacts_only.toggled.connect(func(_on: bool) -> void: refresh())
	options.add_child(contacts_only)
	_bind_instances(options, actor_menu, "actor", UI.t("Actor", "角色实例"))
	_bind_instances(options, target_menu, "target_actor", UI.t("Victim", "受击者"))
	stages.text = UI.t("Chapters", "阶段索引") + " ▾"
	options.add_child(stages)
	stages.hide()
	stages.get_popup().index_pressed.connect(func(index: int) -> void:
		_clear_filters()
		filters.world_step.text = str(int(report.encounter_replay.chapters[index].step))
		refresh())
	replay_button = UI.button(options, UI.t("Replay", "接触回放"), _replay, "ReplayContact")
	replay_button.hide()
	monitor.size_flags_vertical = SIZE_EXPAND_FILL
	monitor.locate.connect(locate.emit)
	add_child(monitor)
	monitor.hide()
	filterbar.add_theme_constant_override("h_separation", 4)
	filterbar.add_theme_constant_override("v_separation", 3)
	add_child(filterbar)
	for pair: Array in [
		["actor", "Actor", "角色"],
		["phase", "Phase", "阶段"],
		["world_step", "Step", "步"],
		["execution", "Exec", "执行"],
		["attack_instance","Instance","攻击实例"],
		["entity","Skill instance","技能实例"],
		["segment","Segment","攻击段"],
		["target_actor","Victim","受击者"],
		["outcome","Outcome","结果"],
		["rule", "Rule", "规则"],
		["input_sequence", "Input", "输入"],
		["variable_id", "Variable", "变量"],
	]:
		var field := LineEdit.new()
		field.placeholder_text = UI.t(pair[1], pair[2])
		field.tooltip_text = field.placeholder_text
		field.custom_minimum_size.x = 68
		field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		field.text_changed.connect(func(_s: String) -> void: refresh())
		filterbar.add_child(field)
		filters[pair[0]] = field

	rows.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.item_selected.connect(_select)
	rows.item_activated.connect(func(i: int) -> void: _select(i); _locate(false))
	var list_st := StyleBoxFlat.new()
	list_st.bg_color = get_theme_color("dark_color_2", "Editor") if has_theme_color("dark_color_2", "Editor") else Color("#1c1e21")
	list_st.border_color = Color(1, 1, 1, 0.10)
	list_st.set_border_width_all(1)
	list_st.set_corner_radius_all(2)
	rows.add_theme_stylebox_override("panel", list_st)
	add_child(rows)

	detail.editable = false
	detail.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	detail.custom_minimum_size.y = 92
	detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail.size_flags_stretch_ratio = 0.6
	if has_theme_font("source", "EditorFonts"):
		detail.add_theme_font_override("font", get_theme_font("source", "EditorFonts"))
	add_child(detail)

	dialog.access = EditorFileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray(["*.json ; JSON"])
	dialog.file_selected.connect(_file_chosen)
	add_child(dialog)
	refresh()


func _bind_instances(bar: Container, button: MenuButton, key: String, label: String) -> void:
	bar.add_child(button)
	button.text = label + " ▾"
	button.hide()
	var popup := button.get_popup()
	popup.index_pressed.connect(func(index: int) -> void:
		(filters[key] as LineEdit).text = popup.get_item_text(index) if index > 0 else ""
		refresh())


func _load_instances() -> void:
	# Use the roster, not the graph path. Several instances may share a graph.
	var roster: Variant = report.get("revision_by_actor")
	var ids: Array = roster.keys() if roster is Dictionary else []
	ids.sort()
	for button: MenuButton in [actor_menu, target_menu]:
		button.visible = not monitor_toggle.button_pressed and ids.size() > 1
		var popup := button.get_popup()
		popup.clear()
		popup.add_item(UI.t("All", "全部"))
		for id: String in ids:
			popup.add_item(id)
	var replay: Dictionary = report.get("encounter_replay", {})
	stages.visible = not monitor_toggle.button_pressed and not replay.is_empty()
	replay_button.visible = stages.visible
	var chapters := stages.get_popup()
	chapters.clear()
	for chapter: Dictionary in replay.get("chapters",[]):
		chapters.add_item("W%d · %s" % [chapter.step,chapter.label])


func _replay() -> void:
	if not selected.has("replay_clip"):return
	var record := selected.duplicate()
	record["playback"] = true
	locate.emit(record,true)


func _toggle_monitor(active: bool) -> void:
	contacts_only.visible = not active
	_load_instances()
	filterbar.visible = not active
	rows.visible = not active
	detail.visible = not active
	monitor.visible = active
	if active: monitor.present(report.get("records", []), selected)


func _clear_filters() -> void:
	contacts_only.set_pressed_no_signal(false)
	for key: String in filters:
		(filters[key] as LineEdit).text = ""
	refresh()


func pick_file(save: bool) -> void:
	dialog.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE if save else EditorFileDialog.FILE_MODE_OPEN_FILE
	dialog.popup_file_dialog()


func _file_chosen(path: String) -> void:
	if dialog.file_mode == EditorFileDialog.FILE_MODE_OPEN_FILE:
		open_report(path)
	elif not report.is_empty():
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			message.emit(UI.t("Cannot write ", "写入失败 ") + path)
			return
		file.store_string(JSON.stringify(report, "  "))
		file.close()


func load_latest() -> void:
	open_report(str(ProjectSettings.get_setting("combat_designer/authoring/trace_file", "user://combat_designer_graph_trace.json")))


func open_report(path: String) -> bool:
	if not FileAccess.file_exists(path):
		message.emit(UI.t("No trace file · ", "找不到实战记录 · ") + path)
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary or not parsed.get("records") is Array:
		message.emit(UI.t("Invalid trace report", "记录格式无效"))
		return false
	if parsed.has("encounter_replay"):
		var replay: Variant = parsed.encounter_replay
		if not replay is Dictionary or not replay.get("frames") is Dictionary or not replay.get("chapters") is Array \
				or not replay.get("clips") is Array or not replay.has("last_step") or not parsed.get("revision_by_actor") is Dictionary:
			message.emit(UI.t("Invalid replay index", "回放索引无效"))
			return false
	report = parsed
	_load_instances()
	refresh()
	return true


static func resolved_contact(record: Dictionary) -> bool:
	# Independent skills carry their own execution and spawn track. Keep
	# those rows intact so locating a hit jumps back to the cast.
	return record.get("phase") in ["contact", "entity"] and record.get("reason") in ["hit", "block"]


func refresh() -> void:
	rows.clear()
	detail.text = ""
	selected = {}
	replay_button.disabled = true
	replay_button.tooltip_text = UI.t("Select a recorded contact", "选择带片段的命中或格挡记录")
	if monitor.visible: monitor.present(report.get("records", []), selected)
	if report.is_empty():
		range_label.text = UI.t("No trace loaded", "未载入记录")
		range_label.tooltip_text = range_label.text
		return
	var first_s := str(report.get("first_step", "—"))
	var last_s := str(report.get("last_step", "—"))
	var trunc := UI.t("Truncated", "已截断") if report.get("truncated", false) else UI.t("Complete", "完整")
	range_label.text = "%s–%s · %s" % [first_s, last_s, trunc]
	range_label.tooltip_text = "%s %s – %s · %s" % [UI.t("World steps", "世界步"), first_s, last_s, trunc]
	var replay: Dictionary = report.get("encounter_replay",{})
	if not replay.is_empty():
		var status := UI.t("Highlights", "关键片段")
		if replay.get("truncated",false):status += UI.t(" truncated", "已截断")
		range_label.text = status + " · Trace " + range_label.text
		range_label.tooltip_text += "\n%s · %d / %d" % [status, replay.frames.size(),replay.last_step]

	var ok_ic := get_theme_icon("StatusSuccess", "EditorIcons") if has_theme_icon("StatusSuccess", "EditorIcons") else null
	var warn_ic := get_theme_icon("StatusWarning", "EditorIcons") if has_theme_icon("StatusWarning", "EditorIcons") else null
	var err_ic := get_theme_icon("StatusError", "EditorIcons") if has_theme_icon("StatusError", "EditorIcons") else null
	var ok_col := get_theme_color("success_color", "Editor") if has_theme_color("success_color", "Editor") else Color("#7ac789")
	var warn_col := get_theme_color("warning_color", "Editor") if has_theme_color("warning_color", "Editor") else Color("#d9b45b")
	var err_col := get_theme_color("error_color", "Editor") if has_theme_color("error_color", "Editor") else Color("#d96b6b")

	for record: Dictionary in report.get("records", []):
		if contacts_only.button_pressed and not resolved_contact(record):continue
		var include := true
		for key: String in filters:
			var query := (filters[key] as LineEdit).text.strip_edges()
			if query.is_empty():
				continue
			var raw: Variant = record.get(key, "")
			if key=="outcome" and raw is Dictionary: raw=raw.get("outcome","")
			if key=="target_actor" and raw=="" and query in record.get("contributors",[]): continue
			var matches := str(raw) == query
			if raw is float or raw is int:
				matches = query.is_valid_int() and int(raw) == query.to_int()
			if not matches:
				include = false
				break
		if include:
			var reason := str(record.get("reason", ""))
			var low := reason.to_lower()
			var ic: Texture2D = null
			var col := Color.TRANSPARENT
			if low.contains("selected") or low.contains("applied") or low.contains("entered") or low.contains("win"):
				ic = ok_ic
				col = ok_col
			elif low.contains("reject") or low.contains("fail") or low.contains("missing") or low.contains("required") or low.contains("block"):
				ic = err_ic
				col = err_col
			elif not reason.is_empty():
				ic = warn_ic
				col = warn_col
			var label := "#%s · %s · %s · %s" % [
				record.get("world_step", ""),
				record.get("actor", ""),
				record.get("rule", record.get("phase", "")),
				reason,
			]
			if contacts_only.button_pressed:
				label = "#%d · %s / %s / %s → %s · %s" % [record.world_step, record.actor,
						record.get("source",""), record.get("segment",""), record.get("target_actor",""), reason]
				if record.has("entity"):
					label += " · %s #%d" % [record.get("track",""), record.entity]
			elif record.has("target_actor"):
				label+="  ·  %s → %s" % [record.get("segment",record.get("source","")),record.target_actor]
			if record.has("variable_id"):
				label = "W%d · %s · %s" % [int(record.world_step), record.actor, _variable_summary(record)]
				if record.get("phase") == "condition":
					ic = ok_ic if record.passed else err_ic
					col = ok_col if record.passed else err_col
				else:
					ic = ok_ic
					col = ok_col
			var idx := rows.add_item(label, ic)
			if col != Color.TRANSPARENT:
				rows.set_item_custom_fg_color(idx, col)
			rows.set_item_tooltip(idx, label if record.has("variable_id") else "%s / %s · %s" % [record.get("phase", ""), record.get("rule", ""), reason])
			rows.set_item_metadata(idx, record)


func _select(i: int) -> void:
	selected = rows.get_item_metadata(i)
	replay_button.disabled = not selected.has("replay_clip")
	if not replay_button.disabled:
		replay_button.tooltip_text = UI.t("Replay in Timeline", "在 Timeline 中回放接触双方与场地预警")
	detail.text = JSON.stringify(selected, "  ")
	var absent := UI.t("Not recorded","未记录")
	var summary_line := "%s → %s   ·   %s %s   ·   %s %s" % [selected.get("source",""),selected.get("target",""),
			UI.t("Evidence","命中依据"),selected.get("contributors",selected.get("target_actor",absent)),
			UI.t("Action target","行动对象"),selected.get("motion_target",absent)]
	var feedback := feedback_line(selected, report.records)
	if not feedback.is_empty():
		detail.text = feedback + "\n" + detail.text
	detail.text = str(selected.get("summary", summary_line)) + "\n" + detail.text
	detail.scroll_vertical = 0
	if selected.has("variable_id"):
		var summary := _variable_summary(selected)
		var last: Dictionary = selected.get("last_change", {})
		if not last.is_empty():
			summary += "\n" + UI.t("Last write", "上次修改") + " · W%d · %s · %s" % [
					int(last.world_step), last.source, VariableForm.trigger_label(last.reason)]
		detail.text = summary + "\n\n" + detail.text


# The sample may add a reaction or control summary after a contact.
# Join by the recorded attack instance, never the currently open resource.
static func feedback_line(row: Dictionary, records: Array) -> String:
	var contact := row
	if row.get("phase") == "exchange" or (row.has("summary") and row.has("segment") and row.has("execution")):
		for item: Dictionary in records:
			if item.get("phase") == "contact" and item.has("attacker_freeze") \
					and item.world_step == row.world_step and item.actor == row.actor \
					and item.execution == row.execution and item.segment == row.segment \
					and item.target_actor == row.get("target_actor"):
				contact = item
				break
	if not contact.has("attacker_freeze"):
		return ""
	var text := "%s / %s / %s   ·   %s %d/%df" % [contact.actor, contact.segment,
			contact.get("region", "—"), UI.t("Hit stop", "攻/受顿帧"), contact.attacker_freeze, contact.target_freeze]
	var camera := row if row.has("camera_fired") else contact
	if camera.has("camera_fired"):
		text += "   ·   %s %s" % [UI.t("Camera", "镜头"),
				camera.get("camera_reason", UI.t("On", "已触发") if camera.camera_fired else UI.t("Off", "未触发"))]
	return text


func _variable_summary(record: Dictionary) -> String:
	if record.get("phase") == "condition":
		var result := UI.t("Pass", "满足") if record.passed else UI.t("Fail", "未满足")
		return "%s %s %s · %s · %s %s" % [record.variable_id, record.comparator, record.expected,
				result, UI.t("actual", "实际"), record.actual]
	return "%s · %s → %s · %s" % [record.variable_id, record.before, record.after, VariableForm.trigger_label(record.reason)]


func _locate(timeline: bool) -> void:
	if monitor.visible:
		var indices := monitor.list.get_selected_items()
		if not indices.is_empty(): monitor._locate(indices[0])
		return
	if selected.is_empty():
		message.emit(UI.t("Select a recorded decision first", "请先选择一条实战记录"))
	else:
		locate.emit(selected, timeline)


func _locate_segment() -> void:
	if str(selected.get("segment","")).is_empty():
		message.emit(UI.t("Select a record with a segment","请选择带有攻击段的记录"))
		return
	var record := selected.duplicate()
	record["window"]=record.get("track",record.segment)
	locate.emit(record,true)

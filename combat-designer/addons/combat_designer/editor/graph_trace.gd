@tool
extends VBoxContainer

const UI = preload("graph_inspector.gd")

signal locate(record: Dictionary, timeline: bool)
signal message(text: String)

var filters: Dictionary = {}
var rows := ItemList.new()
var detail := TextEdit.new()
var range_label := Label.new()
var report: Dictionary = {}
var selected: Dictionary = {}
var dialog := EditorFileDialog.new()


func _ready() -> void:
	var bar := HFlowContainer.new()
	add_child(bar)
	UI.button(bar, UI.t("Latest trace","最近实战记录"), load_latest, "LatestTrace")
	UI.button(bar, UI.t("Open…","打开…"), pick_file.bind(false))
	UI.button(bar, UI.t("Export…","导出…"), pick_file.bind(true))
	UI.button(bar, UI.t("Locate rule","定位规则"), _locate.bind(false), "TraceRule")
	UI.button(bar, UI.t("Locate window","定位窗口"), _locate.bind(true), "TraceWindow")
	var filterbar := HFlowContainer.new()
	add_child(filterbar)
	for pair: Array in [["actor","Actor","角色"],["world_step","Step","世界步"],["execution","Execution","执行编号"],["rule","Rule","规则"],["input_sequence","Input","输入序号"]]:
		var field := LineEdit.new()
		field.placeholder_text = UI.t(pair[1],pair[2])
		field.tooltip_text = field.placeholder_text
		field.custom_minimum_size.x = 85
		field.text_changed.connect(func(_s: String) -> void: refresh())
		filterbar.add_child(field)
		filters[pair[0]] = field
	add_child(range_label)
	rows.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.item_selected.connect(_select)
	rows.item_activated.connect(func(i: int) -> void: _select(i); _locate(false))
	add_child(rows)
	detail.editable = false
	detail.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	detail.custom_minimum_size.y = 90
	add_child(detail)
	dialog.access = EditorFileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray(["*.json ; JSON"])
	dialog.file_selected.connect(_file_chosen)
	add_child(dialog)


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
		message.emit(UI.t("No trace file · ","找不到实战记录 · ") + path)
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary or not parsed.get("records") is Array:
		message.emit(UI.t("Invalid trace report","记录格式无效"))
		return false
	report = parsed
	refresh()
	return true


func refresh() -> void:
	rows.clear()
	detail.text = ""
	selected = {}
	range_label.text = "%s %s – %s  ·  %s" % [UI.t("World steps","世界步"), report.get("first_step","—"), report.get("last_step","—"), UI.t("Truncated","已截断") if report.get("truncated",false) else UI.t("Complete","完整")]
	for record: Dictionary in report.get("records", []):
		var include := true
		for key: String in filters:
			var query := (filters[key] as LineEdit).text.strip_edges()
			if query.is_empty():
				continue
			var raw: Variant = record.get(key, "")
			var matches := str(raw) == query
			if raw is float or raw is int:
				matches = query.is_valid_int() and int(raw) == query.to_int()
			if not matches:
				include = false
				break
		if include:
			var idx := rows.add_item("%s · %s · %s / %s · %s" % [record.get("world_step",""),record.get("actor",""),record.get("phase",""),record.get("rule",""),record.get("reason","")])
			rows.set_item_metadata(idx, record)


func _select(i: int) -> void:
	selected = rows.get_item_metadata(i)
	detail.text = JSON.stringify(selected, "  ")


func _locate(timeline: bool) -> void:
	if selected.is_empty():
		message.emit(UI.t("Select a recorded decision first","请先选择一条实战记录"))
	else:
		locate.emit(selected, timeline)

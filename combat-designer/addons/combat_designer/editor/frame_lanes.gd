@tool
extends Control
## One integer boundary per column. The resource changes only on mouse release.

const Def = preload("../behavior_def.gd")
const Track = preload("../behavior_track.gd")
const I18n = preload("timeline_i18n.gd")

const EDGE_TOLERANCE := 7.0

const COLORS := {
	&"attack": Color("#a55d46"),
	&"spawn": Color("#427ba2"),
	&"event": Color("#9f8644"),
	&"window": Color("#467f7b"),
	&"effect": Color("#696c9a"),
}
const KIND_KEYS := {
	&"attack": "kind_attack",
	&"event": "kind_event",
	&"spawn": "kind_spawn",
	&"window": "kind_window",
	&"effect": "kind_effect",
}

signal seek(frame: int)
signal select_track(index: int)
signal interval_changed(index: int, start: int, end: int)
signal toggle_playback()
signal delete_requested()
signal zoom_changed(factor: float)

var GUTTER := 180.0
var HEADER := 36.0
var ROW := 32.0

var definition: Def
var cursor := 0
var selected := -1
var drag_mode := ""
var origin_frame := 0
var start := 0
var end := 0
var drag_start := 0
var drag_end := 0
var zoom_factor := 1.0
var _hover_row := -1
var _hover_part := ""
var _issue_severity_by_track: Dictionary = {}
var _window_rule_counts: Dictionary = {}


func _ready() -> void:
	focus_mode = FOCUS_ALL
	size_flags_horizontal = SIZE_EXPAND_FILL
	mouse_default_cursor_shape = CURSOR_ARROW
	_sync_metrics()


func _editor_color(name_key: String, fallback: Color) -> Color:
	if has_theme_color(name_key, "Editor"):
		return get_theme_color(name_key, "Editor")
	return fallback


func _font_size() -> int:
	return maxi(12, get_theme_default_font_size())


func _sync_metrics() -> void:
	var fs := float(_font_size())
	HEADER = maxf(34.0, fs + 20.0)
	ROW = maxf(30.0, fs + 16.0)
	GUTTER = maxf(176.0, fs * 12.0)


func set_data(value: Def, selection: int, frame: int, track_issues: Array[Dictionary] = []) -> void:
	if definition != value:
		drag_mode = ""
	definition = value
	selected = selection
	cursor = frame
	_sync_metrics()
	_rebuild_annotations(track_issues)
	_update_min_size()
	queue_redraw()


func set_zoom(factor: float) -> void:
	var clamped := clampf(factor, 1.0, 4.0)
	if is_equal_approx(clamped, zoom_factor):
		return
	zoom_factor = clamped
	_update_min_size()
	queue_redraw()


func _update_min_size() -> void:
	var rows := 1 if definition == null else maxi(definition.tracks.size(), 1)
	var base_w := 420.0
	if zoom_factor > 1.01 and get_parent() is Control:
		var parent_w := (get_parent() as Control).size.x
		base_w = maxf(base_w, GUTTER + maxf(240.0, parent_w - GUTTER) * zoom_factor)
	custom_minimum_size = Vector2(base_w, HEADER + ROW * rows + 8.0)


func _rebuild_annotations(track_issues: Array[Dictionary]) -> void:
	_issue_severity_by_track.clear()
	for issue: Dictionary in track_issues:
		var tid := StringName(issue.get("track_id", &""))
		if tid.is_empty():
			continue
		var sev := str(issue.get("severity", "warning"))
		if not _issue_severity_by_track.has(tid) or sev == "error":
			_issue_severity_by_track[tid] = sev
	_window_rule_counts.clear()
	if definition == null:
		return
	for rule: Resource in definition.transitions:
		if rule == null:
			continue
		var wid := StringName(rule.get("window_id"))
		if not wid.is_empty():
			_window_rule_counts[wid] = int(_window_rule_counts.get(wid, 0)) + 1


func boundary_x(frame: int) -> float:
	return GUTTER + (size.x - GUTTER - 14.0) * frame / maxi(1, definition.frame_count)


func at_frame(x: float) -> int:
	return roundi((x - GUTTER) * maxi(1, definition.frame_count) / maxf(1.0, size.x - GUTTER - 14.0))


func _hit_part(track: Track, x: float) -> String:
	if x < GUTTER:
		return "gutter"
	var sx := boundary_x(track.start_frame)
	var ex := boundary_x(track.end_frame)
	var tol := minf(EDGE_TOLERANCE, maxf(3.0, (ex - sx) * 0.28))
	if track.kind not in [&"event",&"spawn"] and absf(x - sx) <= tol:
		return "left"
	if track.kind not in [&"event",&"spawn"] and absf(x - ex) <= tol:
		return "right"
	if x >= sx - 2.0 and x <= maxf(ex + 2.0, sx + 8.0):
		return "body"
	return "empty"


func _draw() -> void:
	_sync_metrics()
	var font := get_theme_default_font()
	var fs := _font_size()
	var sub_fs := maxi(12, fs - 1)

	var bg_base := _editor_color("dark_color_2", Color("#1e1e1e"))
	var bg_alt := _editor_color("dark_color_1", Color("#232323"))
	var bg_header := _editor_color("base_color", Color("#282828"))
	var bg_gutter := _editor_color("dark_color_1", Color("#222222"))
	var line_div := Color(1, 1, 1, 0.13)
	var line_row := Color(1, 1, 1, 0.06)
	var grid_minor := Color(1, 1, 1, 0.045)
	var grid_major := Color(1, 1, 1, 0.11)
	var accent := _editor_color("accent_color", Color("#6ea8dc"))
	var text_primary := _editor_color("font_color", Color("#e0e0e0"))
	var text_muted := Color(text_primary.r, text_primary.g, text_primary.b, 0.62)
	var err_col := _editor_color("error_color", Color("#d96b6b"))
	var warn_col := _editor_color("warning_color", Color("#d9b45b"))
	var playhead_col := Color("#d8c593")
	var playhead_band := Color(playhead_col.r, playhead_col.g, playhead_col.b, 0.08)
	var motion_col := Color(accent.r, accent.g, accent.b, 0.65)

	draw_rect(Rect2(Vector2.ZERO, size), bg_base)
	draw_rect(Rect2(0, 0, size.x, HEADER), bg_header)
	draw_rect(Rect2(0, HEADER, GUTTER, maxf(0.0, size.y - HEADER)), bg_gutter)
	draw_line(Vector2(0, HEADER), Vector2(size.x, HEADER), line_div, 1.0)
	draw_line(Vector2(GUTTER, 0), Vector2(GUTTER, size.y), line_div, 1.0)

	var header_baseline := HEADER * 0.5 + fs * 0.32
	if definition == null:
		draw_string(font, Vector2(10, header_baseline), I18n.t("tracks_header"), HORIZONTAL_ALIGNMENT_LEFT, int(GUTTER - 16), fs, text_muted)
		draw_rect(Rect2(Vector2(0.5, 0.5), size - Vector2.ONE), Color(1, 1, 1, 0.12), false, 1.0)
		return

	var track_count := definition.tracks.size()
	draw_string(font, Vector2(10, header_baseline), I18n.t("tracks_header_count", [track_count]), HORIZONTAL_ALIGNMENT_LEFT, int(GUTTER - 18), fs, text_muted)

	var length := maxi(1, definition.frame_count)
	var col_w := maxf(1.0, boundary_x(1) - boundary_x(0))

	var cur_x0 := boundary_x(cursor)
	var cur_x1 := boundary_x(mini(length, cursor + 1))
	draw_rect(Rect2(cur_x0, HEADER, maxf(2.0, cur_x1 - cur_x0), maxf(0.0, size.y - HEADER)), playhead_band)

	var min_label_px := maxf(34.0, float(sub_fs) * 2.8)
	var label_skip := maxi(1, ceili(min_label_px / col_w))
	if label_skip > 2 and label_skip <= 5:
		label_skip = 5
	elif label_skip > 5:
		label_skip = 5 * ceili(float(label_skip) / 5.0)
	var minor_skip := 1 if col_w >= 8.0 else (2 if col_w >= 4.0 else label_skip)

	var ruler_text_y := maxf(float(sub_fs) + 2.0, HEADER - 13.0)
	for frame: int in range(0, length + 1, minor_skip):
		var x := boundary_x(frame)
		var is_major := (frame % label_skip == 0) or frame == length
		draw_line(
			Vector2(x, HEADER - (7.0 if is_major else 4.0)),
			Vector2(x, size.y),
			grid_major if is_major else grid_minor,
			1.0
		)
		if is_major and frame != cursor and (frame == 0 or frame == length or absf(boundary_x(length) - x) > min_label_px * 0.7 or frame % label_skip == 0):
			var label_str := str(frame)
			var tx := x - (4.0 if frame < 10 else 8.0)
			if frame == length:
				tx = minf(tx, size.x - float(sub_fs) * 1.6)
			draw_string(font, Vector2(tx, ruler_text_y), label_str, HORIZONTAL_ALIGNMENT_LEFT, -1, sub_fs, text_primary if frame == cursor else text_muted)

	if not is_zero_approx(definition.motion_distance) or definition.motion_curve != null:
		var m_end := length if definition.motion_end_frame == -1 else clampi(definition.motion_end_frame, 0, length)
		var m_start := clampi(definition.motion_start_frame, 0, length)
		if m_end > m_start:
			var mx0 := boundary_x(m_start)
			var mx1 := boundary_x(m_end)
			draw_rect(Rect2(mx0, HEADER - 3.0, maxf(3.0, mx1 - mx0), 2.5), motion_col)

	if track_count == 0:
		draw_string(
			font,
			Vector2(GUTTER + 14, HEADER + ROW * 0.5 + fs * 0.32),
			I18n.t("tracks_empty_hint"),
			HORIZONTAL_ALIGNMENT_LEFT,
			int(maxf(80.0, size.x - GUTTER - 24.0)),
			fs,
			text_muted
		)

	for i: int in track_count:
		var track := definition.tracks[i] as Track
		if track == null:
			continue
		var y := HEADER + i * ROW
		var text_y := y + ROW * 0.5 + fs * 0.34
		var sub_text_y := y + ROW * 0.5 + sub_fs * 0.34
		var is_sel := (i == selected)
		var is_hov := (i == _hover_row)
		var base_col: Color = COLORS.get(track.kind, Color("#666666"))

		if i % 2 == 1:
			draw_rect(Rect2(GUTTER + 1.0, y, maxf(0.0, size.x - GUTTER - 1.0), ROW), bg_alt)
		if is_hov and not is_sel:
			draw_rect(Rect2(0, y, size.x, ROW), Color(1, 1, 1, 0.04))
		if is_sel:
			draw_rect(Rect2(0, y, size.x, ROW), Color(accent.r, accent.g, accent.b, 0.14))
		draw_rect(Rect2(0, y + 3.0, 3.0, ROW - 6.0), base_col.lightened(0.18) if is_sel else base_col)
		draw_line(Vector2(0, y + ROW), Vector2(size.x, y + ROW), line_row, 1.0)

		var badge_x := GUTTER - 8.0
		var sev := str(_issue_severity_by_track.get(track.track_id, ""))
		if not sev.is_empty():
			badge_x -= 10.0
			draw_circle(Vector2(badge_x + 4.0, y + ROW * 0.5), 4.0, err_col if sev == "error" else warn_col)
			badge_x -= 4.0
		if not track.is_built_in():
			var ext_txt := I18n.t("ext_badge")
			var ext_w := float(sub_fs) * (1.9 if ext_txt.length() > 1 else 1.4)
			badge_x -= ext_w
			draw_string(font, Vector2(badge_x, sub_text_y), ext_txt, HORIZONTAL_ALIGNMENT_LEFT, int(ext_w), sub_fs, text_muted)
			badge_x -= 4.0
		if track.kind == &"window":
			var refs := int(_window_rule_counts.get(track.track_id, 0))
			if refs > 0:
				var ref_text := "×%d" % refs
				var ref_w := float(sub_fs) * 2.0
				badge_x -= ref_w
				draw_string(font, Vector2(badge_x, sub_text_y), ref_text, HORIZONTAL_ALIGNMENT_LEFT, int(ref_w), sub_fs, text_muted)
				badge_x -= 4.0

		var title := track.resource_name if not track.resource_name.is_empty() else String(track.track_id)
		var max_title_w := maxi(28, int(badge_x - 14.0))
		draw_string(font, Vector2(12.0, text_y), title, HORIZONTAL_ALIGNMENT_LEFT, max_title_w, fs, Color.WHITE if is_sel else text_primary)

		var dragging_this := is_sel and drag_mode in ["left", "right", "body"]
		var first := drag_start if dragging_this else track.start_frame
		var last := drag_end if dragging_this else track.end_frame
		var x0 := boundary_x(first)
		var x1 := boundary_x(last)
		var box_w := maxf(6.0, x1 - x0)
		var box := Rect2(x0, y + 4.0, box_w, ROW - 8.0)
		var active_now := cursor >= first and cursor < last

		if track.kind in [&"event",&"spawn"]:
			var ev_fill := base_col.lightened(0.12) if (active_now or is_sel) else base_col
			draw_rect(box, ev_fill)
			if is_sel or dragging_this:
				draw_rect(box, Color("#f2f2f2"), false, 1.5)
			var cx := x0 + box_w * 0.5
			var cy := y + ROW * 0.5
			var dr := minf(6.0, (ROW - 12.0) * 0.5)
			var diamond := PackedVector2Array([
				Vector2(cx, cy - dr),
				Vector2(cx + dr, cy),
				Vector2(cx, cy + dr),
				Vector2(cx - dr, cy),
			])
			draw_colored_polygon(diamond, Color("#efe5c4") if active_now else base_col.lightened(0.22))
			draw_polyline(PackedVector2Array([diamond[0], diamond[1], diamond[2], diamond[3], diamond[0]]), Color("#1e1e1e"), 1.2, true)
		else:
			var fill := base_col.lightened(0.10) if active_now else base_col
			if not track.is_built_in():
				fill = fill.darkened(0.24)
			var bar_style := StyleBoxFlat.new()
			bar_style.bg_color = fill
			bar_style.border_color = Color("#f0f0f0") if (is_sel or dragging_this) else Color(1, 1, 1, 0.28 if is_hov else 0.12)
			bar_style.set_border_width_all(1 if not (is_sel or dragging_this) else 2)
			bar_style.set_corner_radius_all(3)
			draw_style_box(bar_style, box)

			var show_handles := track.is_built_in() and (is_sel or is_hov or dragging_this) and box.size.x >= 16.0
			if show_handles:
				var left_hot := (dragging_this and drag_mode == "left") or (is_hov and _hover_part == "left")
				var right_hot := (dragging_this and drag_mode == "right") or (is_hov and _hover_part == "right")
				draw_rect(Rect2(box.position.x + 1.0, box.position.y + 3.0, 2.5, box.size.y - 6.0), Color.WHITE if left_hot else Color(1, 1, 1, 0.35))
				draw_rect(Rect2(box.end.x - 3.5, box.position.y + 3.0, 2.5, box.size.y - 6.0), Color.WHITE if right_hot else Color(1, 1, 1, 0.35))

			var span := last - first
			var range_label := "[%d, %d) · %df" % [first, last, span]
			var short_label := "%d–%d" % [first, last]
			var clip_text_col := Color("#f5f5f5")
			if box.size.x >= float(sub_fs) * 8.2:
				draw_string(font, Vector2(box.position.x + 8.0, sub_text_y), range_label, HORIZONTAL_ALIGNMENT_LEFT, int(box.size.x - 14.0), sub_fs, clip_text_col)
			elif box.size.x >= float(sub_fs) * 3.8:
				draw_string(font, Vector2(box.position.x + 6.0, sub_text_y), short_label, HORIZONTAL_ALIGNMENT_LEFT, int(box.size.x - 10.0), sub_fs, clip_text_col)

		if dragging_this:
			draw_dashed_line(Vector2(x0, HEADER), Vector2(x0, size.y), Color(1, 1, 1, 0.45), 1.0, 4.0)
			draw_dashed_line(Vector2(x1, HEADER), Vector2(x1, size.y), Color(1, 1, 1, 0.45), 1.0, 4.0)
			var delta_start := first - start
			var delta_end := last - end
			var delta_hint := ""
			if drag_mode == "left" or drag_mode == "body":
				delta_hint = " (%+df)" % delta_start
			elif drag_mode == "right":
				delta_hint = " (%+df)" % delta_end
			var callout := I18n.t("callout_event", [first, delta_hint]) if track.kind in [&"event",&"spawn"] else ("[%d, %d) · %df%s" % [first, last, last - first, delta_hint])
			var ch := float(sub_fs) + 8.0
			var cw := float(callout.length()) * (float(sub_fs) * 0.62) + 16.0
			var cx := clampf((x0 + x1) * 0.5 - cw * 0.5, GUTTER + 4.0, maxf(GUTTER + 4.0, size.x - cw - 6.0))
			var cy := maxf(2.0, y - ch - 2.0)
			var tip_style := StyleBoxFlat.new()
			tip_style.bg_color = Color(0.1, 0.1, 0.1, 0.94)
			tip_style.border_color = Color(1, 1, 1, 0.35)
			tip_style.set_border_width_all(1)
			tip_style.set_corner_radius_all(3)
			draw_style_box(tip_style, Rect2(cx, cy, cw, ch))
			draw_string(font, Vector2(cx + 8.0, cy + ch * 0.5 + sub_fs * 0.34), callout, HORIZONTAL_ALIGNMENT_LEFT, int(cw - 12.0), sub_fs, text_primary)

	var px := boundary_x(cursor)
	draw_line(Vector2(px, HEADER - 10.0), Vector2(px, size.y), playhead_col, 2.0)
	var cap_h := float(sub_fs) + 4.0
	var cap_w := maxf(26.0, float(str(cursor).length()) * float(sub_fs) * 0.72 + 12.0)
	var cap_x := clampf(px - cap_w * 0.5, GUTTER + 2.0, maxf(GUTTER + 2.0, size.x - cap_w - 2.0))
	var cap_y := maxf(1.0, HEADER - cap_h - 1.0)
	var cap_style := StyleBoxFlat.new()
	cap_style.bg_color = playhead_col
	cap_style.set_corner_radius_all(2)
	draw_style_box(cap_style, Rect2(cap_x, cap_y, cap_w, cap_h))
	draw_string(font, Vector2(cap_x, cap_y + cap_h * 0.5 + sub_fs * 0.34), str(cursor), HORIZONTAL_ALIGNMENT_CENTER, int(cap_w), sub_fs, Color("#1a1a1a"))
	draw_rect(Rect2(Vector2(0.5, 0.5), size - Vector2.ONE), Color(1, 1, 1, 0.12), false, 1.0)


func _get_tooltip(at_position: Vector2) -> String:
	if definition == null:
		return ""
	if at_position.y < HEADER:
		if at_position.x < GUTTER:
			return I18n.t("ruler_tip_gutter")
		var f := clampi(at_frame(at_position.x), 0, maxi(0, definition.frame_count - 1))
		var tip := I18n.t("ruler_tip_frame", [f, float(f) / 60.0])
		if not is_zero_approx(definition.motion_distance):
			var m_end := definition.frame_count if definition.motion_end_frame == -1 else definition.motion_end_frame
			tip += I18n.t("ruler_tip_motion", [definition.motion_start_frame, m_end, definition.motion_at_boundary(f + 1)])
		return tip
	var i := floori((at_position.y - HEADER) / ROW)
	if i < 0 or i >= definition.tracks.size():
		return ""
	var track := definition.tracks[i] as Track
	if track == null:
		return ""
	var title := track.resource_name if not track.resource_name.is_empty() else String(track.track_id)
	var kind_label := I18n.t(str(KIND_KEYS.get(track.kind, "kind_event")))
	var lines := PackedStringArray()
	lines.append("%s (%s)" % [title, kind_label])
	lines.append(I18n.t("track_tip_id", [track.track_id]))
	if track.kind in [&"event",&"spawn"]:
		lines.append(I18n.t("track_tip_event_frame", [track.start_frame, float(track.start_frame) / 60.0]))
	else:
		var span := track.end_frame - track.start_frame
		lines.append(I18n.t("track_tip_span", [track.start_frame, track.end_frame, span, float(span) / 60.0]))
	if not track.is_built_in():
		lines.append(I18n.t("track_tip_ext", [track.resource_path]))
	if track.kind == &"attack":
		lines.append(I18n.t("track_tip_regions", [track.regions.size()]))
	elif track.kind == &"window":
		var refs: Array[String] = []
		for rule: Resource in definition.transitions:
			if rule != null and rule.get("window_id") == track.track_id:
				refs.append("%s (%s → %s)" % [rule.get("rule_id"), rule.get("intent"), rule.get("target")])
		lines.append(I18n.t("track_tip_rules", [I18n.t("none") if refs.is_empty() else ", ".join(refs)]))
	lines.append(I18n.t("track_tip_drag"))
	return "\n".join(lines)


func _update_hover(pos: Vector2) -> void:
	if definition == null:
		return
	var next_row := floori((pos.y - HEADER) / ROW)
	if pos.y < HEADER or next_row < 0 or next_row >= definition.tracks.size():
		next_row = -1
	var next_part := ""
	if next_row >= 0:
		var track := definition.tracks[next_row] as Track
		if track != null:
			next_part = _hit_part(track, pos.x)
			if not track.is_built_in() and next_part in ["left", "right", "body"]:
				next_part = "readonly"
	if next_row != _hover_row or next_part != _hover_part:
		_hover_row = next_row
		_hover_part = next_part
		queue_redraw()
	if pos.y < HEADER and pos.x >= GUTTER:
		mouse_default_cursor_shape = CURSOR_POINTING_HAND
	elif next_part in ["left", "right"]:
		mouse_default_cursor_shape = CURSOR_HSIZE
	elif next_part == "body":
		mouse_default_cursor_shape = CURSOR_DRAG
	elif next_part == "gutter":
		mouse_default_cursor_shape = CURSOR_POINTING_HAND
	else:
		mouse_default_cursor_shape = CURSOR_ARROW


func _gui_input(event: InputEvent) -> void:
	if definition == null:
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed:
			if key.keycode == KEY_ESCAPE:
				drag_mode = ""
				queue_redraw()
				accept_event()
				return
			elif key.keycode == KEY_LEFT or key.keycode == KEY_RIGHT:
				var step: int = 5 if key.shift_pressed else 1
				var delta: int = -step if key.keycode == KEY_LEFT else step
				seek.emit(clampi(cursor + delta, 0, maxi(0, definition.frame_count - 1)))
				accept_event()
				return
			elif key.keycode == KEY_HOME:
				seek.emit(0)
				accept_event()
				return
			elif key.keycode == KEY_END:
				seek.emit(maxi(0, definition.frame_count - 1))
				accept_event()
				return
			elif key.keycode == KEY_SPACE:
				toggle_playback.emit()
				accept_event()
				return
			elif key.keycode == KEY_UP and not definition.tracks.is_empty():
				select_track.emit(clampi(selected - 1, 0, definition.tracks.size() - 1))
				accept_event()
				return
			elif key.keycode == KEY_DOWN and not definition.tracks.is_empty():
				select_track.emit(clampi(selected + 1, 0, definition.tracks.size() - 1))
				accept_event()
				return
			elif key.keycode == KEY_DELETE and selected >= 0:
				delete_requested.emit()
				accept_event()
				return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.ctrl_pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var factor: float = zoom_factor * (1.2 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.2)
			factor = 1.0 if factor < 1.08 else clampf(factor, 1.0, 4.0)
			set_zoom(factor)
			zoom_changed.emit(zoom_factor)
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				grab_focus()
				var i := floori((mb.position.y - HEADER) / ROW)
				origin_frame = at_frame(mb.position.x)
				if mb.position.y >= HEADER and i >= 0 and i < definition.tracks.size():
					select_track.emit(i)
					var track := definition.tracks[i] as Track
					if track == null:
						return
					start = track.start_frame
					end = track.end_frame
					drag_start = start
					drag_end = end
					var x: float = mb.position.x
					if x < GUTTER:
						queue_redraw()
						accept_event()
						return
					var part := _hit_part(track, x)
					if part in ["left", "right", "body"]:
						drag_mode = part
					else:
						drag_mode = "seek"
				else:
					drag_mode = "seek"
				if drag_mode == "seek":
					seek.emit(clampi(origin_frame, 0, maxi(0, definition.frame_count - 1)))
			else:
				var changed := drag_mode in ["left", "right", "body"] and (drag_start != start or drag_end != end)
				drag_mode = ""
				if changed:
					interval_changed.emit(selected, drag_start, drag_end)
			queue_redraw()
			accept_event()
	elif event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if not drag_mode.is_empty():
			var frame := at_frame(motion.position.x)
			match drag_mode:
				"left":
					drag_start = clampi(start + frame - origin_frame, 0, end - 1)
				"right":
					drag_end = clampi(end + frame - origin_frame, start + 1, definition.frame_count)
				"body":
					drag_start = clampi(start + frame - origin_frame, 0, definition.frame_count - (end - start))
					drag_end = drag_start + end - start
				"seek":
					seek.emit(clampi(frame, 0, maxi(0, definition.frame_count - 1)))
			queue_redraw()
			accept_event()
		else:
			_update_hover(motion.position)


func _notification(what: int) -> void:
	if what == NOTIFICATION_FOCUS_EXIT and not drag_mode.is_empty():
		drag_mode = ""
		queue_redraw()
	elif what == NOTIFICATION_MOUSE_EXIT:
		_hover_row = -1
		_hover_part = ""
		queue_redraw()
	elif what == NOTIFICATION_RESIZED and zoom_factor > 1.01:
		_update_min_size()

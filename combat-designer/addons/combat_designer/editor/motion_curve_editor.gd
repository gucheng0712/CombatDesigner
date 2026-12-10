@tool
extends Control
## Interactive 2D preview and direct-manipulation editor for cumulative motion curves.

const Def = preload("../behavior_def.gd")
const I18n = preload("timeline_i18n.gd")

signal curve_committed(points: Array[Vector2])
signal readout_changed(text: String)

const HANDLE_RADIUS := 5.0
const HIT_RADIUS := 10.0

var definition: Def
var current_frame := 0
var _points: Array[Vector2] = []
var _hover_index := -1
var _drag_index := -1
var _origin_points: Array[Vector2] = []


func _ready() -> void:
	custom_minimum_size = Vector2(200, 126)
	size_flags_horizontal = SIZE_EXPAND_FILL
	focus_mode = FOCUS_ALL
	mouse_filter = MOUSE_FILTER_STOP
	tooltip_text = I18n.t("curve_tooltip")


func _editor_color(name_key: String, fallback: Color) -> Color:
	if has_theme_color(name_key, "Editor"):
		return get_theme_color(name_key, "Editor")
	return fallback


func _font_size() -> int:
	return maxi(12, get_theme_default_font_size())


func current_readout() -> String:
	if definition == null:
		return ""
	if _drag_index >= 0 and _drag_index < _points.size():
		var p: Vector2 = _points[_drag_index]
		return I18n.t("curve_point_readout", [_drag_index + 1, p.x, p.y])
	if _hover_index >= 0 and _hover_index < _points.size():
		var p: Vector2 = _points[_hover_index]
		return I18n.t("curve_point_readout", [_hover_index + 1, p.x, p.y])
	return I18n.t("curve_readout", [current_frame, definition.motion_at_boundary(current_frame + 1), definition.motion_distance])


func _emit_readout() -> void:
	readout_changed.emit(current_readout())


func set_data(value: Def, frame: int) -> void:
	if definition != value:
		_drag_index = -1
		_hover_index = -1
	definition = value
	current_frame = frame
	if _drag_index < 0:
		_sync_points_from_def()
	_emit_readout()
	queue_redraw()


func set_cursor_frame(frame: int) -> void:
	current_frame = frame
	_emit_readout()
	queue_redraw()


func _sync_points_from_def() -> void:
	_points.clear()
	if definition == null or definition.motion_curve == null:
		return
	var curve := definition.motion_curve
	for i: int in curve.point_count:
		_points.append(curve.get_point_position(i))


func _plot_rect() -> Rect2:
	var fs := float(_font_size())
	var pad_left := maxf(36.0, fs * 2.5)
	var pad_top := 10.0
	var pad_bottom := maxf(22.0, fs + 8.0)
	var pad_right := 14.0
	return Rect2(
		pad_left,
		pad_top,
		maxf(40.0, size.x - pad_left - pad_right),
		maxf(40.0, size.y - pad_top - pad_bottom)
	)


func _to_screen(pt: Vector2, plot: Rect2) -> Vector2:
	return Vector2(
		plot.position.x + clampf(pt.x, 0.0, 1.0) * plot.size.x,
		plot.position.y + (1.0 - clampf(pt.y, 0.0, 1.0)) * plot.size.y
	)


func _from_screen(pos: Vector2, plot: Rect2) -> Vector2:
	return Vector2(
		clampf((pos.x - plot.position.x) / maxf(1.0, plot.size.x), 0.0, 1.0),
		clampf(1.0 - (pos.y - plot.position.y) / maxf(1.0, plot.size.y), 0.0, 1.0)
	)


func _sample_preview(t: float) -> float:
	if _points.is_empty():
		return 0.0
	if _points.size() == 1:
		return _points[0].y
	var ordered := _points.duplicate()
	ordered.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	if t <= ordered[0].x:
		return ordered[0].y
	if t >= ordered[ordered.size() - 1].x:
		return ordered[ordered.size() - 1].y
	for i: int in range(1, ordered.size()):
		var a: Vector2 = ordered[i - 1]
		var b: Vector2 = ordered[i]
		if t <= b.x:
			var span := maxf(0.0001, b.x - a.x)
			return lerpf(a.y, b.y, (t - a.x) / span)
	return ordered[ordered.size() - 1].y


func _is_editable() -> bool:
	if definition == null:
		return false
	if definition.motion_curve != null and not definition.motion_curve.is_built_in():
		return false
	return true


func _draw() -> void:
	var font := get_theme_default_font()
	var fs := _font_size()
	var axis_fs := maxi(12, fs - 1)
	var bg_col := _editor_color("dark_color_2", Color("#1d1d1d"))
	var plot_col := _editor_color("dark_color_1", Color("#222222"))
	var border_col := Color(1, 1, 1, 0.12)
	var grid_minor := Color(1, 1, 1, 0.05)
	var grid_major := Color(1, 1, 1, 0.12)
	var accent_col := _editor_color("accent_color", Color("#6ea8dc"))
	var text_main := _editor_color("font_color", Color("#e0e0e0"))
	var text_muted := Color(text_main.r, text_main.g, text_main.b, 0.62)
	var cursor_col := Color("#d8c593")

	draw_rect(Rect2(Vector2.ZERO, size), bg_col)
	var plot := _plot_rect()
	draw_rect(plot, plot_col)

	for step: int in 5:
		var frac := float(step) * 0.25
		var is_major := (step % 2 == 0)
		var col := grid_major if is_major else grid_minor
		var gx := plot.position.x + frac * plot.size.x
		var gy := plot.position.y + (1.0 - frac) * plot.size.y
		draw_line(Vector2(gx, plot.position.y), Vector2(gx, plot.end.y), col, 1.0)
		draw_line(Vector2(plot.position.x, gy), Vector2(plot.end.x, gy), col, 1.0)
		if is_major:
			draw_string(font, Vector2(4, gy + axis_fs * 0.35), "%.1f" % frac, HORIZONTAL_ALIGNMENT_LEFT, int(plot.position.x - 6.0), axis_fs, text_muted)
			draw_string(font, Vector2(gx - axis_fs * 0.8, size.y - 4.0), "%.1f" % frac, HORIZONTAL_ALIGNMENT_LEFT, int(axis_fs * 2.5), axis_fs, text_muted)

	draw_dashed_line(
		_to_screen(Vector2.ZERO, plot),
		_to_screen(Vector2.ONE, plot),
		Color(1, 1, 1, 0.10),
		1.0,
		4.0
	)

	if definition == null or _points.is_empty():
		draw_string(font, Vector2(plot.position.x + 8, plot.get_center().y + axis_fs * 0.35), I18n.t("curve_empty"), HORIZONTAL_ALIGNMENT_LEFT, int(plot.size.x - 16), axis_fs, text_muted)
		draw_rect(Rect2(Vector2(0.5, 0.5), size - Vector2.ONE), border_col, false, 1.0)
		return

	var samples := 48
	var line_pts := PackedVector2Array()
	var poly_pts := PackedVector2Array()
	poly_pts.append(Vector2(plot.position.x, plot.end.y))
	for i: int in samples + 1:
		var t := float(i) / float(samples)
		var y_val := _sample_preview(t) if _drag_index >= 0 else (definition.motion_curve.sample(t) if definition.motion_curve != null else _sample_preview(t))
		var sp := _to_screen(Vector2(t, y_val), plot)
		line_pts.append(sp)
		poly_pts.append(sp)
	poly_pts.append(Vector2(plot.end.x, plot.end.y))

	if poly_pts.size() >= 3:
		draw_colored_polygon(poly_pts, Color(accent_col.r, accent_col.g, accent_col.b, 0.12))

	var motion_end := definition.frame_count if definition.motion_end_frame == -1 else definition.motion_end_frame
	var motion_span := maxi(1, motion_end - definition.motion_start_frame)
	if motion_span <= 90 and _drag_index < 0 and definition.motion_curve != null:
		var max_delta := 0.0001
		var deltas: Array[float] = []
		for f: int in motion_span:
			var t0 := float(f) / float(motion_span)
			var t1 := float(f + 1) / float(motion_span)
			var d := absf(definition.motion_curve.sample(t1) - definition.motion_curve.sample(t0))
			deltas.append(d)
			max_delta = maxf(max_delta, d)
		var bar_w := maxf(1.5, plot.size.x / float(motion_span) - 1.0)
		var vel_col := Color(accent_col.r, accent_col.g, accent_col.b, 0.22)
		for f: int in motion_span:
			var h := clampf(deltas[f] / max_delta, 0.0, 1.0) * minf(18.0, plot.size.y * 0.24)
			var bx := plot.position.x + (float(f) / float(motion_span)) * plot.size.x
			draw_rect(Rect2(bx, plot.end.y - h, bar_w, h), vel_col)

	draw_polyline(line_pts, accent_col, 2.0, true)

	var play_t := clampf(float(current_frame + 1 - definition.motion_start_frame) / float(motion_span), 0.0, 1.0)
	var in_range := current_frame >= definition.motion_start_frame and current_frame < motion_end
	var play_y := _sample_preview(play_t) if _drag_index >= 0 else (definition.motion_curve.sample(play_t) if definition.motion_curve != null else _sample_preview(play_t))
	var play_pos := _to_screen(Vector2(play_t, play_y), plot)
	draw_line(Vector2(play_pos.x, plot.position.y), Vector2(play_pos.x, plot.end.y), cursor_col if in_range else Color(cursor_col.r, cursor_col.g, cursor_col.b, 0.35), 1.2)
	draw_circle(play_pos, 3.5, cursor_col if in_range else Color(cursor_col.r, cursor_col.g, cursor_col.b, 0.5))

	for i: int in _points.size():
		var sp := _to_screen(_points[i], plot)
		var active := (i == _drag_index or i == _hover_index)
		var r := HANDLE_RADIUS + (1.5 if active else 0.0)
		draw_circle(sp, r + 1.2, bg_col)
		draw_circle(sp, r, cursor_col if active else accent_col)
		draw_circle(sp, maxf(2.0, r - 2.2), Color("#f0f0f0"))

	draw_rect(Rect2(Vector2(0.5, 0.5), size - Vector2.ONE), border_col, false, 1.0)


func _hit_point(pos: Vector2) -> int:
	var plot := _plot_rect()
	var best := -1
	var best_dist := HIT_RADIUS
	for i: int in _points.size():
		var d := pos.distance_to(_to_screen(_points[i], plot))
		if d <= best_dist:
			best_dist = d
			best = i
	return best


func _gui_input(event: InputEvent) -> void:
	if not _is_editable():
		return
	var plot := _plot_rect()
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and key.keycode == KEY_ESCAPE and _drag_index >= 0:
			_points = _origin_points.duplicate()
			_drag_index = -1
			_emit_readout()
			queue_redraw()
			accept_event()
			return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				grab_focus()
				var idx := _hit_point(mb.position)
				if idx >= 0:
					_drag_index = idx
					_origin_points = _points.duplicate()
					_emit_readout()
					queue_redraw()
					accept_event()
				elif mb.double_click and plot.has_point(mb.position):
					var new_pt := _from_screen(mb.position, plot)
					new_pt = Vector2(snappedf(new_pt.x, 0.01), snappedf(new_pt.y, 0.01))
					var next := _points.duplicate()
					if next.is_empty():
						next.append(Vector2.ZERO)
						next.append(Vector2.ONE)
					next.append(new_pt)
					next.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
					_points = next
					curve_committed.emit(_points.duplicate())
					_emit_readout()
					queue_redraw()
					accept_event()
			elif _drag_index >= 0:
				var changed := _points != _origin_points
				_drag_index = -1
				if changed:
					var committed := _points.duplicate()
					committed.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
					curve_committed.emit(committed)
				_emit_readout()
				queue_redraw()
				accept_event()
	elif event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if _drag_index >= 0 and _drag_index < _points.size():
			var pt := _from_screen(motion.position, plot)
			_points[_drag_index] = Vector2(snappedf(pt.x, 0.01), snappedf(pt.y, 0.01))
			_emit_readout()
			queue_redraw()
			accept_event()
		else:
			var prev := _hover_index
			_hover_index = _hit_point(motion.position)
			mouse_default_cursor_shape = CURSOR_POINTING_HAND if _hover_index >= 0 else CURSOR_ARROW
			if prev != _hover_index:
				_emit_readout()
				queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_FOCUS_EXIT and _drag_index >= 0:
		_points = _origin_points.duplicate()
		_drag_index = -1
		_emit_readout()
		queue_redraw()
	elif what == NOTIFICATION_MOUSE_EXIT and _hover_index >= 0:
		_hover_index = -1
		_emit_readout()
		queue_redraw()

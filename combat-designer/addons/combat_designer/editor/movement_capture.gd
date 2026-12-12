@tool
extends RefCounted
## Read the latest recorded execution of a player move from the F8 recorder.

static func read(path: String, behavior: StringName) -> PackedVector3Array:
	var points := PackedVector3Array()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return points
	var origin := Vector3.ZERO
	var yaw := 0.0
	var execution := -1
	while file.get_position() < file.get_length():
		var line: Variant = JSON.parse_string(file.get_line())
		if not line is Dictionary:
			continue
		var report: Dictionary = line.get("report", {})
		var motion: Dictionary = report.get("diagnostics", {}).get("paths", {}).get("player", {})
		if motion.get("points", []).is_empty() or not motion.has("actual"):
			continue
		for event: Dictionary in report.get("events", []):
			if event.get("kind") != "frame" or event.get("actor") != "player" or event.get("id") != String(behavior):
				continue
			var start: Array = motion.points[0]
			var actual: Array = motion.actual
			if start.size() != 3 or actual.size() != 3:
				continue
			if event.frame == 0:
				points = PackedVector3Array([Vector3.ZERO])
				origin = Vector3(start[0], start[1], start[2])
				yaw = float(motion.yaw1)
				execution = int(event.execution)
			if not points.is_empty() and int(event.execution) == execution:
				points.append((Vector3(actual[0], actual[1], actual[2]) - origin).rotated(Vector3.UP, -yaw))
	return points

@tool
extends RefCounted
## Timeline transactions for animation-derived data. Imported/shared resources stay read-only.

const Motion = preload("../motion_asset.gd")
const Def = preload("../behavior_def.gd")
const Hurt = preload("../spatial/hurt_region.gd")
const Rig = preload("../spatial/pose_rig.gd")


static func _choice(host: Variant, title: String, key: String, obj: Resource, path: Array, labels: Array) -> void:
	var menu := OptionButton.new()
	menu.name = "Field_" + key
	for label: String in labels:
		menu.add_item(label)
	menu.select(int(obj.get(key)))
	menu.item_selected.connect(func(i: int) -> void: host._set_value(path, key, i))
	host._row(title, menu)


static func _button(host: Variant, title: String, name_key: String, action: Callable) -> void:
	var button := Button.new()
	button.name = name_key
	button.text = title
	button.pressed.connect(action)
	host._target.add_child(button)


static func motion(host: Variant, def: Def) -> void:
	host._bool("指定水平进入速度", "override_horizontal_speed", def, [])
	if def.override_horizontal_speed:
		var row := HBoxContainer.new()
		for axis: int in 2:
			var field: SpinBox = host._spin(def.entry_horizontal_velocity[axis], false, 0.1, "m/s")
			field.prefix = ["右 ", "前 "][axis]
			field.value_changed.connect(func(v: float) -> void:
				var next := def.entry_horizontal_velocity
				next[axis] = v
				host._set_value([], "entry_horizontal_velocity", next))
			row.add_child(field)
		host._row("水平速度", row)
	host._bool("指定竖直进入速度", "override_vertical_speed", def, [])
	if def.override_vertical_speed:
		host._number("竖直速度", "entry_vertical_speed", def, [], false, 0.1, "m/s")
	host._number("重力倍率", "gravity_scale", def, [], false, 0.05)
	host._number("滞空帧数（0 关闭）", "air_hold_frames", def, [], true)
	if def.air_hold_frames > 0:
		host._number("滞空起始帧", "air_hold_start", def, [], true)
	host._number("击飞顶点停留步数", "target_float_frames", def, [], true)
	host._number("地面贴近补距（0 关闭）", "ground_warp_extra", def, [], false, 0.05, "m")
	host._number("地面贴近停距", "ground_warp_stop", def, [], false, 0.05, "m")
	host._number("空中贴近目标帧数", "assist_frames", def, [], true)
	if def.assist_frames > 0:
		host._number("贴近范围", "assist_range", def, [], false, 0.1, "m")
		host._number("最大贴近速度", "assist_speed", def, [], false, 0.1, "m/s")
		host._number("浮空目标吸附速度", "air_pull_speed", def, [], false, 0.1, "m/s")
		host._number("追击补升速度", "chase_lift", def, [], false, 0.1, "m/s")
	_choice(host, "位移来源", "motion_source", def, [], ["时间轴曲线", "直接根运动", "提取曲线"])
	var clip := EditorResourcePicker.new()
	clip.base_type = "Animation"
	clip.edited_resource = def.root_animation
	clip.resource_changed.connect(func(value: Resource) -> void: host._set_value([], "root_animation", value))
	host._row("根运动动画", clip)
	if def.root_animation != null:
		_root_controls(host, def)
	var asset := def.extracted_motion
	if def.motion_source == 2 and asset != null and asset.right != null and asset.forward != null:
		for axis: String in ["right", "forward"]:
			var curve: Curve = asset.get(axis)
			_curve_key(host, curve, axis)


static func _root_controls(host: Variant, def: Def) -> void:
	var tracks := OptionButton.new()
	tracks.add_item("选择位置轨道")
	for i in def.root_animation.get_track_count():
		if def.root_animation.track_get_type(i) == Animation.TYPE_POSITION_3D:
			var p := def.root_animation.track_get_path(i)
			tracks.add_item(str(p))
			tracks.set_item_metadata(tracks.item_count - 1, p)
			if p == def.root_track:
				tracks.select(tracks.item_count - 1)
	tracks.item_selected.connect(func(i: int) -> void:
		host._set_value([], "root_track", tracks.get_item_metadata(i) if i else NodePath()))
	host._row("根轨道", tracks)
	_button(host, "从动画提取位移曲线…", "ExtractMotion", func() -> void:
		var issues := Motion.errors(def)
		if not issues.is_empty():
			host.workspace._set_status("\n".join(issues))
			return
		var result := Motion.extract(def)
		_confirm(host, [], "extracted_motion", "motion_source", def.extracted_motion, result,
				"位移曲线", result.frames + 1))


static func _curve_key(host: Variant, curve: Curve, axis: String) -> void:
	if curve.point_count == 0:
		return
	var row := HBoxContainer.new()
	row.name = "MotionKey_" + axis
	var index := SpinBox.new()
	index.max_value = curve.point_count - 1
	index.value = clampi(int(host.workspace.tick), 0, curve.point_count - 1)
	row.add_child(index)
	var editor: SpinBox = host._spin(curve.get_point_position(int(index.value)).y, false, 0.05, "m")
	row.add_child(editor)
	index.value_changed.connect(func(i: float) -> void: editor.set_value_no_signal(curve.get_point_position(int(i)).y))
	editor.value_changed.connect(func(value: float) -> void:
		var draft: Def = host.workspace.doc.snapshot()
		draft.extracted_motion = draft.extracted_motion.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
		var edited: Curve = draft.extracted_motion.get(axis)
		edited.min_value = minf(edited.min_value, value)
		edited.max_value = maxf(edited.max_value, value)
		edited.set_point_value(int(index.value), value)
		host.workspace.commit("编辑提取位移键", draft))
	host._row("右移键" if axis == "right" else "前移键", row)


static func region(host: Variant, area: Resource, path: Array, def: Def) -> void:
	_choice(host, "判定参照系", "reference_mode", area, path, ["角色局部", "骨骼挂点", "提取轨迹"])
	if area.get("reference_mode") == 0:
		return
	if area is Hurt:
		var reference := EditorResourcePicker.new()
		reference.name = "HurtReference"
		reference.base_type = "CDBehaviorDef"
		if not host.workspace.last_def_path.is_empty() and ResourceLoader.exists(host.workspace.last_def_path):
			reference.edited_resource = ResourceLoader.load(host.workspace.last_def_path)
		reference.resource_changed.connect(func(value: Resource) -> void:
			host.workspace.last_def = value
			host.workspace.last_def_path = value.resource_path if value != null else ""
			host.workspace.tick = 0
			host.workspace.refresh())
		host._row("受击参考行为", reference)
	host._line("逻辑挂点", "socket_id", area, path)
	var picker := EditorResourcePicker.new()
	picker.base_type = "CDPoseRig"
	picker.edited_resource = host.workspace.preview.pose_rig
	picker.resource_changed.connect(func(value: Resource) -> void:
		if value != null and not value is Rig:
			host.workspace._set_status("请选择角色骨骼映射资源")
			return
		host.workspace.preview.set_rig(value)
		host.workspace.refresh())
	host._row("预览骨骼映射", picker)
	var trajectory: Resource = area.trajectory_for(def) if area is Hurt else area.get("trajectory")
	if host.workspace.preview.pose_rig != null and def != null:
		_button(host, "从挂点提取判定轨迹…", "ExtractTrajectory", func() -> void:
			var result: Dictionary = host.workspace.preview.pose_rig.extract_trajectory(def, area.get("socket_id"))
			if not result.errors.is_empty():
				host.workspace._set_status("\n".join(result.errors))
				return
			_confirm(host, path, "trajectory", "reference_mode", trajectory, result.trajectory,
					"判定轨迹", def.frame_count, def.behavior_id if area is Hurt else &""))
	if area.get("reference_mode") == 2 and trajectory != null:
		_trajectory_key(host, path, trajectory, def)


static func _object(draft: Resource, path: Array) -> Resource:
	var node := draft
	for i in range(0, path.size(), 2):
		node = node.get(path[i])[path[i + 1]]
	return node


static func _trajectory_key(host: Variant, path: Array, trajectory: Resource, def: Def) -> void:
	var positions: PackedVector3Array = trajectory.get("positions")
	if positions.is_empty():
		return
	var index := SpinBox.new()
	index.max_value = positions.size() - 1
	index.value = clampi(int(host.workspace.tick), 0, positions.size() - 1)
	host._row("轨迹键", index)
	for key: String in ["positions", "rotations_degrees"]:
		var values: PackedVector3Array = trajectory.get(key)
		if values.size() != positions.size():
			continue
		var row := HBoxContainer.new()
		row.name = "TrajectoryKey_" + key
		for axis: int in 3:
			var field: SpinBox = host._spin(values[int(index.value)][axis], false, 0.05)
			field.prefix = ["X ", "Y ", "Z "][axis]
			index.value_changed.connect(func(i: float) -> void: field.set_value_no_signal(values[int(i)][axis]))
			field.value_changed.connect(func(value: float) -> void:
				var draft: Resource = host.workspace.doc.snapshot()
				var area := _object(draft, path)
				var latest: Resource = area.trajectory_for(def) if area is Hurt else area.get("trajectory")
				var edited := latest.duplicate(true)
				var points: PackedVector3Array = edited.get(key)
				var point := points[int(index.value)]
				point[axis] = value
				points[int(index.value)] = point
				edited.set(key, points)
				if area is Hurt and not area.trajectories_by_behavior.is_empty():
					area.trajectories_by_behavior[def.behavior_id] = edited
				else:
					area.set("trajectory", edited)
				host.workspace.commit("编辑局部判定轨迹", draft))
			row.add_child(field)
		host._row("位置（米）" if key == "positions" else "旋转（度）", row)


static func _confirm(host: Variant, path: Array, key: String, mode: String, previous: Resource,
		extracted: Resource, title: String, count: int, behavior: StringName = &"") -> void:
	var current: RefCounted = host.workspace.doc
	var version: int = current.get_meta("timeline_version")
	var dialog := ConfirmationDialog.new()
	dialog.name = "ConfirmExtraction"
	dialog.title = "提取" + title
	var details := "%d 个采样键" % count
	if previous != null:
		var difference := 0.0
		if key == "extracted_motion":
			for i in count:
				if previous.right != null and previous.forward != null:
					difference = maxf(difference, previous.position(i, count - 1).distance_to(extracted.position(i, count - 1)))
		else:
			for i in mini(previous.positions.size(), extracted.positions.size()):
				difference = maxf(difference, previous.positions[i].distance_to(extracted.positions[i]))
			var angle := 0.0
			for i in mini(previous.rotations_degrees.size(), extracted.rotations_degrees.size()):
				var a := Quaternion.from_euler(previous.rotations_degrees[i] * (PI / 180.0))
				var b := Quaternion.from_euler(extracted.rotations_degrees[i] * (PI / 180.0))
				angle = maxf(angle, rad_to_deg(a.angle_to(b)))
			details += "\n原有 %d 键，最大旋转差 %.3f°" % [previous.positions.size(), angle]
		details += "\n与现有数据的最大采样位置差 %.4f 米。确认将替换当前草稿的%s。" % [difference, title]
	dialog.dialog_text = details
	host.add_child(dialog)
	dialog.confirmed.connect(func() -> void:
		if host.workspace.doc == current and version == int(current.get_meta("timeline_version")):
			var draft: Resource = current.call("snapshot")
			var target := _object(draft, path)
			if target is Hurt:
				target.trajectories_by_behavior[behavior] = extracted
			else:
				target.set(key, extracted)
			target.set(mode, 2)
			host.workspace.commit("提取" + title, draft)
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()

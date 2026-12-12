extends SceneTree
const Motion = preload("res://addons/combat_designer/motion_asset.gd")
const Definition = preload("res://addons/combat_designer/behavior_def.gd")
## Rebuild the documented CC0 pose + authored root-motion fixture.
func _initialize() -> void:
	var knight := load("res://samples/phase2/motion/knight.glb").instantiate() as Node3D
	var source := (knight.get_node("AnimationPlayer") as AnimationPlayer).get_animation("Walking_A")
	var clip := Animation.new()
	clip.resource_name = "Stride"
	clip.length = 1.0
	var root_track := clip.add_track(Animation.TYPE_POSITION_3D)
	clip.track_set_path(root_track, ^"Root:Origin")
	clip.track_set_interpolation_loop_wrap(root_track, false)
	var times := [0.0, 0.25, 0.65, 1.0]
	var positions := [Vector3(0.2,0,0.5), Vector3(0.3,0.06,0.35), Vector3(0.6,0.1,-0.5), Vector3(0.45,0,-0.9)]
	for i in times.size():
		clip.position_track_insert_key(root_track,times[i],positions[i])
	for track in source.get_track_count():
		var kind := source.track_get_type(track)
		if kind not in [Animation.TYPE_ROTATION_3D, Animation.TYPE_POSITION_3D]:
			continue
		var dst := clip.add_track(kind)
		clip.track_set_path(dst,source.track_get_path(track))
		clip.track_set_interpolation_loop_wrap(dst,false)
		for tick in 17:
			var fraction := float(tick)/16
			var time := fraction * source.length
			if kind == Animation.TYPE_ROTATION_3D:
				clip.rotation_track_insert_key(dst,fraction,source.rotation_track_interpolate(track,time))
			else:
				clip.position_track_insert_key(dst,fraction,source.position_track_interpolate(track,time))
	knight.free()
	if ResourceSaver.save(clip,"res://samples/phase5/motion/stride.tres") != OK:
		quit(1)
		return
	var root_def := ResourceLoader.load("res://samples/phase5/motion/stride_root.tres","",ResourceLoader.CACHE_MODE_IGNORE_DEEP) as Definition
	var baked := root_def.duplicate() as Definition
	baked.motion_source = 2
	baked.behavior_id = &"stride_extracted"
	baked.end_behavior = baked.behavior_id
	baked.extracted_motion = Motion.extract(root_def)
	quit(int(ResourceSaver.save(baked,"res://samples/phase5/motion/stride_extracted.tres") != OK))

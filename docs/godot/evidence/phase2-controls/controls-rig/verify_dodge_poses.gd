extends SceneTree

const Fighter = preload("res://samples/phase2/fighter_view.gd")
const POINTS = ["hips","left_ankle","right_ankle","sword_hand","shield_hand"]

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var samples:Dictionary = {}
	var failed:Array[String] = []
	var root_body:=Node3D.new()
	root.add_child(root_body)
	root_body.rotation.y=1.27
	var view:=Fighter.new()
	root_body.add_child(view)
	view.build(true)
	var tests:Dictionary={"forward":Vector3.FORWARD,"backward":Vector3.BACK,
			"left":Vector3.LEFT,"right":Vector3.RIGHT,"neutral":Vector3.ZERO,
			"diagonal":Vector3(1,0,1).normalized()}
	var clips={"forward":"Dodge_Forward","backward":"Dodge_Backward","left":"Dodge_Left","right":"Dodge_Right",
			"neutral":"Dodge_Forward","diagonal":"Dodge_Backward"}
	var known:Dictionary={}
	for lane:String in tests:
		view.reset_pose(view.global_position)
		var direction := root_body.global_basis * Vector3(tests[lane])
		var motion := 0.0
		var freeze_drift := 0.0
		var first_hips:=Vector3.ZERO
		var prev:Dictionary={}
		var half:Dictionary={}
		for frame:int in 16:
			# After activation, use a different direction as if the stick had been released or changed.
			view.pose("dodge",frame,false,view.global_position,direction if frame==0 else -direction)
			if String(view.animation_state().clip) != clips[lane]: failed.append(lane + ": wrong or unstable clip")
			var posed:=view.motion_landmarks()
			if frame==0: first_hips = posed.hips
			if frame>0:
				for point:String in POINTS:
					motion=maxf(motion,Vector3(prev[point]).distance_to(posed[point]))
			if frame==7:
				half=posed.duplicate()
				var time:float=view.animation_state().time
				for hold:int in 3:
					view.pose("dodge",frame,true,view.global_position,Vector3.ZERO)
					for point:String in POINTS:
						freeze_drift=maxf(freeze_drift,Vector3(half[point]).distance_to(view.motion_landmarks()[point]))
					if view.animation_state().time != time: failed.append(lane + ": frozen time advanced")
			prev=posed.duplicate()
		if not is_equal_approx(view.animation_state().time,0.4): failed.append(lane+": incomplete clip")
		if freeze_drift>0.00001 or motion<0.01: failed.append(lane+": unconvincing motion or frozen drift")
		known[lane]=half
		var hips_delta:Vector3 = root_body.global_basis.inverse() * (Vector3(prev.hips)-first_hips)
		var local_travel := Vector3(tests[lane]).normalized()
		if local_travel != Vector3.ZERO and hips_delta.dot(local_travel) <= 0.025:
			failed.append(lane + ": hip motion opposite to selected direction")
		samples[lane]={"local_hip_delta":[hips_delta.x,hips_delta.y,hips_delta.z],"clip":clips[lane],"frames":16,"time_end":view.animation_state().time,"freeze_drift_m":freeze_drift,"max_joint_motion_per_frame_m":motion}
	var pair_diffs:Dictionary={}
	for pair:Array in [["forward","backward"],["left","right"]]:
		var gap:=0.0
		for point:String in POINTS: gap=maxf(gap,Vector3(known[pair[0]][point]).distance_to(known[pair[1]][point]))
		pair_diffs["%s/%s"%pair]=gap
		if gap<0.025: failed.append("frame 7 poses not distinguishable")
	var results={"engine":Engine.get_version_info().string,"test":"Headless editor, live runtime mesh; 1.27-radian actor yaw; changing direction after frame 0",
			"passed":failed.is_empty(),"lanes":samples,"frame7_max_joint_distance_m":pair_diffs,"errors":failed}
	for arg:String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			var file:=FileAccess.open(arg.trim_prefix("--out="),FileAccess.WRITE)
			file.store_string(JSON.stringify(results,"\t"))
	print(JSON.stringify(results))
	root_body.free()
	quit(0 if failed.is_empty() else 1)



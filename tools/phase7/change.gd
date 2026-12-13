extends SceneTree
const Lab = preload("res://samples/phase7/multi_lab.gd")
func _initialize() -> void: call_deferred("_run")
func _run() -> void:
	var lab := Lab.new()
	lab.fallback_demo=true
	lab.preset=1
	root.add_child(lab)
	lab.set_physics_process(false)
	var args:=OS.get_cmdline_user_args()
	var cases: Dictionary={}
	for id: StringName in [&"",&"a",&"b"]:
		lab.reset_trial()
		lab.locked=id
		await physics_frame
		for n in range(1,53):
			var inputs: Array=[]
			if n in [4,34]:
				inputs.append({"actor":&"player","intent":&"attack" if n==4 else &"special","aim_target":&"a","locked_at_press":id,"ttl":12})
			lab.advance(inputs,Vector3.ZERO,Vector3.RIGHT)
			lab.ui.refresh(lab,lab.last_report.actors)
			await physics_frame
		cases[String(id)]={"selected":lab.chosen,"stamina":lab.world.values.stamina(&"player"),"reason":lab.reason,"trace":lab.world.trace_report()}
	var file:=FileAccess.open(args[0],FileAccess.WRITE)
	file.store_string(JSON.stringify({"cases":cases,"revision":lab.config.graph.revision()}))
	file.close()
	quit()

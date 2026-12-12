extends SceneTree

const Trial = preload("res://samples/phase3/authoring_lab.gd")
const Air = preload("res://samples/phase5/air/air_lab.gd")
const ROLE := "res://samples/phase5/mixed/fighter.tres"
const GRAPH := "res://samples/phase5/mixed/air_graph.tres"
const ACTION := "res://samples/phase5/mixed/launcher.tres"
var output := OS.get_environment("CD_BINDING_DIR")
var checks := {}
var observations := {}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var release := Air.new()
	release.fighter_config = load(ROLE)
	var opponent := release._config_for(&"rival")
	release.free()
	for source: String in ["character", "graph", "definition"]:
		var lab := Trial.new()
		lab.selected_path = ACTION
		if source != "definition":
			lab.graph_path = GRAPH
		if source == "character":
			lab.character_path = ROLE
		var errors: String = lab._load_selection()
		var rival := lab._config_for(&"rival")
		checks[source + "_mixed"] = errors.is_empty() and lab.fighter_config != null and lab.fighter_config.pose_rig != null
		checks[source + "_opponent"] = rival != null and rival.graph == opponent.graph
		observations[source] = {"error":errors, "rival":str(rival.graph.graph_id) if rival else ""}
		lab.free()
	var trial := _launch({"resource_path":ACTION, "graph_path":GRAPH, "character_path":ROLE})
	trial._commands([&"preset"])
	var inputs: Array = []
	trial._opponent(inputs, 1)
	var step := trial.world.step(inputs)
	checks["guard_command"] = step.actors[&"rival"].behavior == &"guard"
	for i in range(2, 31):
		inputs = [{"actor": &"player", "intent": &"attack", "pressed": true}] if i == 3 else []
		trial._opponent(inputs, i)
		step = trial.world.step(inputs)
		for event: Dictionary in step.events:
			if event.kind == "block":
				observations["blocked"] = event
	checks["guarded_launcher"] = observations.has("blocked") and step.actors[&"rival"].health == 100
	trial.free()
	var request: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(output.path_join("request.json")))
	for source: String in ["local", "socket", "trajectory"]:
		var region := ResourceLoader.load(request.resource_path).duplicate(true) as CDHurtRegion
		region.reference_mode = ["local", "socket", "trajectory"].find(source)
		var path := "res://hurt_"+source+".tres"
		ResourceSaver.save(region,path)
		var startup := request.duplicate()
		startup.resource_path = path
		var scene := _launch(startup)
		scene.space.trace_enabled = true
		var faults: Array = []
		var count := 0
		for tick in 48:
			var result := scene.world.step()
			faults.append_array(scene.space.faults)
			for shape: Dictionary in scene.space.debug_shapes:
				if shape.kind == "hurt" and shape.actor == &"rival":
					count += 1
			if tick == 0 and source != "local":
				checks[source + "_target_animation"] = result.actors[&"rival"].behavior == &"launcher"
		checks[source + "_coverage"] = count == 48 and faults.is_empty()
		observations[source] = {"hurt_steps":count,"faults":faults}
		scene.free()
	var broken := Trial.new()
	broken.selected_path = "res://hurt_socket.tres"
	checks["missing_context_rejected"] = not broken._load_selection().is_empty()
	broken.free()
	var file := FileAccess.open(output.path_join("trial.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"passed":not checks.values().has(false),"checks":checks,
			"observations":observations, "engine":Engine.get_version_info().string}, "  "))
	file.close()
	quit()

func _launch(request: Dictionary) -> Trial:
	request["project_path"] = ProjectSettings.globalize_path("res://")
	var file := FileAccess.open(Trial.REQUEST, FileAccess.WRITE)
	file.store_string(JSON.stringify(request))
	file.close()
	var scene := Trial.new()
	root.add_child(scene)
	scene.set_physics_process(false)
	return scene

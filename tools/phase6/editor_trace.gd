extends SceneTree
## Exercise actual runtime logic on the editor-produced graph, then reopen the trace.
const World = preload("res://addons/combat_designer/world.gd")
const Config = preload("res://samples/phase5/free_air/fighter.tres")
const Chase = preload("res://samples/phase5/air/air_chase_target.gd")
const Step = preload("res://samples/phase5/free_air/air_step.gd")


func _initialize() -> void:
	var world := World.new()
	world.register_extension(&"air_chase_target", Chase.new())
	world.register_extension(&"air_step", Step.new())
	world.trace_capacity = 4096
	if not world.add_graph_actor(&"player", Config, 100, 100) or not world.add_graph_actor(&"rival", Config, 100, 100):
		quit(1)
		return
	for i: int in range(1, 64):
		var inputs := []
		if i in [1, 55, 57]:
			inputs.append({"actor":&"player", "intent":&"attack", "pressed":true})
		world.step(inputs)
	var report := world.trace_report()
	report.graph_path = Config.graph.resource_path
	report.revision = Config.graph.revision()
	var out := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	out.store_string(JSON.stringify(report, "  "))
	out.close()
	quit(0 if not world.variable_value(&"player", &"permit") and world.variable_value(&"rival", &"permit") else 1)


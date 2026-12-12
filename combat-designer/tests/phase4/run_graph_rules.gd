extends SceneTree

const F = preload("res://tests/phase1/fixtures.gd")
const World = preload("res://addons/combat_designer/world.gd")
const Graph = preload("res://addons/combat_designer/behavior_graph.gd")
const BehaviorNode = preload("res://addons/combat_designer/behavior_node.gd")
const Config = preload("res://addons/combat_designer/character_config.gd")
const Rule = preload("res://addons/combat_designer/behavior_transition.gd")

var results: Array[Dictionary] = []
var traces: Dictionary = {}
var failures := 0

func _initialize() -> void:
	for test: Callable in [_legacy, _default_return, _overrides, _chords, _segments, _identity, _actor_frame_sources]:
		if test.call() != true:
			check("case completed " + test.get_method(), false, true)
	var path := ProjectSettings.globalize_path("user://phase4-core")
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--evidence-dir="):
			path = arg.trim_prefix("--evidence-dir=")
	DirAccess.make_dir_recursive_absolute(path)
	var report := {"passed":failures == 0, "assertions":results, "engine":Engine.get_version_info(),
			"replay":"<GD-SNG-console> --headless --path combat-designer --script res://tests/phase4/run_graph_rules.gd -- --evidence-dir=<absolute output directory>",
			"runtime_sha256":FileAccess.get_sha256("res://addons/combat_designer/world.gd"),
			"test_sha256":FileAccess.get_sha256("res://tests/phase4/run_graph_rules.gd")}
	for pair: Array in [["results.json",report],["traces.json",traces],["forced-loss.json",traces.get("forced_loss",{})]]:
		var file := FileAccess.open(path.path_join(pair[0]),FileAccess.WRITE)
		if file == null:
			quit(2)
			return
		file.store_string(JSON.stringify(pair[1],"\t") + "\n")
		file.close()
	print("Graph rules: %d assertions; %d failures" % [results.size(),failures])
	quit(0 if failures == 0 else 1)

func check(label: String, actual: Variant, expected: Variant) -> void:
	var passed := JSON.stringify(actual) == JSON.stringify(expected)
	if not passed:
		failures += 1
		printerr(label, " expected=",expected," actual=",actual)
	results.append({"check":label,"passed":passed,"actual":actual,"expected":expected})

func config(graph: Graph, start: StringName = &"idle") -> Config:
	var cfg := Config.new()
	cfg.graph = graph
	cfg.initial_node = start
	cfg.hurt_node = &"hurt"
	cfg.death_node = &"dead"
	return cfg

func old_graph() -> Graph:
	var defs: Array = []
	for id: String in F.SAMPLE_IDS:
		defs.append(F.sample(id))
	defs.append(F.emitter())
	return Graph.from_definitions(defs)

func edge(id: StringName, intent: StringName, target: StringName, window: StringName = &"", cost: int = 0, priority: int = 0) -> Rule:
	var rule := Rule.new()
	rule.rule_id = id
	rule.intent = intent
	rule.target = target
	rule.window_id = window
	rule.cost = cost
	rule.priority = priority
	return rule

func add(world: World, graph: Graph, id: StringName, start: StringName, stamina: int = 100) -> void:
	check("graph actor %s/%s valid" % [id,start],world.add_graph_actor(id,config(graph,start),stamina),true)

func find_record(world: World, actor: String, rule: String, reason: String) -> Dictionary:
	for row: Dictionary in world.trace_report().records:
		if row.actor == actor and row.rule == rule and row.reason == reason:
			return row
	return {}

func _legacy() -> bool:
	var graph := old_graph()
	var old := F.new_world([F.emitter()])
	old.add_actor(&"hero",&"idle")
	var world := World.new()
	add(world,graph,&"hero",&"idle",10)
	var equal := true
	for idx: int in range(60):
		var inputs: Array = [F.input("hero","attack")] if idx in [0,16] else []
		equal = JSON.stringify(old.step(inputs)) == JSON.stringify(world.step(inputs)) and equal
	check("60 complete legacy/adapted reports match",equal,true)
	var changed := edge(&"new",&"branch",&"dead",&"follow_window",0,100)
	graph.node_for(&"light_attack").rules.assign([changed])
	var edited := World.new()
	add(edited,graph,&"hero",&"light_attack")
	for idx: int in range(17):
		edited.step([F.input("hero","attack")] if idx == 15 else [])
	check("saved graph owns only successor rules",edited.node_for(&"hero"),"light_attack")
	return true

func _default_return() -> bool:
	var graph := old_graph()
	var action := graph.node_for(&"light_attack")
	action.end_target = &""
	var alternate := graph.node_for(&"idle").duplicate() as BehaviorNode
	alternate.node_id = &"alternate"
	graph.nodes.append(alternate)

	var world := World.new()
	add(world, graph, &"hero", &"idle")
	add(world, graph, &"partner", &"alternate")
	world.step([F.input("hero", "attack"), F.input("partner", "attack")])
	check("Both actors enter the same action", [world.node_for(&"hero"), world.node_for(&"partner")], ["light_attack", "light_attack"])
	for frame: int in range(1, action.definition.frame_count - 1):
		world.step()
	check("Default return waits for the last frame", world.node_for(&"hero"), "light_attack")
	var finished := world.step()
	check("One graph returns each actor to its configured default", [world.node_for(&"hero"), world.node_for(&"partner")], ["idle", "alternate"])
	check("Default return preserves the natural-end event", F.events([finished], "hero", "transition", "natural_end").size(), 1)

	action.end_target = &"dodge"
	var override_world := World.new()
	add(override_world, graph, &"hero", &"idle")
	override_world.step([F.input("hero", "attack")])
	for frame: int in range(1, action.definition.frame_count):
		override_world.step()
	check("Explicit natural successor overrides the actor default", override_world.node_for(&"hero"), "dodge")
	action.end_target = &"missing"
	check("Explicit unknown successor is still rejected", graph.validation_errors().has("light_attack/end_target: missing destination missing"), true)

	action.end_target = &""
	var death := graph.node_for(&"dead")
	death.definition = F.behavior("dead", 2)
	death.end_target = &""
	var defeated_world := World.new()
	add(defeated_world, graph, &"hero", &"idle")
	defeated_world.values.commit(&"hero", 0, -100)
	for step: int in range(5):
		defeated_world.step()
	check("A finished death action stays in the terminal state", defeated_world.node_for(&"hero"), "dead")
	return true


func _overrides() -> bool:
	var graph := old_graph()
	var node := graph.node_for(&"light_attack")
	node.rules.clear()
	graph.global_rules.assign([edge(&"evade",&"dodge",&"dodge",&"",8,30)])
	var slide := edge(&"slide",&"dodge",&"light_follow",&"follow_window",15,1)
	slide.overrides_global = &"evade"
	slide.cooldown_steps = 5
	node.rules.append(slide)
	for amount: int in [20,10,5]:
		var world := World.new()
		world.trace_capacity = 200
		add(world,graph,&"hero",&"light_attack",amount)
		for idx: int in range(16):
			world.step([F.input("hero","dodge")] if idx == 15 else [])
		check("local fallback %s" % amount, world.node_for(&"hero"),"light_follow" if amount == 20 else ("dodge" if amount == 10 else "light_attack"))
		check("committed cost %s" % amount,world.values.stamina(&"hero"),5 if amount in [20,5] else 2)
		traces["fallback_%d" % amount] = world.trace_report()
	slide.replace_global = true
	var replaced := World.new()
	add(replaced,graph,&"hero",&"light_attack",10)
	for idx: int in range(16):
		replaced.step([F.input("hero","dodge")] if idx == 15 else [])
	check("replacement blocks fallback on cost failure",replaced.node_for(&"hero"),"light_attack")
	slide.replace_global = false
	node.rules.clear()
	node.blocked_globals.assign([&"evade"])
	graph.global_rules.append(edge(&"other",&"dodge",&"dead",&"",0,31))
	var masked := World.new()
	add(masked,graph,&"hero",&"light_attack")
	masked.step([F.input("hero","dodge")])
	check("named mask leaves independent global eligible",masked.node_for(&"hero"),"dead")
	graph.global_rules.pop_back()
	node.rules.append(slide)
	node.blocked_globals.clear()
	var forced := World.new()
	forced.trace_capacity = 1000
	add(forced,graph,&"hero",&"light_attack",20)
	add(forced,graph,&"enemy",&"emitter")
	for idx: int in range(15):
		forced.step()
	var final := forced.step([F.input("hero","dodge")],[F.touch("enemy","hero","pulse",{"interrupt":true})])
	check("forced request wins over qualified local",forced.node_for(&"hero"),"hurt")
	check("forced loss has no cost, cooldown or matched consume",[forced.values.stamina(&"hero"),final.actors.hero.cooldowns,F.events([final],"hero","input_consume").size()],[20,{},0])
	check("interrupted input retains reason",F.events([final],"hero","input_invalid")[0].reason,"interrupted")
	check("forced loss trace navigates local edge",find_record(forced,"hero","slide","forced_hit").get("window"),"follow_window")
	traces["forced_loss"] = forced.trace_report()
	return true

func chord_world(wait: int, capacity: int, manual: bool = false) -> World:
	var graph := old_graph()
	var node := graph.node_for(&"idle")
	var window: StringName = node.rules[0].window_id
	var single := edge(&"single",&"a",&"light_attack",window,0,10)
	var chord := edge(&"combo",&"a",&"light_follow",window,0,20)
	chord.chord_intent = &"b"
	chord.chord_steps = 2
	chord.wait_steps = wait
	node.rules.assign([single,chord])
	var world := World.new()
	world.trace_capacity = capacity
	add(world,graph,&"hero",&"idle")
	world.set_paused(manual)
	return world

func _chords() -> bool:
	var immediate := chord_world(0,0)
	immediate.step([F.input("hero","a")])
	check("default immediately commits single",immediate.node_for(&"hero"),"light_attack")
	for manual: bool in [true,false]:
		for cap: int in [0,3,100]:
			var world := chord_world(2,cap,manual)
			for i: int in range(3):
				var inputs: Array = [F.input("hero","a")] if i == 0 else ([F.input("hero","b")] if i == 2 else [])
				if manual:
					world.single_step(inputs)
				else:
					world.step(inputs)
			check("world-step chord consumes both (%s/%s)" % [manual,cap],[world.node_for(&"hero"),world.snapshot().actors.hero.inputs],["light_follow",[]])
			if cap == 3:
				check("trace truncation retains bounded range",[world.trace_report().truncated,world.trace_report().records.size(),world.trace_report().last_step],[true,3,3])
			if cap == 100:
				traces["chord_" + str(manual)] = world.trace_report()
	var timed_out := chord_world(2,100)
	timed_out.step([F.input("hero","a")])
	timed_out.step()
	timed_out.step()
	timed_out.step([F.input("hero","b")])
	check("outside chord grace commits buffered single", timed_out.node_for(&"hero"), "light_attack")
	var direct := chord_world(2,0)
	var paused_world := chord_world(2,100,true)
	var truncated := chord_world(2,2)
	var identical := true
	for i: int in range(12):
		var inputs: Array = [F.input("hero","a")] if i == 1 else ([F.input("hero","b")] if i == 2 else [])
		var reference := JSON.stringify(direct.step(inputs))
		identical = JSON.stringify(paused_world.single_step(inputs)) == reference and JSON.stringify(truncated.step(inputs)) == reference and identical
	check("all twelve full reports identical: disabled / bounded / paused detailed",identical,true)
	return true

func _segments() -> bool:
	for outcome: String in ["block", "unexecuted", "hit", "whiff"]:
		var graph := old_graph()
		var node := graph.node_for(&"light_attack")
		node.definition = node.definition.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
		var strike := node.definition.tracks[1]
		if outcome == "unexecuted":
			strike.start_frame = 38
			strike.end_frame = 40
		var rule := edge(&"special",&"special",&"light_follow",&"follow_window",4,50)
		rule.required_hit = &"strike_b"
		node.rules.append(rule)
		var world := World.new()
		world.trace_capacity = 600
		add(world,graph,&"hero",&"light_attack")
		add(world,graph,&"enemy",&"idle")
		var input_frame := 30 if outcome == "hit" else 36
		for frame: int in range(input_frame+1):
			var contacts: Array = [F.touch("hero","enemy","strike_b",{"blocked":outcome=="block"})] if frame == 30 and outcome in ["hit","block"] else []
			world.step([F.input("hero","special")] if frame == input_frame else [],contacts)
		check(outcome + " destination",world.node_for(&"hero"),"light_follow" if outcome == "hit" else "light_attack")
		if outcome != "hit":
			var row := find_record(world,"hero","special","required_hit")
			check(outcome + " reason links attack segment",[row.get("segment"),row.get("outcome",{}).get("outcome")],["strike_b",outcome])
		else:
			check("same-step hit pays successful special",world.values.stamina(&"hero"),96)
		traces[outcome] = world.trace_report()
	for begin: int in [15,13]:
		var graph := old_graph()
		var node := graph.node_for(&"light_attack")
		node.definition = node.definition.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
		node.definition.find_window(&"follow_window").start_frame = begin
		var special := edge(&"special",&"special",&"light_follow",&"follow_window",4,50)
		special.required_hit = &"strike_b"
		node.rules.append(special)
		var world := World.new()
		world.trace_capacity = 100
		add(world,graph,&"hero",&"light_attack")
		for frame: int in range(17):
			var inputs: Array = [F.input("hero","attack")] if frame == 13 else ([F.input("hero","attack",1)] if frame == 2 else [])
			world.step(inputs)
		check("shared window commit frame " + str(begin),find_record(world,"hero","follow","active").get("frame"),begin)
		check("input expired traced " + str(begin),find_record(world,"hero","","expired").get("input_sequence"),1)
		check("closed window traces rule and input " + str(begin),find_record(world,"hero","follow","window_closed").get("window"),"follow_window")
		traces["window_%d" % begin] = world.trace_report()
	return true

func _identity() -> bool:
	var graph := old_graph()
	var source := graph.node_for(&"light_attack")
	for n: int in 3:
		var alias := BehaviorNode.new()
		alias.node_id = "alias%d" % n
		alias.display_name = "same"
		alias.definition = source.definition
		alias.end_target = [&"idle",&"dodge",&"dead"][n]
		graph.nodes.append(alias)
	var world := World.new()
	world.trace_capacity = 200
	for n: int in 3:
		add(world,graph,"actor%d" % n,"alias%d" % n)
	for idx: int in 40:
		world.step()
	check("shared behavior three independent successors",[world.node_for(&"actor0"),world.node_for(&"actor1"),world.node_for(&"actor2")],["idle","dodge","dead"])
	var original := graph.revision()
	graph.node_for(&"alias0").end_target = &"dead"
	check("content changes revision",graph.revision() != original,true)
	check("running world retains original revision",world.trace_report().revision_by_actor.actor0, original)
	var fresh := World.new()
	add(fresh,graph,&"hero",&"alias0")
	check("new trial uses new revision",fresh.trace_report().revision_by_actor.hero,graph.revision())
	var bad := config(graph)
	bad.death_node = &"missing"
	check("missing required death reaction",Array(bad.validation_errors()).any(func(s: String): return "death_node" in s),true)
	var rule := edge(&"another",&"attack",&"dodge",&"follow_window",0,10)
	source.rules.append(rule)
	check("ambiguous explicit order",Array(graph.validation_errors()).any(func(s: String): return "/order" in s),true)
	rule.order = -1
	check("explicit rank resolves overlap",graph.validation_errors().is_empty(),true)
	var ranked := World.new()
	ranked.trace_capacity = 80
	add(ranked,graph,&"hero",&"light_attack")
	for frame: int in 16:
		ranked.step([F.input("hero","attack")] if frame == 15 else [])
	check("equal priority selects smallest explicit order",ranked.node_for(&"hero"),"dodge")
	check("eligible losing rule identified",find_record(ranked,"hero","follow","lower_priority").get("frame"),15)
	check("shared aliases retained as unreachable advisories",graph.reachability_warnings([&"idle",&"hurt",&"dead"]).count("alias0: no declared path from configured entries; may be entered by script"),1)
	rule.target = &"missing"
	check("dangling node diagnosis",Array(graph.validation_errors()).any(func(s: String): return "another/target" in s),true)
	rule.target = &"dodge"
	graph.nodes.append(graph.nodes[0])
	check("duplicate identifier",Array(graph.validation_errors()).any(func(s: String): return "duplicate identifier" in s),true)
	graph.nodes.pop_back()
	graph.schema_version = 99
	check("unknown schema",Array(graph.validation_errors()).any(func(s: String): return "schema_version" in s),true)
	return true


func role_config(role: StringName) -> Config:
	var graph := old_graph()
	graph.graph_id = role
	var swing := BehaviorNode.new()
	swing.node_id = &"swing_node"
	swing.definition = F.emitter()
	swing.definition.behavior_id = &"shared_swing"
	swing.definition.pose_profile = StringName("%s_swing" % role)
	graph.nodes.append(swing)
	var reaction := BehaviorNode.new()
	reaction.node_id = &"react_node"
	reaction.definition = F.behavior("shared_reaction",3)
	reaction.definition.pose_profile = StringName("%s_reaction" % role)
	reaction.end_target = swing.node_id
	graph.nodes.append(reaction)
	var cfg := config(graph,swing.node_id)
	cfg.hurt_node = reaction.node_id
	return cfg


func _frame_origin(world: World, event: Dictionary) -> StringName:
	return world.definition_for_node(event.actor, event.get("node",event.id)).pose_profile


func _actor_frame_sources() -> bool:
	for order: Array in [[&"red",&"blue"],[&"blue",&"red"]]:
		var world := World.new()
		for role: StringName in order:
			check("register independently authored role " + role,world.add_graph_actor(role,role_config(role)),true)
		var result := world.step([], [F.touch("blue","red","pulse",{"interrupt":true})])
		var red: Dictionary = F.events([result],"red","frame")[0]
		var blue: Dictionary = F.events([result],"blue","frame")[0]
		check("interruption uses recipient graph reaction",world.node_for(&"red"),"react_node")
		check("swing frames survive step-end interruption in either registration order",
				[red.id,red.node,_frame_origin(world,red),blue.id,blue.node,_frame_origin(world,blue)],
				["shared_swing","swing_node","red_swing","shared_swing","swing_node","blue_swing"])
		var next := world.step()
		var hurt: Dictionary = F.events([next],"red","frame")[0]
		check("reaction pose resolved in recipient graph",[hurt.id,hurt.node,_frame_origin(world,hurt)],
				["shared_reaction","react_node","red_reaction"])
		world.reset()
		var restarted := world.step()
		var again: Dictionary = F.events([restarted],"red","frame")[0]
		check("reset restores graph entry, execution and own pose",
				[world.node_for(&"red"),again.execution,again.frame,_frame_origin(world,again)],["swing_node",1,0,"red_swing"])
		check("retained frame source valid after new execution and reset",_frame_origin(world,red),"red_swing")
		check("unknown actor or node is rejected",[world.definition_for_node(&"x",red.node),world.definition_for_node(&"red",&"x")],[null,null])
		traces["frame_source_%s_first" % order[0]] = {"frames_at_impact":[red,blue], "after_forced_hit":hurt, "after_reset":again,
				"resolved_profiles":[_frame_origin(world,red),_frame_origin(world,blue),_frame_origin(world,hurt)]}
	var legacy := F.new_world()
	legacy.add_actor(&"hero",&"idle")
	var idle: Dictionary = F.events([legacy.step()],"hero","frame")[0]
	check("legacy reports need no additional node field",[idle.has("node"),legacy.definition_for_node(idle.actor,idle.id).behavior_id],[false,"idle"])
	return true

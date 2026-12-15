extends SceneTree

const F = preload("res://tests/phase1/fixtures.gd")
const World = preload("res://addons/combat_designer/world.gd")
const Behavior = preload("res://addons/combat_designer/behavior_def.gd")

var case_id: String
var variant: String
var case_results: Array[Dictionary] = []
var checks: Array[Dictionary] = []
var rows: Array = []
var trace_file: FileAccess
var failure_count: int = 0
var evidence_path: String
var world: World


func _initialize() -> void:
	evidence_path = ProjectSettings.globalize_path("user://phase1-rules")
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--evidence-dir="):
			evidence_path = argument.trim_prefix("--evidence-dir=")
	if DirAccess.make_dir_recursive_absolute(evidence_path) != OK:
		push_error("Cannot create evidence directory: " + evidence_path)
		quit(2)
		return
	trace_file = FileAccess.open(evidence_path.path_join("steps.jsonl"), FileAccess.WRITE)
	if trace_file == null:
		push_error("Cannot open step trace")
		quit(2)
		return
	var tests: Array[Callable] = [_t1, _t2, _t3, _t4, _t5, _t6, _t7, _t8, _t9]
	for index in range(tests.size()):
		case_id = "T%d" % (index + 1)
		checks = []
		var checked_before := failure_count
		var complete: Variant = tests[index].call()
		if complete != true or checks.is_empty():
			_expect("test finished and ran assertions", [complete, checks.size() > 0], [true, true])
		var passed := failure_count == checked_before
		case_results.append({"id": case_id, "passed": passed, "assertions": checks})
		print("%s %s (%d assertions)" % [case_id, "PASS" if passed else "FAIL", checks.size()])
	trace_file.close()
	var report := FileAccess.open(evidence_path.path_join("results.json"), FileAccess.WRITE)
	if report == null:
		quit(2)
		return
	report.store_string(JSON.stringify({
		"engine": Engine.get_version_info(), "fixed_physics_ticks_per_second": Engine.physics_ticks_per_second,
		"sample_resource": "res://tests/fixtures/rules/light_attack.tres", "sample_format": F.sample("light_attack").schema_version,
		"pass": failure_count == 0, "failed_checks": failure_count, "cases": case_results,
		"trace": "steps.jsonl", "replay": "<GD-SNG-console> --headless --path combat-designer --script res://tests/phase1/run_rules.gd -- --evidence-dir=<absolute output directory>"
	}, "\t") + "\n")
	report.close()
	quit(0 if failure_count == 0 else 1)


# Preserve the actor schedule observed in the signed T1-T9 step traces.
func _signed_world(extra: Array = []) -> World:
	return F.new_world(extra, [&"ally", &"opponent", &"hero", &"dummy", &"first", &"second"])


func _begin(name: String, game: World) -> void:
	variant = name
	world = game
	rows = []


func _advance(inputs: Array = [], contacts: Array = [], manual: bool = false) -> Dictionary:
	var entry : = {"case": case_id, "variant": variant, "inputs": inputs, "contacts": contacts, "manual": manual}
	if rows.is_empty():
		entry["initial"] = world.snapshot()
	var result := world.single_step(inputs, contacts) if manual else world.step(inputs, contacts)
	entry["actual"] = result
	trace_file.store_line(JSON.stringify(entry))
	if not result.is_empty():
		rows.append(result)
	return result


func _expect(label: String, actual: Variant, expected: Variant, at_step: int = -1) -> void:
	var step_number := at_step
	if step_number < 0 and not rows.is_empty():
		step_number = int(rows.back()["step"])
	# Stable identifiers are interned StringNames in the core. Compare the same
	# portable representation written to the replay evidence.
	var passed: bool = JSON.stringify(actual) == JSON.stringify(expected)
	checks.append({"variant": variant, "through_step": step_number, "check": label, "pass": passed,
		"expected": expected, "actual": actual})
	if not passed:
		failure_count += 1
		printerr("%s/%s @%d %s: expected %s, got %s" % [case_id, variant, step_number, label, str(expected), str(actual)])


func _expect_sequence(label: String, actual: Array, expected: Array, first: int = 1) -> void:
	var different_at: int = -1
	for index in range(mini(actual.size(), expected.size())):
		if JSON.stringify(actual[index]) != JSON.stringify(expected[index]):
			different_at = index
			break
	if different_at < 0 and actual.size() != expected.size():
		different_at = mini(actual.size(), expected.size())
	if different_at < 0:
		_expect(label, actual.size(), expected.size())
		return
	var a: Variant = actual[different_at] if different_at < actual.size() else null
	var b: Variant = expected[different_at] if different_at < expected.size() else null
	_expect(label, a, b, first + different_at)


func _state(actor: String = "hero") -> Dictionary:
	return rows.back()["actors"][actor]


func _count(actor: String, kind: String, id: String = "") -> int:
	return F.events(rows, actor, kind, id).size()


func _step_numbers(actor: String, kind: String, id: String) -> Array:
	var numbers: Array = []
	for row: Dictionary in rows:
		for event: Dictionary in F.events([row], actor, kind, id):
			numbers.append(row["step"])
	return numbers


func _input_ids(actor: String, kind: String, intent: String) -> Array:
	var ids: Array = []
	for event: Dictionary in F.events(rows, actor, kind, intent):
		ids.append(event["input_id"])
	return ids


func _t1() -> bool:
	_begin("basic_asset", _signed_world())
	world.add_actor("hero", "light_attack")
	for n in range(40):
		_advance()
	_expect_sequence("frame numbers 0 through 39", F.frames(rows, "hero", "frame", "light_attack"), F.ints(0, 40))
	_expect("first attack window", F.frames(rows, "hero", "attack", "strike_a"), F.ints(10, 15))
	_expect("second attack window", F.frames(rows, "hero", "attack", "strike_b"), F.ints(30, 35))
	_expect("single frame event", F.frames(rows, "hero", "event", "swing"), [10])
	_expect("natural exit only at last frame", _step_numbers("hero", "transition", "natural_end"), [40])
	_expect("source exits only once", _count("hero", "exit", "light_attack"), 1)
	_expect("target selected without another frame",
			[_state().behavior, _count("hero", "frame", "idle")],
			["idle", 0])
	return true


func _t2() -> bool:
	var free := F.behavior("free_start", 2)
	free.free_action = true
	free.loop = true
	free.tracks.append(F.track("free_window", "window", 0, 2))
	F.add_rule(free, "start", "attack", "instant", "free_window")
	var instant := F.behavior("instant", 3)
	instant.tracks.append(F.track("flash", "event", 0, 1))
	instant.tracks.append(F.track("instant_segment", "attack", 0, 1))
	_begin("free_to_active", _signed_world([free, instant]))
	world.add_actor("hero", "free_start")
	_advance([F.input("hero", "attack")])
	_expect("single active frame at input step", F.frames(rows, "hero", "frame", "instant"), [0])
	_expect("free frame skipped", _count("hero", "frame", "free_start"), 0)
	_expect("frame zero instant and attack",
			[_count("hero", "event", "flash"), _count("hero", "attack", "instant_segment")],
			[1, 1])
	_expect("press charged to exactly one winner",
			[_input_ids("hero", "input_consume", "attack"), _count("hero", "transition", "start")],
			[[1], 1])
	return true


func _t3() -> bool:
	var cancel := F.behavior("cancel_case", 40)
	cancel.tracks.append(F.track("long_segment", "attack", 10, 21))
	cancel.tracks.append(F.track("last_spark", "event", 20, 21))
	cancel.tracks.append(F.track("cancel_window", "window", 20, 40))
	F.add_rule(cancel, "cancel", "dodge", "dodge", "cancel_window", 8)
	_begin("frame_twenty", _signed_world([cancel, F.emitter()]))
	world.add_actor("hero", "cancel_case")
	world.add_actor("opponent", "emitter")
	for step in range(1, 23):
		var inputs: Array = [F.input("hero", "dodge")] if step == 20 else []
		var contacts: Array = []
		if step == 21:
			contacts = [F.touch("hero", "opponent", "long_segment", {"damage": 3}), F.touch("opponent", "hero", "pulse", {"damage": 2})]
		_advance(inputs, contacts)
	var n: Dictionary = rows[20]
	_expect("old event and normal hit in N",
			[_step_numbers("hero", "event", "last_spark"), _step_numbers("opponent", "hit", "long_segment")],
			[[21], [21]])
	_expect("old actor frame issued before cancel", F.frames([n], "hero", "frame", "cancel_case"), [20], 21)
	_expect("opposing established hit still landed", [n.actors.hero.health, n.actors.opponent.health], [98, 97], 21)
	_expect("cancel submitted and charged at N",
			[_step_numbers("hero", "transition", "cancel"), _step_numbers("hero", "input_consume", "dodge"), _step_numbers("hero", "cost", "cancel")],
			[[21], [21], [21]])
	_expect("entered at N, frame zero at N+1",
			[n.actors.hero.behavior, n.actors.hero.stamina, F.frames([rows[21]], "hero", "frame", "dodge")],
			["dodge", 2, [0]])
	return true


func _t4() -> bool:
	var strike := F.behavior("interrupt_case", 10)
	strike.tracks.append(F.track("active", "effect", 0, 6))
	strike.tracks.append(F.track("future", "effect", 4, 8))
	strike.tracks.append(F.track("late_event", "event", 5, 6))
	strike.tracks.append(F.track("follow_window", "window", 1, 7))
	F.add_rule(strike, "follow", "attack", "light_follow", "follow_window", 3)
	_begin("forced_before_follow", _signed_world([strike, F.emitter()]))
	world.add_actor("hero", "interrupt_case")
	world.add_actor("opponent", "emitter")
	_advance()
	_advance([F.input("hero", "attack")], [F.touch("opponent", "hero", "pulse", {"damage": 1, "interrupt": true})])
	for n in range(8):
		_advance()
	_expect("applied effect exited with its owner",
			[_step_numbers("hero", "effect_enter", "active"), _step_numbers("hero", "effect_exit", "active")],
			[[1], [2]])
	_expect("unopened effect and future event skipped",
			[_count("hero", "effect_enter", "future"), _count("hero", "effect_exit", "future"), _count("hero", "event", "late_event")],
			[0, 0, 0])
	_expect("forced hit won", _step_numbers("hero", "transition", "forced_hit"), [2])
	_expect("losing action had no cost or consumption",
			[_count("hero", "transition", "follow"), _count("hero", "input_consume", "attack"), _count("hero", "cost"), _state().stamina],
			[0, 0, 0, 10])
	_expect("D21 invalidated input with original id",
			[_input_ids("hero", "input_invalid", "attack"), _state().inputs],
			[[1], []])
	_expect("input invalidation cause", F.events(rows, "hero", "input_invalid", "attack")[0].reason, "interrupted")
	_expect("qualified branch records the forcing reason and original input",
			[F.events(rows, "hero", "request_rejected", "follow")[0].reason,
				_input_ids("hero", "request_rejected", "follow")],
			["forced_hit", [1]])
	return true


func _t5() -> bool:
	var strike := F.behavior("fee_case", 6)
	strike.tracks.append(F.track("cancel_window", "window", 0, 6))
	F.add_rule(strike, "expensive", "dodge", "dodge", "cancel_window", 8, 10, 4)
	var request := F.input("hero", "dodge", 8)
	_begin("insufficient", _signed_world([strike]))
	world.add_actor("hero", "fee_case", 5)
	_advance([request])
	_expect("insufficient leaves behavior running",
			[_state().behavior, _state().frame, _state().stamina],
			["fee_case", 1, 5])
	_expect("no cost cooldown or consumption",
			[_count("hero", "cost"), _count("hero", "input_consume"), _state().cooldowns, _state().inputs.size()],
			[0, 0, {}, 1])
	_expect("insufficient funds trace references the press", _input_ids("hero", "request_rejected", "expensive"), [1])

	var competition := F.behavior("competition", 6)
	competition.tracks.append(F.track("shared_window", "window", 0, 6))
	F.add_rule(competition, "secondary", "dodge", "light_follow", "shared_window", 8, 1, 4)
	F.add_rule(competition, "winner", "dodge", "dodge", "shared_window", 8, 10, 4)
	_begin("two_eligible", _signed_world([competition]))
	world.add_actor("hero", "competition", 10)
	_advance([request])
	_expect("higher priority only, same input id",
			[_count("hero", "transition", "winner"), _count("hero", "transition", "secondary"), _input_ids("hero", "input_consume", "dodge")],
			[1, 0, [1]])
	_expect("one charge of eight", [_count("hero", "cost"), _state().stamina], [1, 2])
	_expect("winner charge references the same press", _input_ids("hero", "cost", "winner"), [1])
	_expect("other payable candidate traced to its original press",
			[F.events(rows, "hero", "request_rejected", "secondary")[0].reason,
				_input_ids("hero", "request_rejected", "secondary")],
			["lower_priority", [1]])
	_expect("only winner cooldown active",
			[_state().cooldowns.has("winner"), _state().cooldowns.has("secondary")],
			[true, false])

	_begin("projected_balance", _signed_world([strike, F.emitter()]))
	world.add_actor("hero", "fee_case", 10)
	world.add_actor("opponent", "emitter")
	_advance([request], [F.touch("opponent", "hero", "pulse", {"blocked": true, "block_cost": 6})])
	_expect("guard transaction leaves four",
			[_count("hero", "block", "pulse"), _state().stamina, _state().behavior],
			[1, 4, "fee_case"])
	_expect("no payment or consumption for dodge",
			[_count("hero", "cost", "expensive"), _count("hero", "input_consume"), _state().inputs.size(), _state().cooldowns],
			[0, 0, 1, {}])
	_expect("post-guard rejection references the press", _input_ids("hero", "request_rejected", "expensive"), [1])
	return true


func _t6() -> bool:
	var last := F.behavior("last_frame", 40)
	last.tracks.append(F.track("ender", "attack", 39, 40))
	last.tracks.append(F.track("last_window", "window", 39, 40))
	F.add_rule(last, "chain", "attack", "light_follow", "last_window")
	for early: bool in [true, false]:
		_begin("on_time" if early else "late", _signed_world([last]))
		world.add_actor("hero", "last_frame")
		world.add_actor("dummy", "idle")
		for step in range(1, 46):
			var inputs: Array = []
			var contacts: Array = []
			if step == 40:
				contacts.append(F.touch("hero", "dummy", "ender", {"damage": 1, "attacker_freeze": 4}))
				if early:
					inputs.append(F.input("hero", "attack", 8))
			elif step == 42:
				inputs.append(F.input("hero", "jump" if early else "attack", 8))
			_advance(inputs, contacts)
		_expect("last hit and source exit once at N",
				[_step_numbers("dummy", "hit", "ender"), _step_numbers("hero", "exit", "last_frame")],
				[[40], [40]])
		_expect("exact frozen span",
				[_step_numbers("hero", "frozen", ""), rows[39].actors.hero.freeze, rows[43].actors.hero.freeze],
				[[41, 42, 43, 44], 4, 0])
		_expect("four frozen steps issue no behavior frames", F.events(rows.slice(40, 44), "hero", "frame").size(), 0)
		var pending: Array = []
		for frame in range(41, 44):
			pending.append(rows[frame].actors.hero.inputs[0].remaining)
		_expect("new frozen input keeps TTL", pending, [8, 8, 8])
		if early:
			_expect("chain and single consumption at N",
					[_step_numbers("hero", "transition", "chain"), _step_numbers("hero", "input_consume", "attack")],
					[[40], [40]])
			_expect("successor entered then frame zero on N+5",
					[rows[39].actors.hero.behavior, F.frames([rows[44]], "hero", "frame", "light_follow")],
					["light_follow", [0]])
		else:
			_expect("expired window stays closed",
					[_step_numbers("hero", "transition", "natural_end"), _count("hero", "transition", "chain")],
					[[40], 0])
			_expect("restart from free at N+5",
					[rows[39].actors.hero.behavior, _step_numbers("hero", "input_consume", "attack"), F.frames([rows[44]], "hero", "frame", "light_attack")],
					["idle", [45], [0]])
	return true


func _t7() -> bool:
	for incoming: int in [2, 6]:
		_begin("renew_%d" % incoming, _signed_world([F.emitter()]))
		world.add_actor("hero", "idle")
		world.add_actor("first", "emitter")
		world.add_actor("second", "emitter")
		_advance([], [F.touch("first", "hero", "pulse", {"damage": 3, "target_freeze": 4})])
		_advance([], [F.touch("second", "hero", "pulse", {"damage": 5, "target_freeze": incoming})])
		var recovery: int = 2 + maxi(3, incoming) + 1
		_expect("frozen new hit booked immediately",
				[_step_numbers("hero", "hit", "pulse"), _state().health, _state().freeze],
				[[1, 2], 92, maxi(3, incoming)])
		for step in range(3, recovery+1):
			_advance()
		_expect("first recovery tick after max", _step_numbers("hero", "frame", "idle"), [1, recovery])
		_expect("world continued through freezes", rows.size(), recovery)
	_begin("separate_attacker_and_target", _signed_world([F.emitter()]))
	world.add_actor("hero", "idle")
	world.add_actor("first", "emitter")
	_advance([], [F.touch("first", "hero", "pulse", {"attacker_freeze": 2, "target_freeze": 5})])
	for n in range(6):
		_advance()
	_expect("attacker resumes on N+3", _step_numbers("first", "frame", "emitter"), [1, 4, 5, 6, 7])
	_expect("target resumes on N+6", _step_numbers("hero", "frame", "idle"), [1, 7])
	return true


func _definition_fields(definition: Behavior) -> Dictionary:
	var tracks: Array = []
	for node: Resource in definition.tracks:
		tracks.append([node.track_id, node.kind, node.start_frame, node.end_frame, node.on_enter])
	var rules: Array = []
	for connection: Resource in definition.transitions:
		rules.append([connection.rule_id, connection.intent, connection.target, connection.window_id,
				connection.cost, connection.priority, connection.cooldown_steps, connection.consume_same_batch])
	return {
		"id": definition.behavior_id, "schema_version": definition.schema_version,
		"length": definition.frame_count, "loop": definition.loop, "free": definition.free_action,
		"end": definition.end_behavior, "tracks": tracks, "rules": rules
	}


func _t8() -> bool:
	_begin("asset_identity", _signed_world())
	var shared: Behavior = F.sample("light_attack")
	_expect("two resource lookups share a definition", shared == F.sample("light_attack"), true)
	var pristine: Dictionary = _definition_fields(shared)
	# The exported definition has no timed effect. Reuse one derived definition between both
	# actors in a second run so an accidental cross-actor effect cleanup is observable too.
	var with_effect: Behavior = shared.duplicate(true)
	with_effect.behavior_id = "shared_effect_light"
	with_effect.tracks.append(F.track("trail", "effect", 0, 15))
	var free := F.behavior("shared_idle", 2)
	free.free_action = true
	free.loop = true
	free.tracks.append(F.track("free_window", "window", 0, 2))
	F.add_rule(free, "start_shared", "attack", "shared_effect_light", "free_window")
	for amplified: bool in [false, true]:
		var baseline: Array = []
		var enhanced_initial: Dictionary = _definition_fields(with_effect)
		for reversed: bool in [false, true]:
			_begin("%s_%s" % ["trail" if amplified else "basic", "reverse" if reversed else "forward"], _signed_world([free, with_effect, F.emitter()]))
			var actor_ids: Array = ["opponent", "ally", "hero"] if reversed else ["hero", "ally", "opponent"]
			for actor: String in actor_ids:
				var initial: String = "shared_idle" if amplified else "idle"
				world.add_actor(actor, "emitter" if actor == "opponent" else initial)
			for step in range(1, 14):
				var inputs: Array = []
				var contacts: Array = []
				match step:
					1: inputs = [F.input("hero", "attack")]
					3: inputs = [F.input("ally", "attack")]
					4: inputs = [F.input("hero", "dodge", 16), F.input("ally", "jump", 16)]
					5: contacts = [F.touch("opponent", "hero", "pulse", {"damage": 1, "interrupt": true})]
				_advance(inputs, contacts)
			var after: Dictionary = rows[4].actors
			var expected_id: String = "shared_effect_light" if amplified else "light_attack"
			_expect("separate actor progress and input",
					[after.hero.behavior, after.ally.behavior, after.ally.frame, after.hero.inputs.size(), after.ally.inputs.size()],
					["hurt", expected_id, 3, 0, 1],
					5)
			_expect("ally retains own buffered intent", after.ally.inputs[0].intent, "jump", 5)
			_expect("ally reaches first segment on schedule", _step_numbers("ally", "attack", "strike_a"), [13])
			if amplified:
				_expect("interrupt closes only hero trail",
						[after.hero.effects.has("trail"), after.ally.effects.has("trail"), _count("hero", "effect_exit", "trail"), _count("ally", "effect_exit", "trail")],
						[false, true, 1, 0],
						5)
			_expect("template content preserved", _definition_fields(shared), pristine)
			_expect("derived definition preserved", _definition_fields(with_effect), enhanced_initial)
			if reversed:
				_expect_sequence("registration order yields identical trace", rows, baseline)
			else:
				baseline = rows.duplicate(true)
	return true


func _t9() -> bool:
	var free := F.behavior("pause_ready", 2)
	free.free_action = true
	free.loop = true
	free.tracks.append(F.track("free_window", "window", 0, 2))
	F.add_rule(free, "paid_start", "attack", "paid", "free_window", 2)
	var paid := F.behavior("paid", 5)
	paid.tracks.append(F.track("paid_hit", "attack", 0, 4))
	paid.tracks.append(F.track("persistent", "effect", 0, 4))
	_begin("manual", _signed_world([free, paid]))
	world.add_actor("hero", "pause_ready")
	world.add_actor("dummy", "idle")
	var press: Array = [F.input("hero", "jump", 8)]
	var attack: Array = [F.input("hero", "attack", 6)]
	var hit: Array = [F.touch("hero", "dummy", "paid_hit", {"damage": 3})]
	_advance(press)
	var ttl_before: int = _state().inputs[0].remaining
	world.set_paused(true)
	var paused_state: Dictionary = world.snapshot()
	_expect("wall-time calls rejected during pause", [_advance(), _advance()], [{}, {}], 1)
	_expect("paused world step, frame and cache lifetime preserved", world.snapshot(), paused_state)
	_advance([], [], true)
	_expect("single empty step uses original cache",
			[rows.back().step, _state().inputs.size(), _state().inputs[0].remaining],
			[2, 1, ttl_before-1])
	_advance(attack, hit, true)
	_advance([], hit, true)
	_expect("single injection and single payment",
			[_count("hero", "input", "attack"), _count("hero", "cost", "paid_start"), _state().stamina],
			[1, 1, 8])
	_expect("dedup and effects populated before reset",
			[_count("dummy", "hit", "paid_hit"), _state("dummy").health, _state().effects.has("persistent")],
			[1, 97, true])
	var manual_steps: Array = rows.duplicate(true)
	world.reset()
	world.set_paused(false)
	_begin("reset_continuous", world)
	_advance(press)
	_advance()
	_advance(attack, hit)
	_advance([], hit)
	_expect_sequence("continuous replay equals every pre-reset single step", rows, manual_steps)
	return true

extends "res://tests/phase12/check_ai.gd"
## Place the squad in cramped lanes, then let the real movement and collision
## steps handle the way out. Keep attack turns closed during the positioning pass.
const LEAD := &"captain"

func place(id: StringName, x: float, z: float) -> void:
	g.space.teleport(id,Vector3(x,.008,z),Vector3.LEFT)


func setup(hero: Vector2, guard: Vector2, leader: Vector2, bell: Vector2) -> void:
	await fresh(Game.SQUAD)
	place(P,hero.x,hero.y)
	place(A,guard.x,guard.y)
	place(LEAD,leader.x,leader.y)
	place(C,bell.x,bell.y)
	g.encounter.response_left = 96
	await physics_frame


func separate(reverse: bool) -> Array[Vector3]:
	await setup(Vector2(3.1,.3),Vector2(.98,.2),Vector2(1.5,1.02),Vector2(4.,0.))
	if reverse:
		g.encounter.ids.reverse()
		g.targets.reverse()
	var right := Vector3(8.5,0,-2.6).normalized()
	var start: Vector3 = g.pos(A)
	var paths: Array[Vector3] = []
	for step in range(1,43):
		run_to(step)
		paths.append_array([g.pos(A),g.pos(LEAD),g.pos(C)])

	check(start.distance_to(g.pos(A))>.7,"guard changes flank when the right lane is occupied")
	# The usual low angle projects one metre along the ground depth
	# axis to about half a metre on screen.
	var gap: Vector3 = g.pos(A) - g.pos(LEAD)
	check(Vector2(gap.dot(right),gap.dot(right.cross(Vector3.UP))*.5).length()>1.15,
			"guard and leader separate in the court view")
	check(g.pos(A).distance_to(g.pos(LEAD))>1.4,"guard and leader use different approach lanes")
	check(g.pos(A).distance_to(g.pos(P))<2.6,"guard can still pressure at close range")
	return paths


func evade_pillar() -> void:
	await setup(Vector2(2.4,-1.),Vector2(-2.,2.),Vector2(-3.,0.),Vector2(4.2,-1.))
	var start: Vector3 = g.pos(C)
	run_to(35)
	check(absf(g.pos(C).z-start.z)>.5,"ringer sidesteps when a pillar blocks straight retreat")
	check(g.pos(C).distance_to(g.pos(P))>start.distance_to(g.pos(P)),"sidestep opens a gap")
	run_to(140)
	check(g.encounter.cues.has(C),"ringer resumes casting after finding free space")


func edge() -> void:
	await setup(Vector2(4.8,2.),Vector2(-2.,2.),Vector2(-3.,0.),Vector2(6.04,2.))
	var start: Vector3 = g.pos(C)
	run_to(30)
	check(absf(g.pos(C).z-start.z)>.4 and g.pos(C).x<g.LIMIT,
			"blocked retreat moves along the rim during recovery")
	run_to(175)
	check(events(&"decision",&"start").any(func(row):return row.actor == C),
			"cornered ringer takes a turn rather than retreating forever")


func split_at_pier() -> void:
	# Reproduce the obstruction just after the spear landing by the east pier.
	await setup(Vector2(5.32,-.41),Vector2(5.65,.44),Vector2(5.15,-2.3),Vector2(4.53,-3.67))
	var initial := g.pos(C)
	run_to(40)
	check(g.pos(C).x < initial.x-.6,"caster circles toward the open court")
	# From the far corner the free side can instead be along the rim.
	await setup(Vector2(5.48,1.02),Vector2(5.60,2.59),Vector2(4.42,-1.44),Vector2(4.32,-2.37))
	run_to(40)
	var gap := Game.flat(g.pos(LEAD)-g.pos(C))
	check(gap.length()>1.45 and absf(gap.x)>1.,"caster does not queue behind the captain at a pier")


func fallback() -> void:
	await setup(Vector2(3.1,.3),Vector2(.98,.2),Vector2(1.5,1.02),Vector2(4.,0.))
	var direct:Vector3 = Game.flat(g.pos(P)-g.pos(A)).normalized().cross(Vector3.UP)
	check(not g.encounter._clear(g,A,direct),"the preferred lane is occupied")
	run_to(1)
	check((g.pos(A)-Vector3(.98,0,.2)).dot(direct)<-.01,"guard takes the free side")
	g.world.values.commit(LEAD,0,-300)
	check(g.encounter._clear(g,A,direct),"defeated members do not reserve a lane")


func _run() -> void:
	root.add_child(g)
	await physics_frame
	var route := await separate(false)
	var reversed := await separate(true)
	check(route==reversed,"approach does not depend on insertion order")
	await evade_pillar()
	await edge()
	await split_at_pier()
	await fallback()
	g.free()
	print("P12 positioning checks=",checks," failures=",failures)
	quit(1 if failures else 0)

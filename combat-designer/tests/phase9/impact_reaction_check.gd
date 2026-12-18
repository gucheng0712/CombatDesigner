extends SceneTree
## Independent pose and synthesizer checks. No camera, particles or match script.
const View = preload("res://samples/freestyle/flow_view.gd")
const Sounds = preload("res://samples/freestyle/strikes.gd")
const CRUSH = preload("res://samples/freestyle/actions/crush.tres")
var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks+=1
	if ok: return
	failures+=1
	printerr("FAIL ",label)


func actor(hero := false) -> View:
	var view := View.new()
	root.add_child(view)
	view.build(hero)
	return view


func targets() -> void:
	var a := actor()
	var b := actor()
	var target := a.target
	var rest := b.target
	a.impact(&"cut1",Vector3.RIGHT)
	check(target._chest.material_override!=target._stone and target._glint.emission.r<1.,
			"contact glint on armour")
	check(target._feet[0].material_override==target._stone and target._stone.emission.r==0.
			and rest._chest.material_override==rest._stone, "no light on feet or neighbour")
	for i in 12:
		for view in [a,b]: view.pose(&"hurt",i,24,Vector3.FORWARD,false)
		if i==0:
			check(target._chest.position.x>.04 and target._chest.rotation.z<0., "right shoulder")
			check(target._hands[0].position.z>target._hands[1].position.z, "hands follow turn")
		if i==2:
			check(target._chest.material_override==target._stone, "short flash")
	check(target._chest.transform.is_equal_approx(rest._chest.transform)
			and target._head.transform.is_equal_approx(rest._head.transform), "settled without drift")
	a.impact(&"cut1",Vector3.RIGHT*5.)
	b.impact(&"final",Vector3.LEFT)
	for view in [a,b]: view.pose(&"hurt",0,24,Vector3.FORWARD,false)
	check(target._chest.rotation.y>.1 and rest._chest.rotation.y<-.40, "heavier reverse turn")
	check(a.position==Vector3.ZERO and b.position==Vector3.ZERO, "no root displacement")
	a.impact(&"rise",Vector3.UP)
	b.impact(&"plunge",Vector3.DOWN)
	for view in [a,b]: view.pose(&"hurt",0,24,Vector3.FORWARD,true)
	check(target._chest.position.y-rest._chest.position.y>.20, "rise versus plunge")
	a.rotation.y=PI
	a.impact(&"cut1",Vector3.RIGHT)
	a.pose(&"hurt",0,24,Vector3.FORWARD,false)
	check(target._chest.global_position.x>.04, "world direction in rotated view")
	a.impact(&"burst",Vector3.RIGHT)
	a.pose(&"hurt",0,24,Vector3.BACK,false)
	check(target._chest.global_position.x>.07, "passing through preserves world impulse")
	a.hit()
	check(target._chest.material_override==target._stone and target._flash==1.
			and target._recoil==1., "legacy flash and lean")
	a.free()
	b.free()


func warning(elite: bool) -> void:
	var a := actor()
	var b := actor()
	var action := &"crush" if elite else &"cut1"
	for view in [a,b]:
		if elite:
			view.target.make_elite()
			view.target.prepare_strike(CRUSH,31)
		view.pose(action,31,92,Vector3.FORWARD,false)
	a.impact(&"final",Vector3.RIGHT)
	check(a.target._fists.emission==b.target._fists.emission and a.target._fists.emission.r>1.,
			"%s warning at contact"%action)
	for view in [a,b]: view.pose(action,32,92,Vector3.FORWARD,false)
	var turn := a.target._chest.rotation.y-b.target._chest.rotation.y
	check(turn>.01 and turn<.18, "%s local reaction"%action)
	check(a.target._fists.emission==b.target._fists.emission, "%s warning after contact"%action)
	for i in 2:
		check(a.target._hands[i].transform.is_equal_approx(b.target._hands[i].transform),
				"%s fist %s unchanged"%[action,i])
	a.free()
	b.free()


func deflect() -> void:
	var a := actor()
	var foe := a.target
	foe.make_elite()
	foe.prepare_strike(CRUSH,48)
	a.pose(&"crush",48,92,Vector3.FORWARD,false)
	var contact := foe._hands[1].position
	foe.deflect(Vector3.BACK)
	check(foe._hands[1].position.y>contact.y+.24 and foe._hands[1].position.z>contact.z+.24,
			"fist already deflects on the contact frame")
	for frame in 78:
		a.pose(&"stagger",frame,78,Vector3.FORWARD,false)
		if frame==3:check(foe._chest.rotation.x>.60,"chest snaps back with the fists")
		if frame in [18,55]:check(foe._chest.position.y<.64 and foe._chest.rotation.x<-.6,"held stagger "+str(frame))
	check(a.position==Vector3.ZERO and absf(foe._chest.rotation.x)<.02,"upright recovery without root displacement")
	a.free()


func hero() -> void:
	var view := actor(true)
	view.impact(&"leap",Vector3.DOWN)
	var flash: float = view._surface.get_shader_parameter("flash")
	check(flash>0. and flash<.5, "soft hero flash")
	view.pose(&"hurt",0,24,Vector3.FORWARD,false)
	check(view._body.position.y<-.05 and view._old_clip==&"Hit_A", "heavy compresses hit pose")
	view.pose(&"guard",0,16,Vector3.FORWARD,false)
	check(view._body.position==Vector3.ZERO, "recovery releases guard")
	view.pose(&"guard",1,16,Vector3.FORWARD,false)
	check(view._surface.get_shader_parameter("flash")==0., "hero flash ends")
	view.free()


# Compare the energy near the two fundamentals on the left channel.
func energy(clip: AudioStreamWAV, hz: float) -> float:
	var pcm := clip.data
	var sum := Vector2.ZERO
	for i in 2400:
		sum += Vector2.from_angle(TAU*hz*i/clip.mix_rate) * pcm.decode_s16(i*4)
	return sum.length_squared()


func sounds() -> void:
	var synth := Sounds.new()
	synth._noise.seed=62753
	var guard := synth._synth(&"guard")
	var parry := synth._synth(&"parry")
	check(parry.get_length()<guard.get_length()*.5, "short parry")
	check(energy(guard,937.)>energy(guard,1568.)*4., "metallic guard")
	check(energy(parry,1568.)>energy(parry,937.)*4., "high parry")
	synth.free()


func _run() -> void:
	targets()
	warning(false)
	warning(true)
	deflect()
	hero()
	sounds()
	print("REACTION checks=",checks," failures=",failures)
	quit(1 if failures else 0)

extends SceneTree
## Verify the playable entry, its camera, controls, collision and on-screen actors.
const Stage = preload("res://samples/freestyle/flow_trial.gd")
const P := Stage.HERO
var trial := Stage.new()
var errors := 0
var checks := 0

# Exercise the same cue selection with the headless driver.
class SoundCheck extends "res://samples/freestyle/strikes.gd":
	var cues: Array[StringName] = []

	func play(kind: StringName) -> void:
		cues.append(kind)
		super(kind)

	func reset() -> void:
		super()
		cues.clear()

var sound := SoundCheck.new()

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	checks+=1
	if not ok:
		printerr("FAIL ",label," step ",trial.game.world.world_step)
		errors+=1

func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.pressed=true
	event.keycode=code
	trial._input(event)

func click(button: MouseButton, pressed := true) -> void:
	var event := InputEventMouseButton.new()
	event.pressed=pressed
	event.button_index=button
	trial._input(event)

func tick(n := 1) -> void:
	for i in n: trial._physics_process(1./60.)

func defense() -> void:
	var game := trial.game
	var foe := game.targets[0]
	check(game.counter_target==foe and game.report.actors[foe].behavior==&"stagger","the attacking golem enters stagger")
	check(sound.cues==[&"windup",&"parry"],"one parry sound without taking damage or playing regular block")
	check(game.report.actors[game.targets[1]].behavior==&"idle" and game._hits==0,"deflection does not hit bystanders or deal damage")
	click(MOUSE_BUTTON_LEFT)
	tick(23)
	check(game._hits>0 and game.action==&"counter" and game.world.values.health(foe)<game.target_health,"riposte hits the deflected attacker")
	check(game._hits==1 and game.push.velocity.has(foe) and game.world.values.health(game.targets[1])==game.target_health,"ordinary counter selects the original attacker")
	check(game.counter_end<0,"counter consumes opportunity")
	check(sound.cues.count(&"riposte")==1 and not sound.cues.has(&"hit"),"one blade impact for the entire counter")
	tick(42)
	check(game.action==&"guard_hold","keeping RMB down resumes cover without another parry")
	key(KEY_R)
	await physics_frame
	tick(72)
	click(MOUSE_BUTTON_RIGHT)
	click(MOUSE_BUTTON_RIGHT,false)
	tick(18)
	check(game.parried==[foe] and game.counter_end==150,"tap on the earliest valid step deflects on the final frame")
	check(trial.fx._active.any(func(effect) -> bool: return effect.kind==&"parry"),"parry sparks")
	tick(59)
	check(game.action==&"idle" and game.world.node_for(foe)==&"stagger" and game.world.values.health(foe)==game.target_health,"declining the counter leaves a real opening")
	click(MOUSE_BUTTON_LEFT)
	tick(16)
	check(game.action==&"counter" and game.world.values.health(foe)<game.target_health,"last allowed counter still connects")
	key(KEY_R)
	await physics_frame
	tick(82)
	click(MOUSE_BUTTON_RIGHT)
	click(MOUSE_BUTTON_RIGHT,false)
	tick(90)
	check(game.world.node_for(foe)==&"idle" and game._hits==0 and game.counter_end<game.world.world_step,"stagger recovers without auto-countering")
	click(MOUSE_BUTTON_LEFT)
	tick()
	check(game.action==&"cut1","expired counter is a normal attack")
	key(KEY_R)
	await physics_frame
	tick(71)
	click(MOUSE_BUTTON_RIGHT)
	tick(19)
	check(game.was_blocked and game.block_step==90 and game.counter_end<0 and game.parried.is_empty(),"one step early becomes a regular block")
	var view: Stage.View = trial._views[P]
	var held_angle := view._body.rotation.x
	tick(7)
	check(view._body.rotation.x-held_angle>.24 and game.world.node_for(foe)==&"cut1","guard recoils without interrupting the attacker")
	tick(16)
	check(is_equal_approx(held_angle,view._body.rotation.x) and game.action==&"guard_hold","guard stance restored after impact")
	tick(134)
	check(game.block_step==247 and game.counter_end<0 and game.world.values.health(P)==100,"same hold blocks a second attack without rearming")
	check(sound.cues==[&"windup",&"guard",&"windup",&"guard"],"ordinary guard and parry have distinct cues")
	click(MOUSE_BUTTON_RIGHT,false)
	tick(5)
	check(game.action==&"idle" and not game.guard_held,"release exits guard")
	tick(154)
	check(game.world.values.health(P)<100,"unprotected next attack deals damage")
	check(sound.cues.back()==&"hurt","damage to player has its own impact")
	key(KEY_R)
	await physics_frame
	game.golem_resists_parry=true
	tick(82)
	click(MOUSE_BUTTON_RIGHT)
	tick(14)
	check(game.block_step==90 and game.counter_end<0 and game.world.node_for(foe)==&"cut1" and game.world.values.health(P)==100,"resistant golem can only be blocked")
	game.golem_resists_parry=false
	trial._release_guard()
	tick(9)
	check(game.action==&"idle","focus loss clears the held button")

func counter_line() -> void:
	var game := trial.game
	key(KEY_T)
	await physics_frame
	var a := game.targets[0]
	var b := game.targets[1]
	var c := game.targets[2]
	check(game.lineup and game.drill==2 and game.pos(a).x<game.pos(b).x and game.pos(b).x<game.pos(c).x,"T sets up three golems before a pier")
	tick(78)
	click(MOUSE_BUTTON_RIGHT)
	tick(3)
	click(MOUSE_BUTTON_RIGHT,false)
	tick(18)
	var player: Stage.View = trial._views[P]
	check(game.action==&"idle" and player._old_clip==&"roles/blade_counter" and absf(player._body.rotation.y)>.48 and player._blend_steps==0,"visible deflection survives a tap returning to idle")
	tick(21)
	check(player._old_action==&"idle" and player._body.position==Vector3.ZERO,"parry recovery settles without locking controls")
	click(MOUSE_BUTTON_LEFT)
	tick(15)
	check(game._hits==1 and game.world.values.health(a)==game.target_health-28,"counter deals one direct hit")
	var origin := game.pos(a)
	tick(4)
	check(game.pos(a).is_equal_approx(origin) and not game.push.velocity.has(b),"hit stop does not advance knockback")
	var order: Array[StringName]=[]
	var furthest := 0.
	var returned := false
	var carried := false
	var wall_hits := 0
	for i in 76:
		tick()
		furthest=maxf(furthest,game.pos(c).x)
		if game.push.velocity.size()==3 and game.push.velocity[c].x>0:carried=true
		for event in game.push.impacts:
			if event.kind==&"wall":
				wall_hits+=1
				check(event.target==c and event.direction.x<-.98,"only front golem contacts solid pier")
			elif wall_hits==0:order.append(event.target)
		if wall_hits>0 and game.push.velocity.has(a) and game.push.velocity[a].x<0:returned=true
	check(carried and order==[b,c],"body contact transfers outward in order")
	check(wall_hits==1 and returned and furthest>4.35 and furthest<4.46 and game.pos(c).x<furthest-.8,"solid contact reverses motion and propagates back")
	check(game.push.velocity.is_empty() and game._hits==1 and game.world.values.health(b)==game.target_health and game.world.values.health(c)==game.target_health,"chain comes to rest without phantom damage")
	check(sound.cues.count(&"ground")==1 and sound.cues.count(&"riposte")==1,"one wall sound and one counter sound")
	check(sound.cues.has(&"bump") and not sound.cues.has(&"hurt"),"golem collisions do not play player damage")
	key(KEY_R)
	await physics_frame
	check(game.lineup and game.push.impacts.is_empty() and game.push.velocity.is_empty(),"R restores formation and clears collision state")
	game.space.teleport(b,Vector3(.65,.01,.4),Vector3.LEFT)
	game.space.teleport(c,Vector3(5.98,.01,-1),Vector3.LEFT)
	tick(82)
	click(MOUSE_BUTTON_RIGHT)
	tick(8)
	click(MOUSE_BUTTON_RIGHT,false)
	click(MOUSE_BUTTON_LEFT)
	tick(6)
	check(game.action==&"counter","immediate counter is accepted during deflection")
	var contacts := []
	for i in 90:
		tick()
		for event in game.push.impacts:contacts.append(event.kind)
	check(contacts==[&"wall"] and game.pos(a).x<4. and game._hits==1,"unaccompanied target rebounds once")
	check(absf(game.pos(b).x-.65)<.02 and absf(game.pos(c).x-5.98)<.02,"no push on an off-axis bystander or through a pier")
	key(KEY_T)
	await physics_frame
	tick(79)
	click(MOUSE_BUTTON_RIGHT)
	tick(20)
	click(MOUSE_BUTTON_LEFT)
	tick(25)
	check(not game.push.velocity.is_empty(),"knockback active before restart")
	key(KEY_R)
	tick(2)
	check(game.push.velocity.is_empty() and game.push.impacts.is_empty() and game._hits==0,"reset interrupts an in-flight chain")

func check_blade_audio() -> void:
	sound.reset()
	sound.impact(&"cut1",9,1,&"cut1_09")
	sound.impact(&"cut1",15,1,&"cut1_09")
	check(sound.cues==[&"hit"],"a late second target does not repeat the blade sound")
	sound.impact(&"cut1",9,2,&"cut1_09")
	sound.impact(&"storm",14,3,&"storm_14")
	sound.impact(&"storm",30,3,&"storm_30")
	sound.impact(&"storm",46,3,&"storm_46")
	check(sound.cues==[&"hit",&"hit",&"hit",&"hit",&"heavy"],"repeated actions and individual cuts stay audible")
	sound.reset()
	sound.impact(&"storm",46,3,&"storm_46")
	sound.impact(&"dash",8,4,&"dash_08")
	check(sound.cues==[&"heavy",&"pierce"],"a reset clears prior hits and the thrust has a separate accent")
	sound.reset()

func _run() -> void:
	trial.sounds.free()
	trial.sounds=sound
	root.add_child(trial)
	trial.set_physics_process(false)
	await physics_frame
	var game := trial.game
	check_blade_audio()
	for takes: Array in sound.BANK.values():
		check(not takes.is_empty() and takes.all(func(clip: AudioStreamWAV) -> bool:
			return clip.stereo and clip.mix_rate==48000 and clip.get_length()>.1 and clip.loop_mode==AudioStreamWAV.LOOP_DISABLED),"complete non-looping stereo samples")
	check(CDCharacterConfig.configured_characters().size()==1,"one editable swordsman")
	check(game.config==game.BLADE and game.alive()==1,"entry")
	check(trial._views[game.targets[0]].target is Stage.View.Golem,"training target")
	var pos := game.pos(P)
	for axis: Vector3 in [Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD,Vector3.BACK]:
		var a := trial.camera.unproject_position(pos)
		var b := trial.camera.unproject_position(pos+trial._screen_move(axis))
		check(a.direction_to(b).dot(Vector2(axis.x,axis.z))>.999,"screen input "+str(axis))
	click(MOUSE_BUTTON_LEFT)
	tick(6)
	check(sound.cues==[&"cut"] and game._hits==0,"first swing audible before contact")
	key(KEY_J)
	check(game.world.world_step==6 and game.action==&"cut1" and game.config==game.BLADE,"J does not reset or change role")
	tick(27)
	check(game._hits==1,"first swing")
	check(sound.cues==[&"cut",&"hit"],"no extra impact during hit stop")
	key(KEY_R)
	await physics_frame
	game.space.teleport(game.targets[0],Vector3(-5,.01,4))
	click(MOUSE_BUTTON_LEFT)
	tick(36)
	check(game._hits==0 and sound.cues==[&"cut"],"a miss only plays the swish")
	key(KEY_TAB)
	tick()
	check(game.alive()==8 and trial._views.size()==9,"crowd")
	key(KEY_TAB)
	tick(74)
	check(game.alive()==3 and game.report.actors[game.targets[0]].behavior==&"cut1","enemy windup")
	click(MOUSE_BUTTON_RIGHT)
	tick(22)
	check(game.counter_end>game.world.world_step and game.world.values.health(P)==100,"successful parry")
	await defense()
	await counter_line()
	key(KEY_TAB)
	await physics_frame
	# Aim along a straight line through the right-hand pier, with the enemy behind.
	game.space.teleport(P,Vector3(2.9,.01,-1.),Vector3.RIGHT)
	game.space.teleport(game.targets[0],Vector3(6.,.01,-1.),Vector3.LEFT)
	key(KEY_1)
	tick(30)
	check(game.pos(P).x>3.5 and game.pos(P).x<4.74,"pier stops a dash")
	key(KEY_P)
	tick(423)
	check(not trial.route and game._hits==14 and game.alive()==0 and game.drill==0,"demo completes without changing role")
	check(sound.cues.count(&"ground")==1 and sound.cues.count(&"plunge")==1 and sound.cues.find(&"ground")>sound.cues.find(&"plunge"),"ground impact follows plunge")
	check(sound.cues.has(&"pierce"),"chase plays a piercing contact")
	check(sound.cues.count(&"hit")+sound.cues.count(&"heavy")+sound.cues.count(&"pierce")==14,"demo mixes one blade sound per confirmed segment")
	key(KEY_H)
	check(game.training.infinite_golem_health and game.alive()==1,"enable after clearing respawns a target")
	key(KEY_P)
	tick(423)
	check(not trial.route and game._hits==14 and game.alive()==1 and trial._deaths.is_empty(),"practice demo keeps target alive")
	key(KEY_R)
	check(game.training.infinite_golem_health and game.alive()==1 and game._hits==0 and game.world.world_step==0,"reset keeps training option")
	await physics_frame
	var id := game.targets[0]
	# A hit worth more than the remaining health must still produce a real reaction.
	game.world.values.commit(id,0,1-game.target_health)
	click(MOUSE_BUTTON_LEFT)
	tick(10)
	var victim: Dictionary = game.report.actors[id]
	check(victim.health==1 and not victim.defeated and victim.behavior==&"hurt" and victim.freeze>0,"lethal hit still staggers and freezes")
	check(game.combo==1 and game.world.values.stamina(P)==1 and trial.hud._damage.size()==1 and trial.hud._damage[0].damage==11,"damage popup, combo and charge")
	key(KEY_H)
	check(not game.training.infinite_golem_health and game.world.values.health(id)==1 and game.combo==1 and game.world.world_step==10,"resume without healing or resetting")
	tick(48)
	click(MOUSE_BUTTON_LEFT)
	tick(20)
	check(game.alive()==0 and trial._deaths.has(id),"next lethal hit defeats the target")
	key(KEY_H)
	key(KEY_TAB)
	key(KEY_P)
	tick(423)
	check(game.drill==1 and game.alive()==8 and game._hits>8 and game.targets.all(func(foe: StringName) -> bool:
		return game.world.values.health(foe)==game.target_health),"all crowd targets protected")
	key(KEY_TAB)
	tick(96)
	check(game.training.infinite_golem_health and game.drill==2 and game.world.values.health(P)<100,"player takes damage during sparring")
	key(KEY_TAB)
	for follow_key: Key in [KEY_F,KEY_E]:
		key(KEY_R)
		await physics_frame
		key(KEY_F)
		tick(200)
		check(game.action==&"idle" and game._hits==1 and game.can_follow,"follow prompt stays during descent past three seconds")
		key(follow_key)
		tick(16)
		check(game.action==&"chase" and game.combo==2 and not game.can_follow,"tap F or E on the way down")
	key(KEY_R)
	await physics_frame
	key(KEY_F)
	tick(65)
	check(game.can_follow,"target is airborne before forced landing")
	var near := game.pos(P)
	game.space.teleport(P,Vector3(3.2,.01,-4.2))
	tick()
	check(not game.can_follow and game.lift_target==id,"out of reach hides the prompt without forgetting the victim")
	game.space.teleport(P,near)
	tick()
	check(game.can_follow,"back in reach before landing")
	# Start the descent close to the floor, well before the normal apex hold ends.
	var low := game.pos(id)
	low.y=.08
	game.space.teleport(id,low)
	game.space.set_velocity(id,Vector3.DOWN*8.)
	tick()
	check(game.report.spatial.movement[id].grounded and not game.can_follow,"early landing removes the prompt immediately")
	key(KEY_E)
	tick()
	check(game.action==&"storm","early landing restores ground E")
	key(KEY_R)
	key(KEY_H)
	game.world.values.commit(id,0,1-game.target_health)
	key(KEY_F)
	tick(65)
	check(game.alive()==0 and not game.can_follow and game.lift_target.is_empty(),"lethal launcher cannot be chased")
	print("COURTYARD checks=",checks," failures=",errors)
	quit(1 if errors else 0)

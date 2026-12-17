@tool
extends RefCounted
## Unobstructed side view of the practice route. Sample both fighters in
## world steps (including the shared stops), without running a second world
## or changing any resource. Actual contacts are still decided in Test.
const Air := preload("air_motion.gd")
const Lotus := Air.Lotus
const Route := preload("assassin_route.gd")
const Space := preload("res://addons/combat_designer/spatial/arena_space.gd")
const Role := preload("assassin.tres")
const KICKS := [&"kick1",&"kick2",&"kick3"]
const NAMES := {&"launch":"影舞叶", &"kick1":"斜穿", &"kick2":"折返", &"kick3":"下潜反踢",
		&"grab":"里莲华 · 合身", &"slam":"里莲华 · 旋落"}

var frames: Array[Dictionary] = []
var hero := Vector3.RIGHT * 1.15
var foe := Vector3.ZERO
var speed := 0.
var yaw := PI*.5
var facing := PI*.5
var age := 0
var reaction := &"stun"
var draft: CDBehaviorDef


func _action(id: StringName) -> CDBehaviorDef:
	return draft if draft.behavior_id == id else Role.graph.node_for(id).definition


func _advance() -> void:
	speed -= Space.GRAVITY * Space.DT
	foe.y = maxf(0.,foe.y + speed * Space.DT)
	age += 1
	if age>=6:reaction = &"launched"


func _save(action: StringName, frame: int, length: int, cue := "", stop := 0) -> void:
	var sample := {"clip":action,"frame":frame,"length":length,"hero":hero,"foe":foe,
			"yaw":yaw,"facing":facing,"reaction":reaction,"age":age,"cue":cue}
	frames.append(sample)
	for i in clampi(stop,0,60):
		frames.append(sample)


func _strike(action: StringName, last: int) -> bool:
	var def := _action(action)
	var track := def.attack_for(action)
	if not track or track.regions.is_empty() or not track.regions[0] is CDAttackRegion:return false
	var region := track.regions[0] as CDAttackRegion
	var hit := track.start_frame
	var launch := action==&"launch"
	var axis := Vector3.RIGHT if action==&"kick2" else Vector3.LEFT
	var gap := (hero-foe).dot(axis)
	var offset := hero.y-foe.y
	if last < hit or last >= def.frame_count or last>180:return false
	var upper_velocity := 0.
	for f in last+1:
		var cue := ""
		var elapsed := f-hit
		if launch and f<hit:
			age = 10+f # Remaining backstab reaction on the practice route.
		elif not launch or f>hit:
			_advance()
		if not launch:
			if action==&"kick3" and elapsed>Air.exit_steps(action):
				upper_velocity -= Space.GRAVITY * Space.DT
				hero.y = maxf(0.,hero.y+upper_velocity*Space.DT)
			else:
				hero = Air.pass_point(action,f,hit,axis,foe,gap,offset)
			var face := -axis if Air.turns_back(action,elapsed) else axis
			yaw = move_toward(yaw,-PI*.5 if face.x>0. else PI*.5,.63)
			if elapsed==Air.exit_steps(action):cue = "穿出"
		if f==hit:
			speed = region.knockback.y
			age = 0
			reaction = &"launched" if launch else StringName(String(action)+"_hit")
			cue = "命中"
		_save(action,f,def.frame_count,cue,region.attacker_freeze if f==hit else 0)
	return true


func _finish(count: int) -> void:
	var grab := _action(&"grab").find_window(&"close" if count else &"direct")
	var slam := _action(&"slam")
	var track := slam.attack_for(&"slam")
	if not grab or grab.end_frame<=0 or grab.end_frame>32 or not track or track.regions.is_empty():return
	if track.start_frame != Lotus.IMPACT or not track.regions[0] is CDAttackRegion:return
	var face := Vector3.RIGHT if count%2 else Vector3.LEFT
	for f in grab.end_frame:
		var left := grab.end_frame-f
		var from := foe
		_advance()
		hero = Air.close_point(hero,from,foe.y,face,left)
		yaw = move_toward(yaw,-PI*.5 if face.x>0. else PI*.5,.63)
		if count%2==0:facing -= PI/grab.end_frame
		if left==1:
			reaction = &"grabbed"
			age = 0
		_save(&"grab",f,grab.end_frame,"锁定" if left==1 else "")
	var apex := foe.y
	var start := hero
	for f in mini(slam.frame_count,Lotus.IMPACT+Lotus.RELEASE+1):
		var contact := f==Lotus.IMPACT
		var cue := "首次触地" if contact else ("倒悬" if f==Lotus.INVERT else "")
		foe.y = Air.drop_height(apex,f)
		hero = start - face*.41*smoothstep(Lotus.IMPACT+1,Lotus.IMPACT+10,f)
		hero.y = foe.y
		if f>Lotus.IMPACT:reaction = &"down"
		age = f-Lotus.IMPACT if reaction==&"down" else f
		_save(&"slam",f,slam.frame_count,cue,track.regions[0].attacker_freeze if contact else 0)


static func build(definition: CDBehaviorDef, count: int, single := false) -> Array[Dictionary]:
	var chain := new()
	chain.draft = definition
	if single and definition.behavior_id==&"launch":
		chain._strike(&"launch",definition.frame_count-1)
		return chain.frames
	if not chain._strike(&"launch",Route.PURSUE_FRAME):return []
	for i in count:
		var action: StringName = KICKS[i]
		if single and action==definition.behavior_id:
			chain._strike(action,definition.frame_count-1)
			return chain.frames
		var finish := count == i+1
		var link := chain._action(action).find_window(&"grab" if finish else &"kick")
		if not link:return chain.frames
		var last := maxi(link.start_frame,Route.FINISH_FRAME[action] if finish else 0)
		if last>=link.end_frame or not chain._strike(action,last):return chain.frames
	chain._finish(count)
	return chain.frames

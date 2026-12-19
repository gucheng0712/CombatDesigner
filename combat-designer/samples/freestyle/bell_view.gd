extends Node3D
## Each guard owns one cue. No visual timer can arm a hit or keep an
## interrupted windup alive. Only the impact afterglow uses world time.
const Court := preload("courtyard.gd")
const HERO := &"player"
const XZ := Vector3(1,0,1)
var _tells := {}
var _bars: Bars
var _center := Vector3.ZERO
var _size := 0.
var _cover := 0.
var _foreground: Array[MeshInstance3D] = []
var _helmet_bone := -1
var _hold_size := 0
var _bells: Array[AudioStreamPlayer] = []
var _echo: Tell
var _rupture: Rupture
var _second := {}
var _last_feedback := -1
var _armor_glow := false


func _ready() -> void:
	_bars = Bars.new()
	add_child(_bars)
	_bars.mouse_filter = Control.MOUSE_FILTER_IGNORE


func reset(game, views: Dictionary) -> void:
	for tell: Tell in _tells.values():
		tell.hide()
		tell.queue_free()
	_tells.clear()
	if _echo:
		_echo.hide()
		_echo.queue_free()
		_echo = null
		_rupture.hide()
		_rupture.queue_free()
		_rupture = null
	_second.clear()
	_last_feedback = -1
	_armor_glow = false
	for voice in _bells:voice.stop()
	_bars.hide()
	_cover = 0.
	_foreground.clear()
	_helmet_bone = -1
	_size = 0.
	_hold_size = 0
	if not game.encounter:return
	if game.drill == game.SQUAD and not game.mage and not game.assassin:
		_helmet_bone = views[HERO]._rig.find_bone("head")
	for id: StringName in game.targets:
		var config: CDCharacterConfig = game.encounter.configs[id]
		var bell := config.graph.node_for(&"bell") != null
		if id == &"warden":
			views[id].target.make_warden()
			_echo = Tell.new()
			add_child(_echo)
			_echo.setup(true,1)
			_echo.warning.set_shader_parameter("echo",true)
			_rupture = Rupture.new()
			add_child(_rupture)
		elif id == &"captain":
			views[id].target.make_captain()
		else:
			var action := config.graph.node_for(&"bell" if bell else &"punch").definition
			views[id].target.make_guard(action)
		if _helmet_bone >= 0:
			_foreground.append_array(views[id].target.find_children("*","MeshInstance3D",true,false))
		var tell := Tell.new()
		add_child(tell)
		tell.setup(bell,game.encounter.hp[id])
		_tells[id] = tell
		if bell and _bells.is_empty() and DisplayServer.get_name() != "headless":
			for deep in [false,true]:
				var channel := AudioStreamPlayer.new()
				channel.stream = _chime(deep)
				add_child(channel)
				_bells.append(channel)
	_bars.game = game
	_bars.tells = _tells
	_bars.show()


func render(game, views: Dictionary, camera: Camera3D, sounds, fx, finish_age: int) -> void:
	for id: StringName in _tells:
		var tell: Tell = _tells[id]
		var cue: Dictionary = game.encounter.cues.get(id,{}) if finish_age == 0 else {}
		if cue.get("preparing",false):cue = {}
		var hp: int = game.world.values.health(id)
		if hp != tell.hp:
			tell.trail = tell.hp
			tell.hit_at = game.world.world_step
			tell.hp = hp
		tell.update_cue(cue,game.space.bodies[id],game.world.world_step+finish_age,fx,sounds,_bells)
	if _echo:_warden(game,views[&"warden"].target,camera,fx,sounds,finish_age)
	_frame(game,views,camera,finish_age)
	_bars.visible = finish_age == 0
	_bars.queue_redraw()


func _warden(game, rig, camera: Camera3D, fx, sounds, finish_age: int) -> void:
	var encounter = game.encounter
	var step: int = game.world.world_step
	var age: int = step-encounter.phase_at
	var boss = game.boss
	rig._warden.state(encounter.phase,age,boss.armored(),boss.broken(),step-boss.break_at)
	if finish_age > 0:
		_echo.hide()
		_rupture.hide()
		return
	var body: CharacterBody3D = game.space.bodies[&"warden"]
	var gap: float = body.position.distance_to(game.pos(HERO))
	rig._warden.close_guard = 1.-smoothstep(1.35,2.75,gap)
	if _last_feedback != step:
		_last_feedback = step
		var point := body.position + Vector3.UP*1.31
		if age == 0 and _bells:_bells[1].play()
		if encounter.phase == 2 and age == rig._warden.SPLIT_STEP:
			_rupture.start(step,point+body.basis.z*.48,camera.global_basis,false)
			sounds.play(&"burst_hit")
		if boss.break_at == step:
			_rupture.start(step,point,camera.global_basis,true)
			sounds.play(&"parry")
		if boss.armored() and not _armor_glow:
			fx.cast(&"deflect",point,-body.basis.z)
			sounds.play(&"guard")
		_armor_glow = boss.armored()
	_rupture.sample(step)
	# The entity leaves the simulation on the exact tick it strikes. Keep
	# its last committed position for that frame and the cosmetic decay.
	if not encounter.echo.is_empty():_second = encounter.echo.duplicate()
	var cue := {}
	if not _second.is_empty() and game._live(&"warden"):
		var remaining: int = _second.due-step
		if (encounter.echo.is_empty() and remaining > 0) or remaining < 0:
			_second.clear()
		elif remaining <= 92:
			cue = {"frame":96-remaining,"first":96,"locked":remaining<=20,
					"radius":_second.radius,"move":&"bell","point":_second.point}
	_echo.update_cue(cue,body,step,fx,sounds,_bells)


# A split bronze hoop marks the phase change. The shorter blue fracture
# matches the posture meter. Both stay at the impact, even during a launch.
class Rupture extends Node3D:
	const ANGLES := [-.38,.33,1.01,-1.06]
	var birth := -1
	var broken := false
	var pieces: Array[Node3D] = []
	var metal := Court.material("ffce70",.23)

	func _ready() -> void:
		hide()
		metal.emission_enabled = true
		metal.cull_mode = BaseMaterial3D.CULL_DISABLED
		for i in 8:
			var part := Node3D.new()
			add_child(part)
			pieces.append(part)
			var angle := .57 if i < 4 else .25
			var arc := Court.ring(part,.84,.074,metal,0.,angle)
			arc.position = Vector3.LEFT*.81
			arc.rotation = Vector3(PI*.5,0.,angle*.5)

	func start(step: int, point: Vector3, axes: Basis, opening: bool) -> void:
		birth = step
		broken = opening
		transform = Transform3D(axes,point)
		metal.albedo_color = Color("91ffff" if broken else "ffb449")

	func sample(step: int) -> void:
		var t := (step-birth)/(21. if broken else 28.)
		visible = birth >= 0 and t < 1.
		if not visible:return
		metal.emission = (Color(.08,1.68,2.) if broken else Color(2.,.81,.07))*(1.-t)
		var outward := 1.-(1.-t)*(1.-t)
		for i in pieces.size():
			var part := pieces[i]
			var side := 1. if i%2 else -1.
			var angle: float = ANGLES[i>>1]
			var distance := .79+(.61+.34*absf(angle))*outward
			part.position = Vector3(side*cos(angle)*distance,
					sin(angle)*distance+.72*t-1.22*t*t,.86)
			part.rotation = Vector3(side*t,0.,(0. if side > 0 else PI)+side*(angle+sin(i*6.7)*t*1.6))
			part.scale = Vector3.ONE*maxf(.001,1.-smoothstep(.42,1.,t))


class Tell extends Node3D:
	var bell := false
	var max_hp: int
	var hp: int
	var trail: int
	var hit_at := -100
	var warning := ShaderMaterial.new()
	var projection: MeshInstance3D
	var lock := false
	var last := -1
	var struck := -100
	var shell: Node3D
	var gold: StandardMaterial3D
	var fan: ShaderMaterial
	var heavy := false
	var lane: MeshInstance3D

	func setup(ringer: bool, initial: int) -> void:
		bell = ringer
		hp = initial
		max_hp = initial
		trail = initial
		warning.shader = preload("bell_warning.gdshader")
		warning.set_shader_parameter("bell",bell)
		var plate := PlaneMesh.new()
		plate.size = Vector2(2.4,2.4)
		projection = Court.mesh(self,plate,warning,Vector3.ZERO)
		projection.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		hide()
		if not bell:return
		# Hollow, projected echo of the bronze crown. The feet and the real
		# edge of the hazard must remain readable through it.
		shell = Node3D.new()
		add_child(shell)
		shell.hide()
		gold = Court.material("ffba40")
		gold.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gold.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		for part in [Court.cylinder(shell,.72,.7,.049,Vector3.ZERO,gold,32),
				Court.cylinder(shell,.64,.63,.024,Vector3.UP*.09,gold,32),
				Court.cylinder(shell,.46,.45,.03,Vector3.UP*.59,gold,32)]:
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			part.mesh.cap_top = false
			part.mesh.cap_bottom = false
		for i in 12:
			var a := TAU*i/12.
			var bar := Court.box(shell,Vector3(.013,.644,.016), Vector3(.55,.30,0).rotated(Vector3.UP,a),gold)
			bar.rotation = Vector3(0,a,.36)
			bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	func update_cue(cue: Dictionary, body: CharacterBody3D, clock: int, fx, sounds, voices: Array[AudioStreamPlayer]) -> void:
		if cue.is_empty() or hp <= 0:
			lock = false
			last = -1
			visible = hp > 0 and (bell or heavy) and clock-struck < 12
			if visible:_echo(clock-struck)
			return
		show()
		bell = cue.move == &"bell"
		heavy = cue.move in [&"crush",&"leap"]
		if shell and not bell:shell.hide()
		var tick: int = cue.frame
		var active: int = cue.first
		var radius: float = cue.radius
		position = cue.point * XZ + Vector3.UP * (.057 if bell else .05)
		rotation.y = 0. if bell else body.rotation.y
		scale = Vector3.ONE * radius
		if lane:lane.hide()
		if cue.has("origin"):_charge_path(cue)
		if cue.move == &"sweep":
			_sweep(cue,body,fx,sounds)
			return
		projection.material_override = warning
		warning.set_shader_parameter("bell",bell)
		warning.set_shader_parameter("crush",heavy)
		if cue.locked and not lock:
			if bell:
				if voices:voices[0].play()
			else:sounds.play(&"windup")
		lock = cue.locked
		if last < active and tick >= active:
			struck = clock
			if bell and voices:voices[1].play()
			sounds.play(&"land" if bell or heavy else &"ram")
			fx.cast(&"danger",position,-body.basis.z,roundi(radius*(9. if bell or heavy else 5.)))
			if heavy:fx.cast(&"rebound",position,body.basis.x)
		last = tick
		warning.set_shader_parameter("locked",lock)
		warning.set_shader_parameter("charge",clampf(float(tick)/maxi(1,active),0.,1.))
		if bell or heavy:_echo(tick-active)
		else:warning.set_shader_parameter("impact",-1.)

	func _charge_path(cue: Dictionary) -> void:
		var distance: float = cue.origin.distance_to(cue.stop)
		if distance < .2:return
		if not lane:
			var ink := Court.material("ff4b19")
			ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			lane = Court.box(self,Vector3.ONE,Vector3.ZERO,ink)
			lane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lane.show()
		lane.material_override.albedo_color = Color(1.,.25,.05,.46 if cue.locked else .19)
		lane.position = Vector3.BACK*(cue.offset+.5*distance)/cue.radius
		lane.scale = Vector3(.54,.005,distance)/cue.radius

	func _sweep(cue: Dictionary, body: CharacterBody3D, fx, sounds) -> void:
		if not fan:
			fan = ShaderMaterial.new()
			fan.shader = preload("sweep_warning.gdshader")
		projection.material_override = fan
		var start := deg_to_rad(cue.yaw_from)
		var arc := deg_to_rad(cue.yaw_arc)
		var swing := clampf(float(cue.frame+1-cue.first)/(cue.end-cue.first),0.,1.)
		fan.set_shader_parameter("angles",Vector2(start,start+arc))
		fan.set_shader_parameter("reach",cue.offset)
		fan.set_shader_parameter("radius",cue.radius-cue.offset)
		fan.set_shader_parameter("locked",cue.locked)
		fan.set_shader_parameter("charge",clampf(float(cue.frame)/cue.first,0.,1.))
		fan.set_shader_parameter("swing",swing)
		if cue.locked and not lock:sounds.play(&"windup")
		lock = cue.locked
		if cue.frame != last and cue.frame >= cue.first:
			if cue.frame == cue.first:sounds.play(&"sweep")
			var forward := (-body.basis.z).rotated(Vector3.UP,start+arc*swing)
			fx.cast(&"swipe",body.position+forward*cue.offset+Vector3.UP*.94,Vector3.UP.cross(forward)*signf(arc))
		last = cue.frame

	func _echo(age: int) -> void:
		warning.set_shader_parameter("impact",age/12.)
		if not bell:return
		shell.visible = age >= -8 and age <= 6
		if not shell.visible:return
		var drop := clampf(-age/8.,0.,1.)
		var dissipate := smoothstep(0,6,age)
		shell.position.y = drop*drop*1.67 + .23*dissipate
		shell.scale = Vector3.ONE*(1.+dissipate*.41)
		gold.albedo_color = Color(1.,.69,.19,.86*(1.-dissipate)*(1.-drop))


class Bars extends Control:
	var game
	var tells: Dictionary
	const INK := Color("11242df0")

	static func edge(point: Vector2, extent: Vector2) -> Vector2:
		var safe := Rect2(29.,123.,extent.x-58.,extent.y-256.)
		if safe.has_point(point):return Vector2.INF
		var direction := point-safe.get_center()
		return safe.get_center() + direction*.5/maxf(absf(direction.x/safe.size.x),absf(direction.y/safe.size.y))

	func _threat(point: Vector2, extent: Vector2) -> void:
		var tip := edge(point,extent)
		if not tip.is_finite():return
		var axis := tip.direction_to(point)
		var back := tip-axis*15.
		var width := axis.orthogonal()*9.
		draw_colored_polygon(PackedVector2Array([tip,back-width,back+width]),Color("ff6836"))
		draw_circle(back-axis*7.,6,INK)
		draw_circle(back-axis*7.,3,Color("ffe08f"))

	func _draw() -> void:
		var camera := get_viewport().get_camera_3d()
		if not camera:return
		var size_px := get_viewport_rect().size
		var zoom := minf(size_px.x/1280.,size_px.y/720.)
		if zoom <= 0.:return
		draw_set_transform(Vector2.ZERO,0.,Vector2.ONE*zoom)
		for source: StringName in game.encounter.cues:
			var threat: Dictionary = game.encounter.cues[source]
			if not threat.locked:continue
			_threat(camera.unproject_position(game.pos(source)+Vector3.UP)/zoom,size_px/zoom)
			_threat(camera.unproject_position(threat.point)/zoom,size_px/zoom)
		if not game.encounter.echo.is_empty():
			_threat(camera.unproject_position(game.encounter.echo.point)/zoom,size_px/zoom)
		# In a shared launch the near opponent's label can cover the
		# farther fighter's face. Move both labels above the visible group.
		var heads := {HERO:camera.unproject_position(game.pos(HERO)+Vector3.UP*2.04)/zoom}
		for id: StringName in tells:
			if tells[id].hp > 0:
				var height := 2.36 if tells[id].bell or id == &"captain" else 2.06
				heads[id] = camera.unproject_position(game.pos(id)+Vector3.UP*height)/zoom
		var placed: Array[Rect2] = []
		var font := ThemeDB.fallback_font
		var selected: StringName = game.manual_target if game.manual_target else game.target
		for id: StringName in tells:
			var tell: Tell = tells[id]
			if tell.hp <= 0 or id == &"warden":continue
			var cue: Dictionary = game.encounter.cues.get(id,{})
			var attacking: bool = not cue.is_empty() and not cue.get("preparing",false)
			var compact := tells.size() > 1 and id != selected and not attacking
			var span := 56. if compact else (108. if id == &"captain" else 80.)
			var pt: Vector2 = heads[id]
			for other: StringName in heads:
				if other == id:continue
				var head: Vector2 = heads[other]
				var delta := pt-head
				if delta.y > 0. and delta.y < 236.:
					pt.y -= delta.y*(1.-smoothstep(42.+.5*span,78.+.5*span,absf(delta.x)))*(1.-smoothstep(193.,236.,delta.y))
			# Reserve space for names only on the selected actor and active
			# threats. A second collision can push the bar past an earlier one.
			var top := 5. if compact else 24.
			var bounds := Rect2(pt-Vector2(span*.5+10.,top),Vector2(span+19.,top+10.))
			for pass_index in placed.size():
				for other in placed:
					if bounds.intersects(other):bounds.position.y = other.position.y-bounds.size.y
			pt.y = bounds.position.y+top
			pt = pt.round()
			placed.append(bounds)
			var left := pt-Vector2(span*.5,0)
			var accent := Color("ffbe55" if tell.bell else "ff7661")
			if id == &"captain":accent = Color("d4a2ff")
			var lost := 1.-smoothstep(3,20,game.world.world_step-tell.hit_at)
			var width := span/tell.max_hp
			draw_rect(Rect2(left-Vector2(2,2),Vector2(span+4,9)),INK)
			draw_rect(Rect2(left,Vector2((tell.hp+(tell.trail-tell.hp)*lost)*width,5)),Color.WHITE)
			draw_rect(Rect2(left,Vector2(tell.hp*width,5)),accent)
			if attacking:
				var charge := clampf(float(cue.frame+1)/maxi(1,cue.first),0.,1.)
				draw_rect(Rect2(left+Vector2(0,8),Vector2(span*charge,3)),Color("ff623e" if cue.locked else "ffd46d"))
			if compact:continue
			var tag: String = game.enemy_label(id)
			var text := "%s   %d" % [tag,tell.hp]
			var base := left-Vector2(0,7)
			draw_string_outline(font,base,text,HORIZONTAL_ALIGNMENT_CENTER,span,14,4,INK)
			draw_string(font,base,text,HORIZONTAL_ALIGNMENT_CENTER,span,14,Color("fff2d9"))
			if id == selected:
				var point := left - Vector2(6,-2)
				draw_colored_polygon(PackedVector2Array([point,point+Vector2(-8,-6),point+Vector2(-8,6)]),Color("fff6cd"))
			elif id == game.target:
				draw_circle(left-Vector2(9,-2),4.,Color("fff6cd"),false,2.,true)


# Project each armour piece against the animated helmet. Fade just the
# pieces crossing it, keeping the rest of the guard and its tell opaque.
func _clear_helmet(hero, axes: Basis, finish_age: int) -> void:
	var rig: Skeleton3D = hero._rig
	var head := rig.global_transform * rig.get_bone_global_pose(_helmet_bone).origin
	for part in _foreground:
		var goal := 0.
		if finish_age == 0 and part.is_visible_in_tree():
			var center := part.global_transform * part.get_aabb().get_center()
			var gap := axes * (center - head)
			if gap.z > 0.:
				var offset := Vector2(gap.x, gap.y).length()
				goal = .76 * smoothstep(0., .4, gap.z) * (1. - smoothstep(.26, .74, offset))
		if goal != part.transparency:
			part.transparency = move_toward(part.transparency, goal, .16)


# Project the bodies onto the same stable axes as movement. A brief
# crossover should light the hidden contours without tipping the camera.
func _frame(game, views: Dictionary, camera: Camera3D, finish_age: int) -> void:
	var p: Vector3 = views[HERO].position
	var eye := Vector3(2.6,0,8.5).normalized()
	var right := Vector3.UP.cross(eye)
	var group: bool = game.targets.size()>1
	var offset := Vector3(2.6,6.52,8.5)
	var up := offset.normalized().cross(right)
	if _foreground:
		_clear_helmet(views[HERO],Basis(right,up,offset.normalized()).transposed(),finish_age)
	else:
		var cover := 0.
		for id: StringName in game.targets:
			if not game._live(id):continue
			var gap: Vector3 = views[id].position-p
			var depth := gap.dot(eye)
			var overlap := 1.-smoothstep(.25,1.32,absf(gap.dot(right)))
			if group:
				depth = gap.dot(offset.normalized())
				overlap *= 1.-smoothstep(.36,1.48,absf(gap.dot(up)))
			cover = maxf(cover,overlap*smoothstep(-.22,.37,depth)*(1.-smoothstep(.93,2.8,depth)))
		_cover = lerpf(_cover,cover,.15)
		views[HERO].show_silhouette(_cover,group)
	if not group:
		offset.y = 5.43+5.8*_cover
		up = offset.normalized().cross(right)
	var rect := Rect2(Vector2(p.dot(right),p.dot(up)),Vector2(0,1.8*up.y))
	var anchor := rect.get_center()
	var solo: bool = group and game.alive()==1 and finish_age==0
	for id: StringName in _tells:
		var tell: Tell = _tells[id]
		# A finishing blow can send a large body above the hero. Frame
		# the visible fall until touchdown before closing in on the winner.
		if tell.hp <= 0 and not (game.outcome()==&"win" and views[id].visible):continue
		var feet: Vector3 = views[id].position
		var foot := Vector2(feet.dot(right),feet.dot(up))
		var height := 2.57 if tell.bell or id == &"captain" else 2.26
		if id == &"warden":
			height = 2.77+1.07*float(game.world.node_for(id)==&"crush")
		elif group and not solo and finish_age == 0 and not tell.visible:
			# A launched body may still be selected. Let it leave the shot
			# rather than pulling the camera off the close fight.
			var focus: bool = id == game.target or id == game.manual_target
			var reach := Vector2(4.95,2.02) if focus and not game.push.velocity.has(id) else Vector2(4.28,1.68)
			var mid := foot + Vector2(0,height*up.y*.5)
			foot += (mid-anchor).clamp(-reach,reach) - (mid-anchor)
		rect = rect.expand(foot).expand(foot+Vector2(0,height*up.y))
		if tell.visible:
			var mark := Vector2(tell.position.dot(right),tell.position.dot(up))
			var span := Vector2(1.,absf(eye.dot(up)))*tell.scale.x
			rect = rect.expand(mark-span).expand(mark+span)
	if _echo and _echo.visible:
		var center := Vector2(_echo.position.dot(right),_echo.position.dot(up))
		var span := Vector2(1.,absf(eye.dot(up)))*_echo.scale.x
		rect = rect.expand(center-span).expand(center+span)
	var screen := camera.get_viewport().get_visible_rect().size
	var aspect := screen.x/maxf(screen.y,1.)
	var ideal := maxf(6.5,maxf((rect.size.x+1.9)/(.76*aspect),(rect.size.y+.65)/.63))
	var composition := rect.get_center()
	if group:
		# Leave room for a launch before it happens. Keep extra room for a
		# short beat after a wide attack, then ease back in more slowly.
		ideal = clampf(ideal,7.55 if game.alive()>1 else 6.65,9.45)
		if _size == 0.:_size = ideal
		if ideal > _size+.10:
			_hold_size = 21
			_size = move_toward(_size,ideal,.042)
		elif _hold_size>0:_hold_size -= 1
		else:_size = move_toward(_size,ideal,.022)
		var limit := Vector2(.23*_size*aspect,.17*_size)
		composition = anchor + ((composition-anchor)*(1. if solo else .79)).clamp(-limit,limit)
	else:
		if _size == 0.:_size = ideal
		_size = lerpf(_size,ideal,.19 if ideal > _size else .064)
	var goal := p + right*(composition.x-p.dot(right)) + up*(composition.y-p.dot(up)-.023*_size)
	if game.world.world_step == 0:_center = goal
	if group:
		_center += ((goal-_center)*(.19 if solo else .14)).limit_length(.22 if solo else .15)
		# On the last enemy keep a wall rebound in shot when there is
		# room for both combatants. The player limit below wins if not.
		if solo:
			var headroom := .378*_size
			var low := rect.end.y-headroom
			var high := rect.position.y+headroom
			var y := _center.dot(up)
			if low <= high:_center += up*clampf(clampf(y,low,high)-y,-.075,.075)
		# A dash or a throw can outpace ordinary tracking. Keep the player
		# inside the HUD-safe area even at the fastest legal travel speed.
		var drift := Vector2(_center.dot(right),_center.dot(up))-anchor
		var safe := Vector2(.34*_size*aspect,.295*_size-.9*up.y)
		var spill := drift-drift.clamp(-safe,safe)
		_center -= right*spill.x+up*spill.y
	else:_center = _center.lerp(goal,.19)
	var settle := smoothstep(38,84,finish_age) if game.outcome()==&"win" else smoothstep(13,76,finish_age)
	camera.size = lerpf(_size,5.8,settle)
	var center := _center.lerp(p+Vector3.UP*1.38,settle)
	camera.position = center+offset
	camera.look_at(center)


# The short upper partial announces lock. A lower beating doublet and a
# decaying strike accompany the real landing, even on a clean sidestep.
static func _chime(deep: bool) -> AudioStreamWAV:
	var clip := AudioStreamWAV.new()
	clip.mix_rate = 24000
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	var samples := 22560 if deep else 9600
	var data := PackedByteArray()
	data.resize(samples*2)
	for i in samples:
		var t := float(i)/clip.mix_rate
		var phase := TAU*(234. if deep else 587.)*t
		var voice := sin(phase)+.62*sin(phase*1.009)
		voice += (.66*sin(phase*2.39)+.49*sin(phase*3.04))*exp(-5.*t)
		voice += (.29*sin(phase*4.24)+.40*sin(phase*6.19))*exp(-26.*t)
		var edge := minf(t*650.,1.)*minf((samples-i)*.006,1.)
		var envelope := edge*exp((-4.3 if deep else -9.)*t)
		data.encode_s16(i*2,roundi(3650.*voice*envelope))
	clip.data = data
	return clip

extends MeshInstance3D
## World-space glyphs and spear trails. Draw from committed state; freezing
## the fighter freezes the sampled trail and a reset removes the whole layer.
const Spell=preload("mage_spell.gd")
const Voice=preload("mage_voice.gd")
const UP:=Vector3.UP
const WHITE:=Color("fff8ce")
const CYAN:=Color("62eaff")
const FROST:=Color("ddfbff")
const EMBER:=Color("ffbd46")
const IMPACT:={&"bolt_fire":&"burst_hit",&"bolt_earth":&"land",&"bolt_wind":&"launch",&"bolt_water":&"flick"}
const HEAVY:=[&"stone",&"weight",&"breaker",&"finish",&"weave",&"vault",&"meteor",&"sky_sting"]
const INK:={&"stone":&"earth",&"flare":&"fire",&"flow":&"water",&"gale":&"wind"}
const THRUST:=[&"point",&"pierce",&"flare",&"flow",&"sky_sting"]
const SWEEP:=[&"arc",&"reel",&"gale",&"tide",&"whorl",&"sky_arc",&"sky_spin"]
const DROP:=[&"weight",&"stone",&"breaker",&"meteor"]
const GOLD:=Color("ffcd69")
const BLUE:=Color("4fbdff")
var tones:=Voice.new()
var lines:=ImmediateMesh.new()
var right:=Vector3.RIGHT
var top:=Vector3.UP
var eye:=Vector3.BACK
var points: Array[Vector3]=[]
var axes: Array[Vector3]=[]
var sparks: Array[Dictionary]=[]
var serial:=-1
var _bolt_contact:=-1
var _last_bolt:=Vector3.ZERO
var _air_ink:=CYAN
var _seal_at:=Vector3.ZERO
var _seal_step:=-100
var _landings:={}
var _last_land:=-100
var _last_shatter:=-100
var _time:=-1
var _drawing:=false
var _ward_at:=Vector3.ZERO
var _ward_face:=Vector3.ZERO

func ground_strike(action: StringName) -> bool:
	return action in THRUST or action in SWEEP or action in DROP or action in [&"riposte",&"vault",&"sky_chase"]

func _ready() -> void:
	mesh=lines
	add_child(tones)
	cast_shadow=SHADOW_CASTING_SETTING_OFF
	var paint:=StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo=true
	paint.vertex_color_is_srgb=true
	paint.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.cull_mode=BaseMaterial3D.CULL_DISABLED
	paint.no_depth_test=false
	material_override=paint

func _triangle(a: Vector3,b: Vector3,c: Vector3,ink: Color,alpha: float) -> void:
	if alpha<=0.:return
	if not _drawing:
		lines.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		_drawing=true
	lines.surface_set_color(Color(ink,clampf(alpha,0.,1.)))
	lines.surface_add_vertex(a)
	lines.surface_add_vertex(b)
	lines.surface_add_vertex(c)

func _stroke(a: Vector3,b: Vector3,width: float,color: Color,alpha:=1.,taper:=1.) -> void:
	var tangent:=(b-a).cross(eye).normalized()*width
	_triangle(a-tangent,a+tangent,b+tangent*taper,color,alpha)
	_triangle(a-tangent,b+tangent*taper,b-tangent*taper,color,alpha)

func _circle(p: Vector3,x: Vector3,y: Vector3,r: float,w: float,c: Color,alpha: float,spin:=0.,span:=TAU,n:=48) -> void:
	var last:=p+x*r*cos(spin)+y*r*sin(spin)
	for i in range(1,n+1):
		var t:=spin+span*i/n
		var q:=p+x*r*cos(t)+y*r*sin(t)
		_stroke(last,q,w,c,alpha)
		last=q

func _glyph(p: Vector3,x: Vector3,y: Vector3,r: float,c: Color,alpha: float,spin: float) -> void:
	_circle(p,x,y,r,.013,c,alpha)
	_circle(p,x,y,r*.95,.008,WHITE,alpha*.7)
	for i in 8:
		var a:=spin+TAU*i/8.
		var d:=(x*cos(a)+y*sin(a))*r
		var next:=(x*cos(a+PI*.75)+y*sin(a+PI*.75))*r
		_stroke(p+d*.87,p+next*.87,.009,c,alpha*.73)
		_stroke(p+d*.9,p+d*1.085,.034,WHITE,alpha,.0)
		_circle(p,x,y,r*.79,.017,c,alpha,a+.08,.48,6)
		_stroke(p+d*.74,p+d*.96,.022,c,alpha,.0)

func _star(p: Vector3,r: float,ink: Color,alpha: float) -> void:
	for axis: Vector3 in [top,right]:
		_stroke(p-axis*r,p+axis*r,.016,ink,.7*alpha)
		_stroke(p,p+axis*r,.047,ink,alpha,0.)
		_stroke(p,p-axis*r,.047,ink,alpha,0.)
	_circle(p,right,top,r*.27,.013,WHITE,alpha,0,TAU,10)

func _gem(p: Vector3,r: float,ink: Color,index: int) -> void:
	var a:=top*r*1.22
	var b:=right*r*.79
	var z:=eye*r*.62
	_triangle(p+a,p+b,p+z,ink.lightened(.27),1.)
	_triangle(p-a,p+b,p+z,ink.darkened(.32),1.)
	_triangle(p-a,p-b,p+z,ink,1.)
	_triangle(p+a,p-b,p+z,WHITE,1.)
	_circle(p,right*.83,top*1.22,r*1.22,.009,ink,1.,0.,TAU,4)
	if index==0:_circle(p,right,top,r*1.85,.009,WHITE,.83,_time*.045,PI*1.49,16)

func _orbit(m, pos: Vector3, tip: Vector3, action: StringName, f: int) -> void:
	for i in m.slots.size():
		var phase: float=_time*.037+i*TAU/5.
		var p:=pos+Vector3(.72*cos(phase),1.06+.35*sin(phase*2.)+.048*i,.73*sin(phase))
		var blend:=0.
		if action==&"weave":blend=smoothstep(2,23,f)
		if action==&"infuse" and i==0:blend=smoothstep(1,18,f)
		var c:=Spell.color(m.slots[i])
		var goal: Vector3=tip if action==&"weave" else pos+UP*1.07
		p=p.lerp(goal,blend)
		# New seals start at the actual impact, then curve into the queue.
		var age:=_time-_seal_step
		if age>=0 and age<14 and i==m.slots.size()-1 and _seal_step==m.earned_step:
			var t:=smoothstep(0.,14.,age)
			p=_seal_at.lerp(p,t)+UP*(.83*sin(PI*t))
			_stroke(p,p.lerp(_seal_at,.38),.038,c,1.-t,0.)
		if blend>0.:_stroke(p,goal,.023,c,blend*.95,0.)
		_gem(p,.094+.013*sin(phase),c,i)
	if not m.infused.is_empty():
		var tint:=Spell.color(m.infused)
		_circle(pos+UP*.107,Vector3.RIGHT,Vector3.BACK,.54,.015,tint,.93,_time*.047,PI*1.65)
		_star(tip,.109,tint,.85)
		for i in 4:
			var a:=_time*.066+i*PI*.5
			var foot:=pos+Vector3(.39*cos(a),fposmod(_time*.016+.33*i,1.1),.39*sin(a))
			_stroke(foot,foot+UP*.152,.02,tint,.72,0.)

func strike(point: Vector3,forward: Vector3,action: StringName,first: bool,sounds,m,target:=&"") -> void:
	var ink:=Spell.color(INK.get(action,&""))
	var bolt:=action in IMPACT
	var state: Dictionary=m.victim(target) if not target.is_empty() else {}
	var resist: bool=bolt and state.get("resist_at",-1)==m.g._step
	var shatter: bool=state.get("shattered_at",-1)==m.g._step
	if bolt:ink=Spell.color(StringName(String(action).trim_prefix("bolt_")))
	if action==&"weave":ink=m.form.ink
	var heavy:=action in HEAVY or action==&"flare"
	var floor_hit: bool=action in [&"weight",&"stone",&"breaker",&"finish"] or m.break_step==m.g._step
	var falling: bool=state.get("grounded_until",0)>m.g._step and m.g._airborne(target)
	if falling:floor_hit=false
	var lift:=action in [&"riposte",&"ascend",&"vault",&"sky_chase"]
	if lift:ink=Color("6ddaff")
	if action==&"whorl":ink=BLUE
	if m.break_step==m.g._step:ink=Color("ffc451")
	sparks.append({"p":point,"forward":forward,"born":m.g._step,"ink":ink,"action":action,
		"power":1.62 if heavy else (1.23 if bolt or lift else .78),
		"resist":resist,"shatter":shatter,"center":m.g.pos(target) if shatter else point,
		"lift":lift,"floor":floor_hit,"bolt":bolt,"finish":action==&"finish","tail":_last_bolt})
	# A sweep can break ice on a later victim, after its first audio accent.
	if shatter and _last_shatter!=m.g._step:
		_last_shatter=m.g._step
		tones.play(&"shatter")
	if not first:return
	if bolt:_bolt_contact=m.g._last_action
	if action==&"finish":sounds.play(&"slam")
	elif action==&"weave":sounds.play(&"final")
	elif ground_strike(action):tones.contact(action,sounds)
	elif bolt:
		if resist:sounds.play(&"guard")
		elif action==&"bolt_earth" and falling:sounds.play(&"flick")
		else:sounds.play(IMPACT[action])
		if action==&"bolt_water" and state.get("ice_until",0)>m.g._step:tones.play(&"ice")
	else:sounds.play(&"hit_heavy" if heavy else &"hit")
	if m.earned_step==m.g._step:
		_seal_at=point
		_seal_step=m.g._step
		tones.play(m.slots.back())

func _hit(row: Dictionary,age: int) -> void:
	var u:=age/15.
	var p: Vector3=row.p
	var side: Vector3=row.forward.cross(UP)
	var c: Color=row.ink
	if row.lift and row.action!=&"riposte":
		var axis: Vector3=(row.forward*.65+UP).normalized()
		var edge:=p+axis*(.48+1.16*u)
		_stroke(p-axis*.38,edge,.117*(1.-u),c,1.-u,0.)
		_stroke(p-axis*.42,edge,.048*(1.-u),WHITE,1.-u,0.)
	if row.floor:
		var at:=Vector3(p.x,.064,p.z)
		var t:=smoothstep(0.,1.,u)
		var r:float=(.14+sqrt(t)*.93)*row.power
		_circle(at,side,row.forward,r,.042*(1.-u),c,.94*(1.-u))
		_circle(at,side,row.forward,r*.74,.022,WHITE,.74*(1.-u))
		for j in 8:
			var v:Vector3=side*cos(j*PI*.25)+row.forward*sin(j*PI*.25)
			_stroke(at+v*r*.69,at+v*r*1.29+UP*(.06+.22*sin(PI*t)),.061,c,1.-t,0.)
		if row.finish:
			_stroke(at+UP*(3.68-u*2.),at,.18*(1.-u),CYAN,1.-u,.1)
			_stroke(at+UP*(3.18-u*2.),at,.063*(1.-u),WHITE,1.-u,.2)
	if row.bolt:
		if age<6:_stroke(p,row.tail,.084,c,1.-age/6.,0.)
		if row.resist:
			var shield:=p+eye*.15
			_circle(shield,right,top,.34+.26*u,.033,WHITE,1.-u,0.,TAU,6)
			_circle(shield,right,top,.29+.26*u,.014,c,1.-u,0.,TAU,6)
		else:_star(p,.43*(1.-u),c,1.-u)
	if row.shatter:_shatter(row.center,u)
	if ground_strike(row.action):
		_pole_hit(row,age)
		return
	for j in (5 if row.bolt else 12):
		var d: Vector3=(row.forward*(.42+.51*cos(j*1.6))+side*sin(j*1.97)+UP*cos(j*2.23)).normalized()
		if row.lift:d=(d+UP*.89).normalized()
		var dist: float=(1.-pow(1.-u,2.))*row.power*(.57+.65*fposmod(j*.24,1.))
		var end:=p+d*dist-UP*u*u*.57
		_stroke(end,end-d*.42*(1.-u),.033,c if j%3 else WHITE,1.-u,0.)
	if u<.5:_star(p,.27*row.power*(1.-u),WHITE,1.-2.*u)

func _pole_hit(row: Dictionary,age: int) -> void:
	# Keep the bright core at the actual point of contact. Chips travel in
	# the direction of that cut, and settle before the next light connects.
	var key: StringName=row.action
	var counter:=key in [&"riposte",&"whorl",&"vault",&"sky_chase"]
	var strong:=counter or key in [&"flare",&"stone",&"breaker",&"sky_sting",&"meteor"]
	var t:=age/(14. if strong else 9.)
	if t>=1.:return
	var p: Vector3=row.p
	var c: Color=row.ink
	var face: Vector3=row.forward
	var side:=face.cross(UP)
	var axis:=face
	var size:=1. if strong else .65
	var fade:=1.-t
	var reach:=1.-fade*fade
	if key in SWEEP:
		var sense:=1. if key in [&"reel",&"whorl",&"sky_spin"] else -1.
		axis=(face*.62+side*sense+UP*(.51 if counter else .12)).normalized()
	elif key in DROP:
		axis=(face*.25-UP).normalized()
	elif key in [&"riposte",&"vault",&"sky_chase"]:
		axis=(face*.48-side*.37+UP).normalized()
	var normal:=axis.cross(eye).normalized()
	var hot:=GOLD if counter or key in DROP else WHITE
	# Orthographic depth bias. Leave the projection exactly over the
	# contact, but clear the near gauntlet even on a horizontal swing.
	var core:=p+eye*.75
	var beam:=axis*size
	# Strong contact starts at full contrast even under Hit Stop.
	if t<.55:
		var flash:=1.-t/.55
		var span:=.25+.34*flash
		_stroke(core,core-beam*(span+.18),.085*size,c,flash,0.)
		_stroke(core,core+beam*(span+.18),.107*size,c,flash,0.)
		_stroke(core,core-beam*span,.057*size,WHITE,flash,0.)
		_stroke(core,core+beam*span,.065*size,WHITE,flash,0.)
		for signum: float in [-1.,1.]:
			_stroke(core,core+normal*size*.35*signum,.047*size,hot,flash,0.)
	if key in THRUST:
		# A pressure ring normal to the shaft expands on the near side.
		var r: float=(.09+.47*reach)*size
		_circle(core-face*.055,side,UP,r,.025*fade,c,fade,reach*2.,TAU,22)
		if key==&"flare":
			_circle(core-face*.19,side,UP,r*1.15,.015*fade,GOLD,fade,-reach*3.,4.8,19)
	if counter:
		var root:=core-axis*(.53-.5*reach)
		var head:=core+axis*(.35+1.33*reach)
		_stroke(root,head,.09*fade,c,fade,0.)
		_stroke(root,head,.032*fade,WHITE,fade,0.)
	for j in (9 if strong else 5):
		var spread: float=.39+.72*fposmod(j*.62,1.)
		var d:=(axis*(.56+.72*sin(j*2.1))+normal*cos(j*1.37)+eye*.27).normalized()
		var end:=core+d*size*spread*(.28+reach)-UP*.32*t*t
		_stroke(end,end-d*size*.39*fade,.029*size,hot if j%3==0 else c,fade,0.)

func _shard(a: Vector3,b: Vector3,w: float,c: Color,alpha: float) -> void:
	var side:=(b-a).cross(eye).normalized()*w
	var left:=a.lerp(b,.33)-side
	var edge:=a.lerp(b,.46)+side
	_triangle(a,left,b,c,alpha)
	_triangle(a,edge,b,c.lightened(.48),alpha)
	_triangle(a,left,edge,c.darkened(.35),alpha*.67)
	_stroke(left,b,w*.13,c.lightened(.85),alpha,.0)

func _shatter(p: Vector3,u: float) -> void:
	# The shards leave the shell at the actual thrust, not at bolt impact.
	for i in 18:
		var d:=Vector3(sin(i*2.4),0,cos(i*2.4))
		var v:=fposmod(.613*i,1.)
		var center:=p+d*(.47+u*(.82+v))+UP*(.38+v+u*(1.24+v)-2.6*u*u)
		var axis:=(right*sin(i+u*6.)+top*cos(i+u*6.))*(.08+v*.16)*(1.-u*.67)
		_shard(center-axis,center+axis,.042+v*.049,CYAN,1.-u*u)

func _ice(p: Vector3,age: int,left: int) -> void:
	var c:=Spell.color(&"water")
	var fade:=smoothstep(0,6,left)
	var grow:=.32+.68*smoothstep(0,6,age)
	var crown:=p+(UP*2.05+Vector3(.13,0,-.12))*grow
	# The solid silhouette stays visible through the front facets.
	for i in 8:
		var d:=Vector3.RIGHT.rotated(UP,i*PI*.25)
		var next:=d.rotated(UP,PI*.25)
		var foot:=p+d*.55
		var shoulder:=p+d*.81+UP*(1.37+.14*cos(i*PI*.75))*grow
		var end:=p+next*.81+UP*(1.37+.14*cos((i+1)*PI*.75))*grow
		var shine:=pow(maxf(0.,cos(i*1.3-age*.14)),6.)
		_triangle(foot,p+next*.55,end,c,fade*.22)
		_triangle(foot,shoulder,end,CYAN,fade*(.10+.17*shine))
		_triangle(crown,shoulder,end,c.lightened(.26),fade*(.21+.13*shine))
		_stroke(foot,shoulder,.011,FROST,fade*(.49+.46*shine))
		_stroke(shoulder,crown,.012,CYAN,fade*.91)
		_stroke(shoulder,end,.009,FROST,fade*.47)
		var tip:=p+d*(.82+.15*sin(4.*i))+UP*(.64+.34*cos(i*1.8))*grow
		_shard(foot,tip,.104,c,fade*.93)
		if shine>.65:_star(shoulder,.106,FROST,fade*shine)

func _fire(p: Vector3,forward: Vector3,u: float,scale: float) -> void:
	var side:=forward.cross(UP)
	var c:=Spell.color(&"fire")
	var center:=p+UP*.82-forward*.29
	var r:=.42+.38*sqrt(u)
	_circle(center,side,UP,r,.044,c,(1.-u)*scale,u*4.,5.2,24)
	for i in 12:
		var dir:=(side*cos(i*2.4)+UP*sin(i*2.4))
		var t:=fposmod(i*.47+u*1.28,1.)
		var spark:=center+dir*(.44+.38*t)-forward*(.08+t*.73)*scale+UP*.23*t*t
		var trail:=(forward-dir*.22)*(.47+.31*cos(i*1.19))*scale
		_stroke(spark,spark-trail,.052,c,(1.-u)*.87,0.)
		_stroke(spark,spark-trail*.76,.023,EMBER,1.-u,0.)
		var mote:=spark+dir*(.13+.2*t)-UP*(.39*t*t)
		_shard(mote,mote+forward*.083,.022,EMBER,1.-u)

func _slam(g,id: StringName,state: Dictionary,sounds) -> void:
	var p: Vector3=g.pos(id)
	var c:=Spell.color(&"wind" if state.wind_slam else &"earth")
	var fall:=smoothstep(0,8,_time-state.chaser_at)
	if fall<1.:
		for i in 7:
			var d:=Vector3(cos(i*2.4),0,sin(i*2.4))
			var q:=p+d*.55+UP*(.14+1.54*(1.-fall))
			_stroke(q,q+UP*.73,.058,c,1.-fall,0.)
	# A descending pursuit strikes several ticks before the body lands.
	# Use the physics contact as the origin so the cracks never slide.
	if g._airborne(id):return
	var landing: Dictionary=_landings.get(id,{})
	if landing.get("step",-1)<state.chaser_at:
		landing={"step":_time,"point":Vector3(p.x,.061,p.z)}
		_landings[id]=landing
		if _time==g._step and _time>state.chaser_at and _time-_last_land>4:
			_last_land=_time
			sounds.play(&"land")
	var age: int=_time-landing.step
	var floor_at: Vector3=landing.point
	var wave:=smoothstep(0,16,age)
	if state.wind_slam:
		# The two leaves of the vortex spread across the deck on contact.
		if wave<1.:
			for j in 2:
				var arc:=floor_at+UP*(.04+.17*wave*j)
				_circle(arc,Vector3.RIGHT,Vector3.BACK,.39+sqrt(wave)*(1.47-.38*j),
						.057-.036*wave,c,1.-wave,PI*j+wave*3.,2.85,30)
			_helix(floor_at,floor_at+UP*(.55+.43*wave),Vector3.RIGHT,Vector3.BACK,1.04+.34*wave,age*.42,.72*(1.-wave))
		return
	var fade:=smoothstep(0,10,state.grounded_until-_time)
	for i in 9:
		var d:=Vector3(cos(i*2.4),0,sin(i*2.4))
		var r:=(1.09+.54*fposmod(i*.61,1.))*smoothstep(0,8,age)
		var mid:=floor_at+d*r*.64+d.cross(UP)*.12
		var tip:=floor_at+d*r
		_stroke(floor_at+d*.32,mid,.034,c,fade)
		_stroke(mid,tip,.034,c,fade,.0)
		_stroke(mid,mid+d.rotated(UP,-1.)*r*.23,.019,EMBER,fade,.0)
		if wave<1.:
			var rock:=floor_at.lerp(tip,.64+.36*wave)+UP*sin(PI*wave)*(.17+.24*r)
			_shard(rock,rock+d*.19+UP*.21,.11,Color("ad6130"),1.-wave*wave)
	if wave<1.:
		_circle(floor_at,Vector3.RIGHT,Vector3.BACK,.37+sqrt(wave)*1.18,.031,c,1.-wave,0.,TAU,12)

func _helix(a: Vector3,b: Vector3,x: Vector3,y: Vector3,r: float,spin: float,alpha: float) -> void:
	var prev:=a
	var edge:=Vector3.ZERO
	var c:=Spell.color(&"wind")
	for i in 49:
		var u:=i/48.
		var t:=spin+u*TAU*1.58
		var d:=x*cos(t)+y*sin(t)
		var radius:=r*(.46+.54*u)
		var q:=a.lerp(b,u)+d*radius
		# Join both edges of the ribbon at the same tangent, even behind a knee.
		var tangent:=b-a+d*r*.54+(y*cos(t)-x*sin(t))*radius*TAU*1.58
		var w:=tangent.cross(eye).normalized()*.052*sin(PI*u)
		if i>0:
			_triangle(prev-edge,prev+edge,q+w,c,alpha*.87)
			_triangle(prev-edge,q+w,q-w,c,alpha*.87)
			_stroke(prev,q,.014*sin(PI*u),FROST,alpha)
		prev=q
		edge=w

func _airborne(g,sounds,tip: Vector3,forward: Vector3) -> void:
	var air=g.mage.air
	var p: Vector3=g.pos(g.HERO)
	var f: int=g.frame
	var key: StringName=g.action
	var across:=forward.cross(UP)
	if not air.shot.is_empty():
		var head: Vector3=air.shot.head
		var origin: Vector3=air.shot.origin
		var color:=Spell.color(air.shot.rune)
		_air_ink=color
		var tail:=head.lerp(origin,.89)
		_last_bolt=tail
		_stroke(head,tail,.114,color,.83,.0)
		_stroke(head,tail,.043,WHITE,.96,.0)
		_gem(head,.17,color,0)
		_glyph(origin,right,top,.23+.017*(_time-air.fired),color,.71,_time*.17)
		if air.fired==_time:tones.play(air.shot.rune,1.33)
	if key==&"vault" and f>=5 and f<19:
		var t:=smoothstep(5.,19.,f)
		var at:=p+forward*1.45
		_circle(at+UP*.04,forward,across,.36+.83*t,.036,CYAN,1.-t,0.)
		for i in 5:
			var q:=at+across*(i-2)*.19+UP*(.08+.43*t)
			_stroke(q,q+(UP+forward*.3)*(.82+.78*sin(i+.7))*t,.041,CYAN,1.-t)
	if key==&"sky_chase" and f<12:
		for signum: float in [-1.,1.]:
			var q:=p-forward*.15+across*.24*signum+UP*.48
			_stroke(q,q-forward*.75-UP*minf(p.y,1.06),.067,CYAN,sin(PI*f/12.))
	if key==&"sky_sting" and f>=6 and f<=14:
		var q:=smoothstep(6.,15.,f)
		_circle(tip-forward*.41,across,UP,.12+.44*q,.031,GOLD,1.-q,_time*.3)
	if key==&"meteor" and f<20:
		var strength:=sin(PI*minf(1.,f/20.))
		_star(tip,.32,CYAN,strength)
		if f>=9:
			for j in 4:
				var q:=p-forward*.37+UP*.55+Vector3(cos(j*2.4),0,sin(j*2.4))*.37
				_stroke(q,q+UP*(1.2+.49*cos(j*3.))-forward*.42,.026,CYAN,strength*.65,0.)
			_stroke(tip,tip+UP*.78-forward*.33,.043,WHITE,strength,0.)
	var age: int=_time-air.floor_hit
	if age>=0 and age<15:
		var at: Vector3=air.floor_pos+UP*.07
		var u:=age/15.
		if not air.wall_normal.is_zero_approx():
			var n: Vector3=air.wall_normal
			var side:=n.cross(UP)
			var center:=at+UP*.78-n*.27
			var width:=.73+.49*u
			_glyph(center,side,UP,width,EMBER,1.-u,.26*u)
			for j in 8:
				var angle:=j*PI*.25
				var dir:=side*cos(angle)+UP*sin(angle)
				var shard:=center+dir*(.29+u)+n*u*(1.33+.54*sin(j*1.7))
				_stroke(shard,shard-n*.43,.04,EMBER,1.-u,0.)
			if age==0:sounds.play(&"burst_hit")
			return
		_circle(at,Vector3.RIGHT,Vector3.BACK,.43+u*1.33,.059,GOLD,1.-u,0.)
		for i in 10:
			var ray:=Vector3(cos(i*2.4),0.,sin(i*2.4))
			var chip:=at+ray*(.51+u*.71)+UP*(.6+.42*cos(i))*sin(PI*u)
			_shard(chip,chip+ray*.1+UP*.16,.064,GOLD,1.-u)
		if age==0:sounds.play(&"land")

func _chasers(g,sounds) -> void:
	# Each victim owns its own timer across action cancels and hit stop.
	for id: StringName in g.targets:
		if not g._live(id):continue
		var state: Dictionary=g.mage.victim(id)
		var p: Vector3=g.pos(id)
		var age: int=_time-state.chaser_at
		if state.ice_until>_time:_ice(p,age,state.ice_until-_time)
		if state.fire_until>_time:
			var span: int=state.fire_until-state.chaser_at
			_fire(p,state.chaser_dir,age/float(span),.45 if state.resist_at==state.chaser_at else 1.)
		if state.grounded_until>_time:_slam(g,id,state,sounds)
		if state.wind_until>_time:
			var lift:=smoothstep(0,11,age)
			var fade:=smoothstep(0,17,state.wind_until-_time)
			var foot:=p-UP*minf(p.y,1.43)
			_helix(foot,p+UP*(.45+.89*lift),Vector3.RIGHT,Vector3.BACK,.87,-age*.37,fade)
			_circle(foot+UP*.07,Vector3.RIGHT,Vector3.BACK,.63,.024,Spell.color(&"wind"),fade,-age*.24,4.8,24)

# Anchor the short release seal to the open hand, even if the shot already
# hit in melee range. The seal expands only after the arm straightens.
func _palm(palm: Vector3,forward: Vector3,age: int,ink: Color) -> void:
	if age<0 or age>11:return
	var drive:=smoothstep(1.,4.,age)
	var burst:=smoothstep(3.,10.,age)
	var fade:=1.-smoothstep(5.,11.,age)
	var center:=palm+forward*(.104+.15*burst)
	# Maintain a readable ellipse on both sides of the duel. A world-space
	# disc perpendicular to the launch can disappear edge-on to this camera.
	var axis:=right*.59
	var radius:=.066+.106*drive+.166*burst
	_circle(center,axis,top,radius,.032,ink,fade,0.,TAU,20)
	_circle(center,axis,top,radius*.84,.011,WHITE,fade,0.,TAU,20)
	_star(palm+forward*.077,.119+.105*drive,ink,fade)
	for j in 4:
		var a:=age*.158+j*PI*.5
		var ray:=axis*cos(a)+top*sin(a)
		var at:=center+ray*radius
		_stroke(at,at+ray*.112+forward*(.13+.16*burst),.027,ink,drive*fade,0.)

func _bolt(g,track: CDBehaviorTrack,f: int,palm: Vector3,forward: Vector3) -> void:
	var tint:=Spell.color(g.mage._attuned)
	_palm(palm,forward,f,tint)
	if f>=track.end_frame or _bolt_contact==g._last_action:return
	var region: CDAttackRegion=track.regions[0]
	var t:=float(maxi(1,f-track.start_frame+1))/(track.end_frame-track.start_frame)
	var center: Vector3=g.space.bodies[g.HERO].transform*region.local_center(t)
	var side:=forward.cross(UP)
	# Form above the guiding palm. The first active frame already uses
	# the exact swept region, even for a target at point-blank range.
	var origin:=palm+UP*.11+forward*.114
	var fly:=smoothstep(-.5,track.start_frame,f)
	var head:=origin.lerp(center,fly)+UP*.22*sin(PI*fly)
	if f==0:_last_bolt=origin
	var tail:=_last_bolt.lerp(origin,.19)
	_stroke(head,tail,.102,tint,.79,.0)
	_stroke(head,tail,.034,WHITE,.92,.0)
	match g.mage._attuned:
		&"fire":
			_star(head,.23,EMBER,1.)
			for i in 5:
				var d:=side*cos(i*2.4)+UP*sin(i*2.4)
				_stroke(head+d*.105,tail+d*.18-forward*(.12+.12*cos(i+f)),.047,tint,.94,0.)
		&"water":
			for i: int in [-1,0,1]:
				var q:=head+UP*.14*i
				_shard(q-forward*.38,q+forward*(.33-.24*absf(i)),.106,tint,1.)
		&"earth":
			_gem(head,.19,tint,2)
			_circle(head,right,top,.29,.025,tint,.97,PI*.25,TAU,4)
		&"wind":
			_helix(tail-forward*.22,head+forward*.22,side,UP,.26,-f*.62,1.)
			_gem(head,.112,tint,2)
	_last_bolt=head

func _swipe(g,tip: Vector3,axis: Vector3,ink: Color,track: CDBehaviorTrack) -> void:
	var key: StringName=g.action
	var stab:=key in THRUST
	var counter:=key in [&"riposte",&"whorl",&"vault",&"sky_chase",&"sky_spin"]
	var life:=4 if stab else (8 if counter else 7)
	if not g._frozen:
		if serial!=g._last_action:
			points.clear()
			axes.clear()
			serial=g._last_action
		var moving: bool=track and g.frame>=track.start_frame-(4 if stab else 6) and g.frame<track.end_frame+(0 if stab else 2)
		if moving:
			points.append(tip)
			axes.append(axis)
		if points.size()>life or (not moving and not points.is_empty()):
			points.pop_front()
			axes.pop_front()
	if ground_strike(key):
		if counter:ink=BLUE if key==&"whorl" else CYAN
		_pole_trail(stab,counter,ink,life)
		return
	for i in range(1,points.size()):
		var u:=float(i)/points.size()
		var p:=points[i-1]
		var q:=points[i]
		var h: Vector3=g.pos(g.HERO)+UP
		_stroke(p,q,.043*u,ink,.85*u)
		_stroke(p,q,.013*u,WHITE,u)
		_triangle(p,q,q.lerp(h,.225),ink,.32*u)
		_triangle(p,p.lerp(h,.225),q.lerp(h,.225),ink,.32*u)

func _pole_trail(stab: bool,counter: bool,ink: Color,life: int) -> void:
	# Use each sample's own shaft rather than hinging the entire fan
	# on the player's latest position during a retreat or sidestep.
	if points.size()<2:return
	var strength:=minf(1.,points.size()/float(life))
	var p:=points[0]
	var root:=p
	for i in range(1,points.size()):
		if stab:
			var u:=float(i)/points.size()*strength
			var edge:=points[i]
			_stroke(p,edge,.049*u,ink,u,1.35)
			_stroke(p,edge,.016*u,WHITE,u,1.35)
			p=edge
			continue
		var before:=points[maxi(0,i-2)]
		var after:=points[mini(points.size()-1,i+1)]
		for j in range(1,4):
			var t:=j/3.
			var u: float=(i-1.+t)/(points.size()-1.)
			var q:=points[i-1].cubic_interpolate(points[i],before,after,t)
			var normal:=axes[i-1].lerp(axes[i],t).normalized()
			var width: float=(.51 if counter else .35)*sqrt(u)*strength
			var inner:=q-normal*width
			var opacity:=strength*u
			_triangle(p,q,inner,ink,.36*opacity)
			_triangle(p,inner,root,ink,.36*opacity)
			_stroke(p,q,.043*opacity,ink,.96*opacity)
			_stroke(p,q,.014*opacity,WHITE,opacity)
			if counter:_stroke(root,inner,.012*opacity,FROST,.85*opacity)
			root=inner
			p=q

func _counter(g,pos: Vector3,tip: Vector3) -> void:
	var since: int=_time-g.mage.perfect_step
	if since>=0 and since<11:
		if since==0:
			_ward_face=g.face
			_ward_at=pos+_ward_face*.52+UP*1.03
			for e: Dictionary in g.report.events:
				if e.kind==&"block" and e.actor==g.HERO:
					_ward_at=e.get("surface_point",_ward_at)
					break
		# The fist is brushed aside. Keep both broken halves of the ward
		# at the contact even if the player has already pressed X.
		var side:=_ward_face.cross(UP)
		var t:=since/11.
		for i in 2:
			var s:=1.-2.*i
			var center:=_ward_at+_ward_face*t*.22+side*s*t*.55+UP*.44*t
			_circle(center,side,UP,.51+t*.29,.033,CYAN,1.-t,i*PI-1.41,2.82,20)
			_circle(center,side,UP,.48+t*.29,.011,WHITE,1.-t,i*PI-1.41,2.82,20)
			var flare:=center+side*.19*s+UP*(.24+.75*t)
			_stroke(flare,flare.lerp(_ward_at,.43),.037,GOLD,1.-t,0.)
		if g.action==&"ward":_star(tip,.18*(1.-t),GOLD,1.-t)
	var evade: int=_time-g.mage.precise_step
	if evade>=0 and evade<12 and g.action==&"dodge":
		var t:=evade/12.
		var side: Vector3=g.evade_heading.cross(UP)
		for i in 3:
			var p: Vector3=pos+UP*(.16+.35*i)+side*(i-1.)*.27-g.evade_heading*.25
			var tail: Vector3=p-g.evade_heading*(.38+sqrt(t)*(1.57-.31*i))
			_stroke(p,tail,.047,BLUE,1.-t*t,0.)
			_stroke(p,tail,.018,WHITE,1.-t*t,0.)

func _spell(m,center: Vector3,f: int) -> void:
	var c: Color=m.form.ink
	var wave:=smoothstep(22,33,f)
	var fade:=1.-smoothstep(36,59,f)
	var r: float=(.51+wave*(m.form.radius*.85-.51))*smoothstep(0,10,f)
	_glyph(center,Vector3.RIGHT,Vector3.BACK,r,c,fade,.034*f)
	if f<22:return
	for j in 5:
		var a:=TAU*j/5.+.05*f
		var radial:=Vector3(sin(a),0,cos(a))
		var p:=center+radial*r*.81
		var q:=p+UP*(.18+2.43*wave)*fade
		var tint: Color=Spell.INKS[j%4] if m.form.mask==15 else c
		# Foreground spokes yield to the contact silhouettes. Hold the
		# release flash at the perimeter so the incoming fist stays readable.
		var front:=smoothstep(-.15,.46,radial.dot(eye))
		var reveal:=1.-.81*front
		_stroke(p,q,.095,tint,.67*fade*reveal,.0)
		_stroke(p,q,.024,WHITE,.89*fade*reveal,.21)
		_gem(q,.117*fade*(1.-.47*front),tint,2)
		_circle(center+UP*(.11+wave*.77),Vector3.RIGHT,Vector3.BACK,r*.88,.03,tint,fade,a,.89,14)
	if f in range(30,44):
		var ring:=smoothstep(29,44,f)
		_circle(center+UP*.074,Vector3.RIGHT,Vector3.BACK,.65+ring*3.15,.067,WHITE,1.-ring)

func render(g,view,camera: Camera3D,sounds,finish_age: int) -> void:
	if DisplayServer.get_name()=="headless":return
	var m=g.mage
	var action: StringName=g.action
	var f: int=g.frame+finish_age
	var p: Vector3=g.pos(g.HERO)
	var forward: Vector3=g.face
	var side:=forward.cross(UP)
	var tip: Vector3=view.sword_edge()
	var track: CDBehaviorTrack=g.config.graph.node_for(action).definition.attack_for(action)
	var ink:=Spell.color(INK.get(action,m.infused))
	right=camera.global_basis.x
	top=camera.global_basis.y
	eye=camera.global_basis.z
	_time=g._step+finish_age
	lines.clear_surfaces()
	_drawing=false
	var aura:=Spell.color(m.infused)
	aura.a=0. if m.infused.is_empty() else .74
	view.mage.surface.set_shader_parameter("rune",aura)
	if finish_age<28:
		_orbit(m,p,tip,action,f)
		_airborne(g,sounds,tip,forward)
		if not String(action).begins_with("bolt_") and action!=&"weave":
			_swipe(g,tip,view.mage.blade_axis(),ink,track)
		if action==&"ward" and f<15 and not m.ward_spent:
			_glyph(p+UP*1.03+forward*.54,side,UP,.64*smoothstep(-1,3,f),CYAN,1.-smoothstep(10,15,f),.11*f)
		_counter(g,p,tip)
		if action==&"infuse" and f<29:
			var color:=Spell.color(m._attuned)
			_glyph(p+UP*.056,Vector3.RIGHT,Vector3.BACK,.78,color,sin(PI*f/29.),f*.09)
			_circle(p+UP*f*.065,Vector3.RIGHT,Vector3.BACK,.54,.018,color,.78)
		if action==&"weave":_spell(m,p+UP*.081,f)
		if action==&"finish":
			var wave:=smoothstep(0,19,f)
			_glyph(p+UP*.071+forward*.84,Vector3.RIGHT,Vector3.BACK,1.27*wave,WHITE,1.-smoothstep(24,42,f),-.086*f)
			if f>17 and f<37:
				var strike: Vector3=p+forward*1.4
				_stroke(strike,strike+UP*3.3,.142,CYAN,sin(PI*(f-17.)/20.),.0)
		if track and String(action).begins_with("bolt_"):
			_bolt(g,track,f,view.mage.palm(),forward)
		elif view.mage.release_age<12:
			_palm(view.mage.palm(),forward,view.mage.release_age,_air_ink)
		if track and action in INK and f>=track.start_frame-7 and f<track.end_frame+5:
			var t:=smoothstep(track.start_frame-7,track.end_frame+5,f)
			_star(tip,.27,ink,sin(PI*t))
			if action==&"flare":
				var shaft: Vector3=view.mage.blade_axis()
				var across:=shaft.cross(UP).normalized()
				for j in 3:
					var center:=tip-shaft*(.12+.36*j)*(1.-t)
					_circle(center,across,across.cross(shaft),.16+.051*j,.021,ink,sin(PI*t),f*.3+j,5.,18)
			elif action==&"gale":
				_circle(p+UP*(.74+.41*t),Vector3.RIGHT,Vector3.BACK,1.35,.028,ink,sin(PI*t)*.77,t*TAU,3.2)
	if m.field_end>_time and m.field.mask in [2,3,4,5,6,11,14,15] and action!=&"weave":
		var at: Vector3=p if m.field.mask==14 else m.field_center
		_circle(at+UP*.065,Vector3.RIGHT,Vector3.BACK,m.field.radius,.017,m.field.ink,.66)
	_chasers(g,sounds)
	for i in range(sparks.size()-1,-1,-1):
		var age: int=_time-sparks[i].born
		if age>14:sparks.remove_at(i)
		else:_hit(sparks[i],age)
	if _drawing:lines.surface_end()
	if finish_age>0 or g._frozen:return
	if m.perfect_step==_time:tones.play(&"perfect")
	elif m.precise_step==_time:tones.play(&"perfect",.74)
	if m.break_step==_time:tones.play(&"earth",.72)
	if f==0:
		if action==&"dodge":sounds.play(&"slip")
		if action in [&"weave",&"infuse",&"finish"]:tones.play(action)
		if String(action).begins_with("bolt_"):tones.play(m._attuned,1.48)
	if action==&"weave" and f in [3,7,11,15,19] and m.slots.size()==5:
		tones.play(m.slots[(f-3)>>2],.8+.029*f)
	if m.formed_step==_time:tones.play(action,1.5)
	if track and f==track.start_frame-4 and action!=&"weave":
		if action==&"point":sounds.play(&"flick")
		elif action==&"whorl":sounds.play(&"sweep")
		elif action in THRUST:sounds.play(&"thrust")
		else:sounds.play(&"cut_heavy" if action in HEAVY else &"cut")

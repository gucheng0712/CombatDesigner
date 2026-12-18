@tool
extends "assassin_model.gd"
## A separate, original polearm rig. Uses the solid mesh and two-bone IK
## helpers shared by the segmented characters. All pose inputs are seekable.
const BLUE := Color("2350ae")
const NIGHT := Color("112347")
const HAIR := Color("222450")
const MILK := Color("fff1d1")
const GOLD := Color("ffbf50")
const STAR := Color("4feeff")
const SKIN := Color("ffbc96")
const IMPACT := {&"point":6,&"arc":7,&"flare":15,&"reel":6,&"gale":7,&"weight":12,&"tide":8,&"flow":8,
	&"stone":14,&"breaker":17,&"pierce":9,&"riposte":5,&"whorl":9,&"ascend":9,&"finish":25,&"pursue":9}
const TIP := 1.535
var contact_distance := INF
var contact_height := 0.
var _toe_clearance := 0.
var step_direction := Vector2.ZERO
var guard_age := 100
var deflected := false
var hit_age := 100
var hit_push := Vector3.ZERO
var _cast_start: Dictionary = {}
var _last_grip := Vector3.ZERO
var release_age := 100
var _ponytail: MeshInstance3D
var _panels: Array[MeshInstance3D] = []
var _spear := Node3D.new()
var _hairpin: MeshInstance3D
var _core: MeshInstance3D

func build() -> void:
	surface.shader=preload("mage.gdshader")
	add_child(rig)
	torso=_part(rig,&"m_coat",[
		[Vector3(0,.052,0),Vector3(.447,.107,.352),NIGHT,.081],
		[Vector3(0,.085,0),Vector3(.452,.038,.364),GOLD,.018],
		[Vector3(0,.33,0),Vector3(.495,.143,.363),BLUE,.066],
		[Vector3(0,.419,0),Vector3(.42,.111,.37),MILK,.055],
		[Vector3(0,.365,-.185),Vector3(.113,.127,.052),GOLD,.02],
		[Vector3(0,.365,-.22),Vector3(.062,.09,.036),STAR,.016]],
		[Vector4(-.12,.268,.204,.026),Vector4(.06,.192,.165,0),Vector4(.32,.244,.177,0)], MILK)
	var sash:=_part(torso,&"m_sash",[[Vector3.ZERO,Vector3(.112,.346,.045),BLUE,.016],
		[Vector3(.042,0,0),Vector3(.024,.346,.048),GOLD,.01]])
	sash.position=Vector3(-.028,.195,-.169)
	sash.rotation.z=-.49
	hood=_part(rig,&"m_head",[],[Vector4(-.232,.07,.109,-.069),Vector4(-.173,.213,.22,-.047),
		Vector4(-.033,.286,.266,-.035),Vector4(.146,.26,.243,0),Vector4(.24,.085,.145,0)],SKIN,16)
	_part(hood,&"m_cut",[],[Vector4(-.214,.24,.132,.131),Vector4(-.12,.31,.174,.13),
		Vector4(.029,.327,.272,.066),Vector4(.148,.317,.318,.01),Vector4(.247,.258,.266,.018),
		Vector4(.316,.149,.17,.016),Vector4(.331,.006,.012,.024)],HAIR,18)
	_hairpin=_part(hood,&"m_pin",[[Vector3.ZERO,Vector3(.19,.17,.21),GOLD,.048],
		[Vector3(0,.023,.025),Vector3(.209,.074,.213),STAR,.032]])
	_hairpin.position=Vector3(0,.26,.229)
	_ponytail=_part(_hairpin,&"m_hair",[],[Vector4(0,.072,.068,0),Vector4(.123,.145,.122,.06),
		Vector4(.31,.148,.087,.17),Vector4(.52,.119,.068,.185),Vector4(.737,.054,.056,.11),
		Vector4(.82,.006,.003,0)],HAIR)
	var diadem:=_part(hood,&"m_crown",[[Vector3.ZERO,Vector3(.107,.107,.044),GOLD,.01],
		[Vector3(0,0,-.024),Vector3(.064,.064,.046),STAR,.01]])
	diadem.position=Vector3(0,.13,-.307)
	diadem.rotation.z=PI*.25
	for i in 2:
		var side := 2.*i-1.
		var eyes:=_part(hood,&"m_eyes",[[Vector3.ZERO,Vector3(.072,.106,.047),NIGHT,.019],
			[Vector3(0,-.016,-.014),Vector3(.045,.06,.036),BLUE,.013],
			[Vector3(-.009,.017,-.031),Vector3(.021,.024,.015),MILK,.005]])
		eyes.position=Vector3(side*.105,-.052,-.279)
		eyes.rotation.y=-side*.28
		var lock:=_part(hood,&"m_lock",[],[Vector4(-.254,.008,.02,.049),Vector4(-.089,.06,.062,0),
			Vector4(.041,.092,.077,0),Vector4(.17,.092,.089,0)],HAIR,8)
		lock.position=Vector3(side*.237,.029,-.192)
		lock.rotation.z=side*.17
		var bang:=_part(hood,&"m_bang",[[Vector3.ZERO,Vector3(.219,.122,.11),HAIR,.042],
			[Vector3(0,.051,-.041),Vector3(.231,.028,.057),GOLD,.01]])
		bang.rotation.z=-side*.44
		bang.position=Vector3(side*.135,.112,-.231)
		var wing:=_part(hood,&"m_lotus",[],[Vector4(-.13,.03,.046,0),Vector4(-.014,.059,.092,0),
			Vector4(.135,.015,.048,.029),Vector4(.208,.003,.006,.06)],GOLD,6)
		wing.position=Vector3(side*.298,.036,.053)
		wing.rotation.z=-side*.59
		var pendant:=_part(hood,&"m_bead",[[Vector3.ZERO,Vector3(.059,.15,.062),STAR,.027]])
		pendant.position=Vector3(side*.3,-.123,.0)
		var panel:=_part(torso,&"m_tabard",[
			[Vector3(0,-.275,.0),Vector3(.227,.604,.057),BLUE,.023],
			[Vector3(0,-.536,0),Vector3(.236,.05,.073),GOLD,.018],
			[Vector3(0,-.473,0),Vector3(.232,.029,.076),MILK,.012]])
		panel.position=Vector3(side*.12,.028,.168)
		_panels.append(panel)
		thighs.append(_part(rig,&"m_thigh",[[Vector3(0,.5,0),Vector3(.183,1.09,.198),NIGHT,.074]]))
		shins.append(_part(rig,&"m_greave",[[Vector3(0,.5,0),Vector3(.171,1.1,.169),MILK,.05],
			[Vector3(0,.16,0),Vector3(.202,.34,.188),BLUE,.052],
			[Vector3(0,.303,0),Vector3(.211,.09,.2),GOLD,.04]]))
		boots.append(_part(rig,&"m_boot",[[Vector3(0,0,-.061),Vector3(.185,.15,.319),NIGHT,.054],
			[Vector3(0,-.059,-.056),Vector3(.195,.047,.337),GOLD,.021]]))
		arms.append(_part(rig,&"m_arm",[[Vector3(0,.51,0),Vector3(.155,1.16,.16),NIGHT,.05],
			[Vector3(0,.295,0),Vector3(.227,.73,.227),MILK,.087],
			[Vector3(0,.512,0),Vector3(.237,.129,.237),GOLD,.052]]))
		sleeves.append(_part(rig,&"m_sleeve",[[Vector3(0,.5,0),Vector3(.154,1.13,.165),BLUE,.049],
			[Vector3(0,.17,0),Vector3(.206,.37,.21),MILK,.053],
			[Vector3(0,.81,0),Vector3(.178,.178,.182),GOLD,.04]]))
		gloves.append(_part(rig,&"m_glove",[[Vector3.ZERO,Vector3(.157,.168,.151),NIGHT,.048]]))
	rig.add_child(_spear)
	_part(_spear,&"m_rod",[],[Vector4(-.925,.024,.024,0),Vector4(-.78,.037,.037,0),
		Vector4(.76,.036,.036,0),Vector4(.866,.059,.059,0)],NIGHT,10)
	_part(_spear,&"m_socket",[
		[Vector3(0,-.79,0),Vector3(.093,.211,.093),GOLD,.029],
		[Vector3(0,-.56,0),Vector3(.079,.058,.079),GOLD,.021],
		[Vector3(0,.56,0),Vector3(.079,.106,.079),GOLD,.021],
		[Vector3(0,.73,0),Vector3(.105,.213,.105),GOLD,.021],
		[Vector3(0,.853,0),Vector3(.197,.052,.197),GOLD,.024]])
	_core=_part(_spear,&"m_gem",[],[Vector4(.833,0,0,0),Vector4(1.007,.122,.122,0),
		Vector4(1.29,.054,.054,0),Vector4(1.543,.001,.001,0)],STAR,6)
	for i in 4:
		var fin:=_part(_spear,&"m_fin",[],[Vector4(.817,0,0,.04),Vector4(.975,.039,.051,.139),
			Vector4(1.079,.031,.034,.16),Vector4(1.287,.003,.003,.116)],GOLD,5)
		fin.rotation.y=i*PI*.5

func blade_tip() -> Vector3:
	return _spear.to_global(Vector3.UP*TIP)

func blade_axis() -> Vector3:
	return _spear.global_basis.y.normalized()

# Keep the actual grip and planted feet across both ends of a ground cancel.
# The Timeline scrubber samples the authored pose directly.
func cast_transition(previous: StringName,action: StringName) -> void:
	_cast_start.clear()
	if action in [&"hurt",&"broken",&"dead",&"ward",&"dodge",&"victory"]:return
	if not String(action).begins_with("bolt_") and not String(previous).begins_with("bolt_"):return
	var axis:=_spear.basis.y
	_cast_start={"age":0,"yaw":atan2(_spear.basis.x.z,_spear.basis.x.x),"pitch":atan2(axis.y,_spear.basis.z.y),
		"grip":_last_grip,"slide":axis.dot(_spear.position-_last_grip),"tilt":torso.rotation,
		"hips":torso.position,"spin":rig.rotation.y,"palm":gloves[0].position,
		"feet":[boots[0].position,boots[1].position]}

func begin_release() -> void:
	release_age=-1

func palm() -> Vector3:
	return gloves[0].global_position

# The shaft slides through the hands. Stop the point just inside the front
# of the target and keep both ends off the ground through the follow-through.
func _place_spear(grip: Vector3, yaw: float, pitch: float, slide: float, spin: float) -> void:
	var axis:=Vector3(sin(yaw)*cos(pitch),sin(pitch),-cos(yaw)*cos(pitch))
	var right:=Vector3(cos(yaw),0.,sin(yaw))
	var forward:=Vector3(sin(spin),0.,-cos(spin))
	var advance:=forward.dot(axis)
	if is_finite(contact_distance) and advance>.35:
		var room:=maxf(.55,contact_distance-.19)-forward.dot(grip)
		slide=minf(slide,room/advance-TIP)
	var height:=grip.y+rig.position.y+_toe_clearance-.035
	if axis.y<-.01:slide=minf(slide,height/-axis.y-TIP)
	elif axis.y>.01:slide=maxf(slide,.925-height/axis.y)
	_spear.transform=Transform3D(Basis(right,axis,right.cross(axis)),grip+axis*clampf(slide,-.88,.41))

# Intersect the arm's reach with the usable length of the pole. This lets
# the leading palm slide back from the blade socket at short range.
func _grasp(shoulder: Vector3, wanted: Vector3) -> Vector3:
	var axis:=_spear.basis.y
	var origin:=_spear.position
	var along:=(shoulder-origin).dot(axis)
	var offset:=shoulder-(origin+axis*along)
	var reach:=sqrt(maxf(0.,.665*.665-offset.length_squared()))
	var hand:=clampf((wanted-origin).dot(axis),along-reach,along+reach)
	return origin+axis*clampf(hand,-.78,.745)

func pose(action: StringName, frame: int, duration: int, airborne: bool, clock: int, stride: float) -> void:
	var f:=float(frame)
	var breath:=sin(clock*.091)
	var hips:=Vector3(0,.74+.014*breath,0)
	var tilt:=Vector3(-.07,.22,0)
	var grip:=Vector3(.15,1.+.014*breath,-.30)
	var yaw:=-.64
	var pitch:=.53
	var slide:=0.
	var spin:=0.
	var stretch:=0.
	var sweep:=0.
	var lift:=0.
	var offhand:=0.
	var guide:=Vector3(-.425,1.1,-.421)
	var wind:=0.
	var stride_side:=0.
	var lead:=Vector3.ZERO
	var rear:=Vector3.ZERO
	var turn_foot:=0.
	var end:=float(maxi(1,duration-1))
	var impact:=float(IMPACT.get(action,0))
	_toe_clearance=clampf(global_position.y,0.,1.) if airborne and is_inside_tree() else 0.
	if action==&"vault":
		# Complete the windup of the held heavy. Slide the leading palm
		# down the shaft, cut up from knee level, then follow the point.
		var coil:=smoothstep(-2.,3.,f)
		var strike:=smoothstep(3.,8.,f)
		var high:=smoothstep(7.,13.,f)
		var release:=smoothstep(16.,end,f)
		var load:=coil*(1.-strike)
		wind=strike*(1.-release)
		stretch=load+.95*wind
		hips+=Vector3(.07,-.32,.12)*load+Vector3(.02,.071,-.147)*wind
		tilt+=Vector3(-.68,-.85,.18)*load+Vector3(.32,.52,-.22)*wind
		grip+=Vector3(.17,-.44,-.12)*load+Vector3(-.11,.09+.34*high,-.16)*wind
		yaw=lerpf(1.7,-.06,coil)-.163*wind
		pitch=lerpf(1.08,-.27,coil)+.52*strike+.99*high
		pitch=lerpf(pitch,.53,release)
		yaw=lerpf(yaw,-.64,release)
		slide=.30*load-.15*high*(1.-release)
		lead=Vector3(0.,.22*sin(PI*strike),-.23*wind)
		rear=Vector3(0.,.08*wind,.12*wind)
	elif action in [&"sky_chase",&"sky_arc",&"sky_spin",&"sky_sting",&"meteor"]:
		var down:=action==&"meteor"
		var hit:=10. if down else (6. if action==&"sky_arc" else (8. if action==&"sky_sting" else 9.))
		var draw:=smoothstep(0.,hit-3.,f)
		var drive:=smoothstep(hit-4.,hit,f)
		var follow:=smoothstep(hit,hit+5.,f)
		var reset:=smoothstep(hit+(11. if down else 6.),end,f)
		var strength:=1.-reset
		var pull:=draw*(1.-drive)
		var slash:=drive*strength
		var aim:=clampf(contact_height*.49,-.53,.32)
		wind=strength
		turn_foot=.54*slash
		if action==&"sky_chase":
			hips+=Vector3(0.,-.125,-.16)*strength
			tilt+=Vector3(-.57+.54*drive,-.81+.96*drive,.15)*strength
			grip+=Vector3(.25,-.42,.41)*pull+Vector3(-.12,.09,-.24)*slash
			pitch=lerpf(-.66,.12+aim+.93*follow,drive)
			yaw=lerpf(-2.03,-.17,drive)
			slide=-.39*pull+.23*slash
		elif action==&"sky_arc":
			# Shoulder-height, right-to-left sweep. No whole-body turn.
			var cross:=smoothstep(1.,hit+5.,f)
			sweep=1.-2.*cross
			tilt+=Vector3(-.35,.98*sweep,-.27*sweep)*strength
			grip+=Vector3(-.31*sweep,-.14,-.175)*strength
			yaw=-.16-1.91*sweep
			pitch=.22*sweep-.115+aim
			slide=.29*slash
		elif action==&"sky_spin":
			# A single outside turn. The lower hand whips the tip up through
			# the opponent on the final quarter turn.
			spin=-TAU*smoothstep(0.,hit+.5,f)
			tilt+=Vector3(-.28,-.51+.77*drive,.37-.51*drive)*strength
			grip+=Vector3(.19,-.37,.16)*pull+Vector3(-.093,.046+.27*follow,-.16)*slash
			yaw=lerpf(1.46,-.18,drive)
			pitch=-.36+.45*drive+.96*follow+aim
			slide=.17*strength
			sweep=sin(spin)
		elif action==&"sky_sting":
			hips+=Vector3(0.,-.085,-.17)*slash
			tilt+=Vector3(.37,-1.04,-.22)*pull+Vector3(-.82,.32,.16)*slash
			grip+=Vector3(.23,.21,.55)*pull+Vector3(-.026,-.076,-.34)*slash
			pitch=lerpf(.41,.006+aim,drive)
			yaw=lerpf(-.54,-.11,drive)
			slide=-.73*pull+.37*slash
		else:
			# Spear over the shoulder, roll the point down, drive through,
			# and catch the weight on a deeply bent lead leg on landing.
			var tuck:=sin(PI*smoothstep(0.,10.,f))
			var land:=smoothstep(14.,19.,f)*strength
			hips+=Vector3(.05,-.33,-.14)*land
			tilt+=Vector3(.31,-.87,-.18)*tuck+Vector3(-.74,.34,.19)*slash
			grip+=Vector3(.13,.49,.18)*tuck+Vector3(.04,.18-.56*land,-.29)*slash
			yaw=lerpf(1.65,-.13,drive)
			pitch=lerpf(1.21,-.60-.55*follow,drive)+.37*land
			slide=-.29*pull+.22*slash-.42*land
			stretch=land
			lead=Vector3(.05,0.,-.23)*land
			rear=Vector3(.07,0.,.19)*land
		yaw=lerpf(yaw,-.64,reset)
		pitch=lerpf(pitch,.53,reset)
	elif action==&"ward" or action==&"riposte":
		# Ordinary blocks absorb the blow on the braced shaft. A perfect
		# catch turns the fist outside and chambers a rising cut on the right.
		var answer:=action==&"riposte"
		var brace:=1. if answer else smoothstep(-1.,2.,f)*(1.-smoothstep(13.,end,f))
		var recoil:=smoothstep(0.,3.,guard_age)*(1.-smoothstep(4.,12.,guard_age))
		var parry:=smoothstep(0.,6.,guard_age)*(1.-smoothstep(9.,17.,guard_age)) if deflected else 0.
		var scoop:=sin(PI*smoothstep(0.,6.,guard_age)) if deflected else 0.
		var bend:=recoil*(.14 if deflected else 1.)
		hips+=Vector3(0,-.147,.045)*brace+Vector3(0,-.115,.164)*bend
		tilt+=Vector3(-.19,-.47,.12)*brace+Vector3(.6,.28,-.18)*bend
		grip+=Vector3(-.1,.045,-.16)*brace+Vector3(.01,-.16,.245)*bend
		yaw=lerpf(yaw,-1.34,brace)
		pitch=lerpf(pitch,1.08,brace)
		var chamber:=1. if answer else parry
		hips=hips.lerp(Vector3(-.068,.497,.106),chamber)
		tilt=tilt.lerp(Vector3(-.48,-.87,.25),chamber)
		grip=grip.lerp(Vector3(.328,.629,-.184),chamber)
		yaw=lerpf(yaw,.85,chamber)
		pitch=lerpf(pitch,-.42,chamber)
		# On a catch, lift the knuckles off the shaft and cast them out
		# before chambering the point close to the ground.
		grip+=Vector3(.07,.243,-.075)*scoop
		yaw+=.82*scoop
		pitch+=.2*scoop
		sweep=chamber
		stretch=.65*brace+.14*chamber
		rear.z=.094*brace
		lead.z=-.096*brace
		wind=scoop
		if answer:
			var strike:=smoothstep(.9,impact,f)
			var rise:=smoothstep(impact,impact+4.,f)
			var settle:=smoothstep(impact+6.,end,f)
			hips=hips.lerp(Vector3(.018,.523,-.189),strike).lerp(Vector3(-.025,.724,-.108),rise).lerp(Vector3(0,.74,0),settle)
			tilt=tilt.lerp(Vector3(-.43,.11,-.16),strike).lerp(Vector3(.23,1.,-.31),rise)
			tilt=tilt.lerp(Vector3(-.07,.22,0),settle)
			grip=grip.lerp(Vector3(.188,.652,-.491),strike).lerp(Vector3(-.16,1.275,-.421),rise)
			grip=grip.lerp(Vector3(.15,1.,-.3),settle)
			pitch+=.765*strike+.75*rise-.565*settle
			yaw-=.99*strike+1.065*rise-.565*settle
			sweep-=1.65*strike-.65*settle
			stretch+=.21*strike-.58*rise-.42*settle
			lead+=Vector3(.04,.0,-.08)*strike+Vector3.UP*.083*sin(PI*strike)
			lead*=1.-settle
			rear=rear.lerp(Vector3(.03,.114,-.15),rise)*(1.-settle)
			turn_foot=.46*rise*(1.-settle)
			wind=strike*(1.-settle)
	elif IMPACT.has(action):
		var forward:=smoothstep(impact-4.,impact,f)
		var recover:=smoothstep(impact+3.,end,f)
		var drive:=forward*(1.-recover)
		var load:=smoothstep(0.,impact*.64,f)*(1.-forward)
		wind=drive
		stretch=drive
		if action in [&"point",&"flare",&"pierce"]:
			# Point retracts almost as soon as it lands. Flare sits over
			# the rear foot, plants the lead heel and drives through it.
			var jab:=action==&"point"
			var charge:=action==&"pierce"
			var power:=.43 if jab else (.79 if charge else 1.)
			var fire:=smoothstep(impact-3.,impact,f)
			var snap:=smoothstep(impact+(0. if jab else 2.),impact+(4. if jab else 10.),f)
			var thrust:=fire*(1.-snap)
			var pull:=smoothstep(0.,impact*.6,f)*(1.-fire)
			var draw:=pull+.63*snap*(1.-recover)
			var plant:=smoothstep(impact-5.,impact-1.,f)
			var drive_hips:=smoothstep(impact-4.,impact,f)*(1.-recover)
			stretch=power*(pull*.86+drive_hips)
			hips+=Vector3(.069,-.197,.174)*pull*power+Vector3(.012,-.285,-.245)*drive_hips*power
			tilt+=Vector3(-.12,-1.125,-.209)*pull*power+Vector3(-.68,.18,.194)*drive_hips*power
			grip+=Vector3(.19*power,-.231*power,.356 if jab else .52)*draw
			grip+=Vector3(.036,.086 if jab else -.358*power,-.217-.11*power)*thrust
			yaw=lerpf(yaw,-.13,pull)
			yaw=lerpf(yaw,-.142,thrust)
			pitch=lerpf(pitch,-.074 if jab else -.165,pull)
			pitch=lerpf(pitch,.041 if jab else .243,thrust)
			# Carry the thrust up with a launched opponent, without tilting
			# the entire body or changing the reach of the hit volume.
			var rise:=clampf(contact_height,0.,.82)*thrust
			pitch+=rise*.55
			grip.y+=rise*.14
			# Return below the chin before raising the point to guard.
			var tuck:=snap*(1.-recover)
			grip+=Vector3(.025,-.184,-.174)*tuck
			pitch-=.554*tuck
			yaw+=.48*tuck
			slide=-.72*draw+.29*power*thrust
			wind=drive_hips*power
			lead=Vector3(.05*pull,.16*sin(PI*plant),.17*pull-.27*plant*(1.-recover))*power
			rear=Vector3(0,.114*drive_hips,.175*pull-.031*drive_hips)*power
			turn_foot=.38*stretch
		elif action in [&"tide",&"flow"]:
			# Tide leaves the point drawn on the far side of the body.
			# Flow begins in the same stance and turns the shaft back in.
			var returning:=action==&"flow"
			var cross:=smoothstep(impact,impact+3.,f)
			var drawn:=(1.-forward) if returning else cross
			drawn*=1.-recover
			var gather:=0. if returning else load
			var brace:=smoothstep(.0,impact-2.,f) if not returning else 1.
			brace*=1.-recover
			var extend:=drive*(1.-drawn)
			hips+=Vector3(-.06,-.167,.112)*drawn
			hips+=Vector3(.05,-.156,.086)*gather+Vector3(.016,-.2,-.192 if returning else .052)*extend
			tilt+=Vector3(-.192,1.011,-.183)*drawn+Vector3(-.416,-1.,.183)*gather
			tilt+=Vector3(-.435 if returning else .15,-.49 if returning else -.16,.22)*extend
			grip=grip.lerp(Vector3(.34,.77,-.39),gather)
			grip=grip.lerp(Vector3(-.238,.752,-.542) if returning else Vector3(.113,.833,-.37),drive)
			grip=grip.lerp(Vector3(-.385,.825,-.177),drawn)
			yaw=lerpf(yaw,2.08,gather)
			yaw=lerpf(yaw,.191 if returning else -.078,drive)
			yaw=lerpf(yaw,-3.11,drawn)
			pitch=lerpf(pitch,-.24*gather+(.228 if returning else .082)*drive,gather+drive)
			pitch=lerpf(pitch,.274,drawn)
			slide=.306*extend-.289*drawn
			stretch=.73*brace+.26*extend
			sweep=gather-drawn
			wind=brace
			lead=Vector3(.025*brace,0,.16*drawn-.148*extend)
			rear.z=.162*drawn
			if returning:
				lead.y=.148*sin(PI*smoothstep(0.,impact-1.,f))+.085*drawn
				rear.y=.102*drive
				var draw:=smoothstep(impact+1.,impact+6.,f)*(1.-recover)
				grip+=Vector3(-.064,-.149,.187)*draw
				grip.y-=.185*sin(PI*drive)
				grip.x-=.289*sin(PI*forward)
				grip.z-=.226*sin(PI*recover)
				pitch+=.551*sin(PI*recover)
				pitch-=.317*draw
				slide-=.67*draw
			else:
				grip.x+=.162*sin(PI*gather)
				rear.y=.14*sin(PI*smoothstep(0.,impact,f))
				lead.y=.085*cross*(1.-recover)
			turn_foot=.51*drawn
		elif action in [&"weight",&"stone",&"breaker",&"finish",&"pursue"]:
			# Only the windup carries the tip high. It crosses the chest at
			# contact, follows through to the ground, then pulls straight back.
			var plant:=action==&"stone"
			var heavy:=action in [&"breaker",&"finish",&"pursue"]
			var force:=1. if heavy else (.88 if plant else .59)
			var fall:=smoothstep(impact,impact+4.,f)
			var release:=smoothstep(impact+(8. if heavy else 5.),end,f)
			var chop:=forward*(1.-release)
			var low:=fall*(1.-release)
			var back:=sin(PI*release)
			stretch=force*chop
			hips+=Vector3(.04,-.06,.065)*load+Vector3(.05,-.16,-.142)*stretch
			hips.y-=.092*low*force
			tilt+=Vector3(.32,-.63,-.12)*load*force+Vector3(-.63,.56,.15)*stretch
			tilt.x-=.154*low*force
			grip+=Vector3(.18,.357*force,.146)*load
			grip+=Vector3(.09,-.06,-.191)*chop+Vector3(-.017,-.224,.017)*low
			grip.z+=.174*back
			# A short diagonal cut, a two-handed plant and a full overhead
			# smash may share a hit height, but not the same hand path.
			if plant:
				tilt.x+=.25*(chop-low)
				grip+=Vector3(-.053,.271,.035)*(chop-low)
				pitch+=1.01*load-.743*chop-.475*low
				yaw+=.738*load+.488*chop
			elif heavy:
				pitch+=1.52*load-.468*chop-.54*low
				yaw+=1.59*load+.471*chop-.49*low
			else:
				grip+=Vector3(-.059,-.032,-.241)*load
				grip.x+=.19*sin(PI*load)*(1.-smoothstep(.4,.55,load))*(1.-forward)
				grip.z+=.041*low
				grip.y+=.202*(chop-low)
				pitch+=.465*load-.695*chop-.173*low
				yaw+=3.08*load+.51*chop-.933*low
			slide=-.38*back
			sweep=load-.84*low
			if action in [&"weight",&"stone",&"breaker"]:
				# Lift the lead knee while winding up, stamp into the
				# downswing, then bring the rear foot under the hips.
				var stomp:=smoothstep(0.,impact-4.,f)*(1.-smoothstep(impact-4.,impact-1.,f))
				lead=Vector3(.041*stomp,.225*stomp,-.136*stretch)
				rear.z=-.101*low
				turn_foot=.276*chop
			if action==&"pursue":
				# Height is supplied by the collision body during the chase.
				# Wind the spear over the far shoulder and drive it down.
				spin=-TAU*smoothstep(0.,impact-2.,f)
				grip.y+=.15*load
				tilt.z+=.29*load
				wind=maxf(load,drive)
			if action==&"finish":
				lift=.99*sin(PI*smoothstep(0.,impact-1.,f))
				spin=TAU*smoothstep(1.,impact-5.,f)
				wind=maxf(lift,chop)
		elif action==&"ascend":
			var rise:=smoothstep(impact,impact+5.,f)*(1.-recover)
			if not airborne:lift=.4*sin(PI*smoothstep(4.,end-7.,f))
			hips.y-=.19*load
			tilt.x+=.136*drive-.32*load
			grip+=Vector3(.1,-.361,.04)*load+Vector3(.09,.13,-.107)*drive
			pitch=lerpf(pitch,-.46,load)+.65*rise
			yaw=lerpf(yaw,-.167,load+drive)
		else:
			var side:=1. if action in [&"arc",&"gale"] else -1.
			var turn:=action==&"gale"
			var sidestep:=action==&"whorl"
			var cross:=smoothstep(impact,impact+3.,f)*(1.-recover)
			var pivot:=smoothstep(0.,impact-2.,f)*(1.-recover)
			if action==&"reel":load=1.-forward
			sweep=side*(load-cross)
			hips+=Vector3(.07*sweep,-.081*pivot,-.074*pivot)
			hips+=Vector3(.016,-.076,-.042)*drive
			tilt.x-=.32*drive
			tilt.y-=1.22*sweep
			tilt.z+=.19*sweep
			grip+=Vector3(.017,-.046,-.13)*drive
			grip.x+=.288*sweep
			yaw=lerpf(yaw,2.431*side,load)
			yaw=lerpf(yaw,-.134,drive)-2.596*side*cross
			pitch=lerpf(pitch,.307*side,load)
			pitch=lerpf(pitch,.042,drive)+.102*side*cross
			grip.y-=.157*cross
			turn_foot=.63*sweep
			var step:=sin(PI*smoothstep(0.,impact,f))
			lead=Vector3(.064*sweep,.128*step,-.153*pivot)
			rear=Vector3(.089*sweep,.084*cross,-.049*drive)
			if turn:
				spin=TAU*smoothstep(-1.,impact,f)
				lead.y+=.074*step
				rear.z-=.137*step
			if sidestep:
				hips+=Vector3(-.197,-.127,.102)*load+Vector3(.014,-.101,.015)*drive
				tilt.z+=.633*load-.553*drive
				tilt.x-=.202*load
				grip.y+=.085*cross-.173*load-.226*drive
				pitch+=.191*drive
				yaw-=.33*load-.245*cross
				lead.x-=.149*pivot
				rear.x+=.132*drive
				turn_foot-=.35*drive
				wind=maxf(pivot,drive)
			# Keep the shaft outside the waist as it turns through guard.
			if sidestep:grip.x-=.157*cross
			var clear:=1.-smoothstep(.265,.591,absf(yaw-.512))
			grip.x+=(.31 if sidestep else .258)*clear
			grip.y-=.082*clear
	elif action==&"run":
		stride_side=sin(stride*TAU)
		hips.y+=.026*absf(stride_side)
		tilt.x=-.26
		pitch=.34
		yaw=-.96
		wind=.8
	elif action in [&"dodge",&"jump",&"fall"]:
		var evade:=action==&"dodge"
		var t:=sin(PI*smoothstep(0.,end,f)) if evade else 1.
		hips.y-=.28*t if evade else .09*t
		tilt.x-=.61*t
		grip.y-=.285*t
		yaw-=.87*t
		pitch-=.43*t
		stride_side=t
		wind=1.
	elif action in [&"hurt",&"broken",&"dead"]:
		if action==&"hurt":
			var push:=hit_push if hit_age<duration and not hit_push.is_zero_approx() else Vector3.BACK*.76
			var jolt:=smoothstep(-2.,2.,f)*(1.-smoothstep(3.,end*.76,f))
			var fold:=sin(PI*smoothstep(2.,end,f))
			hips+=push*.118*jolt-Vector3.UP*(.15*jolt+.21*fold)
			tilt+=Vector3(.92*push.z,-.64,-.43*push.x-.19)*jolt-Vector3(.57,.1,0)*fold
			grip+=Vector3(.107,-.134,.144)*jolt+Vector3(.012,-.355,-.075)*fold
			pitch+=.35*jolt-.92*fold
			yaw-=.76*jolt
			wind=jolt
			stretch=fold
		else:
			var down:=smoothstep(0,20,f) if action==&"dead" else sin(PI*smoothstep(-5.,end,f))
			hips.y-=down*.53
			grip.y-=down*.54
			tilt.x-=down*1.14
			pitch-=.47*down
			yaw-=.83*down
	elif String(action).begins_with("bolt_"):
		# Coil over the rear heel, stamp into the palm strike on f3 and
		# let the pole swing back as a counterweight. The kick follows the shot.
		var push:=smoothstep(1.,3.,f)
		var recoil:=sin(PI*smoothstep(3.,10.,f))
		var ready:=1.-smoothstep(9.,end-3.,f)
		var windup:=smoothstep(-1.,1.,f)*(1.-push)
		var reach:=push*ready
		offhand=smoothstep(-1.,1.,f)*(1.-smoothstep(12.,end-3.,f))
		guide=Vector3(-.345,1.26,-.31).lerp(Vector3(-.19,1.026,-1.14),push)
		guide+=Vector3(-.046,.095,.14)*recoil+Vector3(-.23,.13,.61)*(1.-ready)
		hips+=Vector3(.039,-.098,.103)*windup+Vector3(-.062,-.134,-.172)*reach
		hips+=Vector3(0.,.044,.103)*recoil
		tilt+=Vector3(.093,.42,-.16)*windup+Vector3(-.32,-1.23,.108)*reach
		tilt+=Vector3(.285,.15,-.078)*recoil
		grip+=Vector3(.246,.048,.197)*windup+Vector3(.225,-.22,.615)*reach
		pitch=lerpf(pitch,.257,reach)+.288*recoil
		yaw=lerpf(yaw,2.87,smoothstep(-1.,5.,f)*ready)
		slide=.115*reach
		stretch=.77*reach
		lead=Vector3(.054*reach,.159*sin(PI*smoothstep(-1.,3.,f)),-.211*reach)
		rear=Vector3(.031,.094,.072)*reach
		turn_foot=.31*reach
		wind=reach
	elif action in [&"weave",&"infuse"]:
		var power:=smoothstep(-1.,14.,f)*(1.-smoothstep(end*.64,end,f))
		offhand=power
		pitch=lerpf(pitch,1.45,power)
		yaw=lerpf(yaw,-.24,power)
		grip+=Vector3(.185,.21,.11)*power
		if action==&"weave":
			lift=.39*sin(PI*smoothstep(5.,36.,f))
			spin=TAU*smoothstep(0.,23.,f)
			grip.y-=.45*smoothstep(22.,29.,f)*(1.-smoothstep(36.,55.,f))
			guide.y+=.22*lift
		tilt.y-=.83*power
		wind=power
	# Translate the hips and the grip together, so the hands stay on the
	# shaft through a moving strike. The body in mage_combat owns travel.
	if not step_direction.is_zero_approx() and action in [&"point",&"arc",&"reel",&"gale",&"flare",&"weight",&"tide",&"flow",&"riposte",&"whorl"]:
		var landing:=smoothstep(.0,impact-1.,f)
		var stride_arc:=sin(PI*landing)
		var planted:=landing*(1.-smoothstep(impact+1.,end-1.,f))
		var shift:=Vector3.ZERO
		var lateral:=clampf(step_direction.x,-1.,1.)
		if absf(lateral)>.1:
			var push:=lateral*stride_arc
			shift=Vector3(.113*push,-.104*absf(push),0.)
			tilt.z-=(.085 if action==&"weight" else .31)*push
			turn_foot+=.41*push
			# Open with the outside foot and cross the other knee behind.
			lead+=Vector3(.149*push,.135*maxf(0.,-push),.065*push)
			rear+=Vector3(.149*push,.135*maxf(0.,push),.065*push)
		elif step_direction.y>0.:
			shift=Vector3(.0,-.093*stride_arc,-.108*planted)
			lead+=Vector3(0.,.176*stride_arc,-.123*planted)
			rear+=Vector3(0.,.076*planted,-.086*planted)
			if action==&"riposte":
				var rise:=sin(PI*smoothstep(impact,impact+10.,f))
				lead+=Vector3(.011,.238,.134)*rise
				tilt.x-=.188*stride_arc
				wind=maxf(wind,rise)
		else:
			var draw:=smoothstep(impact,impact+5.,f)*(1.-smoothstep(impact+6.,end,f))
			shift=Vector3(.0,-.075*planted,.096*planted+.145*draw)
			lead+=Vector3(0.,.144*draw,.158*planted+.194*draw)
			rear+=Vector3(0.,.166*stride_arc,.142*planted+.125*draw)
			tilt.x+=.144*draw
			slide-=.334*draw
		hips+=shift
		grip+=shift
	if action!=&"hurt" and hit_age>=0 and hit_age<8:
		# Armour lets the attack continue. Only the shoulders give way.
		var jolt:=smoothstep(0.,2.,hit_age)*(1.-smoothstep(2.,8.,hit_age))
		tilt+=Vector3(.221*hit_push.z,-.117,-.153*hit_push.x)*jolt
	# Air casts borrow the off hand and shoulders only. The spear, body
	# turn and jumping arc keep their original keys, including during Hit Stop.
	if release_age<13:
		release_age+=1
		if action in [&"ward",&"hurt",&"broken",&"dead",&"dodge",&"victory"] or String(action).begins_with("bolt_"):
			release_age=100
		var push:=smoothstep(1.,4.,release_age)
		var coil:=smoothstep(-1.,1.,release_age)*(1.-push)
		var recoil:=sin(PI*smoothstep(4.,10.,release_age))
		var reach:=push*(1.-smoothstep(8.,13.,release_age))
		offhand=smoothstep(-1.,2.,release_age)*(1.-smoothstep(8.,13.,release_age))
		tilt+=Vector3(.08,.26,-.13)*coil+Vector3(-.155,-.62,.22)*reach
		tilt+=Vector3(.227,.14,-.064)*recoil
		var forward:=Vector3(sin(spin),0.,-cos(spin))
		var shoulder:=hips+Basis.from_euler(tilt)*Vector3(-.218,.32,0.)
		var target:=forward*.63+Vector3(-.064,clampf(contact_height*.28,-.25,.175),0.)
		if action==&"sky_spin":target.y-=.23 # Throw beneath the rising point.
		guide=shoulder+Vector3(-.274,.317,-.185).lerp(target,push)-forward*.108*recoil
		wind=maxf(wind,reach)
	var carry:=0.
	if not _cast_start.is_empty():
		# Idle loops a single frame. Advance the blend on pose samples.
		carry=1.-smoothstep(-.18,3.,_cast_start.age)
		_cast_start.age+=1
		tilt=tilt.lerp(_cast_start.tilt,carry)
		hips=hips.lerp(_cast_start.hips,carry)
		grip=grip.lerp(_cast_start.grip,carry)
		yaw=lerp_angle(yaw,_cast_start.yaw,carry)
		pitch=lerp_angle(pitch,_cast_start.pitch,carry)
		spin=lerp_angle(spin,_cast_start.spin,carry)
		slide=lerpf(slide,_cast_start.slide,carry)
		if carry==0.:_cast_start.clear()
	_last_grip=grip
	rig.position=Vector3.UP*lift
	rig.rotation.y=spin
	torso.transform=Transform3D(Basis.from_euler(tilt),hips)
	hood.position=torso.transform*Vector3(0,.684,-.037)
	hood.rotation=tilt*Vector3(.49,.35,.7)
	_ponytail.rotation=Vector3(2.48-.68*wind+.096*breath,.18*sin(clock*.081)+sweep,.1*breath)
	_core.rotation.y=clock*.09
	_place_spear(grip,yaw,pitch,slide,spin)
	for i in 2:
		var side:=2.*i-1.
		_panels[i].rotation=Vector3(-.33-.51*wind+.084*sin(clock*.09+i),0,side*.33+.18*sweep)
		var ankle:=Vector3(side*(.18+.066*stretch),.089,side*(.172+.158*stretch)+.052-.076*stretch)
		if action in [&"run",&"dodge"]:
			ankle.z=side*stride_side*.319
			ankle.y+=maxf(0,side*cos(stride*TAU))*.235
		elif airborne or lift>.001:
			ankle+=Vector3(0,.16+.114*side,.18)
			if action in [&"sky_chase",&"sky_arc",&"sky_spin",&"sky_sting",&"meteor"]:
				var tuck:=.5+.5*cos(f*.29+i*PI)
				ankle.y+=.115+.21*tuck
				ankle.z+=(-.55+.24*tuck) if i==0 else (.16-.37*tuck)
				if action==&"sky_spin":ankle.x+=side*.18
		else:
			ankle+=lead if i==0 else rear
		if carry>0.:ankle=ankle.lerp(_cast_start.feet[i],carry)
		var socket:=hips+Vector3(side*.117,0,0)
		var knee:=_joint(socket,ankle,Vector3(side*.38,.06,-1.),.383)
		_span(thighs[i],socket,knee)
		_span(shins[i],knee,ankle)
		boots[i].position=ankle
		boots[i].rotation=Vector3(-minf(.72,ankle.y-.09),-side*.24-turn_foot,0)
		var shoulder:=torso.transform*Vector3(side*.218,.32,0.)
		var wanted:=grip-_spear.basis.y*side*.228
		if i==1 and offhand<.5:
			var gap:=(gloves[0].position-wanted).dot(_spear.basis.y)
			wanted-=_spear.basis.y*maxf(0.,.235-gap)*(1.-smoothstep(.175,.5,offhand))
		var wrist:=_grasp(shoulder,wanted)
		if i==0:
			if release_age<13 or String(action).begins_with("bolt_"):
				guide=shoulder+(guide-shoulder).limit_length(.666)
			wrist=wrist.lerp(guide,offhand)
			if carry>0.:wrist=wrist.lerp(_cast_start.palm,carry)
		var elbow:=_joint(shoulder,wrist,Vector3(.75*side,-.9,.56),.336)
		_span(arms[i],shoulder,elbow)
		_span(sleeves[i],elbow,wrist)
		gloves[i].position=wrist

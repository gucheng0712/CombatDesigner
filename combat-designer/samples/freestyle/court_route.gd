extends "flow_route.gd"
## A playable demonstration. Decisions read only the last committed sample.
## Pilot and keyboard share the same input buffer, cooldowns and hit tests.
var direction := Vector3.ZERO
var tap: StringName
var cycle := 0
var hold_end := 0
var _step := 0
var _pressed := {}
var _fire := true
# After committing to pursuit, weave in a ground cast before the next lift.
var _need_cast := false
var _away := Vector3.ZERO
var _side := Vector3.ZERO
var _advance := Vector3.ZERO
var _node: StringName
var _frame := 0
var _gap := 0.
var _danger := 999
var _move: StringName
var _dodge_until := 0
var _enemy: StringName

func _screen(v: Vector3) -> Vector3:
	var right := Vector3(8.5,0,-2.6).normalized()
	return Vector3(v.dot(right),0,v.dot(right.cross(Vector3.UP)))

func _ready(key: StringName, delay := 8) -> bool:
	return _step >= _pressed.get(key,-100)+delay

# Both routes read the live mark. Stay a stride outside it before
# returning to melee so that the delayed contact cannot catch the feet.
func _leaving_echo(g: Match) -> bool:
	var mark: Dictionary = g.encounter.echo
	if mark.is_empty():return false
	var out := g.flat(g.pos(g.HERO) - mark.point)
	if out.length() >= mark.radius + .35:return false
	direction = _screen(out.normalized() if out.length() > .1 else -_advance)
	return true


func tick(g: Match) -> StringName:
	_step=g.world.world_step+1
	if _step>4500:complete=true
	direction=Vector3.ZERO
	cycle=0
	if g.mage:g.mage.air.heavy_held=_step<hold_end
	tap=_choose(g)
	if not tap.is_empty():_pressed[tap]=_step
	return tap

func _choose(g: Match) -> StringName:
	if not g.boss and _step<(60 if g.mage else (90 if g.assassin else 120)):
		# The mage opens with a fire collision. The other two invite a strike.
		var opening := preload("bell_route.gd")
		if g.assassin:
			if _step==74:
				cycle=1
				g.switch_target(cycle)
			if _step>=74 and _step<89:direction=Vector3.RIGHT
			return opening.SHADOW.get(_step,&"") if _step<88 else &""
		if g.mage:
			return opening.MAGE.get(_step,&"")
		if _step>=59 and _step<68:direction=Vector3.LEFT
		if _step==59:return &"dodge"
		if _step==84:return &"pull"
		return opening.IRIS.get(_step,&"") if _step<59 else &""
	_node=g.report.actors[g.HERO].behavior
	_frame=g.report.actors[g.HERO].frame
	var id := g.target if g._live(g.target) else g.targets[0]
	var toward := g.flat(g.pos(id)-g.pos(g.HERO))
	_gap=toward.length()
	_advance=toward.normalized()
	_danger=999
	_move=&""
	for enemy in g.encounter.cues:
		var cue: Dictionary=g.encounter.cues[enemy]
		if g.mage and not g.boss and cue.get("preparing",false):continue
		var due: int=cue.first-cue.frame
		if due<0 or due>=_danger:continue
		_move=cue.move
		_danger=due
		_enemy=enemy
	if g.boss and g.encounter.phase==2:
		var t:=_step-g.encounter.phase_at
		if t<182:
			if t==65:
				_away=-_advance
				_side=_advance.cross(Vector3.UP)
				if _side.dot(g.pos(g.HERO))>0:_side=-_side
			if t>=66 and t<84:direction=_screen(_away)
			if t>=125 and t<136:direction=_screen(_side)
			if t==125:return &"dodge"
			if t<181:return &""
		# Once the initial lure has played out, stay off the old mark.
		# A shoulder can be parried, but committing to a counter would
		# carry us back through the delayed hit.
		if not g.assassin and not g.mage and g.encounter.echo:
			_leaving_echo(g)
			if _move == &"ram" and _danger <= 7 and _danger >= 1 and _ready(&"guard",20):
				return &"guard"
			return &""
	if _step<_dodge_until:
		direction=_screen(_side)
		return &""
	if _node in [&"hurt",&"dead",&"broken"] or g.report.actors[g.HERO].freeze>0:return &""
	# An airborne assassin cannot dodge. Keep the grab input available
	# even if a second enemy's tell is already in its last few frames.
	if not g.boss and g.assassin and _node in [&"launch",&"kick1",&"kick2",&"kick3",&"grab",&"slam"]:
		return _shadow(g)
	if not g.boss and g.mage and g.mage.air.active(_node):
		return _squad_mage(g)
	var sub := _move in [&"ram",&"punch",&"flurry"]
	var guard := sub or _move==&"sweep"
	if _danger<=(4 if g.mage and guard else 7) and _danger>=1 and _node not in [&"swap",&"dodge",&"guard",&"ward",&"substitute"]:
		if guard and not g.assassin:
			if g.mage and _ready(&"ward",22):
				if not g.boss and g.target!=_enemy and g._live(_enemy):
					cycle=1 if posmod(g.targets.find(_enemy)-g.targets.find(g.target),3)==1 else -1
					g.switch_target(cycle)
				return &"ward"
			if not g.mage and _ready(&"guard",20):return &"guard"
		elif sub and g.assassin and not g.assassin.hidden and g.assassin.cooldown(&"substitute")==0 and _ready(&"substitute",18):return &"substitute"
		elif _ready(&"dodge",24):
			_side=_advance.cross(Vector3.UP)
			if _side.dot(g.pos(g.HERO))>0:_side=-_side
			direction=_screen(_side)
			_dodge_until=_step+(12 if g.mage and not g.boss else 8)
			return &"dodge"
	if g.assassin:return _shadow(g)
	if g.mage:return _mage(g) if g.boss else _squad_mage(g)
	return _sword(g)

# When the group is still close, plunge before the first victim lands. An incoming second attack can also
# shorten the air string. Use the landing link before the bounce window.
func _sword_group(g: Match) -> StringName:
	if _node in [&"air1",&"air2"] and _frame>=10 and _ready(&"storm"):
		var packed := 0
		for enemy in g.targets:
			if g._live(enemy) and g.flat(g.pos(enemy)-g.pos(g.HERO)).length()<3.4:
				packed+=1
		if packed>=3 or _danger<=35:return &"storm"
	if _node==&"plunge" and _frame>=19 and not g.can_follow and _ready(&"storm",20) and g.alive()>1:
		return &"storm"
	if _node==&"idle" and g.alive()==1 and _gap>1.92 and _gap<5.85 and not g.spent(&"dash") and _danger>16 and _ready(&"dash"):
		return &"dash"
	var linked := (_node==&"storm" and _frame>=46) or (_node==&"dash" and _frame>=12)
	if linked and g.world.values.stamina(g.HERO)>=g.CHARGE and _ready(&"burst",60):
		return &"burst"
	return &""

func _sword(g: Match) -> StringName:
	if not g.boss:
		var follow := _sword_group(g)
		if follow:return follow
	if g.counter_end>=_step and _node in [&"idle",&"guard",&"guard_hold"] and _ready(&"attack"):return &"attack"
	if _node==&"burst" and _frame>=37 and _ready(&"burst",25):return &"burst"
	if _node==&"rise" and _frame>=15 and _ready(&"storm"):return &"storm"
	if g.boss and g.encounter.phase == 2:
		# Spend the air step on a healthy broken target. With a finisher
		# already charged, bring a low target down for the ground punish.
		var hp: int = g.world.values.health(g.target)
		if _node == &"step" and _frame >= 4 and _ready(&"attack"):return &"attack"
		if _node == &"air3" and _frame >= 14 and g.can_step and hp > 200:
			if _pressed.get(&"jump",-1) < g.boss.break_at:return &"jump"
		if _node == &"air1" and _frame >= 10 and hp <= 135 and g.world.values.stamina(g.HERO) >= g.CHARGE:
			return &"storm" if _ready(&"storm") else &""
	if _node in [&"chase",&"air1",&"air2"] and _frame>=10 and _ready(&"attack"):return &"attack"
	if _node==&"air3" and _frame>=14 and _ready(&"storm"):return &"storm"
	if _node==&"cut1" and _frame>=11 and _ready(&"attack"):return &"attack"
	if _node==&"cut2" and _frame>=12 and _ready(&"attack"):return &"attack"
	if _node!=&"idle" and not (_node in [&"cut3",&"counter",&"pull"] and _frame>=22):return &""
	if _danger<25:return &""
	if (not g.boss or g.boss.allow_launch()) and _gap<2.8 and not g.spent(&"rise") and _ready(&"rise",100):
		if g.alive()>1 and _ready(&"pull",175):return &"pull"
		return &"rise"
	if _node!=&"idle":return &""
	if _gap>2.65:direction=_screen(_advance)
	elif g.world.values.stamina(g.HERO)>=5 and _ready(&"burst",60):return &"burst"
	elif _ready(&"attack"):return &"attack"
	return &""

func _shadow(g: Match) -> StringName:
	var a=g.assassin
	# Commit to the throw, then buffer a grounded exit from an incoming
	# second hit. The graph requires the slam to actually land first.
	if not g.boss and _node == &"slam" and _danger <= 11 and _ready(&"dodge",22):
		var release := g.config.graph.node_for(&"slam").definition.find_window(&"escape")
		if release and _frame + a.BUFFER > release.start_frame and _frame < release.end_frame:
			var flank := g.flat(g.pos(g.HERO) - g.pos(_enemy)).normalized().cross(Vector3.UP)
			if flank.dot(g.pos(g.HERO)) > 0:flank = -flank
			direction = _screen(flank)
			return &"dodge"
	# Once the bell is down, leave the knife string open for substitution
	# against either surviving melee attacker.
	if not g.boss and not g._live(&"bell_1") and _node in [&"idle",&"knife1",&"knife2",&"knife3",&"dodge"]:
		if _move in [&"ram",&"punch",&"flurry"] and _danger<=23 and a.cooldown(&"substitute")==0 and not a.hidden:
			return &""
	# Once the shell has cracked, finish a short opening before the
	# next cycle. A fresh break from substitution still gets all three.
	var early:bool=_danger<=48
	if g.boss:early=g.world.values.health(g.target)<=54 or (g.encounter.phase==2 and g.boss.remaining<45)
	if a.can_grab() and (a.kicks>=3 or (early and a.kicks>=1)) and _ready(&"attack"):return &"attack"
	if a.can_kick() and _ready(&"launch"):return &"launch"
	if a.can_launch() and _ready(&"launch"):return &"launch"
	if a.hidden and _node!=&"backstab":
		if g.boss and a.cooldown(&"backstab")>0:
			if a.cooldown(&"whirl")==0 and _ready(&"stealth"):return &"stealth"
			return &""
		if _ready(&"attack"):return &"attack"
	if _node in [&"knife1",&"knife2"] and _danger>(18 if g.boss else 10) and _frame>=8 and _ready(&"attack"):return &"attack"
	if _node!=&"idle":return &""
	# Circle towards open ground at melee range when the counter and
	# launcher will both be ready within the next knife string.
	if not g.boss and g.alive()==1 and g.target==&"captain" and _gap<2.45 and _danger>7:
		if a.cooldown(&"substitute")<=39 and a.cooldown(&"launch")<=36:
			var flank:=_advance.cross(Vector3.UP)
			if flank.dot(g.pos(g.HERO))>0:flank=-flank
			direction=_screen((flank+_advance*(_gap-1.7)).normalized())
			return &""
	if g.boss and g.boss.allow_launch() and g.boss.remaining>40 and a.cooldown(&"stealth")==0 and a.cooldown(&"backstab")<=10:
		if not a._behind(g.target):
			# Circle the open shoulder. Walking directly into the centre
			# hides the assassin inside the shell and misses the rear arc.
			var rear:Vector3=g.space.bodies[g.target].basis.z
			var flank:=_advance.cross(Vector3.UP)
			if flank.dot(rear)<0.:flank=-flank
			direction=_screen((flank+_advance*(_gap-1.3)).normalized())
			return &""
		if _gap<4.5 and _ready(&"stealth"):return &"stealth"
	if _danger<(25 if g.boss else 5):return &""
	if _gap>2.35:direction=_screen(_advance)
	elif _ready(&"attack"):return &"attack"
	return &""

func _mage(g: Match) -> StringName:
	var m=g.mage
	var hp:=g.world.values.health(g.target)
	if _leaving_echo(g):return &""
	# Whorl cancels invulnerability. Wait out the active frames of a
	# shoulder or hammer before going back through the hitbox.
	if _node==&"dodge" and _frame<14:return &""
	# During an attack only a dodge can cancel recovery. Keep the
	# shield for standing counters. Turn back in with Whorl on a read.
	if _move in [&"sweep",&"ram"] and _danger==5 and _node!=&"idle" and m.charges>0 and _ready(&"dodge",22):
		var flank:=_advance.cross(Vector3.UP)
		if flank.dot(g.pos(g.HERO))>0:flank=-flank
		direction=_screen(flank)
		return &"dodge"
	if m.qte in [&"riposte",&"whorl",&"sky_chase",&"ascend"] and _ready(&"qte",9):
		direction=_screen(-_advance if m.qte==&"riposte" and g.boss.posture>16 else _advance)
		return &"qte"
	if _node==&"sky_arc" and _frame>=9 and (hp<=23 or g.encounter.phase==2) and _ready(&"heavy"):return &"heavy"
	if _node in [&"sky_chase",&"sky_arc",&"sky_spin"] and _frame>=9 and _ready(&"light"):return &"light"
	if _node==&"sky_sting" and _frame>=10 and _ready(&"heavy"):return &"heavy"
	if _danger<=25 and _move in [&"bell",&"crush"] and _node==&"idle":return &""
	if _danger<=17:return &""
	if m.counter_link() and _frame>=10 and _ready(&"pierce",20):return &"pierce"
	if hp<=75 and m.execute_target and m._in_window(&"link") and _ready(&"finish"):return &"finish"
	if _node in [&"point",&"weight",&"tide"] and _frame>=10 and _ready(&"light") and _step>=hold_end:return &"light"
	if _node==&"arc" and _frame>=11 and _ready(&"heavy"):return &"heavy"
	if m.slots and m.release_end>_step and _node in [&"flare",&"flow",&"idle"] and _ready(&"release",20):
		_fire=not _fire
		return &"release"
	if _node!=&"idle" or _danger<33:return &""
	if _gap>2.65:
		if m.cooldown(&"pierce")==0 and _ready(&"pierce",20):return &"pierce"
		direction=_screen(_advance)
	elif g.boss.allow_launch() and _ready(&"heavy",24):
		hold_end=_step+17
		m.air.heavy_held=true
		return &"heavy"
	elif _fire and _ready(&"light"):return &"light"
	elif not _fire and _ready(&"heavy"):return &"heavy"
	return &""

func _squad_mage(g: Match) -> StringName:
	var m:=g.mage
	# Buffer the ordinary dodge on the side facing the ringer.
	# The graph will reject the cancel if the plunge misses.
	if _node==&"meteor" and _move==&"bell" and _danger<=12 and m.charges>0 and _ready(&"dodge",24):
		var escape:=_advance.cross(Vector3.UP)
		if escape.dot(g.pos(_enemy)-g.pos(g.HERO))<0:escape=-escape
		direction=_screen((escape+_advance*.5).normalized())
		return &"dodge"
	if m.qte==&"riposte" and _ready(&"qte",9):
		var line:=g.flat(g.pos(m.qte_target)-g.pos(g.HERO)).normalized()
		# A short punish leaves time to meet the next attacker. Save the
		# long lift for an exposed target with enough health to warrant it.
		var climb:=not _need_cast and not m.pursuit_risk(m.qte_target,44) and g.world.values.health(m.qte_target)>50
		direction=_screen(line if climb else -line)
		return &"qte"
	if m.qte==&"whorl" and _ready(&"qte",9) and _danger>22:
		var flank:=_advance.cross(Vector3.UP)
		if flank.dot(g.pos(g.HERO))>0.:flank=-flank
		direction=_screen(flank)
		return &"qte"
	if m.qte in [&"sky_chase",&"ascend"] and _ready(&"qte",9) and not _need_cast and not m.pursuit_risk(m.qte_target,32):
		return &"qte"
	if _node in m.Air.STRIKES:
		if _node==&"sky_chase":
			_need_cast=true
		if _frame>=9:
			if _node==&"sky_sting" or m.pursuit_risk(m.air.target,24) or g.world.values.health(m.air.target)<=23:
				if _ready(&"heavy"):return &"heavy"
			elif _ready(&"light"):return &"light"
		return &""
	if _node in [&"bolt_fire",&"bolt_water"]:
		_need_cast=false
	# Once the bell is committed, leave enough recovery for a dodge.
	# The short follow-up to Tide can still cancel before impact.
	if _move == &"bell" and _danger <= 24 and _node != &"tide":return &""
	if _danger<=16:return &""
	if m.counter_link() and _frame>=10 and _ready(&"pierce",20):
		return &"pierce"
	if m.slots and m.release_end>_step and _node in [&"flare",&"flow",&"idle",&"riposte"] and _ready(&"release",16):
		_fire=m.slots[0]!=&"fire"
		return &"release"
	if _node==&"bolt_water" and _frame>=15 and m.cooldown(&"breaker")==0 and _ready(&"breaker",25):
		return &"breaker"
	if _node==&"bolt_fire" and _frame>=12 and m.cooldown(&"pierce")==0 and _ready(&"pierce",20):
		return &"pierce"
	if _node in [&"point",&"weight",&"tide"] and _frame>=10 and _ready(&"light"):
		return &"light"
	if _node==&"arc" and _frame>=11 and _ready(&"heavy"):return &"heavy"
	if not (_node==&"idle" or (_node==&"pierce" and _frame>=13)):return &""
	if _danger<24:return &""
	if _gap>2.65:
		if m.cooldown(&"pierce")==0 and _ready(&"pierce",20):return &"pierce"
		direction=_screen(_advance)
	elif _fire and _ready(&"light"):return &"light"
	elif not _fire and _ready(&"heavy"):return &"heavy"
	return &""

extends "flow_route.gd"
## A small input-only sparring partner for P and the movie capture. The
## selected branch counts real hits, never modifies HP, positions or poses.
const PURSUE_FRAME := 25
const FINISH_FRAME := {&"kick1":10, &"kick2":7, &"kick3":14}
var finish_after := 3
var sweep := false
var _sent := -1
var _opened := false

func tick(game: Match) -> StringName:
	var step := game.world.world_step
	if finish_age>0:
		finish_age += 1
		complete = finish_age > 46
		return &""
	if step>190:
		failure = "连段中断于 %s" % game.action
		complete = true
		return &""
	var hero: Dictionary = game.report.actors[Match.HERO]
	if not _opened and game.duel and game.duel.cue == &"flurry" and game.duel.frame>=12:
		_opened = true
		return &"substitute"
	if _sent == hero.execution or hero.freeze>0:return &""
	var key := &""
	match hero.behavior:
		&"idle":
			if game.assassin.hidden and game.assassin.hidden_steps<=113:
				key = &"stealth" if sweep else &"attack"
		&"backstab":
			if hero.frame >= 15:key = &"launch"
		&"launch":
			if hero.frame >= PURSUE_FRAME:key = &"attack" if finish_after==0 else &"launch"
		&"kick1",&"kick2",&"kick3":
			# Only the finisher needs another input. Buffer the two early
			# exits during the crossing, then let the combat rules catch.
			if game.assassin.kicks == finish_after and hero.frame >= FINISH_FRAME[hero.behavior]:
				key = &"attack"
		&"slam":
			if hero.frame > Match.Assassin.FALL_STEPS:finish_age = 1
		&"whirl":
			if hero.frame >= 13:finish_age = 1
	if not key.is_empty():_sent = hero.execution
	return key

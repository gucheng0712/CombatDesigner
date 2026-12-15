extends RefCounted
## Demonstration issues ordinary buffered commands. It cannot force a state or a hit.
const Match = preload("flow_match.gd")
var index := 0
var last := -1
var complete := false
var finish_age := 0
var failure := ""


# Normal input events only. The gap on cut2 chooses the heavy branch.
const PLAN := [
	[&"idle",30,&"attack"],[&"cut1",11,&"attack"],[&"cut2",28,&"attack"],
	[&"break_cut",19,&"rise"],[&"rise",16,&"storm"],[&"chase",10,&"attack"],
	[&"air1",10,&"attack"],[&"air2",10,&"attack"],[&"air3",15,&"jump"],
	[&"step",4,&"attack"],[&"air1",12,&"attack"],[&"air2",12,&"attack"],
	[&"air3",14,&"storm"],[&"plunge",19,&"burst"],
]

func tick(game: Match) -> StringName:
	if complete:return &""
	if game.action==&"final":finish_age=1
	elif finish_age>0:finish_age+=1
	if finish_age>42:complete=true
	if game.world.world_step>720:
		failure="连段中断于输入 %d"%index
		complete=true
	if index==PLAN.size() and game.action==&"burst" and game.frame>=37:
		index+=1
		return &"burst"
	if index>=PLAN.size():return &""
	var row: Array=PLAN[index]
	if game.action!=row[0]:return &""
	var clock := game.world.world_step if index==0 else game.frame
	if clock<row[1]:return &""
	index+=1
	last=game.world.world_step
	return row[2]

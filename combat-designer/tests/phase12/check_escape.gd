extends "res://tests/phase11/mage_air.gd"
## One tap per trial. Hit Stop preserves a buffered intent, but a
## handoff discards it. Neither an empty charge nor a miss can cancel.

func _test() -> void:
	g=Match.new()
	root.add_child(g)
	await physics_frame
	await physics_frame
	g.loadout=Match.MAGE
	# Verify pressing once in every frame, no repeated input or forced hits.
	for mode in [&"able",&"miss",&"empty",&"handoff"]:
		for f in 39:
			_stage(0.,5.7 if mode==&"miss" else 1.66)
			if mode==&"empty":m.charges=0
			step(&"jump")
			wait_for(6)
			step(&"heavy")
			var used:=false
			var exit_frame:=-1
			var active:=false
			for t in 60:
				var hero: Dictionary=g.report.actors[P]
				if hero.behavior==&"meteor":active=true
				if active and hero.behavior==&"idle":break
				if not used and hero.behavior==&"meteor" and hero.frame==f:
					step(&"dodge",Vector3.FORWARD)
					used=true
					if mode==&"handoff":m.clear_buffered_inputs()
				else:step()
				if g.report.actors[P].behavior==&"dodge":
					exit_frame=hero.frame
					step()
					break
			expect(used,"reached frame "+str(f))
			expect(hits(&"meteor")==int(mode!=&"miss"),"wrong hit count "+str(mode)+str(f))
			var allowed:bool=(mode==&"able" and f<34) or (mode==&"handoff" and 12<=f and f<34)
			expect(exit_frame==(maxi(f,11) if allowed else -1),"dodge timing "+str(mode)+str(f))
			expect(m.charges==(0 if mode==&"empty" else 2-int(exit_frame>=0)),"cost "+str(mode)+str(f))
	print("P12 ESCAPE checks=",checks," failures=",failures)
	g.free()
	quit(1 if failures else 0)

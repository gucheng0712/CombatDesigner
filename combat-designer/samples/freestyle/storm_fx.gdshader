shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

// The deck is a 12.7 metre square. Fade at its lip even for a cast facing the sea.
uniform float deck_half_width = 6.35;
varying vec2 deck_position;

void vertex() {
	deck_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

// UV2.x selects a brush. The hot edge and coloured penumbra share geometry.
// Wide gradients keep thin lines legible even without post-process bloom.
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float x = abs(p.x);
	float y = abs(p.y);
	float brush = UV2.x;
	float warm = COLOR.r;
	vec3 ink = mix(vec3(0.006,0.114,0.135),vec3(0.27,0.029,0.012),warm);
	vec3 rim = mix(vec3(0.008,0.71,0.63),vec3(0.86,0.151,0.023),warm);
	vec3 fire = mix(vec3(0.31,1.02,0.88),vec3(1.15,0.49,0.051),warm);
	vec3 core = mix(vec3(0.92,1.15,1.06),vec3(1.30,0.91,0.43),warm);
	rim = mix(rim, vec3(.57,.79,1.), COLOR.g);
	fire = mix(fire, vec3(.9,.95,1.25), COLOR.g);
	core = mix(core, vec3(1.5), COLOR.g);
	// Assassin trails share these brushes. Blue selects the palette and
	// green blends the rose cloth accents into the cold blade edge.
	if (COLOR.b > 0.5) {
		ink = vec3(.037,.012,.112);
		rim = mix(vec3(.88,.036,.29),vec3(.06,.69,1.0),COLOR.g);
		fire = mix(vec3(1.24,.35,.78),vec3(.32,1.21,1.3),COLOR.g);
		core = vec3(1.34,1.08,1.45);
	}
	vec3 light = rim;
	float density = 0.0;
	float aa = min(fwidth(p.y)*0.58,0.48);
	if (brush < 0.5) {
		// Curved cut with a tapered brush, a second hairline and a transparent wake.
		float edge = 1.0 - x*x;
		float d = (p.y-0.08) / max(edge,0.001);
		float w = abs(d);
		float haze = exp(-w*3.9);
		float blade = 1.0 - smoothstep(0.015,0.045+aa,w);
		float thread = 1.0 - smoothstep(0.012,0.028+aa,abs(d-0.43+0.15*p.x));
		float wake = smoothstep(-0.83,-0.14,d) * (1.0-smoothstep(-0.14,0.02,d));
		light = mix(ink,rim,smoothstep(0.18,0.8,haze));
		light = mix(light,fire,clamp(haze*haze+thread*0.66,0.0,1.0));
		light = mix(light,core,blade);
		density = clamp(0.78*haze + 0.85*blade + 0.46*thread + 0.34*wake,0.0,1.0)*smoothstep(0.0,0.16,edge);
	} else if (brush < 1.5) {
		// Needle of light with tips at both ends.
		float w = y / max(1.0-x*x,0.001);
		float body = 1.0-smoothstep(0.025,0.085+aa,w);
		float haze = exp(-4.2*w);
		light = mix(rim,core,body);
		density = (0.88*haze+0.65*body)*smoothstep(0.0,0.27,1.0-x);
	} else if (brush < 2.5) {
		// Glint; a soft nimbus with a compact white core.
		float r = length(p);
		float rays = exp(-45.0*min(x,y)) * pow(max(1.0-r,0.0),1.6);
		float heat = exp(-5.5*r);
		light = mix(rim,core,clamp(rays*2.5+heat,0.0,1.0));
		density = 2.7*rays+1.75*heat;
	} else if (brush < 3.5) {
		// Projected facets of a shard; a different value on each face.
		float side = max(1.0-x-y,0.0);
		light = mix(ink,fire,0.12+0.24*step(0.0,p.y)+0.17*step(0.0,p.x));
		light = mix(light,fire,1.0-smoothstep(0.0,0.075,side));
		density = smoothstep(0.0,0.045,side);
	} else if (brush < 4.5) {
		// Fractures run to the end of their segment, with a dark lip.
		light = mix(ink,fire,1.0-smoothstep(0.10,0.32,y));
		density = (1.0-smoothstep(0.30,1.0,y)) * (1.0-0.36*UV.x);
	} else if (brush < 5.5) {
		float r = length(p);
		light = mix(ink,rim,1.0-smoothstep(0.0,0.85,r));
		density = 1.0-smoothstep(0.0,1.0,r);
	} else if (brush < 6.5) {
		// Broken foam cap and shallow ripples along each arm of the wake.
		float ripple = sin(20.0*p.x)*0.086 + sin(47.0*p.x+1.2)*0.054;
		float bank = p.y-ripple;
		float crest = 1.0-smoothstep(0.03,0.17+aa,abs(bank+0.44));
		float froth = pow(abs(sin(31.0*p.x+1.8*sin(9.5*p.x)+cos(5.0*bank+2.0*p.x))),6.0);
		float surface = smoothstep(-0.82,-0.39,bank)*(1.0-smoothstep(-0.14,0.91,bank));
		float streak = 0.5+0.5*cos(15.0*bank+5.0*sin(11.0*p.x));
		light = mix(ink,rim,0.46+0.31*streak);
		light = mix(light,core,clamp(crest*0.85+froth*0.52*surface,0.0,1.0));
		density = (0.5*surface + 0.48*crest + 0.24*streak*surface)*smoothstep(0.0,0.19,1.0-x);
	} else if (brush < 10.5) {
		// Wet stratified rock. Dark flanks, lighter facets, hot copper seam.
		float facet = clamp((brush-7.0)/3.0,0.0,1.0);
		float vein = 0.5+0.5*cos(40.0*p.y+cos(10.2*p.x)*0.66);
		light = mix(vec3(0.031,0.045,0.052),vec3(0.31,0.20,0.12),facet);
		light *= 0.72+0.28*vein;
		float rim_width = 1.0-smoothstep(0.0,0.11,max(0.0,1.0-max(x,y)));
		light = mix(light,mix(rim,fire,facet),rim_width*0.89);
		density = 1.0;
	} else if (brush < 11.5) {
		light = mix(vec3(0.49,0.68,0.68),vec3(0.67,0.57,0.44),warm);
		density = (1.0-smoothstep(0.12,1.0,y)) * (1.0-x*x);
	} else if (brush < 12.5) {
		// A satin edge with a separate, finer strand in the other cloth colour.
		float width = max(0.001, (1.0-x*x)*(0.86+0.34*p.x));
		float d = p.y / width;
		float edge = 1.0-smoothstep(.026*width,.09*width+aa,y);
		float thread = 1.0-smoothstep(.012*width,.043*width+aa,abs(p.y+width*(.63-.23*UV.x)));
		float wake = exp(-3.6 * abs(d));
		vec3 accent = mix(vec3(.11,.81,1.12),vec3(1.15,.12,.50),COLOR.g);
		light = mix(rim,core,edge);
		light = mix(light,accent,smoothstep(.21,.53,-d));
		density = (edge+0.80*wake+0.86*thread)*smoothstep(0.0,0.23,width);
	} else if (brush < 13.5) {
		// Vary the crest of each flattened dust bank in world space.
		float phase = dot(deck_position, vec2(8.7,6.3));
		float ripple = .12*sin(phase)+.08*cos(2.3*phase)+.05*sin(3.7*phase+5.0*p.y);
		float h = p.y - ripple * (1.0-x) * smoothstep(-.25,.36,p.y);
		float r = length(vec2(p.x, h*1.18));
		float cap = 1.0-smoothstep(.58,.73+aa,r);
		float haze = 1.0-smoothstep(.27,1.0,r);
		vec3 chalk = mix(vec3(.64,.58,.48),rim,.12);
		light = mix(vec3(.09,.083,.098),chalk,smoothstep(-.35,.53,h));
		density = (.29*cap+.71*haze)*smoothstep(-.6,-.19,h);
	} else if (brush < 14.5) {
		// Irregular chips with a single reflected edge.
		float shape = .88 - max(x + .22*y, abs(p.y+.28*p.x) + .41*x);
		float facet = step(.09,p.y-.33*p.x);
		light = mix(vec3(.036,.031,.048),vec3(.21,.18,.16),facet);
		light = mix(light,rim,.72*smoothstep(.32,.71,p.y));
		density = smoothstep(0.0,.06+aa,shape);
	} else if (brush < 15.5) {
		// The airborne afterimage dissipates into narrow strands at its trailing end.
		float phase = 5.2*p.x + 1.4*sin(6.8*p.y) + dot(deck_position,vec2(1.9,2.7));
		float strand = p.y + (.21-.17*p.x)*sin(phase);
		float r = length(vec2(p.x,strand));
		float fray = .56 + .44*cos(17.0*strand + 1.8*sin(phase));
		light = mix(vec3(.009,.004,.029),vec3(.091,.041,.236),fray*r);
		density = (1.0-smoothstep(.16,1.0,r))*(.5+.5*fray);
	} else {
		// Stacked short strokes follow the body's path and dissipate behind it.
		float phase = dot(deck_position,vec2(3.2,4.7));
		float drift = p.y + .13*sin(phase + 3.6*p.x);
		float stroke = drift / max(.01,1.0-p.x*p.x);
		float flank = abs(stroke);
		float edge = 1.0-smoothstep(.0,.07+aa,abs(stroke-.50+.24*p.x));
		float mist = 1.0-smoothstep(.02,.96,flank);
		light = mix(vec3(.006,.003,.024),vec3(.10,.032,.21),smoothstep(.0,.61,flank));
		light = mix(light,vec3(.46,.18,.79),edge*.65);
		density = (mist+.26*edge)*smoothstep(.0,.44,1.0-x);
	}
	ALBEDO = light;
	float distance_to_edge = deck_half_width-max(abs(deck_position.x),abs(deck_position.y));
	ALPHA = min(density,1.0)*COLOR.a*smoothstep(0.0,0.22,distance_to_edge);
}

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
	} else {
		light = mix(vec3(0.49,0.68,0.68),vec3(0.67,0.57,0.44),warm);
		density = (1.0-smoothstep(0.12,1.0,y)) * (1.0-x*x);
	}
	ALBEDO = light;
	float distance_to_edge = deck_half_width-max(abs(deck_position.x),abs(deck_position.y));
	ALPHA = min(density,1.0)*COLOR.a*smoothstep(0.0,0.22,distance_to_edge);
}

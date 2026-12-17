shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform float flash = 0.;
uniform float pursuit = 0.;
uniform bool concealed = false;
uniform bool decoy = false;

void fragment() {
	vec3 base = COLOR.rgb;
	float rim = pow(1. - clamp(abs(dot(NORMAL,VIEW)),0.,1.), 2.6);
	vec3 edge = vec3(.42,.36,.95);
	// Keep eyes and steel luminous in shadow. The scarf has a softer edge.
	float ice = step(.62,base.g) * step(.7,base.b);
	float silk = step(.54,base.r) * (1.-step(.22,base.g));
	vec3 glow = base * (ice * 1.45 + silk * .34) + edge * rim * .27;
	if (concealed) {
		// Screen-door the core, preserving the outline and opaque blade edge.
		// Depth remains valid when a golem and several limbs overlap.
		float dither = mod(floor(FRAGCOORD.x) + floor(FRAGCOORD.y) * 3., 4.);
		if (dither > 1. + 2. * (rim + ice)) { discard; }
		base = mix(base, vec3(.045,.088,.34), .78);
		glow = vec3(.13,.62,1.0) * (rim * 1.35 + .1 + .4 * ice);
	}
	// Fade all materials together so the weapon and cloth never float
	// loose in the ink. At full shade the rig gives way to the wake.
	if (pursuit > 0. && !decoy) {
		base = mix(base,vec3(.009,.006,.034),pursuit);
		glow = mix(glow,vec3(.14,.07,.42) * rim,pursuit);
	}
	if (decoy) {
		glow = vec3(.4,.048,.015) * rim;
	}
	ALBEDO = mix(base,vec3(1.,.92,.78),flash);
	EMISSION = glow + vec3(1.65) * flash;
	ROUGHNESS = .57;
	METALLIC = .11 + ice * .33;
}

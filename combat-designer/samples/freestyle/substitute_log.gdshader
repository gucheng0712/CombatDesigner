shader_type spatial;
render_mode cull_back, depth_prepass_alpha, specular_disabled;

uniform float radius;
uniform float opacity = 1.0;
varying vec3 wood;
varying float cap;

void vertex() {
	wood = VERTEX;
	cap = abs(NORMAL.y);
}

void fragment() {
	// Long, slightly crooked facets in the bark, cut cleanly at the rim.
	float angle = atan(wood.z, wood.x);
	float grain = angle * 14.0 + .55*sin(5.0*wood.y + angle*3.0) + .80*cos(5.*angle);
	grain += .15*sin(11.*wood.y - angle*7.);
	float light = .46 + .12*cos(grain) + .13*sin(5.*angle) + .10*sin(3.*grain + wood.y);
	float groove = smoothstep(.82, .99, cos(grain + 2.7));
	vec3 brown = mix(vec3(.087,.021,.009), vec3(.36,.139,.050), light);
	brown *= (1.0 - .36*groove) * (.89 + .21*wood.y);
	if (cap > .5) {
		float r = length(wood.xz) / (wood.y > 0. ? radius*.94 : radius);
		float rings = length(wood.xz + vec2(.018,.008)) + .004*sin(4.*angle);
		float band = smoothstep(.50,.95,cos(rings*106.));
		vec3 cut = mix(vec3(.88,.54,.24),vec3(.56,.255,.085),band);
		brown = mix(cut, brown, smoothstep(.79,.85,r));
	}
	ALBEDO = brown;
	ROUGHNESS = .95;
	ALPHA = opacity;
}

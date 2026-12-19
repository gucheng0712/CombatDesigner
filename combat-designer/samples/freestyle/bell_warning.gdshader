shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform bool bell;
uniform bool crush;
uniform bool echo;
uniform bool locked;
uniform float charge;
uniform float impact = -1.0;
varying vec2 local;
varying vec2 floor_xz;

void vertex() {
	local = VERTEX.xz;
	floor_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float ink(float d, float w) {
	return 1.0 - smoothstep(w, w + .012, abs(d));
}

void fragment() {
	float r = length(local);
	float a = atan(local.y, local.x + .00001);
	float inside = 1.0 - smoothstep(.98, 1., r);
	// The solid rim is always the real boundary. Only the second line moves.
	float rim = ink(r-.983, .014);
	float detail = 0.;
	float flash = 0.;
	if (bell || crush) {
		float teeth = step(.975, cos(a*24.));
		float spokes = step(.98, cos(a*4.));
		if (echo) {
			// Eight bright sectors count down the return strike without
			// moving the actual boundary. The last beat points inward.
			float turn = fract(a/TAU+.25);
			float segment = step(.085,fract(turn*8.));
			float left = step(charge,turn);
			rim = max(rim,.7 * ink(r-.957,.019));
			detail = ink(r-.857,.038)*segment*mix(.08,1.,left);
			teeth = 0.;
			spokes = 0.;
			if (locked && impact < 0.) {
				vec2 q = abs(local);
				float axis = min(q.x,q.y);
				float head = .68 - .32*smoothstep(.79,1.,charge);
				float dart = ink(max(q.x,q.y)-axis-head,.024)*(1.-smoothstep(.12,.19,axis));
				detail = max(detail,dart);
			}
		} else if (!locked) {
			rim *= step(-.49, cos(a*(crush ? 8. : 16.)));
		}
		detail = max(detail,max(teeth * ink(r-.925,.04), spokes * ink(r-.819,.085)));
		float closing = .89 * (1.0-charge) + .093;
		if (!echo) detail = max(detail, .83 * ink(r-closing,.008));
		if (crush) detail = max(detail, ink(abs(local.x)-abs(local.y),.018)*step(r,.47));
		if (impact >= 0.) {
			float split = abs(fract(a*1.11+r*.28+sin(r*23.)*.035)-.5);
			flash = max(ink(split*r,.008)*inside, ink(r-.12-impact*1.25,.046));
		}
	} else {
		float tip = local.y - abs(local.x)*.87 + charge*.54;
		detail = max(ink(tip,.033),ink(tip-.22,.024)) * (1.-smoothstep(.30,.52,abs(local.x)));
		rim *= .7 + .3 * step(local.y, .0);
	}
	float tint = locked ? .21 : .06;
	if (echo) tint = locked ? .34 : .135;
	float fade = 1. - smoothstep(.33,1.,impact);
	vec3 paint = bell ? vec3(1.8,.53,.019) : vec3(1.15,.095,.017);
	if (locked) paint = bell ? vec3(2.8,.21,.01) : vec3(2.95,.028,.01);
	if (crush) paint = locked ? vec3(2.9,.03,.14) : vec3(1.86,.062,.31);
	if (echo) paint = locked ? vec3(3.,.004,.15) : vec3(1.36,.02,1.);
	ALBEDO = mix(paint,vec3(3.,1.96,.5),max(detail,flash));
	ALPHA = max(max(rim,detail),max(tint*inside,flash))*fade*step(max(abs(floor_xz.x),abs(floor_xz.y)),6.32);
}

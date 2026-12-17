shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform vec2 angles;
uniform float reach;
uniform float radius;
uniform float charge;
uniform float swing;
uniform bool locked;
varying vec2 point;
varying vec2 world_xz;

void vertex() {
	point = VERTEX.xz * length(MODEL_MATRIX[0].xyz);
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.)).xz;
}

void fragment() {
	// Union of the contact disks traced by the revolving fist.
	float angle = atan(-point.x, -point.y);
	float mid = (angles.x + angles.y)*.5;
	float half_span = abs(angles.y - angles.x)*.5;
	float delta = abs(mod(angle-mid+PI, TAU)-PI);
	float d = length(point);
	float closest = sqrt(max(0., d*d + reach*reach - 2.*d*reach*cos(max(0.,delta-half_span))));
	float outline = 1.-smoothstep(.022,.044,abs(closest-radius));
	float path = (1.-smoothstep(.015,.04,abs(d-reach))) * step(delta,half_span*charge);
	float fill = (1.-smoothstep(radius-.04,radius,closest)) * (.07 + .12*charge);
	float front = mix(angles.x,angles.y,swing);
	float glow = step(.001,swing) * smoothstep(.91,1.,cos(angle-front)) * step(closest,radius);
	ALBEDO = mix(locked ? vec3(1.,.055,.006) : vec3(1.,.37,.02),vec3(1.,.75,.21),glow);
	ALPHA = max(max(fill,glow*.55),max(outline*.98,path*.7)) * step(max(abs(world_xz.x),abs(world_xz.y)),6.32);
}

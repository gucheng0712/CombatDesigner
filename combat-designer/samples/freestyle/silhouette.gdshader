shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_back, shadows_disabled;
uniform float amount = 0.;
void fragment() {
	float edge = pow(1. - abs(dot(NORMAL, VIEW)), 2.);
	ALBEDO = mix(vec3(.025,.51,.56), vec3(.7,1.,1.), edge);
	ALPHA = amount * (.13 + edge * .69);
}

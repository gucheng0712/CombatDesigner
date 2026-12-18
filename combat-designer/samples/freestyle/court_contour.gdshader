shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_back, shadows_disabled;
uniform float amount = 0.;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;

void fragment() {
	// Reverse Z. Ignore the visible surface and small self-occlusions
	// between armour pieces. The arena uses an orthographic camera.
	float near_depth = textureLod(scene_depth, SCREEN_UV, 0.).r;
	float behind = (near_depth - FRAGCOORD.z) * abs(INV_PROJECTION_MATRIX[2][2]);
	float edge = pow(1. - abs(dot(NORMAL, VIEW)), 1.65);
	ALBEDO = mix(vec3(.018,.55,.58), vec3(.58,1.,1.), edge);
	ALPHA = amount * smoothstep(.13,.41,behind) * (.052 + edge * .82);
}

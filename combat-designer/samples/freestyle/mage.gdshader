shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform float flash = 0.;
uniform vec4 rune : source_color = vec4(.18,.82,1.,0.);
void fragment() {
	vec3 base = COLOR.rgb;
	float rim = pow(1. - clamp(abs(dot(NORMAL,VIEW)),0.,1.), 2.6);
	float gem = step(.56,base.g) * step(.76,base.b) * (1.-step(.22,base.r));
	float gold = step(.65,base.r) * (1.-step(.22,base.b));
	vec3 shine = mix(vec3(.25,.64,1.),rune.rgb,rune.a);
	ALBEDO = mix(base,vec3(1.,.93,.78),flash);
	EMISSION = mix(base,rune.rgb,rune.a) * gem * 1.6 + shine * rim * (.21+.78*rune.a) + vec3(1.8) * flash;
	METALLIC = gold*.52 + .09;
	ROUGHNESS = .63-gold*.24;
}

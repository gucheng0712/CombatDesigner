shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D atlas : source_color,filter_linear_mipmap;
uniform vec3 accent : source_color = vec3(0.06, 0.85, 0.73);
uniform vec3 steel : source_color = vec3(0.13, 0.38, 0.45);
uniform float flash = 0.0;

void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL,VIEW),0.0,1.0), 3.0);
	vec3 tex = texture(atlas, UV).rgb;
	float value = max(tex.r, max(tex.g,tex.b));
	float red = step(tex.g*3.2 + 0.08, tex.r) * step(tex.b*3.2+0.08, tex.r);
	float gray = 1.0 - smoothstep(.08,.24,abs(tex.r-tex.b));
	vec3 base = mix(tex,steel * (.04 + value*value*1.8),gray);
	base = mix(base,accent * (.02 + value*.52),red);
	float metal = gray * .44;
	float halo = .085*red;
	ALBEDO = mix(base,vec3(1.0, .95, .8),flash);
	METALLIC = metal;
	ROUGHNESS = .47;
	vec3 hit = vec3(1.8);
	EMISSION = base*halo*2.0 + rim*(accent*.46) + hit*flash;
}

shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

uniform vec3 felt : source_color = vec3(0.06, 0.35, 0.32);
uniform vec3 trim : source_color = vec3(0.82, 0.67, 0.39);

void fragment() {
	vec2 p = (UV - 0.5) * vec2(12.0, 10.0);
	float grain = fract(52.982 * fract(dot(FRAGCOORD.xy, vec2(0.06711, 0.00584))));
	float light = exp(-dot(p, p) * 0.21);
	vec3 cloth = felt * (0.32 + light * 0.78 + (grain - 0.5) * 0.085);
	float radius = length(p * vec2(0.78, 1.0));
	float line = min(abs(radius - 1.99), abs(radius - 2.035));
	float ink = 1.0 - smoothstep(0.002, 0.002 + fwidth(radius), line);
	ALBEDO = mix(cloth, trim, ink * 0.38);
}

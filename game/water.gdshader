shader_type spatial;
uniform sampler2D waves : repeat_enable, filter_linear_mipmap;
uniform vec3 colour : source_color = vec3(0.10, 0.22, 0.30);
varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 a = texture(waves, world.xz / 37.0 + TIME * vec2(0.018, 0.006)).rg;
	vec2 b = texture(waves, world.zx / 13.0 - TIME * vec2(0.011, 0.024)).rg;
	vec2 slope = (a + b - 1.0) * 0.55;
	vec3 n = normalize(vec3(slope.x, 1.0, slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	ALBEDO = colour;
	ROUGHNESS = 0.18;
	EMISSION = vec3(0.55, 0.34, 0.30) * fresnel * 0.55;
}

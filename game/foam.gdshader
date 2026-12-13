shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
// Breaking waves beside the sea wall. UV.x = metres along the coast, UV.y = 0 wall .. 1 open sea.
uniform sampler2D waves : repeat_enable, filter_linear_mipmap;

void fragment() {
	float n = texture(waves, vec2(UV.x / 23.0, UV.y * 0.7 + TIME * 0.05)).r;
	float roll = 0.5 + 0.5 * sin(UV.y * 17.0 + TIME * 1.7 + n * 7.0);
	float a = smoothstep(0.55, 1.0, roll) * smoothstep(0.35, 0.65, n) * (1.0 - UV.y);
	ALBEDO = vec3(0.93, 0.90, 0.90);
	ALPHA = clamp(a * 1.6, 0.0, 0.9);
}

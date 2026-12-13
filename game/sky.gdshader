shader_type sky;
// Colombo evening: orange over the sea in the west, blue in the east.
uniform sampler2D clouds : repeat_enable, filter_linear_mipmap;

void sky() {
	vec3 dir = EYEDIR;
	float h = clamp(dir.y, 0.0, 1.0);
	float west = pow(clamp(dot(normalize(dir.xz + vec2(0.0001)), vec2(-0.97, 0.24)) * 0.5 + 0.5, 0.0, 1.0), 2.0);
	vec3 horizon = mix(vec3(0.55, 0.55, 0.74), vec3(1.0, 0.52, 0.20), west);
	vec3 middle = mix(vec3(0.34, 0.45, 0.74), vec3(0.82, 0.48, 0.52), west);
	vec3 top = vec3(0.16, 0.27, 0.55);
	vec3 col = mix(horizon, middle, smoothstep(0.0, 0.2, h));
	col = mix(col, top, smoothstep(0.15, 0.65, h));
	vec2 uv = dir.xz / (dir.y + 0.18);
	float n = texture(clouds, uv * 0.16).r * 0.65 + texture(clouds, uv * 0.53).r * 0.35;
	float cloud = smoothstep(0.48, 0.72, n) * smoothstep(0.01, 0.1, dir.y);
	vec3 lit = mix(vec3(0.42, 0.37, 0.55), vec3(1.0, 0.60, 0.36), west * (1.0 - h));
	col = mix(col, lit, cloud * 0.85);
	float sun = max(dot(dir, LIGHT0_DIRECTION), 0.0);
	col += vec3(1.0, 0.65, 0.3) * (pow(sun, 600.0) * 2.0 + pow(sun, 20.0) * 0.25);
	if (dir.y < 0.0) {
		col = mix(horizon, vec3(0.16, 0.20, 0.28), smoothstep(0.0, 0.15, -dir.y));
	}
	COLOR = col;
}

shader_type spatial;
render_mode unshaded;

varying vec2 water_position;

void vertex() {
	water_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 p = water_position;
	float swells = sin(p.x * 0.7 + p.y * 0.34 - TIME * 1.1)
		* sin(p.y * 1.25 - p.x * 0.32 + TIME * 0.46);
	float ripples = sin(p.x * 2.9 + p.y * 2.18 + swells * 0.8 - TIME * 1.4);
	float glints = smoothstep(0.81, 1.0, ripples * swells);
	float distance_fade = 1.0 - smoothstep(36.0, 130.0, length(VERTEX));
	ALBEDO = mix(vec3(0.037, 0.154, 0.220), vec3(0.073, 0.255, 0.309), 0.5 + 0.5 * swells)
		+ vec3(0.08, 0.13, 0.12) * glints * distance_fade;
}

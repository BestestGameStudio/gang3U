shader_type spatial;
render_mode cull_disabled;

varying vec3 point;
varying vec3 ground_tone;
varying vec3 world_normal;

float hash(vec2 tile) {
	return fract(sin(dot(tile, vec2(127.1, 311.7))) * 43758.5453);
}

float noise_2d(vec2 p) {
	vec2 cell = floor(p);
	vec2 t = fract(p);
	t = t * t * (3.0 - 2.0 * t);
	return mix(
		mix(hash(cell), hash(cell + vec2(1.0, 0.0)), t.x),
		mix(hash(cell + vec2(0.0, 1.0)), hash(cell + 1.0), t.x),
		t.y
	);
}

void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ground_tone = COLOR.rgb;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec2 pixel = floor(point.xz * 27.0) / 27.0;
	float patches = noise_2d(pixel * 0.45);
	float flecks = hash(floor(point.xz * 27.0));
	flecks = mix(flecks, 0.5, smoothstep(0.025, 0.095, length(fwidth(point.xz))));
	float sand = smoothstep(0.19, 0.33, ground_tone.r - ground_tone.g);
	float ripples = sin(pixel.x * 4.0 + pixel.y * 5.2 + noise_2d(pixel * 0.45) * 4.0);
	float vertical = 1.0 - abs(world_normal.y);
	float rock_bands = sin(point.y * 16.0 + noise_2d(point.xz * 0.9) * 3.0);
	ALBEDO = ground_tone * (0.79 + 0.32 * patches + 0.21 * flecks
		+ 0.043 * ripples * sand + 0.077 * rock_bands * vertical);
	ROUGHNESS = 0.96;
}

shader_type canvas_item;
render_mode unshaded;

uniform vec2 vision_origin;
uniform float clear_radius = 110.0;
uniform float sight_radius = 300.0;

varying vec2 local_position;

void vertex() {
	local_position = VERTEX;
}

void fragment() {
	float radius = distance(local_position, vision_origin);
	float darkness = 0.90 * smoothstep(clear_radius, sight_radius, radius);
	darkness += 0.08 * smoothstep(sight_radius, sight_radius + 130.0, radius);
	COLOR = vec4(0.005, 0.008, 0.013, darkness);
}

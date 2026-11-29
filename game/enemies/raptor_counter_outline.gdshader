shader_type canvas_item;
render_mode unshaded;

uniform vec4 outline_color : source_color;
uniform vec4 frame_uv_bounds;

float frame_alpha(sampler2D sheet, vec2 uv) {
	vec2 bounded_uv = clamp(uv, frame_uv_bounds.xy, frame_uv_bounds.zw);
	return texture(sheet, bounded_uv).a * float(all(equal(uv, bounded_uv)));
}

void fragment() {
	float sprite_alpha = texture(TEXTURE, UV).a;
	float outline_alpha = 0.0;
	if (sprite_alpha < 1.0) {
		for (int y = -2; y <= 2; y++) {
			for (int x = -2; x <= 2; x++) {
				vec2 offset = vec2(float(x), float(y));
				if (dot(offset, offset) <= 5.0) {
					outline_alpha = max(outline_alpha, frame_alpha(TEXTURE, UV + offset * TEXTURE_PIXEL_SIZE));
				}
			}
		}
	}
	COLOR = vec4(outline_color.rgb, outline_color.a * outline_alpha * (1.0 - sprite_alpha));
}

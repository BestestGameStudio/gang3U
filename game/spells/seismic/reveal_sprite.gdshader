shader_type canvas_item;
render_mode unshaded;
uniform sampler2D sprite_texture : filter_nearest;
uniform vec4 frame_uv = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec2 frame_size = vec2(64.0);
uniform vec2 facing = vec2(1.0);
uniform float border = 2.0;
float alpha_at(vec2 p) {
 if (any(lessThan(p, vec2(0.0))) || any(greaterThan(p, vec2(1.0)))) return 0.0;
 return texture(sprite_texture, frame_uv.xy + p * frame_uv.zw).a;
}
void fragment() {
 vec2 p = (UV * (frame_size + 2.0 * border) - border) / frame_size;
 if (facing.x < 0.0) p.x = 1.0 - p.x;
 if (facing.y < 0.0) p.y = 1.0 - p.y;
 vec2 d = vec2(border) / frame_size;
 float a = alpha_at(p);
 float edge = max(max(alpha_at(p + vec2(d.x, 0.0)), alpha_at(p - vec2(d.x, 0.0))), max(alpha_at(p + vec2(0.0, d.y)), alpha_at(p - vec2(0.0, d.y))));
 edge = max(edge, max(max(alpha_at(p + d), alpha_at(p - d)), max(alpha_at(p + vec2(d.x, -d.y)), alpha_at(p + vec2(-d.x, d.y)))));
 vec4 c = texture(sprite_texture, frame_uv.xy + clamp(p, vec2(0.0), vec2(1.0)) * frame_uv.zw);
 COLOR = vec4(mix(vec3(1.0), c.rgb, a), max(a, edge));
}

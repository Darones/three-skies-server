shader_type spatial;
render_mode unshaded, blend_mul, depth_draw_never, cull_disabled, shadows_disabled;

// Soft contact shadow for the inventory showcase. Multiply blending darkens the
// plinth without touching the viewport alpha, so it also works on low/medium
// where the arena has no real-time shadows. Driven by UV only: no texture.
uniform float strength : hint_range(0.0, 1.0) = 0.6;
uniform float inner : hint_range(0.0, 0.8) = 0.12;
uniform float outer : hint_range(0.2, 1.0) = 0.95;

void fragment() {
	vec2 p = UV - vec2(0.5);
	float d = length(p) * 2.0;
	float shade = mix(1.0 - strength, 1.0, smoothstep(inner, outer, d));
	ALBEDO = vec3(shade);
	ALPHA = 1.0;
}

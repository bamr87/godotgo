// A hazard that should look dangerous from across the sector: laser bars,
// turret shots and live floor panels. Unshaded and brighter than white, so the
// environment's glow blooms it.
shader_type spatial;
render_mode unshaded;

uniform vec3 color : source_color = vec3(1.0, 0.12, 0.08);
uniform float strength = 3.2;
uniform float level : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	float flicker = 0.85 + 0.15 * sin(TIME * 38.0 + UV.x * 30.0);
	ALBEDO = color * mix(0.12, strength * flicker, level);
}

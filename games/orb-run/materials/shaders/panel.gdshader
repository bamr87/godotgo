// Walkable surface: a dark plate with a glowing outline round its edge and a
// faint grid, so the lip of every platform reads at a glance in first person.
// One material is shared by every plate; each plate passes its own size.
shader_type spatial;

uniform vec3 base_color : source_color = vec3(0.06, 0.08, 0.11);
uniform vec3 line_color : source_color = vec3(0.2, 0.85, 1.0);
uniform vec3 alarm_color : source_color = vec3(1.0, 0.24, 0.08);
uniform float alarm : hint_range(0.0, 1.0) = 0.0;
uniform float edge_width = 0.1;
uniform float grid_step = 2.0;
uniform float emission_strength = 2.4;
instance uniform vec2 size_m = vec2(2.0, 2.0);

void fragment() {
	vec2 p = UV * size_m;
	vec2 to_edge = min(p, size_m - p);
	float edge = 1.0 - smoothstep(edge_width * 0.55, edge_width, min(to_edge.x, to_edge.y));
	vec2 g = abs(fract(p / grid_step + 0.5) - 0.5) * grid_step;
	float grid = (1.0 - smoothstep(0.012, 0.03, min(g.x, g.y))) * 0.1;
	float lines = max(edge, grid);
	float pulse = 0.85 + 0.15 * sin(TIME * (2.0 + alarm * 7.0));
	vec3 glow = mix(line_color, alarm_color, alarm);
	ALBEDO = mix(base_color, glow, lines * 0.55);
	EMISSION = glow * lines * emission_strength * pulse;
	METALLIC = 0.55;
	ROUGHNESS = 0.42;
}

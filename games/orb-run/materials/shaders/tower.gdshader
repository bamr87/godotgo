// The skyline beyond the course: dark blocks with a scatter of lit windows,
// picked by hashing each window's position so no texture is needed.
shader_type spatial;

uniform vec3 window_color : source_color = vec3(1.0, 0.74, 0.38);
uniform vec3 alarm_color : source_color = vec3(1.0, 0.2, 0.08);
uniform float alarm : hint_range(0.0, 1.0) = 0.0;

varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 wall = abs(world_normal.x) > 0.5 ? world_position.zy : world_position.xy;
	vec2 scaled = wall / vec2(1.8, 2.4);
	vec2 cell = floor(scaled);
	vec2 f = fract(scaled);
	float inside = step(0.22, f.x) * step(f.x, 0.78) * step(0.3, f.y) * step(f.y, 0.75);
	float lit = step(0.7, hash(cell)) * inside * step(abs(world_normal.y), 0.5);
	ALBEDO = vec3(0.035, 0.04, 0.055);
	EMISSION = mix(window_color, alarm_color, alarm) * lit * 1.3;
	ROUGHNESS = 0.9;
}

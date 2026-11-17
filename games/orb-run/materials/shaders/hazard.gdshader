// The hazard under the sector: slow blue coolant in the heist, fast orange
// plasma in the escape. `heat` blends between the two.
shader_type spatial;

uniform float heat : hint_range(0.0, 1.0) = 0.0;
uniform vec3 cool_low : source_color = vec3(0.02, 0.06, 0.22);
uniform vec3 cool_high : source_color = vec3(0.12, 0.6, 0.95);
uniform vec3 hot_low : source_color = vec3(0.45, 0.03, 0.01);
uniform vec3 hot_high : source_color = vec3(1.0, 0.62, 0.12);

varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float swell(vec2 p, float t) {
	return sin(p.x * 0.9 + t) * sin(p.y * 1.1 - t * 0.8)
		+ 0.5 * sin((p.x + p.y) * 2.3 + t * 1.7)
		+ 0.25 * sin(p.x * 4.7 - p.y * 3.9 - t * 2.3);
}

void fragment() {
	float t = TIME * (0.5 + heat * 1.5);
	float n = swell(world_position.xz * 0.3, t) * 0.5 + 0.5;
	float veins = smoothstep(0.5, 0.95, n);
	vec3 low = mix(cool_low, hot_low, heat);
	vec3 high = mix(cool_high, hot_high, heat);
	vec3 color = mix(low, high, veins);
	ALBEDO = color * 0.35;
	EMISSION = color * (0.8 + heat * 1.8) * (0.5 + veins);
	ROUGHNESS = 0.2;
	METALLIC = 0.0;
}

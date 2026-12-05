// The membrane inside the exit gate: a dim smear while the gate is shut, a
// bright swirl once `power` reaches 1.
shader_type spatial;
render_mode unshaded, cull_disabled;

uniform float power : hint_range(0.0, 1.0) = 0.0;
uniform vec3 shut_color : source_color = vec3(0.3, 0.34, 0.42);
uniform vec3 open_color : source_color = vec3(0.3, 1.0, 0.55);

void fragment() {
	vec2 c = UV - 0.5;
	float r = length(c) * 2.0;
	float angle = atan(c.y, c.x);
	float swirl = sin(angle * 5.0 + r * 9.0 - TIME * (1.0 + power * 3.0)) * 0.5 + 0.5;
	float mask = 1.0 - smoothstep(0.82, 1.0, r);
	vec3 color = mix(shut_color, open_color, power);
	ALBEDO = color * (0.3 + swirl * 0.9) * mix(0.35, 2.2, power);
	ALPHA = mask * mix(0.3, 0.92, power);
}

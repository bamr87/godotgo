// Jump pads and boost strips. `radial` draws rings closing on the centre (up
// you go); otherwise chevrons run towards the mesh's -Z, which is the way a
// boost strip is turned to face.
shader_type spatial;

uniform vec3 color : source_color = vec3(0.55, 1.0, 0.3);
uniform float speed = 1.8;
uniform bool radial = true;

void fragment() {
	vec2 c = UV - 0.5;
	float v = radial
		? length(c) * 5.0 + TIME * speed
		: (UV.y - abs(c.x) * 0.9) * 4.0 + TIME * speed;
	float band = smoothstep(0.3, 0.42, abs(fract(v) - 0.5));
	ALBEDO = mix(vec3(0.04, 0.05, 0.06), color, band * 0.6);
	EMISSION = color * band * 2.6;
	METALLIC = 0.3;
	ROUGHNESS = 0.5;
}

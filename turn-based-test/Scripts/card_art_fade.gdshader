shader_type canvas_item;

void fragment() {
	float fade = smoothstep(0.0, 1.0, UV.x);
	COLOR.a *= 1.0 - fade;
}

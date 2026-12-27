shader_type canvas_item;

// RGB mark shadow, base and highlight pixels on the full animation atlas.
uniform sampler2D team_mask : filter_nearest, repeat_disable;
uniform vec4 shadow_color : source_color;
uniform vec4 base_color : source_color;
uniform vec4 highlight_color : source_color;

void fragment() {
	vec3 mask = texture(team_mask, UV).rgb;
	if (max(mask.r, max(mask.g, mask.b)) > 0.5) {
		COLOR.rgb = mask.r * shadow_color.rgb
			+ mask.g * base_color.rgb
			+ mask.b * highlight_color.rgb;
	}
}

class_name FloatingText
extends Label

const RISE := 46.0

## Единственная точка создания всплывающего текста.
## hold > 0 → текст поднимается, висит, затем тает (для статусов).
static func spawn(tree: SceneTree, world_pos: Vector2, text: String,
		color: Color, size := 16, hold := 0.0) -> void:
	var l := FloatingText.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.95))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.top_level = true
	l.z_index = 200
	tree.root.add_child(l)
	l.global_position = world_pos + Vector2(randf_range(-10.0, 10.0), -14.0)

	var t := l.create_tween()
	t.tween_property(l, "position:y", l.position.y - RISE, 0.3).set_ease(Tween.EASE_OUT)
	if hold > 0.0:
		t.tween_interval(hold)
	t.tween_property(l, "modulate:a", 0.0, 0.35).set_ease(Tween.EASE_IN)
	t.tween_callback(l.queue_free)

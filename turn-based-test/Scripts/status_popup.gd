class_name StatusPopup
extends FloatingText

const STATUS_COLOR := Color(0.78, 0.60, 0.95)
const STATUS_DURATION := 1.5

static func spawn(tree: SceneTree, world_pos: Vector2, status_name: String):
	var l:  StatusPopup=  StatusPopup.new() 
	l.text = status_name
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", STATUS_COLOR)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.95))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.top_level = true
	l.z_index = 200
	tree.root.add_child(l)
	l.global_position = world_pos + Vector2(0.0, -20.0)

	var t := l.create_tween().set_parallel(true)
	t.tween_property(l, "position:y", l.position.y - RISE, STATUS_DURATION).set_ease(Tween.EASE_OUT)
	t.tween_property(l, "modulate:a", 0.0, STATUS_DURATION).set_ease(Tween.EASE_IN)
	t.chain().tween_callback(l.queue_free)

class_name StatusPopup
extends RefCounted

const STATUS_COLOR := Color(0.78, 0.60, 0.95)

static func spawn(tree: SceneTree, world_pos: Vector2, status_name: String) -> void:
	# hold 0.6 → поднимается, висит ~0.6с, тает: игрок успевает прочитать
	FloatingText.spawn(tree, world_pos, status_name.to_upper(), STATUS_COLOR, 14, 0.6)

extends Camera2D

@export var grid_tiles: Vector2i = Vector2i(8, 8)
@export var tile_size: int = 32
@export_range(0.5, 1.0) var fit_padding: float = 0.95
# Used only if CombatUI isn't found
@export var fallback_top_margin: float = 96.0
@export var fallback_bottom_margin: float = 184.0

func _ready() -> void:
	get_tree().root.size_changed.connect(_update_zoom)
	_update_zoom()

func _update_zoom() -> void:
	var window_size := get_viewport().get_visible_rect().size
	var top := fallback_top_margin
	var bottom := fallback_bottom_margin

	var ui := get_tree().root.find_child("CombatUI", true, false)
	if ui and ui.has_method("get_ui_margins"):
		var margins: Vector2 = ui.get_ui_margins()
		top = margins.x
		bottom = margins.y

	# Free vertical band between queue bar (top) and stats bar (bottom)
	var band_height: float = maxf(window_size.y - top - bottom, 100.0)
	var grid_pixel_size := Vector2(grid_tiles.x * tile_size, grid_tiles.y * tile_size)

	var final_scale: float = minf(window_size.x / grid_pixel_size.x, band_height / grid_pixel_size.y) * fit_padding
	zoom = Vector2(final_scale, final_scale)

	# Center the grid inside the band, not the whole window.
	# Screen pos of world point p = (p - camera_pos) * zoom + window/2
	var grid_center := grid_pixel_size / 2.0
	var band_center := Vector2(window_size.x / 2.0, top + band_height / 2.0)
	global_position = grid_center + (window_size / 2.0 - band_center) / final_scale

	print("📷 Camera fit: zoom=", zoom, " pos=", global_position)

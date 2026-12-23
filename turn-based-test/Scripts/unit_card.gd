class_name UnitCard
extends PanelContainer

const CARD_SIZE := Vector2(320, 104)

var _actor: Actor = null
var portrait: TextureRect
var name_label: Label
var hp_bar: ProgressBar
var hp_label: Label
var armor_bar: ProgressBar
var armor_label: Label
var _hp_fill := StyleBoxFlat.new()
var _armor_fill := StyleBoxFlat.new()
var _sb: StyleBoxFlat # 🆕 Stored reference for dynamic border updates

func _ready() -> void:
	custom_minimum_size = CARD_SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_sb = StyleBoxFlat.new()
	_sb.bg_color = Color(0.06, 0.05, 0.04, 0.72)
	_sb.border_color = Color(0.72, 0.55, 0.25, 0.75) # Default fallback
	_sb.set_border_width_all(3)                      # 🆕 3px border
	_sb.set_corner_radius_all(3)                     # 🆕 3px corner radius
	_sb.set_content_margin_all(10)
	add_theme_stylebox_override("panel", _sb)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	add_child(row)

	portrait = TextureRect.new()
	portrait.custom_minimum_size = Vector2(64, 64)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(portrait)

	var info := VBoxContainer.new()
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 5)
	row.add_child(info)

	name_label = Label.new()
	name_label.add_theme_font_size_override("font_size", 15)
	name_label.add_theme_color_override("font_color", Color(0.95, 0.88, 0.7))
	info.add_child(name_label)

	# Armor on top, HP on bottom
	info.add_child(_make_bar_row(false))  # Armor
	info.add_child(_make_bar_row(true))   # HP

func _make_bar_row(is_hp: bool) -> Control:
	var container := Control.new()
	container.custom_minimum_size = Vector2(0, 16)
	container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.10, 0.10, 0.13, 0.9)
	bg.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", bg)

	var fill := _hp_fill if is_hp else _armor_fill
	fill.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("fill", fill)
	container.add_child(bar)

	var val := Label.new()
	val.text = "0/0"
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	val.add_theme_font_size_override("font_size", 11)
	val.add_theme_color_override("font_color", Color.WHITE)
	val.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	val.add_theme_constant_override("shadow_offset_x", 1)
	val.add_theme_constant_override("shadow_offset_y", 1)
	val.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.add_child(val)
	val.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	if is_hp:
		hp_bar = bar; hp_label = val
	else:
		armor_bar = bar; armor_label = val
	return container

func bind(actor: Actor) -> void:
	_actor = actor
	if actor == null: return
	name_label.text = actor.class_data.display_name if actor.class_data else actor.name
	if actor.class_data and actor.class_data.sprite_texture:
		portrait.texture = actor.class_data.sprite_texture
	
	# 🆕 Update border color based on faction
	if _sb:
		_sb.border_color = Color("#38BDF8") if actor.is_friendly else Color("#EF4444")
	
	refresh()

func refresh() -> void:
	if _actor == null or not is_instance_valid(_actor): return
	var max_hp := maxi(_actor.max_health, 1)
	hp_bar.max_value = max_hp
	hp_bar.value = _actor.current_health
	hp_label.text = "%d/%d" % [_actor.current_health, max_hp]
	var frac := float(_actor.current_health) / float(max_hp)
	_hp_fill.bg_color = Color(0.30, 0.80, 0.32).lerp(Color(0.86, 0.22, 0.20), 1.0 - clampf(frac * 2.0, 0.0, 1.0))

	var armor_max := maxi(maxi(_actor.max_armor, _actor.current_armor), 1)
	armor_bar.max_value = armor_max
	armor_bar.value = _actor.current_armor
	armor_label.text = "%d/%d" % [_actor.current_armor, armor_max]
	_armor_fill.bg_color = Color(1.0, 0.80, 0.35) if _actor.current_armor > _actor.max_armor else Color(0.55, 0.66, 0.85)

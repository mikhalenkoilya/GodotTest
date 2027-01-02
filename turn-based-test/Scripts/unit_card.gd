class_name UnitCard
extends PanelContainer

const CARD_SIZE := Vector2(320, 208)
const CARD_PADDING := 10
const ART_SIZE := CARD_SIZE.y - 2 * CARD_PADDING
const INFO_WIDTH := 153

var _unit: UnitState = null
var portrait: TextureRect
var name_label: Label
var hp_bar: ProgressBar
var hp_label: Label
var armor_bar: ProgressBar
var armor_label: Label
var status_label: Label
var injury_label: Label
var forecast_label := Label.new()
var _hp_fill := StyleBoxFlat.new()
var _armor_fill := StyleBoxFlat.new()
var _bonus_armor := Panel.new()
var _armor_loss := ColorRect.new()
var _hp_loss := ColorRect.new()
var _sb: StyleBoxFlat # 🆕 Stored reference for dynamic border updates

func _ready() -> void:
	set_process(false)
	custom_minimum_size = CARD_SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_sb = StyleBoxFlat.new()
	_sb.bg_color = Color(0.06, 0.05, 0.04, 0.72)
	_sb.border_color = Color(0.72, 0.55, 0.25, 0.75) # Default fallback
	_sb.set_border_width_all(3)                      # 🆕 3px border
	_sb.set_corner_radius_all(3)                     # 🆕 3px corner radius
	_sb.set_content_margin_all(CARD_PADDING)
	add_theme_stylebox_override("panel", _sb)

	# Let the stats overlap the faded edge of the artwork.
	portrait = TextureRect.new()
	portrait.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	portrait.custom_minimum_size = Vector2(ART_SIZE, ART_SIZE)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var art_material := ShaderMaterial.new()
	art_material.shader = preload("res://Scripts/card_art_fade.gdshader")
	portrait.material = art_material
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(portrait)

	var info := VBoxContainer.new()
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.custom_minimum_size.x = INFO_WIDTH
	info.size_flags_horizontal = Control.SIZE_SHRINK_END
	info.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	info.add_theme_constant_override("separation", 8)
	add_child(info)

	name_label = Label.new()
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override("font_size", 14)
	name_label.add_theme_color_override("font_color", Color(0.95, 0.88, 0.7))
	info.add_child(name_label)

	# Armor on top, HP on bottom
	info.add_child(_make_bar_row(false))  # Armor
	info.add_child(_make_bar_row(true))   # HP

	status_label = Label.new()
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.add_theme_font_size_override("font_size", 13)
	status_label.add_theme_color_override("font_color", Color("#FFD18A"))
	status_label.add_theme_constant_override("line_spacing", 1)
	status_label.clip_text = true
	status_label.hide()
	info.add_child(status_label)

	# Keep permanent risks separate from timed effects and clear of the bars.
	injury_label = Label.new()
	injury_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	injury_label.size_flags_vertical = Control.SIZE_SHRINK_END
	injury_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	injury_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	injury_label.add_theme_font_size_override("font_size", 13)
	injury_label.add_theme_color_override("font_color", Color("#FFB29E"))
	var badge := StyleBoxFlat.new()
	badge.bg_color = Color("#451614F5")
	badge.set_corner_radius_all(4)
	badge.set_content_margin_all(5)
	injury_label.add_theme_stylebox_override("normal", badge)
	injury_label.hide()
	add_child(injury_label)
	forecast_label.size_flags_horizontal = SIZE_SHRINK_BEGIN
	forecast_label.size_flags_vertical = SIZE_SHRINK_BEGIN
	forecast_label.add_theme_font_size_override("font_size", 13)
	forecast_label.add_theme_color_override("font_color", Color("#ffe395"))
	forecast_label.add_theme_constant_override("outline_size", 5)
	forecast_label.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(forecast_label)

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
	if not is_hp:
		_armor_fill.bg_color = UnitBars.ARMOR_COLOR
		var bonus_fill := StyleBoxFlat.new()
		bonus_fill.bg_color = UnitBars.ARMOR_BUFF_COLOR
		bonus_fill.set_corner_radius_all(4)
		_bonus_armor.add_theme_stylebox_override("panel", bonus_fill)
		_bonus_armor.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_child(_bonus_armor)
		_bonus_armor.anchor_bottom = 1.0
		_bonus_armor.hide()

	var loss := _hp_loss if is_hp else _armor_loss
	loss.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(loss)
	loss.anchor_bottom = 1.0
	loss.hide()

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

func bind(unit: UnitState) -> void:
	set_damage_preview(null)
	_unit = unit
	var injury := unit.class_data.injury_description if unit and unit.class_data else ""
	injury_label.text = injury.replace(" · ", "\n")
	injury_label.visible = not injury.is_empty()
	if unit == null: return
	name_label.text = unit.class_data.display_name if unit.class_data else "Unit %d" % unit.id
	portrait.texture = unit.class_data.selection_art if unit.class_data else null
	if not portrait.texture and unit.class_data:
		portrait.texture = unit.class_data.sprite_texture
	
	# 🆕 Update border color based on faction
	if _sb:
		_sb.border_color = Color("#20b666") if unit.is_friendly else Color("#e32d35")
	
	refresh()

func set_damage_preview(after: UnitState) -> void:
	forecast_label.text = ""
	_armor_loss.hide()
	_hp_loss.hide()
	if after and _unit and after.id == _unit.id:
		_show_loss(_armor_loss, armor_bar, after.armor)
		_show_loss(_hp_loss, hp_bar, after.health)
	set_process(_armor_loss.visible or _hp_loss.visible)

func _show_loss(overlay: ColorRect, bar: ProgressBar, remaining: int) -> void:
	if remaining < bar.value:
		overlay.anchor_right = bar.ratio
		overlay.anchor_left = remaining / bar.max_value
		overlay.color = UnitBars.preview_color()
		overlay.show()

func _process(_delta: float) -> void:
	_armor_loss.color = UnitBars.preview_color()
	_hp_loss.color = _armor_loss.color

func refresh() -> void:
	if _unit == null or not is_instance_valid(_unit): return
	var max_hp := maxi(_unit.max_health, 1)
	hp_bar.max_value = max_hp
	hp_bar.value = _unit.health
	hp_label.text = "%d/%d" % [_unit.health, max_hp]
	var frac := float(_unit.health) / float(max_hp)
	_hp_fill.bg_color = Color(0.30, 0.80, 0.32).lerp(Color(0.86, 0.22, 0.20), 1.0 - clampf(frac * 2.0, 0.0, 1.0))

	var armor_max := maxi(maxi(_unit.max_armor, _unit.armor), 1)
	armor_bar.max_value = armor_max
	armor_bar.value = _unit.armor
	armor_label.text = "%d/%d" % [_unit.armor, armor_max]
	var base := UnitBars.base_armor_points(_unit)
	_bonus_armor.visible = base < _unit.armor
	_bonus_armor.anchor_right = float(_unit.armor) / armor_max
	_bonus_armor.anchor_left = float(base) / armor_max

	var lines := PackedStringArray()
	if _unit.stance_skill:
		lines.append("Sword · %d ATK" % _unit.attack_damage())
	if _unit.class_data and _unit.class_data.trained:
		var role := _unit.class_data.display_name
		lines.append(ClassData.TRAINING[role][0])
		if role in ["Murmillo", "Secutor", "Hoplomachus", "Scissor", "Retiarius"]:
			lines.append("Spent" if _unit.reaction_used else ("Ready" if _unit.ready_reaction(role) else "Disabled"))
		if _unit.braced:
			lines.append("Braced −30%")
	for status in _unit.statuses:
		var turns := "turn" if status.duration == 1 else "turns"
		lines.append("%s · %d %s" % [status.status_name, status.duration, turns])
	status_label.text = "\n".join(lines)
	status_label.visible = not lines.is_empty()

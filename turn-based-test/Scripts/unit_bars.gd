class_name UnitBars
extends Node2D
## Cell-anchored HP + Armor bars below the gladiator's feet.
## Split into segments of 10 HP / Armor (last segment = the remainder), with
## segment WIDTH proportional to its points — so a full bar is always completely
## filled and never looks like the unit took damage. Armor sits ABOVE HP.
##
## Self-updating: reads the detached display state each frame, redraws only on change,
## with a short smooth fill. Ironclad armor stays yellow even below the class max.
##
## Created automatically by Actor._ready() when Actor.show_bars is true.

@export var cell_size: float = 32.0        # auto-read from the tilemap when available
@export var side_margin: float = 1.0       # inset from the cell's left/right edges
@export var bottom_margin: float = 4.0     # clearance below the cell's bottom edge
@export var armor_height: float = 3.0      # thin bars
@export var hp_height: float = 3.0
@export var gap: float = 1.0               # vertical gap between the two bars
@export var points_per_segment: float = 10.0  # 1 segment = 10 HP / Armor
@export var segment_gap: float = 1.0       # horizontal gap between segments
@export var smooth_speed: float = 14.0     # fill animation speed (0 = instant)
@export var extra_offset: Vector2 = Vector2.ZERO

const BG_COLOR := Color(0.05, 0.05, 0.08, 0.85)
const FRAME_COLOR := Color(0.0, 0.0, 0.0, 0.45)
const ARMOR_COLOR := Color(0.55, 0.66, 0.85)
const ARMOR_BUFF_COLOR := Color(1.0, 0.92, 0.12)
const HP_FULL := Color(0.30, 0.80, 0.32)
const HP_MID := Color(0.92, 0.80, 0.22)
const HP_LOW := Color(0.86, 0.22, 0.20)

var _unit: UnitState = null
var _width: float = 30.0
var _disp_hp: float = 0.0
var _disp_armor: float = 0.0
var _disp_base_armor: float = 0.0
var _last_hp: int = -1
var _last_armor: int = -1
var _last_max_hp: int = -1
var _last_armor_max: int = -1
var _last_base_armor: int = -1
var _preview: UnitState


func set_damage_preview(after: UnitState) -> void:
	_preview = after
	queue_redraw()


static func preview_color() -> Color:
	# Use the same blink phase on the fighter and the target card.
	return Color(1.0, 0.96, 0.91, 0.5 + 0.48 * cos(Time.get_ticks_msec() * TAU / 700.0))


func _ready() -> void:
	z_index = -1  # Relative to the actor, behind all standing fighters.
	_unit = (get_parent() as Actor).display_state
	_detect_cell_size()
	_layout()
	if _unit != null:
		_disp_hp = float(_unit.health)
		_disp_armor = float(_unit.armor)
		_disp_base_armor = float(base_armor_points(_unit))
	queue_redraw()


func refresh_layout() -> void:
	_detect_cell_size()
	_layout()
	queue_redraw()


func _detect_cell_size() -> void:
	if not is_inside_tree():
		return
	var tm: Node = get_tree().get_first_node_in_group("turn_manager")
	if tm == null:
		return
	var tmap: Variant = tm.get("tile_map")
	if tmap is TileMapLayer and (tmap as TileMapLayer).tile_set != null:
		cell_size = float((tmap as TileMapLayer).tile_set.tile_size.x)


func _layout() -> void:
	_width = maxf(cell_size - 2.0 * side_margin, 4.0)
	position = Vector2(0.0, cell_size * 0.5 + bottom_margin) + extra_offset


func _update_hover(mouse_in_actor: Vector2, over_ui: bool) -> void:
	var size := Vector2.ONE * cell_size
	var hovered := not over_ui and Rect2(-size * 0.5, size).has_point(mouse_in_actor)
	z_index = 1 if hovered else -1


func _process(delta: float) -> void:
	if _unit == null:
		return
	if _unit.is_dead:
		visible = false
		return

	_update_hover(get_parent().get_local_mouse_position(), get_viewport().gui_get_hovered_control() != null)

	var hp: int = _unit.health
	var armor: int = _unit.armor
	var max_hp: int = _unit.max_health
	var armor_max: int = get_armor_bar_max()
	var base_armor := base_armor_points(_unit)
	var changed: bool = (hp != _last_hp or armor != _last_armor
		or max_hp != _last_max_hp or armor_max != _last_armor_max or base_armor != _last_base_armor)
	_last_base_armor = base_armor
	_last_hp = hp
	_last_armor = armor
	_last_max_hp = max_hp
	_last_armor_max = armor_max

	var animating: bool = false
	if smooth_speed <= 0.0:
		_disp_hp = float(hp)
		_disp_armor = float(armor)
		_disp_base_armor = float(base_armor)
	else:
		var t: float = clampf(delta * smooth_speed, 0.0, 1.0)
		var nh: float = lerpf(_disp_hp, float(hp), t)
		var na: float = lerpf(_disp_armor, float(armor), t)
		var nb := lerpf(_disp_base_armor, float(base_armor), t)
		if absf(nh - float(hp)) < 0.05:
			nh = float(hp)
		if absf(na - float(armor)) < 0.05:
			na = float(armor)
		if absf(nb - base_armor) < 0.05:
			nb = float(base_armor)
		animating = (nh != _disp_hp or na != _disp_armor or nb != _disp_base_armor)
		_disp_base_armor = nb
		_disp_hp = nh
		_disp_armor = na

	if changed or animating or _preview:
		queue_redraw()


## Effective armor scale: buffs can exceed the class max, so extra segments
## appear instead of the bar overflowing past 100%.
func get_armor_bar_max() -> int:
	if _unit == null:
		return 0
	return maxi(_unit.max_armor, _unit.armor)


## Hits spend Ironclad first. During playback only the total updates per hit,
## so cap the blue portion at the pre-hit base until the next sync.
static func base_armor_points(unit: UnitState) -> int:
	for modifier in unit.modifiers:
		if modifier.source_name == IroncladAdvanceEffect.BUFF_NAME:
			return mini(unit.armor, unit.armor_base)
	return mini(unit.armor, unit.max_armor)


func _draw() -> void:
	if _unit == null:
		return
	var x: float = -_width * 0.5

	# Animate the blue boundary separately so expiring armor fades out yellow.
	var armor_max: float = float(get_armor_bar_max())
	_draw_segmented(Rect2(x, 0.0, _width, armor_height), _disp_armor, armor_max, _disp_base_armor, true, 0.0)

	# --- HP (BOTTOM), segmented, colour by remaining fraction ---
	var max_hp: float = maxf(float(_unit.max_health), 1.0)
	var hp_frac: float = clampf(_disp_hp / max_hp, 0.0, 1.0)
	_draw_segmented(Rect2(x, armor_height + gap, _width, hp_height), _disp_hp, max_hp, max_hp, false, hp_frac)


## Segments of up to `points_per_segment` points; the last holds the remainder.
## Each segment's WIDTH is proportional to its points, so value == scale_max
## fills every segment completely (a full bar never looks partially empty).
func _draw_segmented(rect: Rect2, value: float, scale_max: float, base_max: float, is_armor: bool, hp_frac: float) -> void:
	if scale_max <= 0.0:
		draw_rect(rect, BG_COLOR)
		return
	var segs: int = maxi(1, int(ceil(scale_max / points_per_segment)))
	var usable_w: float = rect.size.x - float(segs - 1) * segment_gap
	if usable_w <= 0.0:
		return
	var x: float = rect.position.x
	var seg_start: float = 0.0
	var remaining := value
	var current := value
	if _preview:
		remaining = _preview.armor if is_armor else _preview.health
		current = _unit.armor if is_armor else _unit.health
	for i in range(segs):
		var seg_points: float = minf(points_per_segment, scale_max - seg_start)
		var seg_w: float = usable_w * (seg_points / scale_max)
		var seg_rect: Rect2 = Rect2(x, rect.position.y, seg_w, rect.size.y)
		draw_rect(seg_rect, BG_COLOR)
		var frac: float = clampf((value - seg_start) / seg_points, 0.0, 1.0)
		if frac > 0.0:
			if is_armor:
				var base_frac: float = clampf((minf(value, base_max) - seg_start) / seg_points, 0.0, 1.0)
				if base_frac > 0.0:
					draw_rect(Rect2(x, rect.position.y, seg_w * base_frac, rect.size.y), ARMOR_COLOR)
				var buff_frac: float = frac - base_frac
				if buff_frac > 0.0:
					draw_rect(Rect2(x + seg_w * base_frac, rect.position.y, seg_w * buff_frac, rect.size.y), ARMOR_BUFF_COLOR)
			else:
				draw_rect(Rect2(x, rect.position.y, seg_w * frac, rect.size.y), _hp_color(hp_frac))
			if remaining < current:
				# Exclude any fill still draining from the previous hit.
				var end := clampf((current - seg_start) / seg_points, 0.0, frac)
				var kept := clampf((remaining - seg_start) / seg_points, 0.0, end)
				if kept < end:
					draw_rect(Rect2(x + seg_w * kept, rect.position.y, seg_w * (end - kept), rect.size.y), preview_color())
		draw_rect(seg_rect, FRAME_COLOR, false, 1.0)
		x += seg_w + segment_gap
		seg_start += seg_points


func _hp_color(frac: float) -> Color:
	if frac > 0.5:
		return HP_MID.lerp(HP_FULL, (frac - 0.5) * 2.0)
	return HP_LOW.lerp(HP_MID, frac * 2.0)

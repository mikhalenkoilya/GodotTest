extends Node

signal skill_selected(skill: SkillData)
signal basic_attack_selected()

const QUEUE_ICON_SIZE := Vector2(66, 66)
const QUEUE_PANEL_HEIGHT := 96
const DOCK_MARGIN := 16.0
const DOCK_HEIGHT := 64.0
const DOCK_WIDTH := 480.0
const ICON_BTN := Vector2(48, 48)

signal end_turn_requested
signal queue_hovered(unit_id: int)
signal queue_exited

var current_unit: UnitState
var tooltip: SkillTooltip

var turn_queue_panel: PanelContainer = null
var turn_queue_box: HBoxContainer = null

var player_card: UnitCard = null
var target_card: UnitCard = null
var vs_label: Label = null
var dock: PanelContainer = null
var skill_container: HBoxContainer = null
var end_turn_button: Button = null
var phase_label: Label = null
var obstacle_hint: Label
var _cards_shifted := false
var _attack_presentation_active := false
var _card_slide_tween: Tween = null
var _hover_fade: Tween
var _hovered: UnitState
var _ai_turn_active := false

func get_ui_margins() -> Vector2:
	return Vector2(QUEUE_PANEL_HEIGHT, DOCK_MARGIN + DOCK_HEIGHT + 8.0 + UnitCard.CARD_SIZE.y + 16.0)

func _ready() -> void:
	var ui: Control = $UIContainer
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var old_strip := get_node_or_null("UIContainer/HBoxContainer")
	if old_strip:
		old_strip.queue_free()

	_build_action_dock()
	_create_turn_queue_panel()
	obstacle_hint = Label.new()
	obstacle_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("#171b23f2")
	panel.set_corner_radius_all(5)
	panel.set_content_margin_all(7)
	obstacle_hint.add_theme_stylebox_override("normal", panel)
	obstacle_hint.hide()
	ui.add_child(obstacle_hint)
	tooltip = SkillTooltip.install(self)

func show_obstacle_hint(center: Vector2, breakable: bool, in_range: bool) -> void:
	var text := "Permanent obstacle"
	if breakable:
		text = "Break  ·  Ends turn" if in_range else "Breakable  ·  One adjacent basic attack"
	obstacle_hint.text = text
	obstacle_hint.modulate = Color("#ffcf83") if breakable else Color("#cbdaf2")
	obstacle_hint.reset_size()
	obstacle_hint.position = center - Vector2(obstacle_hint.size.x * 0.5, obstacle_hint.size.y + 4)
	obstacle_hint.show()

func refresh_cards() -> void:
	player_card.refresh()
	target_card.refresh()

func show_turn(entries: Array[UnitState], human: bool) -> void:
	obstacle_hint.hide()
	_stop_hover_fade()
	_refresh_turn_queue(entries)
	current_unit = entries.front() if not entries.is_empty() else null
	tooltip.set_unit(current_unit)
	if not current_unit:
		player_card.visible = false
		target_card.visible = false
		skill_container.visible = false
		end_turn_button.disabled = true
		phase_label.text = ""
	elif human:
		update_player_stats(current_unit)
	else:
		show_ai_turn(current_unit)

# MARK: - Turn Queue (no black panel)
func _create_turn_queue_panel() -> void:
	turn_queue_panel = PanelContainer.new()
	turn_queue_panel.name = "TurnQueuePanel"
	turn_queue_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	turn_queue_panel.offset_bottom = QUEUE_PANEL_HEIGHT
	turn_queue_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	turn_queue_panel.visible = false
	turn_queue_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())

	turn_queue_box = HBoxContainer.new()
	turn_queue_box.name = "TurnQueueBox"
	turn_queue_box.alignment = BoxContainer.ALIGNMENT_CENTER
	turn_queue_box.add_theme_constant_override("separation", 10)
	turn_queue_panel.add_child(turn_queue_box)
	$UIContainer.add_child(turn_queue_panel)

func _refresh_turn_queue(entries: Array[UnitState]) -> void:
	for child in turn_queue_box.get_children():
		turn_queue_box.remove_child(child)
		child.queue_free()
	for i in entries.size():
		turn_queue_box.add_child(_create_queue_icon(entries[i], i == 0))
	turn_queue_panel.visible = not entries.is_empty()

func _create_queue_icon(unit: UnitState, is_current: bool) -> Control:
	var slot := VBoxContainer.new()
	slot.add_theme_constant_override("separation", 2)
	slot.mouse_filter = Control.MOUSE_FILTER_STOP

	var frame := PanelContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.25)
	sb.set_content_margin_all(3)
	if is_current:
		sb.border_color = Color(1.0, 0.84, 0.3)
		sb.set_border_width_all(3)
		sb.shadow_color = Color(1.0, 0.84, 0.3, 0.5)
		sb.shadow_size = 6
	else:
		sb.border_color = Color(0.35, 0.8, 0.45) if unit.is_friendly else Color(0.85, 0.35, 0.3)
		sb.set_border_width_all(2)
	frame.add_theme_stylebox_override("panel", sb)

	var icon := TextureRect.new()
	icon.custom_minimum_size = QUEUE_ICON_SIZE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if unit.class_data and unit.class_data.sprite_texture:
		icon.texture = unit.class_data.sprite_texture
	frame.add_child(icon)
	slot.add_child(frame)

	var init_label := Label.new()
	init_label.text = str(unit.class_data.initiative) if unit.class_data else "?"
	init_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	init_label.add_theme_font_size_override("font_size", 12)
	init_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	init_label.add_theme_constant_override("shadow_offset_x", 1)
	init_label.add_theme_constant_override("shadow_offset_y", 1)
	slot.add_child(init_label)

	var display := unit.class_data.display_name if unit.class_data else "Unit %d" % unit.id
	slot.tooltip_text = "%s — Init %s" % [display, init_label.text]

	slot.mouse_entered.connect(_on_queue_icon_hovered.bind(unit))
	slot.mouse_exited.connect(_on_queue_icon_unhovered)
	return slot

func _on_queue_icon_hovered(unit: UnitState) -> void:
	if _attack_presentation_active or unit.is_dead:
		return
	queue_hovered.emit(unit.id)
	update_target_stats(unit)

func _on_queue_icon_unhovered() -> void:
	queue_exited.emit()
	clear_target_stats()

# MARK: - Action Dock + Cards + VS
func _build_action_dock() -> void:
	# 1) Dock
	dock = PanelContainer.new()
	dock.name = "ActionDock"
	dock.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	dock.offset_left = DOCK_MARGIN
	dock.offset_right = DOCK_MARGIN + DOCK_WIDTH
	dock.offset_top = -DOCK_MARGIN - DOCK_HEIGHT
	dock.offset_bottom = -DOCK_MARGIN
	$UIContainer.add_child(dock)

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.05, 0.04, 0.72)
	sb.border_color = Color(0.72, 0.55, 0.25, 0.75)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(8)
	dock.add_theme_stylebox_override("panel", sb)

	var row := HBoxContainer.new()
	row.name = "ActionRow"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	dock.add_child(row)

	skill_container = HBoxContainer.new()
	skill_container.name = "SkillContainer"
	skill_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	skill_container.add_theme_constant_override("separation", 6)
	row.add_child(skill_container)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)

	phase_label = Label.new()
	phase_label.add_theme_font_size_override("font_size", 12)
	phase_label.add_theme_color_override("font_color", Color(0.8, 0.75, 0.6))
	phase_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(phase_label)

	end_turn_button = Button.new()
	end_turn_button.text = "End Turn"
	end_turn_button.custom_minimum_size = Vector2(110, ICON_BTN.y)
	end_turn_button.pressed.connect(_on_end_turn_pressed)
	row.add_child(end_turn_button)

	# 2) Player card (above the dock)
	player_card = UnitCard.new()
	player_card.name = "PlayerCard"
	player_card.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	player_card.offset_left = DOCK_MARGIN
	player_card.offset_right = DOCK_MARGIN + UnitCard.CARD_SIZE.x
	player_card.offset_top = -DOCK_MARGIN - DOCK_HEIGHT - 8.0 - UnitCard.CARD_SIZE.y
	player_card.offset_bottom = -DOCK_MARGIN - DOCK_HEIGHT - 8.0
	$UIContainer.add_child(player_card)

	# 3) Target card (bottom-right, hidden until attack presentation)
	target_card = UnitCard.new()
	target_card.name = "TargetCard"
	target_card.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	target_card.offset_left = -DOCK_MARGIN - UnitCard.CARD_SIZE.x
	target_card.offset_right = -DOCK_MARGIN
	target_card.offset_top = -DOCK_MARGIN - DOCK_HEIGHT - 8.0 - UnitCard.CARD_SIZE.y
	target_card.offset_bottom = -DOCK_MARGIN - DOCK_HEIGHT - 8.0
	target_card.visible = false
	$UIContainer.add_child(target_card)

	# 4) VS emblem — centered in the card band
	vs_label = Label.new()
	vs_label.name = "VSLabel"
	vs_label.text = "VS"
	vs_label.add_theme_font_size_override("font_size", 28)
	vs_label.add_theme_color_override("font_color", Color(0.95, 0.75, 0.35))
	vs_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	vs_label.add_theme_constant_override("shadow_offset_x", 2)
	vs_label.add_theme_constant_override("shadow_offset_y", 2)
	vs_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	var band_bottom := -DOCK_MARGIN - DOCK_HEIGHT - 8.0
	var band_mid: float = band_bottom - UnitCard.CARD_SIZE.y * 0.5
	vs_label.offset_top = band_mid - 20.0
	vs_label.offset_bottom = band_mid + 20.0
	vs_label.offset_left = -30.0
	vs_label.offset_right = 30.0
	vs_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vs_label.visible = false
	vs_label.pivot_offset = Vector2(30.0, 20.0)
	$UIContainer.add_child(vs_label)
	player_card.visible = false   

func update_phase_indicator(phase: BattleState.Phase) -> void:
	end_turn_button.text = "Skip" if phase == BattleState.Phase.RETREAT else "End Turn"
	if phase == BattleState.Phase.RETREAT:
		skill_container.visible = false
		phase_label.text = "Hit & Run"
		return
	phase_label.text = "● MOVE ▸ attack" if phase == BattleState.Phase.MOVE else "move ▸ ● ATTACK"

func _on_end_turn_pressed() -> void:
	end_turn_requested.emit()

func _set_target_presented(presented: bool) -> void:
	_cards_shifted = presented
	var vp_w: float = get_viewport().get_visible_rect().size.x
	var center_x: float = vp_w * 0.5
	var gap := 38.0
	var w: float = UnitCard.CARD_SIZE.x

	# 🆕 FIX: тернарный оператор — home-позиции при presented=false
	var p_left: float = (center_x - gap * 0.5 - w) if presented else DOCK_MARGIN
	var p_right: float = (center_x - gap * 0.5) if presented else (DOCK_MARGIN + w)

	var t_left: float = ((center_x + gap * 0.5) - vp_w) if presented else (-DOCK_MARGIN - w)
	var t_right: float = (t_left + w) if presented else (-DOCK_MARGIN)

	if _card_slide_tween and _card_slide_tween.is_valid():
		_card_slide_tween.kill()
	_card_slide_tween = create_tween().set_parallel(true) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_card_slide_tween.tween_property(player_card, "offset_left", p_left, 0.25)
	_card_slide_tween.tween_property(player_card, "offset_right", p_right, 0.25)
	_card_slide_tween.tween_property(target_card, "offset_left", t_left, 0.25)
	_card_slide_tween.tween_property(target_card, "offset_right", t_right, 0.25)

	vs_label.visible = presented
	if presented:
		vs_label.modulate.a = 0.0
		vs_label.scale = Vector2(0.5, 0.5)
		var vt := create_tween().set_parallel(true)
		vt.tween_property(vs_label, "modulate:a", 1.0, 0.2)
		vt.tween_property(vs_label, "scale", Vector2.ONE, 0.25) \
			.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

# MARK: - Player stats / skill buttons
func update_player_stats(unit: UnitState) -> void:
	current_unit = unit
	_ai_turn_active = false
	end_turn_button.visible = true
	player_card.visible = true           # 🆕 карточка игрока снова видна
	if not _attack_presentation_active:
		target_card.visible = false
	if unit and unit.class_data:
		player_card.bind(unit)
		skill_container.visible = true
		_update_skill_buttons(unit)
		end_turn_button.disabled = false
	else:
		skill_container.visible = false
		end_turn_button.disabled = true
	update_phase_indicator(BattleState.Phase.MOVE)

func _update_skill_buttons(unit: UnitState) -> void:
	for child in skill_container.get_children():
		skill_container.remove_child(child)
		child.queue_free()
	if not unit or not unit.class_data:
		return

	var basic_btn := _create_skill_button(null, true, unit.is_disarmed or unit.is_stunned)
	basic_btn.pressed.connect(_on_basic_attack_pressed)
	skill_container.add_child(basic_btn)

	for skill in unit.class_data.skills:
		var cooldown: int = unit.cooldowns.get(skill.display_name, 0)
		var is_on_cooldown = cooldown > 0
		var is_blocked := not unit.can_use_skill(skill)
		var skill_btn := _create_skill_button(skill, false, is_on_cooldown or is_blocked)
		if is_on_cooldown:
			_add_cooldown_badge(skill_btn, cooldown)
		skill_btn.pressed.connect(_on_skill_pressed.bind(skill))
		skill_container.add_child(skill_btn)

func _create_skill_button(skill: SkillData, basic: bool, disabled: bool) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = ICON_BTN
	btn.disabled = disabled
	btn.flat = false

	var btn_style := StyleBoxFlat.new()
	btn_style.bg_color = Color(0.15, 0.15, 0.18, 0.9)
	btn_style.border_color = Color.WHITE if not disabled else Color(0.5, 0.5, 0.55)
	btn_style.set_border_width_all(2)
	btn_style.set_corner_radius_all(6)
	btn_style.set_content_margin_all(4)
	btn.add_theme_stylebox_override("normal", btn_style)

	var btn_hover := btn_style.duplicate()
	btn_hover.border_color = Color(1.0, 0.84, 0.3) if not disabled else Color(0.5, 0.5, 0.55)
	btn.add_theme_stylebox_override("hover", btn_hover)

	if basic:
		btn.text = "⚔"
		btn.set_meta("basic_attack", true)
	elif skill:
		if skill.icon:
			btn.icon = skill.icon
			btn.expand_icon = true
		else:
			btn.text = skill.display_name
		btn.set_meta("skill_ref", skill)

	if disabled:
		btn.modulate = Color(0.5, 0.5, 0.55, 0.8)

	tooltip.wire_button(btn)
	return btn

func _add_cooldown_badge(btn: Button, cd: int) -> void:
	var badge := Label.new()
	badge.text = str(cd)
	badge.add_theme_font_size_override("font_size", 14)
	badge.add_theme_color_override("font_color", Color(1, 0.85, 0.3))
	badge.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	badge.add_theme_constant_override("shadow_offset_x", 1)
	badge.add_theme_constant_override("shadow_offset_y", 1)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(badge)
	badge.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	badge.offset_left = -18.0
	badge.offset_top = 2.0

func _on_basic_attack_pressed() -> void:
	print("⚔️ Basic attack selected")
	basic_attack_selected.emit()

func _on_skill_pressed(skill: SkillData) -> void:
	print("🎯 Skill selected: ", skill.display_name)
	skill_selected.emit(skill)

# MARK: - Target card
func _stop_hover_fade() -> void:
	_hovered = null
	if _hover_fade and _hover_fade.is_valid():
		_hover_fade.kill()
	_hover_fade = null
	target_card.modulate.a = 1.0

func update_target_stats(target: UnitState) -> void:
	if _attack_presentation_active or _ai_turn_active: return
	if target == null or not is_instance_valid(target):
		clear_target_stats(); return
	if target == _hovered:
		return
	_stop_hover_fade()
	_hovered = target
	target_card.bind(target)
	if not target_card.visible:
		target_card.visible = true
		target_card.modulate.a = 0.0
		_hover_fade = create_tween()
		_hover_fade.tween_property(target_card, "modulate:a", 1.0, 0.15)

func clear_target_stats() -> void:
	if _attack_presentation_active or _ai_turn_active or not _hovered: return
	if target_card.visible:
		_stop_hover_fade()
		_hover_fade = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		_hover_fade.tween_property(target_card, "modulate:a", 0.0, 0.12)
		_hover_fade.tween_callback(func(): target_card.visible = false)

func present_attack(attacker: UnitState, target: UnitState) -> void:
	if attacker == null or target == null: return
	var friendly_unit: UnitState = attacker if attacker.is_friendly else target
	var enemy_unit: UnitState = target if attacker.is_friendly else attacker
	if not is_instance_valid(friendly_unit) or not is_instance_valid(enemy_unit): return
	_stop_hover_fade()
	_attack_presentation_active = true
	player_card.visible = true           # 🆕 на время VS-слайда показываем союзника
	player_card.bind(friendly_unit)
	target_card.bind(enemy_unit)
	target_card.visible = true
	target_card.modulate.a = 1.0
	_set_target_presented(true)

func dismiss_attack_presentation() -> void:
	if not _attack_presentation_active: return
	_attack_presentation_active = false
	_set_target_presented(false)
	await get_tree().create_timer(0.2, false).timeout
	if _attack_presentation_active:
		return
	if _ai_turn_active and is_instance_valid(current_unit):
		_show_ai_card(current_unit)
	else:
		target_card.visible = false

func show_ai_turn(unit: UnitState) -> void:
	current_unit = unit
	_ai_turn_active = true
	skill_container.visible = false
	end_turn_button.disabled = true
	end_turn_button.visible = not SquadManager.ai_player
	phase_label.text = "🤖 ALLY TURN" if unit.is_friendly else "🤖 ENEMY TURN"
	if not _attack_presentation_active:
		_show_ai_card(unit)

func _show_ai_card(unit: UnitState) -> void:
	player_card.visible = unit.is_friendly
	target_card.visible = not unit.is_friendly
	var card := player_card if unit.is_friendly else target_card
	card.bind(unit)
	card.modulate.a = 1.0

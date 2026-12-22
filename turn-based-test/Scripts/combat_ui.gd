extends Node

signal skill_selected(skill: SkillData)
signal basic_attack_selected()

const QUEUE_ICON_SIZE := Vector2(44, 44)
const QUEUE_PANEL_HEIGHT := 96
const DOCK_MARGIN := 16.0
const DOCK_HEIGHT := 64.0
const DOCK_WIDTH := 480.0
const ICON_BTN := Vector2(48, 48)
const CARD_GAP_CENTER := 28.0

var turn_manager: Node = null
var current_actor: Actor = null

var turn_queue_panel: PanelContainer = null
var turn_queue_box: HBoxContainer = null

var player_card: UnitCard = null
var target_card: UnitCard = null
var vs_label: Label = null
var dock: PanelContainer = null
var skill_container: HBoxContainer = null
var end_turn_button: Button = null
var phase_label: Label = null
var _cards_shifted := false
var _attack_presentation_active := false
var _card_slide_tween: Tween = null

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
	SkillTooltip.install(self)

func _process(_delta: float) -> void:
	if player_card: player_card.refresh()
	if target_card and target_card.visible: target_card.refresh()

func bind_turn_manager(tm: Node) -> void:
	turn_manager = tm
	if tm.has_signal("turn_queue_changed") and not tm.turn_queue_changed.is_connected(_refresh_turn_queue):
		tm.turn_queue_changed.connect(_refresh_turn_queue)
	_refresh_turn_queue()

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

func _refresh_turn_queue() -> void:
	if turn_queue_box == null or not is_instance_valid(turn_manager):
		return
	for child in turn_queue_box.get_children():
		turn_queue_box.remove_child(child)
		child.queue_free()

	var entries: Array[Actor] = []
	var acting: Actor = turn_manager.current_actor
	if is_instance_valid(acting) and not acting.is_dead:
		entries.append(acting)
	for a: Actor in turn_manager.turn_queue:
		if is_instance_valid(a) and not a.is_dead and not entries.has(a):
			entries.append(a)

	for i in entries.size():
		turn_queue_box.add_child(_create_queue_icon(entries[i], i == 0))
	turn_queue_panel.visible = not entries.is_empty()

func _create_queue_icon(actor: Actor, is_current: bool) -> Control:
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
		sb.border_color = Color(0.35, 0.8, 0.45) if actor.is_friendly else Color(0.85, 0.35, 0.3)
		sb.set_border_width_all(2)
	frame.add_theme_stylebox_override("panel", sb)

	var icon := TextureRect.new()
	icon.custom_minimum_size = QUEUE_ICON_SIZE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if actor.class_data and actor.class_data.sprite_texture:
		icon.texture = actor.class_data.sprite_texture
	frame.add_child(icon)
	slot.add_child(frame)

	var init_label := Label.new()
	init_label.text = str(actor.class_data.initiative) if actor.class_data else "?"
	init_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	init_label.add_theme_font_size_override("font_size", 12)
	init_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	init_label.add_theme_constant_override("shadow_offset_x", 1)
	init_label.add_theme_constant_override("shadow_offset_y", 1)
	slot.add_child(init_label)

	var display := actor.class_data.display_name if actor.class_data else String(actor.name)
	slot.tooltip_text = "%s — Init %s" % [display, init_label.text]

	slot.mouse_entered.connect(_on_queue_icon_hovered.bind(actor))
	slot.mouse_exited.connect(_on_queue_icon_unhovered)
	return slot

func _on_queue_icon_hovered(actor: Actor) -> void:
	if is_instance_valid(turn_manager) and turn_manager.has_method("highlight_actor_from_queue"):
		turn_manager.highlight_actor_from_queue(actor)
	update_target_stats(actor)

func _on_queue_icon_unhovered() -> void:
	if is_instance_valid(turn_manager) and turn_manager.has_method("_clear_queue_highlight"):
		turn_manager._clear_queue_highlight()

func _build_action_dock() -> void:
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

	player_card = UnitCard.new()
	player_card.name = "PlayerCard"
	player_card.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	player_card.offset_left = DOCK_MARGIN
	player_card.offset_right = DOCK_MARGIN + UnitCard.CARD_SIZE.x
	player_card.offset_top = -DOCK_MARGIN - DOCK_HEIGHT - 8.0 - UnitCard.CARD_SIZE.y
	player_card.offset_bottom = -DOCK_MARGIN - DOCK_HEIGHT - 8.0
	$UIContainer.add_child(player_card)

	target_card = UnitCard.new()
	target_card.name = "TargetCard"
	target_card.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	target_card.offset_left = -DOCK_MARGIN - UnitCard.CARD_SIZE.x
	target_card.offset_right = -DOCK_MARGIN
	target_card.offset_top = -DOCK_MARGIN - DOCK_HEIGHT - 8.0 - UnitCard.CARD_SIZE.y
	target_card.offset_bottom = -DOCK_MARGIN - DOCK_HEIGHT - 8.0
	target_card.visible = false
	$UIContainer.add_child(target_card)

	vs_label = Label.new()
	vs_label.name = "VSLabel"
	vs_label.text = "VS"
	vs_label.add_theme_font_size_override("font_size", 28)
	vs_label.add_theme_color_override("font_color", Color(0.95, 0.75, 0.35))
	vs_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	vs_label.add_theme_constant_override("shadow_offset_x", 2)
	vs_label.add_theme_constant_override("shadow_offset_y", 2)
	vs_label.set_anchors_preset(Control.PRESET_CENTER) # ← Важно: центрирует по всему экрану
	vs_label.offset_left = -30.0  # Половина ширины текста
	vs_label.offset_right = 30.0
	vs_label.offset_top = -20.0
	vs_label.offset_bottom = 20.0
	vs_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vs_label.visible = false
	$UIContainer.add_child(vs_label)

func update_phase_indicator() -> void:
	if not phase_label or not is_instance_valid(turn_manager): return
	var phase = turn_manager.get("current_phase")
	if phase == 0:  # Phase.MOVE
		phase_label.text = "● MOVE ▸ attack"
	elif phase == 1:  # Phase.ATTACK
		phase_label.text = "move ▸ ● ATTACK"
	_refresh_turn_queue()

func _on_end_turn_pressed() -> void:
	if is_instance_valid(turn_manager) and turn_manager.has_method("request_end_turn"):
		turn_manager.request_end_turn()

func _set_target_presented(presented: bool) -> void:
	_cards_shifted = presented
	var viewport_width := get_viewport().get_visible_rect().size.x
	var center_x := viewport_width * 0.5
	var gap := 16.0  # Расстояние между карточками для таблички VS

	# Если презентация активна — едем в центр, иначе — возвращаемся на базы
	var p_left := (center_x - UnitCard.CARD_SIZE.x - gap) if presented else DOCK_MARGIN
	var t_left := (center_x + gap) if presented else (-DOCK_MARGIN - UnitCard.CARD_SIZE.x)

	var w := UnitCard.CARD_SIZE.x

	# Завершаем предыдущий tween, чтобы не было конфликтов анимаций
	if _card_slide_tween and _card_slide_tween.is_valid():
		_card_slide_tween.kill()
	
	_card_slide_tween = create_tween().set_parallel(true) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	
	# Двигаем карточки к центру
	_card_slide_tween.tween_property(player_card, "offset_left", p_left, 0.25)
	_card_slide_tween.tween_property(player_card, "offset_right", p_left + w, 0.25)
	_card_slide_tween.tween_property(target_card, "offset_left", t_left, 0.25)
	_card_slide_tween.tween_property(target_card, "offset_right", t_left + w, 0.25)

	# Табличка VS появляется ровно по центру
	vs_label.visible = presented
	if presented:
		vs_label.modulate.a = 0.0
		vs_label.scale = Vector2(0.5, 0.5)
		var vt := create_tween().set_parallel(true)
		vt.tween_property(vs_label, "modulate:a", 1.0, 0.2)
		vt.tween_property(vs_label, "scale", Vector2(1.0, 1.0), 0.25).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)		

func _slide_by(card: Control, dx: float, dur := 0.18) -> void:
	var t := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.tween_property(card, "offset_left", card.offset_left + dx, dur)
	t.tween_property(card, "offset_right", card.offset_right + dx, dur)

func update_player_stats(actor: Actor) -> void:
	current_actor = actor
	if actor and actor.class_data:
		player_card.bind(actor)
		skill_container.visible = true
		_update_skill_buttons(actor)
		end_turn_button.disabled = false
	else:
		skill_container.visible = false
		end_turn_button.disabled = true
	update_phase_indicator()

func _update_skill_buttons(actor: Actor) -> void:
	for child in skill_container.get_children():
		skill_container.remove_child(child)
		child.queue_free()
	if not actor or not actor.class_data:
		return

	var basic_btn := _create_skill_button(null, true, false)
	basic_btn.pressed.connect(_on_basic_attack_pressed)
	skill_container.add_child(basic_btn)

	for skill in actor.class_data.skills:
		var cooldown = actor.get_cooldown_remaining(skill)
		var is_on_cooldown = cooldown > 0
		var is_blocked = skill.blocked_by_disarm and not actor.can_attack()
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

func update_target_stats(target: Actor) -> void:
	if _attack_presentation_active: return
	if target == null or not is_instance_valid(target):
		clear_target_stats(); return
	target_card.bind(target)
	if not target_card.visible:
		target_card.visible = true
		target_card.modulate.a = 0.0
		create_tween().tween_property(target_card, "modulate:a", 1.0, 0.15)

func clear_target_stats() -> void:
	if _attack_presentation_active: return
	if target_card.visible:
		var t := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		t.tween_property(target_card, "modulate:a", 0.0, 0.12)
		t.chain().tween_callback(func(): target_card.visible = false)

func present_attack(attacker: Actor, target: Actor) -> void:
	if attacker == null or target == null: return
	var friendly_unit: Actor = attacker if attacker.is_friendly else target
	var enemy_unit: Actor = target if attacker.is_friendly else attacker
	if not is_instance_valid(friendly_unit) or not is_instance_valid(enemy_unit): return
	_attack_presentation_active = true
	player_card.bind(friendly_unit)
	target_card.bind(enemy_unit)
	target_card.visible = true
	target_card.modulate.a = 1.0
	_set_target_presented(true)

func dismiss_attack_presentation() -> void:
	if not _attack_presentation_active: return
	_attack_presentation_active = false
	_set_target_presented(false)
	await get_tree().create_timer(0.2).timeout
	target_card.visible = false

extends Node

@onready var name_label: Label = $UIContainer/HBoxContainer/PlayerStats/NameLabel
@onready var hp_label: Label = $UIContainer/HBoxContainer/PlayerStats/HPLabel
@onready var dmg_label: Label = $UIContainer/HBoxContainer/PlayerStats/DmgLabel
@onready var move_label: Label = $UIContainer/HBoxContainer/PlayerStats/MoveLabel
@onready var armor_label: Label = $UIContainer/HBoxContainer/PlayerStats/ArmorLabel

@onready var target_name_label: Label = $UIContainer/HBoxContainer/TargetStats/NameLabel
@onready var target_hp_label: Label = $UIContainer/HBoxContainer/TargetStats/HPLabel
@onready var target_dmg_label: Label = $UIContainer/HBoxContainer/TargetStats/DmgLabel
@onready var target_move_label: Label = $UIContainer/HBoxContainer/TargetStats/MoveLabel
@onready var target_armor_label: Label = $UIContainer/HBoxContainer/TargetStats/ArmorLabel

var skill_panel: Control = null
var skill_container: HBoxContainer = null
var bottom_panel: PanelContainer = null

signal skill_selected(skill: SkillData)
signal basic_attack_selected()

var current_actor: Actor = null

# MARK: - Turn Queue UI
const QUEUE_ICON_SIZE := Vector2(44, 44)
const QUEUE_PANEL_HEIGHT := 96
const BOTTOM_BAR_HEIGHT := 184  # 6 stat labels (~158) + margins/borders

var turn_manager: Node = null
var turn_queue_panel: PanelContainer = null
var turn_queue_box: HBoxContainer = null

func _ready() -> void:
	# UIContainer was a 131px top strip in the scene — make it full-screen
	var ui: Control = $UIContainer
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE  # CRITICAL: don't eat field clicks

	_build_bottom_bar()          # stats + skills at the bottom
	_create_turn_queue_panel()   # queue at the top
	SkillTooltip.install(self)

# Camera reads this to know where the free "field band" is
func get_ui_margins() -> Vector2:
	return Vector2(QUEUE_PANEL_HEIGHT, BOTTOM_BAR_HEIGHT)

# MARK: - Bottom Bar (stats + skills)
func _build_bottom_bar() -> void:
	bottom_panel = PanelContainer.new()
	bottom_panel.name = "BottomBar"
	bottom_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_panel.offset_top = -BOTTOM_BAR_HEIGHT
	bottom_panel.offset_bottom = 0

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.06, 0.05, 0.9)
	sb.border_color = Color(0.72, 0.55, 0.25, 0.9)
	sb.set_border_width_all(2)
	sb.border_width_top = 3
	sb.set_content_margin_all(10)
	bottom_panel.add_theme_stylebox_override("panel", sb)
	$UIContainer.add_child(bottom_panel)

	var row := HBoxContainer.new()
	row.name = "BottomRow"
	row.add_theme_constant_override("separation", 24)
	bottom_panel.add_child(row)

	# Move existing stat columns out of the old top strip into the bottom row
	var player_stats: VBoxContainer = $UIContainer/HBoxContainer/PlayerStats
	var target_stats: VBoxContainer = $UIContainer/HBoxContainer/TargetStats
	player_stats.reparent(row)
	_create_skill_panel(row)     # skill buttons between the two stat columns
	target_stats.reparent(row)
	$UIContainer/HBoxContainer.queue_free()  # old strip container, now empty

func _create_skill_panel(parent: Container) -> void:
	skill_panel = CenterContainer.new()
	skill_panel.name = "SkillPanel"
	skill_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(skill_panel)

	skill_container = HBoxContainer.new()
	skill_container.name = "SkillContainer"
	skill_container.alignment = BoxContainer.ALIGNMENT_CENTER
	skill_container.add_theme_constant_override("separation", 10)
	skill_panel.add_child(skill_container)
	skill_panel.visible = false

# MARK: - Turn Queue UI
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
	turn_queue_panel.visible = false

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.06, 0.05, 0.85)
	style.border_color = Color(0.72, 0.55, 0.25, 0.9)
	style.set_border_width_all(2)
	style.border_width_bottom = 3
	style.set_content_margin_all(6)
	turn_queue_panel.add_theme_stylebox_override("panel", style)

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
	sb.bg_color = Color(0, 0, 0, 0.55)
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

# MARK: - Player Stats
func update_player_stats(actor: Actor) -> void:
	current_actor = actor
	if actor and actor.class_data:
		name_label.text = actor.class_data.display_name
		hp_label.text = "❤️ HP: %d/%d" % [actor.current_health, actor.class_data.max_hp]
		dmg_label.text = "⚔️ DMG: %d" % actor.attack_damage

		var effective_move = actor.get_effective_move_range()
		var base_move = actor.class_data.move_range
		if effective_move == 0 and base_move > 0:
			move_label.text = "👟 MOVE: 0 [ROOTED]"
			move_label.modulate = Color.RED
		elif effective_move < base_move:
			move_label.text = "👟 MOVE: %d (-%d)" % [effective_move, base_move - effective_move]
			move_label.modulate = Color.YELLOW
		else:
			move_label.text = "👟 MOVE: %d" % effective_move
			move_label.modulate = Color.WHITE

		if armor_label:
			armor_label.text = "🛡️ ARMOR: %d/%d" % [actor.current_armor, actor.class_data.max_armor]

		skill_panel.visible = true
		_update_skill_buttons(actor)
	else:
		skill_panel.visible = false
	_refresh_turn_queue()

func _update_skill_buttons(actor: Actor) -> void:
	for child in skill_container.get_children():
		skill_container.remove_child(child)
		child.queue_free()
	if not actor or not actor.class_data:
		return

	var basic_btn = _create_skill_button("⚔️ Basic Attack", false)
	basic_btn.pressed.connect(_on_basic_attack_pressed)
	skill_container.add_child(basic_btn)

	for skill in actor.class_data.skills:
		var cooldown = actor.get_cooldown_remaining(skill)
		var is_on_cooldown = cooldown > 0
		var btn_text = skill.display_name
		if is_on_cooldown:
			btn_text = "%s (CD: %d)" % [skill.display_name, cooldown]
		var is_blocked = skill.blocked_by_disarm and not actor.can_attack()
		if is_blocked:
			btn_text = "%s [DISARMED]" % skill.display_name
		var skill_btn = _create_skill_button(btn_text, is_on_cooldown or is_blocked)
		skill_btn.pressed.connect(_on_skill_pressed.bind(skill))
		skill_container.add_child(skill_btn)

func _create_skill_button(text: String, disabled: bool) -> Button:
	var btn = Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(140, 60)
	btn.disabled = disabled
	if disabled:
		btn.modulate = Color(0.6, 0.6, 0.6, 1.0)
	return btn

func _on_basic_attack_pressed() -> void:
	print("⚔️ Basic attack selected")
	basic_attack_selected.emit()

func _on_skill_pressed(skill: SkillData) -> void:
	print("🎯 Skill selected: ", skill.display_name)
	skill_selected.emit(skill)

# MARK: - Target Stats
func update_target_stats(target: Actor) -> void:
	if target and target.class_data:
		target_name_label.text = target.class_data.display_name
		target_hp_label.text = "❤️ HP: %d/%d" % [target.current_health, target.class_data.max_hp]
		target_dmg_label.text = "⚔️ DMG: %d" % target.attack_damage

		var effective_move = target.get_effective_move_range()
		var base_move = target.class_data.move_range
		if effective_move == 0 and base_move > 0:
			target_move_label.text = "👟 MOVE: 0 [ROOTED]"
			target_move_label.modulate = Color.RED
		elif effective_move < base_move:
			target_move_label.text = "👟 MOVE: %d (-%d)" % [effective_move, base_move - effective_move]
			target_move_label.modulate = Color.YELLOW
		else:
			target_move_label.text = "👟 MOVE: %d" % effective_move
			target_move_label.modulate = Color.WHITE

		if target_armor_label:
			var cur_armor = target.current_armor if "current_armor" in target else target.class_data.max_armor
			target_armor_label.text = "🛡️ ARMOR: %d/%d" % [cur_armor, target.class_data.max_armor]

func clear_target_stats() -> void:
	target_name_label.text = ""
	target_hp_label.text = ""
	target_dmg_label.text = ""
	target_move_label.text = ""
	target_armor_label.text = ""

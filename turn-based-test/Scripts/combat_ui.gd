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

var skill_panel: PanelContainer = null
var skill_container: HBoxContainer = null

signal skill_selected(skill: SkillData)
signal basic_attack_selected()

var current_actor: Actor = null

func _ready() -> void:
	_create_skill_panel()

func _create_skill_panel() -> void:
	skill_panel = PanelContainer.new()
	skill_panel.name = "SkillPanel"
	
	skill_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	skill_panel.offset_top = -80
	skill_panel.offset_bottom = 0
	
	$UIContainer.add_child(skill_panel)
	
	skill_container = HBoxContainer.new()
	skill_container.name = "SkillContainer"
	skill_container.alignment = BoxContainer.ALIGNMENT_CENTER
	skill_container.add_theme_constant_override("separation", 10)
	skill_panel.add_child(skill_container)
	
	skill_panel.visible = false

func update_player_stats(actor: Actor) -> void:
	current_actor = actor
	if actor and actor.class_data:
		name_label.text = actor.class_data.display_name
		hp_label.text = "❤️ HP: %d/%d" % [actor.current_health, actor.class_data.max_hp]
		# GDD: show dynamic ATK (includes Phalanx Thrust stance +2 bonus)
		dmg_label.text = "⚔️ DMG: %d" % actor.attack_damage
		
		# 🆕 GDD: Display effective move range considering Root and Slow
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

func _update_skill_buttons(actor: Actor) -> void:
	for child in skill_container.get_children():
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
		
		# FIX (Disarm): Grey out attack skills that are blocked while disarmed.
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

func update_target_stats(target: Actor) -> void:
	if target and target.class_data:
		target_name_label.text = target.class_data.display_name
		target_hp_label.text = "❤️ HP: %d/%d" % [target.current_health, target.class_data.max_hp]
		# GDD: show dynamic ATK (includes Phalanx Thrust stance +2 bonus)
		target_dmg_label.text = "⚔️ DMG: %d" % target.attack_damage
		
		# 🆕 GDD: Display effective move range for target as well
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

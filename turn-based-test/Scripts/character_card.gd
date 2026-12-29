# res://scenes/character_card.gd
extends VBoxContainer

var training := CheckBox.new()
var slot_key: String
var squad: Array[String]
var slot_index: int = 0

@onready var class_name_label: Label = $ClassNameLabel
@onready var sprite_rect = $SpriteRect
@onready var hp_label = $StatsContainer/HPLabel
@onready var dmg_label = $StatsContainer/DmgLabel
@onready var move_label = $StatsContainer/MoveLabel
@onready var range_label = $StatsContainer/RangeLabel
@onready var prev_button = $ButtonsContainer/PrevButton
@onready var next_button = $ButtonsContainer/NextButton
@onready var armor_label: Label = $StatsContainer/ArmorLabel
@onready var magic_label: Label = $StatsContainer/MagicLabel

func _ready() -> void:
	# Только подключаем сигналы, UI обновим в setup()
	if prev_button:
		prev_button.pressed.connect(_on_prev_pressed)
	if next_button:
		next_button.pressed.connect(_on_next_pressed)

func setup(index: int, team: Array[String]) -> void:
	squad = team
	slot_index = index
	slot_key = ("ally" if is_same(team, SquadManager.squad_classes) else "enemy") + str(index)
	training.text = "Tier I"
	training.button_pressed = SquadManager.trained_slots.get(slot_key, false)
	training.toggled.connect(func(enabled): SquadManager.trained_slots[slot_key] = enabled)
	add_child(training)
	update_ui()

func update_ui() -> void:
	var class_data = SquadManager.get_class_data(slot_index, squad)
	if class_data:
		training.disabled = not ClassData.TRAINING.has(class_data.display_name)
		training.tooltip_text = "" if training.disabled else ClassData.TRAINING[class_data.display_name][1]
		class_name_label.text = class_data.display_name
		sprite_rect.texture = class_data.selection_art if class_data.selection_art else class_data.sprite_texture
		sprite_rect.visible = sprite_rect.texture != null
			
		hp_label.text = "❤️ HP: " + str(class_data.max_hp)
		dmg_label.text = "⚔️ DMG: " + str(class_data.attack_damage)
		move_label.text = " MOVE: " + str(class_data.move_range)
		if armor_label:
			armor_label.text = "🛡️ ARMOR: " + str(class_data.max_armor)

func _on_prev_pressed() -> void:
	SquadManager.cycle_class(slot_index, -1, squad)
	update_ui()

func _on_next_pressed() -> void:
	SquadManager.cycle_class(slot_index, 1, squad)
	update_ui()

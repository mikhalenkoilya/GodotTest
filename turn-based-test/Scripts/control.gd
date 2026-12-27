# res://Scripts/control.gd
extends Control

const CHARACTER_CARD_SCENE = preload("res://scenes/character_card.tscn")

func _ready() -> void:
	SquadManager.enemy_squad_classes = SquadManager.generate_random_enemy_squad()
	_spawn_character_cards(%PlayerCards, SquadManager.squad_classes)
	_spawn_character_cards(%EnemyCards, SquadManager.enemy_squad_classes)
	%StartBattleButton.pressed.connect(_on_start_battle_pressed)

func _spawn_character_cards(container: HBoxContainer, squad: Array[String]) -> void:
	for i in range(squad.size()):
		var card = CHARACTER_CARD_SCENE.instantiate()
		container.add_child(card)
		card.setup(i, squad)

func _on_start_battle_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/world.tscn")

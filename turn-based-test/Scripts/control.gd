# res://Scripts/control.gd
extends Control

const CHARACTER_CARD_SCENE = preload("res://scenes/character_card.tscn")
const Arena = preload("res://Scripts/arena.gd")
const OPEN_TILE := Color("#bac2cb")
const BLOCKED_TILE := Color("#363e48")

@onready var preview: Control = %Preview

func _ready() -> void:
	SquadManager.enemy_squad_classes = SquadManager.generate_random_enemy_squad()
	_spawn_character_cards(%PlayerCards, SquadManager.squad_classes)
	_spawn_character_cards(%EnemyCards, SquadManager.enemy_squad_classes)
	_setup_selector(%Background, Arena.BACKGROUNDS.keys(), SquadManager.arena_background)
	_setup_selector(%ObstacleMap, Arena.LAYOUTS.keys(), SquadManager.obstacle_map)
	preview.draw.connect(_draw_preview)
	%StartBattleButton.pressed.connect(_on_start_battle_pressed)

func _setup_selector(button: OptionButton, options: Array, current: String) -> void:
	for option in options:
		button.add_item(option)
	button.select(options.find(current))
	button.item_selected.connect(_update_arena)

func _update_arena(_index: int) -> void:
	SquadManager.arena_background = %Background.text
	SquadManager.obstacle_map = %ObstacleMap.text
	preview.queue_redraw()

func _draw_preview() -> void:
	var obstacles := Arena.obstacle_cells(SquadManager.obstacle_map)
	var bounds := BattleState.DEFAULT_ARENA
	var tile := preview.size / Vector2(bounds.size)
	for x in bounds.size.x:
		for y in bounds.size.y:
			var cell := Vector2i(x, y)
			var color := BLOCKED_TILE if cell in obstacles else OPEN_TILE
			preview.draw_rect(Rect2(Vector2(cell) * tile, tile - Vector2.ONE), color)

func _spawn_character_cards(container: HBoxContainer, squad: Array[String]) -> void:
	for i in range(squad.size()):
		var card = CHARACTER_CARD_SCENE.instantiate()
		container.add_child(card)
		card.setup(i, squad)

func _on_start_battle_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/world.tscn")

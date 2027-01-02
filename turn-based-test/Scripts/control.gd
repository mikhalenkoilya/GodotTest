# res://Scripts/control.gd
extends Control

const CHARACTER_CARD_SCENE = preload("res://scenes/character_card.tscn")
const Arena = preload("res://Scripts/arena.gd")
const Obstacles = preload("res://Scripts/arena_obstacles.gd")
const OPEN_TILE := Color("#353c48")

@onready var preview: Control = %Preview

func _ready() -> void:
	SquadManager.obstacle_seed = randi()
	var legend := VBoxContainer.new()
	legend.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	$Layout/Arena.add_child(legend)
	for entry in [["Breakable", Obstacles.BREAKABLE_COLOR], ["Permanent", Obstacles.SOLID_COLOR]]:
		var label := Label.new()
		label.text = "■  " + entry[0]
		label.add_theme_color_override("font_color", entry[1].lightened(0.25))
		legend.add_child(label)
	var format := OptionButton.new()
	format.add_item("3v3    /    8×8")
	format.add_item("4v4    /    10×10")
	format.select(SquadManager.squad_classes.size() - 3)
	$Layout/Arena.add_child(format)
	format.item_selected.connect(_format_changed)
	
	SquadManager.enemy_squad_classes = SquadManager.generate_random_enemy_squad(SquadManager.squad_classes.size())
	var large := SquadManager.squad_classes.size() == 4
	_spawn_character_cards(%PlayerCards, SquadManager.squad_classes)
	_spawn_character_cards(%EnemyCards, SquadManager.enemy_squad_classes)
	_setup_selector(%Background, Arena.PROVINCES.keys() if large else Arena.BACKGROUNDS.keys(), SquadManager.arena_background)
	_setup_selector(%ObstacleMap, Arena.LARGE.keys() if large else Arena.LAYOUTS.keys(), SquadManager.obstacle_map)
	_update_arena(0)
	preview.draw.connect(_draw_preview)
	
	%StartBattleButton.pressed.connect(_on_start_battle_pressed)
	
	var back_button := Button.new()
	back_button.text = "Back to Main Menu"
	back_button.custom_minimum_size = Vector2(220, 48)
	back_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	$Layout.add_child(back_button)
	back_button.pressed.connect(_on_back_to_menu_pressed)

func _format_changed(index: int) -> void:
	var squad := SquadManager.squad_classes
	if index == 0:
		squad.resize(3)
	else:
		squad.append(SquadManager.available_classes.filter(func(role): return role not in squad).pick_random())
	get_tree().reload_current_scene()

func _setup_selector(button: OptionButton, options: Array, current: String) -> void:
	for option in options:
		button.add_item(option)
	button.select(maxi(0, options.find(current)))
	button.item_selected.connect(_update_arena)

func _update_arena(_index: int) -> void:
	SquadManager.arena_background = %Background.text
	SquadManager.obstacle_map = %ObstacleMap.text
	preview.queue_redraw()

func _draw_preview() -> void:
	var obstacles := Arena.obstacle_cells(SquadManager.obstacle_map)
	var breakable := Obstacles.roll(SquadManager.obstacle_map, SquadManager.obstacle_seed)
	var bounds := Rect2i(0, 0, 10, 10) if SquadManager.squad_classes.size() == 4 else BattleState.DEFAULT_ARENA
	var tile := preview.size / Vector2(bounds.size)
	for x in bounds.size.x:
		for y in bounds.size.y:
			var cell := Vector2i(x, y)
			var color := Obstacles.SOLID_COLOR if cell in obstacles else OPEN_TILE
			if cell in breakable:
				color = Obstacles.BREAKABLE_COLOR
			preview.draw_rect(Rect2(Vector2(cell) * tile, tile - Vector2.ONE), color)

func _spawn_character_cards(container: HBoxContainer, squad: Array[String]) -> void:
	for i in range(squad.size()):
		var card = CHARACTER_CARD_SCENE.instantiate()
		container.add_child(card)
		if squad.size() == 4:
			card.custom_minimum_size.x = 138
			card.sprite_rect.custom_minimum_size.y = 138
		card.setup(i, squad)

func _on_start_battle_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/world.tscn")

func _on_back_to_menu_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")

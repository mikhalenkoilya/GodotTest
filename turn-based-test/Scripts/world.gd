extends Node2D

const ACTOR_SCENE = preload("res://scenes/actor_player.tscn")
const PAUSE_MENU = preload("res://scenes/pause_menu.tscn")

# Each entry lists the left half. Rotate it to match the opposing spawns.
const OBSTACLE_SOURCE := 1 # Impassable tile with move_cost 0.
const QUICK_ART := {
	"Open": {
		"floor": preload("res://data/quick_battle/art/marketplace.png"),
		"grid": Color(0.25, 0.13, 0.08, 0.46),
	},
	"Island": {
		"floor": preload("res://data/quick_battle/art/marketplace.png"),
		"obstacle": preload("res://data/quick_battle/art/orange_crate.png"),
		"grid": Color(0.25, 0.13, 0.08, 0.46),
	},
	"Gate": {
		"floor": preload("res://data/quick_battle/art/taverna_basement.png"),
		"obstacle": preload("res://data/quick_battle/art/wine_barrel.png"),
		"scale": 1.2,
		"grid": Color(1, 0.9, 0.7, 0.32),
	},
	"Switchback": {
		"floor": preload("res://data/quick_battle/art/favela_ludus.png"),
		"obstacle": preload("res://data/quick_battle/art/training_post.png"),
		"scale": 1.5,
		"grid": Color(1, 0.9, 0.7, 0.4),
	},
}
const QUICK_MAPS := {
	"Open": [],
	# Split the fight around a solid central island.
	"Island": [Vector2i(3, 3), Vector2i(3, 4), Vector2i(2, 1), Vector2i(2, 6)],
	# Two walls leave a fast two-wide central gate and longer edge routes.
	"Gate": [Vector2i(3, 1), Vector2i(3, 2), Vector2i(3, 5), Vector2i(3, 6)],
	# Staggered screens let units switch lanes in the middle.
	"Switchback": [Vector2i(2, 2), Vector2i(2, 3), Vector2i(3, 5)],
}

@onready var turn_manager: Node = $Tiles/TurnManager

var arena_rect: Rect2
var obstacle_sprites: Node2D
var floor_image: TextureRect

func _ready() -> void:
	var tiles: TileMapLayer = $Tiles
	var bounds: Rect2i = turn_manager.arena_bounds
	var size := Vector2(tiles.tile_set.tile_size)
	var first := tiles.map_to_local(bounds.position) - size * 0.5
	arena_rect = Rect2(to_local(tiles.to_global(first)), Vector2(bounds.size) * size)
	$Camera2D.frame_arena(Rect2(to_global(arena_rect.position), arena_rect.size))

	_spawn_squad()
	var pause_menu := PAUSE_MENU.instantiate()
	add_child(pause_menu)
	pause_menu.main_menu_requested.connect(_on_exit_to_menu_pressed)
	pause_menu.ai_player_changed.connect(turn_manager.set_ai_player)
	
	if turn_manager:
		turn_manager.game_over.connect(_on_game_over)
	else:
		push_error("TurnManager not found at $Tiles/TurnManager!")
	
	start_battle() 

func _draw() -> void:
	if SquadManager.quick_battle:
		return
	# Keep the entire frame outside the playable tiles.
	var rim := arena_rect.grow(2.0)
	draw_rect(rim, Color("#241f1a"), false, 4.0)
	draw_rect(rim, Color("#ac8752"), false, 1.0)
	for x in [-1, 1]:
		for y in [-1, 1]:
			var corner := rim.get_center() + rim.size * Vector2(x, y) * 0.5
			draw_polyline([corner - Vector2(x * 9, 0), corner, corner - Vector2(0, y * 9)], Color("#ecc47e"), 2.0)

func _spawn_squad() -> void:
	var squad_size = SquadManager.squad_classes.size()
	for i in range(squad_size):
		var class_data = SquadManager.get_class_data(i, SquadManager.squad_classes)
		if not class_data: continue
		
		var new_actor = _create_actor(class_data, true, i)
		add_child(new_actor)
		turn_manager.register_actor(new_actor)
		print("✅ Spawned Ally: ", new_actor.name)

func _spawn_enemies() -> void:
	for i in range(SquadManager.enemy_squad_classes.size()):
		var class_data = SquadManager.get_class_data(i, SquadManager.enemy_squad_classes)
		if not class_data: continue
		
		var new_actor = _create_actor(class_data, false, i)
		add_child(new_actor)
		turn_manager.register_actor(new_actor)
		print("✅ Spawned Enemy: ", new_actor.name)

func _create_actor(class_data: ClassData, friendly: bool, index: int) -> Actor:
	var new_actor = ACTOR_SCENE.instantiate()
	new_actor.name = class_data.display_name + "_" + ("Ally" if friendly else "Enemy") + "_" + str(index)
	new_actor.class_data = class_data
	new_actor.is_friendly = friendly
	
	var spawn_point_name = ("SpawnPoint_" if friendly else "EnemySpawnPoint_") + str(index)
	var spawn_point = get_node_or_null(spawn_point_name)
	
	if spawn_point:
		new_actor.global_position = spawn_point.global_position
	else:
		push_warning("Spawn point '%s' not found! Using fallback." % spawn_point_name)
		var offset_x = 0.0 if friendly else 512.0
		new_actor.global_position = Vector2(offset_x + (index * 64.0), 128.0)
		
	return new_actor

# ✅ UPDATED: Game Over overlay with 2 buttons
func _on_game_over(player_won: bool) -> void:
	$PauseMenu.set_process_input(false)
	print("GAME OVER! Player won: ", player_won)
	
	# Disable further input processing on the turn manager
	if turn_manager:
		turn_manager.set_process_unhandled_input(false)
	
	# 1. Create a CanvasLayer to ensure UI is on top of everything
	var overlay = CanvasLayer.new()
	overlay.layer = 20
	overlay.name = "GameOverOverlay"
	add_child(overlay)
	
	# 2. Create a semi-transparent dark background
	var bg = ColorRect.new()
	bg.color = Color(0, 0, 0, 0.75)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(bg)
	
	# 3. Create a centered container for the text and buttons
	var container = VBoxContainer.new()
	container.alignment = BoxContainer.ALIGNMENT_CENTER
	container.set_anchors_preset(Control.PRESET_CENTER)
	container.offset_left = -200
	container.offset_right = 200
	container.offset_top = -120
	container.offset_bottom = 120
	container.add_theme_constant_override("separation", 20)
	overlay.add_child(container)
	
	# 4. Create the Victory/Defeat label
	var label = Label.new()
	label.text = "ПОБЕДА!" if player_won else "ПОРАЖЕНИЕ!"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 48)
	label.add_theme_color_override("font_color", Color.GREEN if player_won else Color.RED)
	container.add_child(label)
	
	# 5. Create the "New Battle" button
	var new_battle_button = Button.new()
	new_battle_button.text = "⚔️ Начать новый бой"
	new_battle_button.custom_minimum_size = Vector2(220, 50)
	new_battle_button.set_anchors_preset(Control.PRESET_CENTER)
	new_battle_button.offset_left = -110
	new_battle_button.offset_right = 110
	new_battle_button.offset_top = 30
	new_battle_button.offset_bottom = 80
	new_battle_button.pressed.connect(_on_new_battle_pressed)
	container.add_child(new_battle_button)
	
	# 6. Create the "Exit to Menu" button
	var exit_button = Button.new()
	exit_button.text = "🚪 Выйти в меню"
	exit_button.custom_minimum_size = Vector2(220, 50)
	exit_button.set_anchors_preset(Control.PRESET_CENTER)
	exit_button.offset_left = -110
	exit_button.offset_right = 110
	exit_button.offset_top = 90
	exit_button.offset_bottom = 140
	exit_button.pressed.connect(_on_exit_to_menu_pressed)
	container.add_child(exit_button)

# 🆕 NEW: Instant restart with fresh random squads
func _on_new_battle_pressed() -> void:
	print("🔄 Starting new battle...")
	
	# 1. Remove the game over overlay
	var overlay = get_node_or_null("GameOverOverlay")
	if overlay:
		overlay.queue_free()
	
	# 2. Clear all existing actors
	for child in get_children():
		if child is Actor:
			child.queue_free()
	
	turn_manager.reset_battle()
	SquadManager.randomize_teams()
	_spawn_squad()
	start_battle()
	print("✅ New battle started!")

# 🆕 UPDATED: Exit to main menu (not pre_combat_screen)
func _on_exit_to_menu_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")

func _create_quick_map_layers() -> void:
	var backdrop := CanvasLayer.new()
	backdrop.layer = -1
	add_child(backdrop)
	floor_image = TextureRect.new()
	floor_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	floor_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.add_child(floor_image)
	floor_image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# Sort individual props alongside the actors parented to World.
	y_sort_enabled = true
	obstacle_sprites = Node2D.new()
	add_child(obstacle_sprites)
	obstacle_sprites.transform = $Tiles.transform
	obstacle_sprites.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	obstacle_sprites.y_sort_enabled = true

func _clear_quick_obstacles() -> void:
	var tiles: TileMapLayer = $Tiles
	for cell in tiles.get_used_cells_by_id(OBSTACLE_SOURCE):
		tiles.erase_cell(cell)
	for sprite in obstacle_sprites.get_children():
		sprite.free()

func _show_quick_map(map_name: String) -> void:
	if not floor_image:
		_create_quick_map_layers()
	_clear_quick_obstacles()
	var art: Dictionary = QUICK_ART[map_name]
	floor_image.texture = art.floor
	$Tiles/BackGroundLayer.self_modulate = art.grid
	var tiles: TileMapLayer = $Tiles
	var last := BattleState.DEFAULT_ARENA.end - Vector2i.ONE
	for cell: Vector2i in QUICK_MAPS[map_name]:
		tiles.set_cell(cell, OBSTACLE_SOURCE, Vector2i.ZERO)
		tiles.set_cell(last - cell, OBSTACLE_SOURCE, Vector2i.ZERO)
	# Hide the solid obstacle tiles and draw the props at their own scale.
	tiles.self_modulate = Color.TRANSPARENT
	var factor: float = art.get("scale", 1.0)
	for cell in tiles.get_used_cells_by_id(OBSTACLE_SOURCE):
		var prop := Sprite2D.new()
		prop.texture = art.obstacle
		prop.scale = Vector2.ONE * factor
		prop.z_index = 1 # Same as standing fighters.
		prop.position = tiles.map_to_local(cell)
		# Raise the artwork without shifting the tile's sorting point.
		prop.offset.y = -tiles.tile_set.tile_size.y * (factor - 1.0) * 0.5 / factor
		obstacle_sprites.add_child(prop)

func start_battle() -> void:
	if SquadManager.quick_battle:
		if SquadManager.quick_map.is_empty():
			SquadManager.quick_map = QUICK_MAPS.keys().pick_random()
		_show_quick_map(SquadManager.quick_map)
	$PauseMenu.set_process_input(true)
	push_warning("🎮 Starting battle...")
	
	if not turn_manager:
		push_error("❌ TurnManager not found!")
		return
	
	# The world can also be launched directly from the editor.
	if SquadManager.enemy_squad_classes.is_empty():
		SquadManager.enemy_squad_classes = SquadManager.generate_random_enemy_squad()

	_spawn_enemies()
	
	# Start the battle in TurnManager
	turn_manager.start_battle()
	push_warning("✅ Battle started!")

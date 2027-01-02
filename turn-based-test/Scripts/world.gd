extends Node2D

const ACTOR_SCENE = preload("res://scenes/actor_player.tscn")
const PAUSE_MENU = preload("res://scenes/pause_menu.tscn")

const Arena = preload("res://Scripts/arena.gd")
const Obstacles = preload("res://Scripts/arena_obstacles.gd")
const OBSTACLE_SOURCE := 1
const QUICK_MAPS := Arena.LAYOUTS
const QUICK_BACKGROUNDS := {
	"Open": "Marketplace",
	"Island": "Marketplace",
	"Gate": "Taverna Basement",
	"Switchback": "Favela Ludus",
	"Stalls": "Marketplace",
	"Spine": Arena.PIT,
	"Courtyard": "Favela Ludus",
}

@onready var turn_manager: Node = $Tiles/TurnManager

var arena_rect: Rect2
var obstacle_sprites: Node2D
var floor_image: TextureRect
var campaign_ids := {}
var rival_ids := {}

func _ready() -> void:
	var tiles: TileMapLayer = $Tiles
	var count := Campaign.team_size() if Campaign.fighting else SquadManager.squad_classes.size()
	if count == 4:
		var floor_layer: TileMapLayer = $Tiles/BackGroundLayer
		for x in 10:
			for y in 10:
				var src := Vector2i(x % 8, y % 8)
				floor_layer.set_cell(Vector2i(x, y), floor_layer.get_cell_source_id(src), floor_layer.get_cell_atlas_coords(src), floor_layer.get_cell_alternative_tile(src))
		turn_manager.arena_bounds = Rect2i(0, 0, 10, 10)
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

func _spawn_squad() -> void:
	if Campaign.fighting:
		for i in Campaign.team_size():
			var id: int = Campaign.data.squad[i]
			var fighter := _create_actor(Campaign.stats(id), true, i)
			add_child(fighter)
			turn_manager.register_actor(fighter)
			campaign_ids[fighter.battle_id] = id
		return
	var squad_size = SquadManager.squad_classes.size()
	for i in range(squad_size):
		var class_data = SquadManager.get_class_data(i, SquadManager.squad_classes)
		if not class_data: continue
		
		var new_actor = _create_actor(class_data, true, i)
		add_child(new_actor)
		turn_manager.register_actor(new_actor)
		print("✅ Spawned Ally: ", new_actor.name)

func _spawn_enemies() -> void:
	if Campaign.fighting:
		var foe := Campaign.opponent()
		for i in foe.squad.size():
			var id: int = foe.squad[i]
			var fighter := _create_actor(Campaign.Rules.stats(foe, id), false, i)
			add_child(fighter)
			turn_manager.register_actor(fighter)
			rival_ids[fighter.battle_id] = id
		return
	var enemies := SquadManager.enemy_squad_classes
	for i in range(enemies.size()):
		var class_data = SquadManager.get_class_data(i, enemies)
		if not class_data: continue
		
		var new_actor = _create_actor(class_data, false, i)
		add_child(new_actor)
		turn_manager.register_actor(new_actor)
		print("✅ Spawned Enemy: ", new_actor.name)

func _create_actor(class_data: ClassData, friendly: bool, index: int) -> Actor:
	var new_actor = ACTOR_SCENE.instantiate()
	new_actor.name = class_data.display_name + "_" + ("Ally" if friendly else "Enemy") + "_" + str(index)
	var trained := false
	if not Campaign.fighting:
		if SquadManager.quick_battle:
			trained = SquadManager.squad_classes.size() == 4 and index in SquadManager.quick_veterans[friendly]
		else:
			trained = SquadManager.trained_slots.get(("ally" if friendly else "enemy") + str(index), false)
	new_actor.class_data = class_data.with_training() if trained else class_data
	new_actor.is_friendly = friendly
	
	var spawn_point_name = ("SpawnPoint_" if friendly else "EnemySpawnPoint_") + str(index)
	var spawn_point = get_node_or_null(spawn_point_name)
	
	if Campaign.fighting or turn_manager.arena_bounds.size.x == 10:
		var cell := Arena.campaign_spawn(Campaign.team_size() if Campaign.fighting else 4, friendly, index)
		new_actor.global_position = $Tiles.to_global($Tiles.map_to_local(cell))
	elif spawn_point:
		new_actor.global_position = spawn_point.global_position
	else:
		push_warning("Spawn point '%s' not found! Using fallback." % spawn_point_name)
		var offset_x = 0.0 if friendly else 512.0
		new_actor.global_position = Vector2(offset_x + (index * 64.0), 128.0)
		
	return new_actor

# ✅ UPDATED: Game Over overlay with 2 buttons
func _on_game_over(player_won: bool) -> void:
	$PauseMenu.set_process_input(false)
	if not campaign_ids.is_empty():
		if Campaign.fighting:
			var fallen := []
			for id in campaign_ids:
				if turn_manager.battle_state.units[id].is_dead:
					fallen.append(campaign_ids[id])
			var enemy_fallen := []
			for id in rival_ids:
				if turn_manager.battle_state.units[id].is_dead:
					enemy_fallen.append(rival_ids[id])
			Campaign.resolve(player_won, fallen, enemy_fallen)
			get_tree().change_scene_to_file.call_deferred(Campaign.HUB)
		return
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
	if SquadManager.quick_battle:
		SquadManager.new_quick_battle()
		get_tree().reload_current_scene()
		return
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
	SquadManager.randomize_teams(SquadManager.squad_classes.size())
	_spawn_squad()
	start_battle()
	print("✅ New battle started!")

# 🆕 UPDATED: Exit to main menu (not pre_combat_screen)
func _on_exit_to_menu_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")

func _create_map_layers() -> void:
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

func _clear_obstacles() -> void:
	var tiles: TileMapLayer = $Tiles
	turn_manager.breakable_props.clear()
	for cell in tiles.get_used_cells_by_id(OBSTACLE_SOURCE):
		tiles.erase_cell(cell)
	for sprite in obstacle_sprites.get_children():
		sprite.free()

func _show_quick_map(map_name: String) -> void:
	_show_map(QUICK_BACKGROUNDS[map_name], map_name)

func _show_map(background: String, map_name: String) -> void:
	if not floor_image:
		_create_map_layers()
	_clear_obstacles()
	var art: Dictionary
	if Arena.PROVINCES.has(background):
		art = {"floor":Arena.PROVINCES[background], "grid":Color(0.27, 0.13, 0.06, 0.5)}
	else:
		art = Arena.BACKGROUNDS[background]
	floor_image.texture = art.floor
	$Tiles/BackGroundLayer.self_modulate = art.grid
	var tiles: TileMapLayer = $Tiles
	var obstacle_seed: int = Campaign.data.get("obstacle_seed", 0) if Campaign.fighting else SquadManager.obstacle_seed
	var breakable := Obstacles.roll(map_name, obstacle_seed)
	# Hide the solid obstacle tiles and draw the props at their own scale.
	tiles.self_modulate = Color.TRANSPARENT
	for cell in Arena.obstacle_cells(map_name):
		tiles.set_cell(cell, OBSTACLE_SOURCE, Vector2i.ZERO)
		var prop := Sprite2D.new()
		Obstacles.configure(prop, background, cell in breakable, tiles.tile_set.tile_size)
		if cell in breakable:
			turn_manager.breakable_props[cell] = prop
		prop.z_index = 1 # Same as standing fighters.
		prop.position = tiles.map_to_local(cell)
		obstacle_sprites.add_child(prop)

func start_battle() -> void:
	if Campaign.fighting:
		_show_map(Campaign.data.venue, Campaign.data.layout)
	elif SquadManager.quick_battle and SquadManager.squad_classes.size() == 4:
		if SquadManager.quick_map.is_empty():
			SquadManager.quick_map = Arena.LARGE.keys().pick_random()
			SquadManager.arena_background = Arena.PROVINCES.keys().pick_random()
		_show_map(SquadManager.arena_background, SquadManager.quick_map)
	elif SquadManager.quick_battle:
		if SquadManager.quick_map.is_empty():
			SquadManager.quick_map = QUICK_MAPS.keys().pick_random()
		_show_quick_map(SquadManager.quick_map)
	else:
		_show_map(SquadManager.arena_background, SquadManager.obstacle_map)
	$PauseMenu.set_process_input(true)
	push_warning("🎮 Starting battle...")
	
	if not turn_manager:
		push_error("❌ TurnManager not found!")
		return
	
	# The world can also be launched directly from the editor.
	if not Campaign.fighting and SquadManager.enemy_squad_classes.is_empty():
		SquadManager.enemy_squad_classes = SquadManager.generate_random_enemy_squad()

	_spawn_enemies()
	
	# Start the battle in TurnManager
	turn_manager.start_battle()
	push_warning("✅ Battle started!")

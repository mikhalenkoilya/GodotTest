extends GutTest

var original_player: Array[String]
var original_enemy: Array[String]
var original_quick: bool
var original_map: String
var original_background: String
var original_layout: String
var original_obstacle_seed: int
var original_ai: bool

func before_each():
	original_ai = SquadManager.ai_player
	SquadManager.ai_player = false
	original_obstacle_seed = SquadManager.obstacle_seed
	original_background = SquadManager.arena_background
	original_layout = SquadManager.obstacle_map
	SquadManager.arena_background = "Marketplace"
	SquadManager.obstacle_map = "Open"
	original_map = SquadManager.quick_map
	SquadManager.quick_map = ""
	original_quick = SquadManager.quick_battle
	SquadManager.quick_battle = false
	original_player = SquadManager.squad_classes
	original_enemy = SquadManager.enemy_squad_classes
	SquadManager.squad_classes = original_player.duplicate()

func after_each():
	SquadManager.ai_player = original_ai
	SquadManager.obstacle_seed = original_obstacle_seed
	SquadManager.arena_background = original_background
	SquadManager.obstacle_map = original_layout
	SquadManager.quick_map = original_map
	SquadManager.quick_battle = original_quick
	SquadManager.squad_classes = original_player
	SquadManager.enemy_squad_classes = original_enemy

func test_battle_spawns_both_edited_teams():
	var setup = load("res://scenes/pre_combat_screen.tscn").instantiate()
	add_child_autofree(setup)
	var players = setup.get_node("%PlayerCards")
	var enemies = setup.get_node("%EnemyCards")
	assert_eq(players.get_child_count(), 3)
	assert_eq(enemies.get_child_count(), 3)
	var enemy_before := SquadManager.enemy_squad_classes.duplicate()
	enemies.get_child(1).next_button.pressed.emit()
	assert_ne(SquadManager.enemy_squad_classes[1], enemy_before[1])
	assert_eq(SquadManager.squad_classes, original_player)
	var selected := SquadManager.enemy_squad_classes.duplicate()
	players.get_child(0).prev_button.pressed.emit()
	assert_ne(SquadManager.squad_classes[0], original_player[0])
	assert_eq(SquadManager.enemy_squad_classes, selected)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_true(setup.get_global_rect().encloses(enemies.get_global_rect()))
	assert_true(setup.get_global_rect().encloses(players.get_global_rect()))
	var world = load("res://scenes/world.tscn").instantiate()
	add_child_autofree(world)
	var allies: Array[String] = []
	var foes: Array[String] = []
	for actor in world.get_children():
		if actor is Actor:
			if actor.is_friendly:
				allies.append(actor.class_data.resource_path)
			else:
				foes.append(actor.class_data.resource_path)
	assert_eq(allies, SquadManager.squad_classes)
	assert_eq(foes, selected)
	assert_true(world.get_node("Tiles").get_used_cells().is_empty())

func test_set_battle_combines_each_background_and_layout():
	var setup = preload("res://scenes/pre_combat_screen.tscn").instantiate()
	add_child_autofree(setup)
	var background: OptionButton = setup.get_node("%Background")
	var layout: OptionButton = setup.get_node("%ObstacleMap")
	assert_eq(background.item_count, 4)
	assert_eq(background.text, "Marketplace")
	assert_eq(layout.item_count, 7)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_true(setup.get_global_rect().encloses(setup.get_node("%StartBattleButton").get_global_rect()))
	for i in background.item_count:
		background.select(i)
		background.item_selected.emit(i)
		var art: Dictionary = setup.Arena.BACKGROUNDS[background.get_item_text(i)]
		for j in layout.item_count:
			layout.select(j)
			layout.item_selected.emit(j)
			var world = preload("res://scenes/world.tscn").instantiate()
			add_child(world)
			assert_eq(world.floor_image.texture, art.floor)
			var expected: Array = setup.Arena.obstacle_cells(layout.get_item_text(j))
			assert_eq(world.obstacle_sprites.get_child_count(), expected.size())
			var board: BattleState = world.turn_manager.battle_state
			var breakable := setup.Obstacles.roll(layout.text, SquadManager.obstacle_seed) as Array
			assert_eq(board.breakable_cells, breakable)
			for prop in world.obstacle_sprites.get_children():
				var cell: Vector2i = world.get_node("Tiles").local_to_map(prop.position)
				if cell in breakable and art.has("obstacle") and background.text != setup.Arena.PIT:
					assert_eq(prop.texture, art.obstacle)
				else:
					assert_eq(prop.texture, setup.Obstacles.ATLAS)
					var frames: Dictionary = setup.Obstacles.BREAKABLE if cell in breakable else setup.Obstacles.SOLID
					assert_eq(prop.frame, frames[background.text])
			for cell in expected:
				assert_eq(board.tile_cost(cell), BattleState.BLOCKED)
			world.free()
	assert_eq(SquadManager.quick_map, "")

func test_quick_restart_keeps_layout_until_new_battle():
	SquadManager.quick_battle = true
	SquadManager.randomize_teams()
	var scene := preload("res://scenes/world.tscn")
	var world := scene.instantiate()
	add_child(world)
	var cells := world.get_node("Tiles").get_used_cells() as Array[Vector2i]
	var breakable: Array = world.turn_manager.battle_state.breakable_cells
	cells.sort()
	assert_true(world.QUICK_MAPS.has(SquadManager.quick_map))
	world.free()
	var restarted := scene.instantiate()
	add_child_autofree(restarted)
	var restored := restarted.get_node("Tiles").get_used_cells() as Array[Vector2i]
	restored.sort()
	assert_eq(restored, cells)
	assert_eq(restarted.turn_manager.battle_state.breakable_cells, breakable)
	SquadManager.randomize_teams()
	assert_true(SquadManager.quick_map.is_empty())

func test_click_breaks_only_the_highlighted_prop_and_restart_restores_it():
	SquadManager.obstacle_map = "Stalls"
	SquadManager.squad_classes = ["res://data/classes/Dimachaerus.tres",
		"res://data/classes/Retiarius.tres", "res://data/classes/Thraex.tres"]
	SquadManager.enemy_squad_classes = ["res://data/classes/Secutor.tres",
		"res://data/classes/Scissor.tres", "res://data/classes/Murmillo.tres"]
	var scene := preload("res://scenes/world.tscn")
	var world = scene.instantiate()
	var cell := Vector2i(2, 1)
	for s in 100:
		if cell in world.Obstacles.roll("Stalls", s):
			SquadManager.obstacle_seed = s
			break
	add_child(world)
	var tm = world.turn_manager
	var props: Node2D = world.obstacle_sprites
	var count := props.get_child_count()
	var old: Sprite2D = tm.breakable_props[cell]
	await tm._handle_left_click(Vector2i(1, 1))
	assert_has(tm.highlighted_cells, cell)
	await tm._handle_left_click(cell)
	assert_false(is_instance_valid(old))
	assert_eq(props.get_child_count(), count - 1)
	assert_eq(tm.tile_map.get_cell_source_id(cell), -1)
	assert_true(BattleGrid.open(tm.battle_state, cell))
	world.free()
	var restarted = scene.instantiate()
	add_child_autofree(restarted)
	assert_true(restarted.turn_manager.battle_state.is_breakable(cell))
	assert_eq(restarted.obstacle_sprites.get_child_count(), count)

func test_new_battle_replaces_previous_obstacles():
	SquadManager.quick_battle = false
	SquadManager.obstacle_map = "Island"
	var world = preload("res://scenes/world.tscn").instantiate()
	add_child_autofree(world)
	var tiles: TileMapLayer = world.get_node("Tiles")
	var props: Node2D = world.obstacle_sprites
	var old_sprites := props.get_children()
	assert_eq(old_sprites.size(), 8)

	SquadManager.obstacle_map = "Switchback"
	world.turn_manager.game_over.emit(true)
	var overlay := world.get_node("GameOverOverlay") as CanvasLayer
	var new_battle := overlay.find_children("*", "Button", true, false)[0] as Button
	new_battle.pressed.emit()

	assert_same(world.obstacle_sprites, props)
	for sprite in old_sprites:
		assert_false(is_instance_valid(sprite))
	var layout: Array = world.QUICK_MAPS[SquadManager.obstacle_map]
	assert_eq(props.get_child_count(), layout.size() * 2)
	var board: BattleState = world.turn_manager.battle_state
	for y in 8:
		for x in 8:
			var cell := Vector2i(x, y)
			var blocked := layout.has(cell) or layout.has(Vector2i(7, 7) - cell)
			assert_eq(tiles.get_cell_source_id(cell) == world.OBSTACLE_SOURCE, blocked)
			assert_eq(board.tile_cost(cell) == BattleState.BLOCKED, blocked)

func test_open_map_stays_open_on_restart():
	SquadManager.quick_battle = true
	SquadManager.quick_map = "Open"
	for i in 2:
		var world = load("res://scenes/world.tscn").instantiate()
		add_child(world)
		assert_eq(SquadManager.quick_map, "Open")
		assert_true(world.get_node("Tiles").get_used_cells().is_empty())
		assert_eq(world.obstacle_sprites.get_child_count(), 0)
		world.free()

func test_quick_maps_are_symmetric_connected_and_clear_of_spawns():
	SquadManager.quick_battle = true
	var world = load("res://scenes/world.tscn").instantiate()
	add_child_autofree(world)
	var tiles: TileMapLayer = world.get_node("Tiles")
	var manager = tiles.get_node("TurnManager")
	var initial: BattleState = manager.battle_state
	assert_eq(tiles.get_used_cells().size(), world.QUICK_MAPS[SquadManager.quick_map].size() * 2)
	for cell in tiles.get_used_cells():
		assert_eq(initial.tile_cost(cell), BattleState.BLOCKED)
	manager.reset_battle()
	assert_eq(world.QUICK_MAPS.size(), 7)
	for map_name in world.QUICK_MAPS:
		var layout: Array = world.QUICK_MAPS[map_name]
		world._show_quick_map(map_name)
		assert_eq(world.obstacle_sprites.get_child_count(), layout.size() * 2)
		var board: BattleState = manager.capture_battle_state()
		assert_eq(tiles.get_used_cells().size(), layout.size() * 2)
		for cell in tiles.get_used_cells():
			assert_true(board.contains(cell))
			assert_eq(board.tile_cost(cell), BattleState.BLOCKED)
			assert_eq(board.tile_cost(Vector2i(7, 7) - cell), BattleState.BLOCKED)
		for unit in initial.units.values():
			assert_true(BattleGrid.open(board, unit.cell))
			assert_true(BattleGrid.open(board, Vector2i(1 if unit.is_friendly else 6, unit.cell.y)))
		var reachable := BattleGrid.reachable(board, Vector2i.ZERO, 64)
		assert_eq(reachable.size(), 63 - layout.size() * 2)

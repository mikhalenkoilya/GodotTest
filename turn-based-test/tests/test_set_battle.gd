extends GutTest

var original_player: Array[String]
var original_enemy: Array[String]
var original_quick: bool
var original_layout: Array

func before_each():
	original_layout = SquadManager.quick_layout
	SquadManager.quick_layout = []
	original_quick = SquadManager.quick_battle
	SquadManager.quick_battle = false
	original_player = SquadManager.squad_classes
	original_enemy = SquadManager.enemy_squad_classes
	SquadManager.squad_classes = original_player.duplicate()

func after_each():
	SquadManager.quick_layout = original_layout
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

func test_quick_restart_keeps_layout_until_new_battle():
	SquadManager.quick_battle = true
	SquadManager.randomize_teams()
	var scene := preload("res://scenes/world.tscn")
	var world := scene.instantiate()
	add_child(world)
	var cells := world.get_node("Tiles").get_used_cells() as Array[Vector2i]
	cells.sort()
	assert_false(SquadManager.quick_layout.is_empty())
	world.free()
	var restarted := scene.instantiate()
	add_child_autofree(restarted)
	var restored := restarted.get_node("Tiles").get_used_cells() as Array[Vector2i]
	restored.sort()
	assert_eq(restored, cells)
	SquadManager.randomize_teams()
	assert_true(SquadManager.quick_layout.is_empty())

func test_quick_maps_are_symmetric_connected_and_clear_of_spawns():
	SquadManager.quick_battle = true
	var world = load("res://scenes/world.tscn").instantiate()
	add_child_autofree(world)
	var tiles: TileMapLayer = world.get_node("Tiles")
	var manager = tiles.get_node("TurnManager")
	var initial: BattleState = manager.battle_state
	assert_false(tiles.get_used_cells().is_empty())
	for cell in tiles.get_used_cells():
		assert_eq(initial.tile_cost(cell), BattleState.BLOCKED)
	manager.reset_battle()
	assert_eq(world.QUICK_MAPS.size(), 3)
	for layout in world.QUICK_MAPS.values():
		world._set_obstacles(layout)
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

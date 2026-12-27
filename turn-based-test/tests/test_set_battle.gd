extends GutTest

var original_player: Array[String]
var original_enemy: Array[String]

func before_each():
	original_player = SquadManager.squad_classes
	original_enemy = SquadManager.enemy_squad_classes
	SquadManager.squad_classes = original_player.duplicate()

func after_each():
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

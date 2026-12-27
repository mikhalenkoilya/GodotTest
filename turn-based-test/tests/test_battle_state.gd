extends "res://addons/gut/test.gd"

const TurnManager = preload("res://Scripts/TurnManager.gd")

var tm: TurnManager
var ally: Actor
var enemy: Actor

func before_each() -> void:
	var map := TileMapLayer.new()
	map.tile_set = TileSet.new()
	map.position = Vector2(32, 64)
	add_child_autofree(map)
	tm = TurnManager.new()
	map.add_child(tm)
	ally = _spawn(Vector2i(1, 2), true)
	enemy = _spawn(Vector2i(3, 2), false)
	tm.current_actor = ally
	tm.actor_start_global_pos = map.to_global(map.map_to_local(Vector2i.ZERO))
	tm.current_phase = BattleState.Phase.ATTACK
	tm.round_number = 3
	tm.turn_queue.append(enemy)

func _spawn(cell: Vector2i, friendly: bool) -> Actor:
	var actor := Actor.new()
	actor.class_data = ClassData.new()
	actor.is_friendly = friendly
	actor.show_bars = false
	tm.tile_map.add_child(actor)
	actor.position = tm.tile_map.map_to_local(cell)
	tm.register_actor(actor)
	return actor

func test_capture_uses_stable_ids_and_grid_coordinates():
	ally.taunt_source = enemy
	var skill: SkillData = load("res://data/skills/overwatch.tres")
	tm._standalone_watchers.append(BattleState.OverwatchState.new(enemy.battle_id, skill, skill.effects[0]))
	var state := tm.capture_battle_state()
	var copy := state.clone()
	assert_eq(copy.round_number, 3)
	assert_eq(copy.current_phase, BattleState.Phase.ATTACK)
	assert_eq(copy.turn_start_cell, Vector2i.ZERO)
	assert_eq(copy.current_unit_id, ally.battle_id)
	assert_eq(copy.units[ally.battle_id].cell, Vector2i(1, 2))
	assert_eq(copy.units[ally.battle_id].taunt_source_id, enemy.battle_id)
	assert_eq(copy.turn_queue[0], enemy.battle_id)
	assert_eq(copy.overwatch_watchers[0].unit_id, enemy.battle_id)
	assert_same(copy.overwatch_watchers[0].skill, skill)
	assert_same(copy.units[ally.battle_id].class_data, ally.class_data)
	copy.overwatch_watchers[0].unit_id = 0
	copy.turn_queue.clear()
	assert_eq(state.overwatch_watchers[0].unit_id, enemy.battle_id)
	assert_eq(state.turn_queue.size(), 1)
	var id := enemy.battle_id
	enemy.taunt_source = ally
	tm.friendly_actors.clear()
	var remaining := tm.capture_battle_state()
	assert_true(remaining.units.has(id))
	assert_eq(remaining.units[id].taunt_source_id, BattleState.NO_UNIT)

func test_mutable_effects_are_isolated_in_both_directions():
	ally.current_cooldowns["Net"] = 2
	ally.skills_used_this_turn.append("Net")
	ally.active_statuses.append(StatusEffect.new())
	var buff := IroncladAdvanceEffect.StatModifier.new()
	buff.value = 15
	ally.stat_modifiers.append(buff)
	var state := tm.capture_battle_state()
	var original := state.units[ally.battle_id]
	var branch := state.clone().units[ally.battle_id]
	branch.health = 0
	branch.cooldowns["Net"] = 0
	branch.skills_used_this_turn.clear()
	branch.statuses[0].duration = 9
	branch.modifiers[0].value = 0
	assert_eq(original.health, ally.current_health)
	assert_eq(original.cooldowns["Net"], 2)
	assert_eq(original.skills_used_this_turn.size(), 1)
	assert_eq(original.statuses[0].duration, 1)
	assert_eq(original.modifiers[0].value, 15)
	original.cooldowns.clear()
	original.statuses[0].duration = 4
	original.modifiers[0].value = 3
	assert_eq(ally.current_cooldowns["Net"], 2)
	assert_eq(ally.active_statuses[0].duration, 1)
	assert_eq(buff.value, 15)

func test_grid_costs_survive_cloning_and_source_changes():
	var costs: Dictionary[Vector2i, int] = {Vector2i.ZERO: 9999, Vector2i.RIGHT: 3}
	var state := BattleState.new(costs)
	costs.clear()
	var copy := state.clone()
	assert_eq(copy.tile_cost(Vector2i.ZERO), 9999)
	assert_eq(copy.tile_cost(Vector2i.RIGHT), 3)
	assert_eq(copy.tile_cost(Vector2i.DOWN), 1)
	assert_eq(copy.tile_cost(Vector2i.LEFT), BattleState.BLOCKED)

func test_restart_leaves_previous_snapshot_intact():
	var state := tm.capture_battle_state()
	tm.reset_battle()
	var fresh := tm.capture_battle_state()
	assert_eq(state.units.size(), 2)
	assert_true(fresh.units.is_empty())
	assert_eq(fresh.round_number, 0)
	assert_eq(fresh.current_unit_id, BattleState.NO_UNIT)
	assert_eq(_spawn(Vector2i.ZERO, true).battle_id, 1)

func test_movement_cast_keeps_destination_local():
	var skill: SkillData = load("res://data/skills/ironclad_advance.tres")
	var cast := BattleAction.cast(ally.battle_id, skill, 0, Vector2i.ONE)
	assert_eq(cast.destination, Vector2i.ONE)
	assert_false(skill.has_meta("ironclad_destination"))

func test_player_move_and_skill_match_independent_simulation():
	var skill: SkillData = load("res://data/skills/sica_cut.tres")
	ally.class_data.skills.append(skill)
	tm.reset_battle()
	tm.register_actor(ally)
	tm.register_actor(enemy)
	tm.start_battle()
	var simulation := tm.capture_battle_state()
	var dest := Vector2i(2, 2)
	var target_cell := simulation.units[enemy.battle_id].cell
	BattleRules.apply(simulation, BattleAction.move(ally.battle_id, dest))
	BattleRules.apply(simulation, BattleAction.cast(ally.battle_id, skill, enemy.battle_id))
	assert_eq(enemy.current_health, enemy.max_health)
	await tm._handle_left_click(dest)
	assert_eq(tm.current_phase, BattleState.Phase.ATTACK)
	tm._on_skill_selected(skill)
	await tm._handle_left_click(target_cell)
	assert_eq(tm.current_actor, enemy)
	assert_eq(tm.current_actor.battle_id, simulation.current_unit_id)
	assert_eq(tm.tile_map.local_to_map(ally.position), dest)
	assert_eq(enemy.current_health, simulation.units[enemy.battle_id].health)
	assert_eq(enemy.current_armor, simulation.units[enemy.battle_id].armor)
	assert_eq(ally.current_cooldowns, simulation.units[ally.battle_id].cooldowns)
	assert_lt(enemy.current_health, enemy.max_health)

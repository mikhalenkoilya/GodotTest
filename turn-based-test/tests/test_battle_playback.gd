extends GutTest

const TurnManager = preload("res://Scripts/TurnManager.gd")
const HUD = preload("res://scenes/CombatUI.tscn")
const FLURRY = preload("res://data/skills/flurry.tres")

var tm: TurnManager
var hud: Node
var attacker: Actor
var defender: Actor

func before_each():
	var world := Node2D.new()
	add_child_autofree(world)
	hud = HUD.instantiate()
	world.add_child(hud)
	var map := TileMapLayer.new()
	map.tile_set = TileSet.new()
	world.add_child(map)
	tm = TurnManager.new()
	map.add_child(tm)
	attacker = _spawn(true, Vector2i.ZERO)
	defender = _spawn(false, Vector2i.RIGHT)
	attacker.class_data.skills.append(FLURRY)
	tm.start_battle()

func _spawn(friendly: bool, cell: Vector2i) -> Actor:
	var actor := Actor.new()
	actor.class_data = ClassData.new()
	actor.class_data.attack_damage = 10
	actor.class_data.max_armor = 10
	actor.class_data.max_hp = 5
	actor.position = tm.tile_map.map_to_local(cell)
	actor.is_friendly = friendly
	tm.tile_map.add_child(actor)
	tm.register_actor(actor)
	return actor

func test_card_lists_active_statuses_during_playback_and_clears_on_refresh():
	var card: UnitCard = hud.target_card
	card.bind(defender.display_state)
	assert_false(card.status_label.visible)
	var event := BattleEvent.new(BattleEvent.Type.STATUS, attacker.battle_id, defender.battle_id, Vector2i.RIGHT, "Slow")
	event.statuses_after.append(preload("res://data/effects/root_status.tres").duplicate())
	event.statuses_after.append(preload("res://data/effects/slow_status.tres").duplicate())
	event.statuses_after[1].duration = 2
	await BattlePlayback.play(tm.tile_map, hud, tm._actor_lookup(), [event])
	assert_true(card.status_label.visible)
	assert_eq(card.status_label.text, "Root · 1 turn\nSlow · 2 turns")
	assert_false(hud.player_card.status_label.visible)
	defender.display_state.statuses.clear()
	hud.refresh_cards()
	assert_false(card.status_label.visible)
	assert_eq(card.status_label.text, "")

func test_corner_highlights_and_outside_clicks_stay_in_bounds():
	assert_eq(tm.battle_state.arena_bounds, Rect2i(0, 0, 8, 8))
	assert_false(tm.reachable_cells.has(Vector2i.LEFT))
	hud.skill_container.get_child(0).pressed.emit()
	assert_eq(tm.highlighted_cells.size(), 2)
	for cell in tm.highlighted_cells:
		assert_true(tm.battle_state.contains(cell))
	await tm._handle_left_click(Vector2i.UP)
	assert_eq(tm.current_actor, attacker)
	assert_eq(tm.current_phase, BattleState.Phase.ATTACK)

func test_hud_uses_detached_units_and_emits_skill_intent():
	assert_eq(hud.turn_queue_box.get_child_count(), 2)
	assert_same(hud.current_unit, attacker.display_state)
	assert_ne(hud.current_unit, tm.battle_state.units[1])
	hud.current_unit.health = 1
	hud.current_unit.cooldowns["Flurry"] = 9
	assert_eq(tm.battle_state.units[1].health, 5)
	assert_true(tm.battle_state.units[1].cooldowns.is_empty())
	hud.skill_container.get_child(1).pressed.emit()
	assert_eq(tm.selected_skill, FLURRY)
	assert_eq(tm.current_phase, BattleState.Phase.ATTACK)
	tm._cancel_current_action()
	assert_eq(hud.current_unit.health, 5)
	assert_eq(tm.current_phase, BattleState.Phase.MOVE)

func test_replaying_hit_sets_exact_values_without_resolving_damage_again():
	var simulation := tm.capture_battle_state()
	var events := BattleRules.apply(simulation, BattleAction.cast(1, FLURRY, 2))
	var actors := tm._actor_lookup()
	var hits: Array[BattleEvent] = [events[1], events[2]]
	hud.update_target_stats(defender.display_state)
	for i in 2:
		await BattlePlayback.play(tm.tile_map, hud, actors, hits)
		assert_eq(defender.current_health, 1)
		assert_eq(defender.current_armor, 0)
		assert_eq(hud.target_card.hp_label.text, "1/5")
		assert_eq(tm.battle_state.units[2].health, 5)
		assert_eq(tm.battle_state.units[2].armor, 10)
		assert_eq(tm.enemy_actors.size(), 1)

func _check_victory(animated: bool) -> void:
	tm.playback_enabled = animated
	watch_signals(tm)
	watch_signals(defender)
	var expected := tm.capture_battle_state()
	BattleRules.apply(expected, BattleAction.cast(1, FLURRY, 2))
	hud.skill_container.get_child(1).pressed.emit()
	await tm._handle_left_click(Vector2i.RIGHT)
	assert_eq(tm.battle_state.result, expected.result)
	assert_eq(tm.battle_state.result, BattleState.Result.FRIENDLY_WIN)
	assert_eq(tm.battle_state.units[2].health, 0)
	assert_eq(attacker.current_cooldowns, expected.units[1].cooldowns)
	assert_true(tm.enemy_actors.is_empty())
	assert_signal_emit_count(defender, "died", 1)
	assert_signal_emit_count(tm, "game_over", 1)
	assert_false(tm.is_processing_move)
	assert_eq(hud.turn_queue_box.get_child_count(), 0)
	assert_null(hud.current_unit)
	assert_false(hud.target_card.visible)
	assert_false(hud.player_card.visible)

func test_hover_fade_cannot_hide_a_new_attack():
	hud.update_target_stats(defender.display_state)
	hud.clear_target_stats()
	hud.present_attack(attacker.display_state, defender.display_state)
	await wait_seconds(0.2)
	assert_true(hud.target_card.visible)
	assert_eq(hud.target_card.modulate.a, 1.0)

func _taunt_player(move_range: int) -> void:
	tm.playback_enabled = false
	var taunt := preload("res://data/skills/taunt.tres")
	defender.class_data.skills.append(taunt)
	attacker.class_data.move_range = move_range
	var state := tm.battle_state
	state.units[2].cell = Vector2i(3, 0)
	state.current_unit_id = 2
	state.turn_queue.assign([1])
	await tm._submit(BattleAction.cast(2, taunt, 1))
	assert_eq(tm.current_actor, attacker)
	assert_false(tm._is_human_turn())
	tm.request_end_turn()
	assert_eq(state.units[1].taunt_source_id, 2)
	await wait_seconds(0.6)
	assert_eq(state.units[1].taunt_source_id, 0)
	assert_true(tm._is_human_turn())

func test_taunted_player_automatically_moves_and_attacks():
	await _taunt_player(2)
	assert_eq(tm.battle_state.units[1].cell, Vector2i(2, 0))
	assert_eq(defender.current_armor, 0)

func test_taunted_player_closes_distance_when_out_of_reach():
	await _taunt_player(1)
	assert_eq(tm.battle_state.units[1].cell, Vector2i.RIGHT)
	assert_eq(defender.current_armor, 10)

func test_reset_discards_in_flight_ai_plan():
	tm.playback_enabled = false
	tm.request_end_turn()
	assert_eq(tm.current_actor, defender)
	assert_not_null(tm._planner)
	tm.reset_battle()
	assert_null(tm._planner)
	tm.register_actor(attacker)
	tm.register_actor(defender)
	tm.start_battle()
	await wait_seconds(0.5)
	assert_eq(tm.current_actor, attacker)
	assert_eq(tm.battle_state.round_number, 1)
	assert_eq(attacker.current_health, 5)
	assert_eq(attacker.current_armor, 10)

func test_animated_victory_updates_roster_and_hud_once():
	await _check_victory(true)

func test_instant_victory_updates_roster_and_hud_once():
	await _check_victory(false)

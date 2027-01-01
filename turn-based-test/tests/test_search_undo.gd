extends "res://tests/battle_fixture.gd"

func test_nested_movement_and_attack_restore_reactions_and_turn_clock():
	b.cell = Vector2i(2, 0)
	b.class_data.display_name = "Scissor"
	b.class_data.trained = true
	a.cooldowns["Net"] = 2
	var status := StatusEffect.new()
	status.duration = 2
	a.statuses.append(status)
	var ai := EnemyAI.new()
	var original := ai._position_key(state)
	var rules := BattleRules.new(state)
	state.checkpoint()
	rules.simulate(BattleAction.move(1, Vector2i.RIGHT))
	var moved := ai._position_key(state)
	state.checkpoint()
	rules.simulate(BattleAction.attack(1, 2))
	assert_eq(state.current_unit_id, 2)
	assert_true(state.units[2].reaction_used)
	assert_eq(state.units[1].health, 25)
	assert_eq(state.units[1].statuses[0].duration, 1)
	assert_true(rules.events.is_empty())
	state.rollback()
	assert_eq(ai._position_key(state), moved)
	state.rollback()
	assert_eq(ai._position_key(state), original)
	assert_null(state.frame)

func test_rollback_restores_overwatch_death_and_taunt():
	b.cell = Vector2i(3, 0)
	_watch(b)
	a.health = 1
	var ally := _unit(3, true, Vector2i.DOWN)
	ally.taunt_source_id = a.id
	var ai := EnemyAI.new()
	var original := ai._position_key(state)
	state.checkpoint()
	BattleRules.new(state).simulate(BattleAction.move(1, Vector2i.RIGHT))
	assert_true(state.units[1].is_dead)
	assert_eq(state.units[3].taunt_source_id, 0)
	assert_true(state.overwatch_watchers.is_empty())
	state.rollback()
	assert_eq(ai._position_key(state), original)

func test_round_reset_and_burn_death_restore_all_units():
	var ai := EnemyAI.new()
	b.reaction_used = true
	a.health = 2
	a.statuses.append(BattleRules.new(state).marker("Burn"))
	a.statuses[0].duration = 2
	state.turn_queue.clear()
	var original := ai._position_key(state)
	state.checkpoint()
	BattleRules.new(state).simulate(BattleAction.end_turn(1))
	assert_eq(state.result, BattleState.Result.ENEMY_WIN)
	assert_false(state.units[2].reaction_used)
	state.rollback()
	assert_eq(ai._position_key(state), original)

func test_iterative_ranking_matches_fixed_depth_and_releases_cache():
	var config := AIConfig.new()
	config.search_depth = 3
	config.adaptive_search = false
	var ai := EnemyAI.new()
	ai.configure(config)
	var original := ai._position_key(state)
	var fixed := ai.plan_turn(state)
	config.adaptive_search = true
	config.time_limit_ms = 10000
	ai.configure(config)
	var iterative := ai.plan_turn(state)
	assert_eq(ai.completed_depth, 3)
	assert_gt(ai.ranking_hits, 0)
	assert_true(ai._table.is_empty())
	assert_eq(ai._position_key(state), original)
	assert_eq(ai._position_key(iterative.outcome), ai._position_key(fixed.outcome))
	assert_eq(iterative.score, fixed.score)

func test_cache_reuses_only_compatible_bounds_and_depths():
	var ai := EnemyAI.new()
	var original := ai._position_key(state)
	var bound := ai._search(state, 2, 1, -INF, -1000.0)
	assert_eq(ai._table[original].bound, EnemyAI.Bound.LOWER)
	assert_same(ai._search(state, 2, 1, -INF, -1000.0), bound)
	assert_eq(ai.cache_hits, 1)
	var exact := ai._search(state, 2, 1)
	assert_eq(ai._table[original].bound, EnemyAI.Bound.EXACT)
	assert_same(ai._search(state, 2, 1), exact)
	assert_eq(exact.score, EnemyAI.new()._search(state.clone(), 2, 1).score)
	ai._search(state, 1, 1)
	assert_eq(ai._table[original].depth, 1)
	assert_eq(ai._position_key(state), original)

func test_variable_width_schedule_and_config_snapshot():
	var config := AIConfig.new()
	var ai := EnemyAI.new()
	ai.configure(config)
	assert_eq(ai._width_at(0), 9)
	assert_eq(ai._width_at(14), 5)
	config.variable_width = true
	ai.configure(config)
	config.width_decay = 0.0
	config.minimum_width = 1
	var widths := []
	for ply in 7:
		widths.append(ai._width_at(ply))
	assert_eq(widths, [9, 5, 4, 3, 3, 2, 2])
	ai.configure(config)
	assert_eq(ai._width_at(1), 5)
	assert_eq(ai._width_at(2), 1)
	config.minimum_width = 8
	ai.configure(config)
	assert_eq(ai._width_at(14), 5)

func test_variable_width_cache_separates_distances_from_root():
	var config := AIConfig.new()
	config.variable_width = true
	var ai := EnemyAI.new()
	ai.configure(config)
	var first := ai._search(state, 1, 1)
	ai._search(state, 1, 5)
	assert_eq(ai.cache_hits, 0)
	assert_eq(ai._table.size(), 2)
	assert_same(ai._search(state, 1, 1), first)
	assert_eq(ai.cache_hits, 1)

func test_hold_can_compete_on_score_at_narrow_widths():
	a.stationary_turns = 3
	var config := AIConfig.new()
	config.hold_position_penalty = 50.0
	var ai := EnemyAI.new()
	ai.configure(config)
	var reserved := ai._rank_turns(state, 2)
	assert_eq(reserved.back().actions[0].type, BattleAction.Type.END_TURN)
	config.reserve_hold_min_width = 4
	ai.configure(config)
	for width in [2, 3]:
		var ranked := ai._rank_turns(state, width)
		assert_eq(ranked.size(), width)
		for plan in ranked:
			assert_ne(plan.actions[0].type, BattleAction.Type.END_TURN)
			assert_gt(plan.score, reserved.back().score)
	assert_eq(ai._rank_turns(state, 4).back().actions[0].type, BattleAction.Type.END_TURN)

func test_variable_width_matches_between_search_modes_and_reduces_nodes():
	var config := AIConfig.new()
	config.adaptive_search = false
	config.search_depth = 4
	config.width_decay = 0.4
	var ai := EnemyAI.new()
	ai.configure(config)
	ai.plan_turn(state)
	var full_nodes := ai.nodes
	config.variable_width = true
	ai.configure(config)
	var fixed := ai.plan_turn(state)
	assert_lt(ai.nodes, full_nodes)
	config.adaptive_search = true
	config.time_limit_ms = 10000
	ai.configure(config)
	var iterative := ai.plan_turn(state)
	assert_eq(ai.completed_depth, 4)
	assert_gt(ai.ranking_hits, 0)
	assert_eq(ai._position_key(iterative.outcome), ai._position_key(fixed.outcome))
	assert_eq(iterative.score, fixed.score)

func test_rollback_restores_skill_cooldown_and_armor_modifier():
	var skill := _skill("sica_cut")
	var buff := IroncladAdvanceEffect.StatModifier.new()
	buff.source_name = IroncladAdvanceEffect.BUFF_NAME
	buff.value = 10
	b.modifiers.append(buff)
	b.rebuild_armor()
	var ai := EnemyAI.new()
	var original := ai._position_key(state)
	var action := BattleAction.cast(1, skill, 2)
	var replay := state.clone()
	assert_false(BattleRules.apply(replay, action).is_empty())
	state.checkpoint()
	BattleRules.new(state).simulate(action)
	assert_eq(ai._position_key(state), ai._position_key(replay))
	assert_lt(state.units[2].armor, 10)
	state.rollback()
	assert_eq(ai._position_key(state), original)

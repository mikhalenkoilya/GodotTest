extends "res://tests/battle_fixture.gd"

func test_move_path_detours_around_blocked_tile():
	a.class_data.move_range = 4
	b.cell = Vector2i(1, 0)
	a.cell = Vector2i(-1, -1)
	var destination := Vector2i(1, -1)
	var path := BattleGrid.move_path(state, a, destination)
	assert_eq(path.size(), 4)
	var previous := a.cell
	for cell in path:
		assert_true(BattleGrid.open(state, cell))
		assert_eq(BattleGrid.distance(cell - previous), 1)
		previous = cell
	assert_eq(previous, destination)

func test_reach_stops_on_all_four_edges_and_respects_shifted_bounds():
	var rect := Rect2i(-3, 5, 4, 3)
	var board := BattleState.new({}, rect).clone()
	var cells := BattleGrid.reachable(board, rect.position, 10000)
	assert_eq(cells.size(), rect.get_area() - 1)
	for cell in cells:
		assert_true(rect.has_point(cell))
	for cell in [Vector2i(-4, 5), Vector2i(1, 5), Vector2i(-3, 4), Vector2i(-3, 8)]:
		assert_false(BattleGrid.open(board, cell))
		assert_eq(board.tile_cost(cell), BattleState.BLOCKED)

func test_corner_blocks_move_and_advance_without_spending_the_action():
	a.cell = state.arena_bounds.position
	var outside := a.cell + Vector2i.LEFT
	var skill := _skill("ironclad_advance")
	assert_true(BattleRules.apply(state, BattleAction.move(1, outside)).is_empty())
	assert_true(BattleRules.apply(state, BattleAction.cast(1, skill, 0, outside)).is_empty())
	assert_eq(state.current_phase, BattleState.Phase.MOVE)
	assert_true(a.cooldowns.is_empty())
	assert_eq(a.cell, state.arena_bounds.position)

func test_edge_shield_bash_deals_damage_without_pushing_or_firing_overwatch():
	b.cell = state.arena_bounds.end - Vector2i.ONE
	a.cell = b.cell + Vector2i.LEFT
	_watch(a)
	var events := BattleRules.apply(state, BattleAction.cast(1, _skill("shield_bash"), 2))
	assert_eq(events[0].animation, &"shield_bash")
	assert_eq(b.health, 22)
	assert_eq(b.cell, state.arena_bounds.end - Vector2i.ONE)
	assert_false(T.MOVEMENT_STARTED in _types(events))
	assert_eq(state.overwatch_watchers.size(), 1)

func test_corner_hook_holds_target_when_only_outside_tiles_are_free():
	a.cell = state.arena_bounds.position
	b.cell = a.cell + Vector2i.RIGHT * 2
	_unit(3, true, a.cell + Vector2i.RIGHT)
	_unit(4, true, a.cell + Vector2i.DOWN)
	BattleRules.apply(state, BattleAction.cast(1, _skill("hook"), 2))
	assert_eq(b.cell, a.cell + Vector2i.RIGHT * 2)
	assert_eq(b.health, 25)

func test_invalid_actions_are_atomic():
	for action in [BattleAction.end_turn(2), BattleAction.attack(1, 1),
			BattleAction.move(1, Vector2i.UP), BattleAction.move(1, b.cell),
			BattleAction.move(1, Vector2i.LEFT * 2), BattleAction.cast(1, _skill("net"), 2),
			BattleAction.cast(1, load("res://data/skills/flurry.tres"), 2)]:
		assert_true(BattleRules.apply(state, action).is_empty())
	assert_eq(a.cell, Vector2i.ZERO)
	assert_eq(state.current_unit_id, 1)
	assert_eq(state.round_number, 1)
	assert_eq(b.health, 30)
	assert_true(a.cooldowns.is_empty())

func test_move_then_attack_and_deterministic_initiative():
	b.cell = Vector2i.DOWN * 2
	var branch := state.clone()
	for battle in [state, branch]:
		var move := BattleAction.move(1, Vector2i.DOWN)
		assert_eq(_types(BattleRules.apply(battle, move)), [T.MOVEMENT_STARTED, T.MOVED])
		assert_true(BattleRules.apply(battle, BattleAction.move(1, Vector2i.ZERO)).is_empty())
		assert_eq(_types(BattleRules.apply(battle, BattleAction.attack(1, 2))), [T.ATTACK, T.DAMAGE, T.TURN_ENDED, T.TURN_STARTED])
		assert_eq(battle.units[2].health, 20)
		assert_eq(battle.current_unit_id, 2)
		BattleRules.apply(battle, BattleAction.end_turn(2))
		assert_eq(battle.round_number, 2)
		assert_eq(battle.current_unit_id, 1)

func test_flurry_strips_armor_hit_by_hit_and_stops_on_death():
	b.armor = 8
	b.armor_base = 8
	b.health = 5
	var events := BattleRules.apply(state, BattleAction.cast(1, _skill("flurry"), 2))
	assert_eq(_types(events), [T.SKILL, T.DAMAGE, T.DAMAGE, T.DEATH, T.TURN_ENDED, T.GAME_OVER])
	assert_eq(events[1].absorbed, 7)
	assert_eq(events[2].absorbed, 1)
	assert_eq(state.result, BattleState.Result.FRIENDLY_WIN)
	assert_eq(state.current_unit_id, 0)
	assert_true(BattleRules.apply(state, BattleAction.end_turn(1)).is_empty())

func test_bypass_and_cooldown_timing():
	a.class_data.attack_damage = 16
	b.armor = 20
	b.armor_base = 20
	var cast := BattleAction.cast(1, _skill("sica_cut"), 2)
	BattleRules.apply(state, cast)
	assert_eq(b.health, 16)
	assert_eq(b.armor, 15)
	assert_eq(a.cooldowns["Sica Cut"], 2)
	BattleRules.apply(state, BattleAction.end_turn(2))
	assert_true(BattleRules.apply(state, cast).is_empty())
	BattleRules.apply(state, BattleAction.end_turn(1))
	assert_eq(a.cooldowns["Sica Cut"], 1)

func test_overwatch_kill_cancels_movement_and_stops_remaining_shots():
	b.cell = Vector2i.DOWN * 3
	_watch(b)
	_watch(_unit(3, false, Vector2i.DOWN * 4))
	a.health = 1
	var events := BattleRules.apply(state, BattleAction.move(1, Vector2i.DOWN))
	assert_eq(_types(events), [T.MOVEMENT_STARTED, T.OVERWATCH, T.DAMAGE, T.DEATH, T.MOVEMENT_CANCELLED, T.TURN_ENDED, T.GAME_OVER])
	assert_eq(state.overwatch_watchers.size(), 1)
	assert_eq(state.overwatch_watchers[0].unit_id, 3)
	assert_eq(a.cell, Vector2i.ZERO)
	assert_eq(state.result, BattleState.Result.ENEMY_WIN)

func test_unused_overwatch_expires_at_next_turn():
	BattleRules.apply(state, BattleAction.cast(1, _skill("overwatch")))
	assert_eq(state.overwatch_watchers.size(), 1)
	assert_eq(a.cooldowns["Overwatch"], 2)
	BattleRules.apply(state, BattleAction.end_turn(2))
	assert_true(state.overwatch_watchers.is_empty())
	assert_eq(a.cooldowns["Overwatch"], 1)

func test_hook_pulls_rooted_unit_and_triggers_overwatch():
	b.cell = Vector2i(2, 0)
	_watch(_unit(3, true, Vector2i(1, 2)))
	var events := BattleRules.apply(state, BattleAction.cast(1, _skill("hook"), 2))
	assert_true(T.OVERWATCH in _types(events))
	assert_eq(b.cell, Vector2i.RIGHT)
	assert_eq(b.health, 15)
	assert_true(b.is_rooted)
	assert_true(BattleRules.apply(state, BattleAction.move(2, Vector2i(2, 0))).is_empty())
	BattleRules.apply(state, BattleAction.end_turn(2))
	assert_false(b.is_rooted)

func test_ironclad_blocking_and_armor_expiry():
	var skill := _skill("ironclad_advance")
	for dest in [Vector2i.ZERO, Vector2i.UP * 2, Vector2i.RIGHT * 2]:
		assert_true(BattleRules.apply(state, BattleAction.cast(1, skill, 0, dest)).is_empty())
	BattleRules.apply(state, BattleAction.cast(1, skill, 0, Vector2i.DOWN * 2))
	assert_eq(a.cell, Vector2i.DOWN * 2)
	assert_eq(a.armor, 15)
	BattleRules.apply(state, BattleAction.end_turn(2))
	assert_eq(a.armor, 0)
	assert_true(a.modifiers.is_empty())

func test_phalanx_pierces_and_grants_stance():
	var second := _unit(3, false, Vector2i.RIGHT * 2)
	BattleRules.apply(state, BattleAction.cast(1, _skill("phalanx_thrust"), 2))
	assert_eq(b.health, 18)
	assert_eq(second.health, 18)
	assert_eq(a.attack_damage(), 12)
	assert_true(BattleGrid.covers(a, Vector2i.ONE))

func test_hoplomachus_switches_before_reactions_and_defers_cooldown():
	a.class_data = load("res://data/classes/Hoplomachus.tres").with_training()
	b.class_data.initiative = 1
	b.armor = 25
	b.cell = Vector2i.RIGHT * 2
	var thrust := a.class_data.skills[0]
	assert_true(BattleGrid.covers(a, b.cell))
	assert_false(BattleGrid.covers(a, Vector2i.ONE))
	var events := BattleRules.apply(state, BattleAction.cast(1, thrust, 2))
	assert_eq(b.armor, 9)
	assert_true(_types(events).find(T.STANCE) > _types(events).find(T.DAMAGE))
	assert_eq(a.attack_damage(), 15)
	assert_false(BattleGrid.covers(a, b.cell))
	assert_true(BattleGrid.covers(a, Vector2i.ONE))
	assert_false(a.clone().can_use_skill(thrust))
	assert_true(a.cooldowns.is_empty())
	BattleRules.apply(state, BattleAction.move(2, Vector2i.ONE))
	assert_true(a.reaction_used)
	assert_eq(b.armor, 2)
	BattleRules.apply(state, BattleAction.end_turn(2))
	assert_false(a.reaction_used)
	assert_false(a.can_use_skill(thrust))
	assert_true(a.cooldowns.is_empty())
	BattleRules.apply(state, BattleAction.attack(1, 2))
	assert_eq(b.health, 17)
	BattleRules.apply(state, BattleAction.move(2, Vector2i.DOWN))
	assert_eq(b.health, 10)
	assert_true(a.cooldowns.is_empty())
	events = BattleRules.apply(state, BattleAction.end_turn(2))
	assert_eq(events[-2].type, T.STANCE)
	assert_false(events[-2].sword_drawn)
	assert_eq(a.attack_damage(), 13)
	assert_true(BattleGrid.covers(a, Vector2i.RIGHT * 2))
	assert_false(BattleGrid.covers(a, Vector2i.ONE))
	for remaining in [2, 1]:
		assert_eq(a.cooldowns.get(thrust.display_name), remaining)
		assert_false(a.can_use_skill(thrust))
		BattleRules.apply(state, BattleAction.end_turn(1))
		BattleRules.apply(state, BattleAction.end_turn(2))
	assert_true(a.can_use_skill(thrust))

func test_taunt_disallows_other_targets_and_expires():
	var ally := _unit(3, true, Vector2i.ONE)
	BattleRules.apply(state, BattleAction.cast(1, _skill("taunt"), 2))
	assert_eq(b.taunt_source_id, 1)
	assert_true(BattleRules.apply(state, BattleAction.attack(2, ally.id)).is_empty())
	BattleRules.apply(state, BattleAction.attack(2, 1))
	assert_eq(a.health, 20)
	assert_eq(b.taunt_source_id, 0)

func test_disarm_allows_movement_and_blocks_attacks():
	BattleRules.apply(state, BattleAction.cast(1, _skill("disarm"), 2))
	assert_true(b.is_disarmed)
	assert_true(BattleRules.apply(state, BattleAction.attack(2, 1)).is_empty())
	assert_false(BattleRules.apply(state, BattleAction.move(2, Vector2i.ONE)).is_empty())

func test_diagonal_hamstring_slows_for_two_turns():
	b.cell = Vector2i.ONE
	BattleRules.apply(state, BattleAction.cast(1, _skill("hamstring"), 2))
	assert_eq(b.health, 18)
	assert_eq(b.move_range(), 2)
	assert_eq(b.statuses[0].duration, 2)

func test_shield_bash_respects_immunity():
	var cast := BattleAction.cast(1, _skill("shield_bash"), 2)
	var branch := state.clone()
	BattleRules.apply(branch, cast)
	assert_eq(branch.units[2].cell, Vector2i.RIGHT * 2)
	b.class_data.immune_to_forced_movement = true
	BattleRules.apply(state, cast)
	assert_eq(b.health, 22)
	assert_eq(b.cell, Vector2i.RIGHT)

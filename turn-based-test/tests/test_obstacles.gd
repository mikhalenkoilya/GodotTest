extends "res://tests/battle_fixture.gd"

const Obstacles = preload("res://Scripts/arena_obstacles.gd")
const Maps = preload("res://tests/training_maps.gd")
const Encoder = preload("res://Scripts/battle_encoder.gd")
const WALL := Vector2i(2, 1)
const SOLID := Vector2i(1, 2)

func before_each():
	state = BattleState.new({WALL: BattleState.BLOCKED, SOLID: BattleState.BLOCKED},
		BattleState.DEFAULT_ARENA, [WALL])
	a = _unit(1, true, Vector2i(1, 1))
	b = _unit(2, false, Vector2i(3, 1))
	a.class_data.display_name = "Crupellarius"
	b.class_data.display_name = "Scissor"
	BattleRules.start(state)

func test_random_subset_is_stable_mixed_and_mirrored():
	for layout in Maps.Arena.LAYOUTS.keys() + Maps.Arena.LARGE.keys():
		var cells := Maps.Arena.obstacle_cells(layout)
		var last := Vector2i(9, 9) if layout in Maps.Arena.LARGE else Vector2i(7, 7)
		var variants := {}
		for i in 12:
			var rolled := Obstacles.roll(layout, i)
			assert_eq(rolled, Obstacles.roll(layout, i))
			if cells.is_empty():
				assert_true(rolled.is_empty())
				continue
			assert_between(rolled.size(), 1, cells.size() - 1)
			for cell in rolled:
				assert_has(cells, cell)
				if cells.size() > 2:
					assert_has(rolled, last - cell)
			rolled.sort()
			variants[rolled] = true
		if not cells.is_empty():
			assert_gt(variants.size(), 1, layout)
	assert_true(Maps.create("Spine", state.arena_bounds).breakable_cells.is_empty())
	assert_false(Maps.create("Spine", state.arena_bounds, 22).breakable_cells.is_empty())

func test_adjacent_basic_attack_spends_turn_without_fighter_damage():
	var action := BattleAction.break_obstacle(a.id, WALL)
	assert_eq(action.target_type, BattleAction.TargetType.OBSTACLE)
	assert_eq(BattleAction.attack(a.id, b.id).target_type, BattleAction.TargetType.UNIT)
	assert_eq(BattleAction.end_turn(a.id).target_type, BattleAction.TargetType.NONE)
	assert_eq(BattleAction.move(a.id, Vector2i.ZERO).target_type, BattleAction.TargetType.CELL)
	a.stationary_turns = 2
	var events := BattleRules.apply(state, action)
	assert_eq(_types(events), [T.OBSTACLE_BROKEN, T.TURN_ENDED, T.TURN_STARTED])
	assert_eq(events[0].cell, WALL)
	assert_eq(a.stationary_turns, 0)
	assert_eq(a.damage_streak, 0)
	assert_eq(b.health, 30)
	assert_eq(state.current_unit_id, b.id)
	assert_true(BattleGrid.open(state, WALL))
	assert_false(BattleGrid.open(state, SOLID))
	assert_false(BattleRules.new(state).is_legal(BattleAction.break_obstacle(b.id, WALL)))
	assert_true(BattleRules.new(state).is_legal(BattleAction.move(b.id, WALL)))

func test_only_orthogonal_breakables_are_legal_even_for_ranged_classes():
	var rules := BattleRules.new(state)
	var action := BattleAction.break_obstacle(a.id, WALL)
	a.class_data = load("res://data/classes/Sagittarius.tres")
	assert_true(rules.is_legal(action))
	assert_false(rules.is_legal(BattleAction.break_obstacle(a.id, SOLID)))
	assert_false(rules.is_legal(BattleAction.break_obstacle(a.id, Vector2i(1, 0))))
	a.cell = Vector2i(0, 1)
	assert_false(rules.is_legal(action))
	a.cell = Vector2i(1, 0)
	assert_false(rules.is_legal(action))
	BattleRules.apply(state, BattleAction.move(a.id, Vector2i(1, 1)))
	assert_eq(state.current_phase, BattleState.Phase.ATTACK)
	assert_true(rules.is_legal(action))
	for prop in ["is_disarmed", "is_stunned", "taunt_source_id"]:
		a.set(prop, 2 if prop == "taunt_source_id" else true)
		assert_false(rules.is_legal(action))
		a.set(prop, 0 if prop == "taunt_source_id" else false)
	state.current_phase = BattleState.Phase.RETREAT
	assert_false(rules.is_legal(action))

func test_simulation_undo_and_neural_inputs_follow_geometry():
	var before := Encoder.encode(state)
	var paths := state.walking_paths()
	assert_eq(paths.distance(1, 2), 4)
	var copy := state.clone()
	var ai := EnemyAI.new()
	var key := ai._position_key(state)
	state.checkpoint()
	state.break_obstacle(WALL)
	assert_true(ai._position_key(state) != key)
	assert_eq(state.walking_distance(1, 2), 2)
	state.rollback()
	assert_same(state.walking_paths(), paths)
	state.checkpoint()
	var rules := BattleRules.new(state)
	rules.simulate(BattleAction.break_obstacle(a.id, WALL))
	assert_true(rules.events.is_empty())
	var after := Encoder.encode(state)
	assert_almost_eq(after[Encoder.DISTANCES + 19], 0.1, 0.00001)
	assert_eq(Encoder.encode(copy), before)
	state.rollback()
	assert_eq(Encoder.encode(state), before)
	assert_eq(ai._position_key(state), key)

func test_traditional_and_neural_search_can_choose_the_shortcut():
	a.class_data.move_range = 0
	var model := NeuralEvaluator.new()
	model.version = 1
	model.w1.resize(Encoder.SIZE)
	model.w1[Encoder.DISTANCES + 19] = -1
	model.w2 = PackedFloat32Array([1])
	model.w3 = PackedFloat32Array([1])
	model.b1 = PackedFloat32Array([1])
	model.b2 = PackedFloat32Array([0])
	model.b3 = PackedFloat32Array([0])
	assert_true(model.supports(state))
	for mode in [AIConfig.EvaluationMode.TRADITIONAL, AIConfig.EvaluationMode.NEURAL]:
		var config := AIConfig.new()
		config.neural_model = model
		config.evaluation_mode = mode
		config.adaptive_search = false
		config.search_depth = 1
		var ai := EnemyAI.new()
		ai.configure(config)
		var plan := ai.plan_turn(state)
		assert_eq(plan.actions.back().target_type, BattleAction.TargetType.OBSTACLE)
		assert_true(BattleGrid.open(plan.outcome, WALL))
		assert_true(state.is_breakable(WALL))

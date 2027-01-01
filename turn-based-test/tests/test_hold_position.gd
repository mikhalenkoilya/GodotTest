extends "res://tests/battle_fixture.gd"

func _corridor():
	state.arena_bounds = Rect2i(0, 0, 4, 1)
	b.cell = Vector2i(3, 0)
	a.class_data.move_range = 1
	b.class_data.move_range = 1

func test_second_wait_breaks_corridor_deadlock():
	_corridor()
	var ai := EnemyAI.new(1)
	var first := ai.plan_turn(state)
	# Advancing one tile enters the other fighter's threat range.
	assert_eq(first.actions[0].type, BattleAction.Type.END_TURN)
	assert_eq(first.outcome.units[1].stationary_turns, 1)
	BattleRules.apply(state, first.actions[0])
	BattleRules.apply(state, BattleAction.end_turn(2))
	var second := ai.plan_turn(state)
	assert_eq(second.actions[0].type, BattleAction.Type.MOVE)
	assert_eq(second.outcome.units[1].cell, Vector2i.RIGHT)
	assert_eq(second.outcome.units[1].stationary_turns, 0)
	assert_eq(second.outcome.units[2].stationary_turns, 1)
	assert_eq(state.units[1].stationary_turns, 1)
	var config := AIConfig.new()
	config.hold_position_penalty = 0.0
	config.search_depth = 1
	config.adaptive_search = false
	ai.configure(config)
	assert_eq(ai.plan_turn(state).actions[0].type, BattleAction.Type.END_TURN)

func test_stationary_cost_caps_and_undo_restores_history():
	_corridor()
	var ai := EnemyAI.new(1)
	for expected in [0.0, 2.0, 4.0, 6.0, 6.0]:
		var before := ai._position_key(state)
		state.checkpoint()
		BattleRules.new(state).simulate(BattleAction.end_turn(1))
		assert_eq(ai._hold_cost(state.units[1]), expected)
		state.rollback()
		assert_eq(ai._position_key(state), before)
		BattleRules.apply(state, BattleAction.end_turn(1))
		BattleRules.apply(state, BattleAction.end_turn(2))

func test_stationary_attack_resets_streak_and_next_pass_is_free():
	a.stationary_turns = 3
	var plan := EnemyAI.new(1).plan_turn(state)
	assert_eq(plan.actions[0].type, BattleAction.Type.ATTACK)
	assert_eq(plan.outcome.units[1].stationary_turns, 0)
	BattleRules.apply(state, BattleAction.attack(1, 2))
	assert_eq(a.stationary_turns, 0)
	BattleRules.apply(state, BattleAction.end_turn(2))
	BattleRules.apply(state, BattleAction.end_turn(1))
	assert_eq(a.stationary_turns, 1)
	assert_eq(EnemyAI.new()._hold_cost(a), 0.0)

func test_stationary_skill_and_declined_retreat_reset_streak():
	a.stationary_turns = 3
	var skill := _skill("sica_cut")
	var branch := state.clone()
	BattleRules.apply(branch, BattleAction.cast(1, skill, 2))
	assert_eq(branch.units[1].stationary_turns, 0)
	a.class_data.trained = true
	a.class_data.display_name = "Velites"
	BattleRules.apply(state, BattleAction.cast(1, skill, 2))
	assert_eq(state.current_phase, BattleState.Phase.RETREAT)
	BattleRules.apply(state, BattleAction.end_turn(1))
	assert_eq(a.stationary_turns, 0)

func test_forced_displacement_resets_streak():
	b.stationary_turns = 3
	var skill := _skill("shield_bash")
	BattleRules.apply(state, BattleAction.cast(1, skill, 2))
	assert_ne(b.cell, Vector2i.RIGHT)
	assert_eq(b.stationary_turns, 0)

class FlatModel extends NeuralEvaluator:
	func supports(_board: BattleState) -> bool:
		return true

	func evaluate(_board: BattleState) -> float:
		return 0.25

class NeuralOnlyAI extends EnemyAI:
	var heuristic_calls := 0

	func _evaluate(_after: BattleState, _action: BattleAction, _moved: BattleState.UndoFrame = null) -> float:
		heuristic_calls += 1
		return 0.0

func _neural_planner(model: NeuralEvaluator, depth: int) -> NeuralOnlyAI:
	var config := AIConfig.new()
	config.evaluation_mode = AIConfig.EvaluationMode.NEURAL
	config.neural_model = model
	config.adaptive_search = false
	config.search_depth = depth
	config.root_candidates = 3
	config.movement_penalty = 1000
	config.hold_position_penalty = 10
	config.future_discount = 0
	var ai := NeuralOnlyAI.new()
	ai.configure(config)
	return ai

func test_neural_search_preserves_repeat_hold_value():
	_corridor()
	a.stationary_turns = 1
	var ai := _neural_planner(FlatModel.new(), 2)
	var plan := ai.plan_turn(state)
	assert_eq(plan.actions[0].type, BattleAction.Type.END_TURN)
	assert_eq(plan.score, 0.25)
	assert_eq(ai.completed_depth, 2)
	assert_eq(ai.heuristic_calls, 0)

func test_switch_evaluator_without_changing_model():
	_corridor()
	a.stationary_turns = 1
	var model := FlatModel.new()
	var ai := _neural_planner(model, 2)
	var config := ai._weights.duplicate() as AIConfig
	config.evaluation_mode = AIConfig.EvaluationMode.TRADITIONAL
	ai.configure(config)
	config.evaluation_mode = AIConfig.EvaluationMode.NEURAL
	ai.plan_turn(state)
	assert_gt(ai.heuristic_calls, 0)
	ai.configure(config)
	ai.heuristic_calls = 0
	assert_eq(ai.plan_turn(state).actions[0].type, BattleAction.Type.END_TURN)
	assert_eq(ai.heuristic_calls, 0)
	assert_same(ai._weights.neural_model, model)

func test_neural_leaf_ignores_traditional_hold_penalty():
	_corridor()
	a.stationary_turns = 1
	a.class_data.move_range = 0
	var ai := _neural_planner(FlatModel.new(), 1)
	var plan := ai.plan_turn(state)
	assert_eq(plan.actions[0].type, BattleAction.Type.END_TURN)
	assert_eq(plan.score, 0.25)
	assert_eq(ai.heuristic_calls, 0)

class PositionModel extends FlatModel:
	var calls := 0

	func evaluate(board: BattleState) -> float:
		calls += 1
		var cell := board.units[1].cell
		return cell.y * 0.1 - absi(cell.x) * 0.01

func test_neural_ranking_scores_before_trimming_without_reserving_pass():
	var model := PositionModel.new()
	var ai := _neural_planner(model, 1)
	var plan := ai.plan_turn(state)
	assert_eq(plan.outcome.units[1].cell, Vector2i(0, 3))
	assert_gt(model.calls, 3)
	var calls := model.calls
	var choices := ai._rank_turns(state, 3)
	assert_eq(model.calls, calls * 2, "Depth one should use the ranking scores directly")
	for choice in choices:
		assert_gt(choice.score, 0.0)
	assert_eq(ai.heuristic_calls, 0)

func test_neural_ranking_considers_each_retreat_and_declining():
	a.class_data.trained = true
	a.class_data.display_name = "Velites"
	_skill("sica_cut")
	BattleRules.begin_attack(state)
	var ai := _neural_planner(PositionModel.new(), 1)
	var plan := ai.plan_turn(state)
	assert_eq(plan.outcome.units[1].cell, Vector2i.DOWN)
	var retreats := []
	for choice in ai._rank_turns(state, 32):
		if choice.actions[0].type == BattleAction.Type.USE_SKILL:
			retreats.append(choice.outcome.units[1].cell)
	assert_has(retreats, Vector2i.ZERO)
	for cell in BattleGrid.steps(state, a):
		assert_has(retreats, cell)
	assert_eq(ai.heuristic_calls, 0)

func test_neural_iterative_ranking_matches_fixed_depth():
	var ai := _neural_planner(PositionModel.new(), 2)
	var fixed := ai.plan_turn(state)
	var config := ai._weights.duplicate() as AIConfig
	config.adaptive_search = true
	config.time_limit_ms = 5000
	ai.configure(config)
	var adaptive := ai.plan_turn(state)
	assert_eq(ai.completed_depth, 2)
	assert_gt(ai.ranking_hits, 0)
	assert_eq(adaptive.score, fixed.score)
	assert_eq(ai._position_key(adaptive.outcome), ai._position_key(fixed.outcome))
	assert_eq(ai.heuristic_calls, 0)

func test_neural_taunt_forces_attack_without_combat_scoring():
	a.taunt_source_id = b.id
	var ai := _neural_planner(PositionModel.new(), 2)
	var plan := ai.plan_turn(state)
	assert_eq(plan.actions.back().type, BattleAction.Type.ATTACK)
	assert_eq(plan.actions.back().target_id, b.id)
	assert_eq(ai.completed_depth, 0)
	assert_eq(ai.heuristic_calls, 0)

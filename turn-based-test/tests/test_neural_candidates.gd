extends "res://tests/battle_fixture.gd"

const Kind = BattleAction.Type

# Intentionally overrate Taunt and undervalue kills to expose early pruning.
class BiasedModel extends NeuralEvaluator:
	func supports(_board: BattleState) -> bool:
		return true

	func evaluate(board: BattleState) -> float:
		var target := board.units[2]
		for unit: UnitState in board.units.values():
			if unit.is_dead:
				return -0.5
		if target.taunt_source_id:
			return 0.90
		if target.focus_streak > 0:
			return 0.84
		return 0.25

func _config() -> AIConfig:
	var config := AIConfig.new()
	config.neural_model = BiasedModel.new()
	config.evaluation_mode = AIConfig.EvaluationMode.NEURAL
	config.adaptive_search = false
	config.search_depth = 1
	config.diversify_candidates = true
	return config

func _planner(config: AIConfig) -> EnemyAI:
	var ai := EnemyAI.new()
	ai.configure(config)
	ai.plan_turn(state)
	assert_true(ai._neural)
	return ai

func _no_quotas(config: AIConfig):
	config.attack_quota = 0
	config.skill_quota = 0
	config.move_quota = 0
	config.hold_quota = 0

func _last_types(plans: Array[EnemyAI.Plan]) -> Array:
	return plans.map(func(p): return p.actions.back().type)

func test_five_taunts_cannot_exclude_basic_attack_move_and_hold():
	_skill("taunt")
	var config := _config()
	config.diversify_candidates = false
	var ai := _planner(config)
	var taunts := ai._rank_turns(state, 5, false)
	for plan in taunts:
		assert_eq(plan.actions.back().type, Kind.USE_SKILL)
	config.diversify_candidates = true
	ai.configure(config)
	config.diversify_candidates = false # The worker has a snapshot.
	var before := ai._position_key(state)
	var choices := ai._rank_turns(state, 5, false)
	assert_eq(choices.size(), 5)
	assert_eq(choices[0].score, taunts[0].score)
	assert_eq(choices[0].outcome.units[1].cell, taunts[0].outcome.units[1].cell)
	assert_has(_last_types(choices), Kind.ATTACK)
	assert_true(choices.any(func(p): return p.actions.size() == 1 and p.actions[0].type == Kind.END_TURN))
	assert_true(choices.any(func(p): return p.actions.size() == 2 and p.actions[1].type == Kind.END_TURN))
	assert_eq(before, ai._position_key(state))

func test_duplicate_penalty_can_differ_between_root_and_replies():
	_skill("taunt")
	var config := _config()
	_no_quotas(config)
	config.root_duplicate_penalty = 0.05
	config.branch_duplicate_penalty = 0.10
	var ai := _planner(config)
	var root := ai._rank_turns(state, 2)
	var replies := ai._rank_turns(state, 2, false)
	assert_eq(_last_types(root), [Kind.USE_SKILL, Kind.USE_SKILL])
	assert_eq(_last_types(replies), [Kind.USE_SKILL, Kind.ATTACK])
	assert_eq(replies[1].score, 0.84)
	assert_eq(ai._rank_turns(state, 1, false)[0].score, 0.90)

func test_target_coverage_and_soft_target_penalty_are_independent():
	_skill("taunt")
	_unit(3, false, Vector2i.DOWN)
	var config := _config()
	_no_quotas(config)
	config.root_duplicate_penalty = 0.0
	config.root_target_penalty = 0.0
	var ai := _planner(config)
	assert_eq(ai._rank_turns(state, 2)[1].actions.back().target_id, 3)
	config.diversify_targets = false
	ai.configure(config)
	assert_eq(ai._rank_turns(state, 2)[1].actions.back().target_id, 2)
	config.root_target_penalty = 0.8
	ai.configure(config)
	# The other target and passing tie. Action generation puts the attack first.
	assert_eq(ai._rank_turns(state, 2)[1].actions.back().target_id, 3)

func test_lethal_reservations_survive_low_scores_and_narrow_width():
	b.health = 1
	_unit(81, false, Vector2i(0, 3)).health = 1
	var config := _config()
	config.diversify_targets = false
	_no_quotas(config)
	var ai := _planner(config)
	var choices := ai._rank_turns(state, 2)
	assert_eq(choices.size(), 2)
	assert_true(choices.any(func(p): return p.outcome.units[2].is_dead))
	assert_true(choices.any(func(p): return p.outcome.units[81].is_dead))
	assert_eq(choices[0].score, -0.5)
	assert_eq(ai._rank_turns(state, 1)[0].score, 0.25)
	config.reserve_lethal = false
	ai.configure(config)
	assert_eq(ai._rank_turns(state, 2)[1].score, 0.25)

func test_lethal_coverage_uses_actual_victims_of_piercing_skill():
	b.health = 1
	_unit(3, false, Vector2i(2, 0)).health = 1
	_skill("phalanx_thrust")
	var config := _config()
	var ai := _planner(config)
	var choices := ai._rank_turns(state, 3)
	assert_true(choices.any(func(p): return p.outcome.units[2].is_dead and p.outcome.units[3].is_dead))

func test_skill_quota_counts_a_retreat_as_part_of_the_skill():
	a.class_data.trained = true
	a.class_data.display_name = "Velites"
	_skill("sica_cut")
	BattleRules.begin_attack(state)
	var config := _config()
	var ai := _planner(config)
	var choices := ai._rank_turns(state, 3)
	assert_eq(choices.size(), 3)
	assert_has(_last_types(choices), Kind.ATTACK)
	assert_true(choices.any(func(p): return p.actions[0].type == Kind.USE_SKILL))
	assert_true(choices.any(func(p): return p.actions[0].type == Kind.END_TURN))

func test_adaptive_leaf_keeps_raw_value_when_every_slot_is_a_finish():
	b.health = 1
	_unit(3, false, Vector2i(0, 2)).health = 1
	_unit(4, false, Vector2i(2, 1)).health = 1
	var config := _config()
	config.root_candidates = 3
	var ai := _planner(config)
	assert_eq(ai._rank_turns(state, 3)[0].score, -0.5)
	var fixed := ai.plan_turn(state)
	config.adaptive_search = true
	config.time_limit_ms = 5000
	ai.configure(config)
	var adaptive := ai.plan_turn(state)
	assert_eq(adaptive.score, fixed.score)
	assert_eq(adaptive.score, 0.25)
	config.search_depth = 2
	ai.configure(config)
	adaptive = ai.plan_turn(state)
	assert_eq(ai.completed_depth, 2)
	assert_gt(ai.ranking_hits, 0)
	config.adaptive_search = false
	ai.configure(config)
	fixed = ai.plan_turn(state)
	assert_eq(adaptive.score, fixed.score)
	assert_eq(ai._position_key(adaptive.outcome), ai._position_key(fixed.outcome))

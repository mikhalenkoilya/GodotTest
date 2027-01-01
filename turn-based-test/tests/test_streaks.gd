extends "res://tests/battle_fixture.gd"

func _planner(enabled: bool) -> EnemyAI:
	var ai := EnemyAI.new()
	var config := AIConfig.new()
	config.use_streaks = enabled
	config.adaptive_search = false
	config.search_depth = 1
	ai.configure(config)
	return ai

func test_focus_decays_only_on_opposing_turns_and_damage_requires_own_turn():
	b.armor = 50
	b.armor_base = 50
	for i in 5:
		BattleRules.apply(state, BattleAction.attack(1, 2))
		assert_eq(b.focus_streak, mini(i + 1, 4))
		assert_eq(a.damage_streak, mini(i + 1, 4))
		BattleRules.apply(state, BattleAction.end_turn(2))
		assert_eq(b.focus_streak, mini(i + 1, 4))
		assert_eq(a.unpunished_streak, i + 1)
	assert_eq(b.health, 30)
	BattleRules.apply(state, BattleAction.end_turn(1))
	assert_eq(b.focus_streak, 3)
	assert_eq(a.damage_streak, 0)
	assert_eq(a.unpunished_streak, 0)
	BattleRules.apply(state, BattleAction.end_turn(2))
	assert_eq(a.unpunished_streak, 0)

func test_counterattack_punishes_immediately_without_building_own_damage():
	b.class_data.display_name = "Scissor"
	b.class_data.trained = true
	BattleRules.apply(state, BattleAction.attack(1, 2))
	assert_eq(a.damage_streak, 1)
	assert_eq(b.damage_streak, 0)
	assert_eq(a.focus_streak, 0)
	assert_false(a.safe_attack)
	BattleRules.apply(state, BattleAction.end_turn(2))
	assert_eq(a.unpunished_streak, 0)

func test_skill_chain_counts_zero_cooldown_cast_once_even_with_followup():
	var skill := _skill("sica_cut").duplicate() as SkillData
	skill.cooldown = 0
	skill.ends_attack_phase = false
	a.class_data.skills.assign([skill])
	state.skill_streaks = Vector2i(1, 2)
	BattleRules.apply(state, BattleAction.cast(1, skill, 2))
	assert_true(a.skill_this_turn)
	assert_eq(state.skill_streaks, Vector2i(1, 2))
	var branch := state.clone()
	BattleRules.apply(branch, BattleAction.attack(1, 2))
	assert_eq(branch.units[2].focus_streak, 1)
	assert_eq(branch.units[1].damage_streak, 1)
	assert_eq(branch.skill_streaks, Vector2i(2, 2))
	BattleRules.apply(branch, BattleAction.end_turn(2))
	assert_eq(branch.skill_streaks, Vector2i(2, 0))
	assert_eq(state.skill_streaks, Vector2i(1, 2))

func test_opponent_hit_resets_safety_and_never_credits_a_miss():
	BattleRules.apply(state, BattleAction.attack(1, 2))
	BattleRules.apply(state, BattleAction.attack(2, 1))
	assert_false(a.safe_attack)
	assert_eq(a.unpunished_streak, 0)
	b.class_data.display_name = "Retiarius"
	b.class_data.trained = true
	BattleRules.apply(state, BattleAction.attack(1, 2))
	assert_eq(a.damage_streak, 0)
	assert_eq(b.focus_streak, 0)
	assert_eq(b.unpunished_streak, 1)

func test_history_in_key_and_rollback():
	var ai := _planner(true)
	var before := ai._position_key(state)
	var skill := _skill("sica_cut")
	state.checkpoint()
	BattleRules.new(state).simulate(BattleAction.cast(1, skill, 2))
	assert_eq(state.skill_streaks.x, 1)
	assert_eq(b.focus_streak, 1)
	state.rollback()
	assert_eq(ai._position_key(state), before)
	state.units[2].focus_streak = 1
	assert_ne(ai._position_key(state), before)

func test_opt_in_and_role_scaling_use_only_change_in_value():
	a.damage_streak = 1
	b.focus_streak = 1
	var ai := _planner(true)
	var base := _planner(false).plan_turn(state).score
	assert_almost_eq(ai.plan_turn(state).score - base, 3.0, 0.0001)
	b.class_data.tactical_role = ClassData.TacticalRole.BACKLINE
	assert_almost_eq(ai.plan_turn(state).score - base, 5.0, 0.0001)
	ai._weights.focus_backline = Vector4(2, 9, 10, 11)
	assert_almost_eq(ai.plan_turn(state).score - base, 8.0, 0.0001)
	assert_almost_eq(_planner(false).plan_turn(state).score, base, 0.0001)

func test_consecutive_allies_build_focus_and_skill_on_the_same_team():
	var ally := _unit(3, true, Vector2i(1, 1))
	state.turn_queue.assign([3, 2])
	var skill := _skill("sica_cut")
	ally.class_data.skills.append(skill)
	BattleRules.apply(state, BattleAction.cast(1, skill, 2))
	BattleRules.apply(state, BattleAction.cast(3, skill, 2))
	assert_eq(b.focus_streak, 2)
	assert_eq(state.skill_streaks, Vector2i(2, 0))
	assert_eq(a.damage_streak, 1)
	assert_eq(ally.damage_streak, 1)
	assert_eq(a.unpunished_streak, 0)
	BattleRules.apply(state, BattleAction.end_turn(2))
	assert_eq(ally.unpunished_streak, 1)
	assert_eq(a.unpunished_streak, 1)

func test_profile_and_streak_saturation():
	var config := load("res://data/ai/streaks.tres") as AIConfig
	assert_true(config.use_streaks)
	assert_eq(config.evaluation_mode, AIConfig.EvaluationMode.TRADITIONAL)
	a.safe_attack = true
	a.unpunished_streak = 6
	b.health = 100
	state.skill_streaks.x = 4
	BattleRules.apply(state, BattleAction.cast(1, _skill("sica_cut"), 2))
	BattleRules.apply(state, BattleAction.end_turn(2))
	assert_eq(state.skill_streaks.x, 4)
	assert_eq(a.unpunished_streak, 6)

func test_kill_does_not_reverse_focus_reward():
	b.health = 1
	b.focus_streak = 4
	assert_eq(_planner(true).plan_turn(state).score, _planner(false).plan_turn(state).score)

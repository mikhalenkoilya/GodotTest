extends "res://tests/battle_fixture.gd"

func train(unit: UnitState, role: String) -> void:
	unit.class_data.display_name = role
	unit.class_data.trained = true

func cast(skill: String) -> Array:
	var events := BattleRules.apply(state, BattleAction.cast(1, _skill(skill), 2), false)
	assert_false(events.is_empty())
	return events.map(func(event): return event.animation)

func test_execution_bypasses_armor():
	train(a, "Thraex")
	b.health = 12
	b.armor = 20
	assert_has(cast("sica_cut"), &"execution")
	assert_true(b.is_dead)
	assert_eq(b.armor, 20)

func test_burn_through_armor_can_end_battle():
	train(a, "Sagittarius")
	b.health = 2
	b.armor = 20
	var events := BattleRules.apply(state, BattleAction.attack(1, 2))
	assert_eq(events[0].animation, &"incendiary_arrow")
	assert_eq(b.armor, 10)
	assert_true(b.is_dead)
	assert_eq(state.result, BattleState.Result.FRIENDLY_WIN)

func test_dodge_before_intercept_and_flurry_loses_reach():
	train(b, "Retiarius")
	var guard := _unit(3, false, Vector2i(1, 1))
	train(guard, "Murmillo")
	assert_has(cast("flurry"), &"evade")
	assert_eq(b.health, 30)
	assert_eq(b.cell, Vector2i(2, 0))
	assert_true(b.reaction_used)
	assert_false(guard.reaction_used)

func test_blocked_dodge():
	train(b, "Retiarius")
	_unit(3, false, Vector2i(2, 0))
	assert_has(cast("flurry"), &"evade")
	assert_eq(b.health, 16)

func test_intercept_first_hit_only():
	var guard := _unit(3, false, Vector2i(1, 1))
	train(guard, "Murmillo")
	guard.armor = 3
	assert_has(cast("flurry"), &"shield_wall")
	assert_eq(guard.health, 26)
	assert_eq(b.health, 16)

func test_parry_does_not_chain():
	train(a, "Scissor")
	train(b, "Scissor")
	var clips := cast("flurry")
	assert_has(clips, &"parry")
	assert_gt(clips.find(&"riposte"), clips.find(&"parry"))
	assert_eq(a.health, 25)
	assert_eq(b.health, 14)
	assert_false(a.reaction_used)

func test_spear_wall_triggers_on_path():
	train(b, "Hoplomachus")
	b.cell = Vector2i(1, 1)
	BattleRules.apply(state, BattleAction.move(1, Vector2i(3, 0)), false)
	assert_eq(a.health, 25)
	assert_true(b.reaction_used)

func test_rescue():
	train(a, "Laquearius")
	b.is_friendly = true
	b.cell = Vector2i(2, 0)
	b.armor = 5
	var clips := cast("hook")
	assert_has(clips, &"allied_rescue")
	assert_has(clips, &"rescue_pull")
	assert_eq(b.health, 25)
	assert_eq(b.armor, 5)
	assert_eq(b.cell, Vector2i.RIGHT)
	assert_eq(b.move_range(), 4)

func test_rescue_refuses_lethal_and_rooted():
	train(a, "Laquearius")
	b.is_friendly = true
	b.cell = Vector2i(2, 0)
	var action := BattleAction.cast(1, _skill("hook"), 2)
	b.health = 5
	assert_false(BattleRules.new(state).is_legal(action))
	b.health = 10
	b.is_rooted = true
	assert_false(BattleRules.new(state).is_legal(action))

func test_pursuit():
	train(b, "Secutor")
	b.cell = Vector2i(3, 0)
	b.armor = 20
	assert_has(cast("pinning_javelin"), &"pursuit")
	assert_eq(b.cell, Vector2i(2, 0))
	assert_true(b.reaction_used)

func test_brace_after_armor():
	train(a, "Provocator")
	a.armor = 3
	assert_has(cast("taunt"), &"brace")
	BattleRules.new(state)._hit(b, a, 10)
	assert_eq(a.health, 26)

func test_leap_over_unit():
	train(a, "Dimachaerus")
	b.cell = Vector2i(3, 0)
	_unit(3, true, Vector2i.RIGHT)
	assert_has(cast("flurry"), &"leap")
	assert_eq(a.cell, Vector2i(2, 0))
	assert_eq(b.health, 9)

func test_velites_free_step():
	train(a, "Velites")
	b.cell = Vector2i(3, 0)
	cast("pinning_javelin")
	assert_eq(state.current_phase, BattleState.Phase.RETREAT)
	assert_false(BattleRules.new(state).is_legal(BattleAction.attack(1, 2)))
	var events := BattleRules.apply(state, BattleAction.move(1, Vector2i(1, 1)))
	assert_true(events.any(func(event): return event.animation == &"retreat"))
	assert_eq(a.cell, Vector2i(1, 1))
	assert_eq(state.current_unit_id, 2)

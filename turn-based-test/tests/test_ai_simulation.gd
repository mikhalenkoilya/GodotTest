extends GutTest

const OW = preload("res://data/skills/overwatch.tres")
const HOOK = preload("res://data/skills/hook.tres")
const CROSS = preload("res://data/AttackShapes/cross_1.tres")
var board: BattleState
var actor: UnitState
var target: UnitState

func _add(id: int, cell: Vector2i, friendly := false) -> UnitState:
	var unit := UnitState.new()
	unit.id = id
	unit.cell = cell
	unit.is_friendly = friendly
	unit.health = 20
	unit.class_data = ClassData.new()
	unit.class_data.attack_pattern = CROSS
	unit.class_data.attack_damage = 10
	unit.class_data.move_range = 2
	board.units[id] = unit
	return unit

func _watch(unit: UnitState):
	board.overwatch_watchers.append(BattleState.OverwatchState.new(unit.id, OW, OW.effects[0]))

func before_each():
	board = BattleState.new()
	actor = _add(1, Vector2i.ZERO, true)
	target = _add(2, Vector2i(2, 1))
	target.health = 5
	board.current_unit_id = 1
	board.turn_queue.append(2)

func test_each_planner_snapshots_its_own_armor_weight():
	actor.class_data.move_range = 0
	target.cell = Vector2i.RIGHT
	target.health = 20
	var armored := _add(3, Vector2i.DOWN)
	armored.armor = 10
	armored.armor_base = 10
	var config := EnemyAI.AIConfigResource.new()
	config.search_depth = 1
	config.adaptive_search = false
	var default_ai := EnemyAI.new()
	default_ai.configure(config)
	config.armor_weight = 2.0
	var custom := EnemyAI.new()
	custom.configure(config)
	config.armor_weight = 0.0
	assert_eq(default_ai.plan_turn(board).actions.back().target_id, target.id)
	assert_eq(custom.plan_turn(board).actions.back().target_id, armored.id)

func test_zero_future_discount_scores_only_the_current_turn():
	target.health = 20
	var config := EnemyAI.AIConfigResource.new()
	config.adaptive_search = false
	config.future_discount = 0.0
	var ai := EnemyAI.new()
	ai.configure(config)
	assert_eq(ai.plan_turn(board).score, EnemyAI.new(1).plan_turn(board).score)
	assert_eq(ai.completed_depth, 1)

func test_avoids_two_combined_lethal_shots_and_still_attacks():
	_watch(_add(3, Vector2i(4, 0)))
	_watch(_add(4, Vector2i(5, 0)))
	var unsafe := board.clone()
	BattleRules.apply(unsafe, BattleAction.move(1, Vector2i(2, 0)))
	assert_true(unsafe.units[1].is_dead)
	var ai := EnemyAI.new()
	for i in 2:
		var plan := ai.plan_turn(board)
		assert_eq(plan.actions.size(), 2)
		assert_eq(plan.actions[0].destination, Vector2i.ONE)
		assert_eq(plan.actions[1].target_id, 2)
		var branch := board.clone()
		for action in plan.actions:
			assert_false(BattleRules.apply(branch, action).is_empty())
		assert_true(branch.units[2].is_dead)
		assert_eq(branch.units[1].health, 20)
	assert_eq(board.overwatch_watchers.size(), 2)
	assert_eq(board.current_unit_id, 1)
	assert_eq(actor.health, 20)
	assert_eq(actor.cell, Vector2i.ZERO)
	assert_false(target.is_dead)

func test_prefers_safe_attack_over_nonlethal_armor_loss():
	actor.armor = 15
	actor.armor_base = 15
	_watch(_add(3, Vector2i(4, 0)))
	var plan := EnemyAI.new().plan_turn(board)
	assert_eq(plan.actions[0].destination, Vector2i.ONE)
	assert_eq(plan.actions[1].target_id, 2)
	assert_eq(actor.armor, 15)

func test_hook_combo_wins_only_because_of_friendly_reaction():
	target.cell = Vector2i(2, 0)
	target.health = 25
	actor.class_data.attack_damage = 20
	target.class_data.move_range = 0
	actor.class_data.skills.append(HOOK)
	var unassisted := EnemyAI.new().plan_turn(board)
	assert_eq(unassisted.actions.back().type, BattleAction.Type.ATTACK)
	var ally := _add(3, Vector2i(1, 2), true)
	ally.class_data.attack_damage = 15
	_watch(ally)
	var plan := EnemyAI.new().plan_turn(board)
	assert_eq(plan.actions.size(), 1)
	assert_same(plan.actions[0].skill, HOOK)
	assert_true(actor.cooldowns.is_empty())
	assert_true(target.statuses.is_empty())
	assert_eq(board.overwatch_watchers.size(), 1)
	var events := BattleRules.apply(board, plan.actions[0])
	assert_true(events.any(func(e): return e.type == BattleEvent.Type.OVERWATCH))
	assert_eq(board.result, BattleState.Result.FRIENDLY_WIN)

func test_reply_search_avoids_a_lethal_melee_trap():
	actor.health = 5
	actor.class_data.move_range = 1
	target.cell = Vector2i(2, 0)
	target.health = 20
	target.class_data.move_range = 0
	var greedy := EnemyAI.new(1).plan_turn(board)
	assert_eq(greedy.actions.back().type, BattleAction.Type.ATTACK)
	var reply := EnemyAI.new(1).plan_turn(greedy.outcome)
	assert_eq(reply.outcome.result, BattleState.Result.ENEMY_WIN)
	var careful := EnemyAI.new().plan_turn(board)
	assert_eq(careful.actions.size(), 1)
	assert_eq(careful.actions[0].type, BattleAction.Type.END_TURN)
	assert_eq(board.current_unit_id, actor.id)
	assert_eq(target.health, 20)

func test_ally_can_finish_the_selected_target():
	actor.class_data.move_range = 0
	target.cell = Vector2i.RIGHT
	target.health = 15
	var second := _add(3, Vector2i.DOWN)
	second.health = 15
	var ally := _add(4, Vector2i(0, 2), true)
	ally.class_data.move_range = 0
	board.turn_queue.push_front(ally.id)
	assert_eq(EnemyAI.new(1).plan_turn(board).actions.back().target_id, target.id)
	var setup := EnemyAI.new().plan_turn(board)
	assert_eq(setup.actions.back().target_id, second.id)
	assert_eq(setup.outcome.current_unit_id, ally.id)
	assert_eq(setup.outcome.units[second.id].health, 5)
	assert_eq(second.health, 15)

func test_three_turn_search_sees_past_a_stunned_ally():
	actor.health = 5
	actor.class_data.move_range = 1
	target.cell = Vector2i(2, 0)
	target.health = 20
	target.class_data.move_range = 0
	var ally := _add(3, Vector2i(7, 7), true)
	ally.is_stunned = true
	board.turn_queue.push_front(ally.id)
	assert_eq(EnemyAI.new(2).plan_turn(board).actions.back().type, BattleAction.Type.ATTACK)
	assert_eq(EnemyAI.new(3).plan_turn(board).actions.back().type, BattleAction.Type.END_TURN)

func test_attack_phase_cannot_move_again():
	board.current_phase = BattleState.Phase.ATTACK
	var plan := EnemyAI.new().plan_turn(board)
	assert_eq(plan.actions.size(), 1)
	assert_eq(plan.actions[0].type, BattleAction.Type.END_TURN)

func test_stunned_unit_passes_without_ticking_live_status():
	var stun := StatusEffect.new()
	stun.type = StatusEffect.Type.STUN
	stun.duration = 2
	actor.statuses.append(stun)
	actor.refresh_flags()
	var plan := EnemyAI.new().plan_turn(board)
	assert_eq(plan.actions.size(), 1)
	assert_eq(plan.actions[0].type, BattleAction.Type.END_TURN)
	assert_eq(stun.duration, 2)

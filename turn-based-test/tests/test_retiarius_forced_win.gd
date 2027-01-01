extends GutTest

const Maps = preload("res://tests/training_maps.gd")
const PROVOCATOR := 2
const CRUPELLARIUS := 3
const RETIARIUS := 4
const D1 := Vector2i(3, 0)

var board: BattleState
var ai: EnemyAI
var wins: int
var lowest_hp: int

func _fighter(id: int, data: ClassData, cell: Vector2i, hp: int, armor: int) -> UnitState:
	var unit := UnitState.new()
	unit.id = id
	unit.is_friendly = id != RETIARIUS
	unit.class_data = data
	unit.cell = cell
	unit.health = hp
	unit.armor = armor
	unit.armor_base = armor
	unit.remaining_counter_attacks = data.max_counter_attacks
	unit.safe_attack = true
	board.units[id] = unit
	return unit

func before_each():
	# Gate, seed 190000684, game 3 turn 56.
	# Restore the surviving fighters and their neural history before round 11.
	board = Maps.create("Gate", BattleState.DEFAULT_ARENA)
	var prov := _fighter(PROVOCATOR, preload("res://data/classes/Provocator.tres"), Vector2i(2, 1), 30, 2)
	var crup := _fighter(CRUPELLARIUS, preload("res://data/classes/Crupellarius.tres"), Vector2i(1, 0), 1, 0)
	var ret := _fighter(RETIARIUS, preload("res://data/classes/Retiarius.tres"), D1, 25, 15)
	prov.damage_streak = 4
	prov.unpunished_streak = 4
	crup.damage_streak = 4
	crup.focus_streak = 4
	ret.damage_streak = 2
	ret.unpunished_streak = 4
	board.round_number = 10
	BattleRules.start(board)
	assert_eq(board.current_unit_id, RETIARIUS)
	assert_eq(board.turn_queue, [PROVOCATOR, CRUPELLARIUS])

	# The forced line spans the opening and three pairs of replies.
	# Use the player profile's full horizon without its wall clock.
	var config := load("res://data/ai/player.tres").duplicate() as AIConfig
	config.adaptive_search = false
	ai = EnemyAI.new()
	ai.configure(config)

func test_basic_attack_from_d1_forces_a_win():
	_assert_winning_opening(BattleAction.attack(RETIARIUS, CRUPELLARIUS))

func test_neural_ranking_keeps_a_winning_finish():
	ai._neural = true
	var candidates := ai._rank_turns(board, ai._root_width)
	assert_true(candidates.any(func(plan):
		return plan.actions.size() == 1 and plan.actions[0].target_id == CRUPELLARIUS \
			and plan.outcome.units[CRUPELLARIUS].is_dead))

func test_neural_retiarius_takes_the_forced_win_at_full_depth():
	var plan := ai.plan_turn(board)
	assert_true(ai._neural, "The neural profile must not fall back to Traditional")
	assert_eq(ai.completed_depth, 7)
	assert_eq(plan.score, 1.0)
	# A lethal Net from D1 is also valid if it passes the same proof.
	assert_eq(plan.actions.size(), 1, "Finish Crupellarius from D1 before either opponent acts")
	if plan.actions.size() == 1:
		_assert_winning_opening(plan.actions[0])

func _assert_winning_opening(action: BattleAction):
	assert_eq(action.target_id, CRUPELLARIUS)
	assert_false(BattleRules.apply(board, action).is_empty())
	assert_true(board.units[CRUPELLARIUS].is_dead)
	assert_eq(board.units[RETIARIUS].cell, D1)
	assert_eq(board.current_unit_id, PROVOCATOR)
	wins = 0
	lowest_hp = board.units[RETIARIUS].health
	assert_true(_wins_against_all_replies(board, 3), "Every line must win within three more Retiarius turns")
	assert_eq(wins, 3176, "All legal Provocator reply sequences must be covered")
	assert_gte(lowest_hp, 10)

# Enumerate the opponent's legal turns independently of the AI's candidate limit.
func _wins_against_all_replies(state: BattleState, remaining: int) -> bool:
	if state.result == BattleState.Result.ENEMY_WIN:
		wins += 1
		lowest_hp = mini(lowest_hp, state.units[RETIARIUS].health)
		return true
	if remaining == 0 or state.current_unit_id != PROVOCATOR:
		return false
	var prov := state.units[PROVOCATOR]
	var cells := BattleGrid.reachable(state, prov.cell, prov.move_range())
	cells[prov.cell] = 0
	var replies := [BattleAction.attack(PROVOCATOR, RETIARIUS),
		BattleAction.cast(PROVOCATOR, prov.class_data.skills[0], RETIARIUS),
		BattleAction.end_turn(PROVOCATOR)]
	for cell: Vector2i in cells:
		var moved := state.clone()
		if cell != prov.cell and BattleRules.apply(moved, BattleAction.move(PROVOCATOR, cell)).is_empty():
			return false
		for reply in replies:
			if not BattleRules.new(moved).is_legal(reply):
				continue
			var branch := moved.clone()
			BattleRules.new(branch).simulate(reply)
			if not _answer_with_basic_attack(branch) or not _wins_against_all_replies(branch, remaining - 1):
				return false
	return true

# Only the opening is under test. Follow a fixed winning strategy thereafter.
func _answer_with_basic_attack(state: BattleState) -> bool:
	if state.current_unit_id != RETIARIUS:
		return false
	var ret := state.units[RETIARIUS]
	if ret.taunt_source_id:
		# Taunt forces the game's own approach and attack.
		var forced := ai.plan_turn(state)
		for action in forced.actions:
			if BattleRules.apply(state, action).is_empty():
				return false
		return not forced.actions.is_empty()
	var target := state.units[PROVOCATOR].cell
	if not BattleGrid.covers(ret, target):
		for cell: Vector2i in BattleGrid.reachable(state, ret.cell, ret.move_range()):
			if BattleGrid.basic_covers(ret, target - cell):
				if BattleRules.apply(state, BattleAction.move(RETIARIUS, cell)).is_empty():
					return false
				break
	return not BattleRules.apply(state, BattleAction.attack(RETIARIUS, PROVOCATOR)).is_empty()

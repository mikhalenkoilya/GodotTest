class_name EnemyAI
extends RefCounted

const AIConfigResource = preload("res://Scripts/ai_config.gd")

## Bounded turn search. Only the adapter at the end knows about scene nodes.
const Kind = BattleAction.Type

var _weights := AIConfigResource.new()

var _depth: int
var _width: int
var _root_width: int
var _budget_ms := 0
var _deadline_usec := 0
var nodes := 0
var cutoffs := 0
var cache_hits := 0
var ranking_hits := 0
var simulations := 0
var completed_depth := 0
var _neural := false
var _reported_fallback := false

func _init(depth := 2, width := 5) -> void:
	_depth = clampi(depth, 1, 3)
	_width = clampi(width, 2, 8)
	_root_width = _width

## Snapshot the acting team's settings before starting the search worker.
func configure(config: AIConfigResource) -> void:
	_weights = config.duplicate() as AIConfigResource if config else AIConfigResource.new()
	_depth = clampi(_weights.search_depth, 1, 15)
	_root_width = clampi(_weights.root_candidates, 3, 32)
	_width = clampi(_weights.branch_candidates, 3, 32)
	_budget_ms = maxi(1, _weights.time_limit_ms) if _weights.adaptive_search else 0

func _width_at(ply: int) -> int:
	if ply == 0:
		return _root_width
	if not _weights.variable_width or ply == 1:
		return _width
	var decay := clampf(_weights.width_decay, 0.0, 1.0)
	var minimum := clampi(_weights.minimum_width, 1, _width)
	return maxi(minimum, roundi(_width * pow(decay, ply - 1)))

func _out_of_time() -> bool:
	return _deadline_usec != 0 and Time.get_ticks_usec() >= _deadline_usec

class Plan:
	var actions: Array[BattleAction] = []
	var score := -INF
	var outcome: BattleState
	var terminal := false
	var rank := 0
	var reply: Plan

## Each unit maximizes its own team's score. Initiative can give consecutive
## turns to allies, so change sign only when control actually changes sides.
func plan_turn(state: BattleState) -> Plan:
	_table.clear()
	var plan := _plan(state)
	_table.clear()
	return plan

func _plan(state: BattleState) -> Plan:
	nodes = 0
	cutoffs = 0
	cache_hits = 0
	ranking_hits = 0
	simulations = 0
	completed_depth = 0
	_neural = (_weights.evaluation_mode == AIConfigResource.EvaluationMode.NEURAL
		and _weights.neural_model != null and _weights.neural_model.supports(state))
	if not _neural and _weights.evaluation_mode == AIConfigResource.EvaluationMode.NEURAL and not _reported_fallback:
		_reported_fallback = true
		push_warning("Using traditional AI. Native predictor unavailable, model invalid or position unsupported.")
	_fallback = Plan.new()
	_deadline_usec = Time.get_ticks_usec() + _budget_ms * 1000 if _budget_ms else 0
	var work := state.clone()
	# A taunted unit has only one turn to resolve, regardless of search settings.
	if state.current_unit_id and state.units[state.current_unit_id].taunt_source_id:
		var forced := _rank(work, 1)
		if not forced.is_empty():
			_play(work, forced[0])
			forced[0].outcome = work
		return forced[0] if not forced.is_empty() else Plan.new()
	var best := Plan.new()
	var limit := _depth if _neural or _weights.future_discount > 0 else 1
	for depth in range(1 if _budget_ms else limit, limit + 1):
		var plan := _search(work, depth, 0, -INF, INF, best)
		if _out_of_time() or plan.actions.is_empty():
			break
		best = plan
		completed_depth = depth
	if best.actions.is_empty() and state.current_unit_id and state.result == BattleState.Result.ONGOING:
		best = _fallback
	if not best.actions.is_empty():
		_play(work, best)
		best.outcome = work
	return best

func _play(state: BattleState, plan: Plan) -> void:
	var rules := BattleRules.new(state)
	for action in plan.actions:
		simulations += 1
		rules.simulate(action)

var _fallback := Plan.new()

enum Bound { EXACT, LOWER, UPPER }
const MAX_ENTRIES := 4096

class Entry:
	var depth: int
	var bound: Bound
	var plan: Plan
	var ranked: Array[Plan] = []
	# All slots can go to finishes. A depth-one leaf still uses the raw maximum.
	var immediate: Plan

var _table: Dictionary[Array, Entry] = {}

# Permanent terrain is constant within one decision. Remaining breakables
# are immutable snapshots and distinguish otherwise identical positions.
func _position_key(state: BattleState) -> Array:
	var key := [state.current_unit_id, state.current_phase, state.turn_start_cell,
		state.round_number, state.result, state.turn_queue.duplicate()]
	if not state.breakable_cells.is_empty():
		key.append(state.breakable_cells)
	if _neural or _weights.use_streaks:
		key.append(state.skill_streaks)
		for u: UnitState in state.units.values():
			key.append_array([u.focus_streak, u.damage_streak, u.unpunished_streak,
				u.safe_attack, u.hit_this_turn, u.dealt_this_turn, u.skill_this_turn])
	for watcher in state.overwatch_watchers:
		key.append_array([watcher.unit_id, watcher.skill, watcher.effect])
	for u: UnitState in state.units.values():
		key.append_array([u.id, u.cell, u.stationary_turns, u.health, u.armor, u.armor_base, u.is_dead,
			u.reaction_used, u.braced, u.remaining_counter_attacks, u.taunt_source_id,
			u.is_stunned, u.is_rooted, u.is_disarmed, u.temp_armor, u.damage_reduction,
			u.temp_attack_bonus, u.attack_bonus_turns_remaining, u.pattern_override,
			u.override_turns_remaining, u.stance_skill, u.cooldowns.duplicate(), u.skills_used_this_turn.duplicate(),
			u.statuses.size(), u.modifiers.size()])
		for status in u.statuses:
			key.append_array([status.status_name, status.type, status.duration])
		for buff in u.modifiers:
			key.append_array([buff.source_name, buff.stat, buff.value, buff.expiry])
	return key

func _search(state: BattleState, depth: int, ply: int, alpha := -INF, beta := INF, previous: Plan = null) -> Plan:
	nodes += 1
	var key := _position_key(state)
	# Rankings (including the reserved pass) and backed-up scores depend on
	# distance from the root. Keep them reusable across iterations at that ply.
	if _weights.variable_width:
		key.append(ply)
	elif _neural and _weights.diversify_candidates:
		key.append(ply == 0) # Root and reply penalties can differ.
	var entry: Entry = _table.get(key)
	if entry and entry.depth == depth:
		if (entry.bound == Bound.EXACT or (entry.bound == Bound.LOWER and entry.plan.score >= beta)
				or (entry.bound == Bound.UPPER and entry.plan.score <= alpha)):
			cache_hits += 1
			return entry.plan
	if not entry:
		entry = Entry.new()
	var result := _expand(state, depth, ply, alpha, beta, previous, entry)
	if not result.actions.is_empty() and not _out_of_time() and _table.size() < MAX_ENTRIES:
		_table[key] = entry
		entry.depth = depth
		entry.plan = result
		entry.bound = Bound.UPPER if result.score <= alpha else (Bound.LOWER if result.score >= beta else Bound.EXACT)
	return result

func _expand(state: BattleState, depth: int, ply: int, alpha: float, beta: float, previous: Plan, entry: Entry) -> Plan:
	var root := ply == 0
	var width := _width_at(ply)
	var choices: Array[Plan]
	# Backed-up scores change with depth. Only share immutable action lists
	# and the immediate ranking between iterative deepening passes.
	if _budget_ms:
		if entry.ranked.is_empty():
			entry.ranked = _rank(state, width, root, entry)
		else:
			ranking_hits += 1
		for ranked in entry.ranked:
			var candidate := Plan.new()
			candidate.actions = ranked.actions
			candidate.score = ranked.score
			candidate.terminal = ranked.terminal
			choices.append(candidate)
	else:
		choices = _rank(state, width if depth > 1 else 1, root)
	if choices.is_empty():
		return Plan.new()
	var immediate := entry.immediate if entry.immediate else choices[0]
	if root:
		_fallback = immediate
	if depth == 1 or (immediate.terminal and (not _neural or immediate.score == 1.0)):
		return immediate
	var team := state.units[state.current_unit_id].is_friendly
	var best := Plan.new()
	# Keep the original ranking for deterministic ties after trying the previous best.
	for i in choices.size():
		choices[i].rank = i
	if previous and previous.rank > 0 and previous.rank < choices.size():
		choices.push_front(choices.pop_at(previous.rank))
	for choice in choices:
		if _out_of_time():
			break
		state.checkpoint()
		_play(state, choice)
		var next := state
		var hint := previous.reply if previous and choice.rank == previous.rank else null
		# Earlier root choices must win exact ties. Keep equality inside their
		# search window so a fail-low bound cannot masquerade as an equal score.
		var lower := alpha - 0.000001 if root and choice.rank < best.rank else alpha
		if _neural:
			if not choice.terminal:
				var allied := next.units[next.current_unit_id].is_friendly == team
				var reply := _search(next, depth - 1, ply + 1, lower if allied else -beta, beta if allied else -lower, hint)
				choice.reply = reply
				if reply.actions.is_empty():
					state.rollback()
					break
				choice.score = reply.score if allied else -reply.score
		elif next.result == BattleState.Result.ONGOING:
			var allied := next.units[next.current_unit_id].is_friendly == team
			# Transform the pruning window into the next team's score space.
			var low := (lower - choice.score) / _weights.future_discount
			var high := (beta - choice.score) / _weights.future_discount
			var reply := _search(next, depth - 1, ply + 1, low if allied else -high, high if allied else -low, hint)
			choice.reply = reply
			if not reply.actions.is_empty():
				choice.score += _weights.future_discount * (reply.score if allied else -reply.score)
		state.rollback()
		if choice.score > best.score or (root and choice.score == best.score and choice.rank < best.rank):
			best = choice
		alpha = maxf(alpha, best.score)
		if alpha >= beta or (_neural and best.score == 1.0 and (not root or best.rank == 0)):
			cutoffs += 1
			break
	return best

func _hold_cost(unit: UnitState) -> float:
	return maxi(0, unit.stationary_turns - 1) * _weights.hold_position_penalty

# Dataset and diagnostic tools consume detached outcomes for every retained move.
func _rank_turns(state: BattleState, limit: int, root := true) -> Array[Plan]:
	var choices := _rank(state.clone(), limit, root)
	for choice in choices:
		choice.outcome = state.clone()
		_play(choice.outcome, choice)
	return choices

func _rank(state: BattleState, limit: int, root := true, entry: Entry = null) -> Array[Plan]:
	var choices: Array[Plan] = []
	var hold: Plan
	var actor: UnitState = state.units.get(state.current_unit_id)
	if not actor or actor.is_dead or state.result != BattleState.Result.ONGOING:
		return choices
	var parents := {}
	var positions := {actor.cell: 0}
	if state.current_phase == BattleState.Phase.MOVE and actor.move_range() > 0:
		positions.merge(BattleGrid.reachable(state, actor.cell, actor.move_range(), parents))
	var forced := actor.taunt_source_id != 0
	if forced:
		var target := state.units[actor.taunt_source_id]
		var closest := actor.cell
		var distance := BattleGrid.distance(target.cell - actor.cell)
		var can_attack := false
		for cell: Vector2i in positions:
			var offset := target.cell - cell
			var covers := not actor.is_disarmed and BattleGrid.basic_covers(actor, offset)
			var steps := BattleGrid.distance(offset)
			if (covers and not can_attack) or (covers == can_attack and steps < distance):
				closest = cell
				distance = steps
				can_attack = covers
		positions = {closest: positions[closest]}
	var id := actor.id
	var friendly := actor.is_friendly
	var origin := actor.cell
	var rules := BattleRules.new(state)
	var selection: NeuralSelection
	if _neural and _weights.diversify_candidates and limit > 1 and not forced:
		selection = NeuralSelection.new(state, friendly, _weights, root)
	# Sibling moves repair their distances from the same parent fields.
	if _neural:
		state.walking_paths()
	for cell: Vector2i in positions:
		if not choices.is_empty() and _out_of_time():
			break
		var move: BattleAction
		var moved: BattleState.UndoFrame
		if cell != origin:
			state.checkpoint()
			move = BattleAction.move(id, cell)
			rules.move_parents = parents
			simulations += 1
			rules.simulate(move)
			rules.move_parents = {}
		if _neural:
			_rank_neural_actions(rules, choices, limit, move, friendly, forced, selection)
			if move:
				state.rollback()
			continue
		if move:
			moved = state.frame
			if state.units[id].is_dead:
				if forced:
					var fatal := Plan.new()
					fatal.actions.append(move)
					fatal.terminal = state.result != BattleState.Result.ONGOING
					fatal.score = -_weights.victory_bonus if fatal.terminal else -_weights.kill_bonus
					choices.append(fatal)
				state.rollback()
				continue
		for action in _candidates(state):
			if not choices.is_empty() and _out_of_time():
				break
			if not rules.is_legal(action):
				continue
			if forced and action.type == Kind.END_TURN and not choices.is_empty():
				continue
			if action.target_type == BattleAction.TargetType.OBSTACLE:
				state.walking_paths() # Capture distances from the same attack square.
			state.checkpoint()
			simulations += 1
			rules.simulate(action)
			if state.units[id].is_dead:
				state.rollback()
				continue
			var followup: BattleAction
			if state.current_phase == BattleState.Phase.RETREAT:
				followup = _retreat(state, action)
				simulations += 1
				rules.simulate(followup)
			var score: float = _evaluate(state, action, moved) - _weights.movement_penalty * positions[cell]
			var terminal := state.result != BattleState.Result.ONGOING
			if terminal:
				var won := (state.result == BattleState.Result.FRIENDLY_WIN) == friendly
				score += _weights.victory_bonus if won else -_weights.victory_bonus
			state.rollback()
			var passing := not move and action.type == Kind.END_TURN
			if not passing and choices.size() >= limit and score <= choices.back().score:
				continue
			var candidate := Plan.new()
			candidate.score = score
			candidate.terminal = terminal
			if move:
				candidate.actions.append(move)
			candidate.actions.append(action)
			if followup:
				candidate.actions.append(followup)
			if passing:
				hold = candidate
			var index := choices.size()
			while index > 0 and choices[index - 1].score < score:
				index -= 1
			choices.insert(index, candidate)
			if choices.size() > limit:
				choices.pop_back()
		if move:
			state.rollback()
	if selection:
		return selection.select(choices, limit, entry)
	# Keep a defensive alternative even if every high-scoring attack is a trap.
	if limit > 1 and limit >= _weights.reserve_hold_min_width and hold and hold not in choices:
		if choices.size() == limit:
			choices.pop_back()
		choices.append(hold)
	return choices

# Score complete turns in the acting team's perspective, including sacrifices.
func _rank_neural_actions(rules: BattleRules, choices: Array[Plan], limit: int,
		move: BattleAction, friendly: bool, forced: bool, selection: NeuralSelection) -> void:
	var state := rules.state
	if move and state.units[move.actor_id].is_dead:
		_offer_neural(state, choices, limit, friendly, selection, move, null)
		return
	for action in _candidates(state):
		if not choices.is_empty() and _out_of_time():
			break
		if not rules.is_legal(action) or (forced and action.type == Kind.END_TURN and not choices.is_empty()):
			continue
		state.checkpoint()
		simulations += 1
		rules.simulate(action)
		if state.current_phase == BattleState.Phase.RETREAT and state.result == BattleState.Result.ONGOING:
			# Build separately because _candidates reuses the outer action buffer.
			var id := action.actor_id
			var retreats := [BattleAction.end_turn(id)]
			for dest in BattleGrid.steps(state, state.units[id]):
				retreats.append(BattleAction.move(id, dest))
			for retreat in retreats:
				if not choices.is_empty() and _out_of_time():
					break
				state.checkpoint()
				simulations += 1
				rules.simulate(retreat)
				_offer_neural(state, choices, limit, friendly, selection, move, action, retreat)
				state.rollback()
		else:
			_offer_neural(state, choices, limit, friendly, selection, move, action)
		state.rollback()

func _offer_neural(state: BattleState, choices: Array[Plan], limit: int, friendly: bool,
		selection: NeuralSelection, move: BattleAction, action: BattleAction, retreat: BattleAction = null) -> void:
	var score := _weights.neural_model.evaluate(state) * (1 if friendly else -1)
	if not selection and choices.size() >= limit and score <= choices.back().score:
		return
	var candidate: Plan = selection.describe(state, move, action) if selection else Plan.new()
	candidate.score = score
	candidate.terminal = state.result != BattleState.Result.ONGOING
	if move:
		candidate.actions.append(move)
	if action:
		candidate.actions.append(action)
	if retreat:
		candidate.actions.append(retreat)
	if selection:
		candidate.rank = choices.size()
		choices.append(candidate)
		return
	var index := choices.size()
	while index > 0 and choices[index - 1].score < score:
		index -= 1
	choices.insert(index, candidate)
	if choices.size() > limit:
		choices.pop_back()

# These fields are only needed while choosing which turns to search. Always
# compare complete turns by their original neural values during minimax.
class NeuralChoice extends Plan:
	var kind: int
	var target: int
	var skill: SkillData
	var kills := 0
	var penalty := 0.0
	var kept := false

class NeuralSelection:
	var enemies: Array[int] = []
	var quotas: Array[int]
	var targets := {}
	var reserve_lethal: bool
	var duplicate_penalty: float
	var target_penalty: float

	func _init(board: BattleState, friendly: bool, config: AIConfigResource, root: bool) -> void:
		quotas = [config.move_quota, config.attack_quota, config.skill_quota, config.hold_quota]
		duplicate_penalty = config.root_duplicate_penalty if root else config.branch_duplicate_penalty
		target_penalty = config.root_target_penalty if root else config.branch_target_penalty
		reserve_lethal = config.reserve_lethal
		for unit: UnitState in board.units.values():
			if not unit.is_dead and unit.is_friendly != friendly:
				enemies.append(unit.id)
				if config.diversify_targets:
					targets[unit.id] = true

	# Snapshot the result before undo, including collateral kills, interception
	# and the final retreat. The primary action defines the quota and duplicates.
	func describe(after: BattleState, move: BattleAction, action: BattleAction) -> NeuralChoice:
		var choice := NeuralChoice.new()
		if action:
			choice.kind = Kind.MOVE if move and action.type == Kind.END_TURN else action.type
			choice.target = -1 if action.target_type == BattleAction.TargetType.OBSTACLE else action.target_id
			choice.skill = action.skill
		else:
			choice.kind = -1 # Fatal movement into overwatch earns no quota.
		if reserve_lethal:
			for i in enemies.size():
				if after.units[enemies[i]].is_dead:
					choice.kills |= 1 << i
		return choice

	func _higher(a: Plan, b: Plan) -> bool:
		return a.rank < b.rank if a.score == b.score else a.score > b.score

	func select(pool: Array[Plan], limit: int, entry: Entry) -> Array[Plan]:
		pool.sort_custom(_higher)
		if pool.size() <= limit:
			return pool
		var kept: Array[Plan] = []
		var covered := 0
		# Take the strongest finish per victim before any other reservations.
		# The first plan can also be the best finish for multiple enemies.
		for choice: NeuralChoice in pool:
			if choice.kills & ~covered:
				_keep(choice, pool, kept)
				covered |= choice.kills
				if kept.size() == limit:
					break
		var best: NeuralChoice = pool[0]
		if not best.kept:
			if kept.size() < limit:
				_keep(best, pool, kept)
			elif entry:
				best.rank = -1 # No corresponding slot to promote on the next iteration.
				entry.immediate = best
		# Prefer a move satisfying two requirements at once. Within a tier,
		# compare penalized scores and break ties in original model order.
		while kept.size() < limit:
			var next: NeuralChoice
			var most := -1
			var highest := -INF
			for choice: NeuralChoice in pool:
				if choice.kept:
					continue
				var needs := int(targets.has(choice.target)) + int(choice.kind >= 0 and quotas[choice.kind] > 0)
				var adjusted := choice.score - choice.penalty
				if needs > most or (needs == most and adjusted > highest):
					next = choice
					most = needs
					highest = adjusted
			_keep(next, pool, kept)
		kept.sort_custom(_higher)
		return kept

	func _keep(choice: NeuralChoice, pool: Array[Plan], kept: Array[Plan]) -> void:
		choice.kept = true
		kept.append(choice)
		if choice.kind >= 0:
			quotas[choice.kind] -= 1
		targets.erase(choice.target)
		for other: NeuralChoice in pool:
			if other.kept or other.target != choice.target:
				continue
			if choice.target != BattleState.NO_UNIT:
				other.penalty += target_penalty
			if other.kind == choice.kind and other.skill == choice.skill:
				other.penalty += duplicate_penalty

func _retreat(state: BattleState, attack: BattleAction) -> BattleAction:
	var unit := state.units[state.current_unit_id]
	var options := [BattleAction.end_turn(unit.id)]
	for dest in BattleGrid.steps(state, unit):
		options.append(BattleAction.move(unit.id, dest))
	var best: BattleAction
	var best_score := -INF
	var rules := BattleRules.new(state)
	for option in options:
		state.checkpoint()
		simulations += 1
		rules.simulate(option)
		var score := _evaluate(state, attack)
		state.rollback()
		if score > best_score:
			best_score = score
			best = option
	return best

# Ranking consumes the entire buffer before descending into a child.
var _actions: Array[BattleAction] = []
var _enemies: Array[UnitState] = []

func _candidates(state: BattleState) -> Array[BattleAction]:
	var actor := state.units[state.current_unit_id]
	var actions := _actions
	actions.clear()
	if state.current_phase == BattleState.Phase.RETREAT:
		for dest in BattleGrid.steps(state, actor):
			actions.append(BattleAction.move(actor.id, dest))
		actions.append(BattleAction.end_turn(actor.id))
		return actions
	var enemies := _enemies
	enemies.clear()
	for other: UnitState in state.units.values():
		if other.is_dead or actor.is_friendly == other.is_friendly:
			continue
		enemies.append(other)
		actions.append(BattleAction.attack(actor.id, other.id))
	if not state.breakable_cells.is_empty() and not actor.taunt_source_id and not actor.is_disarmed:
		for step: Vector2i in BattleGrid.DIRECTIONS:
			if state.is_breakable(actor.cell + step):
				actions.append(BattleAction.break_obstacle(actor.id, actor.cell + step))
	if actor.class_data:
		for skill in actor.class_data.skills:
			if not actor.can_use_skill(skill):
				continue
			if skill.requires_target:
				if actor.has_upgrade("Laquearius"):
					for ally: UnitState in state.units.values():
						if ally.is_friendly == actor.is_friendly and ally.id != actor.id:
							actions.append(BattleAction.cast(actor.id, skill, ally.id))
				for enemy in enemies:
					actions.append(BattleAction.cast(actor.id, skill, enemy.id))
			else:
				actions.append(BattleAction.cast(actor.id, skill))
				for effect in skill.effects:
					if effect is IroncladAdvanceEffect:
						for dest in BattleGrid.advance_cells(state, actor, effect):
							actions.append(BattleAction.cast(actor.id, skill, 0, dest))
	actions.append(BattleAction.end_turn(actor.id))
	return actions

func _curve(values: Vector4, count: int) -> float:
	return values[count - 1] if count else 0.0

func _streak_value(u: UnitState) -> float:
	var back := u.class_data != null and u.class_data.tactical_role == ClassData.TacticalRole.BACKLINE
	return (_curve(_weights.damage_backline if back else _weights.damage_frontline, u.damage_streak)
		- _curve(_weights.focus_backline if back else _weights.focus_frontline, u.focus_streak)
		+ u.unpunished_streak * (_weights.unpunished_backline if back else _weights.unpunished_frontline))

## Score changes to both teams, including collateral hits and forced movement.
func _evaluate(after: BattleState, action: BattleAction, moved: BattleState.UndoFrame = null) -> float:
	var actor := after.units[action.actor_id]
	var original: UnitState = after.frame.saved.get(actor.id, actor)
	if moved:
		original = moved.saved.get(actor.id, original)
	var taunter := original.taunt_source_id
	var score := 0.0
	var streaks := _weights.use_streaks
	if streaks:
		var side := 0 if actor.is_friendly else 1
		var before := moved if moved else after.frame
		score += _curve(_weights.team_skill, after.skill_streaks[side]) - _curve(_weights.team_skill, before.skill_streaks[side])
	var nearest := 9999
	var shortcut := 0
	var breaking := action.target_type == BattleAction.TargetType.OBSTACLE
	var threats := 0
	for unit: UnitState in after.units.values():
		var old: UnitState = after.frame.saved.get(unit.id, unit)
		if moved:
			old = moved.saved.get(unit.id, old)
		if old.is_dead:
			continue
		# Untouched units have zero material and status delta. Their position
		# relative to the acting unit can still affect threats and coverage.
		var loss := 0.0
		if old != unit:
			loss = (old.health - unit.health) * _weights.hp_weight + (old.armor - unit.armor) * _weights.armor_weight
			if unit.is_dead:
				loss += _weights.kill_bonus + old.attack_damage() * _weights.kill_attack_weight
			else:
				# A kill completes focus without charging for the streak ending.
				if streaks:
					loss += _streak_value(old) - _streak_value(unit)
				loss += _status_cost(unit) - _status_cost(old)
				loss -= _weights.attack_buff_weight * (unit.temp_attack_bonus * unit.attack_bonus_turns_remaining
					- old.temp_attack_bonus * old.attack_bonus_turns_remaining)
		if old.is_friendly == actor.is_friendly:
			score -= loss
			if not unit.is_dead and actor.id != unit.id:
				if actor.ready_reaction("Murmillo") and BattleGrid.distance(actor.cell - unit.cell) == 1:
					score += 3.0
				if actor.has_upgrade("Laquearius") and old.cell != unit.cell:
					for foe: UnitState in after.units.values():
						if not foe.is_dead and foe.is_friendly != actor.is_friendly and BattleGrid.covers(foe, old.cell) and not BattleGrid.covers(foe, unit.cell):
							score += foe.attack_damage() * _weights.hp_weight
			continue
		score += loss
		if unit.is_dead:
			continue
		var distance := BattleGrid.distance(actor.cell - unit.cell)
		if breaking and after.frame.paths:
			var before_distance := after.frame.paths.distance(actor.id, unit.id)
			var now := after.walking_distance(actor.id, unit.id)
			if now >= 0:
				shortcut = maxi(shortcut, 3 if before_distance < 0 else mini(3, before_distance - now))
		if not taunter or unit.id == taunter:
			nearest = mini(nearest, distance)
		if not unit.is_stunned and not unit.is_disarmed and distance <= unit.move_range() + _range(unit):
			threats += 1
		if old.cell != unit.cell:
			var prior := BattleGrid.distance(actor.cell - old.cell)
			if distance < prior:
				score += _weights.pull_bonus
				if not BattleGrid.covers(unit, actor.cell):
					score += _weights.pull_denial_bonus
			elif distance > prior:
				score += _weights.push_bonus
	if after.result != BattleState.Result.ONGOING:
		return score
	score -= _hold_cost(actor)
	var protection := clampf(actor.armor / maxf(1.0, _weights.armor_threshold), 0.0, 1.0)
	score -= threats * _weights.threat_penalty * (1.0 - _weights.armor_threat_reduction * protection)
	if action.target_id:
		var target := after.units[action.target_id]
		var distance := BattleGrid.distance(actor.cell - target.cell)
		score += distance * (_weights.ranged_distance_weight if _range(actor) >= 2 else _weights.melee_distance_weight)
	else:
		score -= nearest * _weights.approach_penalty
		if breaking:
			# Reward a shorter route, without treating broken props as damage.
			score += (shortcut - 0.25) * _weights.approach_penalty
	# A stance has no immediate damage. Value future coverage only when an
	# opponent could actually reach a watched destination.
	for watcher in after.overwatch_watchers:
		if watcher.unit_id == actor.id:
			score += _coverage(after, actor, watcher.skill)
	return score

func _status_cost(unit: UnitState) -> float:
	var cost := 2.0 * _weights.hp_weight if unit.affected("Burn") else 0.0
	for status in unit.statuses:
		match status.type:
			StatusEffect.Type.ROOT:
				cost += _weights.root_base + _weights.root_per_move * (unit.class_data.move_range if unit.class_data else 0)
			StatusEffect.Type.DISARM:
				cost += _weights.disarm_base + _weights.disarm_per_attack * unit.attack_damage()
			StatusEffect.Type.STUN:
				cost += _weights.stun_value
			StatusEffect.Type.SLOW:
				cost += _weights.slow_per_turn * status.duration
			StatusEffect.Type.TAUNTED:
				cost += _weights.taunt_base + _weights.taunt_per_attack * unit.attack_damage()
	return cost

func _range(unit: UnitState) -> int:
	var pattern := unit.basic_pattern()
	var reach := 1
	if pattern:
		for offset in pattern.relative_cells:
			reach = maxi(reach, BattleGrid.distance(offset))
	return reach

func _coverage(state: BattleState, actor: UnitState, skill: SkillData) -> float:
	var count := 0
	for enemy: UnitState in state.units.values():
		if enemy.is_dead or enemy.is_friendly == actor.is_friendly or enemy.move_range() == 0:
			continue
		var cells := BattleGrid.reachable(state, enemy.cell, enemy.move_range())
		for offset in skill.attack_pattern.relative_cells:
			if actor.cell + offset in cells:
				count += 1
				break
	# A possible future shot is a positioning bonus, not guaranteed damage.
	return _weights.overwatch_base + count * _weights.overwatch_per_enemy if count else _weights.overwatch_unreachable

# Standalone encounters have no initiative loop. Assign their active unit
# only on the captured snapshot, never on a running battle.
func _plan_for(actor: Actor, tm: Node) -> Plan:
	var state: BattleState = tm.capture_battle_state()
	if not tm.battle_state:
		state.current_unit_id = actor.battle_id
	if state.current_unit_id != actor.battle_id:
		return Plan.new()
	configure(tm.player_ai_config if actor.is_friendly else tm.enemy_ai_config)
	return plan_turn(state)

func take_turn(actor: Actor, tm: Node) -> void:
	if not is_instance_valid(actor) or actor.is_dead:
		return
	var plan := _plan_for(actor, tm)
	for action in plan.actions:
		if not is_instance_valid(actor) or actor.is_dead:
			return
		if not await tm._submit(action):
			return

## Retain the existing inspector/test preview format at the scene boundary.
func choose_plan(actor: Actor, tm: Node) -> Dictionary:
	var plan := _plan_for(actor, tm)
	if plan.actions.is_empty():
		return {}
	var last: BattleAction = plan.actions.back()
	var first := plan.actions[0]
	var origin: Vector2i = tm.tile_map.local_to_map(tm.tile_map.to_local(actor.global_position))
	var kind := "move"
	if last.type == Kind.USE_SKILL:
		kind = "skill"
	elif last.type == Kind.ATTACK:
		kind = "break_obstacle" if last.target_type == BattleAction.TargetType.OBSTACLE else "attack"
	return {"kind": kind, "skill": last.skill, "target": tm._actor_lookup().get(last.target_id),
		"move_cell": first.destination if first.type == Kind.MOVE else origin,
		"dest_cell": last.destination, "score": plan.score}

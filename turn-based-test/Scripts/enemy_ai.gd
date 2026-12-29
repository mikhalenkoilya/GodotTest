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
var completed_depth := 0

func _init(depth := 2, width := 5) -> void:
	_depth = clampi(depth, 1, 3)
	_width = clampi(width, 2, 8)
	_root_width = _width

## Snapshot the acting team's settings before starting the search worker.
func configure(config: AIConfigResource) -> void:
	_weights = config.duplicate() as AIConfigResource if config else AIConfigResource.new()
	_depth = clampi(_weights.search_depth, 1, 15) if _weights.future_discount > 0 else 1
	_root_width = clampi(_weights.root_candidates, 3, 32)
	_width = clampi(_weights.branch_candidates, 3, 32)
	_budget_ms = maxi(1, _weights.time_limit_ms) if _weights.adaptive_search else 0

func _out_of_time() -> bool:
	return _deadline_usec != 0 and Time.get_ticks_usec() >= _deadline_usec

class Plan:
	var actions: Array[BattleAction] = []
	var score := -INF
	var outcome: BattleState

## Each unit maximizes its own team's score. Initiative can give consecutive
## turns to allies, so change sign only when control actually changes sides.
func plan_turn(state: BattleState) -> Plan:
	completed_depth = 0
	_fallback = Plan.new()
	_deadline_usec = Time.get_ticks_usec() + _budget_ms * 1000 if _budget_ms else 0
	# A taunted unit has only one turn to resolve, regardless of search settings.
	if state.current_unit_id and state.units[state.current_unit_id].taunt_source_id:
		var forced := _rank_turns(state, 1)
		return forced[0] if not forced.is_empty() else Plan.new()
	var best := Plan.new()
	for depth in range(1 if _budget_ms else _depth, _depth + 1):
		var plan := _search(state, depth, true)
		if _out_of_time() or plan.actions.is_empty():
			break
		best = plan
		completed_depth = depth
	if best.actions.is_empty() and state.current_unit_id and state.result == BattleState.Result.ONGOING:
		best = _fallback
	return best

var _fallback := Plan.new()

func _search(state: BattleState, depth: int, root := false, alpha := -INF, beta := INF) -> Plan:
	var width := _root_width if root else _width
	var choices := _rank_turns(state, width if depth > 1 else 1)
	if root and not choices.is_empty():
		_fallback = choices[0]
	if choices.is_empty():
		return Plan.new()
	if depth == 1 or choices[0].outcome.result != BattleState.Result.ONGOING:
		return choices[0]
	var team := state.units[state.current_unit_id].is_friendly
	var best := Plan.new()
	for choice in choices:
		if _out_of_time():
			break
		var next := choice.outcome
		if next.result == BattleState.Result.ONGOING:
			var allied := next.units[next.current_unit_id].is_friendly == team
			# Transform the pruning window into the next team's score space.
			var low := (alpha - choice.score) / _weights.future_discount
			var high := (beta - choice.score) / _weights.future_discount
			var reply := _search(next, depth - 1, false, low if allied else -high, high if allied else -low)
			if not reply.actions.is_empty():
				choice.score += _weights.future_discount * (reply.score if allied else -reply.score)
		if choice.score > best.score:
			best = choice
		alpha = maxf(alpha, best.score)
		if alpha >= beta:
			break
	return best

## The input is borrowed read-only. Each destination is resolved once, then
## follow-up attacks branch from its actual post-reaction state.
func _rank_turns(state: BattleState, limit: int) -> Array[Plan]:
	var choices: Array[Plan] = []
	var hold: Plan
	var actor: UnitState = state.units.get(state.current_unit_id)
	if not actor or actor.is_dead or state.result != BattleState.Result.ONGOING:
		return choices
	var positions := {actor.cell: 0}
	if state.current_phase == BattleState.Phase.MOVE and actor.move_range() > 0:
		positions.merge(BattleGrid.reachable(state, actor.cell, actor.move_range()))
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
	for cell: Vector2i in positions:
		if not choices.is_empty() and _out_of_time():
			break
		var position := state
		var move: BattleAction
		if cell != actor.cell:
			position = state.clone()
			move = BattleAction.move(actor.id, cell)
			if BattleRules.apply(position, move).is_empty():
				continue
			if position.units[actor.id].is_dead:
				if forced:
					var fatal := Plan.new()
					fatal.actions.append(move)
					fatal.outcome = position
					fatal.score = -_weights.victory_bonus if position.result != BattleState.Result.ONGOING else -_weights.kill_bonus
					choices.append(fatal)
				continue
		var rules := BattleRules.new(position)
		for action in _candidates(position):
			if not choices.is_empty() and _out_of_time():
				break
			if not rules.is_legal(action):
				continue
			if forced and action.type == Kind.END_TURN and not choices.is_empty():
				continue
			var result := position.clone()
			var events := BattleRules.apply(result, action)
			if events.is_empty() or result.units[actor.id].is_dead:
				continue
			var followup: BattleAction
			if result.current_phase == BattleState.Phase.RETREAT:
				var retreat := _retreat(result, action)
				result = retreat.outcome
				followup = retreat.actions[0]
			var score: float = _evaluate(state, result, action) - _weights.movement_penalty * positions[cell]
			if result.result != BattleState.Result.ONGOING:
				var won := (result.result == BattleState.Result.FRIENDLY_WIN) == actor.is_friendly
				score += _weights.victory_bonus if won else -_weights.victory_bonus
			var passing := not move and action.type == Kind.END_TURN
			if not passing and choices.size() >= limit and score <= choices.back().score:
				continue
			var candidate := Plan.new()
			candidate.score = score
			candidate.outcome = result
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
	# Keep a defensive alternative even if every high-scoring attack is a trap.
	if limit > 1 and hold and hold not in choices:
		if choices.size() == limit:
			choices.pop_back()
		choices.append(hold)
	return choices

func _retreat(state: BattleState, attack: BattleAction) -> Plan:
	var unit := state.units[state.current_unit_id]
	var options := [BattleAction.end_turn(unit.id)]
	for dest in BattleGrid.steps(state, unit):
		options.append(BattleAction.move(unit.id, dest))
	var best := Plan.new()
	for option in options:
		var result := state.clone()
		BattleRules.apply(result, option)
		var score := _evaluate(state, result, attack)
		if score > best.score:
			best.score = score
			best.outcome = result
			best.actions.assign([option])
	return best

func _candidates(state: BattleState) -> Array[BattleAction]:
	var actor := state.units[state.current_unit_id]
	var actions: Array[BattleAction] = []
	if state.current_phase == BattleState.Phase.RETREAT:
		for dest in BattleGrid.steps(state, actor):
			actions.append(BattleAction.move(actor.id, dest))
		actions.append(BattleAction.end_turn(actor.id))
		return actions
	var enemies: Array[UnitState] = []
	for other: UnitState in state.units.values():
		if other.is_dead or actor.is_friendly == other.is_friendly:
			continue
		enemies.append(other)
		actions.append(BattleAction.attack(actor.id, other.id))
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

## Score changes to both teams, including collateral hits and forced movement.
## Damage is capped naturally by the HP/armor left in the resolved branch.
func _evaluate(before: BattleState, after: BattleState, action: BattleAction) -> float:
	var actor := after.units[action.actor_id]
	var taunter := before.units[actor.id].taunt_source_id
	var score := 0.0
	var nearest := 9999
	var threats := 0
	for old: UnitState in before.units.values():
		if old.is_dead:
			continue
		var unit := after.units[old.id]
		var loss := (old.health - unit.health) * _weights.hp_weight + (old.armor - unit.armor) * _weights.armor_weight
		if unit.is_dead:
			loss += _weights.kill_bonus + old.attack_damage() * _weights.kill_attack_weight
		else:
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
	var protection := clampf(actor.armor / maxf(1.0, _weights.armor_threshold), 0.0, 1.0)
	score -= threats * _weights.threat_penalty * (1.0 - _weights.armor_threat_reduction * protection)
	if action.target_id:
		var target := after.units[action.target_id]
		var distance := BattleGrid.distance(actor.cell - target.cell)
		score += distance * (_weights.ranged_distance_weight if _range(actor) >= 2 else _weights.melee_distance_weight)
	else:
		score -= nearest * _weights.approach_penalty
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
		kind = "attack"
	return {"kind": kind, "skill": last.skill, "target": tm._actor_lookup().get(last.target_id),
		"move_cell": first.destination if first.type == Kind.MOVE else origin,
		"dest_cell": last.destination, "score": plan.score}

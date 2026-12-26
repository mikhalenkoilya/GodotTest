class_name EnemyAI
extends RefCounted

# ==============================================================================
# ENEMY AI — decision layer for computer-controlled actors.
#
# Called once per enemy turn from TurnManager._execute_ai_turn(). Picks the best
# (position, action, target) bundle and executes it through the SAME helpers the
# player flow uses (_try_move_actor_direct / execute_skill_for_ai /
# _resolve_attack), so cooldowns, statuses, overwatch reactions and animations
# behave identically for both factions.
#
# Utility scores order moves for the configured minimax search:
#   - candidates = current cell + all reachable cells (move-phase rules);
#   - actions    = basic attack, every usable class skill, or plain approach;
#   - damage     = exact take_damage() math (armor absorb + bypass, per-hit for
#                  multi-hits), HP damage valued higher than armor damage,
#                  big bonus for kills (removing a damage source);
#   - statuses   = Root/Disarm/Slow/Stun valued by how much threat they deny;
#   - positioning= ranged units kite (max distance inside range), melee units
#                  stick close, small penalty per enemy that could hit us back;
#   - taunt      = GDD forced engagement: chase the taunter, basic attack only.
#
# Skill targeting mirrors the player's three flows:
#   - targeted    — enemy cell inside skill.attack_pattern (+ min/max range);
#   - stance      — requires_target = false (Overwatch): effect manages its CD;
#   - move-style  — Ironclad Advance: destination via skill metadata, validated
#                   by IroncladAdvanceEffect.get_valid_targets().
# ==============================================================================

const INVALID_CELL := Vector2i(-99999, -99999)

# --- Damage valuation ---
const W_HP := 1.0            # value per point of effective HP damage
const W_ARMOR := 0.55        # value per point of armor stripped
const KILL_BONUS := 120.0    # flat bonus for a kill
const KILL_ATK_WEIGHT := 1.0 # extra kill value per point of the victim's ATK

# --- Status valuation ---
const ROOT_BASE := 4.0
const ROOT_PER_MOVE := 2.5       # per point of the target's base Move
const DISARM_BASE := 2.0
const DISARM_PER_ATK := 1.1      # per point of the target's ATK
const SLOW_PER_TURN := 3.0
const STUN_VALUE := 18.0

# --- Skill-specific utility ---
const KITER_DENIAL_BONUS := 8.0  # hooking a min-range-2 unit into melee denies its attack
const HOOK_FOCUS_BONUS := 5.0    # pull enables follow-up focus fire
const BASH_TEMPO := 1.0          # knockback makes the target spend movement
const TAUNT_BASE := 5.0
const TAUNT_ATK_WEIGHT := 0.25
const STANCE_ATK_WEIGHT := 0.8   # per (ATK point x turn) of a stance buff
const STANCE_SHAPE_BONUS := 2.0
const OVERWATCH_FACTOR := 0.55   # expected-value discount: the shot is conditional
const OVERWATCH_THREAT_BONUS := 1.0
const IRONCLAD_ARMOR_WEIGHT := 0.6
const IRONCLAD_CLOSE_BONUS := 4.0    # per tile closed toward the nearest enemy
const IRONCLAD_MAX_THREAT_DIST := 6  # buff is pointless with nobody near
const GENERIC_UTILITY := 4.0     # unknown/future effects: small nonzero value

# --- Positioning ---
const KITE_BONUS_PER_DIST := 0.4 # ranged: prefer farther cells inside range
const MELEE_STICK_PER_DIST := 0.05
const DANGER_WEIGHT := 1.2       # per enemy that could reach the cell next turn
const MOVE_TIEBREAK := 0.05      # per point of movement cost (prefer less moving)


# MARK: - Entry point (called by TurnManager)
func take_turn(actor: Actor, tm: Node) -> void:
	if actor == null or tm == null or actor.is_dead:
		return
	if not tm._can_actor_act(actor):
		return

	if not is_instance_valid(actor.taunt_source) or actor.taunt_source.is_dead:
		actor.taunt_source = null

	var plan := choose_plan(actor, tm)
	if plan.is_empty():
		return
	print("🤖 %s план: %s (score %.1f)" % [actor.name, _describe(plan), plan.score])

	# 1. Move phase.
	var origin := _cell(tm, actor)
	if plan.move_cell != origin:
		await tm._try_move_actor_direct(actor, plan.move_cell)
		# Overwatch reaction during the move may have killed us.
		if not is_instance_valid(actor) or actor.is_dead:
			return

	# 2. Attack phase: skill OR basic attack OR nothing.
	if plan.skill != null:
		var target: Actor = plan.target
		if target != null and (not is_instance_valid(target) or target.is_dead):
			return
		if not actor.can_use_skill(plan.skill):
			return
		await tm.execute_skill_for_ai(actor, plan.skill, target, plan.dest_cell)
	elif plan.target != null:
		var t: Actor = plan.target
		if (is_instance_valid(t) and not t.is_dead and tm._can_actor_attack(actor)
				and tm._is_cell_in_attack_pattern(_cell(tm, actor), _cell(tm, t), actor)):
			print("🤖 %s атакует %s" % [actor.name, t.name])
			await tm._resolve_attack(actor, t)


# MARK: - Planning (pure decision logic — unit-testable without execution)
const Board = preload("res://Scripts/ai_board.gd")
const VICTORY := 100000.0

var completed_depth := 0
var _deadline_usec := 0
var _branch_candidates := 5

func choose_plan(actor: Actor, tm: Node) -> Dictionary:
	var config: AIConfig = tm.player_ai_config if actor.is_friendly else tm.enemy_ai_config
	if config == null:
		config = AIConfig.new()
	completed_depth = 0
	_deadline_usec = 0
	if config.adaptive_search:
		_deadline_usec = Time.get_ticks_usec() + maxi(1, config.time_limit_ms) * 1000
	_branch_candidates = maxi(3, config.branch_candidates)
	var plans := _candidates(actor, tm, maxi(3, config.root_candidates))
	if plans.is_empty():
		return {}
	if plans.size() == 1:
		return plans[0]

	# Keep the first heuristic choice if even depth one runs out of time.
	var best := plans[0]
	var boards: Array[Board] = []
	var parent := tm
	for depth in range(1, maxi(1, config.search_depth) + 1):
		if _out_of_time():
			break
		var board := Board.new(parent)
		boards.append(board)
		parent = board.tm
		if not config.adaptive_search and depth < config.search_depth:
			continue
		var result := _search_root(boards, plans, actor, tm)
		if result.is_empty():
			break
		best = result
		completed_depth = depth
	for board in boards:
		board.tm.free()
	return best


func _out_of_time() -> bool:
	return _deadline_usec != 0 and Time.get_ticks_usec() >= _deadline_usec


func _search_root(boards: Array[Board], plans: Array[Dictionary], actor: Actor, tm: Node) -> Dictionary:
	var best := plans[0]
	var best_value := -INF
	for plan in plans:
		if _out_of_time():
			return {}
		boards[0].play(tm, actor, plan)
		# Prefer earlier gains when two lines reach similar final positions.
		var immediate := 0.12 * _evaluate(boards[0], actor.is_friendly)
		var value := immediate + _search(boards, 1, actor.is_friendly, best_value - immediate, INF)
		if _out_of_time():
			return {}
		if value > best_value:
			best_value = value
			best = plan
	best = best.duplicate()
	best.score = best_value
	return best


# Alpha-beta search follows initiative. Consecutive allies both maximize.
func _search(boards: Array[Board], depth: int, friendly: bool, alpha: float, beta: float) -> float:
	var state := boards[depth - 1]
	var allies := 0
	var foes := 0
	for unit in state.units:
		if unit.is_dead:
			continue
		if unit.is_friendly == friendly:
			allies += 1
		else:
			foes += 1
	if foes == 0:
		return VICTORY - depth
	if allies == 0:
		return -VICTORY + depth
	if depth == boards.size():
		return _evaluate(state, friendly)

	var actor := state.next_actor()
	var tm := state.tm
	tm.current_actor = actor
	tm._expire_overwatch_for(actor)
	actor.reset_turn_state()
	var maximize := actor.is_friendly == friendly
	var value := -INF if maximize else INF
	for plan in _candidates(actor, tm, _branch_candidates):
		if _out_of_time():
			return 0.0 # The root discards this entire iteration.
		boards[depth].play(tm, actor, plan)
		var result := _search(boards, depth + 1, friendly, alpha, beta)
		if maximize:
			value = maxf(value, result)
			alpha = maxf(alpha, value)
		else:
			value = minf(value, result)
			beta = minf(beta, value)
		if alpha >= beta:
			break
	return value


func _evaluate(state: Board, friendly: bool) -> float:
	var score := 0.0
	for unit in state.units:
		if unit.is_dead:
			continue
		var value := KILL_BONUS + unit.attack_damage * KILL_ATK_WEIGHT
		value += unit.current_health * W_HP + mini(unit.armor_base, unit.current_armor) * W_ARMOR
		value += maxf(unit.current_armor - unit.armor_base, 0) * 0.1
		# Status effects already influence simulated actions. Discount their
		# remaining potential so a late cast cannot outweigh a prevented hit.
		for status in unit.active_statuses:
			value -= 0.5 * _status_value(status, unit)
		score += value if unit.is_friendly == friendly else -value
	for watcher in state.tm.overwatch_watchers:
		var bonus: float = watcher.actor.attack_damage * OVERWATCH_FACTOR
		score += bonus if watcher.actor.is_friendly == friendly else -bonus
	return score


func _candidates(actor: Actor, tm: Node, limit: int) -> Array[Dictionary]:
	var opponents := _opponents(actor, tm)
	if opponents.is_empty():
		return []

	var origin := _cell(tm, actor)
	var hold := {"kind": "move", "skill": null, "target": null,
		"move_cell": origin, "dest_cell": INVALID_CELL, "score": -INF}
	if not tm._can_actor_act(actor):
		return [hold]
	if is_instance_valid(actor.taunt_source) and not actor.taunt_source.is_dead:
		return [_taunt_plan(actor, tm)]
	var positions: Array[Dictionary] = [{"cell": origin, "cost": 0}]
	if tm._can_actor_move(actor):
		var reach: Dictionary = tm._calculate_reachable_cells(origin, actor.get_effective_move_range())
		for c in reach:
			positions.append({"cell": c, "cost": reach[c]})

	var nearest := _nearest_actor(origin, opponents, tm)
	var nearest_cell := _cell(tm, nearest)
	var ranged := _pattern_max_range(actor.current_basic_attack_pattern) >= 2

	# Precompute per-cell danger and opponent reach once per plan.
	var opp_info: Array[Dictionary] = []
	for o in opponents:
		var oc := _cell(tm, o)
		opp_info.append({
			"actor": o, "cell": oc,
			"reach": o.get_effective_move_range() + _pattern_max_range(o.current_basic_attack_pattern),
		})
	var danger: Dictionary = {}
	for p in positions:
		danger[p.cell] = _danger_at(p.cell, actor, opp_info)

	var options: Array[Dictionary] = []

	# --- 1. Basic attack candidates ---
	if tm._can_actor_attack(actor):
		for p in positions:
			for o in opponents:
				var oc := _cell(tm, o)
				if not _pattern_covers(p.cell, oc, actor.current_basic_attack_pattern):
					continue
				var est := _estimate_damage(actor.attack_damage, 0.0, 1, o)
				var s: float = est.value + _kill_bonus(est, o)
				s += _position_score(p, oc, ranged, danger)
				_consider(options, {"kind": "attack", "skill": null, "target": o,
					"move_cell": p.cell, "dest_cell": INVALID_CELL, "score": s})

	# --- 2. Skill candidates ---
	if not actor.is_stunned and actor.class_data != null:
		for skill in actor.class_data.skills:
			if skill == null or skill.effects.is_empty() or not actor.can_use_skill(skill):
				continue
			if tm.is_move_style_skill(skill):
				# Move-style skills are evaluated from the CURRENT cell only:
				# get_valid_targets() validates occupancy against live positions,
				# and the actor still stands on its origin during planning.
				_consider(options, _plan_ironclad(actor, tm, skill, origin, nearest, opp_info, danger))
			elif not skill.requires_target:
				for p in positions:
					_consider(options, _plan_stance(actor, tm, skill, p, nearest_cell, ranged, danger, opponents))
			else:
				for p in positions:
					for o in opponents:
						var oc := _cell(tm, o)
						if not _skill_covers(skill, p.cell, oc):
							continue
						var s := _score_targeted(actor, tm, skill, p.cell, o, opponents)
						if s <= 0.0:
							continue
						s += _position_score(p, oc, ranged, danger)
						_consider(options, {"kind": "skill", "skill": skill, "target": o,
							"move_cell": p.cell, "dest_cell": INVALID_CELL, "score": s})

	# --- 3. Reposition or stay put, even if an attack is available ---
	var approach: Dictionary = {}
	for p in positions:
		var d := _manhattan(p.cell, nearest_cell)
		var s: float = -float(d) - MOVE_TIEBREAK * float(p.cost) - 0.5 * float(danger[p.cell])
		if approach.is_empty() or s > approach.score:
			approach = {"kind": "move", "skill": null, "target": null,
				"move_cell": p.cell, "dest_cell": INVALID_CELL, "score": s}
	# Reserve space for movement and holding. Give each action/target pair
	# a chance before filling spare slots with alternate firing positions.
	options.sort_custom(func(a, b): return a.score > b.score)
	var chosen: Array[Dictionary] = []
	var alternatives: Array[Dictionary] = []
	var seen := {}
	for option in options:
		var key := [option.skill, option.target]
		if seen.has(key):
			alternatives.append(option)
		else:
			seen[key] = true
			chosen.append(option)
	chosen.append_array(alternatives)
	if chosen.size() > limit - 2:
		chosen.resize(limit - 2)
	chosen.append(approach)
	if approach.move_cell != origin:
		chosen.append(hold)
	return chosen


# Taunt forces a chase and basic attack in both live and simulated turns.
func _taunt_plan(actor: Actor, tm: Node) -> Dictionary:
	var target: Actor = actor.taunt_source
	var ai_cell := _cell(tm, actor)
	var user_cell := _cell(tm, target)

	if not tm._is_cell_in_attack_pattern(ai_cell, user_cell, actor) and tm._can_actor_move(actor):
		var reach: Dictionary = tm._calculate_reachable_cells(ai_cell, actor.get_effective_move_range())
		var best_cell := ai_cell
		var best_score := -99999
		for cell in reach:
			var can_attack: bool = tm._is_cell_in_attack_pattern(cell, user_cell, actor)
			var dist := _manhattan(cell, user_cell)
			var score: int = (2000 - dist) if can_attack else -dist
			if score > best_score:
				best_score = score
				best_cell = cell
		ai_cell = best_cell

	var attacks: bool = tm._is_cell_in_attack_pattern(ai_cell, user_cell, actor) and tm._can_actor_attack(actor)
	return {"kind": "attack" if attacks else "move", "target": target if attacks else null,
		"skill": null, "move_cell": ai_cell, "dest_cell": INVALID_CELL, "score": 0.0}


# MARK: - Skill scoring
func _score_targeted(actor: Actor, tm: Node, skill: SkillData, from_cell: Vector2i, target: Actor, opponents: Array[Actor]) -> float:
	var total := 0.0
	var tc := _cell(tm, target)
	var base_atk: int = actor.class_data.attack_damage if actor.class_data else actor.attack_damage

	for effect in skill.effects:
		if effect is DamageEffect:
			var est := _estimate_damage(int(base_atk * effect.damage_multiplier), effect.armor_bypass_percent, effect.hit_count, target)
			total += est.value + _kill_bonus(est, target)
			if not est.kills and effect.applies_status != null:
				total += _status_value(effect.applies_status, target)
		elif effect is DamageAndSlowEffect:
			var est := _estimate_damage(int(base_atk * effect.damage_multiplier), 0.0, 1, target)
			total += est.value + _kill_bonus(est, target)
			if not est.kills:
				total += SLOW_PER_TURN * effect.slow_duration
		elif effect is DisarmEffect:
			var est := _estimate_damage(int(base_atk * effect.damage_multiplier), effect.armor_bypass_percent, 1, target)
			total += est.value + _kill_bonus(est, target)
			if not est.kills and effect.applies_status != null:
				total += DISARM_BASE + DISARM_PER_ATK * target.attack_damage
		elif effect is HookEffect:
			var est := _estimate_damage(int(base_atk * effect.damage_multiplier), 0.0, 1, target)
			total += est.value + _kill_bonus(est, target)
			if not est.kills:
				if effect.applies_status != null:
					total += _status_value(effect.applies_status, target)
				var immune: bool = target.class_data != null and target.class_data.immune_to_forced_movement
				if not immune and _has_open_adjacent(tm, from_cell):
					total += HOOK_FOCUS_BONUS
					if _pattern_min_range(target.current_basic_attack_pattern) >= 2:
						total += KITER_DENIAL_BONUS
		elif effect is ShieldBashEffect:
			var est := _estimate_damage(int(actor.attack_damage * effect.damage_multiplier), effect.armor_bypass_percent, 1, target)
			total += est.value + _kill_bonus(est, target)
			var immune: bool = target.class_data != null and target.class_data.immune_to_forced_movement
			if not est.kills and not immune:
				total += BASH_TEMPO
		elif effect is ThrustAndStanceEffect:
			# Mirror the effect: dominant axis toward the target, all opponents
			# on the line up to cast_range take the hit.
			var diff := tc - from_cell
			var dir := Vector2i(signi(diff.x), 0) if absi(diff.x) >= absi(diff.y) else Vector2i(0, signi(diff.y))
			var hits: Array[Actor] = []
			for i in range(1, skill.cast_range + 1):
				var line_cell := from_cell + dir * i
				for o in opponents:
					if o not in hits and _cell(tm, o) == line_cell:
						hits.append(o)
			if hits.is_empty():
				hits.append(target) # effect's fallback: primary target always hit
			var raw := int(actor.attack_damage * effect.damage_multiplier)
			for h in hits:
				var est := _estimate_damage(raw, effect.armor_bypass_percent, 1, h)
				total += est.value + _kill_bonus(est, h)
			total += effect.stance_attack_bonus * effect.stance_duration_turns * STANCE_ATK_WEIGHT + STANCE_SHAPE_BONUS
		elif effect is TauntEffect:
			var immune: bool = target.class_data != null and target.class_data.immune_to_forced_movement
			if not immune:
				var interesting := _manhattan(from_cell, tc) >= 2 or _pattern_min_range(target.current_basic_attack_pattern) >= 2
				total += (TAUNT_BASE + TAUNT_ATK_WEIGHT * target.attack_damage) if interesting else 1.0
		elif effect is SelfBuffEffect:
			total += effect.grants_temp_armor * W_ARMOR + effect.damage_reduction_percent * 10.0
		elif effect is ModifyBasicAttackEffect:
			total += STANCE_SHAPE_BONUS
		else:
			total += GENERIC_UTILITY # unknown/future effects stay usable
	return total


func _plan_stance(actor: Actor, tm: Node, skill: SkillData, p: Dictionary, nearest_cell: Vector2i, ranged: bool, danger: Dictionary, opponents: Array[Actor]) -> Dictionary:
	var s := 0.0
	var ow: OverwatchEffect = null
	for e in skill.effects:
		if e is OverwatchEffect:
			ow = e
			break
	if ow != null:
		if skill.attack_pattern == null:
			return {}
		var zone: Array[Vector2i] = []
		for offset in skill.attack_pattern.relative_cells:
			if offset != Vector2i.ZERO:
				zone.append(p.cell + offset)
		var threats := 0
		var sample: Actor = null
		var sample_dist := 999999
		for o in opponents:
			if o.get_effective_move_range() <= 0:
				continue # rooted/stunned units won't trigger the stance
			var oc := _cell(tm, o)
			var min_d := 999999
			for z in zone:
				min_d = mini(min_d, _manhattan(oc, z))
			if min_d <= o.get_effective_move_range():
				threats += 1
				var d := _manhattan(oc, p.cell)
				if d < sample_dist:
					sample_dist = d
					sample = o
		if threats == 0:
			return {}
		var est := _estimate_damage(int(actor.attack_damage * ow.damage_multiplier), ow.armor_bypass_percent, 1, sample)
		s = est.value * OVERWATCH_FACTOR + mini(threats, 3) * OVERWATCH_THREAT_BONUS
	else:
		s = GENERIC_UTILITY
	s += _position_score(p, nearest_cell, ranged, danger)
	return {"kind": "skill", "skill": skill, "target": null,
		"move_cell": p.cell, "dest_cell": INVALID_CELL, "score": s}


func _plan_ironclad(actor: Actor, tm: Node, skill: SkillData, origin: Vector2i, nearest: Actor, opp_info: Array[Dictionary], danger: Dictionary) -> Dictionary:
	if not actor.can_move():
		return {} # Root blocks ALL skill movement (GDD); same as the player flow
	var effect: IroncladAdvanceEffect = null
	for e in skill.effects:
		if e is IroncladAdvanceEffect:
			effect = e
			break
	if effect == null:
		return {}
	var nearest_cell := _cell(tm, nearest)
	var d0 := _manhattan(origin, nearest_cell)
	if d0 > IRONCLAD_MAX_THREAT_DIST:
		return {}

	var valid: Array[Vector2i] = effect.get_valid_targets(actor, origin, tm)
	var dest := origin
	var closing := 0
	for c in valid:
		var cl := d0 - _manhattan(c, nearest_cell)
		if cl > closing:
			closing = cl
			dest = c

	var incoming := 0
	for info in opp_info:
		if _manhattan(info.cell, origin) <= info.reach:
			incoming += (info.actor as Actor).attack_damage
	var s := minf(effect.armor_bonus, incoming) * IRONCLAD_ARMOR_WEIGHT + IRONCLAD_CLOSE_BONUS * closing
	if s <= 0.0:
		return {}
	s -= danger.get(origin, 0.0)
	return {"kind": "skill", "skill": skill, "target": null,
		"move_cell": origin, "dest_cell": dest, "score": s}


# MARK: - Damage estimation (exact take_damage() math)
func _estimate_damage(raw: int, bypass_percent: float, hits: int, target: Actor) -> Dictionary:
	var armor := target.current_armor
	var hp := target.current_health
	var value := 0.0
	for i in range(maxi(hits, 1)):
		var bypass_dmg := int(raw * bypass_percent)
		var shield_dmg := raw - bypass_dmg
		var absorbed := mini(armor, shield_dmg) if armor > 0 else 0
		armor -= absorbed
		var hp_dmg := (shield_dmg - absorbed) + bypass_dmg
		var effective := mini(hp, hp_dmg)
		hp -= effective
		value += absorbed * W_ARMOR + effective * W_HP
		if hp <= 0:
			break
	return {"value": value, "kills": hp <= 0}


func _kill_bonus(est: Dictionary, target: Actor) -> float:
	return KILL_BONUS + KILL_ATK_WEIGHT * target.attack_damage if est.kills else 0.0


func _status_value(status: StatusEffect, target: Actor) -> float:
	match status.type:
		StatusEffect.Type.ROOT:
			var move: int = target.class_data.move_range if target.class_data else 2
			return ROOT_BASE + ROOT_PER_MOVE * move
		StatusEffect.Type.DISARM:
			return DISARM_BASE + DISARM_PER_ATK * target.attack_damage
		StatusEffect.Type.STUN:
			return STUN_VALUE
		StatusEffect.Type.SLOW:
			return SLOW_PER_TURN * status.duration
		StatusEffect.Type.TAUNTED:
			return 2.0
	return 1.0


# MARK: - Positioning
func _position_score(p: Dictionary, target_cell: Vector2i, ranged: bool, danger: Dictionary) -> float:
	var d := _manhattan(p.cell, target_cell)
	var s: float = -MOVE_TIEBREAK * float(p.cost) - float(danger.get(p.cell, 0.0))
	if ranged:
		s += KITE_BONUS_PER_DIST * d
	else:
		s -= MELEE_STICK_PER_DIST * d
	return s


func _danger_at(cell: Vector2i, actor: Actor, opp_info: Array[Dictionary]) -> float:
	var threats := 0
	for info in opp_info:
		if _manhattan(info.cell, cell) <= info.reach:
			threats += 1
	var armor_frac := clampf(float(actor.current_armor) / 30.0, 0.0, 1.0)
	return threats * DANGER_WEIGHT * (1.0 - 0.6 * armor_frac)


# MARK: - Geometry / pattern helpers
func _cell(tm: Node, a: Actor) -> Vector2i:
	return tm.tile_map.local_to_map(tm.tile_map.to_local(a.global_position))


func _manhattan(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


func _opponents(actor: Actor, tm: Node) -> Array[Actor]:
	var pool: Array = tm.enemy_actors if actor.is_friendly else tm.friendly_actors
	var result: Array[Actor] = []
	for a in pool:
		if is_instance_valid(a) and not a.is_dead:
			result.append(a)
	return result


func _nearest_actor(from_cell: Vector2i, actors: Array[Actor], tm: Node) -> Actor:
	var best: Actor = null
	var best_d := 999999
	for a in actors:
		var d := _manhattan(from_cell, _cell(tm, a))
		if d < best_d:
			best_d = d
			best = a
	return best


func _pattern_covers(from_cell: Vector2i, target_cell: Vector2i, pattern: AttackPattern) -> bool:
	if pattern == null or pattern.relative_cells.is_empty():
		return _manhattan(from_cell, target_cell) <= 1
	for offset in pattern.relative_cells:
		if offset != Vector2i.ZERO and from_cell + offset == target_cell:
			return true
	return false


func _skill_covers(skill: SkillData, from_cell: Vector2i, target_cell: Vector2i) -> bool:
	var d := _manhattan(from_cell, target_cell)
	if d < skill.min_range or d > skill.cast_range:
		return false
	return _pattern_covers(from_cell, target_cell, skill.attack_pattern)


func _pattern_max_range(pattern: AttackPattern) -> int:
	if pattern == null:
		return 1
	var m := 0
	for o in pattern.relative_cells:
		m = maxi(m, absi(o.x) + absi(o.y))
	return maxi(m, 1)


func _pattern_min_range(pattern: AttackPattern) -> int:
	if pattern == null:
		return 1
	var m := 999999
	for o in pattern.relative_cells:
		if o != Vector2i.ZERO:
			m = mini(m, absi(o.x) + absi(o.y))
	return m if m != 999999 else 1


func _has_open_adjacent(tm: Node, cell: Vector2i) -> bool:
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var n: Vector2i = cell + d
		if not tm._is_cell_occupied(n) and tm._get_tile_cost(n) < 9999:
			return true
	return false


func _consider(options: Array[Dictionary], candidate: Dictionary) -> void:
	if not candidate.is_empty():
		options.append(candidate)


func _describe(plan: Dictionary) -> String:
	if plan.skill != null:
		var t := " → %s" % plan.target.name if plan.target != null else ""
		return "скилл '%s'%s из %s" % [plan.skill.display_name, t, plan.move_cell]
	if plan.target != null:
		return "атака %s из %s" % [plan.target.name, plan.move_cell]
	return "сближение → %s" % plan.move_cell

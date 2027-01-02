class_name BattleRules
extends RefCounted

const DamageCalculator = preload("res://Scripts/damage_calculator.gd")
const SLOW = preload("res://data/effects/slow_status.tres")
const Type = BattleEvent.Type
const Kind = BattleAction.Type
const Modifier = IroncladAdvanceEffect.StatModifier

var silent := false
var move_parents: Dictionary
var state: BattleState
var events: Array[BattleEvent] = []

func _init(battle: BattleState) -> void:
	state = battle

static func start(battle: BattleState) -> Array[BattleEvent]:
	var output: Array[BattleEvent] = []
	if battle.current_unit_id == 0 and battle.result == BattleState.Result.ONGOING:
		BattleTurns.begin(battle, output)
	return output

static func begin_attack(battle: BattleState) -> void:
	battle.current_phase = BattleState.Phase.ATTACK

## Returning to the starting cell preserves spent reactions and damage.
static func cancel_move(battle: BattleState) -> void:
	if battle.current_phase != BattleState.Phase.ATTACK or not battle.current_unit_id:
		return
	battle.units[battle.current_unit_id].cell = battle.turn_start_cell
	battle.current_phase = BattleState.Phase.MOVE

## Invalid actions produce no events and leave the input untouched.
## Standalone encounters own their turn clock and can defer the turn boundary.
static func apply(battle: BattleState, action: BattleAction, advance_turn := true) -> Array[BattleEvent]:
	var resolver := BattleRules.new(battle)
	if not resolver.is_legal(action):
		return []
	return resolver.apply_validated(action, advance_turn)

## Search only. The caller has already checked legality on this position.
func simulate(action: BattleAction) -> void:
	silent = true
	apply_validated(action)

func apply_validated(action: BattleAction, advance_turn := true) -> Array[BattleEvent]:
	var turn_ended := _resolve(action)
	if turn_ended and advance_turn:
		# Declining a retreat still completes the attack that opened it.
		var passed := action.type == Kind.END_TURN and state.current_phase != BattleState.Phase.RETREAT
		BattleTurns.finish(state, events, silent, passed)
	elif not advance_turn and events.any(func(event: BattleEvent): return event.type == Type.DEATH):
		BattleTurns.check_victory(state, events)
	return events

func is_legal(action: BattleAction) -> bool:
	if not action or action.actor_id != state.current_unit_id or state.result != BattleState.Result.ONGOING:
		return false
	var actor: UnitState = state.units.get(action.actor_id)
	if not actor or actor.is_dead:
		return false
	if action.type == Kind.END_TURN:
		return true
	if actor.is_stunned or not state.contains(actor.cell):
		return false
	if state.current_phase == BattleState.Phase.RETREAT:
		return action.type == Kind.MOVE and action.destination in BattleGrid.steps(state, actor)
	if action.type == Kind.MOVE:
		return state.current_phase == BattleState.Phase.MOVE and action.destination in BattleGrid.reachable(state, actor.cell, actor.move_range())
	var target: UnitState = state.units.get(action.target_id)
	var enemy := target != null and not target.is_dead and state.contains(target.cell) and target.is_friendly != actor.is_friendly
	if action.type == Kind.ATTACK:
		if action.target_type == BattleAction.TargetType.OBSTACLE:
			return not action.skill and not actor.is_disarmed and not actor.taunt_source_id \
				and BattleGrid.distance(action.destination - actor.cell) == 1 and state.is_breakable(action.destination)
		return enemy and not actor.is_disarmed and (not actor.taunt_source_id or actor.taunt_source_id == target.id) and BattleGrid.covers(actor, target.cell)
	var skill := action.skill
	if action.type != Kind.USE_SKILL or not skill or not actor.class_data or skill not in actor.class_data.skills:
		return false
	if not actor.can_use_skill(skill):
		return false
	if skill.effects.is_empty():
		return false
	var advance := false
	for effect in skill.effects:
		if effect is IroncladAdvanceEffect:
			advance = true
			# Holding position is an explicit no-destination cast, never a self-tile move.
			if actor.is_rooted:
				return false
			if action.destination != BattleAction.NO_CELL and action.destination not in BattleGrid.advance_cells(state, actor, effect):
				return false
		elif effect is OverwatchEffect:
			if not skill.attack_pattern:
				return false
		elif effect is SelfBuffEffect or effect is ModifyBasicAttackEffect:
			continue
		elif not skill.requires_target or not _supports_target(effect):
			return false
	if not advance and action.destination != BattleAction.NO_CELL:
		return false
	if not skill.requires_target:
		return action.target_id == 0
	if not target or target.is_dead or not BattleGrid.covers(actor, target.cell, skill):
		return false
	if actor.has_upgrade("Laquearius") and not enemy:
		return target.health > 5 and not target.is_rooted and not target.class_data.immune_to_forced_movement and rescue_cell(actor, target) != BattleAction.NO_CELL
	if actor.has_upgrade("Dimachaerus") and BattleGrid.distance(target.cell - actor.cell) > 1:
		return enemy and not actor.is_rooted and BattleGrid.open(state, landing(actor, target))
	return enemy

func landing(actor: UnitState, target: UnitState) -> Vector2i:
	return target.cell + BattleGrid.direction(actor.cell - target.cell)

func rescue_cell(actor: UnitState, target: UnitState) -> Vector2i:
	for step: Vector2i in BattleGrid.DIRECTIONS:
		var cell := target.cell + step
		if BattleGrid.distance(cell - actor.cell) == 1 and BattleGrid.open(state, cell):
			return cell
	return BattleAction.NO_CELL

func _supports_target(effect: SkillEffect) -> bool:
	return (effect is DamageEffect or effect is DisarmEffect or effect is DamageAndSlowEffect
		or effect is ThrustAndStanceEffect or effect is ShieldBashEffect or effect is TauntEffect
		or effect is HookEffect or effect is PullEffect or effect is KnockbackEffect)

## Resolve a validated action. Return whether the turn must advance.
func _resolve(action: BattleAction) -> bool:
	var actor := state.units[action.actor_id]
	var target: UnitState = state.units.get(action.target_id)
	match action.type:
		Kind.END_TURN:
			return true
		Kind.MOVE:
			if state.current_phase == BattleState.Phase.RETREAT:
				_move(actor, action.destination, &"retreat")
				return true
			_walk(actor, action.destination)
			begin_attack(state)
			return actor.is_dead
		Kind.ATTACK:
			if action.target_type == BattleAction.TargetType.OBSTACLE:
				state.break_obstacle(action.destination)
				if not silent:
					events.append(BattleEvent.new(Type.OBSTACLE_BROKEN, actor.id, 0, action.destination))
				return true
			var burn := marker("Burn") if actor.has_upgrade("Sagittarius") else null
			if not silent:
				var shot := BattleEvent.new(Type.ATTACK, actor.id, target.id)
				if burn:
					shot.animation = &"incendiary_arrow"
				events.append(shot)
			_hit(actor, target, actor.attack_damage(), 0.0, burn)
			return true
		Kind.USE_SKILL:
			state.touch(actor)
			var skill := action.skill
			if target and actor.has_upgrade("Dimachaerus") and BattleGrid.distance(target.cell - actor.cell) > 1:
				_move(actor, landing(actor, target), &"leap")
				if actor.is_dead:
					return true
			actor.skill_this_turn = true
			if not silent:
				var cast_event := BattleEvent.new(Type.SKILL, actor.id, action.target_id, action.destination, skill.display_name)
				cast_event.animation = skill.animation
				if target and actor.has_upgrade("Laquearius") and target.is_friendly == actor.is_friendly:
					cast_event.animation = &"allied_rescue"
				elif target and actor.has_upgrade("Thraex") and target.health * 2 <= target.max_health:
					cast_event.animation = &"execution"
				events.append(cast_event)
			for effect in skill.effects:
				if actor.is_dead:
					return true
				_effect(actor, target, action, effect)
			if not actor.is_dead and skill.cooldown > 0 and actor.stance_skill != skill:
				actor.cooldowns[skill.display_name] = skill.cooldown
				actor.skills_used_this_turn.append(skill.display_name)
			begin_attack(state)
			if actor.has_upgrade("Velites") and not actor.is_dead and not _team_defeated(target.is_friendly) and not BattleGrid.steps(state, actor).is_empty():
				state.current_phase = BattleState.Phase.RETREAT
				return false
			return actor.is_dead or skill.ends_attack_phase or (target != null and target.is_dead and _team_defeated(target.is_friendly))
	return false

func _team_defeated(friendly: bool) -> bool:
	for unit: UnitState in state.units.values():
		if unit.is_friendly == friendly and not unit.is_dead:
			return false
	return true

func marker(label: String) -> StatusEffect:
	var effect := StatusEffect.new()
	effect.type = StatusEffect.Type.BUFF
	effect.status_name = label
	return effect

func _react(unit: UnitState, clip: StringName = &"") -> void:
	state.touch(unit)
	unit.reaction_used = true
	if not silent:
		events.append(BattleEvent.new(Type.BUFF, unit.id, 0, unit.cell, ClassData.TRAINING[unit.class_data.display_name][0], clip))

func _step(unit: UnitState, dest: Vector2i, clip: StringName = &"") -> void:
	state.touch(unit)
	# The active unit's final tile is checked at turn end, after any retreat.
	if unit.id != state.current_unit_id and dest != unit.cell:
		unit.stationary_turns = 0
	unit.cell = dest
	if not silent:
		events.append(BattleEvent.new(Type.MOVED, unit.id, 0, dest, "", clip))

func _pursue(target: UnitState, source: UnitState) -> void:
	if not target.ready_reaction("Secutor") or source.is_dead:
		return
	var delta := source.cell - target.cell
	var distance := maxi(absi(delta.x), absi(delta.y))
	if distance < 2:
		return
	var best := BattleAction.NO_CELL
	var score := 999
	for cell: Vector2i in BattleGrid.steps(state, target):
		var offset := source.cell - cell
		if maxi(absi(offset.x), absi(offset.y)) < distance and offset.length_squared() < score:
			score = offset.length_squared()
			best = cell
	if best != BattleAction.NO_CELL:
		_react(target)
		_step(target, best, &"pursuit")

func _intercept(target: UnitState, cell: Vector2i) -> UnitState:
	for guard: UnitState in state.units.values():
		if guard.is_friendly == target.is_friendly and guard.ready_reaction("Murmillo") and BattleGrid.distance(guard.cell - cell) == 1:
			_react(guard, &"shield_wall")
			return guard
	return target

func _hit(source: UnitState, target: UnitState, raw: int, bypass := 0.0, status: StatusEffect = null, area := false) -> UnitState:
	if target.is_dead or source.is_dead:
		return null
	var delta := target.cell - source.cell
	var melee := BattleGrid.adjacent(delta)
	if melee and target.ready_reaction("Retiarius"):
		var can_step := BattleGrid.open(state, target.cell + delta)
		_react(target, &"" if can_step else &"evade")
		if can_step:
			_step(target, target.cell + delta, &"evade")
		return null
	if not area:
		target = _intercept(target, target.cell)
	var parry := melee and target.ready_reaction("Scissor")
	if parry:
		_react(target, &"parry")
		raw = maxi(0, raw - 5)
	_damage(source, target, raw, bypass, status)
	if parry and not target.is_dead:
		if not silent:
			events.append(BattleEvent.new(Type.ATTACK, target.id, source.id, target.cell, "", &"riposte"))
		_damage(target, source, int(target.attack_damage() * 0.5))
	_pursue(target, source)
	return target

func _damage(source: UnitState, target: UnitState, raw: int, bypass := 0.0, status: StatusEffect = null, direct := false) -> void:
	if target.is_dead:
		return
	var amount := raw if direct else int(raw * (1.0 - target.damage_reduction))
	var hit := DamageCalculator.calculate(amount, target.armor, bypass)
	if target.braced and not direct:
		hit.hp_damage = floori(hit.hp_damage * 0.7)
		hit.bypass = mini(hit.bypass, hit.hp_damage)
	state.touch(target)
	if hit.absorbed > 0 or hit.hp_damage > 0:
		# Reactions and burn break safety, but only active attacks build streaks.
		target.safe_attack = false
		target.unpunished_streak = 0
		if source.id == state.current_unit_id and source.is_friendly != target.is_friendly:
			state.touch(source)
			source.dealt_this_turn = true
			source.safe_attack = true
			target.hit_this_turn = true
	target.armor -= hit.absorbed
	var remaining := hit.absorbed
	for modifier in target.modifiers:
		if modifier.source_name == IroncladAdvanceEffect.BUFF_NAME:
			var spent := mini(modifier.value, remaining)
			modifier.value -= spent
			remaining -= spent
	var temporary := mini(target.temp_armor, remaining)
	target.temp_armor -= temporary
	target.armor_base = maxi(0, target.armor_base - (remaining - temporary))
	target.health = maxi(0, target.health - hit.hp_damage)
	if not silent:
		var event := BattleEvent.new(Type.DAMAGE, source.id, target.id)
		event.absorbed = hit.absorbed
		event.hp_damage = hit.hp_damage
		event.bypass = hit.bypass
		event.health_after = target.health
		event.armor_after = target.armor
		events.append(event)
	if target.health > 0:
		_status(source, target, status)
		return
	target.is_dead = true
	target.hit_this_turn = false
	state.turn_queue.erase(target.id)
	for watcher in state.overwatch_watchers.duplicate():
		if watcher.unit_id == target.id:
			state.overwatch_watchers.erase(watcher)
	for unit: UnitState in state.units.values():
		if unit.taunt_source_id == target.id:
			state.touch(unit)
			unit.taunt_source_id = 0
	if not silent:
		events.append(BattleEvent.new(Type.DEATH, target.id))

func _status(source: UnitState, target: UnitState, status: StatusEffect) -> void:
	if not status or target.is_dead:
		return
	state.touch(target)
	for existing in target.statuses.duplicate():
		if existing.status_name == status.status_name:
			target.statuses.erase(existing)
	target.statuses.append(status.duplicate())
	target.refresh_flags()
	if status.type == StatusEffect.Type.TAUNTED:
		target.taunt_source_id = source.id
	if not silent:
		var event := BattleEvent.new(Type.STATUS, source.id, target.id, target.cell, status.status_name)
		for active in target.statuses:
			event.statuses_after.append(active.duplicate())
		events.append(event)

func _walk(actor: UnitState, dest: Vector2i) -> void:
	var guards: Array[UnitState] = []
	for guard: UnitState in state.units.values():
		if guard.is_friendly != actor.is_friendly and guard.ready_reaction("Hoplomachus"):
			guards.append(guard)
	if not guards.is_empty():
		var path := BattleGrid.trace_path(move_parents, dest) if move_parents else BattleGrid.move_path(state, actor, dest)
		# A skill can travel farther than the normal movement budget.
		if path.is_empty():
			var step := BattleGrid.direction(dest - actor.cell)
			for i in range(1, BattleGrid.distance(dest - actor.cell) + 1):
				path.append(actor.cell + step * i)
		var prev := actor.cell
		for cell in path:
			for guard in guards:
				if guard.reaction_used or not BattleGrid.covers(guard, cell):
					continue
				if cell != dest and BattleGrid.covers(guard, prev):
					continue
				_react(guard)
				if actor.cell != cell:
					_step(actor, cell)
				if not silent:
					events.append(BattleEvent.new(Type.ATTACK, guard.id, actor.id))
				_damage(guard, actor, int(guard.attack_damage() * 0.5))
				if actor.is_dead:
					return
			prev = cell
	_move(actor, dest)

func _move(unit: UnitState, dest: Vector2i, clip: StringName = &"") -> void:
	if not state.contains(dest):
		return
	if not silent:
		events.append(BattleEvent.new(Type.MOVEMENT_STARTED, unit.id, 0, dest))
	var attackers: Array[UnitState] = []
	for watcher in state.overwatch_watchers.duplicate():
		var shooter: UnitState = state.units.get(watcher.unit_id)
		if not shooter or shooter.is_dead or shooter.is_friendly == unit.is_friendly:
			continue
		if not watcher.skill.attack_pattern or dest - shooter.cell not in watcher.skill.attack_pattern.relative_cells:
			continue
		var shot := watcher.effect as OverwatchEffect
		state.overwatch_watchers.erase(watcher)
		if not silent:
			events.append(BattleEvent.new(Type.OVERWATCH, shooter.id, unit.id))
		var recipient := _intercept(unit, dest)
		if recipient == unit:
			attackers.append(shooter)
		_damage(shooter, recipient, int(shooter.attack_damage() * shot.damage_multiplier), shot.armor_bypass_percent)
		if unit.is_dead:
			if not silent:
				events.append(BattleEvent.new(Type.MOVEMENT_CANCELLED, unit.id, 0, dest))
			return
	if unit.cell != dest:
		_step(unit, dest, clip)
	for shooter in attackers:
		_pursue(unit, shooter)

func _effect(actor: UnitState, target: UnitState, action: BattleAction, effect: SkillEffect) -> void:
	var base := actor.class_data.attack_damage
	if effect is OverwatchEffect:
		state.overwatch_watchers.append(BattleState.OverwatchState.new(actor.id, action.skill, effect))
	elif effect is IroncladAdvanceEffect:
		if action.destination != BattleAction.NO_CELL:
			_walk(actor, action.destination)
		if actor.is_dead:
			return
		for old in actor.modifiers.duplicate():
			if old.source_name == IroncladAdvanceEffect.BUFF_NAME:
				actor.modifiers.erase(old)
		var buff := Modifier.new()
		buff.source_name = IroncladAdvanceEffect.BUFF_NAME
		buff.value = effect.armor_bonus
		actor.modifiers.append(buff)
		actor.rebuild_armor()
	elif effect is SelfBuffEffect:
		actor.temp_armor += effect.grants_temp_armor
		actor.armor += effect.grants_temp_armor
		if effect.damage_reduction_percent > 0:
			actor.damage_reduction = effect.damage_reduction_percent
	elif effect is ModifyBasicAttackEffect:
		actor.pattern_override = effect.new_pattern
		actor.override_turns_remaining = effect.duration_turns
	elif not target or target.is_dead:
		return
	elif effect is ThrustAndStanceEffect:
		var step := BattleGrid.direction(target.cell - actor.cell)
		for i in range(1, action.skill.cast_range + 1):
			var cell := actor.cell + step * i
			if not state.contains(cell):
				break
			var other := BattleGrid.unit_at(state, cell)
			if other and other.is_friendly != actor.is_friendly:
				_hit(actor, other, roundi(actor.attack_damage() * effect.damage_multiplier), effect.armor_bypass_percent, null, true)
		if actor.is_dead:
			return
		actor.stance_skill = action.skill
		actor.pattern_override = effect.stance_pattern
		actor.override_turns_remaining = effect.stance_duration_turns
		actor.temp_attack_bonus = effect.stance_attack_bonus
		actor.attack_bonus_turns_remaining = effect.stance_duration_turns
		if not silent:
			var draw := BattleEvent.new(Type.STANCE, actor.id)
			draw.sword_drawn = true
			events.append(draw)
	else:
		if effect is DamageEffect:
			var execute := actor.has_upgrade("Thraex") and target.health * 2 <= target.max_health
			for i in effect.hit_count:
				if target.is_dead or actor.is_dead or (i > 0 and not BattleGrid.adjacent(target.cell - actor.cell)):
					break
				_hit(actor, target, int(base * (1.5 if execute else effect.damage_multiplier)), 1.0 if execute else effect.armor_bypass_percent, effect.applies_status)
		elif effect is DisarmEffect:
			if effect.damage_multiplier > 0:
				_hit(actor, target, int(base * effect.damage_multiplier), effect.armor_bypass_percent, effect.applies_status)
				return
			_status(actor, target, effect.applies_status)
		elif effect is DamageAndSlowEffect:
			var slow := SLOW.duplicate() as StatusEffect
			slow.duration = effect.slow_duration
			_hit(actor, target, int(base * effect.damage_multiplier), 0.0, slow)
		else:
			_displace(actor, target, effect)
		return
	if not silent:
		events.append(BattleEvent.new(Type.BUFF, actor.id, 0, actor.cell, action.skill.display_name))

func _displace(actor: UnitState, target: UnitState, effect: SkillEffect) -> void:
	var base := actor.class_data.attack_damage
	if effect is HookEffect and effect.damage_multiplier > 0:
		if actor.is_friendly == target.is_friendly:
			var dest := rescue_cell(actor, target)
			_damage(actor, target, 5, 1.0, marker("Adrenaline"), true)
			_move(target, dest, &"rescue_pull")
			return
		target = _hit(actor, target, int(base * effect.damage_multiplier), 0.0, effect.applies_status)
	elif effect is ShieldBashEffect:
		target = _hit(actor, target, int(actor.attack_damage() * effect.damage_multiplier), effect.armor_bypass_percent)
	if not target or target.is_dead or (target.class_data and target.class_data.immune_to_forced_movement):
		return
	if effect is TauntEffect:
		_status(actor, target, effect.taunt_status)
		if actor.has_upgrade("Provocator"):
			actor.braced = true
			if not silent:
				events.append(BattleEvent.new(Type.BUFF, actor.id, 0, actor.cell, "Braced", &"brace"))
	elif effect is HookEffect or effect is PullEffect:
		var best := BattleAction.NO_CELL
		var distance := 999999
		for step: Vector2i in BattleGrid.DIRECTIONS:
			var candidate := actor.cell + step
			var d := BattleGrid.distance(candidate - target.cell)
			if d < distance and BattleGrid.open(state, candidate):
				best = candidate
				distance = d
		if best != BattleAction.NO_CELL:
			_move(target, best, &"pull")
	elif effect is ShieldBashEffect or effect is KnockbackEffect:
		var steps: int = effect.knockback_distance if effect is ShieldBashEffect else effect.distance
		var step := BattleGrid.direction(target.cell - actor.cell)
		for i in range(1, steps + 1):
			if not BattleGrid.open(state, target.cell + step * i):
				if effect is KnockbackEffect:
					if effect.collision_damage_multiplier > 0:
						_damage(actor, target, int(base * effect.collision_damage_multiplier))
					_status(actor, target, effect.collision_status)
				return
		_move(target, target.cell + step * steps, &"knockback")

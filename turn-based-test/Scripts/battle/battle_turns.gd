class_name BattleTurns
extends RefCounted

const Modifier = IroncladAdvanceEffect.StatModifier

static func finish(state: BattleState, events: Array[BattleEvent]) -> void:
	var unit := state.units[state.current_unit_id]
	if not unit.is_dead:
		for key in unit.cooldowns.keys():
			if key not in unit.skills_used_this_turn:
				unit.cooldowns[key] -= 1
				if unit.cooldowns[key] <= 0:
					unit.cooldowns.erase(key)
		unit.skills_used_this_turn.clear()
		for status in unit.statuses.duplicate():
			status.duration -= 1
			if status.duration <= 0:
				if status.type == StatusEffect.Type.TAUNTED:
					unit.taunt_source_id = BattleState.NO_UNIT
				unit.statuses.erase(status)
		unit.refresh_flags()
		_expire(unit, Modifier.Expiry.END_OF_TURN)
	events.append(BattleEvent.new(BattleEvent.Type.TURN_ENDED, unit.id))
	state.current_unit_id = BattleState.NO_UNIT
	begin(state, events)

static func _expire(unit: UnitState, expiry: Modifier.Expiry) -> void:
	for modifier in unit.modifiers.duplicate():
		if modifier.expiry == expiry:
			unit.modifiers.erase(modifier)
			unit.rebuild_armor()

## Also collect survivors for initiative so beginning a turn only scans the roster once.
static func check_victory(state: BattleState, events: Array[BattleEvent], alive: Array[int] = []) -> bool:
	var friendly := false
	var enemy := false
	for unit: UnitState in state.units.values():
		if unit.is_dead:
			continue
		alive.append(unit.id)
		friendly = friendly or unit.is_friendly
		enemy = enemy or not unit.is_friendly
	if not friendly or not enemy:
		state.result = BattleState.Result.FRIENDLY_WIN if friendly else BattleState.Result.ENEMY_WIN
		state.turn_queue.clear()
		events.append(BattleEvent.new(BattleEvent.Type.GAME_OVER, 0))
		return true
	return false

static func begin(state: BattleState, events: Array[BattleEvent]) -> void:
	state.current_phase = BattleState.Phase.MOVE
	var alive: Array[int] = []
	if check_victory(state, events, alive):
		return
	while not state.turn_queue.is_empty() and state.turn_queue.front() not in alive:
		state.turn_queue.pop_front()
	if state.turn_queue.is_empty():
		state.round_number += 1
		for id in alive:
			state.units[id].reaction_used = false
		alive.sort_custom(func(a: int, b: int):
			var first := state.units[a].class_data
			var second := state.units[b].class_data
			var x := first.initiative if first else 0
			var y := second.initiative if second else 0
			return a < b if x == y else x > y)
		state.turn_queue = alive
	state.current_unit_id = state.turn_queue.pop_front()
	var actor := state.units[state.current_unit_id]
	state.turn_start_cell = actor.cell
	actor.braced = false
	for id in alive:
		if state.units[id].has_upgrade("Secutor"):
			state.units[id].reaction_used = false
	if actor.affected("Burn"):
		actor.statuses = actor.statuses.filter(func(s): return s.status_name != "Burn")
		var resolver := BattleRules.new(state)
		resolver._damage(actor, actor, 2, 1.0, null, true)
		events.append_array(resolver.events)
		if actor.is_dead:
			state.current_unit_id = 0
			begin(state, events)
			return
	for watcher in state.overwatch_watchers.duplicate():
		if watcher.unit_id == actor.id:
			state.overwatch_watchers.erase(watcher)
			actor.cooldowns[watcher.skill.display_name] = 1
	actor.remaining_counter_attacks = actor.class_data.max_counter_attacks if actor.class_data else 0
	actor.damage_reduction = 0.0
	actor.armor = maxi(0, actor.armor - actor.temp_armor)
	actor.temp_armor = 0
	_expire(actor, Modifier.Expiry.START_OF_NEXT_TURN)
	actor.override_turns_remaining = maxi(0, actor.override_turns_remaining - 1)
	if actor.override_turns_remaining == 0:
		actor.pattern_override = null
	actor.attack_bonus_turns_remaining = maxi(0, actor.attack_bonus_turns_remaining - 1)
	if actor.attack_bonus_turns_remaining == 0:
		actor.temp_attack_bonus = 0
	events.append(BattleEvent.new(BattleEvent.Type.TURN_STARTED, actor.id))

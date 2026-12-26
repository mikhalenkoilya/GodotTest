extends RefCounted

# One reusable, off-tree board per depth. Only terrain and immutable definitions
# are shared with live combat. A branch always starts by restoring its parent.
class Fighter extends Actor:
	var board: Node

	func move_to(destination: Vector2) -> void:
		board.resolve_overwatch_reactions(self, destination)
		if not is_dead:
			global_position = destination

	func restore(source: Actor) -> void:
		class_data = source.class_data
		attack_pattern = source.attack_pattern
		is_friendly = source.is_friendly
		global_position = source.global_position
		is_dead = source.is_dead
		current_health = source.current_health
		current_armor = source.current_armor
		armor_base = source.armor_base
		stat_modifiers.assign(source.stat_modifiers)
		remaining_counter_attacks = source.remaining_counter_attacks
		current_cooldowns = source.current_cooldowns.duplicate()
		skills_used_this_turn.assign(source.skills_used_this_turn)
		active_statuses.clear()
		for status in source.active_statuses:
			active_statuses.append(status.duplicate())
		is_stunned = source.is_stunned
		is_disarmed = source.is_disarmed
		is_rooted = source.is_rooted
		temp_attack_bonus = source.temp_attack_bonus
		temp_armor = source.temp_armor
		damage_reduction = source.damage_reduction
		_basic_attack_pattern_override = source._basic_attack_pattern_override
		_override_turns_remaining = source._override_turns_remaining
		_attack_bonus_turns_remaining = source._attack_bonus_turns_remaining

var tm: Node
var units: Array[Actor] = []
var copies := {}

func _init(parent: Node) -> void:
	tm = parent.get_script().new()
	tm.tile_map = parent.tile_map
	for original in parent.friendly_actors + parent.enemy_actors:
		var fighter := Fighter.new()
		fighter.is_friendly = original.is_friendly
		fighter.board = tm
		tm.add_child(fighter)
		units.append(fighter)
		copies[original] = fighter
		if original.is_friendly:
			tm.friendly_actors.append(fighter)
		else:
			tm.enemy_actors.append(fighter)

func play(parent: Node, actor: Actor, plan: Dictionary) -> void:
	for original in copies:
		var copy: Fighter = copies[original]
		copy.restore(original)
		copy.taunt_source = copies.get(original.taunt_source) if is_instance_valid(original.taunt_source) else null
	tm.turn_queue.clear()
	for queued in parent.turn_queue:
		if queued != actor and copies.has(queued) and not queued.is_dead:
			tm.turn_queue.append(copies[queued])
	tm.overwatch_watchers.clear()
	for watcher in parent.overwatch_watchers:
		var entry: Dictionary = watcher.duplicate()
		entry.actor = copies[watcher.actor]
		tm.overwatch_watchers.append(entry)

	var active: Fighter = copies[actor]
	tm.current_actor = active
	var target: Actor = copies.get(plan.target)
	if plan.move_cell != tm.tile_map.local_to_map(tm.tile_map.to_local(active.global_position)):
		tm._try_move_actor_direct(active, plan.move_cell)
	if not active.is_dead:
		if plan.skill != null:
			var skill: SkillData = plan.skill
			# Ironclad consumes destination metadata on the skill itself.
			if tm.is_move_style_skill(skill):
				skill = skill.duplicate()
			tm.execute_skill_for_ai(active, skill, target, plan.dest_cell)
		elif target != null:
			target.take_damage(active.attack_damage)
			if not target.is_dead and target.has_method("can_counter_attack") and target.can_counter_attack():
				target.remaining_counter_attacks -= 1
				active.take_damage(target.attack_damage)
	if not active.is_dead:
		active.reduce_cooldowns()
		active.update_status_effects()
	for watcher in tm.overwatch_watchers.duplicate():
		if watcher.actor.is_dead:
			tm.overwatch_watchers.erase(watcher)

func next_actor() -> Actor:
	while not tm.turn_queue.is_empty():
		var queued: Actor = tm.turn_queue.pop_front()
		if not queued.is_dead:
			return queued
	tm._build_turn_queue()
	return tm.turn_queue.pop_front()

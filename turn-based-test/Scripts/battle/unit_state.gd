class_name UnitState
extends RefCounted

## Mutable combat data for one unit. Class, skill and pattern definitions
## are shared read-only. IDs start at 1 and are scoped to a single battle.
var reaction_used := false
var braced := false

func has_upgrade(role: String) -> bool:
	return class_data != null and class_data.trained and class_data.display_name == role

func ready_reaction(role: String) -> bool:
	if reaction_used or is_dead or is_stunned or not has_upgrade(role):
		return false
	if role in ["Retiarius", "Secutor"]:
		return not is_rooted
	return not is_disarmed

func affected(label: String) -> bool:
	for status in statuses:
		if status.status_name == label:
			return true
	return false

var id: int
var is_friendly: bool
var cell: Vector2i
## Consecutive passes on the same tile, saturated at the AI penalty cap.
var stationary_turns := 0
# Completed turns plus pending facts for multi-action turns and reactions.
const STREAK_CAP := 4
const SAFE_CAP := 6
var focus_streak := 0
var damage_streak := 0
var unpunished_streak := 0
var safe_attack := false
var hit_this_turn := false
var dealt_this_turn := false
var skill_this_turn := false
var class_data: ClassData
var attack_pattern: AttackPattern
var health: int
var armor: int
var armor_base: int
var is_dead: bool
var remaining_counter_attacks: int
var cooldowns: Dictionary
## While the sword is drawn, the thrust is locked but its cooldown hasn't begun.
var stance_skill: SkillData
var skills_used_this_turn: Array[String]
var statuses: Array[StatusEffect]
var taunt_source_id: int
var is_stunned: bool
var is_rooted: bool
var is_disarmed: bool
var temp_armor: int
var damage_reduction: float
var temp_attack_bonus: int
var attack_bonus_turns_remaining: int
var pattern_override: AttackPattern
var override_turns_remaining: int
var modifiers: Array[IroncladAdvanceEffect.StatModifier]

var max_health: int:
	get: return class_data.max_hp if class_data else 100
var max_armor: int:
	get: return class_data.max_armor if class_data else 0

func can_use_skill(skill: SkillData) -> bool:
	return (skill != null and skill != stance_skill and not is_dead and not is_stunned and not taunt_source_id
		and not (is_disarmed and skill.blocked_by_disarm) and cooldowns.get(skill.display_name, 0) <= 0)

func attack_damage() -> int:
	return (class_data.attack_damage if class_data else 10) + temp_attack_bonus

func basic_pattern() -> AttackPattern:
	if pattern_override and override_turns_remaining > 0:
		return pattern_override
	if attack_pattern:
		return attack_pattern
	return class_data.attack_pattern if class_data else null

func move_range() -> int:
	if is_rooted or is_stunned or not class_data:
		return 0
	var budget := class_data.move_range + int(affected("Adrenaline"))
	for status in statuses:
		if status.type == StatusEffect.Type.SLOW:
			budget -= 1
	return maxi(budget, 0)

func refresh_flags() -> void:
	is_stunned = false
	is_disarmed = false
	is_rooted = false
	for status in statuses:
		match status.type:
			StatusEffect.Type.STUN: is_stunned = true
			StatusEffect.Type.ROOT: is_rooted = true
			StatusEffect.Type.DISARM: is_disarmed = true

func rebuild_armor() -> void:
	armor = armor_base + temp_armor
	for modifier in modifiers:
		armor += modifier.value

func clone() -> UnitState:
	var copy := UnitState.new()
	copy_into(copy)
	return copy

## Keep existing card and bar bindings while refreshing a detached view.
func copy_into(copy: UnitState) -> void:
	copy.id = id
	copy.reaction_used = reaction_used
	copy.braced = braced
	copy.is_friendly = is_friendly
	copy.cell = cell
	copy.stationary_turns = stationary_turns
	copy.focus_streak = focus_streak
	copy.damage_streak = damage_streak
	copy.unpunished_streak = unpunished_streak
	copy.safe_attack = safe_attack
	copy.hit_this_turn = hit_this_turn
	copy.dealt_this_turn = dealt_this_turn
	copy.skill_this_turn = skill_this_turn
	copy.class_data = class_data
	copy.attack_pattern = attack_pattern
	copy.health = health
	copy.armor = armor
	copy.armor_base = armor_base
	copy.is_dead = is_dead
	copy.remaining_counter_attacks = remaining_counter_attacks
	copy.taunt_source_id = taunt_source_id
	copy.is_stunned = is_stunned
	copy.is_rooted = is_rooted
	copy.is_disarmed = is_disarmed
	copy.temp_armor = temp_armor
	copy.damage_reduction = damage_reduction
	copy.temp_attack_bonus = temp_attack_bonus
	copy.attack_bonus_turns_remaining = attack_bonus_turns_remaining
	copy.pattern_override = pattern_override
	copy.stance_skill = stance_skill
	copy.override_turns_remaining = override_turns_remaining
	copy.copy_effects(cooldowns, skills_used_this_turn, statuses, modifiers)

func copy_effects(source_cooldowns: Dictionary, used: Array[String],
		active: Array[StatusEffect], buffs: Array[IroncladAdvanceEffect.StatModifier]) -> void:
	cooldowns = source_cooldowns.duplicate()
	skills_used_this_turn = used.duplicate()
	statuses = []
	for status in active:
		statuses.append(status.duplicate())
	modifiers = []
	for buff in buffs:
		var modifier := IroncladAdvanceEffect.StatModifier.new()
		modifier.source_name = buff.source_name
		modifier.stat = buff.stat
		modifier.value = buff.value
		modifier.expiry = buff.expiry
		modifiers.append(modifier)

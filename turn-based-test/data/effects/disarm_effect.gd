class_name DisarmEffect
extends SkillEffect

@export var damage_multiplier: float = 0.75
@export var armor_bypass_percent: float = 0.0
@export var applies_status: StatusEffect = null

func execute(attacker: Actor, target: Actor, skill_data: SkillData, turn_manager: Node) -> void:
	if not is_instance_valid(attacker) or not is_instance_valid(target) or target.is_dead:
		return

	if damage_multiplier > 0.0:
		var atk = attacker.class_data.attack_damage if attacker.class_data else attacker.attack_damage
		var raw_damage = int(atk * damage_multiplier)
		await target.take_damage(raw_damage, armor_bypass_percent, null)
		if not is_instance_valid(target) or target.is_dead:
			return

	if applies_status != null:
		target.apply_status_effect(applies_status)

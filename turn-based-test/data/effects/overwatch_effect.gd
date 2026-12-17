class_name OverwatchEffect
extends SkillEffect

# Sagittarius "Overwatch": enters a watchful stance, dealing 1.0x ATK physical damage
# to the first enemy that moves, is pulled, or knocked back into range. The target
# completes their movement/action if they survive.
# Cooldown: 2 turns if shot fired, 1 turn if no enemy moves through the zone

@export var damage_multiplier: float = 1.0
@export var armor_bypass_percent: float = 0.0 # Physical damage, no bypass

func execute(attacker: Actor, target: Actor, skill_data: SkillData, turn_manager: Node) -> void:
	if not attacker or not target or target.is_dead:
		return

	# Deal 1.0x ATK physical damage
	var atk: int = attacker.attack_damage
	var raw_damage: int = int(atk * damage_multiplier)
	
	await target.take_damage(raw_damage, armor_bypass_percent, null)

	if target.is_dead:
		print("🏹 %s Overwatch shot kills %s!" % [attacker.name, target.name])
		return

	# Target survives - allow them to complete their movement/action
	print("🏹 %s Overwatch shot hits %s for %d damage — target continues moving/acting!" % [attacker.name, target.name, raw_damage])
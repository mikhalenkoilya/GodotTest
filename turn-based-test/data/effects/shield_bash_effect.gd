class_name ShieldBashEffect
extends SkillEffect

# Hoplomachus "Shield Bash": bashes an adjacent target for 0.8x ATK physical
# damage, then knocks it back 1 tile directly away from the attacker. If the
# destination is blocked (wall or another actor) the target holds its ground.

@export var damage_multiplier: float = 0.8
@export var armor_bypass_percent: float = 0.0 # Physical damage, no bypass
@export var knockback_distance: int = 1

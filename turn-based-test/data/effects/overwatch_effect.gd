class_name OverwatchEffect
extends SkillEffect

# Sagittarius "Overwatch": watchful stance. Fires at the first enemy that
# starts moving / is pushed / is pulled into the watch zone. 1.0x ATK physical.
# Target completes its movement if it survives. CD 2 if fired, 1 if expired.

@export var damage_multiplier: float = 1.0
@export var armor_bypass_percent: float = 0.0 # Physical damage, no bypass

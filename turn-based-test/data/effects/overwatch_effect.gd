class_name OverwatchEffect
extends SkillEffect

# Sagittarius "Overwatch": watchful stance. Fires at the first enemy that
# starts moving / is pushed / is pulled into the watch zone. 1.0x ATK physical.
# Target completes its movement if it survives. CD 2 if fired, 1 if expired.

@export var damage_multiplier: float = 1.0
@export var armor_bypass_percent: float = 0.0 # Physical damage, no bypass

func execute(attacker: Actor, _target: Actor, skill_data: SkillData, turn_manager: Node) -> void:
	if not attacker or attacker.is_dead or turn_manager == null: return
	if turn_manager.has_method("add_overwatch_watcher"):
		turn_manager.add_overwatch_watcher(attacker, skill_data, self)

func react(watcher: Actor, mover: Actor, _turn_manager: Node) -> void:
	if not is_instance_valid(watcher) or watcher.is_dead: return
	if not is_instance_valid(mover) or mover.is_dead: return
	var raw_damage := int(watcher.attack_damage * damage_multiplier)
	if watcher.is_inside_tree():
		print("🏹 %s Overwatch fires at %s for %d damage!" % [watcher.name, mover.name, raw_damage])
	await mover.take_damage(raw_damage, armor_bypass_percent, null)
	if watcher.is_inside_tree():
		if mover.is_dead:
			print("🏹 Overwatch shot kills %s — movement cancelled." % mover.name)
		else:
			print("🏹 %s survives and completes the movement." % mover.name)

extends Resource
class_name IroncladAdvanceEffect

func execute(attacker: Actor, target: Actor, skill: SkillData, turn_manager: Node) -> void:
    print("🛡️ %s uses Ironclad Advance!" % attacker.name)
    
    # 1. Apply the Temp Armor buff (actor.gd already clears this on next turn reset!)
    attacker.temp_armor += 15
    print("🛡️ %s gained +15 Temp Armor. Total Armor: %d" % [attacker.name, attacker.current_armor + attacker.temp_armor])
    
    # 2. The TurnManager will handle ending the attack phase automatically 
    # because the skill execution finishes.

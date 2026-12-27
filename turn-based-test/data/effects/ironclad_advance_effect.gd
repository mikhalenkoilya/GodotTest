class_name IroncladAdvanceEffect
extends SkillEffect

@export var armor_bonus: int = 15                    # Flat +Armor modifier
@export var move_distance: int = 2                   # Cross size (max arm length in tiles)
@export var cross_pattern: AttackPattern = preload("res://data/AttackShapes/cross_2.tres")
@export var ends_attack_phase: bool = true           # Consumes the actor's action when executed

const BUFF_NAME := "Ironclad"

class StatModifier:
	enum Stat { ARMOR }
	enum Expiry { START_OF_NEXT_TURN, END_OF_TURN, MANUAL }

	var source_name: String = ""
	var stat: Stat = Stat.ARMOR
	var value: int = 0
	var expiry: Expiry = Expiry.START_OF_NEXT_TURN

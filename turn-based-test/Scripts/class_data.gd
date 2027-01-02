class_name ClassData
extends Resource

var trained: bool = false:
	get:
		return trained or tier2
## Tier II includes Tier I. The existing campaign currently awards Tier I only.
@export var tier2 := false
const TRAINING := {
	"Thraex": ["Predator's Instinct", "Sica Cut at half HP or below deals 1.5× ATK and ignores armor."],
	"Sagittarius": ["Incendiary Arrows", "Basic hits burn for 2 HP at the start of the target's next turn."],
	"Laquearius": ["Allied Rescue", "Hook pulls an ally one tile for 5 HP and grants +1 Move next turn."],
	"Velites": ["Hit & Run", "After Pinning Javelin, step one tile in any direction or skip."],
	"Provocator": ["Braced Stance", "Taunt reduces incoming HP damage by 30% until your next turn."],
	"Dimachaerus": ["Acrobatic Assault", "Flurry leaps up to two tiles in a straight line. Landing must be clear."],
	"Hoplomachus": ["Spear Wall", "Once per round, strike an enemy entering or stopping in reach for 0.5× ATK. Uses Cross 2 with the spear and Square 1 with the sword."],
	"Scissor": ["Hard Parry", "Once per round, block 5 melee damage and counter for 0.5× ATK."],
	"Retiarius": ["Evasive Maneuver", "Dodge one melee hit per round and retreat one tile if possible."],
	"Murmillo": ["Shield Wall", "Intercept one hit per round for an orthogonally adjacent ally."],
	"Secutor": ["Relentless Pursuit", "Step toward a distant attacker once per enemy turn."],
}

func with_training() -> ClassData:
	var unit := duplicate() as ClassData
	unit.trained = display_name in TRAINING
	return unit

# Only set on the individual fighter's campaign copy.
var injury_description := ""

@export var display_name: String = "Gladiator"
enum TacticalRole { FRONTLINE, BACKLINE }
@export var tactical_role := TacticalRole.FRONTLINE
@export var max_hp: int = 25
@export var attack_damage: int = 10
@export var move_range: int = 2
@export var initiative: int = 15
@export var max_armor: int = 10 # Physical shield
@export var max_counter_attacks: int = 1 # Ответные атаки за раунд

@export var attack_pattern: AttackPattern # шаблон атаки

@export var sprite_texture: Texture2D
@export var selection_art: Texture2D
@export var sprite_frames: SpriteFrames
## Same layout as the sprite atlas. Black leaves the source pixel unchanged.
@export var team_mask: Texture2D
@export var sword_frames: SpriteFrames
@export var sword_team_mask: Texture2D

@export var skills: Array[SkillData] = []

@export var passive_armor_bypass: float = 0.0 

@export var immune_to_forced_movement: bool = false 

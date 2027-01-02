class_name BattleEvent
extends RefCounted
# Values immediately after this hit, even for multi-hit attacks.
var health_after: int
var armor_after: int
var statuses_after: Array[StatusEffect]
enum Type {
	ATTACK, SKILL, MOVEMENT_STARTED, MOVED, MOVEMENT_CANCELLED, OVERWATCH,
	DAMAGE, STATUS, BUFF, DEATH, TURN_ENDED, TURN_STARTED, GAME_OVER, STANCE,
	OBSTACLE_BROKEN
}

var sword_drawn := false

var type: Type
var actor_id: int
var target_id: int
var cell: Vector2i
var name: String
var animation: StringName = &""
var absorbed: int
var hp_damage: int
var bypass: int

func _init(kind: Type, actor: int, target := 0, destination := Vector2i.ZERO, label := "", clip: StringName = &"") -> void:
	type = kind
	actor_id = actor
	target_id = target
	cell = destination
	name = label
	animation = clip

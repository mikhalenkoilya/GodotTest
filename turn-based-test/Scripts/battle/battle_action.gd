class_name BattleAction
extends RefCounted

enum Type { MOVE, ATTACK, USE_SKILL, END_TURN }
const NO_CELL := Vector2i(-99999, -99999)

var type: Type
var actor_id: int
var target_id: int
var destination: Vector2i
var skill: SkillData

func _init(kind: Type, actor: int, target := 0, cell := NO_CELL, definition: SkillData = null) -> void:
	type = kind
	actor_id = actor
	target_id = target
	destination = cell
	skill = definition

static func move(actor: int, cell: Vector2i) -> BattleAction:
	return BattleAction.new(Type.MOVE, actor, 0, cell)

static func attack(actor: int, target: int) -> BattleAction:
	return BattleAction.new(Type.ATTACK, actor, target)

static func cast(actor: int, definition: SkillData, target := 0, cell := NO_CELL) -> BattleAction:
	return BattleAction.new(Type.USE_SKILL, actor, target, cell, definition)

static func end_turn(actor: int) -> BattleAction:
	return BattleAction.new(Type.END_TURN, actor)

class_name DamagePopup
extends RefCounted

const HP_COLOR := Color(1.0, 0.35, 0.3)
const ARMOR_COLOR := Color(0.55, 0.7, 0.95)
const BYPASS_COLOR := Color(1.0, 0.65, 0.2)

static func spawn_hp(tree: SceneTree, world_pos: Vector2, amount: int) -> void:
	FloatingText.spawn(tree, world_pos, "-%d" % amount, HP_COLOR, 20)

static func spawn_armor(tree: SceneTree, world_pos: Vector2, amount: int) -> void:
	FloatingText.spawn(tree, world_pos, "-%d" % amount, ARMOR_COLOR, 16)

static func spawn_bypass(tree: SceneTree, world_pos: Vector2, amount: int) -> void:
	FloatingText.spawn(tree, world_pos, "PIERCE %d" % amount, BYPASS_COLOR, 13)

static func spawn_heal(tree: SceneTree, world_pos: Vector2, amount: int) -> void:
	FloatingText.spawn(tree, world_pos, "+%d" % amount, Color(0.55, 0.82, 0.45), 18)

class_name ShieldBashEffect
extends SkillEffect

# Hoplomachus "Shield Bash": bashes an adjacent target for 0.8x ATK physical
# damage, then knocks it back 1 tile directly away from the attacker. If the
# destination is blocked (wall or another actor) the target simply holds its
# ground — a shield has no momentum to crush a body against the wall, so no
# collision damage is dealt (unlike Murmillo's charge knockback).

@export var damage_multiplier: float = 0.8
@export var armor_bypass_percent: float = 0.0 # Physical damage, no bypass
@export var knockback_distance: int = 1

func execute(attacker: Actor, target: Actor, skill_data: SkillData, turn_manager: Node) -> void:
	if not attacker or not target or target.is_dead:
		return

	# 1. The bash itself — await so hit/death animations resolve before movement.
	# Use the Actor's dynamic attack_damage property so temporary ATK buffs
	# (e.g. Phalanx Thrust stance +2) are included.
	var atk: int = attacker.attack_damage
	var raw_damage: int = int(atk * damage_multiplier)
	await target.take_damage(raw_damage, armor_bypass_percent, null)

	if target.is_dead:
		return

	# 2. Knockback: push 1 tile straight along the attacker -> target axis.
	if turn_manager == null or target.class_data and target.class_data.immune_to_forced_movement:
		return

	var tile_map: TileMapLayer = turn_manager.get("tile_map")
	if tile_map == null:
		return

	var actor_cell := tile_map.local_to_map(tile_map.to_local(attacker.global_position))
	var target_cell := tile_map.local_to_map(tile_map.to_local(target.global_position))

	# Dominant-axis direction keeps the push aligned to the grid even when the
	# two actors are not perfectly in line (e.g. diagonal nudges).
	var diff := target_cell - actor_cell
	var direction := Vector2i.ZERO
	if diff != Vector2i.ZERO:
		if abs(diff.x) >= abs(diff.y):
			direction = Vector2i(signi(diff.x), 0)
		else:
			direction = Vector2i(0, signi(diff.y))

	if direction == Vector2i.ZERO:
		return

	var destination_cell := target_cell + direction * knockback_distance

	var blocked := false
	if turn_manager.has_method("_get_actor_at_cell"):
		blocked = turn_manager._get_actor_at_cell(destination_cell) != null
	if not blocked and turn_manager.has_method("_is_wall_at_cell"):
		blocked = turn_manager._is_wall_at_cell(destination_cell)

	if blocked:
		print("🛡️ %s shield-bashes %s for %d damage — knockback blocked!" % [attacker.name, target.name, raw_damage])
		return

	print("🛡️ %s shield-bashes %s for %d damage and knocks them back!" % [attacker.name, target.name, raw_damage])
	var destination_pos: Vector2 = turn_manager.tile_map.map_to_local(destination_cell)
	await target.move_to(destination_pos)

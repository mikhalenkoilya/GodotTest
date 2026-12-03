class_name ThrustAndStanceEffect
extends SkillEffect

# Hoplomachus "Phalanx Thrust": pierces every enemy along a straight 2-tile
# line for 1.2x ATK physical damage each, then enters a braced spear stance:
# starting on the caster's NEXT turn their basic attack shape becomes Square 1
# (including diagonals) and they gain +2 ATK for 2 turns.

@export var damage_multiplier: float = 1.2
@export var armor_bypass_percent: float = 0.0 # Physical damage, no bypass
@export var stance_pattern: AttackPattern # square_1.tres
@export var stance_duration_turns: int = 2
@export var stance_attack_bonus: int = 2

func execute(attacker: Actor, target: Actor, skill_data: SkillData, turn_manager: Node) -> void:
	if not attacker or attacker.is_dead:
		return

	var hit_cells: Array[Vector2i] = []
	var hit_targets: Array[Actor] = []

	# 1. Resolve the piercing line: every enemy inside the skill's shape is hit,
	# not just the clicked primary target. The shape is oriented so "straight
	# forward" points along the axis toward the primary target (dominant-axis
	# approximation, matching TurnManager._oriented_offset).
	if turn_manager != null and skill_data != null and skill_data.attack_pattern != null:
		var tile_map: TileMapLayer = turn_manager.get("tile_map")
		var enemies: Array = turn_manager.get("enemy_actors") if turn_manager.get("enemy_actors") != null else []

		if tile_map != null:
			var origin_cell := tile_map.local_to_map(tile_map.to_local(attacker.global_position))
			var deltas: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]

			if target != null and is_instance_valid(target) and not target.is_dead:
				var t_cell := tile_map.local_to_map(tile_map.to_local(target.global_position))
				var dx := t_cell.x - origin_cell.x
				var dy := t_cell.y - origin_cell.y
				deltas.sort_custom(func(a, b):
					var sa = maxi(abs(a.x * dx + a.y * dy), abs(a.x * dy - a.y * dx))
					var sb = maxi(abs(b.x * dx + b.y * dy), abs(b.x * dy - b.y * dx))
					return sa > sb
				)

			for offset in skill_data.attack_pattern.relative_cells:
				if offset == Vector2i.ZERO:
					continue
				var max_dist := maxi(abs(offset.x), abs(offset.y))
				var dir := Vector2i(signi(offset.x), signi(offset.y))
				for delta in deltas:
					var rotated := Vector2i(delta.x * dir.x, delta.y * dir.y) * max_dist
					var cell := origin_cell + rotated
					if cell in hit_cells:
						continue
					hit_cells.append(cell)

					var cell_target: Actor = null
					for e in enemies:
						if is_instance_valid(e) and not e.is_dead:
							if cell == tile_map.local_to_map(tile_map.to_local(e.global_position)):
								cell_target = e
								break

					if cell_target != null and cell_target not in hit_targets:
						hit_targets.append(cell_target)
	# Fallback (unit tests / no grid available): only the primary target is hit.
	if hit_targets.is_empty() and target != null and not target.is_dead:
		hit_targets.append(target)

	var atk: int = attacker.class_data.attack_damage if attacker.class_data else attacker.attack_damage
	var raw_damage: int = int(atk * damage_multiplier)

	print("🔱 %s uses Phalanx Thrust! Piercing %d target(s) for %d damage each." % [attacker.name, hit_targets.size(), raw_damage])

	for hit_target in hit_targets:
		if not is_instance_valid(hit_target) or hit_target.is_dead:
			continue
		await hit_target.take_damage(raw_damage, armor_bypass_percent, null)

	# 2. Braced stance: takes effect from the caster's next turn onwards.
	attacker._basic_attack_pattern_override = stance_pattern
	attacker._override_turns_remaining = stance_duration_turns
	attacker.temp_attack_bonus = stance_attack_bonus
	attacker._attack_bonus_turns_remaining = stance_duration_turns

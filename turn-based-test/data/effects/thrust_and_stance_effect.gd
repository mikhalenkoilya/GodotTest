class_name ThrustAndStanceEffect
extends SkillEffect

@export var damage_multiplier: float = 1.2
@export var armor_bypass_percent: float = 0.0
@export var stance_pattern: AttackPattern
@export var stance_duration_turns: int = 2
@export var stance_attack_bonus: int = 2

func execute(attacker: Actor, target: Actor, skill_data: SkillData, turn_manager: Node) -> void:
	if not attacker or attacker.is_dead:
		return

	var hit_cells: Array[Vector2i] = []
	var hit_targets: Array[Actor] = []

	if turn_manager != null and skill_data != null and skill_data.attack_pattern != null:
		var tile_map: TileMapLayer = turn_manager.get("tile_map")
		var enemies: Array = turn_manager.get("enemy_actors") if turn_manager.get("enemy_actors") != null else []

		if tile_map != null:
			var origin_cell := tile_map.local_to_map(tile_map.to_local(attacker.global_position))
			
			# Determine dominant direction to the clicked target
			var dir_x := 0
			var dir_y := -1 # Default to UP
			if target != null and is_instance_valid(target) and not target.is_dead:
				var t_cell := tile_map.local_to_map(tile_map.to_local(target.global_position))
				var dx := t_cell.x - origin_cell.x
				var dy := t_cell.y - origin_cell.y
				if dx != 0 or dy != 0:
					if abs(dx) >= abs(dy):
						dir_x = signi(dx)
					else:
						dir_y = signi(dy)

			print("🎯 Phalanx Thrust Direction: dir_x=%d, dir_y=%d" % [dir_x, dir_y])

			# Filter the cross_2 shape to only include the 2 cells on the chosen axis
			for offset in skill_data.attack_pattern.relative_cells:
				if offset == Vector2i.ZERO:
					continue
				
				var is_aligned := false
				if dir_x != 0 and offset.y == 0:
					is_aligned = true
				elif dir_y != 0 and offset.x == 0:
					is_aligned = true
				
				if is_aligned:
					var dist := maxi(abs(offset.x), abs(offset.y))
					var rotated := Vector2i(dir_x, dir_y) * dist
					var cell := origin_cell + rotated
					if cell not in hit_cells:
						hit_cells.append(cell)
						print("📍 Added hit cell: ", cell)

			# Find actors in the calculated hit cells
			for cell in hit_cells:
				for e in enemies:
					if is_instance_valid(e) and not e.is_dead:
						if cell == tile_map.local_to_map(tile_map.to_local(e.global_position)):
							if e not in hit_targets:
								hit_targets.append(e)
								print("👤 Found enemy in cell ", cell, ": ", e.name)
							break

	# Fallback if no enemies were found in the line (e.g., clicked empty highlighted cell)
	if hit_targets.is_empty() and target != null and not target.is_dead:
		hit_targets.append(target)
		print("⚠️ Fallback: hitting primary target only: ", target.name)

	var raw_damage: int = int(attacker.attack_damage * damage_multiplier)
	print("🔱 %s uses Phalanx Thrust! Piercing %d target(s) for %d damage each." % [attacker.name, hit_targets.size(), raw_damage])

	for hit_target in hit_targets:
		if not is_instance_valid(hit_target) or hit_target.is_dead:
			continue
		await hit_target.take_damage(raw_damage, armor_bypass_percent, null)

	# 2. Braced stance: takes effect from the caster's next turn onwards.
	print("🛡️ Applying Phalanx Stance: +", stance_attack_bonus, " ATK for ", stance_duration_turns, " turns.")
	attacker._basic_attack_pattern_override = stance_pattern
	attacker._override_turns_remaining = stance_duration_turns
	attacker.temp_attack_bonus = stance_attack_bonus
	attacker._attack_bonus_turns_remaining = stance_duration_turns
	
	print("✅ Stance applied. Override turns: ", attacker._override_turns_remaining, ", Temp ATK: ", attacker.temp_attack_bonus)

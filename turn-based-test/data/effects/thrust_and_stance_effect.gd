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

	if turn_manager != null and skill_data != null:
		var tile_map: TileMapLayer = turn_manager.get("tile_map")
				# ✅ Faction-aware target pool: the OPPOSING team relative to the
		# attacker. AI-controlled Hoplomachus must hit player units, never
		# its own allies (previously hardcoded to enemy_actors).
		var pool = turn_manager.get("enemy_actors") if attacker.is_friendly else turn_manager.get("friendly_actors")
		var enemies: Array = pool if pool != null else []

		if tile_map != null:
			var origin_cell := tile_map.local_to_map(tile_map.to_local(attacker.global_position))

			# 1. Determine the dominant direction vector based on the CLICKED TARGET
			var dir_x := 0
			var dir_y := -1 # Default Up
			
			if target != null and is_instance_valid(target):
				var t_cell := tile_map.local_to_map(tile_map.to_local(target.global_position))
				var dx := t_cell.x - origin_cell.x
				var dy := t_cell.y - origin_cell.y
				
				# If clicking empty space or self, keep default or try to find nearest enemy? 
				# For now, assume valid click on enemy within range.
				if dx != 0 or dy != 0:
					if abs(dx) >= abs(dy):
						dir_x = signi(dx)
						dir_y = 0
					else:
						dir_x = 0
						dir_y = signi(dy)

			if attacker.is_inside_tree():
				print("🎯 Phalanx Thrust Direction: dir_x=%d, dir_y=%d" % [dir_x, dir_y])

			# 2. Generate ALL cells along this line up to cast_range
			# This ensures that even if you click Cell 1, Cell 2 is still calculated as part of the area.
			var max_dist := skill_data.cast_range
			for i in range(1, max_dist + 1):
				var cell := origin_cell + Vector2i(dir_x, dir_y) * i
				hit_cells.append(cell)
				if attacker.is_inside_tree():
					print("📍 Added potential hit cell at dist ", i, ": ", cell)

			# 3. Find actors in these cells
			for cell in hit_cells:
				for e in enemies:
					if is_instance_valid(e) and not e.is_dead:
						var e_cell := tile_map.local_to_map(tile_map.to_local(e.global_position))
						if cell == e_cell:
							if e not in hit_targets:
								hit_targets.append(e)
								if attacker.is_inside_tree():
									print("👤 Found enemy in cell ", cell, ": ", e.name)
							break
			
			# Fallback safety: If no enemies found in the line but target was clicked, ensure target is hit
			if hit_targets.is_empty() and target != null and is_instance_valid(target) and not target.is_dead:
				hit_targets.append(target)
				if attacker.is_inside_tree():
					print("⚠️ Fallback: Hitting primary target directly.")

			# 4. Apply Damage
			var raw_damage: int = int(attacker.attack_damage * damage_multiplier)
			if attacker.is_inside_tree():
				print("🔱 %s uses Phalanx Thrust! Piercing %d target(s) for %d damage each." % [attacker.name, hit_targets.size(), raw_damage])

			for hit_target in hit_targets:
				if not is_instance_valid(hit_target) or hit_target.is_dead:
					continue
				await hit_target.take_damage(raw_damage, armor_bypass_percent, null)

	# 5. Apply Stance Buff (Unchanged)
	if attacker.is_inside_tree():
		print("🛡️ Applying Phalanx Stance: +", stance_attack_bonus, " ATK for ", stance_duration_turns, " turns.")
	attacker._basic_attack_pattern_override = stance_pattern
	attacker._override_turns_remaining = stance_duration_turns
	attacker.temp_attack_bonus = stance_attack_bonus
	attacker._attack_bonus_turns_remaining = stance_duration_turns
	if attacker.is_inside_tree():
		print("✅ Stance applied. Override turns: ", attacker._override_turns_remaining, ", Temp ATK: ", attacker.temp_attack_bonus)

class_name HookEffect
extends SkillEffect

@export var damage_multiplier: float = 0.5
@export var applies_status: StatusEffect = null # ⚠️ MUST BE EMPTY IN INSPECTOR TO PREVENT ROOT

func execute(attacker: Actor, target: Actor, skill_data: SkillData, turn_manager: Node) -> void:
	if not is_instance_valid(target) or target.is_dead:
		if attacker.is_inside_tree():
			print("❌ Hook failed: Target is null or dead")
		return

	# 1. Deal damage
	if damage_multiplier > 0.0:
		var raw_damage = int(attacker.class_data.attack_damage * damage_multiplier)
		if attacker.is_inside_tree():
			print("🪝 Hook dealing %d damage to %s" % [raw_damage, target.name])
		await target.take_damage(raw_damage, 0.0, applies_status)
		if not is_instance_valid(target) or target.is_dead:
			if attacker.is_inside_tree():
				print("❌ Hook failed: Target died from damage")
			return

	# 2. Check forced movement immunity
	if target.class_data.immune_to_forced_movement:
		if attacker.is_inside_tree():
			print("⚠️ Hook failed: %s is immune to forced movement" % target.name)
		return

	# 3. Calculate grid positions
	var actor_cell = turn_manager.tile_map.local_to_map(turn_manager.tile_map.to_local(attacker.global_position))
	var target_cell = turn_manager.tile_map.local_to_map(turn_manager.tile_map.to_local(target.global_position))
	
	var adjacent_cells = [
		actor_cell + Vector2i(1, 0),
		actor_cell + Vector2i(-1, 0),
		actor_cell + Vector2i(0, 1),
		actor_cell + Vector2i(0, -1)
	]
	
	var destination_cell = Vector2i(-1, -1)
	var min_dist = 999999
	
	for cell in adjacent_cells:
		if not _is_cell_open(turn_manager, cell):
			if attacker.is_inside_tree():
				print("  ⏭️ Cell %s rejected (occupied or unwalkable)" % cell)
			continue
			
		var dist = abs(cell.x - target_cell.x) + abs(cell.y - target_cell.y)
		if dist < min_dist:
			min_dist = dist
			destination_cell = cell

	if destination_cell == Vector2i(-1, -1):
		if attacker.is_inside_tree():
			print("⚠️ Hook pull blocked: No adjacent open cells available around attacker at %s" % actor_cell)
		return

	if attacker.is_inside_tree():
		print("✅ Hook pulling %s to adjacent cell %s" % [target.name, destination_cell])

	# 4. Execute the forced movement
	if turn_manager.has_method("_try_move_actor_direct"):
		var success = await turn_manager._try_move_actor_direct(target, destination_cell)
		if not success:
			if attacker.is_inside_tree():
				print("❌ _try_move_actor_direct returned false for cell %s" % destination_cell)
	else:
		if attacker.is_inside_tree():
			print("⚠️ TurnManager missing _try_move_actor_direct, falling back to direct move_to")
		var target_pos = turn_manager.tile_map.to_global(turn_manager.tile_map.map_to_local(destination_cell))
		await target.move_to(target_pos)

# Helper: Matches TurnManager's exact walkability logic
func _is_cell_open(turn_manager: Node, cell: Vector2i) -> bool:
	# 1. Must not be occupied by another actor
	if turn_manager._is_cell_occupied(cell):
		return false
	
	# 2. Must be walkable. 
	# We rely on TurnManager's _get_tile_cost, which safely returns 1 (walkable) 
	# even if tile_data is null, preventing false rejections.
	return turn_manager._get_tile_cost(cell) < 9999

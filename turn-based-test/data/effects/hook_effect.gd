class_name HookEffect
extends SkillEffect

@export var damage_multiplier: float = 0.5
@export var applies_status: StatusEffect = null

func execute(attacker: Actor, target: Actor, skill_data: SkillData, turn_manager: Node) -> void:
	if not target or target.is_dead:
		return

	# 1. Deal damage first (even if the pull is resisted/blocked).
	if damage_multiplier > 0.0:
		var raw_damage = int(attacker.class_data.attack_damage * damage_multiplier)
		await target.take_damage(raw_damage, 0.0, applies_status)
		if target.is_dead:
			return

	# 2. Forced movement: respect immunity flags only.
	# NOTE: Root must NOT block the pull — Hook itself roots the target before
	# dragging it, and forced movement bypasses Root by design.
	if target.class_data.immune_to_forced_movement:
		return

	# 3. Pull the target onto the *closest* open (not closed/blocked) tile
	# adjacent to the attacker.
	var actor_cell = turn_manager.tile_map.local_to_map(turn_manager.tile_map.to_local(attacker.global_position))
	var target_cell = turn_manager.tile_map.local_to_map(turn_manager.tile_map.to_local(target.global_position))

	var adjacent_cells = [
		actor_cell + Vector2i(1, 0),
		actor_cell + Vector2i(-1, 0),
		actor_cell + Vector2i(0, 1),
		actor_cell + Vector2i(0, -1),
	]

	var destination_cell = Vector2i(-1, -1)
	var min_dist = 999999

	for cell in adjacent_cells:
		if not _is_cell_open(turn_manager, cell):
			continue

		# Calculate distance to target's original position to find the closest cell
		var dist = abs(cell.x - target_cell.x) + abs(cell.y - target_cell.y)
		if dist < min_dist:
			min_dist = dist
			destination_cell = cell

	if destination_cell == Vector2i(-1, -1):
		return # fully surrounded by closed cells: the hook catches but cannot drag

	# GDD: The pull is forced movement — move the enemy even if it is rooted.
	# TurnManager._try_move_actor_direct() only rejects occupied/unwalkable
	# cells and bypasses the rooted restriction that gates normal movement.
	if turn_manager.has_method("_try_move_actor_direct"):
		await turn_manager._try_move_actor_direct(target, destination_cell)
	else:
		var target_pos = turn_manager.tile_map.to_global(turn_manager.tile_map.map_to_local(destination_cell))
		await target.move_to(target_pos)

# A cell is "open" only if it actually has a terrain tile that can be stood on:
# no other actor occupies it and its tile is passable (move_cost > 0). Cells
# with no TileMapLayer data at all are considered closed for forced movement.
func _is_cell_open(turn_manager: Node, cell: Vector2i) -> bool:
	if turn_manager._is_cell_occupied(cell):
		return false
	var tile_data = turn_manager.tile_map.get_cell_tile_data(cell)
	if tile_data == null:
		return false
	return turn_manager._get_tile_cost(cell) < 9999

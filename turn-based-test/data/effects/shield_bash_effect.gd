class_name ShieldBashEffect
extends SkillEffect

# Hoplomachus "Shield Bash": bashes an adjacent target for 0.8x ATK physical
# damage, then knocks it back 1 tile directly away from the attacker. If the
# destination is blocked (wall or another actor) the target holds its ground.

@export var damage_multiplier: float = 0.8
@export var armor_bypass_percent: float = 0.0 # Physical damage, no bypass
@export var knockback_distance: int = 1

func execute(attacker: Actor, target: Actor, _skill_data: SkillData, turn_manager: Node) -> void:
	if not is_instance_valid(attacker) or not is_instance_valid(target) or target.is_dead:
		return

	# 1. The bash itself — await so hit/death animations resolve before movement.
	var atk: int = attacker.attack_damage
	var raw_damage: int = int(atk * damage_multiplier)
	await target.take_damage(raw_damage, armor_bypass_percent, null)

	if not is_instance_valid(target) or target.is_dead:
		return

	# 2. Knockback: push 1 tile straight along the attacker -> target axis.
	if turn_manager == null or (target.class_data and target.class_data.immune_to_forced_movement):
		return

	var tile_map: TileMapLayer = turn_manager.get("tile_map")
	if tile_map == null:
		return

	var actor_cell := tile_map.local_to_map(tile_map.to_local(attacker.global_position))
	var target_cell := tile_map.local_to_map(tile_map.to_local(target.global_position))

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

	# ✅ FIX 1: передаём второй аргумент — список всех актёров (любой блокирует клетку)
	var blocked := false
	if turn_manager.has_method("_get_actor_at_cell"):
		var all_actors: Array[Actor] = turn_manager.get("friendly_actors") + turn_manager.get("enemy_actors")
		blocked = turn_manager._get_actor_at_cell(destination_cell, all_actors) != null
	# ✅ FIX 2: стены проверяем через существующий _get_tile_cost (стена = 9999)
	if not blocked and turn_manager.has_method("_get_tile_cost"):
		blocked = turn_manager._get_tile_cost(destination_cell) >= 9999

	if blocked:
		if attacker.is_inside_tree():
			print("🛡️ %s shield-bashes %s for %d damage — knockback blocked!" % [attacker.name, target.name, raw_damage])
		return

	if attacker.is_inside_tree():
		print("🛡️ %s shield-bashes %s for %d damage and knocks them back!" % [attacker.name, target.name, raw_damage])
	# ✅ FIX 3: move_to() ждёт глобальные координаты
	var destination_pos: Vector2 = tile_map.to_global(tile_map.map_to_local(destination_cell))
	await target.move_to(destination_pos)

class_name IroncladAdvanceEffect
extends SkillEffect

# ==============================================================================
# IRONCLAD ADVANCE — active skill (reposition + self-buff). NO damage, NO
# collision/impact effects with enemies. Pure movement + defensive buff.
#
#   • Targeting shape: CROSS, size 2 (plus shape, up to 8 tiles around the
#     caster). Reuses the existing shape system: the pre-made pattern resource
#     res://data/AttackShapes/cross_2.tres is the range template — its
#     relative_cells define the arms and max_range_heuristic defines the arm
#     length (size = 2). No new shape system was invented.
#   • Target validation: IDENTICAL rules to the movement phase — tiles must be
#     walkable (_get_tile_cost < 9999) and unoccupied (_is_cell_occupied). If a
#     tile along an arm is blocked, every tile beyond it in that arm is invalid
#     (no passing through units or obstacles). Enemies matter only as blockers.
#   • Highlighting: EXACTLY the move-phase highlight (same overlay atlas coords
#     / color used by TurnManager._highlight_available_moves), NOT the
#     attack-style highlight.
#   • Execution: straight-line move along the chosen cross arm to the selected
#     tile via the existing tween/movement system (Actor.move_to), then apply
#     the "Ironclad" buff to self.
#
# ASSUMPTIONS (per spec):
#   1. The buff does NOT stack. Re-casting while Ironclad is active REFRESHES
#      the duration (remove-then-add), expiring at the start of the caster's
#      next turn after the most recent cast.
#   2. Buff state lives on the Actor instance (stat modifier list), so if the
#      unit dies and is freed, cleanup is automatic — no orphaned modifiers.
#   3. The caster's own tile is never a valid target (cross excludes center).
# ==============================================================================

@export var armor_bonus: int = 15                    # Flat +Armor modifier
@export var move_distance: int = 2                   # Cross size (max arm length in tiles)
@export var cross_pattern: AttackPattern = preload("res://data/AttackShapes/cross_2.tres")
@export var ends_attack_phase: bool = true           # Consumes the actor's action when executed

const BUFF_NAME := "Ironclad"


# MARK: - Valid targets (cross-2 shape + move-phase validation)
# Returns the destination cells the caster may advance to. Used by TurnManager
# for move-phase-style highlighting AND click validation, so what is highlighted
# is exactly what can be clicked.
func get_valid_targets(caster: Actor, origin_cell: Vector2i, turn_manager: Node) -> Array[Vector2i]:
	var targets: Array[Vector2i] = []
	if caster == null or turn_manager == null:
		return targets
	if not caster.can_move():  # rooted/stunned → cannot reposition
		return targets

	# Arm directions come from the CROSS pattern itself (relative_cells), so we
	# reuse the existing shape system instead of hardcoding a new one.
	# Fallback: the four cardinal directions.
	var dirs: Array[Vector2i] = []
	if cross_pattern != null and not cross_pattern.relative_cells.is_empty():
		for offset in cross_pattern.relative_cells:
			if offset == Vector2i.ZERO:
				continue  # the caster's own tile is NEVER a valid target
			var d := Vector2i(signi(offset.x), signi(offset.y))
			if d not in dirs:
				dirs.append(d)
	else:
		dirs = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]

	# Walk each arm outward; stop at the first blocked tile so nothing beyond it
	# in that arm is reachable (strict move-phase blocking rules).
	for d in dirs:
		for step in range(1, move_distance + 1):
			var cell := origin_cell + d * step
			if not _is_cell_open(turn_manager, cell):
				break
			targets.append(cell)
	return targets


# MARK: - Move-phase-style highlighting (reuses the existing move overlay)
func highlight_targets(cells: Array[Vector2i], turn_manager: Node) -> void:
	var grid_layer: TileMapLayer = turn_manager.get("grid_layer")
	if grid_layer == null:
		return
	var source_id: int = turn_manager._get_valid_source_id()
	const MOVE_HIGHLIGHT_ATLAS_COORDS := Vector2i(0, 0)  # == TurnManager.HIGHLIGHT_ATLAS_COORDS
	for cell in cells:
		grid_layer.set_cell(cell, source_id, MOVE_HIGHLIGHT_ATLAS_COORDS)
		if cell not in turn_manager.highlighted_cells:
			turn_manager.highlighted_cells.append(cell)


# MARK: - Execution (straight-line move along the chosen arm, then self-buff)
# Standard data-driven flow: runs during Phase.ATTACK, where `target` is the
# Actor standing on the clicked highlighted tile. For the direct-tile flow
# (clicking an empty highlighted destination), the caller stores the cell in
# skill_data metadata "ironclad_destination" before invoking execute() — see
# INTEGRATION NOTES. With neither, the caster holds position and buffs only.
func execute(attacker: Actor, target: Actor, skill_data: SkillData, turn_manager: Node) -> void:
	if attacker == null or attacker.is_dead or turn_manager == null:
		return

	var tile_map: TileMapLayer = turn_manager.get("tile_map")
	if tile_map == null:
		push_warning("IroncladAdvanceEffect: TurnManager has no tile_map reference.")
		return

	if attacker.is_inside_tree():
		print("🛡️ %s uses Ironclad Advance!" % attacker.name)

	# --- 1. Movement ---------------------------------------------------------
	var origin_cell := tile_map.local_to_map(tile_map.to_local(attacker.global_position))
	var dest_cell: Vector2i = origin_cell

	# Destination priority: clicked actor's cell > explicit destination cell > hold.
	if target != null and is_instance_valid(target) and not target.is_dead:
		dest_cell = tile_map.local_to_map(tile_map.to_local(target.global_position))
	elif skill_data != null and skill_data.has_meta("ironclad_destination"):
		var explicit_dest: Variant = skill_data.get_meta("ironclad_destination")
		if explicit_dest is Vector2i:
			dest_cell = explicit_dest
		skill_data.remove_meta("ironclad_destination")  # consume; don't leak into next cast

	if dest_cell != origin_cell:
		var path := _line_path(origin_cell, dest_cell)
		# Validate: must lie on a straight cardinal cross-arm within reach, and
		# every tile along the way must be open (no passing through blockers).
		if not path.is_empty() and path.size() <= move_distance and _path_is_clear(turn_manager, path, attacker):
			var dest_global: Vector2 = tile_map.to_global(tile_map.map_to_local(dest_cell))
			await attacker.move_to(dest_global)  # existing tween system (walk anim included)
		else:
			if attacker.is_inside_tree():
				print("⚠️ %s cannot advance to %s — blocked or out of cross range. Buff applied in place." % [attacker.name, dest_cell])

	# --- 2. Self-buff: "Ironclad" (+Armor until START of the owner's next turn)
	apply_buff(attacker, turn_manager)


# MARK: - Buff application / removal (stat modifier, clean recalculation)
func apply_buff(owner: Actor, turn_manager: Node) -> void:
	# Non-stacking: strip any previous modifier first, then re-add. This refreshes
	# the duration without ever double-applying the +Armor (no stat drift).
	remove_buff(owner, turn_manager)

	var mod := StatModifier.new()
	mod.source_name = BUFF_NAME
	mod.stat = StatModifier.Stat.ARMOR
	mod.value = armor_bonus
	mod.expiry = StatModifier.Expiry.START_OF_NEXT_TURN
	owner.stat_modifiers.append(mod)

	recalc_armor(owner)
	if owner.is_inside_tree():
		_arm_expiry(owner, turn_manager)
		print("🛡️ %s gains '%s': +%d Armor until the start of their next turn (effective Armor: %d)." % [owner.name, BUFF_NAME, armor_bonus, owner.current_armor])


func remove_buff(owner: Actor, _turn_manager: Node = null) -> void:
	var had := false
	for i in range(owner.stat_modifiers.size() - 1, -1, -1):
		if owner.stat_modifiers[i].source_name == BUFF_NAME:
			owner.stat_modifiers.remove_at(i)
			had = true
	if had:
		recalc_armor(owner)  # base + remaining modifiers → exact restore, zero drift
		if owner.is_inside_tree():
			print("✅ '%s' expired on %s (effective Armor: %d)." % [BUFF_NAME, owner.name, owner.current_armor])


# ==============================================================================
# STATIC armor-modifier API — Actor.reset_turn_state() delegates here at the
# START of the owner's turn (Mechanism A). Keeping the math in one place means
# application, expiry, and manual removal all recalculate identically.
# ==============================================================================

# Removes every expired (START_OF_NEXT_TURN) ARMOR modifier and rebuilds
# current_armor from base + remaining modifiers. Returns true if anything was
# removed. Safe to call even when no buffs are active.
static func expire_turn_start_modifiers(actor: Actor) -> bool:
	var removed := false
	for i in range(actor.stat_modifiers.size() - 1, -1, -1):
		if actor.stat_modifiers[i].expiry == StatModifier.Expiry.START_OF_NEXT_TURN:
			if actor.is_inside_tree():
				print("✅ '%s' expired on %s." % [actor.stat_modifiers[i].source_name, actor.name])
			actor.stat_modifiers.remove_at(i)
			removed = true
	if removed:
		rebuild_armor(actor)
	return removed


# current_armor = armor_base (undamaged base, maintained by rebuild) + modifiers.
static func rebuild_armor(actor: Actor) -> void:
	var mods_sum := 0
	for mod in actor.stat_modifiers:
		if mod.stat == StatModifier.Stat.ARMOR:
			mods_sum += mod.value
	actor.current_armor = actor.armor_base + mods_sum


# Effective Armor = undamaged base value + all flat ARMOR modifiers.
# Base tracking invariant: Actor._ready() sets armor_base = max_armor and
# take_damage() only ever DECREASES armor_base (never current_armor directly),
# so current_armor is always exactly armor_base + Σ(modifiers) — removal can
# never leave permanent stat drift.
func recalc_armor(actor: Actor) -> void:
	var mods_sum := 0
	for mod in actor.stat_modifiers:
		if mod.stat == StatModifier.Stat.ARMOR:
			mods_sum += mod.value
	# ✅ FIX: effective armor is ALWAYS rebuilt from the pristine base + active
	# modifiers (same formula as rebuild_armor). The previous version derived
	# armor_base FROM current_armor, which made apply_buff a no-op (+0 instead
	# of +15) and caused a -15 armor drift when the buff expired.
	actor.current_armor = actor.armor_base + mods_sum


# Expiry wiring: the buff must die at the START of the owner's NEXT turn.
# Mechanism A (authoritative): Actor.reset_turn_state() — which
# TurnManager._advance_turn() already calls at the top of every turn for the
# actor whose turn begins — sweeps `stat_modifiers` and removes any modifier
# with expiry == START_OF_NEXT_TURN, then recalculates Armor cleanly. This
# guarantees the buff persists through ALL other units' turns and drops exactly
# when the owner's next turn starts — even if the owner is stunned/skipped.
# Mechanism B (UI sync): a one-shot connection to TurnManager.turn_changed so
# the buff visibly drops (and CombatUI refreshes) as soon as control returns to
# the owner's side. remove_buff is idempotent, so whichever fires first wins and
# the second is a no-op.
# Death cleanup: modifiers live on the Actor instance → freed with it. We also
# disconnect the per-cast Callable from turn_changed in die()/cleanup hooks.
func _arm_expiry(owner: Actor, turn_manager: Node) -> void:
	if turn_manager == null or not turn_manager.has_signal("turn_changed"):
		return

	var callable := func(_is_player_turn: bool) -> void:
		if is_instance_valid(owner) and turn_manager.get("current_actor") == owner:
			remove_buff(owner, turn_manager)  # also disconnects this Callable
			var c_ui = turn_manager.get("combat_ui")
			if c_ui and c_ui.has_method("update_player_stats"):
				c_ui.update_player_stats(owner.display_state)

	owner._ironclad_expiry_callable = callable
	turn_manager.turn_changed.connect(callable, CONNECT_ONE_SHOT)


# Public helper so Actor / TurnManager can fully clean up on death or on a
# manual early removal (disconnect + strip modifiers, zero drift).
func cleanup(owner: Actor, turn_manager: Node = null) -> void:
	if turn_manager == null:
		turn_manager = owner.get_tree().get_first_node_in_group("turn_manager") if owner.get_tree() else null
	if turn_manager != null and owner._ironclad_expiry_callable.is_valid():
		if turn_manager.has_signal("turn_changed") and turn_manager.turn_changed.is_connected(owner._ironclad_expiry_callable):
			turn_manager.turn_changed.disconnect(owner._ironclad_expiry_callable)
	owner._ironclad_expiry_callable = Callable()
	remove_buff(owner, turn_manager)


# MARK: - Geometry helpers
func _line_path(from_cell: Vector2i, to_cell: Vector2i) -> Array[Vector2i]:
	# Cells from just past the origin up to and including the destination.
	# Empty array if the two cells are not on the same cardinal axis.
	var path: Array[Vector2i] = []
	var diff := to_cell - from_cell
	if diff == Vector2i.ZERO:
		return path
	if diff.x != 0 and diff.y != 0:
		return path  # diagonal → not a cross arm
	var step := Vector2i(signi(diff.x), signi(diff.y))
	var dist: int = maxi(absi(diff.x), absi(diff.y))
	for i in range(1, dist + 1):
		path.append(from_cell + step * i)
	return path


func _path_is_clear(turn_manager: Node, path: Array[Vector2i], _mover: Actor) -> bool:
	for cell in path:
		if not _is_cell_open(turn_manager, cell):
			return false
	return true


# Identical rules to TurnManager._calculate_reachable_cells (the move phase):
# walkable tile (cost < 9999) AND unoccupied by any living actor.
func _is_cell_open(turn_manager: Node, cell: Vector2i) -> bool:
	if turn_manager._is_cell_occupied(cell):
		return false
	return turn_manager._get_tile_cost(cell) < 9999


# ==============================================================================
# Lightweight typed stat-modifier (inner class — avoids global class_name
# collisions while staying fully typed and inspector-friendly).
# ==============================================================================
class StatModifier:
	enum Stat { ARMOR }
	enum Expiry { START_OF_NEXT_TURN, END_OF_TURN, MANUAL }

	var source_name: String = ""
	var stat: Stat = Stat.ARMOR
	var value: int = 0
	var expiry: Expiry = Expiry.START_OF_NEXT_TURN

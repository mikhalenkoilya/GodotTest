extends GutTest

# ==============================================================================
# TEST: Ironclad Advance (data/effects/ironclad_advance_effect.gd)
#   • CROSS-2 targeting with move-phase validation (blocked arms truncate).
#   • No damage, no collision — pure reposition + self-buff.
#   • +15 Armor buff expires at the START of the owner's next turn via
#     Actor.reset_turn_state() → IroncladAdvanceEffect.expire_turn_start_modifiers.
#   • Non-stacking: re-cast refreshes duration, never double-applies.
#   • Removal recalculates armor cleanly (base + modifiers), zero stat drift.
# Run with GUT: res://scenes/gut_main.gd or the editor dock.
# ==============================================================================

class MockTurnManager:
	extends Node
	var tile_map: TileMapLayer = null
	var grid_layer: TileMapLayer = null
	var friendly_actors: Array[Actor] = []
	var enemy_actors: Array[Actor] = []
	var highlighted_cells: Array[Vector2i] = []
	var combat_ui: Node = null
	var current_actor: Actor = null
	var walls: Array[Vector2i] = []
	signal turn_changed(is_player_turn: bool)

	func _is_cell_occupied(cell: Vector2i) -> bool:
		for actor in friendly_actors + enemy_actors:
			if is_instance_valid(actor) and not actor.is_dead:
				if actor.get_meta("grid_cell", Vector2i(-999, -999)) == cell:
					return true
		return false

	func _get_tile_cost(cell: Vector2i) -> int:
		return 9999 if cell in walls else 1

	func _get_valid_source_id() -> int:
		return 0


func _make_class(armor: int = 20) -> ClassData:
	var cd := ClassData.new()
	cd.max_hp = 30
	cd.max_armor = armor
	cd.attack_damage = 10
	cd.move_range = 3
	return cd


func _make_fixture() -> Dictionary:
	var cd := _make_class()

	var caster := Actor.new()
	caster.class_data = cd
	caster.name = "Caster"
	add_child_autofree(caster)
	caster.armor_base = cd.max_armor
	caster.current_armor = cd.max_armor

	var blocker := Actor.new()
	blocker.class_data = cd
	blocker.name = "Blocker"
	blocker.is_friendly = false
	add_child_autofree(blocker)

	var tm := MockTurnManager.new()
	tm.tile_map = TileMapLayer.new()
	tm.tile_map.tile_set = TileSet.new()
	tm.tile_map.tile_set.tile_size = Vector2i(64, 64)
	tm.tile_map.position = Vector2(-32, -32)
	tm.add_child(tm.tile_map)
	tm.friendly_actors = [caster]
	tm.enemy_actors = [blocker]
	tm.current_actor = caster
	add_child_autofree(tm)

	var effect := IroncladAdvanceEffect.new()
	autofree(effect)   # Resource → autofree, not add_child_autofree

	return {"caster": caster, "blocker": blocker, "tm": tm, "effect": effect}


# MARK: - Shape / target validation

func test_cross2_targets_are_plus_shape_size_2() -> void:
	var f := _make_fixture()
	var origin := Vector2i(5, 5)
	var targets: Array[Vector2i] = f["effect"].get_valid_targets(f["caster"], origin, f["tm"])
	assert_eq(targets.size(), 8, "Full cross-2 should yield 8 tiles")
	for d in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		assert_true(origin + d in targets, "dist-1 %s valid" % d)
		assert_true(origin + d * 2 in targets, "dist-2 %s valid" % d)
	assert_false(origin in targets, "caster's own tile is NEVER a valid target")
	assert_false(origin + Vector2i(1, 1) in targets, "diagonals are not part of CROSS")


func test_blocked_arm_truncates_tiles_beyond() -> void:
	var f := _make_fixture()
	var origin := Vector2i(5, 5)
	f["blocker"].set_meta("grid_cell", origin + Vector2i.UP)  # enemy blocks arm at dist 1
	var targets: Array[Vector2i] = f["effect"].get_valid_targets(f["caster"], origin, f["tm"])
	assert_false(origin + Vector2i.UP in targets, "occupied tile invalid")
	assert_false(origin + Vector2i.UP * 2 in targets, "tile BEYOND a blocker invalid (no passing through)")
	assert_true(origin + Vector2i.DOWN in targets, "other arms unaffected")
	assert_eq(targets.size(), 6, "the occupied tile and the tile beyond it are excluded")


func test_wall_blocks_and_root_prevents_targets() -> void:
	var f := _make_fixture()
	var origin := Vector2i(5, 5)
	var wall_cells: Array[Vector2i] = [origin + Vector2i.RIGHT]
	f["tm"].walls = wall_cells
	var targets: Array[Vector2i] = f["effect"].get_valid_targets(f["caster"], origin, f["tm"])
	assert_false(origin + Vector2i.RIGHT in targets, "wall tile invalid")
	assert_false(origin + Vector2i.RIGHT * 2 in targets, "beyond wall invalid")
	f["caster"].is_rooted = true
	assert_eq(f["effect"].get_valid_targets(f["caster"], origin, f["tm"]).size(), 0, "rooted → no targets")


# MARK: - Execution

func test_execute_moves_caster_and_applies_buff_without_damage() -> void:
	var f := _make_fixture()
	var caster: Actor = f["caster"]
	caster.set_meta("grid_cell", Vector2i.ZERO)
	var dest := Vector2i(0, -2)
	var skill := SkillData.new()
	skill.display_name = "Ironclad Advance"
	skill.set_meta("ironclad_destination", dest)
	var hp_before: int = caster.current_health
	var armor_before: int = caster.current_armor

	await f["effect"].execute(caster, null, skill, f["tm"])

	assert_eq(caster.global_position, Vector2(dest.x * 64, dest.y * 64), "moved straight along the arm via tween")
	assert_eq(caster.current_health, hp_before, "NO damage dealt by this skill")
	assert_eq(caster.stat_modifiers.size(), 1, "Ironclad modifier applied")
	assert_eq(caster.current_armor, armor_before + 15, "+15 Armor modifier active")
	assert_false(skill.has_meta("ironclad_destination"), "destination metadata consumed")


func test_execute_holds_position_when_path_blocked() -> void:
	var f := _make_fixture()
	var caster: Actor = f["caster"]
	caster.set_meta("grid_cell", Vector2i.ZERO)
	f["blocker"].set_meta("grid_cell", Vector2i(0, -1))  # blocks the up-arm
	var skill := SkillData.new()
	skill.set_meta("ironclad_destination", Vector2i(0, -2))  # beyond the blocker

	await f["effect"].execute(caster, null, skill, f["tm"])

	assert_eq(caster.global_position, Vector2.ZERO, "cannot fly past blockers — holds position")
	assert_eq(caster.stat_modifiers.size(), 1, "buff still applied in place")


# MARK: - Buff lifecycle

func test_buff_expires_at_owner_turn_start_with_no_drift() -> void:
	var f := _make_fixture()
	var caster: Actor = f["caster"]
	var effect: IroncladAdvanceEffect = f["effect"]

	effect.apply_buff(caster, f["tm"])
	assert_eq(caster.current_armor, 35, "base 20 + 15")

	# Damage while buffed absorbs from EFFECTIVE armor; base tracks the loss too.
	caster.take_damage(8)  # current 35→27, armor_base 20→12
	await wait_seconds(0.3)
	assert_eq(caster.current_armor, 27, "absorbed 8 from effective armor")

	# Other units' turns begin first — buff must persist through them.
	var other := Actor.new()
	other.class_data = caster.class_data
	add_child_autofree(other)
	other.reset_turn_state()
	assert_eq(caster.current_armor, 27, "persists through other units' turns")

	# Owner's NEXT turn begins → clean expiry: exactly base(12) + 0 modifiers.
	caster.reset_turn_state()
	assert_eq(caster.stat_modifiers.size(), 0, "modifier removed at owner turn start")
	assert_eq(caster.current_armor, 12, "armor rebuilt from base + modifiers — no drift")
	assert_eq(caster.armor_base, 12, "base consistent through buff lifetime")


func test_buff_does_not_stack_refresh_only() -> void:
	var f := _make_fixture()
	var caster: Actor = f["caster"]
	var effect: IroncladAdvanceEffect = f["effect"]

	effect.apply_buff(caster, f["tm"])
	effect.apply_buff(caster, f["tm"])  # immediate re-cast

	assert_eq(caster.stat_modifiers.size(), 1, "non-stacking: single modifier")
	assert_eq(caster.current_armor, 35, "+15 once, duration refreshed")


func test_self_tile_never_targetable_via_execute() -> void:
	var f := _make_fixture()
	var caster: Actor = f["caster"]
	caster.set_meta("grid_cell", Vector2i.ZERO)
	var skill := SkillData.new()
	skill.set_meta("ironclad_destination", Vector2i.ZERO)  # caster's own tile

	await f["effect"].execute(caster, null, skill, f["tm"])

	assert_eq(caster.global_position, Vector2.ZERO, "no movement attempted onto own tile")
	assert_eq(caster.current_armor, 35, "but the buff still applies (hold + buff)")

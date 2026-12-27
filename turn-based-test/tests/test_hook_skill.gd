extends "res://addons/gut/test.gd"

# ==============================================================================
# TEST: Hook Skill (data/effects/hook_effect.gd)
# GDD: Hook deals 0.5x ATK damage, Roots the target and DRAGS it to an empty
# tile adjacent to the caster. The drag is forced movement, so:
#   1. It must land the enemy on an OPEN cell only (never a closed/blocked or
#      occupied one).
#   2. It must NOT be skipped because the target is Rooted — the Root is applied
#      by this very skill before the pull happens.
# ==============================================================================

class MockTileMapLayer:
	extends TileMapLayer
	var cells := {} # Vector2i -> TileData; missing entry = closed (no terrain)

	func set_tile(cell: Vector2i, data: TileData) -> void:
		cells[cell] = data

	@warning_ignore("native_method_override")
	func get_cell_tile_data(cell: Vector2i) -> TileData:
		return cells.get(cell)

class MockTurnManager:
	extends Node
	var tile_map: TileMapLayer
	var occupied_cells: Array[Vector2i] = []
	var moved_direct := false
	var move_calls := 0

	func _is_cell_occupied(cell: Vector2i) -> bool:
		return cell in occupied_cells

	func _get_tile_cost(cell: Vector2i) -> int:
		return 1 if (tile_map as MockTileMapLayer).cells.has(cell) else 9999

	func _try_move_actor_direct(_actor: Actor, _cell: Vector2i) -> bool:
		moved_direct = true
		return true

	func move_to(_pos: Vector2) -> void:
		move_calls += 1

func _make_fixture():
	var tm_map = MockTileMapLayer.new()
	var ts := TileSet.new()
	ts.tile_size = Vector2i(16, 16)
	tm_map.tile_set = ts
	add_child(tm_map)
	var tm = MockTurnManager.new()
	tm.tile_map = tm_map
	add_child(tm)

	var class_data = ClassData.new()
	class_data.max_hp = 30
	class_data.max_armor = 20
	class_data.attack_damage = 12

	var attacker = Actor.new()
	attacker.class_data = class_data
	add_child(attacker)

	var enemy = Actor.new()
	enemy.class_data = class_data
	add_child(enemy)
	enemy.is_rooted = true # simulates the Root applied by Hook's damage step

	return [tm_map, tm, attacker, enemy]

func _free_fixture(f) -> void:
	f[2].free(); f[3].free(); f[1].free(); f[0].free()

# All four neighbours of the caster are open tiles -> the rooted enemy MUST be
# dragged (forced movement bypasses Root).
func test_hook_pulls_rooted_enemy_via_forced_movement():
	var f = _make_fixture()
	var tm_map: MockTileMapLayer = f[0]
	var tm: MockTurnManager = f[1]
	var attacker: Actor = f[2]
	var enemy: Actor = f[3]

	for c in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		tm_map.set_tile(c, TileData.new())

	var effect = HookEffect.new()
	effect.damage_multiplier = 0.0 # isolate the movement behaviour
	await effect.execute(attacker, enemy, null, tm)

	assert_true(tm.moved_direct, "Hook MUST force-move a rooted enemy via _try_move_actor_direct")
	assert_eq(enemy.current_health, 30, "No damage expected with multiplier 0")

	_free_fixture(f)

# No open neighbour at all (cells have no terrain tile / are occupied) ->
# the hook catches but must NOT drag the enemy onto a closed cell.
func test_hook_never_targets_closed_cells():
	var f = _make_fixture()
	var tm: MockTurnManager = f[1]
	var attacker: Actor = f[2]
	var enemy: Actor = f[3]

	tm.occupied_cells.append(Vector2i(1, 0))

	var effect = HookEffect.new()
	effect.damage_multiplier = 0.0
	await effect.execute(attacker, enemy, null, tm)

	assert_false(tm.moved_direct, "Hook must NOT drag the enemy onto a closed/blocked cell")
	assert_eq(tm.move_calls, 0, "No fallback movement when no open cell exists")

	_free_fixture(f)

# Mixed board: walls (no tile data) + one occupied tile leave exactly one open
# neighbour -> the pull must still happen onto that open cell.
func test_hook_skips_closed_cells_and_picks_closest_open_one():
	var f = _make_fixture()
	var tm_map: MockTileMapLayer = f[0]
	var tm: MockTurnManager = f[1]
	var attacker: Actor = f[2]
	var enemy: Actor = f[3]

	tm_map.set_tile(Vector2i(1, 0), TileData.new())
	tm_map.set_tile(Vector2i(0, -1), TileData.new())
	tm.occupied_cells.append(Vector2i(0, -1))

	var effect = HookEffect.new()
	effect.damage_multiplier = 0.0
	await effect.execute(attacker, enemy, null, tm)

	assert_true(tm.moved_direct, "Hook should pull onto the single open cell")

	_free_fixture(f)

# Immunity flag still blocks the pull entirely.
func test_hook_respects_forced_movement_immunity():
	var f = _make_fixture()
	var tm_map: MockTileMapLayer = f[0]
	var tm: MockTurnManager = f[1]
	var attacker: Actor = f[2]
	var enemy: Actor = f[3]

	enemy.class_data.immune_to_forced_movement = true
	for c in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		tm_map.set_tile(c, TileData.new())

	var effect = HookEffect.new()
	effect.damage_multiplier = 0.0
	await effect.execute(attacker, enemy, null, tm)

	assert_false(tm.moved_direct, "Immune targets cannot be pulled")

	_free_fixture(f)

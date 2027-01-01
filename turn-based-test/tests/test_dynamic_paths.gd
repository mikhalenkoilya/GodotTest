extends GutTest

const Encoder = preload("res://Scripts/battle_encoder.gd")

func _board(costs: Dictionary[Vector2i, int] = {}, bounds := Rect2i(0, 0, 8, 8)) -> BattleState:
	var state := BattleState.new(costs, bounds)
	for cell in [Vector2i.ZERO, Vector2i(4, 0), Vector2i(2, 1), Vector2i(4, 2)]:
		var u := UnitState.new()
		u.id = state.units.size() + 1
		u.is_friendly = u.id <= 3
		u.cell = cell
		u.class_data = ClassData.new()
		u.class_data.display_name = Encoder.ROLES[u.id - 1]
		u.health = 20
		state.units[u.id] = u
	return state

func test_blocked_then_reopened_keeps_parent_distances():
	var state := _board()
	var old := state.walking_paths()
	assert_eq(old.grid.get_class(), &"NativeBattleGrid")
	state.units[3].health -= 1
	assert_same(state.walking_paths(), old)
	state.units[3].cell = Vector2i(2, 0)
	assert_eq(state.walking_distance(1, 2), 6)
	assert_same(state.walking_paths().grid, old.grid)
	assert_eq(old.distance(1, 2), 4)
	assert_eq(state.walking_distance(2, 4), 2)
	assert_eq(state.walking_distance(2, 1), 6)
	state.units[3].cell = Vector2i(2, 2)
	assert_eq(state.walking_distance(1, 2), 4)

func test_death_opens_corridor_and_rollback_restores_cache():
	var walls: Dictionary[Vector2i, int] = {Vector2i(2, 1): BattleState.BLOCKED, Vector2i(2, 2): BattleState.BLOCKED}
	var state := _board(walls, Rect2i(0, 0, 5, 3))
	state.units[3].cell = Vector2i(2, 0)
	var closed := state.walking_paths()
	assert_eq(state.walking_distance(1, 2), -1)
	var work := state.clone()
	assert_same(work.walking_paths(), closed)
	work.checkpoint()
	work.touch(work.units[3])
	work.units[3].is_dead = true
	assert_eq(work.walking_distance(1, 2), 4)
	assert_eq(work.walking_distance(1, 3), -1)
	assert_eq(state.walking_distance(1, 2), -1)
	work.rollback()
	assert_same(work.walking_paths(), closed)
	assert_eq(work.walking_distance(1, 2), -1)

func test_weighted_tiles_and_endpoint_cost():
	var costs: Dictionary[Vector2i, int] = {Vector2i(4, 0): 2, Vector2i(1, 0): 9}
	var state := _board(costs)
	state.units[3].is_dead = true
	state.units[4].is_dead = true
	assert_eq(state.walking_distance(1, 2), 7)
	assert_eq(state.walking_distance(2, 1), 6)
	state.units[3].is_dead = false
	assert_eq(state.walking_distance(1, 2), 9)
	assert_eq(state.walking_distance(2, 1), 8)
	state.units[3].is_dead = true
	assert_eq(state.walking_distance(2, 1), 6)

func test_native_encodings_are_restored_after_undo():
	var state := _board()
	var original := Encoder.encode(state)
	var snapshot := state.walking_paths()
	state.checkpoint()
	state.touch(state.units[3])
	state.units[3].cell = Vector2i(2, 0)
	assert_ne(Encoder.encode(state), original)
	state.rollback()
	assert_same(state.walking_paths(), snapshot)
	assert_eq(Encoder.encode(state), original)

func test_weighted_pairs_follow_encoded_slot_order():
	var costs: Dictionary[Vector2i, int] = {Vector2i(4, 0): 3}
	var state := _board(costs)
	state.units[3].is_dead = true
	state.units[4].is_dead = true
	# Friendly slot 0 is the last BFS endpoint. Reverse cost is four.
	state.units[1].class_data.display_name = Encoder.ROLES[1]
	state.units[2].class_data.display_name = Encoder.ROLES[0]
	assert_almost_eq(Encoder.encode(state)[Encoder.DISTANCES], 4.0 / 20, 0.00001)
	assert_eq(state.walking_distance(1, 2), 6)

func test_swap_with_no_occupancy_change_and_nested_siblings():
	var state := _board()
	var root := state.walking_paths()
	state.checkpoint()
	state.touch(state.units[1])
	state.touch(state.units[4])
	state.units[1].cell = Vector2i(4, 2)
	state.units[4].cell = Vector2i.ZERO
	assert_eq(state.walking_distance(1, 2), 2)
	assert_eq(state.walking_distance(4, 2), 4)
	var swapped := state.walking_paths()
	state.checkpoint()
	state.touch(state.units[3])
	state.units[3].cell = Vector2i(4, 1)
	assert_eq(state.walking_distance(1, 2), 4)
	state.rollback()
	assert_same(state.walking_paths(), swapped)
	assert_eq(state.walking_distance(1, 2), 2)
	state.rollback()
	assert_same(state.walking_paths(), root)
	assert_eq(state.walking_distance(1, 2), 4)

func test_bounds_change_and_empty_or_single_roster():
	var state := _board()
	var old := state.walking_paths()
	state.arena_bounds = Rect2i(-2, -1, 7, 4)
	assert_eq(state.walking_distance(1, 2), 4)
	assert_ne(state.walking_paths().grid, old.grid)
	state.units.erase(1)
	state.units.erase(2)
	state.units.erase(3)
	assert_eq(state.walking_distance(4, 4), 0)
	assert_eq(state.walking_distance(1, 4), -1)
	state.units.clear()
	assert_eq(state.walking_distance(4, 4), -1)

func test_unreachable_and_dead_endpoints():
	var state := _board()
	state.units[3].cell = Vector2i(2, 0)
	assert_almost_eq(Encoder.encode(state)[Encoder.DISTANCES], 0.3, 0.00001)
	state.units[3].cell = Vector2i.RIGHT
	state.units[4].cell = Vector2i.DOWN
	assert_eq(Encoder.encode(state)[Encoder.DISTANCES], 1.0)
	state.units[3].is_dead = true
	var opened := Encoder.encode(state)
	assert_almost_eq(opened[Encoder.DISTANCES], 0.2, 0.00001)
	assert_eq(opened[Encoder.DISTANCES + 1], 0.0)

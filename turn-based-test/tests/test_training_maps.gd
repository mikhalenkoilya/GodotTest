extends GutTest

const Maps = preload("res://tests/training_maps.gd")

func test_relative_layout_frequency_and_seed_stability():
	var counts := {}
	for layout in Maps.Arena.LAYOUTS:
		counts[layout] = 0
	for s in range(50000, 77000):
		var layout := Maps.pick(s)
		counts[layout] += 1
		if s < 50020:
			assert_eq(Maps.pick(s), layout)
	print("Layout sample ", counts)
	for layout in counts:
		var expected := 1000 if layout in Maps.NARROW else 5000
		assert_between(counts[layout], int(expected*0.85), int(expected*1.15), layout)

func test_new_normal_layouts_have_wide_routes():
	for layout in ["Spine", "Courtyard"]:
		assert_false(layout in Maps.NARROW)
		var board := Maps.create(layout, BattleState.DEFAULT_ARENA)
		var rows := [0, 1, 6, 7] if layout == "Spine" else [3, 4]
		for y in rows:
			for x in 8:
				assert_true(BattleGrid.open(board, Vector2i(x, y)))

func test_retired_layouts_only_load_for_historical_boards():
	for layout in ["Gauntlet", "Cellars", "Barricades", "Colonnade"]:
		assert_false(Maps.Arena.LAYOUTS.has(layout))
		assert_false(Maps.Arena.obstacle_cells(layout).is_empty())
		for options in Campaign.VENUES.values():
			assert_false(layout in options)
	for options in Campaign.VENUES.values():
		assert_false(options.is_empty())
		for layout in options:
			assert_true(Maps.Arena.LAYOUTS.has(layout))

func test_training_terrain_matches_game_without_carrying_over_obstacles():
	for layout in Maps.Arena.LAYOUTS:
		var board := Maps.create(layout, BattleState.DEFAULT_ARENA)
		var obstacles := Maps.Arena.obstacle_cells(layout)
		for y in 8:
			for x in 8:
				var cell := Vector2i(x, y)
				assert_eq(board.tile_cost(cell), BattleState.BLOCKED if cell in obstacles else 1)

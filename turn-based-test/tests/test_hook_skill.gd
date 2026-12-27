extends "res://tests/battle_fixture.gd"

func _hook() -> Array[BattleEvent]:
	b.cell = Vector2i(2, 0)
	return BattleRules.apply(state, BattleAction.cast(a.id, _skill("hook"), b.id))

func test_hook_pulls_rooted_enemy_via_forced_movement():
	b.is_rooted = true
	var events := _hook()
	assert_has(_types(events), T.MOVED)
	assert_eq(b.cell, Vector2i.RIGHT)
	assert_eq(b.health, 25)

func test_hook_never_targets_closed_cells():
	for cell in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
		_unit(state.units.size() + 1, true, cell)
	assert_does_not_have(_types(_hook()), T.MOVEMENT_STARTED)
	assert_eq(b.cell, Vector2i(2, 0))
	assert_eq(b.health, 25)

func test_hook_skips_closed_cells_and_picks_closest_open_one():
	_unit(3, true, Vector2i.RIGHT)
	_unit(4, true, Vector2i.LEFT)
	_hook()
	assert_eq(b.cell, Vector2i.DOWN)

func test_hook_respects_forced_movement_immunity():
	b.class_data.immune_to_forced_movement = true
	assert_does_not_have(_types(_hook()), T.MOVEMENT_STARTED)
	assert_eq(b.cell, Vector2i(2, 0))
	assert_eq(b.health, 25)

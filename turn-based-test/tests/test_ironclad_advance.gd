extends "res://tests/battle_fixture.gd"

var skill: SkillData
var effect: IroncladAdvanceEffect

func before_each():
	super.before_each()
	a.cell = Vector2i(2, 2)
	a.armor_base = 20
	a.armor = 20
	b.cell = Vector2i(5, 5)
	skill = _skill("ironclad_advance")
	effect = skill.effects[0]

func _cast(destination := BattleAction.NO_CELL) -> Array[BattleEvent]:
	return BattleRules.apply(state, BattleAction.cast(a.id, skill, 0, destination))

func test_cross2_targets_are_plus_shape_size_2():
	var cells := BattleGrid.advance_cells(state, a, effect)
	assert_eq(cells.size(), 8)
	for step in BattleGrid.DIRECTIONS:
		assert_has(cells, a.cell + step)
		assert_has(cells, a.cell + step * 2)

func test_blocked_arm_truncates_tiles_beyond():
	b.cell = a.cell + Vector2i.UP
	var cells := BattleGrid.advance_cells(state, a, effect)
	assert_eq(cells.size(), 6)
	assert_does_not_have(cells, b.cell)
	assert_does_not_have(cells, b.cell + Vector2i.UP)

func test_wall_blocks_and_root_prevents_targets():
	a.cell = Vector2i.ZERO
	var cells := BattleGrid.advance_cells(state, a, effect)
	assert_does_not_have(cells, Vector2i.UP)
	assert_does_not_have(cells, Vector2i.UP * 2)
	a.is_rooted = true
	assert_true(BattleGrid.advance_cells(state, a, effect).is_empty())
	assert_true(_cast().is_empty())

func test_advance_moves_caster_and_applies_buff_without_damage():
	var dest := a.cell + Vector2i.RIGHT * 2
	assert_has(_types(_cast(dest)), T.MOVED)
	assert_eq(a.cell, dest)
	assert_eq(a.health, 30)
	assert_eq(a.modifiers.size(), 1)
	assert_eq(a.armor, 35)
	assert_false(skill.has_meta("ironclad_destination"))

func test_blocked_destination_requires_explicit_hold():
	b.cell = a.cell + Vector2i.RIGHT
	assert_true(_cast(b.cell + Vector2i.RIGHT).is_empty())
	assert_true(a.modifiers.is_empty())
	assert_has(_types(_cast()), T.BUFF)
	assert_eq(a.cell, Vector2i(2, 2))
	assert_eq(a.armor, 35)

func test_only_unspent_ironclad_expires():
	b.cell = a.cell + Vector2i.RIGHT
	b.class_data.attack_damage = 8
	_unit(3, false, Vector2i.ZERO)
	state.turn_queue.append(3)
	_cast()
	assert_eq(a.armor, 35)
	BattleRules.apply(state, BattleAction.attack(b.id, a.id))
	assert_eq(a.armor, 27)
	assert_eq(a.modifiers[0].value, 7)
	assert_eq(a.armor_base, 20)
	BattleRules.apply(state, BattleAction.end_turn(3))
	assert_eq(state.current_unit_id, a.id)
	assert_true(a.modifiers.is_empty())
	assert_eq(a.armor, 20)
	assert_eq(a.armor_base, 20)

func test_spent_ironclad_costs_no_armor_at_expiry(damage = use_parameters([15, 19])):
	b.cell = a.cell + Vector2i.RIGHT
	b.class_data.attack_damage = damage
	_unit(3, false, Vector2i.ZERO)
	state.turn_queue.append(3)
	_cast()
	BattleRules.apply(state, BattleAction.attack(b.id, a.id))
	assert_eq(a.modifiers[0].value, 0)
	assert_eq(a.armor_base, 35 - damage)
	assert_eq(a.armor, 35 - damage)
	BattleRules.apply(state, BattleAction.end_turn(3))
	assert_eq(state.current_unit_id, a.id)
	assert_true(a.modifiers.is_empty())
	assert_eq(a.armor, 35 - damage)

func test_buff_does_not_stack_refresh_only():
	var old := IroncladAdvanceEffect.StatModifier.new()
	old.source_name = IroncladAdvanceEffect.BUFF_NAME
	old.value = 10
	a.modifiers.append(old)
	a.rebuild_armor()
	_cast()
	assert_eq(a.modifiers.size(), 1)
	assert_eq(a.armor, 35)

func test_self_tile_never_targetable():
	assert_true(_cast(a.cell).is_empty())
	assert_eq(a.armor, 20)
	assert_true(a.cooldowns.is_empty())

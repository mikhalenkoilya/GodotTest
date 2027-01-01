class_name BattleGrid
extends RefCounted

const DIRECTIONS := [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]

static func adjacent(offset: Vector2i) -> bool:
	return maxi(absi(offset.x), absi(offset.y)) == 1

static func steps(state: BattleState, unit: UnitState) -> Dictionary:
	var cells := {}
	if unit.is_rooted or unit.is_stunned:
		return cells
	for x in range(-1, 2):
		for y in range(-1, 2):
			var dest := unit.cell + Vector2i(x, y)
			if open(state, dest):
				cells[dest] = 1
	return cells

static func distance(offset: Vector2i) -> int:
	return absi(offset.x) + absi(offset.y)

static func direction(offset: Vector2i) -> Vector2i:
	if absi(offset.x) >= absi(offset.y):
		return Vector2i(signi(offset.x), 0)
	return Vector2i(0, signi(offset.y))

static func unit_at(state: BattleState, cell: Vector2i) -> UnitState:
	for id in state.units:
		var unit := state.units[id]
		if not unit.is_dead and unit.cell == cell:
			return unit
	return null

static func open(state: BattleState, cell: Vector2i) -> bool:
	return state.tile_cost(cell) < BattleState.BLOCKED and unit_at(state, cell) == null

static func reachable(state: BattleState, origin: Vector2i, budget: int, parents = null) -> Dictionary:
	if not state.contains(origin):
		return {}
	var costs := {origin: 0}
	var pending: Array[Vector2i] = [origin]
	while not pending.is_empty():
		var cell := pending.pop_front() as Vector2i
		for step: Vector2i in DIRECTIONS:
			var dest := cell + step
			var cost: int = costs[cell] + state.tile_cost(dest)
			if cost > budget or cost >= costs.get(dest, 999999) or not open(state, dest):
				continue
			costs[dest] = cost
			if parents != null:
				parents[dest] = cell
			pending.append(dest)
	costs.erase(origin)
	return costs

static func move_path(state: BattleState, unit: UnitState, dest: Vector2i) -> Array[Vector2i]:
	var parents: Dictionary[Vector2i, Vector2i] = {}
	reachable(state, unit.cell, unit.move_range(), parents)
	return trace_path(parents, dest)

static func trace_path(parents: Dictionary, dest: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	while parents.has(dest):
		path.push_front(dest)
		dest = parents[dest]
	return path

static func advance_cells(state: BattleState, unit: UnitState, effect: IroncladAdvanceEffect) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if unit.is_rooted or unit.is_stunned or not state.contains(unit.cell):
		return cells
	for step: Vector2i in DIRECTIONS:
		if effect.cross_pattern and not effect.cross_pattern.relative_cells.is_empty() and step not in effect.cross_pattern.relative_cells:
			continue
		for i in range(1, effect.move_distance + 1):
			var cell := unit.cell + step * i
			if not open(state, cell):
				break
			cells.append(cell)
	return cells

static func covers(unit: UnitState, cell: Vector2i, skill: SkillData = null) -> bool:
	var offset := cell - unit.cell
	if skill:
		if unit.has_upgrade("Dimachaerus") and skill.display_name == "Flurry" and not unit.is_rooted:
			return distance(offset) in [1, 2, 3] and (offset.x == 0 or offset.y == 0)
		return skill_covers(skill, offset)
	return basic_covers(unit, offset)

static func basic_covers(unit: UnitState, offset: Vector2i) -> bool:
	var pattern := unit.basic_pattern()
	if not pattern or pattern.relative_cells.is_empty():
		return distance(offset) == 1
	return offset in pattern.relative_cells

static func skill_covers(skill: SkillData, offset: Vector2i) -> bool:
	var d := distance(offset)
	if skill.attack_pattern and skill.attack_pattern.pattern_name == "square":
		d = maxi(absi(offset.x), absi(offset.y))
	if d == 0 or d < skill.min_range or d > skill.cast_range:
		return false
	var pattern := skill.attack_pattern
	return not pattern or pattern.relative_cells.is_empty() or offset in pattern.relative_cells

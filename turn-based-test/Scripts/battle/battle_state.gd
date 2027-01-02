class_name BattleState
extends RefCounted

## A decision point between actions. No scene nodes or presentation state.
enum Phase { MOVE, ATTACK, RETREAT }
enum Result { ONGOING, FRIENDLY_WIN, ENEMY_WIN }
var result := Result.ONGOING
const NO_UNIT := 0
const DEFAULT_ARENA := Rect2i(0, 0, 8, 8)
const BLOCKED := 9999
const GRID_CLASS := &"NativeBattleGrid"
const EXTENSION := "res://bin/neural_predictor.gdextension"

# Headless tools may run before the editor refreshes its extension list.
static func _static_init() -> void:
	if not Engine.is_editor_hint() and OS.has_feature("windows") and OS.has_feature("x86_64") \
			and not ClassDB.class_exists(GRID_CLASS) and FileAccess.file_exists("res://bin/neural_predictor.dll") \
			and FileAccess.file_exists(EXTENSION) and not GDExtensionManager.is_extension_loaded(EXTENSION):
		GDExtensionManager.load_extension(EXTENSION)

class OverwatchState:
	var unit_id: int
	var skill: SkillData
	var effect: SkillEffect

	func _init(id: int, definition: SkillData, reaction: SkillEffect) -> void:
		unit_id = id
		skill = definition
		effect = reaction

var units: Dictionary[int, UnitState] = {}
# Friendly and enemy consecutive skill turns, respectively.
var skill_streaks := Vector2i.ZERO
var current_unit_id := NO_UNIT
var current_phase := Phase.MOVE
var turn_start_cell: Vector2i
var round_number: int
var turn_queue: Array[int] = []
# Only pending reactions are stored. Firing consumes the entry.
var overwatch_watchers: Array[OverwatchState] = []
var _tile_costs: Dictionary[Vector2i, int]
var breakable_cells: Array[Vector2i]
var arena_bounds: Rect2i

func _init(costs: Dictionary[Vector2i, int] = {}, bounds := DEFAULT_ARENA,
		breakable: Array[Vector2i] = []) -> void:
	arena_bounds = bounds
	_tile_costs = costs if costs.is_read_only() else costs.duplicate()
	_tile_costs.make_read_only()
	breakable_cells = breakable if breakable.is_read_only() else breakable.duplicate()
	breakable_cells.make_read_only()

func contains(cell: Vector2i) -> bool:
	return arena_bounds.has_point(cell)

func tile_cost(cell: Vector2i) -> int:
	return _tile_costs.get(cell, 1) if contains(cell) else BLOCKED

func is_breakable(cell: Vector2i) -> bool:
	return cell in breakable_cells and contains(cell) and tile_cost(cell) >= BLOCKED

# Copy on a successful strike only. Sibling branches, the live map and the
# planner can share the previous immutable costs and native distance fields.
func break_obstacle(cell: Vector2i) -> void:
	if not is_breakable(cell):
		return
	var costs := _tile_costs.duplicate()
	costs.erase(cell)
	costs.make_read_only()
	_tile_costs = costs
	var remaining := breakable_cells.duplicate()
	remaining.erase(cell)
	remaining.make_read_only()
	breakable_cells = remaining
	_grid = null
	_paths = null

func clone() -> BattleState:
	var copy := BattleState.new(_tile_costs, arena_bounds, breakable_cells)
	copy._grid = _grid
	copy._grid_bounds = _grid_bounds
	copy._paths = _paths
	copy.result = result
	copy.skill_streaks = skill_streaks
	copy.current_unit_id = current_unit_id
	copy.current_phase = current_phase
	copy.turn_start_cell = turn_start_cell
	copy.round_number = round_number
	copy.turn_queue = turn_queue.duplicate()
	for id in units:
		copy.units[id] = units[id].clone()
	for watcher in overwatch_watchers:
		copy.overwatch_watchers.append(OverwatchState.new(watcher.unit_id, watcher.skill, watcher.effect))
	return copy

# Only a planner's private working copy has active frames. Watcher entries are
# immutable. Statuses and armor modifiers belong to the touched unit snapshot.
class UndoFrame:
	var parent: UndoFrame
	var paths: WalkingPaths
	var grid: RefCounted
	var grid_bounds: Rect2i
	var costs: Dictionary[Vector2i, int]
	var breakable: Array[Vector2i]
	var saved: Dictionary[int, UnitState] = {}
	var skill_streaks: Vector2i
	var actor: int
	var phase: Phase
	var start: Vector2i
	var round_index: int
	var outcome: Result
	var queue: Array[int]
	var watchers: Array[OverwatchState]

var frame: UndoFrame

func checkpoint() -> void:
	var next := UndoFrame.new()
	next.parent = frame
	next.paths = _paths
	next.grid = _grid
	next.grid_bounds = _grid_bounds
	next.costs = _tile_costs
	next.breakable = breakable_cells
	next.skill_streaks = skill_streaks
	next.actor = current_unit_id
	next.phase = current_phase
	next.start = turn_start_cell
	next.round_index = round_number
	next.outcome = result
	next.queue = turn_queue.duplicate()
	next.watchers = overwatch_watchers.duplicate()
	frame = next

func touch(unit: UnitState) -> void:
	if frame and not frame.saved.has(unit.id):
		frame.saved[unit.id] = unit.clone()

# Reacquire unit references by ID after rollback.
func rollback() -> void:
	_paths = frame.paths
	_grid = frame.grid
	_grid_bounds = frame.grid_bounds
	_tile_costs = frame.costs
	breakable_cells = frame.breakable
	for id in frame.saved:
		units[id] = frame.saved[id]
	skill_streaks = frame.skill_streaks
	current_unit_id = frame.actor
	current_phase = frame.phase
	turn_start_cell = frame.start
	round_number = frame.round_index
	result = frame.outcome
	turn_queue = frame.queue
	overwatch_watchers = frame.watchers
	frame = frame.parent

# The grid owns immutable terrain and adjacency. Snapshots contain the packed
# fields and directed costs. Clones and undo frames can share both safely.
var _grid: RefCounted
var _grid_bounds: Rect2i
var _paths: WalkingPaths

func walking_grid() -> RefCounted:
	if _grid != null and _grid_bounds == arena_bounds:
		return _grid
	if not ClassDB.class_exists(GRID_CLASS):
		return null
	var costs := PackedInt32Array()
	var width := arena_bounds.size.x
	costs.resize(arena_bounds.get_area())
	for i in costs.size():
		var cell := arena_bounds.position + Vector2i(i % width, i / width)
		costs[i] = _tile_costs.get(cell, 1)
	var grid: RefCounted = ClassDB.instantiate(GRID_CLASS)
	if not grid or not grid.setup(width, costs, BLOCKED):
		push_error("Unsupported terrain for native walking distances")
		return null
	_grid = grid
	_grid_bounds = arena_bounds
	return _grid

class WalkingPaths:
	var grid: RefCounted
	var positions: Dictionary[int, int]
	var slots: Dictionary[int, int] = {}
	var snapshot: PackedInt32Array

	func _init(terrain: RefCounted, cells: Dictionary[int, int], old: WalkingPaths) -> void:
		grid = terrain
		positions = cells
		for id in cells:
			slots[id] = slots.size()
		var previous := old.snapshot if old else PackedInt32Array()
		snapshot = grid.advance(PackedInt32Array(cells.values()), previous)

	func distance(source: int, target: int) -> int:
		if not slots.has(source) or not slots.has(target):
			return -1
		# The matrix follows the count and the list of occupied cells.
		var n := slots.size()
		return snapshot[1 + n + slots[source] * n + slots[target]]

# Compare geometry lazily to cover pushes, deaths and direct state edits.
func walking_paths() -> WalkingPaths:
	var grid := walking_grid()
	if not grid:
		return null
	var positions: Dictionary[int, int] = {}
	for id in units:
		var unit := units[id]
		if not unit.is_dead and contains(unit.cell):
			var cell := unit.cell - arena_bounds.position
			positions[id] = cell.y * arena_bounds.size.x + cell.x
	var old := _paths if _paths and _paths.grid == grid else null
	if old and old.positions == positions:
		return old
	var next := WalkingPaths.new(grid, positions, old)
	if next.snapshot.is_empty():
		push_error("Could not compute native walking distances")
		return null
	_paths = next
	return _paths

func walking_distance(source: int, target: int) -> int:
	var paths := walking_paths()
	return paths.distance(source, target) if paths else -1

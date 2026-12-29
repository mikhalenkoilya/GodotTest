class_name BattleState
extends RefCounted

## A decision point between actions. No scene nodes or presentation state.
enum Phase { MOVE, ATTACK, RETREAT }
enum Result { ONGOING, FRIENDLY_WIN, ENEMY_WIN }
var result := Result.ONGOING
const NO_UNIT := 0
const DEFAULT_ARENA := Rect2i(0, 0, 8, 8)
const BLOCKED := 9999

class OverwatchState:
	var unit_id: int
	var skill: SkillData
	var effect: SkillEffect

	func _init(id: int, definition: SkillData, reaction: SkillEffect) -> void:
		unit_id = id
		skill = definition
		effect = reaction

var units: Dictionary[int, UnitState] = {}
var current_unit_id := NO_UNIT
var current_phase := Phase.MOVE
var turn_start_cell: Vector2i
var round_number: int
var turn_queue: Array[int] = []
# Only pending reactions are stored. Firing consumes the entry.
var overwatch_watchers: Array[OverwatchState] = []
var _tile_costs: Dictionary[Vector2i, int]
var arena_bounds: Rect2i

func _init(costs: Dictionary[Vector2i, int] = {}, bounds := DEFAULT_ARENA) -> void:
	arena_bounds = bounds
	_tile_costs = costs if costs.is_read_only() else costs.duplicate()
	_tile_costs.make_read_only()

func contains(cell: Vector2i) -> bool:
	return arena_bounds.has_point(cell)

func tile_cost(cell: Vector2i) -> int:
	return _tile_costs.get(cell, 1) if contains(cell) else BLOCKED

func clone() -> BattleState:
	var copy := BattleState.new(_tile_costs, arena_bounds)
	copy.result = result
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

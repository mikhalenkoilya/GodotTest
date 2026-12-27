extends GutTest

const T = BattleEvent.Type
var state: BattleState
var a: UnitState
var b: UnitState

func _unit(id: int, friendly: bool, cell: Vector2i) -> UnitState:
	var unit := UnitState.new()
	unit.id = id
	unit.is_friendly = friendly
	unit.cell = cell
	unit.class_data = ClassData.new()
	unit.class_data.attack_damage = 10
	unit.class_data.move_range = 3
	unit.class_data.attack_pattern = load("res://data/AttackShapes/cross_1.tres")
	unit.health = 30
	state.units[id] = unit
	return unit

func before_each():
	# Leave room for the wall and weighted terrain on the negative axes.
	state = BattleState.new({Vector2i.UP: 9999, Vector2i.LEFT: 3}, Rect2i(-2, -2, 8, 8))
	a = _unit(1, true, Vector2i.ZERO)
	b = _unit(2, false, Vector2i.RIGHT)
	BattleRules.start(state)

func _skill(name: String, unit: UnitState = null) -> SkillData:
	var skill: SkillData = load("res://data/skills/" + name + ".tres")
	(unit if unit else a).class_data.skills.append(skill)
	return skill

func _types(events: Array[BattleEvent]) -> Array:
	return events.map(func(event): return event.type)

func _watch(shooter: UnitState):
	var skill := _skill("overwatch", shooter)
	state.overwatch_watchers.append(BattleState.OverwatchState.new(shooter.id, skill, skill.effects[0]))

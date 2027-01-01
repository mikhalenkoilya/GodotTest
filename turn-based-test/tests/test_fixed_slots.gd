extends GutTest

const Encoder = preload("res://Scripts/battle_encoder.gd")
var board: BattleState
var model: AIConfig.ValueModel

func before_each():
	board = BattleState.new()
	model = load("res://data/ai/value_v1.tres")

func _add(id: int, role: String, friendly: bool, cell: Vector2i) -> UnitState:
	var u := UnitState.new()
	u.id = id
	u.cell = cell
	u.health = 20
	u.class_data = ClassData.new()
	u.class_data.display_name = role
	u.class_data.attack_pattern = load("res://data/AttackShapes/cross_1.tres")
	u.is_friendly = friendly
	board.units[id] = u
	return u

func test_fixed_slots_ignore_order_and_dead_fighters():
	var a := _add(8, "Secutor", true, Vector2i(1,1))
	_add(1, "Secutor", false, Vector2i(3,3))
	var before := Encoder.encode(board)
	assert_eq(before.size(),850)
	assert_eq(before[9*Encoder.STRIDE],1.0)
	assert_eq(before[21*Encoder.STRIDE],1.0)
	board.units.erase(8)
	a.id = 2
	board.units[2] = a
	var dead := _add(3,"Hoplomachus",true,Vector2i(0,0))
	dead.is_dead = true
	dead.reaction_used = true
	assert_eq(before,Encoder.encode(board))
	assert_true(model.supports(board))
	_add(4,"Secutor",true,Vector2i(0,1))
	assert_false(model.supports(board))

func test_asymmetric_arena_and_unreachable_pair():
	var walls: Dictionary[Vector2i,int] = {}
	for y in range(5,9):
		walls[Vector2i(6,y)] = BattleState.BLOCKED
	board = BattleState.new(walls,Rect2i(4,5,6,4))
	_add(1,"Crupellarius",true,Vector2i(4,5))
	_add(2,"Crupellarius",false,Vector2i(7,5))
	_add(3,"Hoplomachus",false,Vector2i(9,8))
	board.current_unit_id = 1
	board.turn_queue.assign([2,3])
	assert_true(model.supports(board))
	var x := Encoder.encode(board)
	assert_eq(x[Encoder.DISTANCES+11],1.0)
	assert_eq(x[Encoder.DISTANCES],0.0)
	assert_true(is_finite(model.evaluate(board)))

func test_tier_and_specific_fields():
	var hop := _add(1,"Hoplomachus",true,Vector2i(1,1))
	var prov := _add(2,"Provocator",false,Vector2i(5,5))
	hop.class_data.tier2 = true
	assert_true(hop.has_upgrade("Hoplomachus"))
	hop.reaction_used = true
	hop.temp_attack_bonus = 2
	hop.override_turns_remaining = 3
	prov.class_data.trained = true
	prov.braced = true
	var x := Encoder.encode(board)
	assert_eq(x.slice(62,64),PackedFloat32Array([1,1]))
	assert_eq(x.slice(407,409),PackedFloat32Array([1,0]))
	assert_eq(x[552],1.0)
	assert_almost_eq(x[557],0.2,0.00001)
	assert_eq(x[559],1.0)
	assert_eq(x[570],1.0)
	assert_eq(x[560],0.0)

func test_ten_by_ten_four_vs_four():
	board.arena_bounds = Rect2i(0,0,10,10)
	for i in 8:
		_add(i+1,Encoder.ROLES[i%4],i<4,Vector2i(i%4,0 if i<4 else 9))
	board.current_unit_id = 1
	board.turn_queue.assign([5,2,6,3,7,4,8])
	assert_true(model.supports(board))
	var x := Encoder.encode(board)
	for slot in 24:
		assert_eq(x[slot * Encoder.STRIDE], float(slot % 12 < 4))
	var ai := EnemyAI.new()
	var config := load("res://data/ai/neural.tres").duplicate() as AIConfig
	config.search_depth = 1
	ai.configure(config)
	assert_not_null(ai.plan_turn(board).outcome)
	assert_true(ai._neural)
	board.arena_bounds.size = Vector2i(11,10)
	assert_false(model.supports(board))

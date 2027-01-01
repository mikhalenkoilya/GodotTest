extends GutTest

const Encoder = preload("res://Scripts/battle_encoder.gd")
const Model = preload("res://Scripts/neural_evaluator.gd")
var board: BattleState

func before_each():
	board = BattleState.new()
	for i in 6:
		var u := UnitState.new()
		u.id = i+1
		u.is_friendly = i < 3
		u.cell = Vector2i(i % 3, 0 if u.is_friendly else 1)
		u.class_data = ClassData.new()
		u.class_data.display_name = Encoder.ROLES[i]
		u.class_data.attack_pattern = load("res://data/AttackShapes/cross_1.tres")
		u.health = 20
		board.units[u.id] = u
	board.current_unit_id = 1
	board.turn_queue.assign([4, 2, 5, 3, 6])

func _constant_model() -> Model:
	var model := Model.new()
	model.version = 1
	model.w1.resize(Encoder.SIZE * 64)
	model.b1.resize(64)
	model.w2.resize(64 * 32)
	model.b2.resize(32)
	model.w3.resize(32)
	model.b3.append(1.0)
	return model

func _planner(model: Model) -> EnemyAI:
	var config := AIConfig.new()
	config.adaptive_search = false
	config.search_depth = 1
	config.evaluation_mode = AIConfig.EvaluationMode.NEURAL
	config.neural_model = model
	var ai := EnemyAI.new()
	ai.configure(config)
	return ai

func test_rejects_other_versions_and_wrong_input_width():
	var model := _constant_model()
	model.version = 2
	assert_false(model.prepare())
	model.version = 1
	model.w1.resize(279 * 64)
	assert_false(model.prepare())
	board.units[1].class_data.skills.assign([SkillData.new(), SkillData.new()])
	assert_false(_constant_model().supports(board))

func test_native_predictor_reuses_loaded_weights_and_refreshes_on_assignment():
	var model := _constant_model()
	assert_true(model.prepare())
	var native := model._predictor
	assert_eq(native.get_class(), &"NativeNeuralPredictor")
	assert_almost_eq(model.evaluate(board), tanh(0.5), 0.00001)
	assert_same(model._predictor, native)
	model.b3 = PackedFloat32Array([-1.0])
	assert_almost_eq(model.evaluate(board), -tanh(0.5), 0.00001)
	assert_ne(model._predictor, native)
	model.b3 = PackedFloat32Array([NAN])
	assert_false(model.prepare())
	assert_false(model.supports(board))

func test_concurrent_predictions_share_model_without_sharing_partial_results():
	var model := load(AIConfig.DEFAULT_NEURAL_MODEL).duplicate() as Model
	var x := Encoder.encode(board)
	var y := x.duplicate()
	y.fill(0.0)
	var thread := Thread.new()
	assert_eq(thread.start(_repeat_prediction.bind(model, x)), OK)
	var second := _repeat_prediction(model, y)
	var first: float = thread.wait_to_finish()
	assert_eq(first, model.predict(x))
	assert_eq(second, model.predict(y))
	assert_ne(first, second)

func _repeat_prediction(model: Model, x: PackedFloat32Array) -> float:
	var expected := model.predict(x)
	for i in 200:
		if model.predict(x) != expected:
			return NAN
	return expected

func test_encoder_stable_slots_and_cooldowns():
	var skill := load("res://data/skills/shield_bash.tres") as SkillData
	board.units[1].class_data.skills.append(skill)
	var before := Encoder.encode(board)
	assert_eq(before.size(), 850)
	assert_eq(before[18], 0.0)
	board.units[1].cooldowns[skill.display_name] = 2
	var after := Encoder.encode(board)
	assert_eq(after[18], 0.5)
	board.units[1].is_dead = true
	var dead := Encoder.encode(board)
	assert_eq(dead[0], 0.0)
	assert_eq(dead[Encoder.STRIDE], 1.0)
	assert_eq(dead[Encoder.DISTANCES], 0.0)
	assert_eq(dead, Encoder.encode(board.clone()))

func test_streaks_are_encoded_and_used_in_cache_keys():
	var unit := board.units[1]
	unit.focus_streak = 2
	unit.damage_streak = 1
	unit.unpunished_streak = 6
	unit.safe_attack = true
	board.skill_streaks = Vector2i(3, 4)
	var x := Encoder.encode(board)
	assert_eq(x.slice(19, 23), PackedFloat32Array([0.5, 0.25, 1, 1]))
	assert_eq(x.slice(572, 574), PackedFloat32Array([0.75, 1]))
	var model := _constant_model()
	assert_true(model.supports(board))
	var ai := _planner(model)
	ai.plan_turn(board)
	var key := ai._position_key(board)
	unit.safe_attack = false
	assert_ne(key, ai._position_key(board))

func test_leaf_perspective_and_terminal_victory():
	var ai := _planner(_constant_model())
	assert_almost_eq(ai.plan_turn(board).score, tanh(0.5), 0.00001)
	board.current_unit_id = 4
	board.turn_queue.assign([1, 2, 5, 3, 6])
	assert_almost_eq(ai.plan_turn(board).score, -tanh(0.5), 0.00001)
	board.units[2].is_dead = true
	board.units[3].is_dead = true
	board.units[1].health = 1
	var lethal := ai.plan_turn(board)
	assert_eq(lethal.score, 1.0)
	assert_eq(lethal.outcome.result, BattleState.Result.ENEMY_WIN)

func test_invalid_or_unsupported_model_uses_original_planner():
	var ai := _planner(Model.new())
	assert_eq(ai.plan_turn(board).score, _planner(null).plan_turn(board).score)
	assert_false(ai._neural)
	board.units[6].class_data.display_name = "Unknown"
	ai = _planner(_constant_model())
	assert_eq(ai.plan_turn(board).score, _planner(null).plan_turn(board).score)
	assert_false(ai._neural)

func test_default_neural_model_uses_walking_distances_and_preserves_custom_models():
	var model := load(AIConfig.DEFAULT_NEURAL_MODEL) as Model
	assert_true(model.valid())
	assert_eq(model.version, 1)
	assert_eq(model.w1.size(), 850 * 64)
	assert_eq(model.b1.size(), 64)
	assert_eq(model.b2.size(), 32)
	assert_same(model, load("res://data/ai/value_v1.tres"))
	for name in ["neural", "player", "enemy"]:
		var profile := load("res://data/ai/%s.tres" % name) as AIConfig
		assert_same(profile.neural_model, model)
	var fresh := AIConfig.new()
	fresh.evaluation_mode = AIConfig.EvaluationMode.NEURAL
	assert_same(fresh.neural_model, model)
	var custom := _constant_model()
	fresh.evaluation_mode = AIConfig.EvaluationMode.TRADITIONAL
	fresh.neural_model = custom
	fresh.evaluation_mode = AIConfig.EvaluationMode.NEURAL
	assert_same(fresh.neural_model, custom)

func test_team_profiles_toggle_independently_and_keep_the_model():
	for team in ["player", "enemy"]:
		var profile := load("res://data/ai/%s.tres" % team).duplicate() as AIConfig
		# The Inspector may have either mode selected for a training run.
		profile.evaluation_mode = AIConfig.EvaluationMode.TRADITIONAL
		var model := profile.neural_model
		assert_true(model.supports(board))
		profile.adaptive_search = false
		profile.search_depth = 1
		var ai := EnemyAI.new()
		ai.configure(profile)
		profile.evaluation_mode = AIConfig.EvaluationMode.NEURAL
		ai.plan_turn(board)
		assert_false(ai._neural, "Existing search snapshots keep their mode")
		ai.configure(profile)
		ai.plan_turn(board)
		assert_true(ai._neural)
		profile.evaluation_mode = AIConfig.EvaluationMode.TRADITIONAL
		ai.configure(profile)
		ai.plan_turn(board)
		assert_false(ai._neural)
		assert_same(profile.neural_model, model)

func test_shipped_profile_searches_snapshot_on_worker():
	var profile := load("res://data/ai/neural.tres") as AIConfig
	assert_not_null(profile)
	assert_true(profile.neural_model.supports(board))
	var ai := EnemyAI.new()
	ai.configure(profile)
	var before := Encoder.encode(board)
	var worker := Thread.new()
	assert_eq(worker.start(ai.plan_turn.bind(board)), OK)
	var plan: EnemyAI.Plan = worker.wait_to_finish()
	assert_true(ai._neural)
	assert_not_null(plan.outcome)
	assert_true(ai.completed_depth >= 1)
	assert_eq(Encoder.encode(board), before)

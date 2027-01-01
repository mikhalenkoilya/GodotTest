extends "res://tests/ai_arena.gd"

const Encoder = preload("res://Scripts/battle_encoder.gd")

func _run():
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		quit(1)
		return
	var model := load(args[0]) as AIConfig.ValueModel
	var checks := FileAccess.open(args[1], FileAccess.READ)
	if not model or not model.prepare() or not checks or checks.get_length() == 0:
		quit(1)
		return
	var max_error := 0.0
	while checks.get_position() < checks.get_length():
		var x := checks.get_buffer(Encoder.SIZE * 4).to_float32_array()
		if x.size() != Encoder.SIZE or checks.get_length() - checks.get_position() < 4:
			quit(1)
			return
		var error := absf(model.predict(x) - checks.get_float())
		max_error = maxf(max_error, error)
		if not is_finite(error) or error > 0.00002:
			push_error("Inference error: %s" % error)
			quit(1)
			return
	print("Maximum prediction difference: ", max_error)
	_load_board()
	var config := AIConfig.new()
	config.evaluation_mode = AIConfig.EvaluationMode.NEURAL
	config.neural_model = model
	config.adaptive_search = false
	config.search_depth = 2
	var ai := EnemyAI.new()
	ai.configure(config)
	var changes := [false, false]
	for s in range(33000, 33006):
		var maps := preload("res://tests/training_maps.gd")
		arena = maps.create(maps.pick(s), arena.arena_bounds)
		var state := _setup(s)
		var snapshot := Encoder.encode(state)
		var best := ai.plan_turn(state)
		if not ai._neural or not best.outcome or ai.completed_depth != 2 or snapshot != Encoder.encode(state):
			quit(1)
			return
		# Compare pruned search with an exhaustive minimax over the same candidates.
		var team := state.units[state.current_unit_id].is_friendly
		var sign_for_team := 1 if team else -1
		var expected := -INF
		for move in ai._rank_turns(state, 9):
			var nxt := move.outcome
			var value := sign_for_team * model.evaluate(nxt)
			if nxt.result == BattleState.Result.ONGOING:
				var allied := nxt.units[nxt.current_unit_id].is_friendly == team
				changes[int(allied)] = true
				value = -INF if allied else INF
				for reply in ai._rank_turns(nxt, 5):
					var score := sign_for_team * model.evaluate(reply.outcome)
					value = maxf(value, score) if allied else minf(value, score)
			expected = maxf(expected, value)
		if not is_equal_approx(best.score, expected):
			push_error("Wrong minimax score for seed %s" % s)
			quit(1)
			return
	if not changes.all(func(v): return v):
		push_error("Missing same-team or opposite-team coverage")
		quit(1)
		return
	print("Neural minimax verified")
	quit()

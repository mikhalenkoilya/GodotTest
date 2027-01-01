extends "res://tests/ai_arena.gd"

# FIRST_SEED PAIRS DEPTH OUTPUT.csv [MODEL]. Negative depth means milliseconds.
func _run():
	var args := OS.get_cmdline_user_args()
	if args.size() not in [4, 5] or int(args[1]) < 1 or int(args[2]) == 0:
		quit(1)
		return
	var model := (load(args[4]) as AIConfig.ValueModel if args.size() == 5
		else (load("res://data/ai/neural.tres") as AIConfig).neural_model)
	if not model or not model.prepare():
		quit(1)
		return
	_load_board()
	var file := FileAccess.open(args[3], FileAccess.WRITE)
	if not file or classes.has(null):
		quit(1)
		return
	var mode := int(args[2])
	var planners: Array[EnemyAI] = []
	for neural in [true, false]:
		var config := AIConfig.new()
		config.future_discount = 0.9
		config.diversify_candidates = true
		config.adaptive_search = mode < 0
		if mode < 0:
			config.time_limit_ms = -mode
		else:
			config.search_depth = mode
		if neural:
			config.evaluation_mode = AIConfig.EvaluationMode.NEURAL
			config.neural_model = model
		var ai := EnemyAI.new()
		ai.configure(config)
		planners.append(ai)
	file.store_line("depth_or_negative_ms,seed,swap,neural_result,turns,neural_searches,neural_us,neural_depth,traditional_searches,traditional_us,traditional_depth")
	for s in range(int(args[0]), int(args[0])+int(args[1])):
		var initial := _setup(s)
		for swap in 2:
			var state := initial.clone()
			var turns := 0
			var stats := [0, 0, 0, 0, 0, 0]
			while state.result == BattleState.Result.ONGOING and turns < 100:
				var actor := state.units[state.current_unit_id]
				var side := 0 if actor.is_friendly == (swap == 0) else 1
				var ai := planners[side]
				var start := Time.get_ticks_usec()
				var plan := ai.plan_turn(state)
				var elapsed := Time.get_ticks_usec() - start
				if not plan.outcome or ai._neural != (side == 0):
					push_error("Invalid match at seed %d" % s)
					quit(1)
					return
				if not actor.taunt_source_id:
					stats[side*3] += 1
					stats[side*3+1] += elapsed
					stats[side*3+2] += ai.completed_depth
				state = plan.outcome
				turns += 1
			var result := 0
			if state.result != BattleState.Result.ONGOING:
				result = 1 if (state.result == BattleState.Result.FRIENDLY_WIN) == (swap == 0) else -1
			file.store_line(",".join([mode, s, swap, result, turns] + stats))
			file.flush()
	file.close()
	print("Completed ", int(args[1])*2, " matches")
	quit()

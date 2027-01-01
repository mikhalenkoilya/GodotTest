extends "res://tests/ai_arena.gd"

# Run from the project directory with --headless -s tests/search_benchmark.gd -- LABEL REPEATS DEPTH [fixed] [neural] [first]
func _run():
	var args := OS.get_cmdline_user_args()
	_load_board()
	if args.size() < 3 or int(args[1]) < 1 or int(args[2]) < 1:
		push_error("Expected label, repeats and depth")
		quit(1)
		return
	var depth := int(args[2])
	var config := load("res://data/ai/enemy.tres").duplicate() as AIConfig
	config.search_depth = depth
	config.adaptive_search = not args.has("fixed")
	if args.has("neural"):
		config.evaluation_mode = AIConfig.EvaluationMode.NEURAL
	config.time_limit_ms = 60000
	var ai := EnemyAI.new()
	ai.configure(config)
	var positions: Array[BattleState] = []
	var warm := _planner("default", 1)
	for s in [901, 902]:
		var board := _setup(s)
		positions.append(board)
		if args.has("first"):
			break
		for i in 8:
			board = warm.plan_turn(board).outcome
		positions.append(board)
	for rep in int(args[1]):
		for index in positions.size():
			var state := positions[index]
			var before := signature(state)
			var start := Time.get_ticks_usec()
			var plan := ai.plan_turn(state)
			var elapsed := Time.get_ticks_usec() - start
			assert(signature(state) == before)
			var replay := state.clone()
			var moves := PackedStringArray()
			for action in plan.actions:
				moves.append(str(action.type, "/", action.target_id, "/", action.destination.x, "/", action.destination.y, "/", action.skill.display_name if action.skill else ""))
				var events := BattleRules.apply(replay, action)
				assert(not events.is_empty())
			assert(plan.outcome != null and signature(plan.outcome) == signature(replay))
			var row := [args[0], rep, index, ai.completed_depth, elapsed, "|".join(moves),
				"%.10f" % plan.score, signature(replay)]
			for counter in ["nodes", "cutoffs", "cache_hits", "simulations", "ranking_hits"]:
				row.append(ai.get(counter) if counter in ai else -1)
			print("BENCH,", ",".join(row))
	quit()

func signature(state: BattleState) -> int:
	var data := [state.result, state.current_phase, state.current_unit_id, state.round_number, state.turn_queue, state.turn_start_cell]
	for unit: UnitState in state.units.values():
		data.append(unit.stationary_turns)
		data.append_array([unit.id, unit.health, unit.armor, unit.armor_base, unit.cell, unit.is_dead, unit.cooldowns, unit.skills_used_this_turn, unit.taunt_source_id, unit.remaining_counter_attacks, unit.reaction_used, unit.braced, unit.temp_armor, unit.damage_reduction, unit.temp_attack_bonus, unit.attack_bonus_turns_remaining, unit.override_turns_remaining, unit.pattern_override.resource_path if unit.pattern_override else "", unit.is_stunned, unit.is_rooted, unit.is_disarmed])
		for status in unit.statuses:
			data.append_array([status.status_name, status.type, status.duration])
		for buff in unit.modifiers:
			data.append_array([buff.source_name, buff.stat, buff.value, buff.expiry])
	for watcher in state.overwatch_watchers:
		data.append_array([watcher.unit_id, watcher.skill.display_name])
	return hash(data)

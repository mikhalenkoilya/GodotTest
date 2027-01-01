extends "res://tests/ai_arena.gd"

const Encoder = preload("res://Scripts/battle_encoder.gd")
const TrainingMaps = preload("res://tests/training_maps.gd")
const Intermediate = preload("res://tests/intermediate.gd")

func _run():
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "--search":
		var job = JSON.parse_string(FileAccess.get_file_as_string(args[1]))
		if not job is Dictionary or not _generate(job):
			push_error("Search dataset job failed")
			quit(1)
		else:
			print("DATASET_DONE")
			quit()
		return
	quit(1)

# The supervisor owns the database. A separate deadline also interrupts fixed
# depth searches, without changing the game's normal search settings.
class DatasetAI extends EnemyAI:
	var stop_at: int

	func _out_of_time() -> bool:
		return Time.get_ticks_msec() >= stop_at or super._out_of_time()

func _generate(job: Dictionary) -> bool:
	var stop_at := Time.get_ticks_msec() + int(job.duration_ms)
	_load_board()
	if classes.has(null):
		return false
	var planners: Array[DatasetAI] = []
	for path in job.profiles:
		var source := load(path) as AIConfig
		if not source:
			return false
		var config := source.duplicate() as AIConfig
		if int(job.depth) > 0:
			config.search_depth = int(job.depth)
		if int(job.budget) >= 0:
			config.adaptive_search = int(job.budget) > 0
			if config.adaptive_search:
				config.time_limit_ms = int(job.budget)
		var ai := DatasetAI.new()
		ai.stop_at = stop_at
		ai.configure(config)
		planners.append(ai)
	var replay: Array = job.replay
	var layout: String = job.saved_layout
	var intermediate: bool = job.get("intermediate", false)
	var spec: Dictionary = job.get("initial", {})
	for index in range(int(job.start), int(job.end)):
		var s := int(job.seed) + (index >> 1) * int(job.step)
		var swap := index % 2
		var state: BattleState
		if intermediate:
			if spec.is_empty():
				spec = Intermediate.sample(s,classes)
			layout = "random_%d" % int(spec.size)
			state = Intermediate.restore(spec,classes)
			if not state or not Encoder.supports(state):
				return false
		else:
			if layout.is_empty():
				layout = TrainingMaps.pick(s)
			arena = TrainingMaps.create(layout, arena.arena_bounds)
			state = _setup(s)
		for ply in 100:
			if Time.get_ticks_msec() >= stop_at:
				return true
			var actor := state.units[state.current_unit_id]
			var side := swap if actor.is_friendly else 1 - swap
			var ai := planners[side]
			var row := Encoder.encode(state)
			if row.size() != Encoder.SIZE:
				push_error("Missing native v1 encoder or unsupported roster")
				return false
			var features := Marshalls.raw_to_base64(row.to_byte_array())
			if ply < replay.size():
				if replay[ply].features != features:
					push_error("Incompatible checkpoint at seed %d turn %d" % [s, ply])
					return false
				var rules := BattleRules.new(state)
				for a in replay[ply].actions:
					var skill := actor.class_data.skills[int(a[4])] if int(a[4]) >= 0 else null
					var action := BattleAction.new(int(a[0]), actor.id, int(a[1]), Vector2i(int(a[2]), int(a[3])), skill)
					if not rules.is_legal(action):
						return false
					rules.simulate(action)
				continue
			var start := Time.get_ticks_usec()
			var plan := ai.plan_turn(state)
			var elapsed := Time.get_ticks_usec() - start
			if Time.get_ticks_msec() >= stop_at:
				return true
			if not plan.outcome or ai._neural != (ai._weights.evaluation_mode == AIConfig.EvaluationMode.NEURAL):
				push_error("Missing plan or incompatible model for seed %d" % s)
				return false
			var actions := []
			for a in plan.actions:
				actions.append([a.type, a.target_id, a.destination.x, a.destination.y,
					actor.class_data.skills.find(a.skill) if a.skill else -1])
			var result = plan.outcome.result
			if result == BattleState.Result.ONGOING and ply < 99:
				result = null
			print("TURN ", JSON.stringify({
				"game": index, "seed": s, "layout": layout, "swap": swap, "ply": ply, "features": features,
				"actor": actor.id, "friendly": actor.is_friendly, "profile": side,
				"neural": ai._neural, "depth": ai.completed_depth, "elapsed_us": elapsed,
				"score": plan.score if ai.completed_depth > 0 else null,
				"forced": actor.taunt_source_id != 0, "nodes": ai.nodes, "actions": actions,
				"result": result,
				"initial": spec if intermediate and ply == 0 else null,
			}, "", false, true))
			state = plan.outcome
			if result != null:
				break
		replay = []
		if swap == 1:
			layout = ""
			spec = {}
	return true

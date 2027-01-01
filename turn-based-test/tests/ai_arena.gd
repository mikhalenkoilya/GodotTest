extends SceneTree

# Arguments: depth, first seed, seed count, comma-separated contenders, opponent, [mirror].
# Positive depth is fixed. A negative value sets the adaptive budget in ms.
const PROFILES := {
	"default": {},
	"bold": {"threat_penalty": 0.3},
	"bait": {"threat_penalty": 0.9, "approach_penalty": 0.5},
	"reach": {"ranged_distance_weight": 1.8},
	"deny": {"disarm_per_attack": 2.0, "root_per_move": 0.3, "pull_denial_bonus": 0.0, "overwatch_base": 0.0},
	"steady": {"armor_weight": 0.65, "threat_penalty": 1.7, "approach_penalty": 1.3, "movement_penalty": 0.15},
	"burst": {"hp_weight": 1.5, "armor_weight": 0.7, "ranged_distance_weight": 0.1, "overwatch_base": 0.0},
	"guard": {"threat_penalty": 2.7, "ranged_distance_weight": 1.4, "armor_weight": 0.4},
	"flank": {"threat_penalty": 4.0, "approach_penalty": 2.7, "armor_threat_reduction": 0.2, "ranged_distance_weight": 1.6},
	"duelist": {"threat_penalty": 2.0, "approach_penalty": 1.6, "armor_weight": 0.4, "attack_buff_weight": 0.4, "pull_denial_bonus": 1.0, "taunt_base": 0.0, "overwatch_base": 1.0},
	"focus": {"armor_weight": 0.1},
	"lock": {"armor_weight": 0.15, "disarm_per_attack": 2.0, "stun_value": 35.0, "root_base": 8.0, "ranged_distance_weight": 2.0},
	"sniper": {"armor_weight": 0.15, "ranged_distance_weight": 2.0, "threat_penalty": 2.0, "pull_bonus": 0.0, "pull_denial_bonus": 0.0},
	"tempo": {"armor_weight": 0.25, "ranged_distance_weight": 1.5, "attack_buff_weight": 0.3, "overwatch_base": 1.0, "disarm_per_attack": 1.6, "threat_penalty": 0.6},
	"streaks": {"future_discount": 0.9, "use_streaks": true},
	"foresight": {"future_discount": 0.9},
	"immediate": {"future_discount": 0.1},
	"balanced": {"armor_weight": 0.2, "future_discount": 0.8, "ranged_distance_weight": 1.5, "disarm_per_attack": 1.6, "stun_value": 28.0},
	"aggressive": {"approach_penalty": 4.0, "threat_penalty": 0.1, "overwatch_base": 0.0, "pull_bonus": 1.0, "pull_denial_bonus": 1.0},
	"safe": {"threat_penalty": 7.0, "ranged_distance_weight": 2.0, "movement_penalty": 0.2},
	"damage": {"armor_weight": 0.2, "root_base": 0.0, "root_per_move": 0.5, "disarm_per_attack": 0.3, "stun_value": 7.0, "pull_denial_bonus": 1.0, "taunt_base": 0.0, "slow_per_turn": 0.5},
	"control": {"root_base": 10.0, "disarm_per_attack": 2.0, "stun_value": 40.0, "slow_per_turn": 8.0, "taunt_base": 15.0, "pull_denial_bonus": 20.0},
	"armor": {"armor_weight": 1.1, "attack_buff_weight": 1.5},
	"kite": {"ranged_distance_weight": 3.0, "melee_distance_weight": 0.8, "threat_penalty": 3.0, "overwatch_base": 10.0},
	"rush": {"approach_penalty": 6.0, "threat_penalty": 0.0, "ranged_distance_weight": -1.0, "melee_distance_weight": -1.0, "armor_weight": 0.3},
	"patient": {"approach_penalty": 0.15, "threat_penalty": 3.0, "movement_penalty": 0.4, "overwatch_base": 8.0},
}
var arena: BattleState
var spawns: Array[Vector2i]
var classes: Array[ClassData]
var mirror := false

func _initialize():
	_run.call_deferred()

func _run():
	var args := OS.get_cmdline_user_args()
	if args.size() < 5 or args.size() > 6 or not int(args[0]) or int(args[2]) < 1:
		push_error("Expected depth, seed, count, contenders, opponent and optional mirror")
		quit(1)
		return
	mirror = args.size() > 5 and args[5] == "mirror"
	if args.size() == 6 and not mirror:
		push_error("Unknown squad mode")
		quit(1)
		return
	for name in (args[3] + "," + args[4]).split(","):
		if not PROFILES.has(name):
			push_error("Unknown profile " + name)
			quit(1)
			return
	_load_board()
	print(arena.arena_bounds, spawns, arena._tile_costs, classes.size())
	_play(args)

func _load_board():
	var world: Node = load("res://scenes/world.tscn").instantiate()
	var tiles: TileMapLayer = world.get_node("Tiles")
	var costs: Dictionary[Vector2i, int] = {}
	for cell in tiles.get_used_cells():
		var cost := int(tiles.get_cell_tile_data(cell).get_custom_data("move_cost"))
		costs[cell] = cost if cost > 0 else BattleState.BLOCKED
	arena = BattleState.new(costs, tiles.get_node("BackGroundLayer").get_used_rect())
	for prefix in ["SpawnPoint_", "EnemySpawnPoint_"]:
		for slot in 3:
			spawns.append(tiles.local_to_map(tiles.to_local(world.get_node(prefix + str(slot)).global_position)))
	world.free()
	for path in root.get_node("SquadManager").available_classes:
		classes.append(_load_class(path))

func _play(args):
	var opponent := _planner(args[4], int(args[0]))
	for i in int(args[2]):
		var s := int(args[1]) + i
		var board := _setup(s)
		for profile in args[3].split(","):
			var ai := _planner(profile, int(args[0]))
			for swap in 2:
				var state := board.clone()
				var turns := 0
				var started := Time.get_ticks_msec()
				while state.result == BattleState.Result.ONGOING and turns < 100:
					var friendly := state.units[state.current_unit_id].is_friendly
					var planner := ai if friendly == (swap == 0) else opponent
					var plan := planner.plan_turn(state)
					if not plan.outcome:
						push_error("Missing plan for seed %s" % s)
						quit(1)
						return
					state = plan.outcome
					turns += 1
				var result := 0
				if state.result != BattleState.Result.ONGOING:
					result = 1 if (state.result == BattleState.Result.FRIENDLY_WIN) == (swap == 0) else -1
				print("MATCH,%s,%s,%s,%s,%s,%s,%s,%s" % [args[0], s, profile, args[4], swap, result, turns, Time.get_ticks_msec() - started])
	quit()

func _planner(profile: String, depth: int) -> EnemyAI:
	var config := EnemyAI.AIConfigResource.new()
	for key in PROFILES[profile]:
		config.set(key, PROFILES[profile][key])
	config.adaptive_search = depth < 0
	if config.adaptive_search:
		config.time_limit_ms = -depth
	config.search_depth = 6 if depth < 0 else depth
	var ai := EnemyAI.new()
	ai.configure(config)
	return ai

func _setup(s: int) -> BattleState:
	seed(s)
	var board := arena.clone()
	var pool := classes.duplicate()
	for i in 6:
		if i == 0 or (i == 3 and not mirror):
			pool.shuffle()
		var unit := UnitState.new()
		unit.id = i + 1
		unit.cell = spawns[i]
		unit.class_data = pool[i % 3]
		if OS.get_environment("GTG_TIER1") == "1":
			unit.class_data = unit.class_data.with_training()
		unit.is_friendly = i < 3
		unit.health = unit.max_health
		unit.armor = unit.max_armor
		unit.armor_base = unit.armor
		unit.remaining_counter_attacks = unit.class_data.max_counter_attacks
		board.units[unit.id] = unit
	BattleRules.start(board)
	return board

# Missing portraits should not prevent a headless match. Keep placeholders
# alive until the class has acquired the textures from the resource cache.
func _load_class(path: String) -> ClassData:
	var placeholders: Array[Texture2D] = []
	for line in FileAccess.get_file_as_string(path).split("\n"):
		if not line.begins_with('[ext_resource type="Texture2D"'):
			continue
		var texture_path := line.get_slice('path="', 1).get_slice('"', 0)
		if not texture_path.is_empty() and not ResourceLoader.exists(texture_path):
			var texture := PlaceholderTexture2D.new()
			texture.take_over_path(texture_path)
			placeholders.append(texture)
	return load(path)

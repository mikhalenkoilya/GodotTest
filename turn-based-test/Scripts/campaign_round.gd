extends RefCounted

const Rules = preload("res://Scripts/ludus_rules.gd")
const Rival = preload("res://Scripts/rival_ludus.gd")
const Arena = preload("res://Scripts/arena.gd")
const Obstacles = preload("res://Scripts/arena_obstacles.gd")
const Lanistas = Rules.Lanistas
const MAX_TURNS := 96

# Simulations need the skills and stats. Avoid repeatedly loading the same
# large sprite sheets, and let the renderer release them between scenes.
static var _classes: Dictionary[String, ClassData] = {}

static func _simulation_class(role: String) -> ClassData:
	if not _classes.has(role):
		var base := load("res://data/classes/%s.tres" % role).duplicate() as ClassData
		base.sprite_texture = null
		base.sprite_frames = null
		base.team_mask = null
		base.sword_frames = null
		base.sword_team_mask = null
		base.selection_art = null
		_classes[role] = base
	return _classes[role]

static func create_rivals(run: Dictionary, xp: int) -> void:
	run.rivals = {}
	for id in Lanistas.SCHOOLS.size():
		if id != run.lanista:
			run.rivals[id] = Rules.create(id, run.act, xp)

# Rotate the five rivals around the player for a shuffled round robin.
# Store pairings and squads with the encounter, including during a save retry.
static func schedule(run: Dictionary, final: bool) -> void:
	if not run.has("rotation") or run.rotation_index == 5:
		run.rotation = run.rivals.keys()
		run.rotation.shuffle()
		run.rotation_index = 0
	var order: Array = run.rotation.duplicate()
	if final:
		# The leading rival earns the title bout. Ties follow the shuffled order.
		order.sort_custom(func(a, b): return run.rivals[a].wins > run.rivals[b].wins)
	else:
		run.rotation.push_back(run.rotation.pop_front())
		run.rotation_index += 1
	run.opponent = order[0]
	run.pairings = [[order[1], order[4]], [order[2], order[3]]]
	for pair in run.pairings:
		pair.shuffle()

static func prepare_rivals(run: Dictionary) -> Array:
	var reports := []
	for school in run.rivals.values():
		var count := Rival.prepare(school)
		if count > 0:
			reports.append("%s received %d emergency recruit(s)." % [Lanistas.SCHOOLS[school.lanista].name, count])
	return reports

static func _add_team(board: BattleState, school: Dictionary, friendly: bool) -> void:
	for slot in school.squad.size():
		var unit := UnitState.new()
		unit.id = board.units.size() + 1
		var id: int = school.squad[slot]
		unit.class_data = Rules.stats(school, id, _simulation_class(school.roster[id].role))
		unit.is_friendly = friendly
		unit.cell = Arena.campaign_spawn(school.squad.size(), friendly, slot)
		unit.health = unit.max_health
		unit.armor = unit.max_armor
		unit.armor_base = unit.armor
		unit.remaining_counter_attacks = unit.class_data.max_counter_attacks
		board.units[unit.id] = unit

static func simulate(left: Dictionary, right: Dictionary, layout: String, obstacle_seed: int, pit: bool) -> String:
	var costs: Dictionary[Vector2i, int] = {}
	for cell in Arena.obstacle_cells(layout):
		costs[cell] = BattleState.BLOCKED
	var width := 10 if left.act == 3 else 8
	var board := BattleState.new(costs, Rect2i(0, 0, width, width), Obstacles.roll(layout, obstacle_seed))
	_add_team(board, left, true)
	_add_team(board, right, false)
	BattleRules.start(board)
	var ai := EnemyAI.new(1, 3)
	for turn in MAX_TURNS:
		if board.result != BattleState.Result.ONGOING:
			break
		var plan := ai.plan_turn(board)
		if plan.outcome:
			board = plan.outcome
		else:
			BattleRules.new(board).simulate(BattleAction.end_turn(board.current_unit_id))
	var fallen := [[], []]
	var score := 0
	for unit: UnitState in board.units.values():
		var side := 0 if unit.is_friendly else 1
		if unit.is_dead:
			var slot: int = (unit.id - 1) % left.squad.size()
			fallen[side].append((left if unit.is_friendly else right).squad[slot])
		else:
			# Judges decide a stalemate by survivors, then HP and armor.
			score += (1 if unit.is_friendly else -1) * (1000 + unit.health + unit.armor)
	var win := board.result == BattleState.Result.FRIENDLY_WIN
	if board.result == BattleState.Result.ONGOING:
		win = score > 0 or (score == 0 and randi() % 2 == 0)
	Rules.settle(left, win, fallen[0], pit)
	Rules.settle(right, not win, fallen[1], pit)
	var victor: Dictionary = left if win else right
	var loser: Dictionary = right if win else left
	var verdict := " by decision" if board.result == BattleState.Result.ONGOING else ""
	return "%s defeated %s%s." % [Lanistas.SCHOOLS[victor.lanista].name, Lanistas.SCHOOLS[loser.lanista].name, verdict]

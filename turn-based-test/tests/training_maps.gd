extends RefCounted

const Arena = preload("res://Scripts/arena.gd")
# These 8x8 layouts have no continuous two-tile-wide route across the arena.
const NARROW := ["Island", "Stalls"]
const NARROW_WEIGHT := 0.2

static func pick(board_seed: int) -> String:
	# Keep map sampling independent from the squad shuffle and move exploration.
	var rng := RandomNumberGenerator.new()
	rng.seed = board_seed ^ 0x4D4150
	var layouts := Arena.LAYOUTS.keys()
	var weights := PackedFloat32Array()
	for layout in layouts:
		weights.append(NARROW_WEIGHT if layout in NARROW else 1.0)
	return layouts[rng.rand_weighted(weights)]

# Historical replays omit the seed and always use permanent obstacles.
static func create(layout: String, bounds: Rect2i, obstacle_seed := -1) -> BattleState:
	var costs: Dictionary[Vector2i, int] = {}
	for cell in Arena.obstacle_cells(layout):
		costs[cell] = BattleState.BLOCKED
	var breakable: Array[Vector2i] = []
	if obstacle_seed >= 0:
		breakable = preload("res://Scripts/arena_obstacles.gd").roll(layout, obstacle_seed)
	return BattleState.new(costs, bounds, breakable)

extends RefCounted

const BACKGROUNDS := {
	"Marketplace": {
		"floor": preload("res://data/quick_battle/art/marketplace.png"),
		"obstacle": preload("res://data/quick_battle/art/orange_crate.png"),
		"grid": Color(0.25, 0.13, 0.08, 0.46),
	},
	"Taverna Basement": {
		"floor": preload("res://data/quick_battle/art/taverna_basement.png"),
		"obstacle": preload("res://data/quick_battle/art/wine_barrel.png"),
		"scale": 1.2,
		"grid": Color(1, 0.9, 0.7, 0.32),
	},
	"Favela Ludus": {
		"floor": preload("res://data/quick_battle/art/favela_ludus.png"),
		"obstacle": preload("res://data/quick_battle/art/training_post.png"),
		"scale": 1.5,
		"grid": Color(1, 0.9, 0.7, 0.4),
	},
}

# Rotate each left half to match the opposing spawns.
const LAYOUTS := {
	"Open": [],
	# Split the fight around a solid central island.
	"Island": [Vector2i(3, 3), Vector2i(3, 4), Vector2i(2, 1), Vector2i(2, 6)],
	# Two walls leave a fast two-wide central gate and longer edge routes.
	"Gate": [Vector2i(3, 1), Vector2i(3, 2), Vector2i(3, 5), Vector2i(3, 6)],
	# Staggered screens let units switch lanes in the middle.
	"Switchback": [Vector2i(2, 2), Vector2i(2, 3), Vector2i(3, 5)],
}

static func obstacle_cells(layout: String) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var last := BattleState.DEFAULT_ARENA.end - Vector2i.ONE
	for cell: Vector2i in LAYOUTS[layout]:
		cells.append(cell)
		cells.append(last - cell)
	return cells

extends RefCounted

const PIT := "Underground Pit"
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
	PIT: {
		"floor": preload("res://data/quick_battle/art/underground_pit.png"),
		"obstacle": preload("res://data/quick_battle/art/pit_pillar.svg"),
		"scale": 0.7,
		"grid": Color(0.25, 0.12, 0.05, 0.55),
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
	"Stalls": [Vector2i(2, 1), Vector2i(3, 1), Vector2i(2, 4), Vector2i(3, 4), Vector2i(2, 6)],
	# A stepped central wall leaves two clear rows along each flank.
	"Spine": [Vector2i(3, 2), Vector2i(3, 3), Vector2i(3, 4)],
	# Opposing L-shaped corners frame a wide central fighting area.
	"Courtyard": [Vector2i(2, 1), Vector2i(3, 1), Vector2i(2, 2)],
}

# Existing campaign saves and replay records may still name these layouts.
const RETIRED := {
	"Cellars": [Vector2i(2, 0), Vector2i(2, 1), Vector2i(2, 2), Vector2i(3, 4), Vector2i(3, 5), Vector2i(3, 6)],
	"Barricades": [Vector2i(2, 2), Vector2i(3, 2), Vector2i(3, 3), Vector2i(2, 5), Vector2i(2, 6)],
	"Colonnade": [Vector2i(2, 1), Vector2i(2, 3), Vector2i(2, 5), Vector2i(3, 2), Vector2i(3, 6)],
	"Gauntlet": [Vector2i(2, 1), Vector2i(2, 2), Vector2i(2, 3), Vector2i(3, 3), Vector2i(3, 5), Vector2i(3, 6)],
}

const PROVINCES := {
	"Capua": preload("res://data/quick_battle/art/capua.png"),
	"Coastal Arena": preload("res://data/quick_battle/art/coastal.png"),
	"Garrison": preload("res://data/quick_battle/art/garrison.png"),
}
const LARGE := {
	"Open Sand": [],
	"Twin Columns": [Vector2i(4, 3)],
	"Four Pillars": [Vector2i(3, 3), Vector2i(3, 6)],
	"Broken Colonnade": [Vector2i(3, 1), Vector2i(3, 3), Vector2i(3, 6)],
	"Central Monument": [Vector2i(4, 4), Vector2i(4, 5)],
}

static func campaign_spawn(size: int, friendly: bool, slot: int) -> Vector2i:
	if size == 4:
		return Vector2i(0 if friendly else 9, 2 * slot + (1 if friendly else 2))
	return Vector2i(0, [2, 3, 5][slot]) if friendly else Vector2i(7, [2, 4, 5][slot])

static func obstacle_cells(layout: String) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var large := LARGE.has(layout)
	var last := Vector2i(9, 9) if large else Vector2i(7, 7)
	var half: Array = LARGE[layout] if large else LAYOUTS.get(layout, RETIRED.get(layout))
	for cell: Vector2i in half:
		cells.append(cell)
		cells.append(last - cell)
	return cells

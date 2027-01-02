extends RefCounted

const Arena = preload("res://Scripts/arena.gd")
const ATLAS = preload("res://data/quick_battle/art/arena_obstacles.png")
const BREAKABLE_COLOR := Color("#f3ab49")
const SOLID_COLOR := Color("#92acca")
# Atlas frames in reading order. The first three breakable props already
# have individual sprites and scales in the original arena art.
const SOLID := {
	"Marketplace": 0, "Taverna Basement": 1, "Favela Ludus": 2, Arena.PIT: 3,
	"Capua": 4, "Coastal Arena": 5, "Garrison": 6,
}
const BREAKABLE := {Arena.PIT: 8, "Capua": 9, "Coastal Arena": 10, "Garrison": 11}

# Arena emits each cell immediately followed by its rotational counterpart.
# Choose roughly half the pairs without advancing the gameplay or AI RNG.
static func roll(layout: String, obstacle_seed: int) -> Array[Vector2i]:
	var cells := Arena.obstacle_cells(layout)
	var chosen: Array[Vector2i] = []
	if cells.is_empty() or Arena.RETIRED.has(layout):
		return chosen
	var rng := RandomNumberGenerator.new()
	rng.seed = obstacle_seed
	if cells.size() == 2:
		# Twin Columns has only one pair. Randomize which side can open it.
		chosen.append(cells[rng.randi_range(0, 1)])
		return chosen
	var pairs := range(0, cells.size(), 2)
	var count := rng.randi_range(floori(pairs.size() * 0.5), ceili(pairs.size() * 0.5))
	for i in count:
		var index: int = pairs.pop_at(rng.randi_range(0, pairs.size() - 1))
		chosen.append(cells[index])
		chosen.append(cells[index + 1])
	# Match the order in which the world registers its props.
	return cells.filter(func(cell): return cell in chosen)

static func configure(prop: Sprite2D, venue: String, breakable: bool, tile_size: Vector2i) -> void:
	if breakable and not BREAKABLE.has(venue):
		var art: Dictionary = Arena.BACKGROUNDS[venue]
		prop.texture = art.obstacle
		prop.scale = Vector2.ONE * art.get("scale", 1.0)
	else:
		prop.texture = ATLAS
		prop.hframes = 4
		prop.vframes = 3
		prop.frame = BREAKABLE[venue] if breakable else SOLID[venue]
		prop.scale = Vector2.ONE * (tile_size.x * 1.06 / prop.get_rect().size.x)
		prop.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	# Anchor the foot of the prop to the tile without moving its sort point.
	prop.offset.y = (tile_size.y / prop.scale.y - prop.get_rect().size.y) * 0.5

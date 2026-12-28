extends Node

const CLASSES := ["Dimachaerus", "Retiarius", "Thraex", "Secutor", "Murmillo", "Hoplomachus"]
const NAMES := ["Marcus", "Titus", "Quintus", "Lucius", "Gaius", "Decimus", "Felix", "Aulus",
	"Cassius", "Brutus", "Julius", "Cato", "Flavius", "Paulus", "Maximus", "Severus",
	"Rufus", "Drusus", "Marius", "Nero", "Varro", "Octavius", "Tiberius", "Antonius", "Silvanus"]
const INJURIES := ["Healthy", "Laceration · −20% HP", "Dislocation · −1 Move, −2 Init", "Arm injury · −20% ATK"]
const TARGET := 5
const CAPACITY := 24
const PRICE := 100
const ARENA := preload("res://Scripts/arena.gd")
const VENUES := {
	"Marketplace": ["Stalls", "Island", "Barricades"],
	"Taverna Basement": ["Cellars", "Gate", "Stalls"],
	"Favela Ludus": ["Barricades", "Switchback", "Gate"],
	ARENA.PIT: ["Colonnade", "Gauntlet"],
}
const HUB := "res://scenes/ludus.tscn"
var save_path := "user://act2.save"
var data: Dictionary = {}
var fighting := false
var save_error := false

func _ready() -> void:
	restore()

func restore() -> void:
	if not FileAccess.file_exists(save_path):
		return
	var file := FileAccess.open(save_path, FileAccess.READ)
	if file:
		var saved = file.get_var()
		if saved is Dictionary and saved.get("version") == 1:
			data = saved
			if editable() and not recoverable(distinct(), data.gold, data.offer, data.roster.size()):
				data.status = "lost"
			return
	save_error = true

func save() -> void:
	var file := FileAccess.open(save_path + ".tmp", FileAccess.WRITE)
	save_error = true
	if not file:
		return
	file.store_var(data)
	file.flush()
	if file.get_error() != OK:
		return
	file.close()
	save_error = DirAccess.rename_absolute(save_path + ".tmp", save_path) != OK

func new_run() -> void:
	data = {"version":1, "gold":100, "wins":0, "battles":0, "next_id":1, "roster":{},
		"squad":[], "offer":"", "status":"active", "pending":false, "report":""}
	for role in draw_classes(4):
		recruit(role)
		if data.squad.size() < 3:
			data.squad.append(data.next_id - 1)
	roll_encounter()
	save()

func draw_classes(count: int) -> Array:
	var pool := CLASSES.duplicate()
	pool.shuffle()
	return pool.slice(0, count)

func roll_encounter() -> void:
	data.enemies = draw_classes(3)
	if (data.battles + 1) % 4 == 0:
		data.venue = ARENA.PIT
	else:
		var venues := VENUES.keys()
		venues.erase(ARENA.PIT)
		venues.erase(data.get("venue", ""))
		data.venue = venues.pick_random()
	data.layout = VENUES[data.venue].pick_random()

func sine_missio() -> bool:
	return data.venue == ARENA.PIT

func recruit(role: String) -> void:
	var names := NAMES.duplicate()
	for g in data.roster.values():
		names.erase(g.title)
	data.roster[data.next_id] = {"title":names.pick_random(), "role":role, "injury":0}
	data.next_id += 1

func editable() -> bool:
	return data.status == "active" and not data.pending

func recoverable(roles: Array, gold: int, offer: String, count: int) -> bool:
	var missing := maxi(0, 3 - roles.size())
	if CAPACITY - count < missing:
		return false
	var available := int(gold / PRICE) + int(offer != "" and offer not in roles)
	return available >= missing

func can_hire(role: String, free_offer := false) -> bool:
	if not editable() or data.roster.size() >= CAPACITY or role not in CLASSES:
		return false
	if free_offer and data.offer != role:
		return false
	var balance: int = data.gold - (0 if free_offer else PRICE)
	var roles := distinct()
	if role not in roles:
		roles.append(role)
	return balance >= 0 and recoverable(roles, balance, "" if free_offer else data.offer, data.roster.size() + 1)

func hire(role: String, free_offer := false) -> void:
	if not can_hire(role, free_offer):
		return
	if free_offer:
		data.offer = ""
	else:
		data.gold -= PRICE
	recruit(role)
	save()

func distinct(exclude := -1) -> Array:
	var roles := []
	for id in data.roster:
		var role = data.roster[id].role
		if id != exclude and role not in roles:
			roles.append(role)
	return roles

func sale_price(id: int) -> int:
	return 25 if data.roster[id].injury == 0 else 10

func sell(id: int) -> void:
	dismiss(id, false)

func dismiss(id: int, emancipate: bool) -> void:
	if not editable() or not data.roster.has(id) or distinct(id).size() < 3:
		return
	if not emancipate:
		data.gold += sale_price(id)
	data.squad.erase(id)
	data.roster.erase(id)
	if emancipate:
		data.inspired = data.roster.keys()
	save()

func can_select(id: int) -> bool:
	if not editable() or not data.roster.has(id) or data.squad.size() >= 3:
		return false
	for other in data.squad:
		if data.roster[other].role == data.roster[id].role:
			return false
	return true

func toggle(id: int) -> void:
	if not editable():
		return
	if id in data.squad:
		data.squad.erase(id)
	elif can_select(id):
		data.squad.append(id)
	save()

func stats(id: int) -> ClassData:
	var g: Dictionary = data.roster[id]
	var base: ClassData = load("res://data/classes/%s.tres" % g.role)
	var unit := base.duplicate() as ClassData
	if g.injury:
		unit.injury_description = INJURIES[g.injury]
	match g.injury:
		1: unit.max_hp = floori(unit.max_hp * 0.8)
		2:
			unit.move_range = maxi(1, unit.move_range - 1)
			unit.initiative -= 2
		3: unit.attack_damage = floori(unit.attack_damage * 0.8)
	if id in data.get("inspired", []):
		unit.max_hp += 2
	return unit

func deploy() -> void:
	if data.status != "active" or data.squad.size() != 3:
		return
	data.pending = true
	save()
	if save_error:
		return
	fighting = true
	get_tree().change_scene_to_file("res://scenes/world.tscn")

func resolve(won: bool, fallen: Array) -> void:
	if not data.pending:
		return
	fighting = false
	data.pending = false
	data.erase("inspired")
	data.battles += 1
	data.wins += int(won)
	var reward := 50 if won else 10
	data.gold += reward
	var lines := ["%s    +%d Sestertii" % ["Victory" if won else "Defeat", reward]]
	for id in data.roster.keys():
		var g: Dictionary = data.roster[id]
		if id not in data.squad and g.injury:
			g.injury = 0
			lines.append(g.title + " recovered.")
		elif id in data.squad and id in fallen:
			if sine_missio() or g.injury:
				lines.append(g.title + " died permanently.")
				data.roster.erase(id)
				data.squad.erase(id)
			else:
				g.injury = randi_range(1, 3)
				lines.append(g.title + " • " + INJURIES[g.injury])
	if data.battles % 3 == 0:
		data.offer = CLASSES.pick_random()
		lines.append("Free recruit available • " + data.offer)
	if data.wins >= TARGET:
		data.status = "complete"
	elif not recoverable(distinct(), data.gold, data.offer, data.roster.size()):
		data.status = "lost"
	else:
		roll_encounter()
	data.report = "\n".join(lines)
	save()

extends Node

const CLASSES := ["Dimachaerus", "Retiarius", "Thraex", "Secutor", "Murmillo", "Hoplomachus"]
const NAMES := ["Marcus", "Titus", "Quintus", "Lucius", "Gaius", "Decimus", "Felix", "Aulus",
	"Cassius", "Brutus", "Julius", "Cato", "Flavius", "Paulus", "Maximus", "Severus",
	"Rufus", "Drusus", "Marius", "Nero", "Varro", "Octavius", "Tiberius", "Antonius", "Silvanus"]
const INJURIES := ["Healthy", "Laceration · −20% HP", "Dislocation · −1 Move, −2 Init", "Arm injury · −20% ATK"]
var start_settings = preload("res://data/campaign_start.tres")
const NEW_CLASSES := ["Sagittarius", "Laquearius", "Scissor", "Velites", "Provocator"]
const CHAMPIONS := ["Provocator", "Hoplomachus", "Sagittarius", "Laquearius"]
const TARGET := 5
const TREATMENT := 40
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
			for g in data.roster.values():
				g.merge({"xp":6 if provincial() else 0, "trained":false})
			if provincial() and data.has("choices") and not data.has("veterans"):
				for choice in data.choices:
					assign_veterans(choice)
				data.veterans = data.choices[data.selected].veterans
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

func provincial() -> bool:
	return data.get("act", 2) == 3

func team_size() -> int:
	return 4 if provincial() else 3

func pool_classes() -> Array:
	return CLASSES + NEW_CLASSES if provincial() else CLASSES

func price(role: String) -> int:
	return 150 if role in NEW_CLASSES else PRICE

func new_run(act: int = 0) -> void:
	if act == 0:
		act = start_settings.starting_act
	data = {"act":act, "version":1, "gold":100, "wins":0, "battles":0, "next_id":1, "roster":{},
		"squad":[], "offer":"", "status":"active", "pending":false, "report":""}
	for role in draw_classes(4):
		recruit(role)
		if provincial():
			data.roster[data.next_id - 1].xp = start_settings.act_3_starting_xp
		if data.squad.size() < team_size():
			data.squad.append(data.next_id - 1)
	roll_encounter()
	save()

func draw_classes(count: int) -> Array:
	var pool := pool_classes().duplicate()
	pool.shuffle()
	return pool.slice(0, count)

func release_for_invitation(id: int) -> void:
	if not provincial() and data.status == "complete" and data.roster.size() == CAPACITY and data.roster.has(id):
		data.gold += sale_price(id)
		data.squad.erase(id)
		data.roster.erase(id)
		save()

func advance(role: String) -> void:
	if provincial() or data.status != "complete" or role not in NEW_CLASSES or data.roster.size() >= CAPACITY:
		return
	data.act = 3
	data.status = "active"
	data.act_start = data.battles
	data.wins = 0
	data.report = ""
	recruit(role)
	data.squad.append(data.next_id - 1)
	if recoverable(distinct(), data.gold, data.offer, data.roster.size()):
		roll_encounter()
	else:
		data.status = "lost"
	save()

func championship() -> bool:
	return provincial() and data.wins >= 7

func select_encounter(index: int) -> void:
	if not editable() or not provincial() or index < 0 or index >= data.choices.size():
		return
	data.selected = index
	data.merge(data.choices[index], true)
	save()

func assign_veterans(choice: Dictionary) -> void:
	var roles: Array = choice.enemies.duplicate()
	roles.shuffle()
	choice.veterans = roles.slice(0, 4 if championship() else int(data.wins / 2))

func roll_encounter() -> void:
	if provincial():
		if championship():
			data.choices = [{"enemies":CHAMPIONS, "venue":"Capua", "layout":"Four Pillars"}]
		else:
			var venues := ARENA.PROVINCES.keys()
			var layouts := ARENA.LARGE.keys()
			venues.shuffle()
			layouts.shuffle()
			data.choices = []
			for i in 2:
				var enemies := draw_classes(4)
				if i == 1 and enemies.all(func(role): return role in data.choices[0].enemies):
					enemies[0] = pool_classes().filter(func(role): return role not in enemies).pick_random()
				data.choices.append({"venue":venues[i], "layout":layouts[i], "enemies":enemies})
		for choice in data.choices:
			assign_veterans(choice)
		data.selected = 0
		data.merge(data.choices[0], true)
		return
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
	data.roster[data.next_id] = {"title":names.pick_random(), "role":role, "injury":0, "xp":0, "trained":false}
	data.next_id += 1

func editable() -> bool:
	return data.status == "active" and not data.pending

func recoverable(roles: Array, gold: int, offer: String, count: int) -> bool:
	var missing := maxi(0, team_size() - roles.size())
	if CAPACITY - count < missing:
		return false
	var available := int(gold / PRICE) + int(offer != "" and offer not in roles)
	return available >= missing

func can_hire(role: String, free_offer := false) -> bool:
	if not editable() or data.roster.size() >= CAPACITY or role not in pool_classes():
		return false
	if free_offer and data.offer != role:
		return false
	var balance: int = data.gold - (0 if free_offer else price(role))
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
		data.gold -= price(role)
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
	if data.roster[id].trained:
		return 50 if not data.roster[id].injury else 25
	return 25 if data.roster[id].injury == 0 else 10

func sell(id: int) -> void:
	dismiss(id, false)

func dismiss(id: int, emancipate: bool) -> void:
	if not editable() or not data.roster.has(id) or distinct(id).size() < team_size():
		return
	if not emancipate:
		data.gold += sale_price(id)
	data.squad.erase(id)
	data.roster.erase(id)
	if emancipate:
		data.inspired = data.roster.keys()
	save()

func can_select(id: int) -> bool:
	if not editable() or not data.roster.has(id) or data.squad.size() >= team_size():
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

func can_train(id: int) -> bool:
	if not provincial() or not editable() or not data.roster.has(id):
		return false
	var g: Dictionary = data.roster[id]
	return not g.trained and g.xp >= 6 and data.gold >= 100 and recoverable(distinct(), data.gold - 100, data.offer, data.roster.size())

func train(id: int) -> void:
	if can_train(id):
		data.gold -= 100
		data.roster[id].trained = true
		save()

func can_treat(id: int) -> bool:
	return provincial() and editable() and data.roster.has(id) and data.roster[id].injury != 0 and data.gold >= TREATMENT and recoverable(distinct(), data.gold - TREATMENT, data.offer, data.roster.size())

func treat(id: int) -> void:
	if can_treat(id):
		data.gold -= TREATMENT
		data.roster[id].injury = 0
		save()

func reward_for(won: bool) -> int:
	if not provincial():
		return 50 if won else 10
	if championship() and won:
		return 250
	return 100 if won else 25

func stats(id: int, base: ClassData = null) -> ClassData:
	var g: Dictionary = data.roster[id]
	if base == null:
		base = load("res://data/classes/%s.tres" % g.role)
	var unit := base.duplicate() as ClassData
	unit.trained = g.trained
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
	if data.status != "active" or data.squad.size() != team_size():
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
	var reward := reward_for(won)
	data.wins += int(won)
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
		if id in data.squad:
			var before: int = g.xp
			g.xp = mini(15, before + 1 + int(won) + int(id not in fallen))
			var ready := "  •  Training available" if provincial() and not g.trained and before < 6 and g.xp >= 6 else ""
			lines.append("%s   +%d XP   (%d/15)%s" % [g.title, g.xp - before, g.xp, ready])
	if data.battles % 3 == 0:
		data.offer = pool_classes().pick_random()
		lines.append("Free recruit available • " + data.offer)
	if data.wins >= (8 if provincial() else TARGET):
		data.status = "complete"
	elif not recoverable(distinct(), data.gold, data.offer, data.roster.size()):
		data.status = "lost"
	else:
		roll_encounter()
	data.report = "\n".join(lines)
	save()

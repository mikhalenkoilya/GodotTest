extends Node

const Rules = preload("res://Scripts/ludus_rules.gd")
const Round = preload("res://Scripts/campaign_round.gd")
const Lanistas = Rules.Lanistas
const CLASSES = Rules.CLASSES
const NEW_CLASSES = Rules.NEW_CLASSES
const INJURIES = Rules.INJURIES
const CAPACITY = Rules.CAPACITY
const TARGET := 5
var start_settings = preload("res://data/campaign_start.tres")
const ARENA := preload("res://Scripts/arena.gd")
const VENUES := {
	"Marketplace": ["Stalls", "Island"],
	"Taverna Basement": ["Gate", "Stalls"],
	"Favela Ludus": ["Courtyard", "Switchback", "Gate"],
	ARENA.PIT: ["Spine", "Open"],
}
const HUB := "res://scenes/ludus.tscn"
var save_path := "user://act2.save"
var data: Dictionary = {}
var fighting := false
var save_error := false
var choosing_lanista := false

func _ready() -> void:
	restore()

func restore() -> void:
	if not FileAccess.file_exists(save_path):
		return
	var file := FileAccess.open(save_path, FileAccess.READ)
	if file:
		var saved = file.get_var()
		if saved is Dictionary and saved.get("version") in [1, 2]:
			data = saved
			data.merge({"act":2})
			for g in data.roster.values():
				g.merge({"xp":6 if provincial() else 0, "trained":false})
			if data.version == 1:
				_upgrade_save()
			if editable() and not Rules.can_spend(data, 0):
				data.status = "lost"
			save_error = false
			return
	save_error = true

func _upgrade_save() -> void:
	data.version = 2
	data.lanista = maxi(0, start_settings.starting_lanista)
	Round.create_rivals(data, start_settings.act_3_starting_xp)
	Round.prepare_rivals(data)
	Round.schedule(data, championship())
	# Keep the already promised encounter, including an interrupted battle.
	var foe := opponent()
	if data.get("enemies", []).size() == team_size():
		foe.squad = []
		for role in data.enemies:
			var id := -1
			for candidate in foe.roster:
				if foe.roster[candidate].role == role:
					id = candidate
					break
			if id == -1:
				id = Rules.recruit(foe, role)
			foe.roster[id].trained = role in data.get("veterans", [])
			foe.squad.append(id)
	for choice in data.get("choices", []):
		choice.erase("enemies")
		choice.erase("veterans")
	data.erase("enemies")
	data.erase("veterans")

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
	return Rules.team_size(data.act)

func pool_classes() -> Array:
	return Rules.pool(data.act)

func price(role: String) -> int:
	return Rules.price(data, role)

func request_new_run() -> void:
	choosing_lanista = start_settings.starting_lanista < 0
	if not choosing_lanista:
		new_run()

func new_run(act: int = 0, lanista: int = -1) -> void:
	if act == 0:
		act = start_settings.starting_act
	if lanista < 0:
		lanista = maxi(0, start_settings.starting_lanista)
	choosing_lanista = false
	fighting = false
	data = Rules.create(lanista, act, start_settings.act_3_starting_xp)
	data.merge({"version":2, "status":"active", "pending":false, "report":""})
	Round.create_rivals(data, start_settings.act_3_starting_xp)
	Round.prepare_rivals(data)
	roll_encounter()
	save()

func opponent() -> Dictionary:
	return data.rivals[data.opponent]

func release_for_invitation(id: int) -> void:
	if not provincial() and data.status == "complete" and data.roster.size() == CAPACITY and data.roster.has(id):
		Rules.dismiss(data, id, false)
		save()

func advance(role: String) -> void:
	if provincial() or data.status != "complete" or role not in NEW_CLASSES or data.roster.size() >= CAPACITY:
		return
	data.status = "active"
	data.report = ""
	for school in [data] + data.rivals.values():
		school.act = 3
		school.act_start = school.battles
		school.wins = 0
		if school.roster.size() >= CAPACITY:
			Rules.dismiss(school, school.roster.keys().back(), false)
		var recruit_role: String = role if school.lanista == data.lanista else NEW_CLASSES.pick_random()
		school.squad.append(Rules.recruit(school, recruit_role))
	Round.prepare_rivals(data)
	if Rules.can_spend(data, 0):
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

func roll_encounter() -> void:
	Round.schedule(data, championship())
	data.obstacle_seed = randi()
	if provincial():
		if championship():
			data.choices = [{"venue":"Capua", "layout":"Four Pillars"}]
		else:
			var venues := ARENA.PROVINCES.keys()
			var layouts := ARENA.LARGE.keys()
			venues.shuffle()
			layouts.shuffle()
			data.choices = []
			for i in 2:
				data.choices.append({"venue":venues[i], "layout":layouts[i]})
		data.selected = 0
		data.merge(data.choices[0], true)
		return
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
	Rules.recruit(data, role)

func editable() -> bool:
	return data.status == "active" and not data.pending

func can_hire(role: String, free_offer := false) -> bool:
	return editable() and Rules.can_hire(data, role, free_offer)

func hire(role: String, free_offer := false) -> void:
	if can_hire(role, free_offer):
		Rules.hire(data, role, free_offer)
		save()

func distinct(exclude := -1) -> Array:
	return Rules.distinct(data, exclude)

func sale_price(id: int) -> int:
	return Rules.sale_price(data, id)

func sell(id: int) -> void:
	dismiss(id, false)

func dismiss(id: int, emancipate: bool) -> void:
	if not editable() or not data.roster.has(id) or distinct(id).size() < team_size():
		return
	Rules.dismiss(data, id, emancipate)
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
	return editable() and data.roster.has(id) and Rules.can_train(data, id)

func train(id: int) -> void:
	if can_train(id):
		Rules.train(data, id)
		save()

func can_treat(id: int) -> bool:
	return editable() and data.roster.has(id) and Rules.can_treat(data, id)

func treat(id: int) -> void:
	if can_treat(id):
		Rules.treat(data, id)
		save()

func reward_for(won: bool) -> int:
	return Rules.reward(data.act, won, championship())

func stats(id: int, base: ClassData = null) -> ClassData:
	return Rules.stats(data, id, base)

func deploy() -> void:
	if data.status != "active" or data.squad.size() != team_size():
		return
	data.pending = true
	save()
	if save_error:
		return
	fighting = true
	get_tree().change_scene_to_file("res://scenes/world.tscn")

func resolve(won: bool, fallen: Array, enemy_fallen: Array = []) -> void:
	if not data.pending:
		return
	fighting = false
	data.pending = false
	var final := championship()
	var pit := sine_missio()
	var lines := Rules.settle(data, won, fallen, pit, final)
	var rival := opponent()
	Rules.settle(rival, not won, enemy_fallen, pit, final)
	lines[0] += "    •    vs " + Lanistas.SCHOOLS[rival.lanista].name
	lines.append("\nElsewhere in the arenas")
	for pair in data.pairings:
		lines.append(Round.simulate(data.rivals[pair[0]], data.rivals[pair[1]], data.layout, randi(), pit))
	lines.append_array(Round.prepare_rivals(data))
	if data.wins >= (8 if provincial() else TARGET):
		data.status = "complete"
	elif not Rules.can_spend(data, 0):
		data.status = "lost"
	else:
		roll_encounter()
	data.report = "\n".join(lines)
	save()

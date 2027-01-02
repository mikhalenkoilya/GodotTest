extends RefCounted

# A school is plain save data. These operations apply equally to the player
# and rivals and never write a save while a round is being settled.
const Lanistas = preload("res://Scripts/lanistas.gd")
const CLASSES := ["Dimachaerus", "Retiarius", "Thraex", "Secutor", "Murmillo", "Hoplomachus"]
const NEW_CLASSES := ["Sagittarius", "Laquearius", "Scissor", "Velites", "Provocator"]
const NAMES := ["Marcus", "Titus", "Quintus", "Lucius", "Gaius", "Decimus", "Felix", "Aulus",
	"Cassius", "Brutus", "Julius", "Cato", "Flavius", "Paulus", "Maximus", "Severus",
	"Rufus", "Drusus", "Marius", "Nero", "Varro", "Octavius", "Tiberius", "Antonius", "Silvanus"]
const INJURIES := ["Healthy", "Laceration · −20% HP", "Dislocation · −1 Move, −2 Init", "Arm injury · −20% ATK"]
const CAPACITY := 24
const TREATMENT := 40
const TRAINING := 100

static func pool(act: int) -> Array:
	return CLASSES + NEW_CLASSES if act == 3 else CLASSES

static func team_size(act: int) -> int:
	return 4 if act == 3 else 3

static func create(id: int, act: int, xp: int) -> Dictionary:
	var school := {"lanista":id, "act":act, "roster":{}, "squad":[], "gold":100,
		"wins":0, "battles":0, "offer":"", "next_id":1}
	for role in Lanistas.starting_roles(id, pool(act)):
		var fighter := recruit(school, role)
		if act == 3:
			school.roster[fighter].xp = xp
		if school.squad.size() < team_size(act):
			school.squad.append(fighter)
	return school

static func recruit(school: Dictionary, role: String) -> int:
	var names := NAMES.duplicate()
	for g in school.roster.values():
		names.erase(g.title)
	var id: int = school.next_id
	school.roster[id] = {"title":names.pick_random(), "role":role, "injury":0, "xp":0, "trained":false}
	school.next_id += 1
	return id

static func distinct(school: Dictionary, exclude := -1) -> Array:
	var roles := []
	for id in school.roster:
		var role: String = school.roster[id].role
		if id != exclude and role not in roles:
			roles.append(role)
	return roles

static func price(school: Dictionary, role: String) -> int:
	var full := 150 if role in NEW_CLASSES else 100
	if Lanistas.specializes(school.lanista, role):
		return int(full * (100 - Lanistas.DISCOUNT_PERCENT) / 100)
	return full

# Count each distinct class once. A duplicate offer or two copies of the
# cheapest specialist cannot fill two missing slots.
static func recoverable(school: Dictionary, roles: Array, gold: int, offer: String, count: int) -> bool:
	var missing := maxi(0, team_size(school.act) - roles.size())
	if gold < 0 or CAPACITY - count < missing:
		return false
	if missing == 0:
		return true
	var costs := []
	for role in pool(school.act):
		if role not in roles:
			costs.append(0 if role == offer else price(school, role))
	costs.sort()
	for i in missing:
		gold -= costs[i]
	return gold >= 0

static func can_spend(school: Dictionary, amount: int) -> bool:
	return recoverable(school, distinct(school), school.gold - amount, school.offer, school.roster.size())

static func can_hire(school: Dictionary, role: String, free := false) -> bool:
	if school.roster.size() >= CAPACITY or role not in pool(school.act) or (free and role != school.offer):
		return false
	var roles := distinct(school)
	if role not in roles:
		roles.append(role)
	var balance: int = school.gold - (0 if free else price(school, role))
	return recoverable(school, roles, balance, "" if free else school.offer, school.roster.size() + 1)

static func hire(school: Dictionary, role: String, free := false) -> void:
	if free:
		school.offer = ""
	else:
		school.gold -= price(school, role)
	recruit(school, role)

static func sale_price(school: Dictionary, id: int) -> int:
	var g: Dictionary = school.roster[id]
	if g.trained:
		return 25 if g.injury else 50
	return 10 if g.injury else 25

static func dismiss(school: Dictionary, id: int, emancipate: bool) -> void:
	if not emancipate:
		school.gold += sale_price(school, id)
	school.squad.erase(id)
	school.roster.erase(id)
	if emancipate:
		school.inspired = school.roster.keys()

static func can_train(school: Dictionary, id: int) -> bool:
	var g: Dictionary = school.roster[id]
	return school.act == 3 and not g.trained and g.xp >= 6 and can_spend(school, TRAINING)

static func train(school: Dictionary, id: int) -> void:
	school.gold -= TRAINING
	school.roster[id].trained = true

static func can_treat(school: Dictionary, id: int) -> bool:
	return school.act == 3 and school.roster[id].injury != 0 and can_spend(school, TREATMENT)

static func treat(school: Dictionary, id: int) -> void:
	school.gold -= TREATMENT
	school.roster[id].injury = 0

static func stats(school: Dictionary, id: int, base: ClassData = null) -> ClassData:
	var g: Dictionary = school.roster[id]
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
	if id in school.get("inspired", []):
		unit.max_hp += 2
	return unit

static func reward(act: int, won: bool, final := false) -> int:
	if act != 3:
		return 50 if won else 10
	if final and won:
		return 250
	return 100 if won else 25

static func settle(school: Dictionary, won: bool, fallen: Array, pit: bool, final := false) -> Array:
	school.erase("inspired")
	school.battles += 1
	var purse := reward(school.act, won, final)
	school.wins += int(won)
	school.gold += purse
	var lines := ["%s    +%d Sestertii" % ["Victory" if won else "Defeat", purse]]
	for id in school.roster.keys():
		var g: Dictionary = school.roster[id]
		if id not in school.squad:
			if g.injury:
				g.injury = 0
				lines.append(g.title + " recovered.")
			continue
		if id in fallen:
			if pit or g.injury:
				lines.append(g.title + " died permanently.")
				school.roster.erase(id)
				school.squad.erase(id)
				continue
			g.injury = randi_range(1, 3)
			lines.append(g.title + " • " + INJURIES[g.injury])
		var before: int = g.xp
		g.xp = mini(15, before + 1 + int(won) + int(id not in fallen))
		var ready := "  •  Training available" if school.act == 3 and not g.trained and before < 6 and g.xp >= 6 else ""
		lines.append("%s   +%d XP   (%d/15)%s" % [g.title, g.xp - before, g.xp, ready])
	if school.battles % 3 == 0:
		school.offer = pool(school.act).pick_random()
		lines.append("Free recruit available • " + school.offer)
	return lines

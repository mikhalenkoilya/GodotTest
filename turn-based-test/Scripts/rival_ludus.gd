extends RefCounted

const Rules = preload("res://Scripts/ludus_rules.gd")

# Manage the CPU before scouting opens. No decision depends on the player's
# picks. A school may field injured veterans, but prefers to let them rest.
static func prepare(school: Dictionary) -> int:
	var size := Rules.team_size(school.act)
	var roles := Rules.distinct(school)
	var pool := Rules.pool(school.act).duplicate()
	pool.shuffle()
	var missing := pool.filter(func(role): return role not in roles)
	missing.sort_custom(func(a, b): return Rules.price(school, a) < Rules.price(school, b))
	# Cheap missing classes first. Never spend the emergency safety net on
	# duplicates, bench depth, training, or replacing a merely injured unit.
	var emergency := 0
	if roles.size() < size and school.offer in missing:
		missing.erase(school.offer)
		Rules.hire(school, school.offer, true)
	while Rules.distinct(school).size() < size:
		var role: String = missing.pop_front()
		if school.gold >= Rules.price(school, role):
			Rules.hire(school, role)
		else:
			Rules.recruit(school, role)
			emergency += 1
	if school.offer != "" and Rules.can_hire(school, school.offer, true):
		missing.erase(school.offer)
		Rules.hire(school, school.offer, true)
	_manage_reserves(school, size)
	var candidates: Array = school.roster.keys()
	candidates.shuffle()
	candidates.sort_custom(func(a, b): return _priority(school, a) > _priority(school, b))
	var healthy := []
	for id in candidates:
		var g: Dictionary = school.roster[id]
		if not g.injury and g.role not in healthy:
			healthy.append(g.role)
	if healthy.size() < size:
		for id in candidates:
			var g: Dictionary = school.roster[id]
			if g.role not in healthy and Rules.can_treat(school, id):
				Rules.treat(school, id)
				healthy.append(g.role)
				if healthy.size() == size:
					break
	if healthy.size() < size or school.roster.size() == size:
		for role in missing:
			if Rules.can_hire(school, role):
				Rules.hire(school, role)
				break
	choose_squad(school)
	for id in school.squad:
		if Rules.can_train(school, id):
			Rules.train(school, id)
	return emergency

static func _priority(school: Dictionary, id: int) -> int:
	var g: Dictionary = school.roster[id]
	return int(g.trained) * 40 + g.xp - int(g.injury != 0) * 100

static func _manage_reserves(school: Dictionary, size: int) -> void:
	if school.roster.size() <= size + 1:
		return
	var reserve := -1
	for id in school.roster:
		var g: Dictionary = school.roster[id]
		var others := Rules.distinct(school, id)
		if others.size() < size or (g.role not in others and school.roster.size() <= size + 3):
			continue
		if reserve == -1 or _priority(school, id) < _priority(school, reserve):
			reserve = id
	if reserve != -1:
		# Keep a reserve for replacements. Wealthier schools can forgo the
		# sale proceeds and inspire the remaining fighters instead.
		Rules.dismiss(school, reserve, school.gold >= Rules.TRAINING)

static func choose_squad(school: Dictionary) -> void:
	var candidates: Array = school.roster.keys()
	candidates.shuffle()
	candidates.sort_custom(func(a, b): return _priority(school, a) > _priority(school, b))
	school.squad = []
	var picked := []
	for id in candidates:
		var role: String = school.roster[id].role
		if role in picked:
			continue
		school.squad.append(id)
		picked.append(role)
		if picked.size() == Rules.team_size(school.act):
			break
	school.squad.shuffle()

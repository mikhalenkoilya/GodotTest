extends RefCounted

# Stable IDs are stored in the save and in campaign_start.tres.
enum Id { CASSIUS, FABIUS, AURELIUS, BRUTUS, DECIMUS, VALERIUS }

const DISCOUNT_PERCENT := 10
const GROUPS := {
	"Medium": ["Thraex", "Secutor", "Scissor"],
	"Heavy": ["Murmillo", "Hoplomachus", "Provocator"],
	"Light": ["Retiarius", "Dimachaerus", "Sagittarius", "Velites", "Laquearius"],
}
const SCHOOLS := [
	{"name":"Cassius", "origin":"Gallic raider", "role":"Thraex", "group":"Medium"},
	{"name":"Fabius", "origin":"Roman legionary", "role":"Murmillo", "group":"Heavy"},
	{"name":"Aurelius", "origin":"Greek sailor", "role":"Retiarius", "group":"Light"},
	{"name":"Brutus", "origin":"Thracian mercenary", "role":"Dimachaerus", "group":"Light"},
	{"name":"Decimus", "origin":"Greek hoplite", "role":"Hoplomachus", "group":"Heavy"},
	{"name":"Valerius", "origin":"Roman bounty hunter", "role":"Secutor", "group":"Medium"},
]

static func specializes(id: int, role: String) -> bool:
	return role in GROUPS[SCHOOLS[id].group]

static func describe(id: int) -> String:
	return "%s specialists cost %d%% less to hire." % [SCHOOLS[id].group, DISCOUNT_PERCENT]

static func starting_roles(id: int, pool: Array) -> Array:
	var school: Dictionary = SCHOOLS[id]
	var roles := [school.role]
	for group in GROUPS:
		var options := pool.filter(func(role): return role in GROUPS[group] and role != school.role)
		roles.append(options.pick_random())
	return roles

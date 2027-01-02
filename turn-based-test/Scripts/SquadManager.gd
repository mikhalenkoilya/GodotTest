extends Node

var ai_player := false
var quick_battle := false
var quick_veterans := {true: [], false: []}
var trained_slots := {}
# Restart reloads the scene but keeps the current squads and layout.
var quick_map := ""
var obstacle_seed := randi()
var arena_background := "Marketplace"
var obstacle_map := "Open"
var enemy_squad_classes: Array[String] = []

# Example data structure for your squad
var squad_members: Array[Actor] = []

func _ready() -> void:
	print("✅ SquadManager Autoload is working!")
	# Optional: Ensure random number generation is seeded differently each run
	# randomize() 

func add_to_squad(actor: Actor) -> void:
	if actor and not squad_members.has(actor):
		squad_members.append(actor)
		print("Added ", actor.name, " to squad.")

func remove_from_squad(actor: Actor) -> void:
	squad_members.erase(actor)
	
var available_classes: Array[String] = [
	"res://data/classes/Dimachaerus.tres",
	"res://data/classes/Sagittarius.tres",
	"res://data/classes/Retiarius.tres",
	"res://data/classes/Thraex.tres",
	"res://data/classes/Laquearius.tres",
	"res://data/classes/Secutor.tres",
	"res://data/classes/Hoplomachus.tres",
	"res://data/classes/Scissor.tres",
	"res://data/classes/Velites.tres",
	"res://data/classes/Provocator.tres",
	"res://data/classes/Murmillo.tres",
	"res://data/classes/Crupellarius.tres"
]


var squad_classes: Array[String] = [
	"res://data/classes/Dimachaerus.tres",
	"res://data/classes/Retiarius.tres",
	"res://data/classes/Thraex.tres"
]

func generate_random_unique_squad(count: int) -> Array[String]:
	var pool: Array[String] = available_classes.duplicate()
	pool.shuffle()
	var squad: Array[String] = []
	for i in range(min(count, pool.size())):
		squad.append(pool[i])
	return squad

# 🔄 Enemy generation now uses the same no-duplicates rule
func generate_random_enemy_squad(count: int = 3) -> Array[String]:
	return generate_random_unique_squad(count)

func new_quick_battle() -> void:
	quick_battle = true
	randomize_teams(randi_range(3, 4))

func _eligible_slots(team: Array[String]) -> Array:
	var slots := []
	for i in team.size():
		if get_class_data(i, team).display_name in ClassData.TRAINING:
			slots.append(i)
	slots.shuffle()
	return slots

func randomize_teams(count := 3) -> void:
	quick_map = ""
	obstacle_seed = randi()
	squad_classes = generate_random_unique_squad(count)
	enemy_squad_classes = generate_random_enemy_squad(count)
	quick_veterans = {true: [], false: []}
	if quick_battle and count == 4:
		var allies := _eligible_slots(squad_classes)
		var enemies := _eligible_slots(enemy_squad_classes)
		var limit := mini(allies.size(), enemies.size())
		if limit > 0:
			var veterans := randi_range(1, limit)
			quick_veterans = {true: allies.slice(0, veterans), false: enemies.slice(0, veterans)}

# Get the ClassData resource for a specific squad slot
func get_class_data(slot_index: int, squad: Array[String]) -> ClassData:
	if slot_index >= squad.size():
		push_error("Slot index out of bounds: " + str(slot_index))
		return null
		
	var path = squad[slot_index]
	var loaded_resource = load(path)
	if loaded_resource == null:
		push_error("Failed to load class data at: " + path)
		return null
	return loaded_resource as ClassData

# Cycle to the next or previous class for a specific slot (if used in UI)
func cycle_class(slot_index: int, direction: int, squad: Array[String]) -> void:
	if slot_index >= squad.size():
		return
		
	var current_idx = available_classes.find(squad[slot_index])
	if current_idx == -1:
		current_idx = 0
	
	current_idx += direction
	if current_idx >= available_classes.size():
		current_idx = 0
	elif current_idx < 0:
		current_idx = available_classes.size() - 1
		
	squad[slot_index] = available_classes[current_idx]

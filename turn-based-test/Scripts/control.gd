# res://Scripts/control.gd
extends Control

const CHARACTER_CARD_SCENE = preload("res://scenes/character_card.tscn")

@onready var card_container: HBoxContainer = $VBoxContainer/SquadPanel/CardContainer
@onready var start_battle_button: Button = $VBoxContainer/HBoxContainer/StartBattleButton
@onready var squad_button: Button = $VBoxContainer/HBoxContainer/SquadButton

func _ready() -> void:
	
	if start_battle_button:
		start_battle_button.pressed.connect(_on_start_battle_pressed)
		print("✅ StartBattleButton connected")
	else:
		push_warning("❌ StartBattleButton not found!")
		
	if squad_button:
		squad_button.pressed.connect(_on_squad_button_pressed)
		print("✅ SquadButton connected")
	else:
		push_warning("❌ SquadButton not found! Check the path.")
	
	_spawn_character_cards()

func _spawn_character_cards() -> void:
	for child in card_container.get_children():
		child.queue_free()
	
	var squad_size = SquadManager.squad_classes.size()
	
	for i in range(squad_size):
		var card = CHARACTER_CARD_SCENE.instantiate()
		card_container.add_child(card)
		card.setup(i) 

func _on_start_battle_pressed() -> void:
	print("🚀 Starting Battle...")
	
	# Get the WorldNode to spawn enemies and start TurnManager
	var nodes_in_group = get_tree().get_nodes_in_group("world")
	push_warning("🔍 Debug: Found %d nodes in 'world' group: %s" % [nodes_in_group.size(), nodes_in_group])
	
	if nodes_in_group.size() > 0:
		var world_node = nodes_in_group[0]
		push_warning("✅ Found WorldNode, starting battle...")
		# Call a method on WorldNode to handle enemy spawning and battle initialization
		world_node.start_battle()
	else:
		push_error("❌ WorldNode not found! Cannot start battle.")
		print("💡 Tip: Make sure your world.tscn has a Node2D with group='world' that extends World")
func _on_squad_button_pressed() -> void:
	print("🔄 Squad button pressed!")
	
	# Скрываем/показываем весь SquadPanel, а не только CardContainer
	var squad_panel = $VBoxContainer/SquadPanel
	if squad_panel:
		squad_panel.visible = !squad_panel.visible
		print("🔍 SquadPanel visible: ", squad_panel.visible)
	else:
		card_container.visible = !card_container.visible

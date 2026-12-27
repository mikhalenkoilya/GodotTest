extends Control

@onready var main_menu_container: VBoxContainer = $MainMenuContainer
@onready var options_container: VBoxContainer = $OptionsContainer

func _ready() -> void:
	var ai_player: CheckButton = $OptionsContainer/AIPlayer
	ai_player.button_pressed = SquadManager.ai_player
	ai_player.toggled.connect(func(enabled: bool): SquadManager.ai_player = enabled)

	if main_menu_container:
		main_menu_container.show()
	if options_container:
		options_container.hide()

func _on_set_battle_button_pressed() -> void:
	SquadManager.quick_battle = false
	get_tree().change_scene_to_file("res://scenes/pre_combat_screen.tscn")

func _on_quick_battle_button_pressed() -> void:
	SquadManager.quick_battle = true
	print("⚔️ Quick Battle pressed!")
	SquadManager.randomize_teams()
	print("🎲 Player squad: ", SquadManager.squad_classes)
	get_tree().change_scene_to_file("res://scenes/world.tscn")

func _on_options_button_pressed() -> void:
	main_menu_container.hide()
	options_container.show()

func _on_exit_button_pressed() -> void:
	get_tree().quit()

func _on_back_button_pressed() -> void:
	options_container.hide()
	main_menu_container.show()

extends Control

@onready var main_menu_container: VBoxContainer = $MainMenuContainer
@onready var options_container: VBoxContainer = $OptionsContainer
@onready var quick_battle_button: Button = $MainMenuContainer/QuickBattleButton

func _ready() -> void:
	if main_menu_container:
		main_menu_container.show()
	if options_container:
		options_container.hide()

	# 🆕 Programmatic connection — no reliance on .tscn signal wiring
	if quick_battle_button:
		if not quick_battle_button.pressed.is_connected(_on_quick_battle_button_pressed):
			quick_battle_button.pressed.connect(_on_quick_battle_button_pressed)
	else:
		push_error("❌ QuickBattleButton not found at $MainMenuContainer/QuickBattleButton")

func _on_quick_battle_button_pressed() -> void:
	print("⚔️ Quick Battle pressed!")
	SquadManager.squad_classes = SquadManager.generate_random_unique_squad(3)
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

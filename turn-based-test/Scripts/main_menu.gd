extends Control

@onready var main_menu_container: VBoxContainer = $MainMenuContainer
@onready var options_container: VBoxContainer = $OptionsContainer

func _ready() -> void:
	Campaign.fighting = false
	Campaign.choosing_lanista = false
	$MainMenuContainer/NewCampaign.pressed.connect(_request_new_campaign)
	$ReplaceCampaign.confirmed.connect(_start_new_campaign)
	$MainMenuContainer/Continue.disabled = Campaign.data.is_empty() and not Campaign.save_error
	$MainMenuContainer/Continue.pressed.connect(_continue_campaign)
	var ai_player: CheckButton = $OptionsContainer/AIPlayer
	ai_player.button_pressed = SquadManager.ai_player
	ai_player.toggled.connect(func(enabled: bool): SquadManager.ai_player = enabled)

	if main_menu_container:
		main_menu_container.show()
	if options_container:
		options_container.hide()

func _request_new_campaign() -> void:
	if not Campaign.data.is_empty() or FileAccess.file_exists(Campaign.save_path):
		$ReplaceCampaign.popup_centered()
	else:
		_start_new_campaign()

func _start_new_campaign() -> void:
	Campaign.request_new_run()
	get_tree().change_scene_to_file(Campaign.HUB)

func _continue_campaign() -> void:
	if Campaign.data.get("pending", false):
		Campaign.deploy()
		if Campaign.save_error:
			get_tree().change_scene_to_file(Campaign.HUB)
	else:
		get_tree().change_scene_to_file(Campaign.HUB)

func _on_set_battle_button_pressed() -> void:
	SquadManager.quick_battle = false
	get_tree().change_scene_to_file("res://scenes/pre_combat_screen.tscn")

func _on_quick_battle_button_pressed() -> void:
	SquadManager.new_quick_battle()
	get_tree().change_scene_to_file("res://scenes/world.tscn")

func _on_options_button_pressed() -> void:
	main_menu_container.hide()
	options_container.show()

func _on_exit_button_pressed() -> void:
	get_tree().quit()

func _on_back_button_pressed() -> void:
	options_container.hide()
	main_menu_container.show()

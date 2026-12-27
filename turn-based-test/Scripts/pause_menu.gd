extends CanvasLayer

signal ai_player_changed(enabled: bool)
signal main_menu_requested

@onready var items: VBoxContainer = $Shade/Center/Panel/Items
@onready var ai_player: CheckButton = items.get_node("AIPlayer")

func _ready() -> void:
	items.get_node("Resume").pressed.connect(_resume)
	items.get_node("Restart").pressed.connect(_restart)
	items.get_node("MainMenu").pressed.connect(_main_menu)

func _input(event: InputEvent) -> void:
	if not event is InputEventKey or event.keycode != KEY_ESCAPE or not event.pressed or event.echo:
		return
	get_viewport().set_input_as_handled()
	if visible:
		_resume()
	elif not get_tree().paused:
		get_tree().paused = true
		ai_player.set_pressed_no_signal(SquadManager.ai_player)
		show()
		items.get_node("Resume").grab_focus()

func _resume() -> void:
	hide()
	get_tree().paused = false
	ai_player_changed.emit(ai_player.button_pressed)

func _restart() -> void:
	SquadManager.ai_player = ai_player.button_pressed
	get_tree().paused = false
	get_tree().reload_current_scene()

func _main_menu() -> void:
	SquadManager.ai_player = ai_player.button_pressed
	get_tree().paused = false
	main_menu_requested.emit()

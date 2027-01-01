extends Control

const GOLD := Color("f0c37a")
const IVORY := Color("f6ead4")
const MUTED := Color("c2b9ae")
const RISK := Color("ff9479")
const JADE := Color("9eddbb")
var market := false
var training := false
var scroll_y := 0
var roster_scroll: ScrollContainer
var d: Dictionary
var class_cache: Dictionary[String, ClassData] = {}
var squad_buttons: Dictionary[int, Button] = {}
var squad_label: Label
var risk_label: Label
var deploy_button: Button

func _ready() -> void:
	if Campaign.data.is_empty() and not Campaign.save_error:
		Campaign.new_run()
	var bg := TextureRect.new()
	bg.texture = preload("res://ART/BG.jpg")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.modulate = Color(0.24, 0.21, 0.21)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	refresh()

func panel(rect: Rect2) -> VBoxContainer:
	var panel_node := PanelContainer.new()
	panel_node.position = rect.position
	panel_node.size = rect.size
	var style := StyleBoxFlat.new()
	style.bg_color = Color("19191bf5")
	style.border_color = Color("796143")
	style.set_border_width_all(1)
	style.set_content_margin_all(18)
	panel_node.add_theme_stylebox_override("panel", style)
	$Page.add_child(panel_node)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel_node.add_child(box)
	return box

func row(parent: Node) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	parent.add_child(line)
	return line

func label(parent: Node, value: String, size := 17, color := IVORY) -> Label:
	var item := Label.new()
	item.text = value
	item.add_theme_font_size_override("font_size", size)
	item.add_theme_color_override("font_color", color)
	parent.add_child(item)
	return item

func button(parent: Node, value: String, action: Callable, disabled := false, primary := false) -> Button:
	var btn := Button.new()
	btn.text = value
	btn.disabled = disabled
	btn.custom_minimum_size = Vector2(90, 40)
	btn.add_theme_font_size_override("font_size", 16)
	style_button(btn, primary)
	btn.pressed.connect(action)
	parent.add_child(btn)
	return btn

func style_button(btn: Button, primary: bool) -> void:
	btn.add_theme_color_override("font_color", Color("251a10") if primary else IVORY)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var style := StyleBoxFlat.new()
		style.bg_color = GOLD if primary else Color("423832")
		if state == "hover":
			style.bg_color = style.bg_color.lightened(0.2)
		elif state == "disabled":
			style.bg_color = Color("29282a")
		elif state == "pressed":
			style.bg_color = style.bg_color.darkened(0.2)
		style.set_corner_radius_all(4)
		style.content_margin_left = 12
		style.content_margin_right = 12
		btn.add_theme_stylebox_override(state, style)

func confirm_action(message: String, action: Callable) -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Provincial Arenas" if Campaign.provincial() else "Fighting Pits"
	dialog.dialog_text = message
	dialog.confirmed.connect(action)
	dialog.visibility_changed.connect(func():
		if not dialog.visible:
			dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered()

func refresh() -> void:
	if is_instance_valid(roster_scroll):
		scroll_y = roster_scroll.scroll_vertical
	squad_buttons.clear()
	squad_label = null
	risk_label = null
	deploy_button = null
	if has_node("Page"):
		var old := $Page
		remove_child(old)
		old.queue_free()
	var page := Control.new()
	page.name = "Page"
	add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	d = Campaign.data
	var bar := row(panel(Rect2(36, 30, 1208, 82)))
	label(bar, "ACT III    /    Provincial Arenas" if Campaign.provincial() else "ACT II    /    Fighting Pits", 23, GOLD).size_flags_horizontal = SIZE_EXPAND_FILL
	if not d.is_empty():
		var progress := "%d / %d wins" % [d.wins, 7 if Campaign.provincial() else 5]
		if Campaign.championship():
			progress = "Champion" if d.wins == 8 else "Championship"
		label(bar, "%s   •   %d defeats   •   %d Sestertii" % [progress, d.battles - d.get("act_start", 0) - d.wins, d.gold], 16)
	button(bar, "New campaign", func(): confirm_action("Replace the current campaign and its autosave?", restart))
	button(bar, "Main menu", func(): get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	if Campaign.save_error:
		var warning := panel(Rect2(300, 290, 680, 200))
		label(warning, "Campaign save unavailable", 24, RISK)
		label(warning, "Check access to the save folder before continuing.")
		button(warning, "Retry", retry_save)
		return
	if d.report != "" or d.status != "active":
		results()
		return
	show_roster()
	var side := panel(Rect2(734, 136, 510, 708))
	if training and Campaign.provincial():
		show_training(side)
	elif market:
		show_market(side)
	else:
		preview(side)
	update_squad()

func retry_save() -> void:
	if d.is_empty():
		Campaign.restore()
	else:
		Campaign.save()
	if not Campaign.save_error and Campaign.data.pending:
		Campaign.deploy()
	else:
		refresh()

func restart() -> void:
	Campaign.new_run()
	market = false
	training = false
	refresh()

func results() -> void:
	if d.status == "complete" and not Campaign.provincial():
		invitation()
		return
	var box := panel(Rect2(310, 210, 660, 480))
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	var title := "Battle results"
	if d.status == "complete":
		title = "Act III complete"
	elif d.status == "lost":
		title = "Game over"
	label(box, title, 32, GOLD)
	label(box, d.report, 17)
	if d.status == "active":
		button(box, "Return to Ludus", func():
			d.report = ""
			Campaign.save()
			refresh(), false, true)
	elif d.status == "complete":
		label(box, "Your Ludus has won the provincial championship.\nCampaign progress saved.", 17, JADE)
	else:
		label(box, "You cannot field or hire a full squad of distinct classes.", 18, RISK)

func invitation() -> void:
	var box := panel(Rect2(260, 100, 760, 670))
	label(box, "Act II complete   /   Provincial invitation", 27, GOLD)
	label(box, d.report, 14)
	if d.roster.size() == Campaign.CAPACITY:
		label(box, "Sell one contract to make room for your free gladiator.", 17, MUTED)
		var scroll := ScrollContainer.new()
		scroll.size_flags_vertical = SIZE_EXPAND_FILL
		box.add_child(scroll)
		var list := VBoxContainer.new()
		scroll.add_child(list)
		for id in d.roster:
			var g: Dictionary = d.roster[id]
			button(list, "Sell %s   /   %s   +%d" % [g.title, g.role, Campaign.sale_price(id)], confirm_action.bind("Sell %s permanently?" % g.title, change.bind(Campaign.release_for_invitation.bind(id))))
		return
	label(box, "Choose one free gladiator to enter the 4v4 provincial games.", 18)
	for role in Campaign.NEW_CLASSES:
		var line := row(box)
		var unit := base_class(role)
		portrait(line, unit, 60)
		label(line, attributes(unit), 15).size_flags_horizontal = SIZE_EXPAND_FILL
		button(line, role, confirm_action.bind("Enter Act III with %s?" % role, change.bind(Campaign.advance.bind(role))))

func base_class(role: String) -> ClassData:
	# Keep the class and its art alive across page rebuilds, only while Ludus is open.
	if not class_cache.has(role):
		class_cache[role] = load("res://data/classes/%s.tres" % role)
	return class_cache[role]

func portrait(parent: Node, stats: ClassData, width: int) -> void:
	var art := TextureRect.new()
	art.custom_minimum_size = Vector2(width, width)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.texture = stats.selection_art
	parent.add_child(art)

func attributes(unit: ClassData) -> String:
	return "HP %d   Armor %d   ATK %d   Move %d   Init %d" % [unit.max_hp, unit.max_armor, unit.attack_damage, unit.move_range, unit.initiative]

func show_roster() -> void:
	var box := panel(Rect2(36, 136, 676, 708))
	var header := row(box)
	label(header, "Ludus    %d / 24" % d.roster.size(), 24, GOLD).size_flags_horizontal = SIZE_EXPAND_FILL
	if Campaign.provincial():
		button(header, "Battle preview" if training else "Training", func():
			market = false
			training = not training
			refresh())
	button(header, "Battle preview" if market else "Visit market", func():
		training = false
		market = not market
		refresh())
	squad_label = label(box, "", 16, MUTED)
	if Campaign.provincial():
		label(box, "Infirmary    /    Treat an injury immediately for 40 Sestertii.", 15, JADE)
	roster_scroll = ScrollContainer.new()
	roster_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(roster_scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	roster_scroll.add_child(list)
	for id in d.roster:
		list.add_child(HSeparator.new())
		var line := row(list)
		var g: Dictionary = d.roster[id]
		var stats := Campaign.stats(id, base_class(g.role))
		portrait(line, stats, 82)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = SIZE_EXPAND_FILL
		line.add_child(info)
		label(info, g.title + "   /   " + g.role, 18)
		label(info, "%d/15 XP   •   %s" % [g.xp, "Tier I" if g.trained else ("Training ready" if Campaign.provincial() and g.xp >= 6 else "Base")], 14, GOLD)
		label(info, attributes(stats), 14, MUTED)
		label(info, Campaign.INJURIES[g.injury], 15, RISK if g.injury else JADE)
		if id in d.get("inspired", []):
			label(info, "+2 HP included for next battle", 14, GOLD)
		squad_buttons[id] = button(line, "Select", toggle_fighter.bind(id))
		if Campaign.provincial() and g.injury:
			button(info, "Treat 40", confirm_action.bind("Heal %s for 40 Sestertii?" % g.title, change.bind(Campaign.treat.bind(id))), not Campaign.can_treat(id))
		var price := Campaign.sale_price(id)
		var actions := VBoxContainer.new()
		line.add_child(actions)
		var locked := Campaign.distinct(id).size() < Campaign.team_size()
		button(actions, "Sell %d" % price, confirm_action.bind("Sell %s for %d Sestertii?" % [g.title, price], change.bind(Campaign.sell.bind(id))), locked)
		var message := "Grant %s freedom permanently? No sale income.\nRemaining fighters gain +2 HP for the next battle only.\nThis bonus does not stack." % g.title
		button(actions, "Set free", confirm_action.bind(message, change.bind(Campaign.dismiss.bind(id, true))), locked)
	roster_scroll.set_deferred("scroll_vertical", scroll_y)
	label(box, "Free recruit in %d battle(s)" % (3 - d.battles % 3) if d.offer == "" else "Free recruit available  •  " + d.offer, 17, GOLD)

func toggle_fighter(id: int) -> void:
	Campaign.toggle(id)
	if Campaign.save_error:
		refresh()
	else:
		update_squad()

func update_squad() -> void:
	squad_label.text = "Squad  %d / %d    •    One per class. Bench injuries for one fight." % [d.squad.size(), Campaign.team_size()]
	for id in squad_buttons:
		var btn := squad_buttons[id]
		var chosen: bool = id in d.squad
		var caption := "Bench" if chosen else "Select"
		if btn.text != caption:
			btn.text = caption
			style_button(btn, chosen)
		btn.disabled = not chosen and not Campaign.can_select(id)
	if deploy_button:
		deploy_button.disabled = d.squad.size() != Campaign.team_size()
	if risk_label:
		var at_risk := not injured_squad().is_empty()
		risk_label.text = "Injured fighters risk permanent death." if at_risk else "Select a full squad to deploy."
		risk_label.add_theme_color_override("font_color", RISK if at_risk else MUTED)

func change(action: Callable) -> void:
	action.call()
	refresh()

func show_training(box: VBoxContainer) -> void:
	label(box, "Training    /    Tier I", 24, GOLD)
	label(box, "Requires 6 XP and 100 Sestertii. XP is retained.", 16)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(list)
	for id in d.roster:
		var g: Dictionary = d.roster[id]
		var upgrade: Array = ClassData.TRAINING[g.role]
		list.add_child(HSeparator.new())
		var line := row(list)
		label(line, "%s   /   %s   •   %d XP" % [g.title, g.role, g.xp], 16).size_flags_horizontal = SIZE_EXPAND_FILL
		button(line, "Learned" if g.trained else "Train", confirm_action.bind("Permanently teach %s to %s for 100 Sestertii?" % [upgrade[0], g.title], change.bind(Campaign.train.bind(id))), not Campaign.can_train(id))
		label(list, upgrade[0], 17, JADE if g.trained else GOLD)
		var description := label(list, upgrade[1], 15, MUTED)
		description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label(box, "Tier II unlocks in Act IV.", 16, MUTED)

func show_market(box: VBoxContainer) -> void:
	label(box, "Gladiator market", 24, GOLD)
	var full: bool = d.roster.size() >= Campaign.CAPACITY
	label(box, "Roster full. Sell a fighter to make room." if full else "Hire a gladiator at base level.", 17, MUTED)
	if Campaign.distinct().size() < Campaign.team_size():
		label(box, "Hire missing classes to restore your squad.", 16, GOLD)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(list)
	for role in Campaign.pool_classes():
		var line := row(list)
		portrait(line, base_class(role), 64)
		label(line, role, 19).size_flags_horizontal = SIZE_EXPAND_FILL
		button(line, "Hire %d" % Campaign.price(role), change.bind(Campaign.hire.bind(role)), not Campaign.can_hire(role))
	if d.offer != "":
		button(box, "Claim free " + d.offer, change.bind(Campaign.hire.bind(d.offer, true)), not Campaign.can_hire(d.offer, true), true)
		label(box, "Replaced in %d battle(s)" % (3 - d.battles % 3), 16, MUTED)

func preview(box: VBoxContainer) -> void:
	if Campaign.championship():
		label(box, "Championship    /    4 vs 4", 22, GOLD)
	elif Campaign.provincial():
		var choices := row(box)
		for i in d.choices.size():
			button(choices, d.choices[i].venue, change.bind(Campaign.select_encounter.bind(i)), false, d.selected == i)
	elif Campaign.sine_missio():
		label(box, "SINE MISSIO    /    3 vs 3", 24, RISK)
	else:
		label(box, "Next fight    /    3 vs 3", 24, GOLD)
	label(box, d.venue + "    •    " + d.layout, 18)
	var grid := GridContainer.new()
	grid.columns = 10 if Campaign.provincial() else 8
	grid.add_theme_constant_override("h_separation", 2)
	grid.add_theme_constant_override("v_separation", 2)
	grid.size_flags_horizontal = SIZE_SHRINK_CENTER
	box.add_child(grid)
	var obstacles := Campaign.ARENA.obstacle_cells(d.layout)
	var width := 10 if Campaign.provincial() else 8
	for i in width * width:
		var tile := ColorRect.new()
		tile.custom_minimum_size = Vector2(14, 14) if Campaign.provincial() else Vector2(21, 21)
		tile.color = GOLD if Vector2i(i % width, i / width) in obstacles else Color("494341")
		grid.add_child(tile)
	label(box, "Gold tiles mark obstacles", 14, MUTED).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for role in d.enemies:
		var stats := base_class(role)
		var line := row(box)
		portrait(line, stats, 48 if Campaign.provincial() else 60)
		var info := VBoxContainer.new()
		line.add_child(info)
		if role in d.get("veterans", []):
			var upgrade: Array = ClassData.TRAINING[role]
			var title := label(info, role + "   •   " + upgrade[0], 16, GOLD)
			title.mouse_filter = MOUSE_FILTER_STOP
			title.tooltip_text = upgrade[1]
		else:
			label(info, role, 18)
		label(info, attributes(stats), 15, MUTED)
	label(box, "Victory  +%d    /    Defeat  +%d Sestertii" % [Campaign.reward_for(true), Campaign.reward_for(false)], 16, GOLD)
	if Campaign.sine_missio():
		label(box, "Every knockout means permanent death.", 16, RISK)
	else:
		risk_label = label(box, "", 16)
	deploy_button = button(box, "Enter arena", deploy, false, true)

func injured_squad() -> Array[String]:
	var risk: Array[String] = []
	for id in d.squad:
		if d.roster[id].injury:
			risk.append(d.roster[id].title)
	return risk

func deploy() -> void:
	var risk := injured_squad()
	if Campaign.sine_missio():
		confirm_action("SINE MISSIO — No mercy\nEvery fighter reduced to 0 HP dies permanently,\neven if healthy. Enter the pit?", start_fight)
	elif risk.is_empty():
		start_fight()
	else:
		confirm_action("Injured: %s\nA second knockout means permanent death. Deploy anyway?" % ", ".join(risk), start_fight)

func start_fight() -> void:
	Campaign.deploy()
	if Campaign.save_error:
		refresh()

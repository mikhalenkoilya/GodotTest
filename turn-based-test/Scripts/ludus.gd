extends Control

const GOLD := Color("f0c37a")
const IVORY := Color("f6ead4")
const MUTED := Color("c2b9ae")
const RISK := Color("ff9479")
const JADE := Color("9eddbb")
const Lanistas = preload("res://Scripts/lanistas.gd")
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
var roster_button: Button
var opponent_window: Window

func _ready() -> void:
	if Campaign.data.is_empty() and not Campaign.save_error and not Campaign.choosing_lanista:
		Campaign.request_new_run()
	var bg := TextureRect.new()
	bg.texture = preload("res://ART/BG.jpg")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.modulate = Color(0.24, 0.21, 0.21)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	refresh()

func panel(rect: Rect2, parent: Node = null) -> VBoxContainer:
	var panel_node := PanelContainer.new()
	panel_node.position = rect.position
	panel_node.size = rect.size
	var style := StyleBoxFlat.new()
	style.bg_color = Color("19191bf5")
	style.border_color = Color("796143")
	style.set_border_width_all(1)
	style.set_content_margin_all(18)
	panel_node.add_theme_stylebox_override("panel", style)
	var host := parent if parent else $Page
	host.add_child(panel_node)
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

func choose_lanista() -> void:
	var header := row(panel(Rect2(36, 26, 1208, 92)))
	var heading := VBoxContainer.new()
	heading.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(heading)
	label(heading, "Choose your lanista", 25, GOLD)
	label(heading, "Your school starts with four gladiators, including two specialists from your weight group.", 16)
	button(header, "Main menu", func(): get_tree().change_scene_to_file("res://scenes/main_menu.tscn"))
	for i in Lanistas.SCHOOLS.size():
		var school: Dictionary = Lanistas.SCHOOLS[i]
		var box := panel(Rect2(36 + (i % 3) * 408, 134 + int(i / 3) * 366, 392, 348))
		box.add_theme_constant_override("separation", 6)
		var top := row(box)
		portrait(top, base_class(school.role), 140)
		var bio := VBoxContainer.new()
		bio.alignment = BoxContainer.ALIGNMENT_CENTER
		top.add_child(bio)
		label(bio, school.name, 24, GOLD)
		label(bio, school.origin, 16)
		label(bio, "Former " + school.role, 15, MUTED)
		box.add_child(HSeparator.new())
		label(box, Lanistas.describe(i), 17)
		var roles: Array = Lanistas.GROUPS[school.group].filter(func(role): return role in Campaign.Rules.pool(Campaign.start_settings.starting_act))
		var specialties := label(box, "  /  ".join(roles), 16, IVORY)
		specialties.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		specialties.size_flags_vertical = SIZE_EXPAND_FILL
		button(box, "Choose " + school.name, start_school.bind(i), false, true)

func start_school(id: int) -> void:
	Campaign.new_run(0, id)
	scroll_y = 0
	refresh()

func refresh() -> void:
	if opponent_window:
		close_opponent_roster()
	if is_instance_valid(roster_scroll):
		scroll_y = roster_scroll.scroll_vertical
	squad_buttons.clear()
	squad_label = null
	risk_label = null
	deploy_button = null
	roster_button = null
	if has_node("Page"):
		var old := $Page
		remove_child(old)
		old.queue_free()
	var page := Control.new()
	page.name = "Page"
	add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	d = Campaign.data
	if Campaign.choosing_lanista:
		choose_lanista()
		return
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
	Campaign.request_new_run()
	market = false
	training = false
	refresh()

func show_report(box: VBoxContainer, height: int, size: int) -> void:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = height
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	var report := label(scroll, d.report, size)
	report.size_flags_horizontal = SIZE_EXPAND_FILL
	report.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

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
	show_report(box, 260, 17)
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
	show_report(box, 142, 14)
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
	var school: Dictionary = Lanistas.SCHOOLS[d.lanista]
	label(header, "%s    •    %d / 24" % [school.name, d.roster.size()], 22, GOLD).size_flags_horizontal = SIZE_EXPAND_FILL
	if Campaign.provincial():
		button(header, "Battle preview" if training else "Training", func():
			market = false
			training = not training
			refresh())
	button(header, "Battle preview" if market else "Visit market", func():
		training = false
		market = not market
		refresh())
	label(box, Lanistas.describe(d.lanista), 16)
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
		label(info, g.title + "   /   " + g.role, 17)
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
		risk_label.text = "Injured fighters risk permanent death." if at_risk else "Enemy squad revealed on entry."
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
	label(box, Lanistas.describe(d.lanista), 16)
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

const Obstacles = preload("res://Scripts/arena_obstacles.gd")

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
	var width := 10 if Campaign.provincial() else 8
	grid.columns = width
	grid.add_theme_constant_override("h_separation", 2)
	grid.add_theme_constant_override("v_separation", 2)
	grid.size_flags_horizontal = SIZE_SHRINK_CENTER
	grid.size_flags_vertical = SIZE_EXPAND | SIZE_SHRINK_CENTER
	box.add_child(grid)
	var obstacles := Campaign.ARENA.obstacle_cells(d.layout)
	var breakable := Obstacles.roll(d.layout, d.get("obstacle_seed", 0))
	for i in width * width:
		var tile := ColorRect.new()
		tile.custom_minimum_size = Vector2.ONE * (24 if Campaign.provincial() else 30)
		var cell := Vector2i(i % width, i / width)
		tile.color = Obstacles.SOLID_COLOR if cell in obstacles else Color("494341")
		if cell in breakable:
			tile.color = Obstacles.BREAKABLE_COLOR
		grid.add_child(tile)
	label(box, "Gold breaks in one hit  •  Blue is permanent", 14, MUTED).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	show_opponent(box, Campaign.opponent())
	label(box, "Victory  +%d    /    Defeat  +%d Sestertii" % [Campaign.reward_for(true), Campaign.reward_for(false)], 16, GOLD)
	if Campaign.sine_missio():
		label(box, "Every knockout means permanent death.", 16, RISK)
	else:
		risk_label = label(box, "", 16)
	deploy_button = button(box, "Enter arena", deploy, false, true)

func show_opponent(box: VBoxContainer, rival: Dictionary) -> void:
	var school: Dictionary = Lanistas.SCHOOLS[rival.lanista]
	box.add_child(HSeparator.new())
	var heading := row(box)
	label(heading, "%s   /   Former %s" % [school.name, school.role], 18, GOLD).size_flags_horizontal = SIZE_EXPAND_FILL
	var losses: int = rival.battles - rival.get("act_start", 0) - rival.wins
	label(heading, "%d W   %d L" % [rival.wins, losses], 15, MUTED)
	label(box, Lanistas.describe(rival.lanista), 15)
	roster_button = button(box, "View opponent roster (%d)" % rival.roster.size(), open_opponent_roster)
	box.add_child(HSeparator.new())

func open_opponent_roster() -> void:
	if opponent_window:
		return
	var rival := Campaign.opponent()
	var school: Dictionary = Lanistas.SCHOOLS[rival.lanista]
	var dimensions := Vector2i(640, 154 + 76 * mini(7, rival.roster.size()))
	opponent_window = Window.new()
	opponent_window.name = "OpponentRoster"
	opponent_window.title = "Opponent roster"
	opponent_window.visible = false
	opponent_window.transient = true
	opponent_window.exclusive = true
	opponent_window.borderless = true
	opponent_window.unresizable = true
	opponent_window.close_requested.connect(close_opponent_roster)
	opponent_window.go_back_requested.connect(close_opponent_roster)
	opponent_window.window_input.connect(func(event: InputEvent):
		if event.is_action_pressed("ui_cancel"):
			close_opponent_roster())
	add_child(opponent_window)
	var box := panel(Rect2(Vector2.ZERO, dimensions), opponent_window)
	var header := row(box)
	label(header, "%s    /    %d gladiators" % [school.name, rival.roster.size()], 23, GOLD).size_flags_horizontal = SIZE_EXPAND_FILL
	var back := button(header, "Close", close_opponent_roster)
	box.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)
	# Roster order is independent of the hidden squad and its spawn order.
	for g in rival.roster.values():
		var line := row(list)
		portrait(line, base_class(g.role), 64)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 0)
		line.add_child(info)
		info.alignment = BoxContainer.ALIGNMENT_CENTER
		label(info, "%s   /   %s" % [g.title, g.role], 17)
		var detail: String = Campaign.INJURIES[g.injury]
		if g.trained:
			detail += "   •   " + ClassData.TRAINING[g.role][0]
		var status := label(info, detail, 15, RISK if g.injury else MUTED)
		status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if g.trained:
			status.mouse_filter = MOUSE_FILTER_STOP
			status.tooltip_text = ClassData.TRAINING[g.role][1]
	label(box, "Enemy squad revealed on entry.", 15, MUTED)
	$Page.modulate = Color(0.35, 0.35, 0.35)
	opponent_window.popup_centered(dimensions)
	back.grab_focus()

func close_opponent_roster() -> void:
	if not opponent_window:
		return
	opponent_window.hide()
	opponent_window.queue_free()
	opponent_window = null
	$Page.modulate = Color.WHITE
	roster_button.grab_focus()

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

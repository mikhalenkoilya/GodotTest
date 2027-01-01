extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func check_ludus_squad(hub, c) -> void:
	c.new_run(2)
	c.recruit(c.data.roster[1].role)
	c.data.roster[5].injury = 1
	hub.refresh()
	var page = hub.get_node("Page")
	var bench = hub.squad_buttons[1]
	var substitute = hub.squad_buttons[5]
	var deploy = hub.deploy_button
	assert(bench.text == "Bench" and substitute.disabled and not deploy.disabled)
	hub.squad_buttons[2].pressed.emit()
	assert(hub.get_node("Page") == page and hub.squad_label.text.begins_with("Squad  2 / 3"))
	assert(deploy.disabled and substitute.disabled and not hub.squad_buttons[4].disabled)
	hub.squad_buttons[2].pressed.emit()
	bench.pressed.emit()
	assert(bench.text == "Select" and not substitute.disabled)
	substitute.pressed.emit()
	assert(substitute.text == "Bench" and bench.disabled and not deploy.disabled)
	assert(hub.risk_label.text.contains("Injured"))
	deploy.pressed.emit()
	var dialog = hub.find_children("*", "ConfirmationDialog", false, false)[0]
	assert(dialog.dialog_text.contains(c.data.roster[5].title))
	dialog.hide()
	substitute.pressed.emit()
	assert(not hub.risk_label.text.contains("Injured") and deploy.disabled)
	var saved = FileAccess.open(c.save_path, FileAccess.READ).get_var()
	assert(saved.squad == c.data.squad and saved.squad.size() == 2)

func run() -> void:
	var c = root.get_node("Campaign")
	c.save_path = "user://act2_test_%d.save" % OS.get_process_id()
	c.data = {}
	c.save_error = false
	change_scene_to_file("res://scenes/main_menu.tscn")
	await scene_changed
	assert(current_scene.get_node("MainMenuContainer/Continue").disabled)
	current_scene.get_node("MainMenuContainer/NewCampaign").pressed.emit()
	await scene_changed
	assert(current_scene.scene_file_path == c.HUB and c.data.act == c.start_settings.starting_act)
	check_ludus_squad(current_scene, c)
	c.new_run(2)
	assert(not c.save_error)
	assert(c.distinct().size() == 4 and c.data.gold == 100)
	var role = c.data.roster[1].role
	c.hire(role)
	assert(c.data.gold == 0 and not c.can_select(5))
	c.sell(5)
	assert(c.data.gold == 25)
	c.data.pending = true
	c.resolve(false, [1, 2])
	assert(c.data.roster[1].injury and c.data.wins == 0)
	assert(c.data.roster[1].xp == 1 and c.data.roster[3].xp == 2 and c.data.roster[4].xp == 0)
	assert(not c.can_train(3))
	c.toggle(1)
	c.toggle(4)
	c.data.pending = true
	c.resolve(true, [2])
	assert(c.data.roster[1].injury == 0 and not c.data.roster.has(2))
	c.toggle(1)
	c.data.pending = true
	c.resolve(false, [])
	assert(c.data.offer in c.CLASSES)
	c.hire(c.data.offer, true)
	assert(c.data.offer == "" and c.data.roster.size() == 4)
	c.data = {}
	c.restore()
	assert(c.data.gold == 95 and c.data.battles == 3)
	assert(c.sine_missio())
	for i in 4:
		c.data.pending = true
		c.resolve(true, [])
	assert(c.data.status == "complete")
	c.new_run(2)
	c.data.gold = 0
	for i in 2:
		c.data.pending = true
		c.resolve(false, [1, 2, 3])
	assert(c.data.status == "lost")
	c.new_run(2)
	c.data.battles = 3
	c.roll_encounter()
	assert(c.sine_missio())
	var missing_role = c.data.roster[1].role
	c.data.gold = 90
	c.data.pending = true
	c.resolve(false, [1, 2])
	assert(c.data.roster.size() == 2 and c.data.status == "active")
	assert(not c.sine_missio())
	c.hire(c.data.roster[3].role)
	assert(c.data.gold == 100 and c.data.roster.size() == 2)
	c.hire(missing_role)
	assert(c.distinct().size() == 3 and c.data.gold == 0)
	c.dismiss(3, true)
	assert(c.data.roster.has(3))
	c.new_run(2)
	c.data.roster.erase(1)
	c.data.roster.erase(2)
	c.data.roster.erase(3)
	c.data.offer = c.CLASSES.filter(func(r): return r != c.data.roster[4].role)[0]
	assert(not c.can_hire(c.data.offer))
	assert(c.can_hire(c.data.offer, true))
	assert(c.CLASSES.filter(func(r): return c.can_hire(r)).size() == 4)
	c.new_run(2)
	change_scene_to_file("res://scenes/main_menu.tscn")
	await scene_changed
	assert(not current_scene.get_node("MainMenuContainer/Continue").disabled)
	var saved_run = c.data.duplicate(true)
	current_scene.get_node("MainMenuContainer/NewCampaign").pressed.emit()
	assert(current_scene.get_node("ReplaceCampaign").visible)
	current_scene.get_node("ReplaceCampaign").hide()
	current_scene.get_node("MainMenuContainer/Continue").pressed.emit()
	await scene_changed
	assert(c.data == saved_run)
	await process_frame
	var hub = current_scene
	assert(hub.roster_scroll.get_h_scroll_bar().max_value <= hub.roster_scroll.size.x)
	for btn in hub.find_children("*", "Button", true, false):
		if btn.text == "Visit market":
			btn.pressed.emit()
			break
	assert(hub.market)
	await process_frame
	for i in 20:
		c.data.gold = 100
		c.hire(role)
	hub.refresh()
	await process_frame
	assert(hub.roster_scroll.get_v_scroll_bar().visible)
	var roster_scroll = hub.roster_scroll
	roster_scroll.scroll_vertical = 100
	hub.squad_buttons[1].pressed.emit()
	await process_frame
	assert(hub.market and hub.roster_scroll == roster_scroll and roster_scroll.scroll_vertical == 100)
	c.new_run(2)
	var card := UnitCard.new()
	root.add_child(card)
	var unit := UnitState.new()
	for injury in [1, 2, 3, 0]:
		c.data.roster[1].injury = injury
		unit.class_data = c.stats(1)
		card.bind(unit)
		assert(card.injury_label.visible == (injury != 0))
		if injury:
			assert(card.injury_label.text == c.INJURIES[injury].replace(" · ", "\n"))
			assert(card.injury_label.get_combined_minimum_size().x <= UnitCard.CARD_SIZE.x - UnitCard.INFO_WIDTH - 2 * UnitCard.CARD_PADDING)
	card.free()
	c.data.roster[1].injury = 1
	var hp = c.stats(1).max_hp + 2
	var normal_hp = c.stats(2).max_hp
	var released = c.data.roster[4].role
	c.dismiss(4, true)
	assert(c.data.gold == 100 and c.stats(1).max_hp == hp)
	c.hire(released)
	assert(5 not in c.data.inspired)
	c.data.battles = 3
	c.roll_encounter()
	var encounter = c.data.enemies.duplicate()
	c.deploy()
	await scene_changed
	await process_frame
	assert(current_scene.campaign_ids.size() == 3)
	var state = current_scene.turn_manager.battle_state
	assert(state.units.size() == 6 and state.units[1].max_health == hp)
	assert(state.units[1].class_data.injury_description == c.INJURIES[1])
	c.data = {}
	c.restore()
	assert(c.data.pending and c.data.enemies == encounter)
	reload_current_scene()
	await scene_changed
	await process_frame
	assert(current_scene.turn_manager.battle_state.units[1].max_health == hp)
	assert(c.sine_missio() and c.stats(2).max_hp == normal_hp + 2)
	current_scene.turn_manager.battle_state.units[1].is_dead = true
	current_scene.turn_manager.game_over.emit(true)
	await scene_changed
	assert(current_scene.scene_file_path == c.HUB)
	assert(c.data.wins == 1 and not c.data.roster.has(1) and not c.data.pending)
	assert(c.stats(2).max_hp == normal_hp)
	c.new_run(2)
	for i in 5:
		c.data.pending = true
		c.resolve(true, [])
	c.data.erase("act")
	c.data.roster[1].injury = 2
	c.save()
	c.restore()
	current_scene.refresh()
	c.advance("Sagittarius")
	assert(c.data.gold == 350 and c.data.roster[1].injury == 2 and c.data.battles == 5)
	assert(c.team_size() == 4 and c.data.squad.size() == 4)
	c.treat(1)
	assert(c.data.gold == 310 and c.data.roster[1].injury == 0)
	c.hire("Velites")
	assert(c.data.gold == 160)
	for i in 7:
		assert(c.data.choices.size() == 2 and not c.sine_missio())
		c.select_encounter(1)
		c.data.pending = true
		c.resolve(true, [])
		if i == 0:
			assert(c.data.offer in c.pool_classes())
	assert(c.data.enemies == c.CHAMPIONS and c.data.gold == 860)
	assert(c.data.veterans.size() == 4 and c.data.roster[1].xp == 15)
	c.data.pending = true
	c.resolve(false, [])
	assert(c.data.enemies == c.CHAMPIONS and c.data.gold == 885)
	c.data.pending = true
	c.resolve(true, [])
	assert(c.data.status == "complete" and c.data.gold == 1135)
	c.new_run(2)
	for i in 20:
		c.recruit("Thraex")
	c.data.status = "complete"
	c.release_for_invitation(24)
	c.advance("Scissor")
	assert(c.data.roster.size() == 24 and c.provincial())
	c.new_run(2)
	c.data.status = "complete"
	c.data.gold = 0
	c.data.roster.erase(1)
	c.data.roster.erase(2)
	c.data.squad = [3]
	c.advance("Sagittarius")
	assert(c.data.status == "lost")
	c.new_run(3)
	current_scene.training = true
	current_scene.refresh()
	await process_frame
	c.train(1)
	c.train(1)
	assert(c.data.gold == 0 and c.stats(1).trained and not c.stats(2).trained)
	assert(c.sale_price(1) == 50)
	c.data.roster[2].erase("xp")
	c.data.roster[2].erase("trained")
	c.save()
	c.restore()
	assert(c.stats(1).trained and c.data.roster[2].xp == 6)
	current_scene.training = false
	c.start_settings.starting_act = 3
	c.new_run()
	assert(c.distinct().size() == 4 and c.pool_classes().size() == 11)
	assert(c.data.squad.size() == 4 and c.data.gold == 100)
	c.select_encounter(1)
	var selected = c.data.venue
	c.data = {}
	c.restore()
	assert(c.data.selected == 1 and c.data.venue == selected)
	current_scene.refresh()
	await process_frame
	await process_frame
	for panel in current_scene.get_node("Page").get_children():
		assert(panel.position.y + panel.size.y <= 876)
	c.deploy()
	await scene_changed
	await process_frame
	assert(current_scene.turn_manager.arena_bounds == Rect2i(0,0,10,10))
	assert(current_scene.turn_manager.battle_state.units.size() == 8)
	assert(current_scene.floor_image.texture == c.ARENA.PROVINCES[c.data.venue])
	current_scene.turn_manager.game_over.emit(true)
	await scene_changed
	assert(c.data.gold == 200 and c.data.wins == 1)
	change_scene_to_file("res://scenes/main_menu.tscn")
	await scene_changed
	current_scene.get_node("MainMenuContainer/QuickBattleButton").pressed.emit()
	await scene_changed
	var squads = root.get_node("SquadManager")
	assert(current_scene.turn_manager.battle_state.units.size() == 2 * squads.squad_classes.size())
	current_scene.turn_manager.game_over.emit(true)
	current_scene._on_new_battle_pressed()
	await scene_changed
	assert(current_scene.turn_manager.battle_state.units.size() == 2 * squads.squad_classes.size())
	for count in [4, 3]:
		for i in 50:
			squads.randomize_teams(count)
			var total = squads.quick_veterans[true].size()
			assert(total == squads.quick_veterans[false].size())
			assert(total == 0 if count == 3 else total >= 1 and total <= 4)
			for friendly in [true, false]:
				var team = squads.squad_classes if friendly else squads.enemy_squad_classes
				for slot in squads.quick_veterans[friendly]:
					assert(squads.get_class_data(slot, team).display_name in ClassData.TRAINING)
	squads.randomize_teams(4)
	var veterans = squads.quick_veterans.duplicate(true)
	for restart in 2:
		reload_current_scene()
		await scene_changed
		assert(squads.quick_veterans == veterans)
		for friendly in [true, false]:
			var trained := 0
			for participant in current_scene.turn_manager.battle_state.units.values():
				if participant.is_friendly == friendly and participant.class_data.trained:
					trained += 1
			assert(trained == veterans[friendly].size())
	squads.quick_battle = false
	change_scene_to_file("res://scenes/pre_combat_screen.tscn")
	await scene_changed
	await process_frame
	await process_frame
	var cards = current_scene.get_node("%EnemyCards")
	assert(cards.get_child_count() == 4)
	assert(current_scene.get_global_rect().encloses(cards.get_global_rect()))
	current_scene._format_changed(0)
	await scene_changed
	assert(current_scene.get_node("%PlayerCards").get_child_count() == 3)
	current_scene._format_changed(1)
	await scene_changed
	assert(current_scene.get_node("%PlayerCards").get_child_count() == 4)
	root.get_node("SquadManager").quick_battle = false
	current_scene._on_start_battle_pressed()
	await scene_changed
	var manager = current_scene.turn_manager
	assert(manager.battle_state.units.size() == 8)
	var spawns := []
	for fighter in manager.battle_state.units.values():
		assert(fighter.cell not in spawns and manager.battle_state.contains(fighter.cell))
		spawns.append(fighter.cell)
	manager.reset_battle()
	for layout in c.ARENA.LARGE:
		current_scene._show_map("Capua", layout)
		var board = manager.capture_battle_state()
		var blocked = c.ARENA.obstacle_cells(layout)
		for cell in spawns:
			assert(cell not in blocked)
		assert(BattleGrid.reachable(board, Vector2i.ZERO, 100).size() == 99 - blocked.size())
	DirAccess.remove_absolute(c.save_path)
	print("Act II and III tests passed")
	quit()

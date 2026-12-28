extends SceneTree

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var c = root.get_node("Campaign")
	c.save_path = "user://act2_test_%d.save" % OS.get_process_id()
	c.new_run()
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
	c.new_run()
	c.data.gold = 0
	for i in 2:
		c.data.pending = true
		c.resolve(false, [1, 2, 3])
	assert(c.data.status == "lost")
	c.new_run()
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
	c.new_run()
	c.data.roster.erase(1)
	c.data.roster.erase(2)
	c.data.roster.erase(3)
	c.data.offer = c.CLASSES.filter(func(r): return r != c.data.roster[4].role)[0]
	assert(not c.can_hire(c.data.offer))
	assert(c.can_hire(c.data.offer, true))
	assert(c.CLASSES.filter(func(r): return c.can_hire(r)).size() == 4)
	c.new_run()
	change_scene_to_file("res://scenes/main_menu.tscn")
	await scene_changed
	current_scene.get_node("MainMenuContainer/Campaign").pressed.emit()
	await scene_changed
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
	c.new_run()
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
	DirAccess.remove_absolute(c.save_path)
	print("Act II tests passed")
	quit()

extends GutTest

const TurnManager = preload("res://Scripts/TurnManager.gd")
# Load fixtures when GUT creates the suite, after editor script discovery.
var flurry: SkillData = load("res://data/skills/flurry.tres")

var tm: TurnManager
var hud: Node
var attacker: Actor
var defender: Actor

func before_each():
	var world := Node2D.new()
	add_child_autofree(world)
	hud = load("res://scenes/CombatUI.tscn").instantiate()
	world.add_child(hud)
	var map := TileMapLayer.new()
	map.tile_set = TileSet.new()
	world.add_child(map)
	tm = TurnManager.new()
	map.add_child(tm)
	attacker = _spawn(true, Vector2i.ZERO)
	defender = _spawn(false, Vector2i.RIGHT)
	attacker.class_data.skills.append(flurry)
	tm.start_battle()

func _spawn(friendly: bool, cell: Vector2i) -> Actor:
	var actor := Actor.new()
	actor.class_data = ClassData.new()
	actor.class_data.attack_damage = 10
	actor.class_data.max_armor = 10
	actor.class_data.max_hp = 5
	actor.position = tm.tile_map.map_to_local(cell)
	actor.is_friendly = friendly
	tm.tile_map.add_child(actor)
	tm.register_actor(actor)
	return actor

func test_gladiator_clips_and_skill_animations():
	for file in DirAccess.get_files_at("res://data/classes"):
		if not file.ends_with(".tres"):
			continue
		var data: ClassData = load("res://data/classes/" + file)
		assert_not_null(data.team_mask, file)
		var frames := data.sprite_frames
		assert_not_null(frames, file)
		if not frames:
			continue
		var clips: Array[StringName] = [&"idle", &"walk", &"attack", &"hit", &"death"]
		for skill in data.skills:
			clips.append(skill.animation)
		for clip in clips:
			var label := "%s %s" % [file, clip]
			assert_true(frames.has_animation(clip), label)
			if not frames.has_animation(clip):
				continue
			assert_eq(frames.get_animation_loop(clip), clip in [&"idle", &"walk"], label)
			assert_gt(frames.get_animation_speed(clip), 0.0, label)
			assert_gt(frames.get_frame_count(clip), 0, label)

func test_special_clips_have_frames_and_correct_loop_modes():
	var specials := {
		"Murmillo": ["shield_wall"], "Scissor": ["parry", "riposte"],
		"Secutor": ["pursuit"], "Retiarius": ["evade"], "Velites": ["retreat"],
		"Dimachaerus": ["leap"], "Provocator": ["brace", "braced"],
		"Sagittarius": ["overwatch_ready", "incendiary_arrow"],
		"Laquearius": ["allied_rescue"], "Thraex": ["execution"],
	}
	for role in specials:
		var data: ClassData = load("res://data/classes/%s.tres" % role)
		for clip in specials[role]:
			var frames := data.sprite_frames
			assert_true(frames.has_animation(clip), clip)
			assert_gt(frames.get_frame_count(clip), 1, clip)
			assert_eq(frames.get_animation_loop(clip), clip in ["braced", "overwatch_ready"], clip)
			for i in frames.get_frame_count(clip):
				assert_not_null(frames.get_frame_texture(clip, i), clip)

func test_watching_and_braced_poses_clear_on_sync():
	for role in ["Sagittarius", "Provocator"]:
		var fighter: Actor = load("res://scenes/actor_player.tscn").instantiate()
		fighter.class_data = load("res://data/classes/%s.tres" % role)
		fighter.show_bars = false
		add_child_autofree(fighter)
		var actors: Dictionary[int, Actor] = {1: fighter}
		var state := BattleState.new()
		state.units[1] = fighter.display_state.clone()
		var skill := fighter.class_data.skills[0]
		if role == "Sagittarius":
			state.overwatch_watchers.append(BattleState.OverwatchState.new(1, skill, skill.effects[0]))
		else:
			state.units[1].braced = true
		BattlePlayback.sync(tm.tile_map, actors, state)
		assert_eq(fighter.sprite.animation, &"overwatch_ready" if role == "Sagittarius" else &"braced")
		state.units[1].braced = false
		state.overwatch_watchers.clear()
		BattlePlayback.sync(tm.tile_map, actors, state)
		assert_eq(fighter.sprite.animation, &"idle")

func test_special_moves_restore_position_and_pose():
	var fighter: Actor = load("res://scenes/actor_player.tscn").instantiate()
	fighter.class_data = load("res://data/classes/Dimachaerus.tres")
	fighter.show_bars = false
	add_child_autofree(fighter)
	var origin := fighter.sprite.position
	for clip in [&"leap", &"knockback", &"pull", &"rescue_pull"]:
		var dest := fighter.global_position + Vector2(32, 0)
		await fighter.present_move(PackedVector2Array([dest]), clip, defender)
		assert_eq(fighter.global_position, dest)
		assert_eq(fighter.sprite.position, origin)
		assert_eq(fighter.sprite.animation, &"idle")
		assert_eq(fighter.effects.motion, &"")
		assert_null(fighter.effects.target)

func test_each_skill_plays_its_own_one_shot():
	for file in DirAccess.get_files_at("res://data/skills"):
		if not file.ends_with(".tres"):
			continue
		var skill: SkillData = load("res://data/skills/" + file)
		var event := BattleEvent.new(BattleEvent.Type.SKILL, attacker.battle_id)
		event.animation = skill.animation
		await BattlePlayback.play(tm.tile_map, null, tm._actor_lookup(), [event])
		var player := attacker.get_child(-1) as AudioStreamPlayer
		assert_not_null(player, file)
		if player:
			assert_true(player.playing, file)
			assert_eq(player.stream.resource_path, "res://audio/combat/%s.wav" % skill.animation)
			player.free()

func test_fallen_gladiator_stays_below_a_fighter_entering_the_cell():
	var fighter: Actor = load("res://scenes/actor_player.tscn").instantiate()
	fighter.class_data = load("res://data/classes/Murmillo.tres")
	fighter.position = tm.tile_map.map_to_local(Vector2i.DOWN)
	tm.tile_map.add_child(fighter)
	tm.register_actor(fighter)
	var state := tm.capture_battle_state()
	var actors := tm._actor_lookup()
	var fallen := fighter.display_state.clone()
	state.units[fighter.battle_id] = fallen
	fallen.cell = Vector2i.DOWN
	fallen.is_dead = true
	fallen.health = 0
	assert_true(BattleGrid.open(state, fallen.cell))
	await BattlePlayback.play(tm.tile_map, null, actors, [BattleEvent.new(BattleEvent.Type.DEATH, fighter.battle_id)])
	assert_true(fighter.visible)
	tm._sync_views(actors, state)
	assert_false(fighter.is_queued_for_deletion())
	assert_false(tm._actor_lookup().has(fighter.battle_id))
	assert_false(fighter.get_node("UnitBars").visible)
	assert_eq(fighter.collision_layer, 0)
	assert_eq(fighter.collision_mask, 0)
	state.units[attacker.battle_id].cell = fallen.cell
	BattlePlayback.sync(tm.tile_map, tm._actor_lookup(), state)
	await get_tree().process_frame
	assert_eq(attacker.global_position, fighter.global_position)
	assert_lt(fighter.z_index, attacker.z_index)
	assert_true(fighter.visible)
	assert_eq(fighter.sprite.animation, &"death")
	assert_eq(fighter.sprite.frame, fighter.sprite.sprite_frames.get_frame_count(&"death") - 1)
	assert_false(fighter.sprite.is_playing())

func test_team_colors_are_local_to_each_gladiator():
	var fighters: Array[Actor] = []
	for friendly in [true, false]:
		var fighter: Actor = load("res://scenes/actor_player.tscn").instantiate()
		fighter.class_data = load("res://data/classes/Murmillo.tres")
		fighter.show_bars = false
		fighter.is_friendly = friendly
		add_child_autofree(fighter)
		fighters.append(fighter)
		assert_eq(fighter.sprite.modulate, Color.WHITE)
		assert_eq(fighter.sprite.material.get_shader_parameter("team_mask"), fighter.class_data.team_mask)
	var ally := fighters[0].sprite
	var enemy := fighters[1].sprite
	assert_eq(ally.material.get_shader_parameter("base_color"), Actor.FRIENDLY_PALETTE[1])
	assert_eq(enemy.material.get_shader_parameter("base_color"), Actor.ENEMY_PALETTE[1])
	fighters[0].is_friendly = false
	assert_true(ally.flip_h)
	assert_eq(ally.material.get_shader_parameter("base_color"), Actor.ENEMY_PALETTE[1])
	fighters[0].is_friendly = true
	assert_false(ally.flip_h)
	assert_eq(enemy.material.get_shader_parameter("base_color"), Actor.ENEMY_PALETTE[1])

func test_hoplomachus_swaps_atlases_for_attacks_and_skipped_playback():
	var fighter: Actor = load("res://scenes/actor_player.tscn").instantiate()
	var data: ClassData = load("res://data/classes/Hoplomachus.tres")
	fighter.class_data = data
	fighter.show_bars = false
	add_child_autofree(fighter)
	var actors: Dictionary[int, Actor] = {1: fighter, 2: defender}
	var clips: Array[StringName] = []
	fighter.sprite.animation_changed.connect(func():
		if fighter.sprite.sprite_frames == data.sword_frames:
			clips.append(fighter.sprite.animation))
	var draw := BattleEvent.new(BattleEvent.Type.STANCE, 1)
	draw.sword_drawn = true
	var recover := BattleEvent.new(BattleEvent.Type.STANCE, 1)
	var strike := BattleEvent.new(BattleEvent.Type.ATTACK, 1, 2)
	await BattlePlayback.play(tm.tile_map, null, actors, [draw, strike])
	assert_has(clips, &"draw_sword")
	assert_has(clips, &"attack")
	assert_eq(fighter.sprite.animation, &"idle")
	assert_eq(fighter.sprite.material.get_shader_parameter("team_mask"), data.sword_team_mask)
	for clip in [&"idle", &"walk", &"attack", &"hit", &"death", &"draw_sword", &"draw_spear"]:
		assert_gt(data.sword_frames.get_frame_count(clip), 0)
		assert_eq(data.sword_frames.get_animation_loop(clip), clip in [&"idle", &"walk"])
	await BattlePlayback.play(tm.tile_map, null, actors, [recover])
	assert_has(clips, &"draw_spear")
	assert_eq(fighter.sprite.sprite_frames, data.sprite_frames)
	assert_eq(fighter.sprite.material.get_shader_parameter("team_mask"), data.team_mask)
	var state := BattleState.new()
	state.units[1] = fighter.display_state.clone()
	state.units[1].stance_skill = data.skills[0]
	actors.erase(2)
	BattlePlayback.sync(tm.tile_map, actors, state)
	assert_eq(fighter.sprite.sprite_frames, data.sword_frames)
	assert_eq(fighter.sprite.animation, &"idle")

func test_murmillo_shield_bash_uses_its_own_clip_and_recovers():
	var fighter: Actor = load("res://scenes/actor_player.tscn").instantiate()
	fighter.class_data = load("res://data/classes/Murmillo.tres")
	fighter.show_bars = false
	add_child_autofree(fighter)
	var actors: Dictionary[int, Actor] = {1: fighter, 2: defender}
	var cast := BattleEvent.new(BattleEvent.Type.SKILL, 1, 2)
	cast.animation = load("res://data/skills/shield_bash.tres").animation
	var clips: Array[StringName] = []
	fighter.sprite.animation_changed.connect(func(): clips.append(fighter.sprite.animation))
	await BattlePlayback.play(tm.tile_map, null, actors, [cast, BattleEvent.new(BattleEvent.Type.ATTACK, 1, 2)])
	assert_eq(clips, [&"shield_bash", &"idle", &"attack", &"idle"])
	assert_eq(fighter.global_position, Vector2.ZERO)

func test_card_lists_active_statuses_during_playback_and_clears_on_refresh():
	var card: UnitCard = hud.target_card
	card.bind(defender.display_state)
	assert_false(card.status_label.visible)
	var event := BattleEvent.new(BattleEvent.Type.STATUS, attacker.battle_id, defender.battle_id, Vector2i.RIGHT, "Slow")
	event.statuses_after.append(load("res://data/effects/root_status.tres").duplicate())
	event.statuses_after.append(load("res://data/effects/slow_status.tres").duplicate())
	event.statuses_after[1].duration = 2
	await BattlePlayback.play(tm.tile_map, hud, tm._actor_lookup(), [event])
	assert_true(card.status_label.visible)
	assert_eq(card.status_label.text, "Root · 1 turn\nSlow · 2 turns")
	assert_false(hud.player_card.status_label.visible)
	defender.display_state.statuses.clear()
	hud.refresh_cards()
	assert_false(card.status_label.visible)
	assert_eq(card.status_label.text, "")

func test_enemy_preview_only_outlines_exposed_edges_and_preserves_moves():
	var moves := tm.reachable_cells.duplicate()
	var enemy := tm.battle_state.units[defender.battle_id]
	enemy.class_data.move_range = 1
	tm._set_enemy_preview(enemy)
	# Top edge of the arena, with the attacker blocking the left tile.
	# The origin, right and lower tiles form an L with eight exposed edges.
	assert_eq(tm._preview_edges.size(), 16)
	# Combined melee reach spans rows of 4, 3 and 1 tiles, including the attacker.
	assert_eq(tm._attack_preview_edges.size(), 28)
	assert_eq(tm.reachable_cells, moves)
	tm._set_enemy_preview(null)
	assert_true(tm._preview_edges.is_empty())
	assert_true(tm._attack_preview_edges.is_empty())

func test_preview_includes_ready_net_even_when_disarmed_but_respects_cooldown():
	var enemy := tm.battle_state.units[defender.battle_id]
	var net: SkillData = load("res://data/skills/net.tres")
	enemy.class_data.skills.append(net)
	enemy.is_disarmed = true
	enemy.class_data.move_range = 1
	tm._set_enemy_preview(enemy)
	assert_true(tm._threat_offsets(enemy).has(Vector2i(2, 0)))
	assert_false(tm._threat_offsets(enemy).has(Vector2i.RIGHT))
	# Only reachable by moving one tile right before throwing the net.
	var far_corner := tm.tile_map.map_to_local(Vector2i(4, 0)) + Vector2(tm.tile_map.tile_set.tile_size) * 0.5
	assert_true(tm._attack_preview_edges.has(far_corner))
	tm._set_enemy_preview(null)
	enemy.cooldowns[net.display_name] = 1
	tm._set_enemy_preview(enemy)
	assert_true(tm._attack_preview_edges.is_empty())

func test_rooted_enemy_can_still_threaten_tiles_until_disarmed():
	var enemy := tm.battle_state.units[defender.battle_id]
	enemy.is_rooted = true
	enemy.attack_pattern = AttackPattern.new()
	enemy.attack_pattern.relative_cells = [Vector2i(2, 0), Vector2i(0, 2)]
	tm._set_enemy_preview(enemy)
	assert_eq(tm._attack_preview_edges.size(), 16)
	tm._set_enemy_preview(null)
	enemy.is_disarmed = true
	tm._set_enemy_preview(enemy)
	assert_true(tm._attack_preview_edges.is_empty())

func test_damage_preview_tracks_selection_without_applying_hits():
	var bars := defender.get_node("UnitBars") as UnitBars
	var card := hud.target_card as UnitCard
	var unit := tm.battle_state.units[defender.battle_id]
	tm._set_damage_preview(defender)
	assert_null(bars._preview)
	attacker.class_data.attack_damage = 8
	tm._on_basic_attack_selected()
	tm._set_damage_preview(defender)
	assert_eq(bars._preview.armor, 2)
	assert_eq(bars._preview.health, 5)
	assert_true(card._armor_loss.visible)
	assert_almost_eq(card._armor_loss.anchor_left, 0.2, 0.001)
	assert_eq(card._armor_loss.anchor_right, 1.0)
	assert_false(card._hp_loss.visible)
	tm._on_skill_selected(flurry)
	tm._set_damage_preview(defender)
	assert_eq(bars._preview.armor, 0)
	assert_eq(bars._preview.health, 0)
	assert_true(card._hp_loss.visible)
	assert_eq(card._hp_loss.anchor_left, 0.0)
	assert_eq(unit.armor, 10)
	assert_eq(unit.health, 5)
	assert_true(tm.battle_state.units[attacker.battle_id].cooldowns.is_empty())
	tm._set_damage_preview(null)
	assert_null(bars._preview)
	assert_false(card._armor_loss.visible)
	tm._set_damage_preview(defender)
	tm._cancel_current_action()
	assert_null(bars._preview)
	assert_false(card._hp_loss.visible)

func test_damage_preview_skips_unreachable_and_disarmed_attacks():
	var bars := defender.get_node("UnitBars") as UnitBars
	var unit := tm.battle_state.units[defender.battle_id]
	tm._on_basic_attack_selected()
	unit.cell = Vector2i(3, 0)
	tm._set_damage_preview(defender)
	assert_null(bars._preview)
	unit.cell = Vector2i.RIGHT
	tm.battle_state.units[attacker.battle_id].is_disarmed = true
	tm._set_damage_preview(defender)
	assert_null(bars._preview)
	assert_false(hud.target_card._armor_loss.visible)

func test_corner_highlights_and_outside_clicks_stay_in_bounds():
	assert_eq(tm.battle_state.arena_bounds, Rect2i(0, 0, 8, 8))
	assert_false(tm.reachable_cells.has(Vector2i.LEFT))
	hud.skill_container.get_child(0).pressed.emit()
	assert_eq(tm.highlighted_cells.size(), 2)
	for cell in tm.highlighted_cells:
		assert_true(tm.battle_state.contains(cell))
	await tm._handle_left_click(Vector2i.UP)
	assert_eq(tm.current_actor, attacker)
	assert_eq(tm.current_phase, BattleState.Phase.ATTACK)

func test_hud_uses_detached_units_and_emits_skill_intent():
	assert_eq(hud.turn_queue_box.get_child_count(), 2)
	assert_same(hud.current_unit, attacker.display_state)
	assert_ne(hud.current_unit, tm.battle_state.units[1])
	hud.current_unit.health = 1
	hud.current_unit.cooldowns["Flurry"] = 9
	assert_eq(tm.battle_state.units[1].health, 5)
	assert_true(tm.battle_state.units[1].cooldowns.is_empty())
	hud.skill_container.get_child(1).pressed.emit()
	assert_eq(tm.selected_skill, flurry)
	assert_eq(tm.current_phase, BattleState.Phase.ATTACK)
	tm._cancel_current_action()
	assert_eq(hud.current_unit.health, 5)
	assert_eq(tm.current_phase, BattleState.Phase.MOVE)

func test_replaying_hit_sets_exact_values_without_resolving_damage_again():
	var simulation := tm.capture_battle_state()
	var events := BattleRules.apply(simulation, BattleAction.cast(1, flurry, 2))
	var actors := tm._actor_lookup()
	var hits: Array[BattleEvent] = [events[1], events[2]]
	hud.update_target_stats(defender.display_state)
	for i in 2:
		await BattlePlayback.play(tm.tile_map, hud, actors, hits)
		assert_eq(defender.current_health, 1)
		assert_eq(defender.current_armor, 0)
		assert_eq(hud.target_card.hp_label.text, "1/5")
		assert_eq(tm.battle_state.units[2].health, 5)
		assert_eq(tm.battle_state.units[2].armor, 10)
		assert_eq(tm.enemy_actors.size(), 1)

func _check_victory(animated: bool) -> void:
	tm.playback_enabled = animated
	watch_signals(tm)
	watch_signals(defender)
	var expected := tm.capture_battle_state()
	BattleRules.apply(expected, BattleAction.cast(1, flurry, 2))
	hud.skill_container.get_child(1).pressed.emit()
	await tm._handle_left_click(Vector2i.RIGHT)
	assert_eq(tm.battle_state.result, expected.result)
	assert_eq(tm.battle_state.result, BattleState.Result.FRIENDLY_WIN)
	assert_eq(tm.battle_state.units[2].health, 0)
	assert_eq(attacker.current_cooldowns, expected.units[1].cooldowns)
	assert_true(tm.enemy_actors.is_empty())
	assert_signal_emit_count(defender, "died", 1)
	assert_signal_emit_count(tm, "game_over", 1)
	assert_false(tm.is_processing_move)
	assert_eq(hud.turn_queue_box.get_child_count(), 0)
	assert_null(hud.current_unit)
	assert_false(hud.target_card.visible)
	assert_false(hud.player_card.visible)

func test_leaving_battle_during_attack_delay():
	var cast := BattleEvent.new(BattleEvent.Type.SKILL, attacker.battle_id, defender.battle_id)
	# A skill without an animation reaches the presentation delay this frame.
	tm.tile_map.get_parent().queue_free()
	await BattlePlayback.play(tm.tile_map, hud, tm._actor_lookup(), [cast])
	assert_false(is_instance_valid(hud))

func test_hover_fade_cannot_hide_a_new_attack():
	hud.update_target_stats(defender.display_state)
	hud.clear_target_stats()
	hud.present_attack(attacker.display_state, defender.display_state)
	await wait_seconds(0.2)
	assert_true(hud.target_card.visible)
	assert_eq(hud.target_card.modulate.a, 1.0)

func _taunt_player(move_range: int) -> void:
	tm.playback_enabled = false
	var taunt: SkillData = load("res://data/skills/taunt.tres")
	defender.class_data.skills.append(taunt)
	attacker.class_data.move_range = move_range
	var state := tm.battle_state
	state.units[2].cell = Vector2i(3, 0)
	state.current_unit_id = 2
	state.turn_queue.assign([1])
	await tm._submit(BattleAction.cast(2, taunt, 1))
	assert_eq(tm.current_actor, attacker)
	assert_false(tm._is_human_turn())
	tm.request_end_turn()
	assert_eq(state.units[1].taunt_source_id, 2)
	await wait_seconds(0.6)
	assert_eq(state.units[1].taunt_source_id, 0)
	assert_true(tm._is_human_turn())

func test_taunted_player_automatically_moves_and_attacks():
	await _taunt_player(2)
	assert_eq(tm.battle_state.units[1].cell, Vector2i(2, 0))
	assert_eq(defender.current_armor, 0)

func test_taunted_player_closes_distance_when_out_of_reach():
	await _taunt_player(1)
	assert_eq(tm.battle_state.units[1].cell, Vector2i.RIGHT)
	assert_eq(defender.current_armor, 10)

func test_reset_discards_in_flight_ai_plan():
	tm.playback_enabled = false
	tm.request_end_turn()
	assert_eq(tm.current_actor, defender)
	assert_not_null(tm._planner)
	tm.reset_battle()
	assert_null(tm._planner)
	tm.register_actor(attacker)
	tm.register_actor(defender)
	tm.start_battle()
	await wait_seconds(0.5)
	assert_eq(tm.current_actor, attacker)
	assert_eq(tm.battle_state.round_number, 1)
	assert_eq(attacker.current_health, 5)
	assert_eq(attacker.current_armor, 10)

func test_animated_victory_updates_roster_and_hud_once():
	await _check_victory(true)

func test_instant_victory_updates_roster_and_hud_once():
	await _check_victory(false)

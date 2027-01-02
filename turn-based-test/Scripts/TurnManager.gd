@tool
extends Node2D

const AIConfigResource = preload("res://Scripts/ai_config.gd")

# MARK: - Signals
signal turn_changed(is_player_turn: bool)
signal game_over(player_won: bool)
signal turn_queue_changed

@export_group("AI Settings")
## Used for allied turns when AI player is enabled.
@export var player_ai_config: AIConfigResource
## Used for enemy turns in both game modes.
@export var enemy_ai_config: AIConfigResource
@export_group("")

# MARK: - Node References
var tile_map: TileMapLayer = null
var arena_bounds := BattleState.DEFAULT_ARENA
var grid_layer: TileMapLayer = null
var combat_ui: Node = null

# MARK: - Actor Management
var friendly_actors: Array[Actor] = []
var enemy_actors: Array[Actor] = []
var _next_unit_id := 1
var battle_state: BattleState
var breakable_props: Dictionary[Vector2i, Sprite2D] = {}
var _standalone_watchers: Array[BattleState.OverwatchState] = []
var playback_enabled := true
var _turn_serial := 0
var _planner: Thread
var round_number := 0

# MARK: - Initiative & Turn Queue
var turn_queue: Array[Actor] = []
var current_actor: Actor = null
var actor_start_global_pos: Vector2 = Vector2.ZERO

# MARK: - Grid & Highlighting
var reachable_cells: Dictionary = {}
var highlighted_cells: Array[Vector2i] = []
var _preview_enemy: UnitState
var _damage_target: Actor
var _forecast_cell := BattleAction.NO_CELL
var _preview_edges := PackedVector2Array()
var _attack_preview_edges := PackedVector2Array()
const PREVIEW_WIDTH := 2.0
const TILE_SOURCE_ID = 1
const HIGHLIGHT_ATLAS_COORDS = Vector2i(0, 0)
const ATTACK_ATLAS_COORDS = Vector2i(1, 0)

# MARK: - Queue Hover Highlight
var queue_hover_cell: Vector2i = Vector2i(-1, -1)
const QUEUE_HOVER_ATLAS = Vector2i(0, 1)

# MARK: - Phase State
const Phase = BattleState.Phase
var current_phase: BattleState.Phase = Phase.MOVE
var is_processing_move: bool = false

# MARK: - UI & Cursors
const CURSOR_SWORD = preload("res://ART/cursors/sword.png")
const CURSOR_DEFAULT = preload("res://ART/cursors/arrow.png")
const CURSOR_HOTSPOT = Vector2(16, 16)

# MARK: - Skill Tracking
var selected_skill: SkillData = null

# MARK: - Lifecycle
func _ready() -> void:
	if Engine.is_editor_hint(): return
	add_to_group("turn_manager")  # RESTORED: Actor.move_to / die / Ironclad cleanup find us via this group

	tile_map = get_parent() as TileMapLayer
	# Terrain is sparse. The painted floor defines the playable rectangle.
	var floor_layer := tile_map.get_node_or_null("BackGroundLayer") as TileMapLayer
	if floor_layer and floor_layer.get_used_rect().has_area():
		arena_bounds = floor_layer.get_used_rect()
	grid_layer = tile_map.get_node_or_null("GridLayer") as TileMapLayer
	combat_ui = get_node_or_null("../../CombatUI")
	if combat_ui:
		combat_ui.basic_attack_selected.connect(_on_basic_attack_selected)
		combat_ui.skill_selected.connect(_on_skill_selected)
		combat_ui.end_turn_requested.connect(request_end_turn)
		combat_ui.queue_hovered.connect(highlight_actor_from_queue)
		combat_ui.queue_exited.connect(_clear_queue_highlight)

	for child in get_children():
		if child is Actor:
			register_actor(child)

func register_actor(actor: Actor) -> void:
	if actor in friendly_actors or actor in enemy_actors:
		return
	actor.battle_id = _next_unit_id
	_next_unit_id += 1
	if actor.is_friendly:
		friendly_actors.append(actor)
	else:
		enemy_actors.append(actor)
	if not actor.died.is_connected(_on_actor_died):
		actor.died.connect(_on_actor_died)

func _on_actor_died(actor: Actor) -> void:
	friendly_actors.erase(actor)
	enemy_actors.erase(actor)
	turn_queue.erase(actor)

func _join_planner() -> void:
	if _planner and _planner.is_started():
		_planner.wait_to_finish()
	_planner = null

func _exit_tree() -> void:
	_turn_serial += 1
	_join_planner()

func reset_battle() -> void:
	_join_planner()
	battle_state = null
	breakable_props.clear()
	_turn_serial += 1
	_next_unit_id = 1
	round_number = 0
	_clear_queue_highlight()
	_clear_turn_selection()
	friendly_actors.clear()
	enemy_actors.clear()
	turn_queue.clear()
	_standalone_watchers.clear()
	actor_start_global_pos = Vector2.ZERO
	is_processing_move = false
	set_process_unhandled_input(true)

## Capture between actions, while actor positions are snapped to the grid.
func capture_battle_state() -> BattleState:
	if battle_state:
		return battle_state.clone()
	var costs: Dictionary[Vector2i, int] = {}
	if tile_map:
		for cell in tile_map.get_used_cells():
			costs[cell] = _get_tile_cost(cell)
	var state := BattleState.new(costs, arena_bounds, breakable_props.keys())
	state.round_number = round_number
	state.current_phase = current_phase
	var roster := friendly_actors + enemy_actors
	for actor in roster:
		if is_instance_valid(actor) and not actor.is_dead:
			var unit := actor.display_state.clone()
			unit.cell = tile_map.local_to_map(tile_map.to_local(actor.global_position))
			unit.taunt_source_id = BattleState.NO_UNIT
			if is_instance_valid(actor.taunt_source) and actor.taunt_source in roster and not actor.taunt_source.is_dead:
				unit.taunt_source_id = actor.taunt_source.battle_id
			state.units[unit.id] = unit
	if is_instance_valid(current_actor) and state.units.has(current_actor.battle_id):
		state.current_unit_id = current_actor.battle_id
		state.turn_start_cell = tile_map.local_to_map(tile_map.to_local(actor_start_global_pos))
	for actor in turn_queue:
		if is_instance_valid(actor) and state.units.has(actor.battle_id):
			state.turn_queue.append(actor.battle_id)
	for watcher in _standalone_watchers:
		if state.units.has(watcher.unit_id):
			state.overwatch_watchers.append(BattleState.OverwatchState.new(watcher.unit_id, watcher.skill, watcher.effect))
	return state

func initialize_game() -> void:
	_snap_all_actors_to_grid()
	battle_state = capture_battle_state()
	BattleRules.start(battle_state)
	var actors := _actor_lookup()
	_sync_views(actors, battle_state)
	_show_turn(actors)

func start_battle() -> void:
	initialize_game()

func _actor_lookup() -> Dictionary[int, Actor]:
	var lookup: Dictionary[int, Actor] = {}
	for actor in friendly_actors + enemy_actors:
		lookup[actor.battle_id] = actor
	return lookup

func _sync_views(actors: Dictionary[int, Actor], state: BattleState) -> void:
	BattlePlayback.sync(tile_map, actors, state)
	if not battle_state:
		_standalone_watchers.assign(state.overwatch_watchers)
	for id in actors:
		if state.units[id].is_dead:
			actors[id].died.emit(actors[id])
			if not battle_state:
				turn_queue_changed.emit()
	if combat_ui:
		combat_ui.refresh_cards()

func _submit(action: BattleAction) -> bool:
	if is_processing_move:
		return false
	var actors := _actor_lookup()
	var state := battle_state
	if not state:
		state = capture_battle_state()
		state.current_unit_id = action.actor_id
	var path: Array[Vector2i] = []
	if playback_enabled and state.current_phase != Phase.RETREAT and action.type == BattleAction.Type.MOVE and state.units.has(action.actor_id):
		path = BattleGrid.move_path(state, state.units[action.actor_id], action.destination)
	var events := BattleRules.apply(state, action, battle_state != null)
	if events.is_empty():
		return false
	var was_ai_player := SquadManager.ai_player
	is_processing_move = true
	if combat_ui:
		combat_ui.obstacle_hint.hide()
	_set_damage_preview(null)
	_set_enemy_preview(null)
	var serial := _turn_serial
	if playback_enabled:
		await BattlePlayback.play(tile_map, combat_ui, actors, events, path, breakable_props)
	if serial != _turn_serial:
		return false
	for event in events:
		if event.type == BattleEvent.Type.OBSTACLE_BROKEN:
			tile_map.erase_cell(event.cell)
			var prop: Sprite2D = breakable_props.get(event.cell)
			breakable_props.erase(event.cell)
			if is_instance_valid(prop):
				prop.free()
	_sync_views(actors, state)
	is_processing_move = false
	if not battle_state and state.result != BattleState.Result.ONGOING:
		game_over.emit(state.result == BattleState.Result.FRIENDLY_WIN)
	elif battle_state:
		if events.back().type in [BattleEvent.Type.TURN_STARTED, BattleEvent.Type.GAME_OVER]:
			_show_turn(actors)
		elif was_ai_player != SquadManager.ai_player and current_actor.is_friendly:
			_show_turn(actors)
		elif _is_human_turn():
			_switch_to_attack_phase()
	return true

func _get_actor_initiative(actor: Actor) -> int:
	return actor.class_data.initiative if actor.class_data else 0

func _clear_turn_selection() -> void:
	_set_enemy_preview(null)
	_clear_highlight()
	current_actor = null
	current_phase = Phase.MOVE
	selected_skill = null
	Input.set_custom_mouse_cursor(CURSOR_DEFAULT, Input.CURSOR_ARROW, CURSOR_HOTSPOT)

func set_ai_player(enabled: bool) -> void:
	if SquadManager.ai_player == enabled:
		return
	SquadManager.ai_player = enabled
	# Playback owns the current action until _submit finishes syncing the views.
	if is_processing_move or not is_instance_valid(current_actor):
		return
	if current_actor.is_friendly and _unit_for(current_actor).taunt_source_id == BattleState.NO_UNIT:
		_join_planner()
		_show_turn(_actor_lookup())
	elif combat_ui:
		combat_ui.show_ai_turn(current_actor.display_state)

func _show_turn(actors: Dictionary[int, Actor]) -> void:
	_turn_serial += 1
	var serial := _turn_serial
	_clear_queue_highlight()
	_clear_turn_selection()
	round_number = battle_state.round_number
	turn_queue.clear()
	for id in battle_state.turn_queue:
		turn_queue.append(actors[id])
	var entries: Array[UnitState] = []
	if battle_state.result != BattleState.Result.ONGOING:
		if combat_ui:
			combat_ui.show_turn(entries, false)
		turn_queue_changed.emit()
		game_over.emit(battle_state.result == BattleState.Result.FRIENDLY_WIN)
		return
	current_actor = actors[battle_state.current_unit_id]

	current_phase = battle_state.current_phase
	actor_start_global_pos = tile_map.to_global(tile_map.map_to_local(battle_state.turn_start_cell))
	if combat_ui:
		entries.append(current_actor.display_state)
		for actor in turn_queue:
			entries.append(actor.display_state)
		combat_ui.show_turn(entries, _is_human_turn())
	turn_queue_changed.emit()

	if _is_human_turn():
		print("⚔️ Ваш ход: %s (Init: %d)" % [current_actor.name, _get_actor_initiative(current_actor)])
		turn_changed.emit(true)
		if not _can_actor_act(current_actor):
			print("⚠️ %s оглушен, ход пропущен." % current_actor.name)
			await get_tree().create_timer(0.5, false).timeout
			if serial == _turn_serial:
				_complete_actor_turn()
		elif current_phase in [Phase.ATTACK, Phase.RETREAT]:
			_switch_to_attack_phase()
		else:
			_highlight_available_moves(current_actor)
	else:
		var acting_unit := current_actor
		print("🤖 AI: %s (Init: %d)" % [acting_unit.name, _get_actor_initiative(acting_unit)])
		turn_changed.emit(false)
		await _execute_ai_turn(serial)
		if serial == _turn_serial:
			_complete_actor_turn()

func _is_human_turn() -> bool:
	return (not is_processing_move and is_instance_valid(current_actor)
		and current_actor.is_friendly and not SquadManager.ai_player
		and _unit_for(current_actor).taunt_source_id == BattleState.NO_UNIT)

func request_end_turn() -> void:
	if _is_human_turn() and not is_processing_move:
		_complete_actor_turn()
		
# MARK: - Input Handling
var _pointer := Vector2.ZERO

func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		_pointer = event.position

func _unhandled_input(event: InputEvent) -> void:
	if not _is_human_turn():
		return
	if event is InputEventMouseMotion:
		if tile_map:
			var target_cell := tile_map.local_to_map(tile_map.make_canvas_position_local(event.position))
			_update_hover_stats(target_cell)
			_update_attack_cursor(target_cell)
		return

	if event is InputEventKey and event.pressed and not event.is_echo():
		if event.keycode == KEY_SPACE:
			if not is_processing_move:
				if current_phase == Phase.MOVE:
					_switch_to_attack_phase()
				elif current_phase in [Phase.ATTACK, Phase.RETREAT]:
					_complete_actor_turn()
			return

		if event.keycode == KEY_E or event.is_action_pressed("end_turn"):
			request_end_turn()
			return

	if Engine.is_editor_hint() or is_processing_move:
		return

	if event is InputEventMouseButton and event.pressed:
		var target_cell := tile_map.local_to_map(tile_map.make_canvas_position_local(event.position))
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_cancel_current_action()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_handle_left_click(target_cell)

# MARK: - GDD Status Effect Checks
func _unit_for(actor: Actor) -> UnitState:
	return battle_state.units[actor.battle_id] if battle_state else actor.display_state

func _can_actor_move(actor: Actor) -> bool:
	var unit := _unit_for(actor)
	return not (unit.is_dead or unit.is_stunned or unit.is_rooted)

func _can_actor_attack(actor: Actor) -> bool:
	var unit := _unit_for(actor)
	return not (unit.is_dead or unit.is_stunned or unit.is_disarmed)

func _can_actor_act(actor: Actor) -> bool:
	return _can_actor_move(actor) or _can_actor_attack(actor)

# MARK: - Action Handlers
func _cancel_current_action() -> void:
	if not _is_human_turn():
		return
	selected_skill = null
	if current_phase == Phase.ATTACK:
		# Existing undo behavior keeps any damage and spent reactions.
		BattleRules.cancel_move(battle_state)
		_sync_views(_actor_lookup(), battle_state)
		current_phase = battle_state.current_phase
		Input.set_custom_mouse_cursor(CURSOR_DEFAULT, Input.CURSOR_ARROW, CURSOR_HOTSPOT)
		_highlight_available_moves(current_actor)
		if combat_ui:
			combat_ui.update_phase_indicator(current_phase)

func _handle_left_click(target_cell: Vector2i) -> void:
	if not _is_human_turn() or not battle_state.contains(target_cell):
		return
	var id := current_actor.battle_id
	if current_phase in [Phase.MOVE, Phase.RETREAT]:
		if target_cell in reachable_cells:
			await _submit(BattleAction.move(id, target_cell))
		return
	if _selected_skill_is_move_style():
		if target_cell in highlighted_cells:
			await _submit(BattleAction.cast(id, selected_skill, 0, target_cell))
		else:
			_complete_actor_turn()
		return
	if selected_skill and not selected_skill.requires_target:
		await _submit(BattleAction.cast(id, selected_skill))
		return
	if target_cell not in highlighted_cells:
		return
	if not selected_skill and battle_state.is_breakable(target_cell):
		await _submit(BattleAction.break_obstacle(id, target_cell))
		return
	var target := BattleGrid.unit_at(battle_state, target_cell)
	if target and target.is_friendly and selected_skill and battle_state.units[id].has_upgrade("Laquearius"):
		var action := BattleAction.cast(id, selected_skill, target.id)
		if BattleRules.new(battle_state).is_legal(action):
			var dialog := ConfirmationDialog.new()
			dialog.dialog_text = "Allied Rescue costs this ally 5 HP, ignoring armor. Proceed?"
			dialog.confirmed.connect(func(): _submit(action))
			dialog.visibility_changed.connect(func():
				if not dialog.visible:
					dialog.queue_free())
			add_child(dialog)
			dialog.popup_centered()
	elif not target or target.is_friendly:
		_complete_actor_turn()
	elif selected_skill:
		await _submit(BattleAction.cast(id, selected_skill, target.id))
	else:
		await _submit(BattleAction.attack(id, target.id))

func _switch_to_attack_phase() -> void:
	if battle_state.current_phase == Phase.RETREAT:
		current_phase = Phase.RETREAT
		selected_skill = null
		_highlight_available_moves(current_actor)
		if combat_ui:
			combat_ui.update_phase_indicator(current_phase)
		return
	BattleRules.begin_attack(battle_state)
	current_phase = battle_state.current_phase
	if combat_ui:
		combat_ui.update_phase_indicator(current_phase)
	# RESTORED: move-style skills (Ironclad Advance) highlight with the MOVE
	# overlay and accept clicks on empty destination tiles — never the attack overlay.
	if _selected_skill_is_move_style():
		_highlight_move_style_targets(current_actor)
	else:
		_highlight_attack_range(current_actor)

func _complete_actor_turn() -> void:
	if is_instance_valid(current_actor):
		_submit(BattleAction.end_turn(current_actor.battle_id))

# MARK: - Skill Handling
func _on_basic_attack_selected() -> void:
	if not _is_human_turn():
		return
	selected_skill = null
	_switch_to_attack_phase()

func _on_skill_selected(skill: SkillData) -> void:
	if not _is_human_turn():
		return
	if not _unit_for(current_actor).can_use_skill(skill):
		return
	selected_skill = skill
	_switch_to_attack_phase()


func _selected_skill_is_move_style() -> bool:
	return is_move_style_skill(selected_skill)

func is_move_style_skill(skill: SkillData) -> bool:
	if skill == null or skill.effects.is_empty():
		return false
	for effect in skill.effects:
		if effect is IroncladAdvanceEffect:
			return true
	return false

func _highlight_move_style_targets(actor: Actor) -> void:
	_clear_highlight()
	if not grid_layer:
		return
	for effect in selected_skill.effects:
		if effect is IroncladAdvanceEffect:
			var cells := BattleGrid.advance_cells(battle_state, battle_state.units[actor.battle_id], effect)
			var source := _get_valid_source_id()
			for cell in cells:
				grid_layer.set_cell(cell, source, HIGHLIGHT_ATLAS_COORDS)
				highlighted_cells.append(cell)
			return

# MARK: - AI Logic (Per-Actor)
func _execute_ai_turn(serial: int) -> void:
	# Search an isolated snapshot during the existing turn announcement.
	# Only the main thread touches actors, playback, and the live battle.
	var ai := EnemyAI.new()
	ai.configure(player_ai_config if current_actor.is_friendly else enemy_ai_config)
	var snapshot := battle_state.clone()
	var worker := Thread.new()
	_planner = worker
	var started := not OS.has_feature("web") and worker.start(ai.plan_turn.bind(snapshot)) == OK
	await get_tree().create_timer(0.4, false).timeout
	while serial == _turn_serial and (get_tree().paused or (started and worker.is_alive())):
		await get_tree().process_frame
	if serial != _turn_serial:
		return
	var plan: EnemyAI.Plan = worker.wait_to_finish() if started else ai.plan_turn(snapshot)
	_planner = null
	for action in plan.actions:
		if serial != _turn_serial or not await _submit(action):
			return
	
# MARK: - Grid & Highlighting Helpers
func _get_tile_cost(cell: Vector2i) -> int:
	if battle_state:
		return battle_state.tile_cost(cell)
	if not arena_bounds.has_point(cell):
		return BattleState.BLOCKED
	if not tile_map: return 1
	var tile_data = tile_map.get_cell_tile_data(cell)
	if not tile_data: return 1
	var cost = tile_data.get_custom_data("move_cost")
	return BattleState.BLOCKED if cost <= 0 else cost

func _highlight_available_moves(actor: Actor) -> void:
	_clear_highlight()
	var unit := battle_state.units[actor.battle_id]
	reachable_cells = BattleGrid.steps(battle_state, unit) if current_phase == Phase.RETREAT else BattleGrid.reachable(battle_state, unit.cell, unit.move_range())
	if grid_layer:
		var source := _get_valid_source_id()
		for cell in reachable_cells:
			grid_layer.set_cell(cell, source, HIGHLIGHT_ATLAS_COORDS)
			highlighted_cells.append(cell)

func _highlight_attack_range(actor: Actor) -> void:
	_clear_highlight()
	var unit := battle_state.units[actor.battle_id]
	if not selected_skill and not battle_state.breakable_cells.is_empty():
		var rules := BattleRules.new(battle_state)
		for cell in battle_state.breakable_cells:
			if rules.is_legal(BattleAction.break_obstacle(unit.id, cell)):
				highlighted_cells.append(cell)
				if grid_layer:
					grid_layer.set_cell(cell, _get_valid_source_id(), ATTACK_ATLAS_COORDS)
				if breakable_props.has(cell):
					breakable_props[cell].modulate = Color(1.5, 1.25, 0.7)
	var pattern := selected_skill.attack_pattern if selected_skill else unit.basic_pattern()
	var offsets: Array = pattern.relative_cells if pattern and not pattern.relative_cells.is_empty() else BattleGrid.DIRECTIONS
	if selected_skill and unit.has_upgrade("Dimachaerus") and not unit.is_rooted:
		offsets = offsets.duplicate()
		for step: Vector2i in BattleGrid.DIRECTIONS:
			for reach in [2, 3]:
				if BattleGrid.open(battle_state, unit.cell + step * (reach - 1)):
					offsets.append(step * reach)
	for offset: Vector2i in offsets:
		var cell := unit.cell + offset
		if battle_state.tile_cost(cell) < BattleState.BLOCKED and offset != Vector2i.ZERO and BattleGrid.covers(unit, cell, selected_skill):
			if grid_layer:
				grid_layer.set_cell(cell, _get_valid_source_id(), ATTACK_ATLAS_COORDS)
			highlighted_cells.append(cell)

func _clear_highlight() -> void:
	_preview_step(BattleAction.NO_CELL)
	_set_damage_preview(null)
	if grid_layer:
		for cell in highlighted_cells:
			grid_layer.erase_cell(cell)
	highlighted_cells.clear()
	for prop in breakable_props.values():
		prop.modulate = Color.WHITE
	reachable_cells.clear()

# MARK: - Movement & Collision Helpers
func _get_actor_at_cell(cell: Vector2i, list: Array[Actor]) -> Actor:
	for actor in list:
		if is_instance_valid(actor) and not actor.is_dead:
			if cell == tile_map.local_to_map(tile_map.to_local(actor.global_position)): return actor
	return null

func _get_valid_source_id() -> int:
	var source_id = TILE_SOURCE_ID
	if grid_layer and grid_layer.tile_set and grid_layer.tile_set.get_source_count() > 0:
		var first_id = grid_layer.tile_set.get_source_id(0)
		if source_id == 0 and first_id != -1: source_id = first_id
	return source_id

func _snap_all_actors_to_grid() -> void:
	if not tile_map: return
	for actor in friendly_actors + enemy_actors:
		if is_instance_valid(actor):
			var cell = tile_map.local_to_map(tile_map.to_local(actor.global_position))
			actor.global_position = tile_map.to_global(tile_map.map_to_local(cell))

func _process(_delta: float) -> void:
	if Engine.is_editor_hint() or not battle_state or not _is_human_turn():
		return
	var enemy: Actor
	var step := BattleAction.NO_CELL
	var obstacle := BattleAction.NO_CELL
	if not get_viewport().gui_get_hovered_control():
		var cell := tile_map.local_to_map(tile_map.make_canvas_position_local(_pointer))
		enemy = _get_actor_at_cell(cell, enemy_actors)
		if cell in reachable_cells:
			step = cell
		elif battle_state.contains(cell) and battle_state.tile_cost(cell) >= BattleState.BLOCKED:
			obstacle = cell
	if combat_ui:
		if obstacle == BattleAction.NO_CELL:
			combat_ui.obstacle_hint.hide()
		else:
			var top := tile_map.map_to_local(obstacle) - Vector2(0, tile_map.tile_set.tile_size.y * 0.5)
			combat_ui.show_obstacle_hint(tile_map.get_global_transform_with_canvas() * top,
				battle_state.is_breakable(obstacle), not selected_skill and obstacle in highlighted_cells)
	_preview_step(step)
	_set_enemy_preview(_unit_for(enemy) if enemy else null)
	_set_damage_preview(enemy)

func _preview_step(cell: Vector2i) -> void:
	if cell == _forecast_cell or not combat_ui or not combat_ui.player_card:
		return
	_forecast_cell = cell
	combat_ui.player_card.set_damage_preview(null)
	if cell != BattleAction.NO_CELL and battle_state:
		var forecast := battle_state.clone()
		var id := forecast.current_unit_id
		BattleRules.apply(forecast, BattleAction.move(id, cell), false)
		combat_ui.player_card.set_damage_preview(forecast.units[id])

func _set_damage_preview(enemy: Actor) -> void:
	if enemy and (current_phase != Phase.ATTACK or _unit_for(enemy).cell not in highlighted_cells
			or (selected_skill and not selected_skill.requires_target)):
		enemy = null
	# Changing the action clears the highlights and invalidates this cached hover.
	if enemy == _damage_target:
		return
	if combat_ui and combat_ui.player_card:
		combat_ui.player_card.set_damage_preview(null)
	if is_instance_valid(_damage_target):
		var old_bars := _damage_target.get_node_or_null("UnitBars") as UnitBars
		if old_bars:
			old_bars.set_damage_preview(null)
		if combat_ui and combat_ui.target_card:
			combat_ui.target_card.set_damage_preview(null)
	_damage_target = enemy
	if not enemy:
		return

	# Resolve all hits and reactions without spending resources or ticking the turn.
	var id := current_actor.battle_id
	var action := BattleAction.attack(id, enemy.battle_id)
	if selected_skill:
		action = BattleAction.cast(id, selected_skill, enemy.battle_id)
	var forecast := battle_state.clone()
	var prediction := BattleRules.apply(forecast, action, false)
	if prediction.is_empty():
		return
	if combat_ui and combat_ui.player_card:
		combat_ui.player_card.set_damage_preview(forecast.units[id])
		var notes := PackedStringArray()
		for event in prediction:
			if event.type == BattleEvent.Type.BUFF:
				notes.append(event.name)
			if event.type == BattleEvent.Type.DAMAGE and event.target_id != enemy.battle_id:
				notes.append("%s −%d" % [forecast.units[event.target_id].class_data.display_name, event.hp_damage + event.absorbed])
		if selected_skill and forecast.units[id].has_upgrade("Thraex") and _unit_for(enemy).health * 2 <= _unit_for(enemy).max_health:
			notes.append("Predator's Instinct")
		combat_ui.player_card.forecast_label.text = "\n".join(notes)
	var after := forecast.units[enemy.battle_id]
	var before := _unit_for(enemy)
	if after.armor == before.armor and after.health == before.health:
		return
	var bars := enemy.get_node_or_null("UnitBars") as UnitBars
	if bars:
		bars.set_damage_preview(after)
	if combat_ui and combat_ui.target_card:
		combat_ui.update_target_stats(enemy.display_state)
		combat_ui.target_card.set_damage_preview(after)

func _set_enemy_preview(unit: UnitState) -> void:
	if unit == _preview_enemy:
		return
	_preview_enemy = unit
	_preview_edges.clear()
	_attack_preview_edges.clear()
	queue_redraw()
	if not unit:
		return
	var cells := BattleGrid.reachable(battle_state, unit.cell, unit.move_range())
	# Include the starting tile so the outline wraps around the enemy too.
	cells[unit.cell] = 0
	if unit.is_stunned:
		_preview_edges = _outline_edges(cells)
		return

	var offsets := _threat_offsets(unit)
	var taunter: UnitState = battle_state.units.get(unit.taunt_source_id)
	var threatened := {}
	for origin: Vector2i in cells:
		for offset: Vector2i in offsets:
			var target := origin + offset
			if offset == Vector2i.ZERO or battle_state.tile_cost(target) >= BattleState.BLOCKED:
				continue
			if not taunter or target == taunter.cell:
				threatened[target] = true
	_attack_preview_edges = _outline_edges(threatened)
	_preview_edges = _outline_edges(cells, threatened)

func _threat_offsets(unit: UnitState) -> Dictionary:
	var offsets := {}
	if not unit.is_disarmed:
		var pattern := unit.basic_pattern()
		var basic: Array = pattern.relative_cells if pattern and not pattern.relative_cells.is_empty() else BattleGrid.DIRECTIONS
		for offset in basic:
			offsets[offset] = true
	if not unit.class_data:
		return offsets
	for skill in unit.class_data.skills:
		if not unit.can_use_skill(skill) or skill.effects.is_empty():
			continue
		if not skill.requires_target:
			# Overwatch threatens its trigger area. Movement and buffs have no targets.
			for effect in skill.effects:
				if effect is OverwatchEffect and skill.attack_pattern:
					for offset in skill.attack_pattern.relative_cells:
						offsets[offset] = true
			continue
		if unit.has_upgrade("Dimachaerus") and not unit.is_rooted:
			for step: Vector2i in BattleGrid.DIRECTIONS:
				offsets[step * 2] = true
				offsets[step * 3] = true
		for x in range(-skill.cast_range, skill.cast_range + 1):
			for y in range(-skill.cast_range, skill.cast_range + 1):
				var offset := Vector2i(x, y)
				if BattleGrid.skill_covers(skill, offset):
					offsets[offset] = true
	return offsets

func _outline_edges(cells: Dictionary, attack_cells: Dictionary = {}) -> PackedVector2Array:
	var edges := PackedVector2Array()
	var half_size := Vector2(tile_map.tile_set.tile_size) * 0.5
	for cell: Vector2i in cells:
		var center := tile_map.map_to_local(cell)
		for step: Vector2i in BattleGrid.DIRECTIONS:
			if cells.has(cell + step):
				continue
			var midpoint := center + Vector2(step) * half_size
			# Inset blue where both outlines follow the same tile edge.
			if attack_cells.has(cell) != attack_cells.has(cell + step):
				midpoint -= Vector2(step) * PREVIEW_WIDTH
			var tangent := Vector2(step).orthogonal() * half_size
			edges.append(midpoint - tangent)
			edges.append(midpoint + tangent)
	return edges

func _draw() -> void:
	if not _attack_preview_edges.is_empty():
		draw_multiline(_attack_preview_edges, Color("#ff3845"), PREVIEW_WIDTH)
	if not _preview_edges.is_empty():
		draw_multiline(_preview_edges, Color("#268aff"), PREVIEW_WIDTH)

func _update_hover_stats(target_cell: Vector2i) -> void:
	var hovered_actor = _get_actor_at_cell(target_cell, friendly_actors + enemy_actors)

	if combat_ui:
		if hovered_actor:
			combat_ui.update_target_stats(hovered_actor.display_state)
		else:
			combat_ui.clear_target_stats()

func _update_attack_cursor(target_cell: Vector2i) -> void:
	if current_phase != Phase.ATTACK or not current_actor:
		Input.set_custom_mouse_cursor(CURSOR_DEFAULT, Input.CURSOR_ARROW, CURSOR_HOTSPOT)
		return

	var target_enemy = _get_actor_at_cell(target_cell, enemy_actors)
	var is_valid_target = target_cell in highlighted_cells and (target_enemy != null or
		(not selected_skill and battle_state.is_breakable(target_cell)))

	if is_valid_target:
		Input.set_custom_mouse_cursor(CURSOR_SWORD, Input.CURSOR_ARROW, CURSOR_HOTSPOT)
	else:
		Input.set_custom_mouse_cursor(CURSOR_DEFAULT, Input.CURSOR_ARROW, CURSOR_HOTSPOT)

# MARK: - Queue Hover Highlight
func highlight_actor_from_queue(unit_id: int) -> void:
	if not battle_state or not grid_layer or is_processing_move:
		return
	var unit: UnitState = battle_state.units.get(unit_id)
	if not unit or unit.is_dead:
		return
	_clear_queue_highlight()
	var cell := unit.cell
	queue_hover_cell = cell

	# Only draw if we aren't already highlighting this cell for move/attack
	if not highlighted_cells.has(cell):
		grid_layer.set_cell(cell, _get_valid_source_id(), QUEUE_HOVER_ATLAS)

func _clear_queue_highlight() -> void:
	if queue_hover_cell != Vector2i(-1, -1) and grid_layer:
		# Don't erase it if it's currently being used for move/attack highlights
		if not highlighted_cells.has(queue_hover_cell):
			grid_layer.set_cell(queue_hover_cell, -1, Vector2i(-1, -1))
	queue_hover_cell = Vector2i(-1, -1)

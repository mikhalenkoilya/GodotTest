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
	# RESTORED: a dead watcher must not keep a pending overwatch stance
	for w in overwatch_watchers.duplicate():
		if w["actor"] == actor:
			overwatch_watchers.erase(w)

	friendly_actors.erase(actor)
	enemy_actors.erase(actor)
	turn_queue.erase(actor)

	actor.queue_free()
	# Live actions advance only after all events have played.
	if not battle_state:
		_check_win_conditions()
		turn_queue_changed.emit()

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
	_turn_serial += 1
	_next_unit_id = 1
	round_number = 0
	_clear_queue_highlight()
	_clear_turn_selection()
	friendly_actors.clear()
	enemy_actors.clear()
	turn_queue.clear()
	overwatch_watchers.clear()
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
	var state := BattleState.new(costs, arena_bounds)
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
	for entry in overwatch_watchers:
		var watcher: Actor = entry.actor
		if is_instance_valid(watcher) and state.units.has(watcher.battle_id) and not entry.fired:
			state.overwatch_watchers.append(BattleState.OverwatchState.new(watcher.battle_id, entry.skill, entry.effect))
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
	# Legacy standalone effects use actor references instead of battle IDs.
	overwatch_watchers.clear()
	for watcher in state.overwatch_watchers:
		overwatch_watchers.append({"actor": actors[watcher.unit_id], "skill": watcher.skill,
			"effect": watcher.effect, "fired": false})
	for id in actors:
		if state.units[id].is_dead:
			actors[id].died.emit(actors[id])
	if combat_ui:
		combat_ui.refresh_cards()

func _submit(action: BattleAction) -> bool:
	if is_processing_move:
		return false
	var actors := _actor_lookup()
	var state := battle_state
	var events: Array[BattleEvent] = []
	if state:
		events = BattleRules.apply(state, action)
	else:
		# Standalone encounters without an initiative loop own their turn ticks.
		state = capture_battle_state()
		state.current_unit_id = action.actor_id
		var resolver := BattleRules.new(state)
		if resolver.is_legal(action):
			resolver.resolve(action)
			events = resolver.events
	if events.is_empty():
		return false
	is_processing_move = true
	var serial := _turn_serial
	if playback_enabled:
		await BattlePlayback.play(tile_map, combat_ui, actors, events)
	if serial != _turn_serial:
		return false
	_sync_views(actors, state)
	is_processing_move = false
	if battle_state:
		if events.back().type in [BattleEvent.Type.TURN_STARTED, BattleEvent.Type.GAME_OVER]:
			_show_turn(actors)
		elif _is_human_turn():
			_switch_to_attack_phase()
	return true

func _get_actor_initiative(actor: Actor) -> int:
	return actor.class_data.initiative if actor.class_data else 0

func _clear_turn_selection() -> void:
	_clear_highlight()
	current_actor = null
	current_phase = Phase.MOVE
	selected_skill = null
	Input.set_custom_mouse_cursor(CURSOR_DEFAULT, Input.CURSOR_ARROW, CURSOR_HOTSPOT)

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

	actor_start_global_pos = current_actor.global_position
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
			await get_tree().create_timer(0.5).timeout
			if serial == _turn_serial:
				_complete_actor_turn()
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
func _unhandled_input(event: InputEvent) -> void:
	if not _is_human_turn():
		return
	if event is InputEventMouseMotion:
		_update_hover_stats()
		if tile_map:
			var target_cell = tile_map.local_to_map(tile_map.get_local_mouse_position())
			_update_attack_cursor(target_cell)
		return

	if event is InputEventKey and event.pressed and not event.is_echo():
		if event.keycode == KEY_SPACE:
			if not is_processing_move:
				if current_phase == Phase.MOVE:
					_switch_to_attack_phase()
				elif current_phase == Phase.ATTACK:
					_complete_actor_turn()
			return

		if event.keycode == KEY_E or event.is_action_pressed("end_turn"):
			request_end_turn()
			return

	if Engine.is_editor_hint() or is_processing_move:
		return

	if event is InputEventMouseButton and event.pressed:
		var target_cell = tile_map.local_to_map(tile_map.get_local_mouse_position())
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
	if current_phase == Phase.MOVE:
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
	var target := BattleGrid.unit_at(battle_state, target_cell)
	if not target or target.is_friendly:
		_complete_actor_turn()
	elif selected_skill:
		await _submit(BattleAction.cast(id, selected_skill, target.id))
	else:
		await _submit(BattleAction.attack(id, target.id))

func _switch_to_attack_phase() -> void:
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
			effect.highlight_targets(cells, self)

func execute_skill_for_ai(actor: Actor, skill: SkillData, target: Actor = null, destination_cell := BattleAction.NO_CELL) -> void:
	if not is_instance_valid(actor) or actor.is_dead:
		return
	var target_id := target.battle_id if is_instance_valid(target) else 0
	await _submit(BattleAction.cast(actor.battle_id, skill, target_id, destination_cell))


# MARK: - Overwatch (reaction stance) — RESTORED
var overwatch_watchers: Array[Dictionary] = []

func add_overwatch_watcher(actor: Actor, skill: SkillData, effect: SkillEffect) -> void:
	overwatch_watchers.append({"actor": actor, "skill": skill, "effect": effect, "fired": false})
	actor.put_skill_on_cooldown(skill)  # CD 2; если не выстрелит — урежем до 1 при истечении
	if is_inside_tree():
		print("🏹 %s enters Overwatch stance!" % actor.name)

func _is_cell_in_skill_pattern(watcher: Actor, skill: SkillData, cell: Vector2i) -> bool:
	if not arena_bounds.has_point(cell) or skill.attack_pattern == null: return false
	var w_cell := tile_map.local_to_map(tile_map.to_local(watcher.global_position))
	for offset in skill.attack_pattern.relative_cells:
		if w_cell + offset == cell: return true
	return false

func resolve_overwatch_reactions(mover: Actor, destination_global: Vector2) -> void:
	if overwatch_watchers.is_empty(): return
	var dest_cell := tile_map.local_to_map(tile_map.to_local(destination_global))
	for w in overwatch_watchers.duplicate():
		var watcher: Actor = w["actor"]
		if not is_instance_valid(watcher) or watcher.is_dead or watcher == mover: continue
		if watcher.is_friendly == mover.is_friendly: continue
		if not _is_cell_in_skill_pattern(watcher, w["skill"], dest_cell): continue
		w["fired"] = true
		overwatch_watchers.erase(w)  # стойка одноразовая
		await w["effect"].react(watcher, mover, self)

func _resolve_attack(attacker: Actor, target: Actor) -> void:
	await _submit(BattleAction.attack(attacker.battle_id, target.battle_id))

# MARK: - AI Logic (Per-Actor)
func _execute_ai_turn(serial: int) -> void:
	# Search an isolated snapshot during the existing turn announcement.
	# Only the main thread touches actors, playback, and the live battle.
	var ai := EnemyAI.new()
	ai.configure(player_ai_config if current_actor.is_friendly else enemy_ai_config)
	var snapshot := battle_state.clone()
	var worker := Thread.new()
	_planner = worker
	var started := worker.start(ai.plan_turn.bind(snapshot)) == OK
	await get_tree().create_timer(0.4).timeout
	while serial == _turn_serial and started and worker.is_alive():
		await get_tree().process_frame
	if serial != _turn_serial:
		return
	var plan: EnemyAI.Plan = worker.wait_to_finish() if started else ai.plan_turn(snapshot)
	_planner = null
	for action in plan.actions:
		if serial != _turn_serial or not await _submit(action):
			return
	
func _find_closest_friendly(enemy: Actor) -> Actor:
	var closest: Actor = null
	var min_dist = 99999
	var enemy_cell = tile_map.local_to_map(tile_map.to_local(enemy.global_position))

	for player in friendly_actors:
		if is_instance_valid(player) and not player.is_dead:
			var p_cell = tile_map.local_to_map(tile_map.to_local(player.global_position))
			var dist = abs(enemy_cell.x - p_cell.x) + abs(enemy_cell.y - p_cell.y)
			if dist < min_dist:
				min_dist = dist
				closest = player
	return closest

# MARK: - Grid & Highlighting Helpers
func _is_cell_in_attack_pattern(actor_cell: Vector2i, target_cell: Vector2i, actor: Actor) -> bool:
	var pattern: AttackPattern = null
	if is_instance_valid(actor):
		pattern = actor.current_basic_attack_pattern
	if pattern == null and actor.class_data:
		pattern = actor.class_data.attack_pattern

	if pattern == null or pattern.relative_cells.is_empty():
		return (abs(target_cell.x - actor_cell.x) + abs(target_cell.y - actor_cell.y)) <= 1
	for offset in pattern.relative_cells:
		if actor_cell + offset == target_cell: return true
	return false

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

func _calculate_reachable_cells(start_cell: Vector2i, max_cost: int) -> Dictionary:
	var state := battle_state if battle_state else capture_battle_state()
	return BattleGrid.reachable(state, start_cell, max_cost)

func _highlight_available_moves(actor: Actor) -> void:
	_clear_highlight()
	var unit := battle_state.units[actor.battle_id]
	reachable_cells = BattleGrid.reachable(battle_state, unit.cell, unit.move_range())
	if grid_layer:
		var source := _get_valid_source_id()
		for cell in reachable_cells:
			grid_layer.set_cell(cell, source, HIGHLIGHT_ATLAS_COORDS)
			highlighted_cells.append(cell)

func _highlight_attack_range(actor: Actor) -> void:
	_clear_highlight()
	var unit := battle_state.units[actor.battle_id]
	var pattern := selected_skill.attack_pattern if selected_skill else unit.basic_pattern()
	var offsets: Array = pattern.relative_cells if pattern and not pattern.relative_cells.is_empty() else BattleGrid.DIRECTIONS
	for offset: Vector2i in offsets:
		var cell := unit.cell + offset
		if battle_state.contains(cell) and offset != Vector2i.ZERO and BattleGrid.covers(unit, cell, selected_skill):
			if grid_layer:
				grid_layer.set_cell(cell, _get_valid_source_id(), ATTACK_ATLAS_COORDS)
			highlighted_cells.append(cell)

func _clear_highlight() -> void:
	if grid_layer:
		for cell in highlighted_cells:
			grid_layer.erase_cell(cell)
	highlighted_cells.clear()
	reachable_cells.clear()

# MARK: - Movement & Collision Helpers
func _try_move_actor_direct(actor: Actor, target_cell: Vector2i) -> bool:
	return await _submit(BattleAction.move(actor.battle_id, target_cell))

func _is_cell_occupied(cell: Vector2i) -> bool:
	for actor in friendly_actors + enemy_actors:
		if is_instance_valid(actor) and not actor.is_dead:
			if cell == tile_map.local_to_map(tile_map.to_local(actor.global_position)): return true
	return false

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

func _update_hover_stats() -> void:
	if not tile_map: return
	var local_mouse_pos = tile_map.get_local_mouse_position()
	var target_cell = tile_map.local_to_map(local_mouse_pos)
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
	var is_valid_target = target_enemy != null and target_cell in highlighted_cells

	if is_valid_target:
		Input.set_custom_mouse_cursor(CURSOR_SWORD, Input.CURSOR_ARROW, CURSOR_HOTSPOT)
	else:
		Input.set_custom_mouse_cursor(CURSOR_DEFAULT, Input.CURSOR_ARROW, CURSOR_HOTSPOT)

func _check_win_conditions() -> void:
	var live_friendlies = friendly_actors.filter(func(a): return is_instance_valid(a) and not a.is_dead)
	var live_enemies = enemy_actors.filter(func(e): return is_instance_valid(e) and not e.is_dead)

	if live_friendlies.is_empty():
		game_over.emit(false)
	elif live_enemies.is_empty():
		game_over.emit(true)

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

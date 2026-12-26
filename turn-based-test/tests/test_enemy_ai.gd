extends "res://addons/gut/test.gd"

# ==============================================================================
# TESTS: Enemy AI skill usage (Scripts/enemy_ai.gd + TurnManager AI integration)
#
# Uses a Bare TurnManager subclass (real grid/pathfinding/cooldown/overwatch
# logic, no UI) and real Actor nodes with a minimal SpriteFrames so hit/death
# animations resolve headless. Decision logic is tested via EnemyAI.choose_plan
# (pure), execution via take_turn / execute_skill_for_ai (integration).
# ==============================================================================

const SICA := "res://data/skills/sica_cut.tres"
const NET := "res://data/skills/net.tres"
const OVERWATCH := "res://data/skills/overwatch.tres"
const IRONCLAD := "res://data/skills/ironclad_advance.tres"
const PHALANX := "res://data/skills/phalanx_thrust.tres"
const CROSS_1 := "res://data/AttackShapes/cross_1.tres"
const CROSS_2 := "res://data/AttackShapes/cross_2.tres"
const DIA_2_EXCL := "res://data/AttackShapes/diamond_2_excl_cross_1.tres"
const DIA_3_EXCL := "res://data/AttackShapes/diamond_3_excl_cross_1.tres"
const SQUARE_1 := "res://data/AttackShapes/square_1.tres"

# Real TurnManager with UI-less _ready and instant, recorded attack resolution.
class BareTM:
	extends "res://Scripts/TurnManager.gd"
	var resolve_calls: Array = []
	var direct_moves: Array = []

	func _ready() -> void:
		pass # skip UI/cursor/group setup; fixture wires what the AI needs

	func _resolve_attack(attacker: Actor, target: Actor) -> void:
		resolve_calls.append([attacker, target])
		await target.take_damage(attacker.attack_damage, 0.0, null)

	func _try_move_actor_direct(actor: Actor, target_cell: Vector2i) -> bool:
		if _is_cell_occupied(target_cell):
			return false
		direct_moves.append([actor, target_cell])
		var pos := tile_map.to_global(tile_map.map_to_local(target_cell))
		await actor.move_to(pos) # real path: overwatch reactions included
		return true

var _nodes: Array = []

func before_each() -> void:
	_nodes = []

func after_each() -> void:
	for i in range(_nodes.size() - 1, -1, -1):
		var n: Node = _nodes[i]
		if is_instance_valid(n) and not n.is_queued_for_deletion():
			if n.is_in_group("turn_manager"):
				n.remove_from_group("turn_manager")
			n.queue_free()
	_nodes = []

func _make_tm() -> Node:
	var map := TileMapLayer.new()
	var ts := TileSet.new()
	ts.tile_size = Vector2i(16, 16) # deterministic map_to_local without painted tiles
	map.tile_set = ts
	add_child(map)
	_nodes.append(map)
	var tm := BareTM.new()
	# Keep tactical fixtures deterministic at the original three-turn horizon.
	tm.enemy_ai_config = AIConfig.new()
	tm.enemy_ai_config.adaptive_search = false
	tm.enemy_ai_config.search_depth = 3
	tm.player_ai_config = tm.enemy_ai_config.duplicate()
	map.add_child(tm)
	tm.tile_map = map
	tm.add_to_group("turn_manager") # Actor.move_to / die find us for overwatch/cleanup
	_nodes.append(tm)
	return tm

func _cd(atk: int, hp: int, armor: int, move: int, pattern_path: String) -> ClassData:
	var c := ClassData.new()
	c.attack_damage = atk
	c.max_hp = hp
	c.max_armor = armor
	c.move_range = move
	c.initiative = 10
	c.attack_pattern = load(pattern_path)
	return c

func _attach_sprite(actor: Actor) -> void:
	# take_damage()/die() only run their death branch when a sprite exists.
	var frames := SpriteFrames.new()
	for anim in ["idle", "walk", "attack", "hit", "death"]:
		if not frames.has_animation(anim):
			frames.add_animation(anim)
		frames.set_animation_speed(anim, 60.0)
		frames.set_animation_loop(anim, false)
		frames.add_frame(anim, PlaceholderTexture2D.new(), 1.0)
	var sprite := AnimatedSprite2D.new()
	sprite.name = "AnimatedSprite2D"
	sprite.sprite_frames = frames
	actor.add_child(sprite) # before entering the tree so @onready finds it

func _spawn(tm: Node, cell: Vector2i, friendly: bool, data: ClassData) -> Actor:
	var a := Actor.new()
	a.class_data = data
	a.is_friendly = friendly
	_attach_sprite(a)
	add_child(a)
	_nodes.append(a)
	a.global_position = tm.tile_map.to_global(tm.tile_map.map_to_local(cell))
	tm.register_actor(a)
	return a

func _cell(tm: Node, a: Actor) -> Vector2i:
	return tm.tile_map.local_to_map(tm.tile_map.to_local(a.global_position))

# ==============================================================================
# Decision making
# ==============================================================================

func test_thraex_prefers_sica_cut_over_basic_on_armored_target():
	var tm := _make_tm()
	var cd := _cd(14, 30, 20, 2, CROSS_1)
	var skills: Array[SkillData] = [load(SICA)]
	cd.skills = skills
	var enemy := _spawn(tm, Vector2i(0, 0), false, cd)
	_spawn(tm, Vector2i(1, 0), true, _cd(12, 30, 20, 2, CROSS_1))

	var plan := EnemyAI.new().choose_plan(enemy, tm)
	assert_not_null(plan.skill, "Sica Cut (75% bypass) must beat a basic attack vs armor")
	assert_eq(plan.skill.display_name, "Sica Cut")
	assert_eq(plan.move_cell, Vector2i(0, 0), "Already adjacent — no move needed")

func test_skill_on_cooldown_falls_back_to_basic_attack():
	var tm := _make_tm()
	var cd := _cd(14, 30, 20, 2, CROSS_1)
	var skills: Array[SkillData] = [load(SICA)]
	cd.skills = skills
	var enemy := _spawn(tm, Vector2i(0, 0), false, cd)
	var player := _spawn(tm, Vector2i(1, 0), true, _cd(12, 30, 20, 2, CROSS_1))
	enemy.put_skill_on_cooldown(skills[0])

	var plan := EnemyAI.new().choose_plan(enemy, tm)
	assert_null(plan.skill, "Skill on cooldown must not be selected")
	assert_eq(plan.target, player)
	assert_eq(plan.kind, "attack")

func test_disarmed_enemy_can_still_use_utility_net():
	var tm := _make_tm()
	var cd := _cd(11, 25, 15, 3, DIA_2_EXCL)
	var skills: Array[SkillData] = [load(NET)]
	cd.skills = skills
	var enemy := _spawn(tm, Vector2i(0, 0), false, cd)
	_spawn(tm, Vector2i(2, 0), true, _cd(12, 25, 10, 2, CROSS_1))
	enemy.is_disarmed = true

	assert_true(enemy.can_use_skill(skills[0]), "Net is not blocked by Disarm")
	var plan := EnemyAI.new().choose_plan(enemy, tm)
	assert_not_null(plan.skill, "Disarmed Retiarius should still throw the Net")
	assert_eq(plan.skill.display_name, "Net")

func test_kill_priority_over_armor_strip():
	var tm := _make_tm()
	var cd := _cd(14, 30, 20, 2, CROSS_1)
	var skills: Array[SkillData] = [load(SICA)]
	cd.skills = skills
	var enemy := _spawn(tm, Vector2i(0, 0), false, cd)
	_spawn(tm, Vector2i(1, 0), true, _cd(12, 30, 30, 2, CROSS_1)) # tanky
	var weak := _spawn(tm, Vector2i(0, 1), true, _cd(12, 3, 0, 2, CROSS_1)) # killable

	var plan := EnemyAI.new().choose_plan(enemy, tm)
	assert_eq(plan.target, weak, "AI must prefer the killable target")

func test_retiarius_nets_at_range_2():
	var tm := _make_tm()
	var cd := _cd(11, 25, 15, 3, DIA_2_EXCL)
	var skills: Array[SkillData] = [load(NET)]
	cd.skills = skills
	var enemy := _spawn(tm, Vector2i(0, 0), false, cd)
	_spawn(tm, Vector2i(2, 0), true, _cd(12, 25, 10, 2, CROSS_1))

	var plan := EnemyAI.new().choose_plan(enemy, tm)
	assert_not_null(plan.skill)
	assert_eq(plan.skill.display_name, "Net", "Root utility outranks a plain poke")

func test_retiarius_does_not_net_adjacent_and_kites():
	var tm := _make_tm()
	var cd := _cd(11, 25, 15, 3, DIA_2_EXCL)
	var skills: Array[SkillData] = [load(NET)]
	cd.skills = skills
	var enemy := _spawn(tm, Vector2i(0, 0), false, cd)
	_spawn(tm, Vector2i(1, 0), true, _cd(12, 25, 10, 2, CROSS_1))

	var plan := EnemyAI.new().choose_plan(enemy, tm)
	assert_null(plan.skill, "Net cannot target adjacent Cross 1 (min_range 2)")
	assert_eq(plan.kind, "attack")
	assert_ne(plan.move_cell, Vector2i(0, 0), "Ranged unit steps back to attack")

# ==============================================================================
# Execution: stances (Overwatch)
# ==============================================================================

func test_sagittarius_enters_overwatch_and_shot_fires():
	var tm := _make_tm()
	var cd := _cd(12, 25, 10, 2, DIA_3_EXCL)
	var skills: Array[SkillData] = [load(OVERWATCH)]
	cd.skills = skills
	var enemy := _spawn(tm, Vector2i(0, 0), false, cd)
	var player := _spawn(tm, Vector2i(7, 0), true, _cd(12, 25, 10, 2, CROSS_1))

	var plan := EnemyAI.new().choose_plan(enemy, tm)
	assert_not_null(plan.skill, "No attack possible — AI should enter Overwatch")
	assert_eq(plan.skill.display_name, "Overwatch")

	await tm._try_move_actor_direct(enemy, plan.move_cell)
	await tm.execute_skill_for_ai(enemy, plan.skill, null)
	assert_eq(tm.overwatch_watchers.size(), 1, "AI watcher registered")
	assert_eq(enemy.current_cooldowns["Overwatch"], 2, "Stance CD set exactly once (by the effect)")

	# Player steps into the AI watch zone -> reaction fires at the player.
	var dest: Vector2 = tm.tile_map.to_global(tm.tile_map.map_to_local(plan.move_cell + Vector2i(3, 0)))
	await tm.resolve_overwatch_reactions(player, dest)
	assert_eq(player.current_health, 23, "12 dmg: 10 absorbed by armor, 2 to HP")
	assert_eq(tm.overwatch_watchers.size(), 0, "Stance is one-shot")

# ==============================================================================
# Execution: move-style (Ironclad Advance)
# ==============================================================================

func test_crupellarius_ironclad_advances_and_buffs():
	var tm := _make_tm()
	var cd := _cd(12, 30, 35, 1, SQUARE_1)
	var skills: Array[SkillData] = [load(IRONCLAD)]
	cd.skills = skills
	var enemy := _spawn(tm, Vector2i(0, 0), false, cd)
	_spawn(tm, Vector2i(3, 0), true, _cd(12, 25, 10, 2, CROSS_1))

	await EnemyAI.new().take_turn(enemy, tm)
	assert_eq(_cell(tm, enemy), Vector2i(2, 0), "Advance closes distance by 2")
	assert_eq(enemy.current_armor, 50, "+15 Ironclad armor applied")
	assert_eq(enemy.current_cooldowns["Ironclad Advance"], 2, "Move-style CD applied once")

# ==============================================================================
# Faction symmetry: Phalanx Thrust must hit the OPPOSING team
# ==============================================================================

func test_ai_phalanx_hits_players_not_allies():
	var tm := _make_tm()
	var cd := _cd(13, 30, 20, 2, CROSS_2)
	var skills: Array[SkillData] = [load(PHALANX)]
	cd.skills = skills
	var enemy := _spawn(tm, Vector2i(0, 0), false, cd)
	var player := _spawn(tm, Vector2i(1, 0), true, _cd(12, 30, 20, 2, CROSS_1))
	var ally := _spawn(tm, Vector2i(2, 0), false, _cd(12, 30, 20, 2, CROSS_1))

	var plan := EnemyAI.new().choose_plan(enemy, tm)
	assert_not_null(plan.skill)
	assert_eq(plan.skill.display_name, "Phalanx Thrust")

	await tm.execute_skill_for_ai(enemy, plan.skill, player)
	assert_eq(player.current_armor, 5, "Player in the line takes 15 damage")
	assert_eq(ally.current_armor, 20, "AI ally in the line must NOT be hit")
	assert_eq(ally.current_health, 30)
	assert_eq(enemy.temp_attack_bonus, 2, "Stance buff applied")
	assert_eq(enemy.current_cooldowns["Phalanx Thrust"], 2)

# ==============================================================================
# Taunt: forced engagement, basic attack only
# ==============================================================================

func test_taunted_enemy_chases_taunter_with_basic_attack():
	var tm := _make_tm()
	var cd := _cd(14, 30, 20, 2, CROSS_1)
	var skills: Array[SkillData] = [load(SICA)]
	cd.skills = skills
	var enemy := _spawn(tm, Vector2i(0, 0), false, cd)
	var taunter := _spawn(tm, Vector2i(3, 0), true, _cd(10, 30, 30, 2, SQUARE_1))
	_spawn(tm, Vector2i(0, 1), true, _cd(12, 30, 20, 2, CROSS_1)) # closer, but not the taunter
	enemy.taunt_source = taunter

	await EnemyAI.new().take_turn(enemy, tm)
	assert_eq(tm.resolve_calls.size(), 1)
	assert_eq(tm.resolve_calls[0][1], taunter, "Taunted AI must attack the taunter")
	assert_true(enemy.current_cooldowns.is_empty(), "No skills while taunted")

# ==============================================================================
# Overwatch reaction can kill the AI mid-move -> turn aborts safely
# ==============================================================================

func test_ai_avoids_lethal_overwatch():
	var tm := _make_tm()
	var sag_cd := _cd(12, 25, 10, 2, DIA_3_EXCL)
	var watcher := _spawn(tm, Vector2i(4, 0), true, sag_cd)
	var ow_skill: SkillData = load(OVERWATCH)
	tm.add_overwatch_watcher(watcher, ow_skill, ow_skill.effects[0])

	var enemy := _spawn(tm, Vector2i(0, 0), false, _cd(12, 1, 0, 2, CROSS_1)) # 1 HP
	await EnemyAI.new().take_turn(enemy, tm)
	assert_false(enemy.is_dead, "Avoid a lethal reaction when holding is possible")
	assert_eq(tm.overwatch_watchers.size(), 1, "Simulation must not consume a real shot")
	enemy.taunt_source = watcher
	await EnemyAI.new().take_turn(enemy, tm)
	assert_true(enemy.is_dead, "Forced engagement still triggers lethal Overwatch")
	assert_eq(tm.resolve_calls.size(), 0)


class InterruptedSearch extends EnemyAI:
	var checks := 0

	func _out_of_time() -> bool:
		if completed_depth == 1:
			checks += 1
		return checks >= 4


func test_search_uses_acting_team_settings_and_discards_partial_depth():
	var tm := _make_tm()
	var ally := _spawn(tm, Vector2i.ZERO, true, _cd(10, 30, 0, 1, CROSS_1))
	var enemy := _spawn(tm, Vector2i.RIGHT, false, _cd(10, 30, 0, 1, CROSS_1))
	tm.player_ai_config.search_depth = 1
	var ai := EnemyAI.new()
	var shallow := ai.choose_plan(ally, tm)
	assert_eq(ai.completed_depth, 1)
	ai.choose_plan(enemy, tm)
	assert_eq(ai.completed_depth, 3)
	tm.player_ai_config.adaptive_search = true
	tm.player_ai_config.search_depth = 5
	var interrupted := InterruptedSearch.new()
	var plan := interrupted.choose_plan(ally, tm)
	assert_eq(interrupted.completed_depth, 1)
	assert_eq(plan, shallow)


func test_third_turn_ally_can_finish_the_more_dangerous_target():
	var tm := _make_tm()
	var first := _spawn(tm, Vector2i.ZERO, false, _cd(10, 30, 0, 0, CROSS_1))
	var ally := _spawn(tm, Vector2i(2, 0), false, _cd(10, 30, 0, 0, CROSS_1))
	var strong := _spawn(tm, Vector2i(1, 0), true, _cd(20, 5, 0, 0, CROSS_1))
	var weak := _spawn(tm, Vector2i(0, 1), true, _cd(2, 5, 0, 0, CROSS_1))
	var distant := _spawn(tm, Vector2i(9, 0), true, _cd(10, 30, 0, 0, CROSS_1))
	tm.turn_queue.assign([distant, ally, strong, weak])
	var plan := EnemyAI.new().choose_plan(first, tm)
	assert_eq(plan.target, weak, "Leave the strong target for the ally who acts third")
	assert_eq(strong.current_health, 5)
	assert_eq(weak.current_health, 5)
	assert_eq(tm.turn_queue, [distant, ally, strong, weak])
	tm.turn_queue.assign([ally, distant, strong, weak])
	plan = EnemyAI.new().choose_plan(first, tm)
	assert_eq(plan.target, weak, "Consecutive allies cooperate in initiative order")
	tm.turn_queue.assign([strong, distant, ally, weak])
	plan = EnemyAI.new().choose_plan(first, tm)
	assert_eq(plan.target, strong, "Prevent the strong target's immediate reply")

# ==============================================================================
# Cooldown economy through the shared AI execution path
# ==============================================================================

func test_execute_skill_for_ai_cooldown_once_and_turn_reduction_guard():
	var tm := _make_tm()
	var cd := _cd(14, 30, 20, 2, CROSS_1)
	var skills: Array[SkillData] = [load(SICA)]
	cd.skills = skills
	var enemy := _spawn(tm, Vector2i(0, 0), false, cd)
	var player := _spawn(tm, Vector2i(1, 0), true, _cd(12, 30, 20, 2, CROSS_1))

	await tm.execute_skill_for_ai(enemy, skills[0], player)
	assert_eq(enemy.current_cooldowns["Sica Cut"], 2)
	assert_true(enemy.skills_used_this_turn.has("Sica Cut"))
	enemy.reduce_cooldowns() # end of the SAME turn: used-this-turn guard
	assert_eq(enemy.current_cooldowns["Sica Cut"], 2, "CD must not tick on the cast turn")
	enemy.reduce_cooldowns() # end of the NEXT turn
	assert_eq(enemy.current_cooldowns["Sica Cut"], 1)

# ==============================================================================
# Data fixes
# ==============================================================================

func test_crupellarius_class_has_ironclad_and_immunity():
	var cd: ClassData = load("res://data/classes/Crupellarius.tres")
	assert_eq(cd.skills.size(), 1, "Ironclad Advance must be attached to the class")
	assert_eq(cd.skills[0].display_name, "Ironclad Advance")
	assert_true(cd.immune_to_forced_movement, "GDD passive: immune to forced movement")

func test_taunt_not_blocked_by_disarm():
	var skill: SkillData = load("res://data/skills/taunt.tres")
	assert_false(skill.blocked_by_disarm, "GDD: Disarm does not prevent taunts")

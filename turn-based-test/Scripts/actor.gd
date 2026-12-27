class_name Actor
extends CharacterBody2D

const DamageCalculator = preload("res://Scripts/damage_calculator.gd")

signal died(actor: Actor)
signal movement_started(actor: Actor, destination_global: Vector2)

## Stable view for the HUD, bars and legacy Actor API. Never references a live rules unit.
var display_state := UnitState.new()

@export var class_data: ClassData:
	set(value):
		class_data = value
		display_state.class_data = value
@export var is_friendly: bool = true:
	set(value):
		is_friendly = value
		display_state.is_friendly = value
var battle_id: int:
	set(value):
		battle_id = value
		display_state.id = value
@export var class_sprite_frames: SpriteFrames
@export var attack_pattern: AttackPattern:
	set(value):
		attack_pattern = value
		display_state.attack_pattern = value
@export var show_bars: bool = true          # HP + Armor bars under the unit

@onready var sprite: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D")

# Compatibility properties for standalone effects and the existing AI planner.
var current_health: int:
	get: return display_state.health
	set(value): display_state.health = value
var current_armor: int:
	get: return display_state.armor
	set(value): display_state.armor = value
var is_dead: bool:
	get: return display_state.is_dead
	set(value): display_state.is_dead = value
var remaining_counter_attacks: int:
	get: return display_state.remaining_counter_attacks
	set(value): display_state.remaining_counter_attacks = value
var active_statuses: Array[StatusEffect]:
	get: return display_state.statuses
	set(value): display_state.statuses = value
var current_cooldowns: Dictionary:
	get: return display_state.cooldowns
	set(value): display_state.cooldowns = value
var skills_used_this_turn: Array[String]:
	get: return display_state.skills_used_this_turn
	set(value): display_state.skills_used_this_turn = value
var temp_armor: int:
	get: return display_state.temp_armor
	set(value): display_state.temp_armor = value
var damage_reduction: float:
	get: return display_state.damage_reduction
	set(value): display_state.damage_reduction = value
var _basic_attack_pattern_override: AttackPattern:
	get: return display_state.pattern_override
	set(value): display_state.pattern_override = value
var _override_turns_remaining: int:
	get: return display_state.override_turns_remaining
	set(value): display_state.override_turns_remaining = value
var temp_attack_bonus: int:
	get: return display_state.temp_attack_bonus
	set(value): display_state.temp_attack_bonus = value
var _attack_bonus_turns_remaining: int:
	get: return display_state.attack_bonus_turns_remaining
	set(value): display_state.attack_bonus_turns_remaining = value
var armor_base: int:
	get: return display_state.armor_base
	set(value): display_state.armor_base = value
var stat_modifiers: Array[IroncladAdvanceEffect.StatModifier]:
	get: return display_state.modifiers
	set(value): display_state.modifiers = value
var is_stunned: bool:
	get: return display_state.is_stunned
	set(value): display_state.is_stunned = value
var is_rooted: bool:
	get: return display_state.is_rooted
	set(value): display_state.is_rooted = value
var is_disarmed: bool:
	get: return display_state.is_disarmed
	set(value): display_state.is_disarmed = value
var _ironclad_expiry_callable: Callable = Callable()

const FRIENDLY_COLOR = Color("#38BDF8") # Cool Blue
const ENEMY_COLOR = Color("#EF4444")    # Warm Red

var max_health: int:
	get: return display_state.max_health
var max_armor: int:
	get: return display_state.max_armor
var attack_damage: int:
	get: return display_state.attack_damage()
var current_basic_attack_pattern: AttackPattern:
	get: return display_state.basic_pattern()

var taunt_source: Actor = null

var stun_duration: int = 0
var root_duration: int = 0
var disarm_duration: int = 0

func clear_status_effects() -> void:
	is_stunned = false
	is_rooted = false
	is_disarmed = false
	stun_duration = 0
	root_duration = 0
	disarm_duration = 0

func apply_status_effect(status: StatusEffect) -> void:
	var new_status = status.duplicate()

	for i in range(active_statuses.size()):
		if active_statuses[i].status_name == new_status.status_name:
			active_statuses[i].duration = new_status.duration
			_update_status_flags()
			if not is_dead and is_inside_tree():
				print("🔄 Обновлен эффект %s на %s: %d ход(ов)" % [new_status.status_name, name, new_status.duration])
				StatusPopup.spawn(get_tree(), global_position, new_status.status_name)
			return

	active_statuses.append(new_status)
	_update_status_flags()
	if not is_dead and is_inside_tree():
		print("🔗 %s получил эффект: %s на %d ход(ов)" % [name, new_status.status_name, new_status.duration])
		StatusPopup.spawn(get_tree(), global_position, new_status.status_name)

func update_status_effects() -> void:
	for i in range(active_statuses.size() - 1, -1, -1):
		active_statuses[i].duration -= 1
		if active_statuses[i].duration <= 0:
			if is_inside_tree():
				print("✅ Эффект %s на %s закончился" % [active_statuses[i].status_name, name])

			if active_statuses[i].type == StatusEffect.Type.TAUNTED:
				taunt_source = null

			active_statuses.remove_at(i)

	_update_status_flags()

func _update_status_flags() -> void:
	display_state.refresh_flags()

func _ready() -> void:
	display_state.is_friendly = is_friendly
	if not class_data:
		push_warning("⚠️ Actor '%s' is missing Class Data!" % name)

	current_health = max_health
	armor_base = max_armor  # 🆕 pristine base for modifier recalculation
	current_armor = armor_base
	remaining_counter_attacks = class_data.max_counter_attacks if class_data else 0
	_update_visuals()
	if sprite and not sprite.is_playing():
		sprite.play("idle")

	if show_bars and not has_node("UnitBars"):
		var bars := UnitBars.new()
		bars.name = "UnitBars"
		add_child(bars)

func can_move() -> bool:
	return not (is_stunned or is_rooted)

func can_attack() -> bool:
	return not (is_stunned or is_disarmed)

func can_use_skill(skill: SkillData) -> bool:
	return display_state.can_use_skill(skill)

# A missing or looping clip must never hold the battle waiting for animation_finished.
func _play_once(clip: StringName) -> void:
	if not sprite or not sprite.sprite_frames:
		return
	var frames := sprite.sprite_frames
	if not frames.has_animation(clip) or frames.get_frame_count(clip) == 0:
		return
	if frames.get_animation_loop(clip) or frames.get_animation_speed(clip) <= 0 or sprite.speed_scale == 0:
		return
	sprite.play(clip)
	await sprite.animation_finished

func perform_attack(target: Node2D = null) -> void:
	if is_dead: return
	var original_pos = global_position
	var offset_applied = false

	if target and is_instance_valid(target):
		var dist = global_position.distance_to(target.global_position)
		if dist <= 70.0:
			var direction = (target.global_position - global_position).normalized()
			global_position += direction * 16.0
			offset_applied = true

	await _play_once("attack")

	if offset_applied:
		var tween = create_tween()
		tween.tween_property(self, "global_position", original_pos, 0.15).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		await tween.finished

	if not is_dead and sprite:
		sprite.play("idle")

func die() -> void:
	if is_dead: return
	is_dead = true
	current_health = 0

	# 🆕 Ironclad cleanup: strip buff modifiers and disconnect the per-cast
	# turn_changed listener so a dead unit leaves no dangling connections.
	IroncladAdvanceEffect.expire_turn_start_modifiers(self)
	var tm := get_tree().get_first_node_in_group("turn_manager")
	if tm != null and _ironclad_expiry_callable.is_valid() and tm.has_signal("turn_changed") \
			and tm.turn_changed.is_connected(_ironclad_expiry_callable):
		tm.turn_changed.disconnect(_ironclad_expiry_callable)
	_ironclad_expiry_callable = Callable()

	await present_death()
	died.emit(self)

func present_death() -> void:
	await _play_once("death")
	visible = false

func take_damage(amount: int, armor_bypass_percent: float = 0.0, status_to_apply: StatusEffect = null) -> void:
	if is_dead: return

	var hit := DamageCalculator.calculate(amount, current_armor, armor_bypass_percent)

	print("⚔️ %s получает %d урона! (Пробивает броню: %d)" % [name, amount, hit.bypass])

	armor_base = maxi(armor_base - hit.absorbed, 0)
	current_armor -= hit.absorbed
	current_health = maxi(0, current_health - hit.hp_damage)
	if not is_inside_tree():
		is_dead = current_health <= 0
		if status_to_apply and not is_dead:
			apply_status_effect(status_to_apply)
		return
	await present_hit(hit.absorbed, hit.hp_damage, hit.bypass)

	if current_health <= 0:
		await die()
		return
	if status_to_apply != null and not is_dead:
		apply_status_effect(status_to_apply)

func present_hit(absorbed: int, hp_damage: int, bypass: int) -> void:
	if absorbed > 0:
		DamagePopup.spawn_armor(get_tree(), global_position, absorbed)
	if hp_damage > 0:
		DamagePopup.spawn_hp(get_tree(), global_position, hp_damage)
	if bypass > 0:
		DamagePopup.spawn_bypass(get_tree(), global_position, bypass)
	await _play_once("hit")
	if sprite and current_health > 0 and not is_dead:
		sprite.play("idle")

func move_to(target_global_pos: Vector2) -> void:
	if is_dead: return
	# 🏹 Единая точка входа любого перемещения: шаг, knockback, pull.
	movement_started.emit(self, target_global_pos)
	var tm := get_tree().get_first_node_in_group("turn_manager")
	if tm and tm.has_method("resolve_overwatch_reactions"):
		await tm.resolve_overwatch_reactions(self, target_global_pos)
	if is_dead: return  # реакция могла убить — движение отменяется
	await present_move(target_global_pos)

func present_move(target_global_pos: Vector2) -> void:
	if sprite: sprite.play("walk")
	var tween = create_tween()
	tween.tween_property(self, "global_position", target_global_pos, 0.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tween.finished
	if not is_dead and sprite:
		sprite.play("idle")

func reset_turn_state() -> void:
	remaining_counter_attacks = class_data.max_counter_attacks if class_data else 0

	temp_armor = 0
	damage_reduction = 0.0

	# 🆕 Ironclad: buffs with expiry START_OF_NEXT_TURN die exactly here —
	# at the START of this actor's turn — then Armor is rebuilt from
	# base + remaining modifiers (no permanent stat drift).
	IroncladAdvanceEffect.expire_turn_start_modifiers(self)

	if _override_turns_remaining > 0:
		_override_turns_remaining -= 1
		if _override_turns_remaining <= 0:
			_basic_attack_pattern_override = null

	if _attack_bonus_turns_remaining > 0:
		_attack_bonus_turns_remaining -= 1
		if _attack_bonus_turns_remaining <= 0:
			temp_attack_bonus = 0

func _update_visuals() -> void:
	if sprite:
		sprite.modulate = FRIENDLY_COLOR if is_friendly else ENEMY_COLOR
		sprite.flip_h = not is_friendly


func _first_frame_texture() -> Texture2D:
	if sprite == null or sprite.sprite_frames == null:
		return null
	var frames: SpriteFrames = sprite.sprite_frames
	var anim: StringName = sprite.animation
	if not frames.has_animation(anim) or frames.get_frame_count(anim) == 0:
		var names: PackedStringArray = frames.get_animation_names()
		if names.is_empty():
			return null
		anim = StringName(names[0])
		if frames.get_frame_count(anim) == 0:
			return null
	return frames.get_frame_texture(anim, 0)

# --- Cooldown Management ---
func reduce_cooldowns() -> void:
	# Reduce cooldowns at END of turn, but skip skills used THIS turn
	for skill_name in current_cooldowns.keys():
		if skill_name not in skills_used_this_turn:
			current_cooldowns[skill_name] -= 1
			if current_cooldowns[skill_name] <= 0:
				current_cooldowns.erase(skill_name)
	# Clear the tracking array for next turn
	skills_used_this_turn.clear()

func is_skill_on_cooldown(skill: SkillData) -> bool:
	return current_cooldowns.has(skill.display_name) and current_cooldowns[skill.display_name] > 0

func put_skill_on_cooldown(skill: SkillData) -> void:
	if skill.cooldown > 0:
		current_cooldowns[skill.display_name] = skill.cooldown
		# Mark this skill as used this turn (prevents immediate reduction)
		skills_used_this_turn.append(skill.display_name)
	else:
		current_cooldowns.erase(skill.display_name)

func get_cooldown_remaining(skill: SkillData) -> int:
	if current_cooldowns.has(skill.display_name):
		return current_cooldowns[skill.display_name]
	return 0

func has_status(status_name: String) -> bool:
	for status in active_statuses:
		if status.status_name == status_name:
			return true
	return false

func consume_status_durations() -> void:
	pass

func apply_status(status: StatusEffect) -> void:
	apply_status_effect(status) 

func get_effective_move_range() -> int:
	return display_state.move_range()

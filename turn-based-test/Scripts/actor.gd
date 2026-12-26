class_name Actor
extends CharacterBody2D

signal died(actor: Actor)
signal movement_started(actor: Actor, destination_global: Vector2)

@export var class_data: ClassData
@export var is_friendly: bool = true
@export var class_sprite_frames: SpriteFrames
@export var attack_pattern: AttackPattern
@export var show_bars: bool = true          # HP + Armor bars under the unit

@onready var sprite: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D")

var current_health: int = 0
var current_armor: int = 0
var is_dead: bool = false
var remaining_counter_attacks: int = 0
var active_statuses: Array[StatusEffect] = []
var current_cooldowns: Dictionary = {}
var skills_used_this_turn: Array[String] = []  # Track skills used this turn

# 🆕 GDD: Temporary Buffs & Overrides
var temp_armor: int = 0
var damage_reduction: float = 0.0
var _basic_attack_pattern_override: AttackPattern = null
var _override_turns_remaining: int = 0
var temp_attack_bonus: int = 0
var _attack_bonus_turns_remaining: int = 0

# 🆕 Ironclad Advance: generic stat-modifier system (see IroncladAdvanceEffect).
# armor_base tracks the undamaged base Armor; current_armor is ALWAYS
# armor_base + Σ(ARMOR modifiers) → clean recalculation, zero permanent drift.
var armor_base: int = 0
var stat_modifiers: Array[IroncladAdvanceEffect.StatModifier] = []
var _ironclad_expiry_callable: Callable = Callable()

const FRIENDLY_COLOR = Color("#38BDF8") # Cool Blue
const ENEMY_COLOR = Color("#EF4444")    # Warm Red

var max_health: int:
	get: return class_data.max_hp if class_data else 100
var max_armor: int:
	get: return class_data.max_armor if class_data else 0
var attack_damage: int:
	get:
		var base = class_data.attack_damage if class_data else 10
		return base + temp_attack_bonus

var current_basic_attack_pattern: AttackPattern:
	get:
		if _basic_attack_pattern_override != null and _override_turns_remaining > 0:
			return _basic_attack_pattern_override
		return attack_pattern if attack_pattern else (class_data.attack_pattern if class_data else null)

# MARK: - GDD Status Effects
var is_stunned: bool = false
var is_rooted: bool = false
var is_disarmed: bool = false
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
	is_stunned = false
	is_rooted = false
	is_disarmed = false
	for status in active_statuses:
		match status.type:
			StatusEffect.Type.STUN: is_stunned = true
			StatusEffect.Type.ROOT: is_rooted = true
			StatusEffect.Type.DISARM: is_disarmed = true

func _ready() -> void:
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
	if is_stunned:
		return false
	if skill == null:
		return false
	if is_disarmed and skill.blocked_by_disarm:
		return false
	return not is_skill_on_cooldown(skill)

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

	if sprite:
		sprite.play("attack")
		await sprite.animation_finished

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

	if sprite:
		sprite.play("death")
		await sprite.animation_finished
	visible = false
	print("💀 %s погиб!" % name)
	died.emit(self)

func take_damage(amount: int, armor_bypass_percent: float = 0.0, status_to_apply: StatusEffect = null) -> void:
	if is_dead: return

	var bypass_damage = int(amount * armor_bypass_percent)
	var shield_damage = amount - bypass_damage

	# 🆕 FIX: объявлено ДО блока if — видно и внутри, и в попапах ниже
	var absorbed := 0

	if is_inside_tree():
		print("⚔️ %s получает %d урона! (Пробивает броню: %d)" % [name, amount, bypass_damage])

	if current_armor > 0 and shield_damage > 0:
		absorbed = mini(current_armor, shield_damage)
		current_armor -= absorbed
		# 🆕 Keep the base in sync so buff removal never restores absorbed armor.
		armor_base = maxi(armor_base - absorbed, 0)
		shield_damage -= absorbed

	var total_hp_damage = shield_damage + bypass_damage
	if total_hp_damage > 0:
		current_health = maxi(current_health - total_hp_damage, 0)

	# Search actors live outside the scene tree and resolve hits synchronously.
	if not is_inside_tree():
		is_dead = current_health <= 0
		if status_to_apply != null and not is_dead:
			apply_status_effect(status_to_apply)
		return

	# 🆕 Floating feedback: синий = броня, красный = HP, оранжевый = пробитие
	if absorbed > 0:
		DamagePopup.spawn_armor(get_tree(), global_position, absorbed)
	if total_hp_damage > 0:
		DamagePopup.spawn_hp(get_tree(), global_position, total_hp_damage)
	if bypass_damage > 0:
		DamagePopup.spawn_bypass(get_tree(), global_position, bypass_damage)

	print("🛡️ Броня: %d/%d | ❤️ HP: %d/%d" % [current_armor, max_armor, current_health, max_health])

	if sprite:
		sprite.play("hit")
		await sprite.animation_finished

		if current_health <= 0:
			await die()
		elif not is_dead and sprite:
			sprite.play("idle")

	if status_to_apply != null and not is_dead:
		apply_status_effect(status_to_apply)

func move_to(target_global_pos: Vector2) -> void:
	if is_dead: return
	# 🏹 Единая точка входа любого перемещения: шаг, knockback, pull.
	movement_started.emit(self, target_global_pos)
	var tm := get_tree().get_first_node_in_group("turn_manager")
	if tm and tm.has_method("resolve_overwatch_reactions"):
		await tm.resolve_overwatch_reactions(self, target_global_pos)
	if is_dead: return  # реакция могла убить — движение отменяется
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
	if is_rooted:
		return 0

	var base_move = class_data.move_range if class_data else 0
	var slow_count = 0

	for status in active_statuses:
		if status.type == StatusEffect.Type.SLOW:
			slow_count += 1

	return max(0, base_move - slow_count)

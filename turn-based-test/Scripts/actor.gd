class_name Actor
extends CharacterBody2D

signal died(actor: Actor)
signal movement_started(actor: Actor, destination_global: Vector2)

## Stable view for the HUD, bars and animations. Never references a live rules unit.
var display_state := UnitState.new()

@export var class_data: ClassData:
	set(value):
		class_data = value
		display_state.class_data = value
@export var is_friendly: bool = true:
	set(value):
		is_friendly = value
		display_state.is_friendly = value
		if is_node_ready():
			_update_visuals()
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
const CombatEffects = preload("res://Scripts/battle/combat_effects.gd")
var effects: CombatEffects
var _rest_clip: StringName = &"idle"

# View properties backed by the detached display state.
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
const TEAM_SHADER := preload("res://Scripts/team_colors.gdshader")
const FRIENDLY_PALETTE := [Color("#105137"), Color("#20b666"), Color("#89ed92")]
const ENEMY_PALETTE := [Color("#78182b"), Color("#e32d35"), Color("#ff7961")]

var max_health: int:
	get: return display_state.max_health
var max_armor: int:
	get: return display_state.max_armor
var attack_damage: int:
	get: return display_state.attack_damage()
var current_basic_attack_pattern: AttackPattern:
	get: return display_state.basic_pattern()

var taunt_source: Actor = null

func _ready() -> void:
	z_index = 1 # Above fallen fighters, below the turn manager's overlays.
	display_state.is_friendly = is_friendly
	if not class_data:
		push_warning("⚠️ Actor '%s' is missing Class Data!" % name)

	current_health = max_health
	armor_base = max_armor  # 🆕 pristine base for modifier recalculation
	current_armor = armor_base
	remaining_counter_attacks = class_data.max_counter_attacks if class_data else 0
	if sprite and class_data and class_data.sprite_frames:
		sprite.sprite_frames = class_data.sprite_frames
	_update_visuals()
	if sprite and not sprite.is_playing():
		sprite.play("idle")
	if sprite:
		effects = CombatEffects.new()
		add_child(effects)
		effects.bind(sprite)

	if show_bars and not has_node("UnitBars"):
		var bars := UnitBars.new()
		bars.name = "UnitBars"
		add_child(bars)

func can_use_skill(skill: SkillData) -> bool:
	return display_state.can_use_skill(skill)

func sync_effects(watching: bool) -> void:
	if not sprite or is_dead:
		return
	effects.sync_status(display_state)
	_rest_clip = &"idle"
	if watching and sprite.sprite_frames.has_animation(&"overwatch_ready"):
		_rest_clip = &"overwatch_ready"
	elif display_state.braced and sprite.sprite_frames.has_animation(&"braced"):
		_rest_clip = &"braced"
	if sprite.animation != _rest_clip:
		sprite.play(_rest_clip)

func present_reaction(clip: StringName) -> void:
	if is_dead or not sprite:
		return
	await _play_once(clip)
	if clip == &"brace" and sprite.sprite_frames.has_animation(&"braced"):
		_rest_clip = &"braced"
	sprite.play(_rest_clip)

func sync_stance(sword_drawn: bool) -> void:
	if not sprite or not class_data or not class_data.sword_frames:
		return
	var frames := class_data.sword_frames if sword_drawn else class_data.sprite_frames
	if sprite.sprite_frames != frames:
		sprite.sprite_frames = frames
		_update_visuals()
		sprite.play(&"idle")

func present_stance(sword_drawn: bool) -> void:
	if not sprite or not class_data or not class_data.sword_frames or is_dead:
		return
	# Both transition clips are on the sword atlas, with their own team mask.
	sync_stance(true)
	await _play_once(&"draw_sword" if sword_drawn else &"draw_spear")
	sync_stance(sword_drawn)
	sprite.play(&"idle")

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

func perform_attack(target: Node2D = null, clip: StringName = &"attack") -> void:
	if is_dead: return
	if not sprite or not sprite.sprite_frames or not sprite.sprite_frames.has_animation(clip):
		return
	var original_pos = global_position
	var offset_applied = false

	if target and is_instance_valid(target):
		var dist = global_position.distance_to(target.global_position)
		if dist <= 70.0:
			var direction = (target.global_position - global_position).normalized()
			global_position += direction * 16.0
			offset_applied = true

	effects.target = target
	await _play_once(clip)
	effects.target = null

	if offset_applied:
		var tween = create_tween()
		tween.tween_property(self, "global_position", original_pos, 0.15).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		await tween.finished

	if not is_dead and sprite:
		sprite.play(_rest_clip)

func present_death() -> void:
	await _play_once("death")
	rest_on_ground()

func rest_on_ground() -> void:
	if effects:
		effects.hide()
	z_index = 0
	collision_layer = 0
	collision_mask = 0
	var bars := get_node_or_null("UnitBars")
	if bars:
		bars.hide()
	if not sprite or not sprite.sprite_frames or not sprite.sprite_frames.has_animation(&"death"):
		hide()
		return
	var last_frame := sprite.sprite_frames.get_frame_count(&"death") - 1
	if last_frame < 0:
		hide()
		return
	sprite.pause()
	sprite.animation = &"death"
	sprite.frame = last_frame

func present_hit(absorbed: int, hp_damage: int, bypass: int, clip: StringName = &"hit") -> void:
	if absorbed > 0:
		DamagePopup.spawn_armor(get_tree(), global_position, absorbed)
	if hp_damage > 0:
		DamagePopup.spawn_hp(get_tree(), global_position, hp_damage)
	if bypass > 0:
		DamagePopup.spawn_bypass(get_tree(), global_position, bypass)
	await _play_once(clip)
	if sprite and current_health > 0 and not is_dead:
		sprite.play(_rest_clip)

func present_move(points: PackedVector2Array, motion: StringName = &"", hook_source: Node2D = null) -> void:
	if motion != &"" and sprite:
		effects.target = hook_source
		await _special_move(points[-1], motion)
		effects.target = null
		return
	if sprite: sprite.play("walk")
	var tween = create_tween()
	if points.size() == 1:
		tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	for point in points:
		tween.tween_property(self, "global_position", point, 0.3 / points.size())
	await tween.finished
	if not is_dead and sprite:
		sprite.play(_rest_clip)

func _special_move(destination: Vector2, motion: StringName) -> void:
	var start := global_position
	var origin := sprite.position
	var duration := 0.32
	var lift := 0.0
	match motion:
		&"leap":
			duration = 0.4
			lift = 24.0
		&"evade", &"retreat":
			lift = 9.0
		&"pursuit":
			duration = 0.23
			lift = 3.0
		&"knockback":
			duration = 0.26
			lift = 7.0
	effects.direction = start.direction_to(destination)
	effects.motion = motion
	var clip := motion if sprite.sprite_frames.has_animation(motion) else &"hit"
	sprite.play(clip)
	if clip == &"hit":
		sprite.pause()
	var tween := create_tween()
	tween.tween_method(func(t: float):
		var travel := smoothstep(0.0, 1.0, t)
		if motion == &"knockback":
			travel = 1.0 - (1.0 - t) * (1.0 - t)
		elif motion in [&"pull", &"rescue_pull"]:
			travel = t * t
		global_position = start.lerp(destination, travel)
		sprite.position = origin + Vector2.UP * roundf(4.0 * lift * t * (1.0 - t))
		if clip == &"hit":
			# Play the whole recoil within the displacement, even on a short pull.
			var count := sprite.sprite_frames.get_frame_count(clip)
			sprite.frame = mini(count - 1, floori(t * count))
		effects.progress = t
		effects.queue_redraw()
	, 0.0, 1.0, duration)
	await tween.finished
	global_position = destination
	sprite.position = origin
	effects.motion = &""
	effects.queue_redraw()
	sprite.play(_rest_clip)

func _update_visuals() -> void:
	if not sprite:
		return
	sprite.flip_h = not is_friendly
	if not class_data or not class_data.team_mask:
		return
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var material := ShaderMaterial.new()
	material.shader = TEAM_SHADER
	var sword := class_data.sword_frames != null and sprite.sprite_frames == class_data.sword_frames
	material.set_shader_parameter("team_mask", class_data.sword_team_mask if sword else class_data.team_mask)
	var palette := FRIENDLY_PALETTE if is_friendly else ENEMY_PALETTE
	material.set_shader_parameter("shadow_color", palette[0])
	material.set_shader_parameter("base_color", palette[1])
	material.set_shader_parameter("highlight_color", palette[2])
	sprite.material = material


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

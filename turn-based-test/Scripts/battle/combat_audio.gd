extends RefCounted

const SLASH = preload("res://audio/combat/slash.wav")
const BOW = preload("res://audio/combat/bow.wav")
const JAVELIN = preload("res://audio/combat/javelin.wav")
const ARMOR = preload("res://audio/combat/armor.wav")
const IMPACT = preload("res://audio/combat/impact.wav")

const SKILLS = {
	&"disarm": preload("res://audio/combat/disarm.wav"),
	&"flurry": preload("res://audio/combat/flurry.wav"),
	&"hamstring": preload("res://audio/combat/hamstring.wav"),
	&"hook": preload("res://audio/combat/hook.wav"),
	&"allied_rescue": preload("res://audio/combat/hook.wav"),
	&"execution": preload("res://audio/combat/sica_cut.wav"),
	&"ironclad_advance": preload("res://audio/combat/ironclad_advance.wav"),
	&"net": preload("res://audio/combat/net.wav"),
	&"overwatch": preload("res://audio/combat/overwatch.wav"),
	&"phalanx_thrust": preload("res://audio/combat/phalanx_thrust.wav"),
	&"pinning_javelin": preload("res://audio/combat/pinning_javelin.wav"),
	&"shield_bash": preload("res://audio/combat/shield_bash.wav"),
	&"sica_cut": preload("res://audio/combat/sica_cut.wav"),
	&"taunt": preload("res://audio/combat/taunt.wav"),
}

static func play_action(actor: Actor, event: BattleEvent) -> void:
	var stream: AudioStream = SLASH
	if event.type == BattleEvent.Type.SKILL:
		stream = SKILLS.get(event.animation, SLASH)
	elif event.type == BattleEvent.Type.OVERWATCH:
		stream = BOW
	elif actor.class_data:
		match actor.class_data.display_name:
			"Sagittarius": stream = BOW
			"Velites": stream = JAVELIN
	_play(actor, stream)

static func play_break(actor: Actor) -> void:
	_play(actor, IMPACT)

static func play_hit(target: Actor, event: BattleEvent) -> void:
	if event.absorbed > 0:
		_play(target, ARMOR)
	elif event.hp_damage > 0 or event.bypass > 0:
		_play(target, IMPACT)

static func _play(actor: Actor, stream: AudioStream) -> void:
	# Let overlapping hits finish independently, even if the actor falls.
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = -6.0
	actor.add_child(player)
	player.finished.connect(player.queue_free)
	player.play()

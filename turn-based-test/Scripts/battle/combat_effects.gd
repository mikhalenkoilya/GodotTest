extends Node2D

## Action effects follow sprite frames. Persistent status effects use game time.
const GOLD := Color("#ffd36a")
const WHITE := Color("#fff9d9")
const BLUE := Color("#84eaff")
const GREEN := Color("#63f2ba")
const RED := Color("#ff5643")
const INK := Color("#281b32")
const ACTIONS := [&"shield_wall", &"parry", &"riposte", &"execution", &"brace",
	&"braced", &"incendiary_arrow", &"allied_rescue", &"overwatch_ready"]

var sprite: AnimatedSprite2D
var target: Node2D
var motion: StringName
var progress := 0.0
var direction := Vector2.ZERO
var _time := 0.0
var _burn := false
var _stun := false
var _root := false
var _disarm := false

func bind(body: AnimatedSprite2D) -> void:
	sprite = body
	z_index = 1
	sprite.animation_changed.connect(_refresh)
	_refresh()

func sync_status(unit: UnitState) -> void:
	_burn = unit.affected("Burn")
	_root = unit.is_rooted
	_stun = unit.is_stunned
	_disarm = unit.is_disarmed
	_refresh()

func _refresh() -> void:
	set_process(_burn or _root or _stun or _disarm or sprite.animation in ACTIONS)
	queue_redraw()

func _process(delta: float) -> void:
	_time += delta
	queue_redraw()

func _draw() -> void:
	if not sprite or sprite.animation == &"death":
		return
	var face := -1 if sprite.flip_h else 1
	if sprite.animation in ACTIONS:
		var frames := sprite.sprite_frames.get_frame_count(sprite.animation)
		var t := (sprite.frame + sprite.frame_progress) / maxf(1, frames)
		_action(sprite.animation, t, face)
	if motion != &"":
		_trail()
	if _stun:
		for i in 3:
			var a := _time * 4.0 + i * TAU / 3.0
			_star(Vector2(11 * cos(a), -24 + 3 * sin(a)), 2, GOLD)
	if _disarm:
		var h := Vector2(-17 * face, -14 + roundf(sin(_time * 5.0) * 2))
		_line(h + Vector2(-4, 4), h + Vector2(4, -4), INK, 4)
		_line(h + Vector2(-4, 4), h + Vector2(4, -4), WHITE, 2)
		_line(h + Vector2(-5, 0), h + Vector2(0, 5), GOLD, 2)
		_line(h - Vector2(5, 5), h + Vector2(5, 5), RED, 2)
	if _root:
		# A tightening net around the feet.
		for x in range(-12, 12, 6):
			var lift := 2 * sin(_time * 4 + x)
			_line(Vector2(x, 16), Vector2(x + 6, 9 + lift), GOLD)
			_line(Vector2(x, 9 + lift), Vector2(x + 6, 16), Color("#e18948"))
		_line(Vector2(-13, 16), Vector2(13, 16), GOLD, 2)
	if _burn:
		for i in 8:
			var phase := fmod(_time * 1.6 + i * 0.37, 1.0)
			var p := Vector2(-14 + i * 4 + sin(i + _time * 7), 14 - phase * 21)
			_flame(p, 1.0 - phase * phase)
			draw_rect(Rect2((p + Vector2.UP * 8).round(), Vector2.ONE * 2), GOLD)

func _action(clip: StringName, t: float, face: int) -> void:
	var hand := Vector2(12 * face, 0)
	match clip:
		&"brace", &"braced", &"shield_wall":
			var block := clip == &"shield_wall"
			var c := BLUE if block else GOLD
			var x := (17.0 + 6.0 * sin(t * PI) if block else 18.0) * face
			var h := 12.0 if clip == &"braced" else minf(1.0, t * 4) * 15
			var glow := 0.68 + 0.25 * sin(_time * 5)
			var edge := Color(c, glow)
			_line(Vector2(x, -h), Vector2(x, h * 0.55), edge, 2)
			_line(Vector2(x, h * 0.55), Vector2(x - 6 * face, h), edge, 2)
			_line(Vector2(x, -h), Vector2(x - 7 * face, -h + 2), edge, 2)
			if block:
				_sparks(Vector2(x, -3), t, face, BLUE)
			else:
				_star(Vector2(x, lerpf(-h, h * 0.55, t)), 2, GOLD)
		&"parry":
			_sparks(hand + Vector2(4 * face, -10), t, face, GOLD)
		&"riposte", &"execution":
			if t < 0.32:
				_star(Vector2(-13 * face, -15), 3, RED if clip == &"execution" else BLUE)
				return
			var cut := clampf((t - 0.32) * 1.8, 0, 1)
			var c := RED if clip == &"execution" else BLUE
			var end := Vector2(face * (14 + 17 * sin(cut * PI)), -20 + cut * 38)
			for i in 8:
				var p := maxf(0, cut - i * 0.05)
				var start := Vector2(face * (14 + 17 * sin(p * PI)), -20 + p * 38)
				_line(start, end, Color(c, (1.0 - i / 8.0) * (1.0 - cut * cut)), 5)
				end = start
			_sparks(hand + Vector2(10 * face, 0), (cut - 0.42) * 2, face, c)
		&"incendiary_arrow":
			var start := hand + Vector2(10 * face, -6)
			var dest := to_local(target.global_position) if is_instance_valid(target) else start + Vector2(45 * face, 0)
			var f := clampf((t - 0.39) * 2.0, 0, 1)
			var tip := start.lerp(dest, f) + Vector2.UP * 5 * sin(f * PI)
			var axis := start.direction_to(dest)
			if f > 0:
				_line(tip - axis * 14, tip, Color("#ba5829"), 2)
				_line(tip - axis * 10, tip, GOLD)
			for i in 5:
				_flame(tip - axis * i * 2 * f + Vector2.UP * sin(i + _time * 28) * 2, 1.0 - i * 0.16)
		&"allied_rescue":
			if not is_instance_valid(target):
				return
			var dest := to_local(target.global_position)
			var f := clampf((t - 0.15) * 3.2, 0, 1)
			var rope := hand.lerp(dest, f)
			_line(hand, rope, INK, 3)
			_line(hand, rope, GOLD)
			_line(hand, hand.lerp(rope, fmod(t * 3, 1)), GREEN, 2)
			draw_arc(rope.round(), 5 + 6 * f, 0, TAU, 12, GREEN, 2)
			if f == 1:
				_star(rope + Vector2.UP * 12, 3, GREEN)
		&"overwatch_ready":
			_star(Vector2(36 * face, -5), 2 + roundi(sin(t * TAU)), GREEN)

func _trail() -> void:
	var p := progress
	var speed := sin(p * PI)
	var c := GREEN if motion == &"rescue_pull" else (GOLD if motion == &"knockback" else BLUE)
	for i in 3:
		var normal := direction.orthogonal() * (i - 1) * 5
		var point := normal - direction * (10 + i * 3)
		_line(point, point - direction * speed * (9 + i * 3), Color(c, speed * 0.7))
	if motion in [&"rescue_pull", &"pull"]:
		if is_instance_valid(target):
			var anchor := to_local(target.global_position)
			_line(anchor, Vector2.ZERO, INK, 3)
			_line(anchor, Vector2.ZERO, GOLD)
		draw_arc(Vector2.ZERO, 12, 0.1, PI - 0.1, 10, c if motion == &"rescue_pull" else GOLD, 2)
	if p > 0.68:
		for i in 5:
			var f := (p - 0.68) / 0.32
			var pos := Vector2((i - 2) * (4 + 5 * f), 16 - (i % 3 + 1) * sin(f * PI) * 2)
			draw_rect(Rect2(pos.round(), Vector2(3, 2)), Color(GOLD, 1.0 - f))

func _line(a: Vector2, b: Vector2, c: Color, width := 1.0) -> void:
	draw_line(a.round(), b.round(), c, width)

func _star(at: Vector2, size: int, c: Color) -> void:
	_line(at - Vector2.UP * size, at + Vector2.UP * size, c, 2)
	_line(at - Vector2.RIGHT * size, at + Vector2.RIGHT * size, c, 2)
	draw_rect(Rect2(at.round(), Vector2.ONE), WHITE)

func _sparks(at: Vector2, t: float, face: int, c: Color) -> void:
	if t < 0.1 or t > 0.95:
		return
	_star(at, maxi(1, roundi(5 * (1 - t))), c)
	for i in 5:
		var v := Vector2(face, 0).rotated((i - 2) * 0.65)
		_line(at + v * (3 + 8 * t), at + v * (7 + 7 * t), Color(c, 1 - t), 2)

func _flame(at: Vector2, strength: float) -> void:
	var p := at.round()
	draw_rect(Rect2(p - Vector2(2, 4), Vector2(4, 6)), Color(RED, strength))
	draw_rect(Rect2(p - Vector2(1, 2), Vector2(2, 4)), Color(GOLD, strength))
	draw_rect(Rect2(p, Vector2(1, 2)), Color(WHITE, strength))
	draw_rect(Rect2(p - Vector2(0, 6), Vector2(1, 2)), Color(GOLD, strength))

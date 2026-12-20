extends "res://addons/gut/test.gd"

func _make_actor(with_sprite: bool) -> Actor:
	var cd := ClassData.new()
	cd.max_hp = 30
	cd.max_armor = 20
	cd.attack_damage = 12
	var a := Actor.new()
	a.class_data = cd
	if with_sprite:
		var frames := SpriteFrames.new()
		frames.add_animation("idle")
		frames.add_frame("idle", PlaceholderTexture2D.new())
		var spr := AnimatedSprite2D.new()
		spr.name = "AnimatedSprite2D"
		spr.sprite_frames = frames
		a.add_child(spr)
	add_child_autofree(a)
	return a

func test_bars_created_under_actor():
	var a := _make_actor(true)
	assert_true(a.has_node("UnitBars"), "Actor spawns a UnitBars child")
	var bars := a.get_node("UnitBars") as UnitBars
	assert_not_null(bars)
	assert_true(bars.position.y > 0.0, "bars sit below the actor origin")

func test_bars_follow_damage():
	var a := _make_actor(false)
	var bars := a.get_node("UnitBars") as UnitBars
	await a.take_damage(15, 0.0, null) # 20 armor -> 5
	await wait_seconds(0.4)
	assert_eq(a.current_armor, 5)
	assert_eq(bars.get_armor_bar_max(), 20)

func test_armor_buff_overflow_rescales_bar():
	var a := _make_actor(false)
	var bars := a.get_node("UnitBars") as UnitBars
	a.current_armor = 35 # e.g. Ironclad +15 over base 20
	assert_eq(bars.get_armor_bar_max(), 35, "bar scales to effective armor, never >100%")

func test_no_sprite_fallback_does_not_crash():
	var a := _make_actor(false)
	assert_true(a.has_node("UnitBars"))

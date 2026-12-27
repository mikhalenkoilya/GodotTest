extends "res://tests/battle_fixture.gd"

func before_each():
	super.before_each()
	b.armor = 20
	b.armor_base = 20

func _damage_skill(raw: int, bypass: float, hits := 1) -> SkillData:
	a.class_data.attack_damage = raw
	var effect := DamageEffect.new()
	effect.hit_count = hits
	effect.armor_bypass_percent = bypass
	var skill := SkillData.new()
	skill.effects.append(effect)
	a.class_data.skills.append(skill)
	return skill

func _cast(skill: SkillData) -> Array[BattleEvent]:
	var events := BattleRules.apply(state, BattleAction.cast(a.id, skill, b.id))
	assert_has(_types(events), T.SKILL)
	return events

func test_lethal_damage_stops_hits_and_skips_status():
	var skill := _damage_skill(50, 0.0, 2)
	(skill.effects[0] as DamageEffect).applies_status = StatusEffect.new()
	var events := _types(_cast(skill))
	assert_eq(events.count(T.DEATH), 1)
	assert_eq(events.count(T.DAMAGE), 1)
	assert_true(b.is_dead)
	assert_eq(b.health, 0)
	assert_true(b.statuses.is_empty())

func test_ai_damage_matches_multiple_hits_and_caps_overkill():
	for hits in [2, 4]:
		a.class_data.skills.clear()
		_damage_skill(15, 0.25, hits)
		var battle := state.clone()
		var plan := EnemyAI.new().plan_turn(battle)
		for action in plan.actions:
			BattleRules.apply(battle, action)
		var victim := battle.units[b.id]
		assert_eq(victim.armor, 0)
		assert_eq(victim.health, 20 if hits == 2 else 0)
		assert_eq(victim.is_dead, hits == 4)

func test_armor_depletion_no_bypass():
	_cast(_damage_skill(25, 0.0))
	assert_eq(b.armor, 0)
	assert_eq(b.health, 25)

func test_armor_depletion_with_bypass_velites():
	_cast(_damage_skill(15, 0.25))
	assert_eq(b.armor, 8)
	assert_eq(b.health, 27)

func test_armor_depletion_with_bypass_thraex():
	_cast(_damage_skill(20, 0.10))
	assert_eq(b.armor, 2)
	assert_eq(b.health, 28)

func test_root_prevents_movement():
	var move := BattleAction.move(a.id, Vector2i.DOWN)
	var rules := BattleRules.new(state)
	assert_true(rules.is_legal(move))
	a.is_rooted = true
	assert_false(rules.is_legal(move))
	a.is_rooted = false
	assert_true(rules.is_legal(move))

func test_disarm_prevents_attack_but_allows_movement():
	a.is_disarmed = true
	var rules := BattleRules.new(state)
	assert_false(rules.is_legal(BattleAction.attack(a.id, b.id)))
	assert_true(rules.is_legal(BattleAction.move(a.id, Vector2i.DOWN)))

func test_stun_prevents_all_actions():
	a.is_stunned = true
	var rules := BattleRules.new(state)
	assert_false(rules.is_legal(BattleAction.attack(a.id, b.id)))
	assert_false(rules.is_legal(BattleAction.move(a.id, Vector2i.DOWN)))

func test_occupancy_logic():
	assert_true(BattleGrid.open(state, Vector2i.DOWN))
	assert_false(BattleGrid.open(state, b.cell))
	b.is_dead = true
	assert_true(BattleGrid.open(state, b.cell))

func test_multi_hit_armor_stripping():
	var events := _cast(_damage_skill(9, 0.0, 3))
	assert_eq(_types(events).count(T.DAMAGE), 3)
	assert_eq(events[1].armor_after, 11)
	assert_eq(events[2].armor_after, 2)
	assert_eq(events[3].armor_after, 0)
	assert_eq(events[1].health_after, 30)
	assert_eq(events[2].health_after, 30)
	assert_eq(events[3].health_after, 23)

func test_thraex_sica_cut_armor_bypass():
	_cast(_damage_skill(24, 0.15))
	assert_eq(b.armor, 0)
	assert_eq(b.health, 26)

func test_retiarius_net_integration():
	a.class_data.attack_damage = 12
	b.cell = Vector2i(2, 0)
	_cast(_skill("net"))
	assert_eq(b.armor, 14)
	assert_eq(b.health, 30)
	assert_true(b.is_rooted)
	assert_eq(b.move_range(), 0)
	assert_eq(b.statuses.size(), 1)

func test_thraex_sica_cut_integration():
	a.class_data.attack_damage = 16
	_cast(_skill("sica_cut"))
	assert_eq(b.armor, 15)
	assert_eq(b.health, 16)
	assert_false(b.is_rooted)

func _check_slow(duration: int):
	assert_eq(b.health, 30)
	assert_eq(b.statuses.size(), 1)
	assert_eq(b.statuses[0].type, StatusEffect.Type.SLOW)
	assert_eq(b.statuses[0].duration, duration)

func test_velites_pinning_javelin_integration():
	a.class_data.attack_damage = 15
	b.cell = Vector2i(2, 0)
	_cast(_skill("pinning_javelin"))
	assert_eq(b.armor, 5)
	_check_slow(1)

func test_secutor_hamstring_integration():
	a.class_data.attack_damage = 12
	_cast(_skill("hamstring"))
	assert_eq(b.armor, 6)
	_check_slow(2)

func test_dimachaerus_flurry_integration():
	_cast(_skill("flurry"))
	assert_eq(b.armor, 0)
	assert_eq(b.health, 29)

func test_scissor_disarm_integration():
	a.class_data.attack_damage = 16
	b.armor = 25
	b.armor_base = 25
	var skill := _skill("disarm")
	_cast(skill)
	assert_eq(b.armor, 13)
	assert_eq(b.health, 30)
	assert_true(b.is_disarmed)
	assert_eq(b.statuses.size(), 1)
	assert_false(b.can_use_skill(skill))
	assert_true(b.can_use_skill(_skill("net", b)))
	BattleRules.apply(state, BattleAction.end_turn(b.id))
	assert_false(b.is_disarmed)

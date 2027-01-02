extends "res://tests/battle_fixture.gd"

const Lanistas = preload("res://Scripts/lanistas.gd")
const Rules = preload("res://Scripts/ludus_rules.gd")
const Round = preload("res://Scripts/campaign_round.gd")
const Rival = preload("res://Scripts/rival_ludus.gd")

func test_every_school_has_two_specialists_and_group_prices():
	for school_id in Lanistas.SCHOOLS.size():
		var school := Rules.create(school_id, 2, 0)
		var roles := Rules.distinct(school)
		assert_eq(roles.size(), 4)
		assert_eq(roles[0], Lanistas.SCHOOLS[school_id].role)
		for group in Lanistas.GROUPS:
			var count := roles.filter(func(role): return role in Lanistas.GROUPS[group]).size()
			assert_eq(count, 2 if group == Lanistas.SCHOOLS[school_id].group else 1)
		for role in Rules.pool(3):
			var base := 100 if role in Rules.CLASSES else 150
			var specialist := Lanistas.specializes(school_id, role)
			assert_eq(Rules.price(school, role), int(base * 0.9) if specialist else base)

func test_only_missing_classes_contribute_to_recovery():
	var school := Rules.create(Lanistas.Id.CASSIUS, 2, 0)
	assert_true(Rules.recoverable(school, ["Retiarius"], 180, "", 1))
	assert_false(Rules.recoverable(school, ["Thraex"], 180, "", 1))
	assert_true(Rules.recoverable(school, ["Thraex"], 190, "", 1))
	assert_false(Rules.recoverable(school, ["Thraex"], 90, "Secutor", 1))
	assert_true(Rules.recoverable(school, ["Thraex"], 90, "Retiarius", 1))
	school.act = 3
	school.gold = 135
	assert_true(Rules.can_hire(school, "Scissor"))
	Rules.hire(school, "Scissor")
	assert_eq(school.gold, 0)

func test_emergency_uses_free_and_discounted_recruits_first():
	var school := Rules.create(Lanistas.Id.FABIUS, 2, 0)
	school.roster.clear()
	school.gold = 90
	school.offer = "Thraex"
	school.battles = 4
	assert_eq(Rival.prepare(school), 1)
	assert_eq(school.offer, "")
	assert_eq(school.gold, 0)
	assert_eq(school.battles, 4)
	assert_eq(Rules.distinct(school).size(), 3)
	assert_true("Thraex" in Rules.distinct(school))
	for g in school.roster.values():
		assert_true(g.xp == 0 and not g.trained and g.injury == 0)
	school.roster[school.squad[0]].injury = 2
	assert_eq(Rival.prepare(school), 0)
	assert_eq(school.roster.size(), 3)

func test_rivals_sell_or_inspire_and_keep_funds_separate():
	for balance in [0, 100]:
		var school := Rules.create(Lanistas.Id.AURELIUS, 2, 0)
		Rules.recruit(school, "Retiarius")
		school.gold = balance
		Rival.prepare(school)
		assert_eq(school.roster.size(), 4)
		assert_eq(school.gold, 25 if balance == 0 else 100)
		assert_eq(school.has("inspired"), balance == 100)
		Rules.settle(school, true, [], false)
		assert_false(school.has("inspired"))

func test_all_fifteen_pairs_in_five_rounds():
	var run := Rules.create(4, 2, 0)
	Round.create_rivals(run, 0)
	var pairs := {}
	for i in 5:
		Round.schedule(run, false)
		var seen := []
		for pair in [[run.lanista, run.opponent]] + run.pairings:
			for id in pair:
				assert_false(id in seen)
				seen.append(id)
			var key := Vector2i(mini(pair[0], pair[1]), maxi(pair[0], pair[1]))
			assert_false(pairs.has(key))
			pairs[key] = true
		assert_eq(seen.size(), 6)
	assert_eq(pairs.size(), 15)

func test_same_fighters_have_identical_combat_under_every_lanista():
	var base := a.class_data
	base.display_name = "Murmillo"
	base.max_armor = 30
	for school_id in Lanistas.SCHOOLS.size():
		var school := Rules.create(school_id, 2, 0)
		var id := Rules.recruit(school, base.display_name)
		# Both fighters are below half HP. Test the opening hit against
		# armor and a knockout without armor in live play and AI search.
		for armor in [base.max_armor, 0]:
			var board := state.clone()
			for fighter: UnitState in board.units.values():
				fighter.class_data = Rules.stats(school, id, base)
				fighter.health = 10
			board.units[2].armor = armor
			board.units[2].armor_base = armor
			var branch := board.clone()
			var action := BattleAction.attack(1, 2)
			BattleRules.apply(board, action)
			BattleRules.new(branch).simulate(action)
			for result in [board, branch]:
				assert_eq(result.units[1].health, 10)
				assert_eq(result.units[2].armor, maxi(0, armor - base.attack_damage))
				assert_eq(result.units[2].health, 10 if armor else 0)

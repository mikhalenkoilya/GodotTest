extends RefCounted

# Draw legal inputs without calling a planner, evaluating strength, or
# conditioning on the outcome. The prefix establishes transient effects.
static func sample(s: int, classes: Array[ClassData]) -> Dictionary:
	seed(s ^ 0x31BFD05)
	var size := randi_range(6,10)
	var cells := range(size*size)
	var walls := randi_range(0, floori(size*size*0.2))
	var spec := {"size": size, "units": [], "prefix": []}
	while true:
		cells.shuffle()
		spec.walls = cells.slice(0,walls)
		var board := _board(spec)
		var origin := Vector2i(cells[walls] % size, floori(float(cells[walls])/size))
		if BattleGrid.reachable(board,origin,size*size).size() == cells.size()-walls-1:
			break
	for friendly in [true,false]:
		var pool := classes.duplicate()
		pool.shuffle()
		for i in randi_range(1,4):
			var c := pool[i] as ClassData
			var trained := ClassData.TRAINING.has(c.display_name) and randi_range(0,1)==1
			spec.units.append({"name":c.display_name,"friendly":friendly,"trained":trained,
				"cell":cells.pop_back(),"hp":randi_range(1,c.max_hp),"armor":randi_range(0,c.max_armor),
				"cooldown":randi_range(0,c.skills[0].cooldown)})
	# IDs break initiative ties. Randomize independently of allegiance.
	spec.units.shuffle()
	var state := restore(spec,classes)
	for turn in randi_range(0,2*spec.units.size()):
		var next := state.clone()
		var actions := []
		while true:
			var actor := next.units[next.current_unit_id]
			var action := _random_action(next,actor)
			actions.append([action.type,actor.id,action.target_id,action.destination.x,action.destination.y,
				actor.class_data.skills.find(action.skill) if action.skill else -1])
			BattleRules.new(next).simulate(action)
			if next.result != BattleState.Result.ONGOING:
				# Keep the last complete nonterminal decision point.
				return spec
			if next.current_phase == BattleState.Phase.MOVE:
				break
		spec.prefix.append_array(actions)
		state = next
	return spec

static func _random_action(state: BattleState, actor: UnitState) -> BattleAction:
	var rules := BattleRules.new(state)
	var choices := [BattleAction.end_turn(actor.id)]
	var moves := BattleGrid.steps(state,actor) if state.current_phase == BattleState.Phase.RETREAT else BattleGrid.reachable(state,actor.cell,actor.move_range())
	for cell in moves:
		var move := BattleAction.move(actor.id,cell)
		if rules.is_legal(move):
			choices.append(move)
	for id in state.units:
		var attack := BattleAction.attack(actor.id,id)
		if rules.is_legal(attack):
			choices.append(attack)
	for skill in actor.class_data.skills:
		var targets := state.units.keys() if skill.requires_target else [0]
		for id in targets:
			var cast := BattleAction.cast(actor.id,skill,id)
			if rules.is_legal(cast):
				choices.append(cast)
		for effect in skill.effects:
			if effect is IroncladAdvanceEffect:
				for dest in BattleGrid.advance_cells(state,actor,effect):
					var advance := BattleAction.cast(actor.id,skill,0,dest)
					if rules.is_legal(advance):
						choices.append(advance)
	return choices.pick_random()

static func _board(spec: Dictionary) -> BattleState:
	var size := int(spec.size)
	var costs: Dictionary[Vector2i,int] = {}
	for cell in spec.walls:
		costs[Vector2i(int(cell)%size, floori(float(cell)/size))] = BattleState.BLOCKED
	return BattleState.new(costs,Rect2i(0,0,size,size))

static func restore(spec: Dictionary, classes: Array[ClassData]) -> BattleState:
	var board := _board(spec)
	var roster := {}
	for c in classes:
		roster[c.display_name] = c
	for row in spec.units:
		var u := UnitState.new()
		u.id = board.units.size()+1
		u.is_friendly = row.friendly
		u.class_data = roster[row.name]
		if row.trained:
			u.class_data = u.class_data.with_training()
		u.cell = Vector2i(int(row.cell)%int(spec.size),floori(float(row.cell)/float(spec.size)))
		u.health = int(row.hp)
		u.armor = int(row.armor)
		u.armor_base = u.armor
		u.remaining_counter_attacks = u.class_data.max_counter_attacks
		if row.cooldown > 0:
			u.cooldowns[u.class_data.skills[0].display_name] = int(row.cooldown)
		board.units[u.id] = u
	BattleRules.start(board)
	var rules := BattleRules.new(board)
	for a in spec.prefix:
		var skill := board.units[int(a[1])].class_data.skills[int(a[5])] if a[5] >= 0 else null
		var action := BattleAction.new(int(a[0]),int(a[1]),int(a[2]),Vector2i(int(a[3]),int(a[4])),skill)
		if not rules.is_legal(action):
			return null
		rules.simulate(action)
	return board

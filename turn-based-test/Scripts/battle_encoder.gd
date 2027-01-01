extends RefCounted

# V1 uses one slot per class per team. Missing and dead slots stay zero.
const ROLES := ["Crupellarius", "Dimachaerus", "Hoplomachus", "Laquearius", "Murmillo",
	"Provocator", "Retiarius", "Sagittarius", "Scissor", "Secutor", "Thraex", "Velites"]
const STRIDE := 23
const DISTANCES := 24 * STRIDE + 22
const SIZE := DISTANCES + 276

static func supports(state: BattleState) -> bool:
	var size := state.arena_bounds.size
	if size.x < 1 or size.y < 1 or size.x > 10 or size.y > 10:
		return false
	var seen := 0
	for u: UnitState in state.units.values():
		if not u.class_data or u.class_data.skills.size() > 1:
			return false
		var role := ROLES.find(u.class_data.display_name)
		if role < 0 or (not u.is_dead and not state.contains(u.cell)):
			return false
		var bit := 1 << (role if u.is_friendly else role + 12)
		if seen & bit:
			return false
		seen |= bit
	return (seen & 4095) != 0 and (seen >> 12) != 0

# Compact, unnormalized combat values for native/neural_prediction/encoder.cpp.
# Preserve double precision until the encoder writes the final float32 features.
static func _pack(state: BattleState, paths: BattleState.WalkingPaths) -> PackedFloat64Array:
	var values := PackedFloat64Array([state.current_unit_id, state.skill_streaks.x, state.skill_streaks.y,
		UnitState.STREAK_CAP, UnitState.SAFE_CAP])
	for u: UnitState in state.units.values():
		if u.is_dead:
			continue
		var data := u.class_data
		var role := ROLES.find(data.display_name) if data else -1
		var slot: int = paths.slots.get(u.id, -1)
		var watching := 0
		for watcher in state.overwatch_watchers:
			if watcher.unit_id == u.id:
				watching = 1
				break
		var skill_count := data.skills.size() if data else 0
		var first := data.skills[0] if skill_count else null
		values.append_array(PackedFloat64Array([
			u.id, int(u.is_friendly), role, slot,
			u.health, u.armor, u.move_range(), state.turn_queue.find(u.id) + 1,
			u.remaining_counter_attacks, u.temp_armor, u.damage_reduction, int(u.reaction_used),
			u.temp_attack_bonus, u.attack_bonus_turns_remaining, u.override_turns_remaining,
			int(u.braced), watching, int(data and data.trained), int(data and data.tier2),
			u.cooldowns.get(first.display_name, 0) if first else 0, u.focus_streak, u.damage_streak,
			u.unpunished_streak, int(u.safe_attack), u.statuses.size()]))
		for status in u.statuses:
			values.append(status.type)
			values.append(status.duration)
			values.append(int(status.status_name == "Burn"))
	return values

static func encode(state: BattleState) -> PackedFloat32Array:
	var paths := state.walking_paths()
	if not paths:
		push_error("Encoding requires the native battle grid")
		return PackedFloat32Array()
	return paths.grid.encode(_pack(state, paths), paths.snapshot)

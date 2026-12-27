extends RefCounted

class Hit:
	var absorbed: int
	var hp_damage: int
	var bypass: int

# Resolve one hit before capping HP loss at the target's remaining health.
static func calculate(amount: int, armor: int, bypass_percent: float) -> Hit:
	var hit := Hit.new()
	hit.bypass = int(amount * bypass_percent)
	hit.absorbed = mini(maxi(armor, 0), maxi(amount - hit.bypass, 0))
	hit.hp_damage = amount - hit.absorbed
	return hit

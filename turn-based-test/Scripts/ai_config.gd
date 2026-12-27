@tool
class_name AIConfig
extends Resource

@export_group("Search")
## Number of individual turns, including the current one. Maximum depth in adaptive mode.
@export_range(1, 15) var search_depth := 6
## Search successively deeper and keep the last fully evaluated decision.
@export var adaptive_search := true
## Per-decision budget for adaptive search only. Fixed depth ignores this limit.
@export_range(10, 5000, 10, "suffix:ms") var time_limit_ms := 500
## Maximum plans considered for the current fighter, including movement and waiting.
@export_range(3, 32) var root_candidates := 9
## Maximum plans considered for each subsequent fighter on either team.
@export_range(3, 32) var branch_candidates := 5
## Fraction of the next turn's score carried back to this turn. Zero disables lookahead.
@export_range(0.0, 1.0, 0.01) var future_discount := 0.4

@export_group("Combat evaluation")
## Scores apply symmetrically to enemy losses and friendly gains.
@export var hp_weight := 1.0
@export var armor_weight := 0.55
@export var kill_bonus := 120.0
## Extra points per point of attack damage of the eliminated unit.
@export var kill_attack_weight := 1.0
## Value of one extra attack point for one turn.
@export var attack_buff_weight := 0.8
## Added for victory and subtracted for defeat.
@export var victory_bonus := 10000.0

@export_group("Status effects")
@export var root_base := 4.0
@export var root_per_move := 2.5
@export var disarm_base := 2.0
@export var disarm_per_attack := 1.1
@export var stun_value := 18.0
@export var slow_per_turn := 3.0
@export var taunt_base := 5.0
@export var taunt_per_attack := 0.25

@export_group("Positioning")
## Subtracted per movement point spent, including terrain costs.
@export var movement_penalty := 0.05
## Signed score per tile from the attacked target.
@export var ranged_distance_weight := 0.4
@export var melee_distance_weight := -0.05
## Subtracted per tile from the nearest enemy when no target is selected.
@export var approach_penalty := 1.0
@export var threat_penalty := 1.2
## Maximum fraction of the threat penalty removed by armor.
@export_range(0.0, 1.0, 0.01) var armor_threat_reduction := 0.6
## Armor required to receive the maximum reduction.
@export_range(1.0, 100.0, 1.0, "or_greater") var armor_threshold := 30.0

@export_group("Forced movement")
@export var pull_bonus := 5.0
## Additional reward when the pulled unit cannot basic attack the caster.
@export var pull_denial_bonus := 8.0
@export var push_bonus := 1.0

@export_group("Overwatch")
@export var overwatch_base := 4.0
@export var overwatch_per_enemy := 1.0
## Signed score when no opponent can enter the watched area.
@export var overwatch_unreachable := -1.0

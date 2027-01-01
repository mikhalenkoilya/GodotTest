@tool
class_name AIConfig
extends Resource

const ValueModel = preload("res://Scripts/neural_evaluator.gd")
const DEFAULT_NEURAL_MODEL := "res://data/ai/value_v1.tres"
enum EvaluationMode { TRADITIONAL, NEURAL }

@export_group("Position Evaluation")
## Traditional ranks and accumulates move scores using the weights below.
## Neural ranks complete turns and retreats with the model and uses the
## frontier value directly. Traditional weights only apply during fallback.
@export var evaluation_mode: EvaluationMode = EvaluationMode.TRADITIONAL:
	set(value):
		evaluation_mode = value
		if value == EvaluationMode.NEURAL and neural_model == null:
			neural_model = load(DEFAULT_NEURAL_MODEL) as ValueModel
## Trained weights for Neural mode. A missing native predictor, invalid model
## or unsupported board falls back to Traditional. The default 64×32 model
## uses walking distances, fighter state and streaks.
@export var neural_model: ValueModel

@export_group("Search")
## Number of individual turns, including the current one. Maximum depth in adaptive mode.
@export_range(1, 15) var search_depth := 6
## Search successively deeper and keep the last fully evaluated decision.
@export var adaptive_search := true
## Per-decision budget for adaptive search only. Fixed depth ignores this limit.
@export_range(10, 5000, 10, "suffix:ms") var time_limit_ms := 500
## Maximum plans kept after ranking the current fighter's legal turns.
@export_range(3, 32) var root_candidates := 9
## Maximum plans considered for each subsequent fighter on either team.
@export_range(3, 32) var branch_candidates := 5
## Narrow replies with distance from the root, in both fixed and adaptive search.
@export var variable_width := false
## Multiply the unrounded reply width once per turn after the first reply.
## With 5 replies, 0.8 and a minimum of 2 the limits are 5, 4, 3, 3, 2, 2...
@export_range(0.0, 1.0, 0.01) var width_decay := 0.8
## Never exceed branch_candidates. At width 1 the best move gets the only slot.
@export_range(1, 32) var minimum_width := 2
## Traditional ranking only. Below this width, holding must
## earn a slot by score. At 2, all multi-choice rankings reserve a hold.
@export_range(2, 33) var reserve_hold_min_width := 2
## Traditional scoring only. Zero disables lookahead.
@export_range(0.0, 1.0, 0.01) var future_discount := 0.4

@export_group("Neural Candidate Selection")
## Diversify the turns searched at each node. Off keeps the highest model scores.
## This only affects Neural mode and never changes the value used by minimax.
@export var diversify_candidates := false
## Reserve the best finish for each enemy that can die this turn, up to the
## available width. A single move can cover several enemies. Width one stays greedy.
@export var reserve_lethal := true
## Prefer covering each enemy at least once before repeating targets.
## The numerical target penalties below are independent of this preference.
@export var diversify_targets := true
## Desired basic attacks. Lethal moves and the best model choice count toward
## quotas. Zero disables a quota. All reservations share the search width.
@export_range(0, 32) var attack_quota := 1
## Desired skill uses, including casts followed by a retreat.
@export_range(0, 32) var skill_quota := 1
## Move without attacking or casting.
@export_range(0, 32) var move_quota := 1
## Pass without moving.
@export_range(0, 1) var hold_quota := 1
## Per selected turn with the same action, skill and target, regardless of tile.
@export_range(0.0, 2.0, 0.01) var root_duplicate_penalty := 0.05
## Duplicate penalty on later turns for either side.
@export_range(0.0, 2.0, 0.01) var branch_duplicate_penalty := 0.10
## Additional penalty per selected turn aimed at the same unit.
@export_range(0.0, 2.0, 0.01) var root_target_penalty := 0.01
## Same-target penalty on later turns for either side.
@export_range(0.0, 2.0, 0.01) var branch_target_penalty := 0.02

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

@export_group("Traditional streak evaluation")
## Counters are tracked regardless of this switch. Index 0 is the first
## consecutive turn. Entries are cumulative values, scored by difference.
@export var use_streaks := false
@export var focus_frontline := Vector4(0, 2, 4, 8)
@export var focus_backline := Vector4(0, 4, 8, 16)
@export var damage_frontline := Vector4(0, 1, 2, 4)
@export var damage_backline := Vector4(0, 2, 4, 8)
@export var team_skill := Vector4(0, 0.5, 1, 2)
## Points per enemy turn after dealing damage, capped at six turns.
@export var unpunished_frontline := 0.5
@export var unpunished_backline := 1.5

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
## Traditional only. Cost per consecutive pass on the same tile after the first, capped at three increments.
## Attacks and skills reset the streak. Set to zero to disable the penalty.
@export_range(0.0, 10.0, 0.1) var hold_position_penalty := 2.0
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

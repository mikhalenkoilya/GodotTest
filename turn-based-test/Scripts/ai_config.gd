@tool
class_name AIConfig
extends Resource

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

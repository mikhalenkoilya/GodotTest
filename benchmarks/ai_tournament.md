# AI evaluation tournament

## Findings

All 24 alternatives played the default evaluator. This was a search for improvements over the baseline, not a round robin. The 2,892 battles are paired and several profiles share the same seeds. Compare profiles within each series. The two games of a pair are dependent, and a 1–1 split offers little evidence about which profile is better.

- **Depth one.** The best initial score was 61.5% for `bait`, which lowers approach_penalty to 0.5 and threat_penalty to 0.9. On new seeds that fell to 49.8% (199–201). It scored 46.9% in its separate depth-two check. Its apparent lead was sensitive to the squads.
- **Depth two.** Both `foresight` (future_discount 0.9) and `immediate` (0.1) scored 50.8% against the current 0.4. No clear winner.
- **Adaptive, 500 ms per decision.** The initial nine pairs favored `foresight` (11–7) over `immediate` (6–11–1) in their respective games against default. Only `foresight` advanced to the fresh 12-pair holdout. It won 14 of 24 games there, sweeping four pairs, splitting six and losing both games twice. The exact two-sided sign test on the six decisive pairs gives p = 0.6875 under equal chances of winning or losing a decisive pair. This is a promising candidate, with substantial uncertainty. The 1,000 ms budget was not tested.

## Paired results

[Raw results](ai_pairs.csv) store each pair from the challenger's perspective. The sweep, mirror, refine and confirm series used depth one. Deep and baitdeep used depth two. Timed and holdout used 500 ms. Each row below shows one profile against default. A split includes two draws.

| Series | Squads | Profile | W | L | D | Score | Pairs won / split / lost |
|---|---|---|---:|---:|---:|---:|---:|
| sweep | independent | aggressive | 53 | 67 | 0 | 44.2% | 5 / 43 / 12 |
| sweep | independent | safe | 41 | 73 | 6 | 36.7% | 7 / 29 / 24 |
| sweep | independent | damage | 60 | 60 | 0 | 50.0% | 3 / 54 / 3 |
| sweep | independent | control | 59 | 61 | 0 | 49.2% | 0 / 59 / 1 |
| sweep | independent | armor | 47 | 73 | 0 | 39.2% | 3 / 41 / 16 |
| sweep | independent | kite | 56 | 64 | 0 | 46.7% | 8 / 40 / 12 |
| sweep | independent | rush | 47 | 73 | 0 | 39.2% | 5 / 37 / 18 |
| sweep | independent | patient | 38 | 79 | 3 | 32.9% | 4 / 31 / 25 |
| mirror | same | guard | 35 | 61 | 0 | 36.5% | 4 / 27 / 17 |
| mirror | same | flank | 35 | 61 | 0 | 36.5% | 4 / 27 / 17 |
| mirror | same | duelist | 46 | 50 | 0 | 47.9% | 4 / 38 / 6 |
| mirror | same | focus | 45 | 51 | 0 | 46.9% | 2 / 41 / 5 |
| mirror | same | sniper | 43 | 53 | 0 | 44.8% | 9 / 25 / 14 |
| mirror | same | tempo | 38 | 58 | 0 | 39.6% | 1 / 36 / 11 |
| refine | same | bold | 42 | 54 | 0 | 43.8% | 4 / 34 / 10 |
| refine | same | bait | 59 | 37 | 0 | 61.5% | 13 / 33 / 2 |
| refine | same | reach | 45 | 51 | 0 | 46.9% | 1 / 43 / 4 |
| refine | same | deny | 45 | 51 | 0 | 46.9% | 0 / 45 / 3 |
| refine | same | steady | 47 | 49 | 0 | 49.0% | 4 / 39 / 5 |
| refine | same | burst | 46 | 50 | 0 | 47.9% | 1 / 44 / 3 |
| deep | independent | balanced | 28 | 31 | 5 | 47.7% | 3 / 23 / 6 |
| deep | independent | foresight | 29 | 28 | 7 | 50.8% | 2 / 28 / 2 |
| deep | independent | immediate | 30 | 29 | 5 | 50.8% | 3 / 25 / 4 |
| deep | independent | lock | 28 | 32 | 4 | 46.9% | 2 / 25 / 5 |
| confirm | independent | bait | 94 | 106 | 0 | 47.0% | 12 / 70 / 18 |
| confirm | same | bait | 105 | 95 | 0 | 52.5% | 23 / 59 / 18 |
| baitdeep | independent | bait | 13 | 18 | 1 | 42.2% | 1 / 11 / 4 |
| baitdeep | same | bait | 16 | 15 | 1 | 51.6% | 3 / 11 / 2 |
| timed | independent | foresight | 11 | 7 | 0 | 61.1% | 3 / 5 / 1 |
| timed | independent | immediate | 6 | 11 | 1 | 36.1% | 1 / 5 / 3 |
| holdout | independent | foresight | 14 | 10 | 0 | 58.3% | 4 / 6 / 2 |

## Method

Godot 4.8, 3v3 on the current world map. Each seed selects two squads from the 12 available classes without repeats within a squad. In mirror mode the second squad copies the first, including slot order. The arena uses the scene's floor bounds, terrain and spawn markers. Each profile plays both sides of the same starting board, preserving initiative and spawn advantages. Scores count a draw at 100 decisions as half a win.

The runner uses EnemyAI.plan_turn and advances to the plan's BattleRules outcome, with no rendering or animations. Both sides use AIConfig defaults plus the named profile's overrides and the experiment's search settings. There are nine root candidates and five subsequent candidates. Fixed depth counts individual fighters' turns. Timed runs use adaptive depth up to six, with an equal budget on both sides. Timed results depend on CPU load. Several simulations ran concurrently.

## Reproduce

From the project directory, run Godot with the following arguments. The runner accepts a fixed depth or a negative millisecond budget, the first seed, the number of seeds, comma-separated profiles, the opponent, and optionally `mirror`. See [ai_arena.gd](../turn-based-test/tests/ai_arena.gd) for all weights. Each MATCH row records search setting, seed, profile, opponent, side (0 for friendly), result (+1 win, 0 draw, −1 loss), decisions and elapsed milliseconds.

```sh
godot --headless -s res://tests/ai_arena.gd -- 1 1 60 aggressive,safe,damage,control,armor,kite,rush,patient default
godot --headless -s res://tests/ai_arena.gd -- 2 101 32 balanced,foresight,immediate,lock default
godot --headless -s res://tests/ai_arena.gd -- 1 201 48 guard,flank,duelist,focus,sniper,tempo default mirror
godot --headless -s res://tests/ai_arena.gd -- 1 301 48 bold,bait,reach,deny,steady,burst default mirror
godot --headless -s res://tests/ai_arena.gd -- -500 401 9 foresight,immediate default
godot --headless -s res://tests/ai_arena.gd -- 1 501 100 bait default
godot --headless -s res://tests/ai_arena.gd -- 1 601 100 bait default mirror
godot --headless -s res://tests/ai_arena.gd -- 2 701 16 bait default
godot --headless -s res://tests/ai_arena.gd -- 2 717 16 bait default mirror
godot --headless -s res://tests/ai_arena.gd -- -500 801 12 foresight default
```

# Neural position evaluation v1

The game ships one [v1 model](../turn-based-test/data/ai/value_v1.tres). It preserves the former walking-only 64×32 checkpoint. Its six weight and bias arrays are unchanged. The encoder now emits the 850 inputs the network actually read. The previous encoders, column projections and experiment profiles are retired.

## Using the evaluator

Set **Position Evaluation → Evaluation Mode** on an [AI profile](../turn-based-test/data/ai/). The player and standalone neural profiles start in Neural mode. The enemy starts in Traditional mode. All three reference the same weights. Selecting Neural fills an empty model field and preserves an existing model. Missing native support, invalid weights or an unsupported roster cause a warning and traditional search.

[EnemyAI](../turn-based-test/Scripts/enemy_ai.gd) simulates complete legal turns, including retreat choices, and ranks them from the acting team's perspective. Candidate diversity reserves finishes, covers targets and balances action types within the search width. These preferences affect which turns are searched. Minimax uses the raw model score at the frontier, exact ±1 at victory or defeat, and changes perspective only when control changes teams. Forced taunts still apply. The team profiles use 9 root candidates, 5 replies and adaptive depth up to 7 with a 2,000 ms budget. Fixed depth is useful for comparisons.

The Windows x86-64 Godot 4.8 extension in `turn-based-test/bin/` supplies pathfinding for the encoder and native prediction. Other platforms fall back to Traditional until a matching build is available. To rebuild with Zig 0.14.1, close the editor and game, then run `./native/neural_prediction/build_windows.ps1 -Godot godot -Zig zig` from the repository root. Restart Godot after replacing the DLL. Inference has no Python dependency.

## Feature contract

[Godot](../turn-based-test/Scripts/battle_encoder.gd) packs live fighters and the [native encoder](../native/neural_prediction/encoder.cpp) normalizes them. Each side has twelve slots in `ROLES` order, friendly first. Missing or dead fighters contribute zeros. Supported boards are at most 10×10 with known, unique classes per team and at most one skill per fighter. Three- and four-fighter teams use the same layout.

| Zero-based inputs | Meaning |
| --- | --- |
| 0–551 | 24 fighters × 23 fields. Presence, HP, armor, movement, active flag, queue order, counters, temporary armor, damage reduction, six status durations, burn, two tier flags, cooldown and four streak fields. |
| 552–571 | Ten class-specific fields per team for reactions, attack and stance modifiers, bracing and overwatch. |
| 572–573 | Consecutive skill turns by team. |
| 574–849 | 276 upper-triangle walking costs in slot order. Other living fighters block passage. The destination tile counts. Finite costs are capped at 19 and divided by 20. Unreachable pairs use 1 and absent endpoints use 0. |

A position is recorded **before** its turn. The target is the final friendly outcome, with 1 for victory, 0 for defeat and 0.5 for a draw at 100 turns. Some historical continuations have averaged targets. Search scores never supply training labels. The network has two ReLU layers of 64 and 32 units, a sigmoid output and 56,577 parameters. Godot converts probability to a signed value with `2p - 1` and reserves exact extremes for terminal outcomes. Change the data and model version together if the layout or normalization changes.

## Local training corpus

The consolidated archive is `build/neural_v1/all.npz`. Its per-source counts are in `build/neural_v1/sources.csv`. Both files are local. A fresh clone can generate new games with the commands below.

| Source family | Original positions |
| --- | ---: |
| Latest combined 3v3 and mixed starts, including refreshed Hoplomachus games, continuations and rematches | 1,408,042 |
| Full paired 4v4 run | 80,560 |
| Permanent and breakable obstacle pilot | 6,198 |
| Two balanced runs and the spatial tournament | 103,793 |
| Early open-board games outside the combined archive | 183,264 |
| Additional search and model comparisons | 190,187 |
| Additional distinct continuation observations | 51,576 |
| **Total** | **2,023,620** |

The merge used complete releases in preference to previews, duplicate conversions, superseded games and subsets. For additional comparison runs it used completed games, including draws, and removed duplicate trajectories within the same opening and outcome. For continuations it retained the parent seed, skipped already represented continuation states and averaged outcomes across distinct rollouts visiting a position. Smoke tests were excluded. Different games can legitimately share openings and positions.

Split by the last decimal digit of the opening seed. Keep all replays, side assignments and continuations of a seed together. Model selection uses validation Brier error, the mean squared error against the outcome. Lower is better.

| Split | Seed endings | Seeds | Original positions | After augmentation |
| --- | --- | ---: | ---: | ---: |
| Train | 2–9 | 20,055 | 1,617,981 | 3,235,962 |
| Validation | 1 | 2,524 | 205,934 | 205,934 |
| Test | 0 | 2,511 | 199,705 | 199,705 |
| **Total** | | **25,090** | **2,023,620** | **3,641,601** |

Horizontal and vertical reflections, alone or together, preserve all v1 features because the model sees walking costs and no absolute coordinates or terrain masks. The eight combinations of reflections and team exchange reduce to two distinct views. [Dataset preparation](dataset.py) stores each training position and one team exchange, remapping fighters, extras, streaks and pairs and replacing the target with `1 - y`. Validation and test rows stay original. The historical maps use equal floor costs, so reversing a pair preserves the walking cost. Revisit this assumption before augmenting maps with asymmetric entry costs.

The NPZ stores sparse rows in `ptr`, `cols` and `values`, plus `groups` (opening seed), `plies`, `y`, `swapped` (synthetic team exchange), `version` and `width`. The loader expands only requested batches. Merging existing v1 archives reads their original rows and reapplies augmentation once. Sources with overlapping seeds are rejected to prevent accidentally counting the same games twice.

## Generate, train and validate

Run from the repository root with Godot 4.8, the project's local art and plugins, Python 3.10+ and NumPy. The checked workflow used Python 3.12 and NumPy 2.3.5. PowerShell examples assume `godot` and `python` on PATH. Use fresh output filenames under the ignored `build/` directory.

~~~powershell
New-Item -ItemType Directory -Force build/run | Out-Null
godot --headless --path turn-based-test --editor --import
python training/generate.py build/run/games.db --godot godot --seed 410000000 --depth 1 --budgets 0 --pairs 10 --seconds 600
python training/dataset.py build/run/games.db --out build/run/games.npz
python training/train.py build/run/games.npz --epochs 1 --out build/run/candidate.tres --check build/run/check.dat
godot --headless --path turn-based-test -s tests/neural_check.gd -- "$PWD/build/run/candidate.tres" "$PWD/build/run/check.dat"
~~~

The example is a smoke test. To train on the consolidated data, pass `build/neural_v1/all.npz` to [train.py](train.py). To extend it, run `python training/dataset.py build/neural_v1/all.npz build/run/games.db --out build/run/extended.npz`. Use a new seed range for each collection.

- [generate.py](generate.py) pairs the enemy and neural profiles on identical starts and exchanges their sides. Use `--profiles` for two other project resources. Each `--budgets` entry starts one worker. Zero selects fixed depth, a positive number sets milliseconds and −1 keeps the profile settings. `--depth 0` keeps profile depths. `--intermediate` samples legal mid-battle states on boards of size 6–10. Standard games use [weighted layouts](../turn-based-test/tests/training_maps.gd).
- SQLite records each decision, action sequence and feature vector. Only complete games enter the archive. To continue a run, repeat its options with `--resume`. The generator checks the manifest and replays interrupted games before adding turns. Leave the database and its companion files together. [overnight.ps1](overnight.ps1) runs an eight-hour collection by default.
- Training uses cross-entropy, Adam at 0.001, batches of 512, random seed 42 and three epochs by default. The trainer checks validation error every quarter epoch, exports the best weights and reports test error. The optional check file contains up to 32 test vectors with signed predictions. [neural_check.gd](../turn-based-test/tests/neural_check.gd) compares native and NumPy predictions and checks a depth-two search against exhaustive minimax over the retained moves.

## Results and promotion

The shipped checkpoint was selected at epoch 0.75 on an earlier 1,338,565-position archive. Its original validation and test Brier errors were 0.114017 and 0.114380. The earlier walking-only model scored 93 wins, 57 losses and 10 draws against Traditional over 80 paired openings with depth 2 and widths 7/4. That experiment used an earlier candidate selection policy. Larger networks, extra distance measures and action histories gave mixed results across prediction and play.

| Evaluator on the consolidated archive | Validation Brier | Test Brier |
| --- | ---: | ---: |
| Shipped v1 weights | 0.127380 | 0.123990 |
| Local one-epoch training check, best checkpoint at 0.50 | 0.116768 | 0.113946 |

The consolidation preserved the shipped checkpoint. A before-and-after check reproduced all selected inputs and signed scores byte for byte on 1,199 positions. The local training check establishes that the pipeline works. Prediction error alone cannot establish playing strength. For example, on the Gate regression board, the model can miss a forced win at depth four. The full seven-turn search finds it.

Use fresh openings for paired play before replacing weights. A positive benchmark argument sets fixed depth and a negative one sets milliseconds. Omit the final model path to benchmark the shipped model. The score gives half credit to draws and timing excludes forced turns.

~~~powershell
godot --headless --path turn-based-test -s tests/neural_benchmark.gd -- 420000000 20 2 "$PWD/build/run/fixed.csv" "$PWD/build/run/candidate.tres"
python training/score.py build/run/fixed.csv
python -m unittest discover -s training -v
godot --headless --path turn-based-test -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit
~~~

Set `GODOT` to the console executable for the Python integration tests if it is outside PATH. Keep databases, datasets, benchmark output, prediction vectors and candidate weights in `build/`. Only the promoted `value_v1.tres` belongs in Git.

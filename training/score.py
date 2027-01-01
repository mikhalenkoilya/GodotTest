"""Merge neural tournament shards and report scores by paired squad seed."""
import argparse
import csv
from collections import defaultdict
from pathlib import Path


def summarize(paths, output):
    matches = {}
    for path in paths:
        with path.open(encoding="utf-8-sig", newline="") as stream:
            for raw in csv.DictReader(stream):
                row = {key: int(value) for key, value in raw.items()}
                key = row["depth_or_negative_ms"], row["seed"], row["swap"]
                if key in matches or key[2] not in (0, 1):
                    raise ValueError(f"duplicate or invalid match {key}")
                matches[key] = row
    if not matches:
        raise ValueError("no matches")
    modes = defaultdict(list)
    for (mode, seed, swap), row in sorted(matches.items()):
        if (mode, seed, 1 - swap) not in matches:
            raise ValueError(f"missing side swap at {mode}, {seed}")
        modes[mode].append(row)
    for mode, rows in modes.items():
        results = [r["neural_result"] for r in rows]
        pairs = [a + b for a, b in zip(results[::2], results[1::2])]
        print(f"Mode {mode}, {len(rows)} games, score {(1+sum(results)/len(results))/2:.2%}")
        print("W/L/D", results.count(1), results.count(-1), results.count(0))
        print("Pairs won/tied/lost", sum(p > 0 for p in pairs), pairs.count(0), sum(p < 0 for p in pairs))
        for side in ["neural", "traditional"]:
            n, us, depth = [sum(r[f"{side}_{suffix}"] for r in rows)
                            for suffix in ("searches", "us", "depth")]
            if n:
                print(f"{side}: {n} searches, {us/1000/n:.2f} ms, mean depth {depth/n:.3f}")
    if output:
        with output.open("w", newline="", encoding="utf-8") as f:
            writer = csv.DictWriter(f, fieldnames=list(next(iter(matches.values()))), lineterminator="\n")
            writer.writeheader()
            writer.writerows(matches[key] for key in sorted(matches))


if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("matches", nargs="+", type=Path)
    cli.add_argument("--out", type=Path)
    args = cli.parse_args()
    summarize(args.matches, args.out)

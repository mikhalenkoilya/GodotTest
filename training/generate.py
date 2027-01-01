"""Run headless Godot searches. Each completed decision is one SQLite transaction."""
import argparse
import base64
from contextlib import closing
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sqlite3
import subprocess
import tempfile
import threading
import time
from concurrent.futures import FIRST_EXCEPTION, ThreadPoolExecutor, wait

PROJECT = Path(__file__).resolve().parents[1] / "turn-based-test"
SCHEMA = """
CREATE TABLE IF NOT EXISTS settings (id INTEGER PRIMARY KEY CHECK(id=1), manifest TEXT);
CREATE TABLE IF NOT EXISTS turns (
    seed INTEGER, swap INTEGER, ply INTEGER, worker INTEGER, game INTEGER,
    actor INTEGER, friendly INTEGER, profile INTEGER, neural INTEGER,
    depth INTEGER, elapsed_us INTEGER, score REAL, forced INTEGER, nodes INTEGER,
    actions TEXT, features BLOB CHECK(length(features)=3400), result INTEGER,
    PRIMARY KEY (seed, swap, ply)
);
CREATE INDEX IF NOT EXISTS progress ON turns(worker,game,ply);
CREATE VIEW IF NOT EXISTS battles AS
    SELECT seed,swap,worker,game,ply+1 AS turns,result FROM turns WHERE result IS NOT NULL;
"""


def manifest(args):
    files = {}
    patterns = ["tests/neural_dataset.gd", "tests/ai_arena.gd", "tests/training_maps.gd",
                "Scripts/arena.gd", "Scripts/ai_config.gd", "Scripts/enemy_ai.gd",
                "Scripts/battle_encoder.gd", "Scripts/neural_evaluator.gd", "Scripts/battle/*.gd",
                "Scripts/class_data.gd", "data/classes/*.tres", "data/skills/*.tres", "data/effects/*.tres",
                "bin/neural_predictor.dll"]
    if args.intermediate:
        patterns.append("tests/intermediate.gd")
    for pattern in patterns:
        for path in PROJECT.glob(pattern):
            files[path.relative_to(PROJECT).as_posix()] = hashlib.sha256(path.read_bytes()).hexdigest()
    for name in args.profiles:
        if not name.startswith("res://") or not name.endswith(".tres"):
            raise ValueError("profiles must be Godot res:// paths to .tres resources")
        path = PROJECT / name[6:]
        data = path.read_bytes()
        files[name] = hashlib.sha256(data).hexdigest()
        for ref in re.findall(r'path="(res://[^"]+\.tres)"', data.decode("utf-8")):
            files[ref] = hashlib.sha256((PROJECT / ref[6:]).read_bytes()).hexdigest()
    return json.dumps(dict(encoder=1, seed=args.seed, budgets=args.budgets, depth=args.depth,
                           intermediate=args.intermediate, tier1=os.getenv("GTG_TIER1") == "1",
                           profiles=args.profiles, files=files), sort_keys=True)


def initialize(args):
    args.output.parent.mkdir(parents=True, exist_ok=True)
    signature = manifest(args)
    if not args.resume:
        try:
            args.output.touch(exist_ok=False)
        except FileExistsError:
            raise ValueError("output exists, specify --resume or choose a new database") from None
    if args.resume and not args.output.is_file():
        raise ValueError("no checkpoint to resume")
    with closing(sqlite3.connect(args.output)) as db:
        if args.resume:
            saved = db.execute("SELECT manifest FROM settings WHERE id=1").fetchone()
            if saved != (signature,):
                raise ValueError("checkpoint settings differ, use the original options or a new file")
        else:
            db.executescript(SCHEMA)
            db.execute("INSERT INTO settings VALUES (1,?)", (signature,))
            db.execute("CREATE TABLE maps (seed INTEGER PRIMARY KEY, layout TEXT NOT NULL)")
            if args.intermediate:
                db.execute("CREATE TABLE initial_states(seed INTEGER PRIMARY KEY, setup TEXT NOT NULL)")
        db.commit()
        db.execute("PRAGMA journal_mode=WAL")


def checkpoint(db, worker):
    last = db.execute("SELECT game,result FROM turns WHERE worker=? ORDER BY game DESC,ply DESC LIMIT 1",
                      (worker,)).fetchone()
    if not last or last[1] is not None:
        return (last[0] + 1 if last else 0), []
    rows = db.execute("SELECT features,actions FROM turns WHERE worker=? AND game=? ORDER BY ply",
                      (worker, last[0]))
    return last[0], [dict(features=base64.b64encode(x).decode(), actions=json.loads(a)) for x, a in rows]


def run_worker(args, worker, stop):
    db = sqlite3.connect(args.output, timeout=30)
    try:
        index, replay = checkpoint(db, worker)
        step = len(args.budgets)
        job = dict(profiles=args.profiles, seed=args.seed + worker, step=step, start=index,
                   end=2 * args.pairs, replay=replay, depth=args.depth, budget=args.budgets[worker],
                   duration_ms=round(args.seconds * 1000))
        if index >= job["end"]:
            return
        saved = db.execute("SELECT layout FROM maps WHERE seed=?",
                           (job["seed"] + index // 2 * step,)).fetchone()
        job["saved_layout"] = saved[0] if saved else ""
        if args.intermediate:
            job["intermediate"] = True
            if saved:
                job["initial"] = json.loads(db.execute("SELECT setup FROM initial_states WHERE seed=?",
                    (job["seed"] + index // 2 * step,)).fetchone()[0])
        with tempfile.TemporaryDirectory() as folder:
            spec = Path(folder) / "job.json"
            spec.write_text(json.dumps(job), encoding="utf-8")
            cmd = [args.godot, "--headless", "--log-file", str(Path(folder) / "godot.log"),
                   "--path", str(PROJECT), "-s", "tests/neural_dataset.gd", "--", "--search", str(spec)]
            print(f"Worker {worker}: budget {job['budget']} ms, game {index}, replay {len(replay)} turns",
                  flush=True)
            with subprocess.Popen(cmd, stdout=subprocess.PIPE, text=True, encoding="utf-8",
                                  errors="replace", creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0)) as proc:
                done = False
                ply = len(replay)
                try:
                    for line in proc.stdout:
                        if stop.is_set():
                            return
                        if line.strip() == "DATASET_DONE":
                            done = True
                        if not line.startswith("TURN "):
                            continue
                        row = json.loads(line[5:])
                        if (row["game"], row["ply"], row["seed"], row["swap"]) != (
                                index, ply, job["seed"] + index // 2 * step, index % 2):
                            raise ValueError("worker emitted an unexpected turn")
                        row.update(worker=worker, features=base64.b64decode(row["features"], validate=True),
                                   actions=json.dumps(row["actions"]))
                        with db:
                            if ply == 0 and index % 2:
                                first = db.execute("SELECT features FROM turns WHERE seed=? AND swap=0 AND ply=0",
                                                   (row["seed"],)).fetchone()
                                if first != (row["features"],):
                                    raise ValueError("side swap changed the initial position")
                            if ply == 0 and index % 2 == 0:
                                db.execute("INSERT INTO maps VALUES (:seed,:layout)", row)
                                if args.intermediate:
                                    db.execute("INSERT INTO initial_states VALUES (?,?)",
                                               (row["seed"], json.dumps(row["initial"])))
                            db.execute("""INSERT INTO turns VALUES
                                (:seed,:swap,:ply,:worker,:game,:actor,:friendly,:profile,:neural,
                                 :depth,:elapsed_us,:score,:forced,:nodes,:actions,:features,:result)""", row)
                        ply += 1
                        if row["result"] is not None:
                            index += 1
                            ply = 0
                    if proc.wait() or not done:
                        raise RuntimeError(f"Godot worker {worker} failed or stopped unexpectedly")
                finally:
                    if proc.poll() is None:
                        proc.terminate()
    finally:
        db.close()


def run(args):
    initialize(args)
    stop = threading.Event()
    start = time.monotonic()
    with closing(sqlite3.connect(args.output)) as db, ThreadPoolExecutor(len(args.budgets)) as pool:
        initial = db.execute("SELECT count(*) FROM turns").fetchone()[0]
        workers = [pool.submit(run_worker, args, i, stop) for i in range(len(args.budgets))]
        try:
            while True:
                finished, running = wait(workers, timeout=args.report, return_when=FIRST_EXCEPTION)
                for w in finished:
                    w.result()
                elapsed = time.monotonic() - start
                rows, battles, depth = db.execute(
                    "SELECT count(*), count(result), coalesce(avg(nullif(depth,0)),0) FROM turns").fetchone()
                print(f"{elapsed:.0f}s | {battles} complete battles | {rows} turns incl. checkpoints | "
                      f"{(rows-initial)/max(elapsed, 0.01):.2f} turns/s | mean search depth {depth:.2f}", flush=True)
                if not running:
                    break
                if shutil.disk_usage(args.output.parent).free < 128 * 1024**2:
                    raise RuntimeError("low disk space, resume after freeing space")
        finally:
            stop.set()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--godot", default="godot", help="path to the Godot executable")
    parser.add_argument("--profiles", nargs=2, default=["res://data/ai/enemy.tres", "res://data/ai/neural.tres"])
    parser.add_argument("--budgets", nargs="+", type=int, default=[1000, 2000, 0],
                        help="one worker per budget in ms, 0 fixed depth, -1 keep each profile setting")
    parser.add_argument("--depth", type=int, default=7, help="depth or adaptive cap, 0 keeps profile depths")
    parser.add_argument("--seed", type=int, default=400000000)
    parser.add_argument("--pairs", type=int, default=1000000, help="total pair limit per worker including old games")
    parser.add_argument("--seconds", type=float, default=28800, help="time limit for this invocation")
    parser.add_argument("--report", type=float, default=60, help="seconds between progress reports")
    parser.add_argument("--resume", action="store_true")
    parser.add_argument("--intermediate", action="store_true", help="randomized legal mid-battle starts")
    args = parser.parse_args()
    if not (0 <= args.depth <= 15 and 0 < args.seconds <= 2**31 and 0 < args.report <= 86400
            and args.pairs > 0 and 0 <= args.seed < args.seed + args.pairs * len(args.budgets) <= 2**32
            and all(b in (-1, 0) or 1 <= b <= 60000 for b in args.budgets)):
        parser.error("invalid duration, depth, budget, seed range or pair count")
    if not shutil.which(args.godot):
        parser.error("Godot executable missing, set --godot to its path")
    try:
        run(args)
    except KeyboardInterrupt:
        raise SystemExit("Stopped. Use --resume to continue.")
    except (OSError, sqlite3.Error, ValueError, RuntimeError) as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()

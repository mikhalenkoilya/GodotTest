"""Run with GODOT set to the engine executable; no gameplay assets are modified."""
import os
from pathlib import Path
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import unittest

from dataset import Dataset, merge, write_archive

GODOT = os.environ.get("GODOT") or shutil.which("godot")


@unittest.skipUnless(GODOT, "set GODOT to run the Godot integration test")
class SearchGeneratorTest(unittest.TestCase):
    def invoke(self, path, *extra, success=True):
        cmd = [sys.executable, str(Path(__file__).with_name("generate.py")), str(path),
               "--godot", GODOT, "--depth", "1", "--budgets", "0", "--pairs", "1",
               "--seed", "55001", "--seconds", "60", *extra]
        run = subprocess.run(cmd, capture_output=True, text=True, timeout=90)
        self.assertEqual(run.returncode == 0, success, run.stdout + run.stderr)
        return run

    def test_intermediate(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "random.db"
            self.invoke(path, "--intermediate")
            self.invoke(path, "--intermediate", "--resume")
            self.assertEqual(len(list(merge([path]))), 2)

    def test_replay_and_side_swap(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "paired games.db"
            self.invoke(path)
            self.invoke(path, success=False)
            self.invoke(path, "--resume", "--depth", "2", success=False)
            query = """SELECT seed, swap, ply, features, actions, score, depth, result
                       FROM turns ORDER BY seed,swap,ply"""
            db = sqlite3.connect(path)
            original = db.execute(query).fetchall()
            layout = db.execute("SELECT layout FROM maps WHERE seed=55001").fetchone()
            self.assertIsNotNone(layout)
            self.assertEqual(db.execute("SELECT count(*) FROM battles").fetchone()[0], 2)
            self.assertEqual(db.execute("""SELECT count(*) FROM turns WHERE
                (friendly != (swap=profile)) OR neural != profile OR
                (score IS NULL) != (depth=0) OR (neural AND abs(score)>1)""").fetchone()[0], 0)
            # Simulate interruption in the second game, after the first was committed.
            db.execute("DELETE FROM turns WHERE swap=1 AND ply>=10")
            db.commit()
            db.close()
            [(x, _, seeds, _)] = list(merge([path]))
            self.assertEqual(x.shape, (sum(r[1] == 0 for r in original), 850))
            self.assertEqual(set(seeds), {55001})
            self.invoke(path, "--resume")
            db = sqlite3.connect(path)
            try:
                self.assertEqual(db.execute("SELECT layout FROM maps WHERE seed=55001").fetchone(), layout)
                self.assertEqual(db.execute(query).fetchall(), original)
            finally:
                db.close()
            archive = path.with_suffix(".npz")
            write_archive(archive, merge([path]))
            data = Dataset(archive)
            self.assertEqual(len(data.groups), len(original))
            self.assertFalse(data.swapped.any())
            with self.assertRaisesRegex(ValueError, "seed already present"):
                list(merge([archive, path]))

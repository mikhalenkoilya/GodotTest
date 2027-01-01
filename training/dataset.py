"""Build a sparse v1 archive from completed games, keeping each seed in one split."""
import argparse
from contextlib import closing, ExitStack
from pathlib import Path
import sqlite3
import tempfile

import numpy as np

VERSION = 1
WIDTH = 850
DISTANCES = 574


def _team_swap():
    # 12 fighters x 23 fields, ten class extras and one streak per side.
    permutation = np.arange(WIDTH)
    for start, size in ((0, 276), (552, 10), (572, 1)):
        block = permutation[start:start + 2 * size]
        block[:] = block.reshape(2, size)[::-1].ravel()
    # Walking distances are stored once per unordered pair, in slot order.
    i, j = np.triu_indices(24, 1)
    a, b = np.sort([(i + 12) % 24, (j + 12) % 24], axis=0)
    permutation[DISTANCES:] = DISTANCES + a * (47 - a) // 2 + b - a - 1
    return permutation


SWAP = _team_swap()


def games(path):
    """Yield pre-turn positions with the final friendly outcome. Skip unfinished games."""
    with closing(sqlite3.connect(path.resolve().as_uri() + "?mode=ro", uri=True)) as db:
        for seed, swap, turns, result in db.execute(
                "SELECT seed,swap,turns,result FROM battles ORDER BY seed,swap"):
            records = db.execute("SELECT ply,features FROM turns WHERE seed=? AND swap=? ORDER BY ply",
                                 (seed, swap)).fetchall()
            if (not 1 <= turns <= 100 or result not in (0, 1, 2) or len(records) != turns
                    or any(p != i or len(blob) != WIDTH * 4 for i, (p, blob) in enumerate(records))):
                raise ValueError(f"{path}: invalid or incompatible game {seed}/{swap}")
            x = np.frombuffer(b"".join(blob for _, blob in records), "<f4").reshape(turns, WIDTH)
            yield x, np.full(turns, (0.5, 1, 0)[result]), np.full(turns, seed), np.arange(turns)


def write_archive(path, batches):
    """Stream sparse batches to disk so even large historical merges fit in RAM."""
    if path.exists():
        raise FileExistsError(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    types = dict(counts="<u2", cols="<u2", values="<f4", groups="<u4", plies="<u2", y="<f4", swapped="?")
    total = 0
    with tempfile.TemporaryDirectory(dir=path.parent) as tmp, ExitStack() as stack:
        def append(x, y, groups, plies, swapped):
            r, c = np.nonzero(x)
            data = dict(counts=np.bincount(r, minlength=len(x)), cols=c, values=x[r, c],
                        groups=groups, plies=plies, y=y, swapped=np.full(len(x), swapped))
            for name, array in data.items():
                streams[name].write(array.astype(types[name], copy=False).tobytes())

        with ExitStack() as files:
            streams = {k: files.enter_context((Path(tmp) / k).open("wb")) for k in types}
            for x, y, groups, plies in batches:
                if (x.shape != (len(y), WIDTH) or y.shape != groups.shape or y.shape != plies.shape
                        or y.ndim != 1 or not np.isfinite(x).all() or not x.any(axis=1).all() or not ((y >= 0) & (y <= 1)).all()
                        or not ((groups >= 0) & (groups < 2**32)).all()
                        or not ((plies >= 0) & (plies < 2**16)).all()):
                    raise ValueError("Invalid v1 training batch")
                append(x, y, groups, plies, False)
                # Reflections leave every v1 input invariant. Of the eight
                # geometric/team transforms only two produce distinct views.
                train = groups % 10 >= 2
                if train.any():
                    append(x[train][:, SWAP], 1 - y[train], groups[train], plies[train], True)
                total += len(x)
        if not total:
            raise ValueError("No completed games")
        arrays = {}
        for key, dtype in types.items():
            data = np.memmap(Path(tmp) / key, dtype=dtype, mode="r")
            stack.callback(data._mmap.close)
            arrays[key] = data
        ptr = np.r_[0, arrays.pop("counts").cumsum(dtype=np.int64)]
        arrays["y"] = arrays["y"][:, None]
        # Publish only complete output. Link creation also refuses to overwrite a source.
        result = Path(tmp) / "dataset.npz"
        np.savez_compressed(result, version=VERSION, width=WIDTH, ptr=ptr, **arrays)
        path.hardlink_to(result)
        print(f"{total:,} original positions, {len(ptr)-1:,} including training augmentation")


class Dataset:
    def __init__(self, path):
        with np.load(path, allow_pickle=False) as data:
            if int(data.get("version", -1)) != VERSION or int(data.get("width", -1)) != WIDTH:
                raise ValueError("Expected a v1 dataset")
            self.ptr, self.cols, self.values = (data[k] for k in ("ptr", "cols", "values"))
            self.groups, self.plies, self.y, self.swapped = (data[k] for k in ("groups", "plies", "y", "swapped"))
        n = len(self.groups)
        if (not n or self.ptr.shape != (n + 1,) or self.ptr[0] != 0 or self.ptr[-1] != len(self.cols)
                or (np.diff(self.ptr) <= 0).any() or self.cols.shape != self.values.shape
                or self.cols.min() < 0 or self.cols.max() >= WIDTH or not np.isfinite(self.values).all()
                or self.groups.shape != (n,) or self.plies.shape != (n,) or self.y.shape != (n, 1) or self.swapped.shape != (n,)
                or not ((self.y >= 0) & (self.y <= 1)).all() or self.swapped[self.groups % 10 < 2].any()):
            raise ValueError("Invalid sparse rows or augmented holdout")

    def __getitem__(self, ids):
        starts = self.ptr[ids]
        counts = self.ptr[ids + 1] - starts
        row = np.repeat(np.arange(len(ids)), counts)
        pos = np.arange(len(row)) + (starts - counts.cumsum() + counts)[row]
        x = np.zeros((len(ids), WIDTH), np.float32)
        x[row, self.cols[pos]] = self.values[pos]
        return x

    def originals(self):
        for start in range(0, len(self.groups), 4096):
            ids = start + np.flatnonzero(~self.swapped[start:start + 4096])
            yield self[ids], self.y[ids, 0], self.groups[ids], self.plies[ids]


def merge(paths):
    seen = set()
    for path in paths:
        current = set()
        source = Dataset(path).originals() if path.suffix == ".npz" else games(path)
        for batch in source:
            seeds = set(batch[2].tolist())
            if seen & seeds:
                raise ValueError(f"{path}: seed already present in another input")
            current.update(seeds)
            yield batch
        seen.update(current)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("sources", type=Path, nargs="+")
    cli.add_argument("--out", type=Path, required=True)
    args = cli.parse_args()
    write_archive(args.out, merge(args.sources))

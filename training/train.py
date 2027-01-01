"""Fit a v1 position evaluator on CPU and export a Godot resource."""
import argparse
import os
from pathlib import Path

os.environ.setdefault("OPENBLAS_NUM_THREADS", "1")
import numpy as np
if __package__:
    from .dataset import Dataset, VERSION, WIDTH
else:
    from dataset import Dataset, VERSION, WIDTH


def sigmoid(z):
    return 1 / (1 + np.exp(-np.clip(z, -40, 40)))


def forward(x, params):
    w1, b1, w2, b2, w3, b3 = params
    a = np.maximum(0, x @ w1 + b1)
    b = np.maximum(0, a @ w2 + b2)
    return a, b, sigmoid(b @ w3 + b3)


def gradients(x, y, params):
    a, b, p = forward(x, params)
    # Binary cross-entropy, including soft 0.5 labels for draws.
    dz = (p - y) / len(x)
    db = (dz @ params[4].T) * (b > 0)
    da = (db @ params[2].T) * (a > 0)
    return x.T @ da, da.sum(0), a.T @ db, db.sum(0), b.T @ dz, dz.sum(0)


def brier(p, y):
    return float(np.mean((p - y) ** 2))


def predict(data, ids, params):
    # Avoid expanding a full validation or test split into a dense matrix.
    return np.vstack([forward(data[ids[i:i+4096]], params)[2] for i in range(0, len(ids), 4096)])


def train(data, epochs):
    rng = np.random.default_rng(42)
    test = np.flatnonzero(data.groups % 10 == 0)
    valid = np.flatnonzero(data.groups % 10 == 1)
    ids = np.flatnonzero(data.groups % 10 >= 2)
    if not (len(test) and len(valid) and len(ids)):
        raise ValueError("Need train, validation and test seeds. Try ten consecutive seeds.")
    print(f"{len(ids)} train, {len(valid)} validation, {len(test)} test")
    params = []
    for n, m in [(WIDTH, 64), (64, 32), (32, 1)]:
        params.extend([rng.normal(0, (2/n)**0.5, (n, m)).astype("f"), np.zeros(m, "f")])
    first = [np.zeros_like(p) for p in params]
    second = [np.zeros_like(p) for p in params]
    step, best_loss, best = 0, float("inf"), None
    for epoch in range(epochs):
        rng.shuffle(ids)
        for start in range(0, len(ids), 512):
            idx = ids[start:start+512]
            step += 1
            for p, g, m, v in zip(params, gradients(data[idx], data.y[idx], params), first, second):
                # Adam, with bias correction.
                m *= 0.9
                m += 0.1 * g
                v *= 0.999
                v += 0.001 * g * g
                p -= 0.001 * (m / (1-0.9**step)) / (np.sqrt(v / (1-0.999**step)) + 1e-8)
            end = start + len(idx)
            if 4 * end // len(ids) > 4 * start // len(ids):
                progress = epoch + end / len(ids)
                loss = brier(predict(data, valid, params), data.y[valid])
                print(f"epoch {progress:.3f} validation Brier {loss:.6f}", flush=True)
                if loss < best_loss:
                    best_loss, best_epoch = loss, progress
                    best = [p.copy() for p in params]
    if best is None:
        raise ValueError("no finite validation score")
    pred = predict(data, test, best)
    print(f"best epoch {best_epoch:.3f}, test Brier {brier(pred, data.y[test]):.6f}")
    sample = np.linspace(0, len(test)-1, min(len(test), 32), dtype=int)
    return best, data[test[sample]], pred[sample]


def export(path, params):
    # Plain Godot Resource, input-major matrices. No Python dependency in game.
    lines = ['[gd_resource type="Resource" script_class="NeuralEvaluator" load_steps=2 format=3]',
             '[ext_resource type="Script" path="res://Scripts/neural_evaluator.gd" id="1"]',
             '[resource]', 'script = ExtResource("1")', f'version = {VERSION}']
    for name, p in zip(("w1", "b1", "w2", "b2", "w3", "b3"), params):
        if not np.isfinite(p).all():
            raise ValueError("nonfinite weights")
        values = ", ".join(format(v, ".9g") for v in p.ravel())
        lines.append(f"{name} = PackedFloat32Array({values})")
    with path.open("x", encoding="ascii") as output:
        output.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("data", type=Path)
    cli.add_argument("--epochs", type=int, default=3)
    cli.add_argument("--out", type=Path, required=True)
    cli.add_argument("--check", type=Path, help="write cross-runtime test vectors")
    args = cli.parse_args()
    if args.epochs < 1:
        cli.error("epochs must be positive")
    if args.out.exists() or (args.check and args.check.exists()):
        cli.error("choose new output files")
    weights, samples, values = train(Dataset(args.data), args.epochs)
    export(args.out, weights)
    if args.check:
        with args.check.open("xb") as file:
            np.hstack((samples, 2 * values - 1)).astype("<f4").tofile(file)

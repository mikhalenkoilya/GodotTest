import tempfile
import unittest
from pathlib import Path

import numpy as np

from dataset import Dataset, SWAP, WIDTH, merge, write_archive
from train import export, train


class DatasetTest(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "games.npz"
        x = np.arange(10 * WIDTH, dtype=np.float32).reshape(10, WIDTH) / 10000
        self.batch = x, np.linspace(0, 1, 10), np.arange(10), np.zeros(10, int)

    def test_swap_maps_fighters_extras_streaks_and_pairs(self):
        np.testing.assert_array_equal(SWAP[SWAP], np.arange(WIDTH))
        self.assertEqual(SWAP[23], 13 * 23)
        self.assertEqual(SWAP[553], 563)
        self.assertEqual(SWAP[572], 573)
        pairs = list(zip(*np.triu_indices(24, 1)))
        for k, (i, j) in enumerate(pairs):
            swapped = tuple(sorted(((i + 12) % 24, (j + 12) % 24)))
            self.assertEqual(SWAP[574 + k], 574 + pairs.index(swapped))

    def test_augmentation_is_train_only_and_merging_is_idempotent(self):
        write_archive(self.path, [self.batch])
        for path in (self.path, self.path.with_name("merged.npz")):
            if path != self.path:
                write_archive(path, merge([self.path]))
            data = Dataset(path)
            x, y, groups, _ = self.batch
            np.testing.assert_array_equal(data.groups, np.r_[groups, groups[2:]])
            np.testing.assert_array_equal(data.swapped, np.arange(18) >= 10)
            np.testing.assert_array_equal(data[np.arange(18)], np.vstack((x, x[2:, SWAP])))
            np.testing.assert_allclose(data.y[:, 0], np.r_[y, 1-y[2:]], atol=1e-7)
        with self.assertRaises(FileExistsError):
            write_archive(self.path, [self.batch])
        with self.assertRaisesRegex(ValueError, "seed already present"):
            list(merge([self.path, self.path]))

    def test_rejects_bad_rows(self):
        self.batch[0][0, 0] = np.nan
        with self.assertRaises(ValueError):
            write_archive(self.path, [self.batch])
        self.assertFalse(self.path.exists())

    def test_training_exports_only_v1(self):
        write_archive(self.path, [self.batch])
        params, x, predictions = train(Dataset(self.path), 1)
        self.assertEqual(x.shape, (1, 850))
        self.assertEqual(predictions.shape, (1, 1))
        self.assertEqual(params[0].shape, (850, 64))
        self.assertEqual(params[2].shape, (64, 32))
        model = self.path.with_suffix(".tres")
        export(model, params)
        self.assertIn("version = 1\n", model.read_text())
        with self.assertRaises(FileExistsError):
            export(model, params)

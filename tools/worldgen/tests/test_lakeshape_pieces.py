"""The largest connected piece of a mask, against a plain flood fill."""
import unittest

import numpy as np

from tools.worldgen import lakeshape


def flood(m):
    """Cell by cell: slow, but plainly right."""
    seen, best = np.zeros(m.shape, dtype=bool), []
    for j, i in zip(*np.nonzero(m)):
        if seen[j, i]:
            continue
        seen[j, i], todo, piece = True, [(j, i)], []
        while todo:
            q, p = todo.pop()
            piece.append((q, p))
            for v, u in ((q + 1, p), (q - 1, p), (q, p + 1), (q, p - 1)):
                if 0 <= v < m.shape[0] and 0 <= u < m.shape[1] and m[v, u] and not seen[v, u]:
                    seen[v, u] = True
                    todo.append((v, u))
        if len(piece) > len(best):
            best = piece
    out = np.zeros(m.shape, dtype=bool)
    if best:
        out[tuple(np.array(best).T)] = True
    return out


class PieceTest(unittest.TestCase):
    def test_same_as_a_flood_fill(self):
        rng = np.random.default_rng(5)
        for share in (0.2, 0.45, 0.6, 0.75, 0.95):
            for shape in ((1, 9), (9, 1), (23, 31), (40, 17)):
                for _ in range(12):
                    m = rng.random(shape) < share
                    self.assertTrue((lakeshape._piece(m) == flood(m)).all(), (share, shape))

    def test_empty_full_and_spiral(self):
        for m in (np.zeros((4, 5), dtype=bool), np.ones((4, 5), dtype=bool)):
            self.assertTrue((lakeshape._piece(m) == m).all())
        spiral = np.array([[1, 1, 1, 1, 1], [0, 0, 0, 0, 1], [1, 1, 1, 0, 1], [1, 0, 0, 0, 1], [1, 1, 1, 1, 1]], dtype=bool)
        self.assertTrue((lakeshape._piece(spiral) == spiral).all())

    def test_equal_pieces_give_the_first(self):
        m = np.array([[0, 1, 0, 1], [0, 1, 0, 1]], dtype=bool)
        self.assertEqual(lakeshape._piece(m)[0].tolist(), [False, True, False, False])


if __name__ == "__main__":
    unittest.main()

"""The builder of large stone buildings: closed, deterministic, light far away."""
import json
import math
import struct
import unittest

import numpy as np

from tools.assetgen import stonework


def model(*parts, seed=1):
    return {"name": "m", "seed": seed, "max_tris": 100000, "parts": list(parts)}


def triangles(shell):
    p = np.asarray(shell.pos)
    return p[np.asarray(shell.idx).reshape(-1, 3)]


def hits(shell, start, way):
    """How far a ray goes before each face it meets."""
    a, b, c = np.moveaxis(triangles(shell), 1, 0)
    start, way = np.asarray(start, dtype=float), np.asarray(way, dtype=float)
    e1, e2 = b - a, c - a
    h = np.cross(way, e2)
    det = np.einsum("ij,ij->i", e1, h)
    ok = np.abs(det) > 1e-9
    inv = np.where(ok, 1.0 / np.where(ok, det, 1.0), 0.0)
    s = start - a
    u = np.einsum("ij,ij->i", s, h) * inv
    q = np.cross(s, e1)
    v = (q @ way) * inv
    t = np.einsum("ij,ij->i", e2, q) * inv
    return np.sort(t[ok & (u >= -1e-9) & (v >= -1e-9) & (u + v <= 1 + 1e-9) & (t > 1e-6)])


CURTAIN = {"kind": "curtain", "from": [-20, 0], "to": [20, 0], "y0": -5, "y1": 20, "buttress_m": 12}
TOWER = {"kind": "tower", "at": [0, 0], "r_m": 8, "y0": 0, "y1": 30, "head_m": 4, "roof_m": 12, "windows": [[8, "lancet", 9]]}
HALL = {"kind": "block", "at": [0, 0], "size_m": [30, 12], "y0": 0, "eave": 14, "front": [[2, "pair", 5]], "steps": 5}
KEEP = {"kind": "keep", "at": [0, 0], "side_m": 20, "y0": 0, "y1": 40, "turrets": {"r_m": 2, "up_m": 6, "down_m": 8, "roof_m": 8}}
GATE = {"kind": "gate", "from": [-12, 0], "to": [12, 0], "y0": -4, "y1": 24, "sill": 0, "wide_m": 8, "high_m": 12}
BRIDGE = {"kind": "bridge", "length_m": 60, "wide_m": 6, "deck": 12, "ends": 9, "foot": -4, "arches": [[15, 9, 0], [45, 9, 0]]}
SLABS = {"kind": "slabs", "at": [[0, 0, 0, 10, "round"], [3, 0, 0, 0, "cross"], [6, 0, 0, 0, "table"], [9, 0, 0, 0, "broken"]]}


class Stonework(unittest.TestCase):
    def test_every_part_is_built_near_and_far(self):
        for part in (CURTAIN, TOWER, HALL, KEEP, GATE, BRIDGE):
            near = stonework.build(model(part))["all"]
            far = stonework.build(model(part), False)["all"]
            self.assertTrue(np.isfinite(np.asarray(near.pos)).all(), part["kind"])
            self.assertLess(far.triangles(), near.triangles() * 0.7, part["kind"])
            lengths = np.linalg.norm(np.asarray(near.nrm), axis=1)
            np.testing.assert_allclose(lengths, 1.0, atol=1e-6, err_msg=part["kind"])
        self.assertGreater(stonework.build(model(SLABS))["all"].triangles(), 40)

    def test_faces_look_outwards(self):
        shell = stonework.build(model(dict(TOWER, windows=[])))["all"]
        t = triangles(shell)
        n = np.cross(t[:, 1] - t[:, 0], t[:, 2] - t[:, 0])
        mid = t.mean(axis=1)
        wall = (mid[:, 1] < 25) & (np.hypot(mid[:, 0], mid[:, 2]) > 7.5)
        self.assertTrue((np.einsum("ij,ij->i", n[wall][:, [0, 2]], mid[wall][:, [0, 2]]) > 0).all())

    def test_nobody_gets_through_a_wall_or_a_gate(self):
        for part in (dict(CURTAIN, worn_m=5), GATE):
            for near in (True, False):
                shell = stonework.build(model(part), near)["all"]
                for x in np.arange(-11.5, 11.6, 0.5):
                    for y in (0.3, 1.5, 5.0, 11.0):
                        self.assertGreater(len(hits(shell, (x, y, 40), (0, 0, -1))), 0, (part["kind"], near, x, y))

    def test_one_can_walk_and_look_under_a_bridge(self):
        for near in (True, False):
            shell = stonework.build(model(BRIDGE), near)["all"]
            self.assertEqual(len(hits(shell, (-15, 3, 40), (0, 0, -1))), 0)
            self.assertGreater(len(hits(shell, (0, 3, 40), (0, 0, -1))), 0)
            for x in np.arange(-29.5, 30, 1.0):
                down = hits(shell, (x, 40, 0.1), (0, -1, 0))
                self.assertGreater(len(down), 0)
                self.assertTrue(8.5 < 40 - down[0] < 12.5, x)

    def test_openings_have_a_back(self):
        shell = stonework.build(model(HALL))["all"]
        kinds = {round(c[0], 2) for c in shell.col}
        self.assertIn(stonework.KINDS["dark"], kinds)
        self.assertIn(stonework.KINDS["slate"], kinds)

    def test_same_seed_same_file_and_groups_are_meshes(self):
        spec = model(dict(CURTAIN, group="a"), dict(TOWER, group="b"))
        one, two = (stonework.glb_bytes(stonework.build(spec)) for _ in range(2))
        self.assertEqual(one, two)
        size = struct.unpack("<I", one[12:16])[0]
        head = json.loads(one[20 : 20 + size])
        self.assertEqual([m["name"] for m in head["meshes"]], ["a", "b"])
        self.assertEqual(len(stonework.build(spec, False)), 1)

    def test_arches_meet_in_the_middle(self):
        for apex in (3.0, 8.0):
            line = stonework.arch_line(0.0, 8.0, 0.0, apex, 5)
            self.assertAlmostEqual(line[0][1], 0.0)
            self.assertAlmostEqual(max(y for _, y in line), apex, places=6)
            self.assertAlmostEqual(line[len(line) // 2][0], 4.0)
            self.assertTrue(all(math.isfinite(v) for p in line for v in p))


if __name__ == "__main__":
    unittest.main()

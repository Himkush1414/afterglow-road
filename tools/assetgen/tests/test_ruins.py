"""Ruined houses: whole walls, holes where openings are, sound files."""
import json
import os
import struct
import tempfile
import unittest

import numpy as np

from tools.assetgen import glb, ruins

SPECS = [
    {"name": "house", "kind": "farmhouse", "variants": 1, "seed": 1, "size_m": [10.5, 7.5], "eave_m": 4.9, "pitch_deg": 43, "thick_m": 0.55, "falls_from": 0.5, "fall_over_m": 2.6, "low_m": 1.5, "stones": 30, "max_tris": 26000},
    {"name": "barn", "kind": "barn", "variants": 1, "seed": 2, "size_m": [15, 8.5], "eave_m": 3.7, "pitch_deg": 45, "foot_m": 0.85, "falls_from": 0.58, "lean": 0.05, "gaps": 0.14, "planks": 10, "stones": 10, "max_tris": 26000},
    {"name": "wall", "kind": "drystone", "variants": 2, "seed": 3, "size_m": [7, 1.05], "thick_m": 0.55, "stones": 12, "max_tris": 4000},
    {"name": "well", "kind": "well", "variants": 1, "seed": 4, "size_m": [1.7, 0.85], "max_tris": 3000},
]


def hits(mesh, start, go):
    """How many faces a ray from start along go meets, and the first distance."""
    p = np.asarray(mesh.pos)[np.asarray(mesh.idx).reshape(-1, 3)]
    a, e1, e2 = p[:, 0], p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]
    go = np.asarray(go, dtype=float)
    h = np.cross(go, e2)
    det = np.einsum("ij,ij->i", e1, h)
    ok = np.abs(det) > 1e-12
    inv = np.where(ok, 1.0 / np.where(ok, det, 1.0), 0.0)
    s = np.asarray(start, dtype=float) - a
    u = np.einsum("ij,ij->i", s, h) * inv
    q = np.cross(s, e1)
    v = (q @ go) * inv
    t = np.einsum("ij,ij->i", e2, q) * inv
    ok &= (u >= 0) & (v >= 0) & (u + v <= 1) & (t > 0)
    return int(ok.sum()), float(t[ok].min()) if ok.any() else None


class RuinTest(unittest.TestCase):
    def test_same_preset_same_bytes(self):
        for spec in SPECS:
            a, b = (ruins.glb_bytes(ruins.build(spec, 1), 0.2) for _ in range(2))
            self.assertEqual(a, b, spec["name"])

    def test_faces_look_away_from_the_stone(self):
        m = ruins.Mesh()
        ruins.wall(m, ruins.random.Random(1), (0.0, 0.0), (6.0, 0.0), 0.5, lambda u: 2.0, [(2.0, 3.0, 0.0, 1.5)])
        self.assertLess(hits(m, [1.0, 1.0, 5.0], [0.0, 0.0, -1.0])[1], 4.85, "its outside is at +z")
        self.assertEqual(hits(m, [2.5, 0.8, 5.0], [0.0, 0.0, -1.0])[0], 0, "the opening is open")
        self.assertEqual(hits(m, [2.5, 1.85, 5.0], [0.0, 0.0, -1.0])[0], 2, "and has a wall above it")
        for p, n in zip(m.pos, m.nrm):
            if abs(n[2]) > 0.9 and 0.3 < p[0] < 1.7:
                self.assertGreater(p[2] * n[2], 0.15)

    def test_triangles_and_normals_agree(self):
        for spec in SPECS:
            m = ruins.build(spec, 1)
            t = np.asarray(m.idx).reshape(-1, 3)
            p, n = np.asarray(m.pos)[t], np.asarray(m.nrm)[t[:, 0]]
            face = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])  # they turn clockwise
            self.assertLess(np.einsum("ij,ij->i", face, n).max(), 1e-6, spec["name"])
            self.assertLessEqual(m.triangles(), spec["max_tris"])

    def test_the_door_leads_into_the_house(self):
        m = ruins.build(SPECS[0], 1)
        door = -10.5 / 2.0 + 10.5 * 0.42 + 0.55
        for x in (door - 0.35, door, door + 0.35):
            for y in (0.4, 1.7):
                n, first = hits(m, [x, y, 6.0], [0.0, 0.0, -1.0])
                self.assertTrue(n == 0 or first > 6.0 - 3.75 + 0.6, (x, y, first))

    def test_files_are_read_back(self):
        with tempfile.TemporaryDirectory() as d:
            preset = os.path.join(d, "ruins.json")
            with open(preset, "w", encoding="utf-8") as f:
                json.dump({"category": "rock", "meshes": SPECS}, f)
            ruins.main(["--preset", preset, "--out", d])
            made = sorted(n for n in os.listdir(d) if n.endswith(".glb"))
            self.assertEqual(made, ["rock_barn_1.glb", "rock_house_1.glb", "rock_wall_1.glb", "rock_wall_2.glb", "rock_well_1.glb"])
            for n in made:
                path = os.path.join(d, n)
                with open(path, "rb") as f:
                    head = f.read(12)
                self.assertEqual(struct.unpack("<I", head[8:])[0], os.path.getsize(path))
                self.assertEqual(list(glb.node_names(path)), ["ruin"])

    def test_too_many_triangles_stop_the_run(self):
        with tempfile.TemporaryDirectory() as d:
            preset = os.path.join(d, "ruins.json")
            with open(preset, "w", encoding="utf-8") as f:
                json.dump({"category": "rock", "meshes": [dict(SPECS[3], max_tris=10)]}, f)
            with self.assertRaises(SystemExit):
                ruins.main(["--preset", preset, "--out", d])

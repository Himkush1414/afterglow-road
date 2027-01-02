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


def first_faces_look_back(shell, start, ways):
    """Whether each ray meets the outside of a face before the inside of one."""
    p = triangles(shell)
    n = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0])
    out = []
    for way in ways:
        way = np.asarray(way, dtype=float)
        front = np.einsum("ij,j->i", n, way) < 0
        best = [np.inf, np.inf]
        for i, side in enumerate((front, ~front)):
            part = stonework.Shell(True)
            part.pos, part.idx = p[side].reshape(-1, 3), np.arange(side.sum() * 3)
            far = hits(part, start, way)
            best[i] = far[0] if len(far) else np.inf
        out.append(best[0] <= best[1] + 1e-6)
    return out


CURTAIN = {"kind": "curtain", "from": [-20, 0], "to": [20, 0], "y0": -5, "y1": 20, "buttress_m": 12}
TOWER = {"kind": "tower", "at": [0, 0], "r_m": 8, "y0": 0, "y1": 30, "head_m": 4, "roof_m": 12, "windows": [[8, "lancet", 9]]}
HALL = {"kind": "block", "at": [0, 0], "size_m": [30, 12], "y0": 0, "eave": 14, "front": [[2, "pair", 5]], "steps": 5}
KEEP = {"kind": "keep", "at": [0, 0], "side_m": 20, "y0": 0, "y1": 40, "turrets": {"r_m": 2, "up_m": 6, "down_m": 8, "roof_m": 8}}
GATE = {"kind": "gate", "from": [-12, 0], "to": [12, 0], "y0": -4, "y1": 24, "sill": 0, "wide_m": 8, "high_m": 12}
BRIDGE = {"kind": "bridge", "length_m": 60, "wide_m": 6, "deck": 12, "ends": 9, "foot": -4, "arches": [[15, 9, 0], [45, 9, 0]]}
SLABS = {"kind": "slabs", "at": [[0, 0, 0, 10, "round"], [3, 0, 0, 0, "cross"], [6, 0, 0, 0, "table"], [9, 0, 0, 0, "broken"]]}

ARCADE = {"kind": "arcade", "from": [-20, 0], "to": [20, 0], "y0": 0, "high_m": 6, "lean_m": 2.5}
STAIR = {"kind": "stair", "from": [0, 20], "to": [0, -10], "y0": 0, "y1": 12, "wide_m": 8, "foot": -2, "landings": 2}
TURRET = {"kind": "turret", "at": [0, 0], "r_m": 2.5, "y0": 10, "y1": 18, "roof_m": 7}
FALLEN = {"kind": "fallen", "at": [0, 0], "r_m": 6, "count": 40, "y": 0}


class Stonework(unittest.TestCase):
    def test_every_part_is_built_near_and_far(self):
        for part in (CURTAIN, TOWER, HALL, KEEP, GATE, BRIDGE, ARCADE, STAIR, TURRET, FALLEN, dict(HALL, flyers={"every_m": 7, "out_m": 8})):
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

    def test_nobody_squeezes_between_the_bars_of_a_gate(self):
        part = {"kind": "gate", "from": [-20, 0], "to": [20, 0], "y0": -3, "y1": 40, "sill": 0, "wide_m": 17, "high_m": 28, "deep_m": 8, "orders": 3, "shield_m": 8}
        shell = stonework.build(model(part))["all"]
        # at the height of a chest, straight in at every 5 cm: the bars stand
        # nearer than the doors behind them, and never far apart
        near = [x for x in np.arange(-8.4, 8.4, 0.05) if hits(shell, [x, 1.2, 9.0], [0, 0, -1])[0] < 15.0]
        self.assertLess(np.diff([-8.5, *near, 8.5]).max(), 0.55)
        ways = [[x * 0.02, 0.05, -1] for x in range(-12, 13)]
        self.assertTrue(all(first_faces_look_back(shell, [0, 1.2, 30.0], ways)))

    def test_nobody_has_room_between_the_bars_and_the_doors(self):
        part = {"kind": "gate", "from": [-20, 0], "to": [20, 0], "y0": -3, "y1": 40, "sill": 0, "wide_m": 17, "high_m": 28, "deep_m": 8}
        shell = stonework.build(model(part))["all"]
        ahead = [hits(shell, [x, 1.2, 9.0], [0, 0, -1])[0] for x in np.arange(-8.0, 8.0, 0.05)]
        self.assertLess(max(ahead) - min(ahead), 0.6)

    def test_a_wide_window_over_a_narrow_one_leaves_no_gap(self):
        shell = stonework.Shell(True)
        holes = [{"u0": 9.4, "u1": 10.6, "y0": 3, "spring": 5, "y1": 6, "deep": 0.6, "back": "dark", "frame": 0.2},
                 {"u0": 8.6, "u1": 11.4, "y0": 9, "spring": 11, "y1": 12.5, "deep": 0.6, "back": "dark", "frame": 0.2}]
        stonework.skin(shell, stonework.Flat([-10, 0], [10, 0], lambda _: 0.0), 0, 16, holes)
        for x in np.arange(-3.0, 3.0, 0.11):
            for y in np.arange(2.0, 14.0, 0.23):
                self.assertTrue(np.isfinite(hits(shell, [x, y, 9.0], [0, 0, -1])[0]), (x, y))

    def test_the_rail_of_a_bridge_is_seen_from_its_deck(self):
        part = {"kind": "bridge", "length_m": 60, "wide_m": 12, "deck": 9, "ends": 6, "foot": -2, "arches": [[30, 12, 1]]}
        shell = stonework.build(model(part))["all"]
        ways = [[0.1 * k, -0.08, side] for k in range(-5, 6) for side in (-1, 1)]
        self.assertTrue(all(first_faces_look_back(shell, [0, 10.6, 0], ways)))

    def test_a_bridge_can_be_broken_at_its_edge_and_still_be_crossed(self):
        part = {"kind": "bridge", "length_m": 60, "wide_m": 12, "deck": 9, "ends": 6, "foot": -2, "arches": [[15, 9, 1], [45, 9, 1]],
                "bites": [[30, 1, 4, 3]], "rail_gone": [[10, 20, -1]]}
        for near in (True, False):
            shell = stonework.build(model(part), near)["all"]
            down = lambda x, z, shell=shell: 20 - hits(shell, [x, 20, z], [0, -1, 0])[0]  # noqa: E731
            whole = down(0, 0)
            self.assertAlmostEqual(whole, 9, delta=0.1)
            self.assertLess(down(0.1, 5.0), whole - 1.0)  # torn out on this side
            self.assertGreater(down(0.1, -5.0), whole - 0.1)  # not on the other
            self.assertTrue(all(first_faces_look_back(shell, [x, 20, z], [[0.01, -1, 0.01]])[0] for x in np.arange(-4, 4, 0.37) for z in (2.3, 3.4, 4.6, 5.8)))
        self.assertLess(down(-15.0, -5.7), 9.1)  # no rail here

    def test_one_can_walk_and_look_under_a_bridge(self):
        for near in (True, False):
            shell = stonework.build(model(BRIDGE), near)["all"]
            self.assertEqual(len(hits(shell, (-15, 3, 40), (0, 0, -1))), 0)
            self.assertGreater(len(hits(shell, (0, 3, 40), (0, 0, -1))), 0)
            for x in np.arange(-29.5, 30, 1.0):
                down = hits(shell, (x, 40, 0.1), (0, -1, 0))
                self.assertGreater(len(down), 0)
                self.assertTrue(8.5 < 40 - down[0] < 12.5, x)

    def test_a_stair_climbs_step_by_step_and_has_no_gaps(self):
        shell = stonework.build(model(STAIR))["all"]
        tops = [40 - hits(shell, (0.3, 40, z), (0, -1, 0))[0] for z in np.arange(19.9, -9.95, -0.05)]
        self.assertAlmostEqual(tops[-1], 12.0, places=5)
        climb = np.diff(tops)
        self.assertTrue((climb >= -1e-6).all())
        self.assertLess(climb.max(), 0.4)
        for y in (-1.0, 1.0):
            self.assertGreater(len(hits(shell, (30, y, -5), (-1, 0, 0))), 1, "its sides are walls")

    def test_one_can_look_through_an_arcade(self):
        shell = stonework.build(model(ARCADE))["all"]
        bay = 40 / 9
        self.assertEqual(len(hits(shell, (bay * 0.5 - 20, 1.5, 40), (0, 0, -1))), 0)
        self.assertGreater(len(hits(shell, (bay - 20, 1.5, 40), (0, 0, -1))), 0)

    def test_the_new_parts_show_their_outside(self):
        for part, high in ((STAIR, 14), (TURRET, 26), (FALLEN, 2), (dict(HALL, flyers={"every_m": 7, "out_m": 8}), 18), (dict(ARCADE, lean_m=0), 7)):
            shell = stonework.build(model(part))["all"]
            for at in ((18, 9, 40), (-25, 30, 30), (3, 22, 45)):
                ways = [np.array([x, y, z]) - at for x in (-14, -6, -1, 2, 7, 13) for y in np.linspace(0.4, high, 6) for z in (-0.1, 4, 9)]
                seen = first_faces_look_back(shell, at, ways)
                self.assertTrue(all(seen), (part["kind"], at, [np.round(w + at, 1).tolist() for w, ok in zip(ways, seen) if not ok][:4]))

    def test_a_part_can_be_moved_and_turned(self):
        there = {"at": [100, 50], "y": 7, "turn_deg": 90}
        one = stonework.build(model(HALL))["all"]
        two = stonework.build(model(dict(TOWER, group="b"), dict(HALL, place=there), seed=1))["all"]
        p, q = np.asarray(one.pos), np.asarray(two.pos)
        self.assertEqual(p.shape, q.shape)
        self.assertAlmostEqual(q[:, 0].max() - q[:, 0].min(), p[:, 2].max() - p[:, 2].min(), delta=0.01)
        np.testing.assert_allclose((q.max(0) + q.min(0))[1] / 2 - (p.max(0) + p.min(0))[1] / 2, 7, atol=0.01)
        self.assertLess(abs((q[:, 0].max() + q[:, 0].min()) / 2 - 100), 1.0)

    def test_openings_have_a_back(self):
        shell = stonework.build(model(HALL))["all"]
        kinds = {round(c[0], 2) for c in shell.col}
        self.assertIn(stonework.KINDS["dark"], kinds)
        self.assertIn(stonework.KINDS["slate"], kinds)

    def test_no_hole_is_seen_at_windows_gables_and_chimneys(self):
        whole = dict(HALL, chimneys=2, back=[[2, "lancet", 5]], ends=[[2, "square", 4]], dormers_m=8)
        for part in (whole, dict(whole, roof="hip"), dict(TOWER, dormers=3)):
            shell = stonework.build(model(part))["all"]
            # the underside of an eave is slate seen from behind, and may be
            face = np.asarray(shell.idx).reshape(-1, 3)
            slate = np.asarray(shell.col)[face[:, 0], 0] == stonework.KINDS["slate"]
            shell.idx = np.concatenate([face, face[slate][:, ::-1]]).ravel()
            for at in ((22, 9, 40), (-25, 30, 30), (40, 12, -8), (-8, 16, -45)):
                ways = [np.array([x, y, z]) - at for x in range(-14, 15, 4) for y in (1, 3.2, 6, 11, 17, 21) for z in (-5, 0.3, 5)]
                self.assertTrue(all(first_faces_look_back(shell, at, ways)), (part.get("roof"), at))

    def test_a_bridge_can_join_a_low_and_a_high_bank(self):
        shell = stonework.build(model(dict(BRIDGE, ends=[6, 12], deck=11)))["all"]
        for x, y in ((-29.9, 6), (0.0, 11), (29.9, 12)):
            self.assertAlmostEqual(40 - hits(shell, (x, 40, 0.1), (0, -1, 0))[0], y, delta=0.15)

    def test_beams_and_wheels_are_closed(self):
        part = {"kind": "beams", "list": [[[0, 0, 0], [0, 2, 0], 0.2, 0.2]], "wheels": [[[3, 1, 0], 0.8, 90, 0.08]]}
        shell = stonework.build(model(part))["all"]
        self.assertEqual(len(hits(shell, (0.03, 5, 0.04), (0, -1, 0))), 2, "an end above and below")
        self.assertTrue(all(first_faces_look_back(shell, (4, 6, 7), [np.array([x, y, 0]) - (4, 6, 7) for x in (0, 3) for y in (0.5, 1, 1.8)])))
        high = np.asarray(shell.pos)[:, 1].max()
        self.assertAlmostEqual(high, 2.0, delta=0.05)

    def test_chimneys_stand_on_the_ground_apart_from_each_other(self):
        bare = stonework.build(model(HALL))["all"]
        shell = stonework.build(model(dict(HALL, chimneys=2)))["all"]
        for x in (-6.25, 6.25):  # past the windows' pillars, above the sills
            ray = ((x + 0.3, 7.03, 30), (0, 0, -1))
            self.assertEqual(len(hits(shell, *ray)) - len(hits(bare, *ray)), 2, "front and back of the stack at %s" % x)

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

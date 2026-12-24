"""Sound builder: loops that close, even levels, the same files every time."""
import json
import os
import tempfile
import unittest
import wave

import numpy as np

from tools.audiogen import sounds

RATE = 22050


def samples(path):
    with wave.open(path) as f:
        return np.frombuffer(f.readframes(f.getnframes()), "<i2") / 32767.0, f.getframerate()


class SoundsTest(unittest.TestCase):
    def test_a_loop_closes_without_a_step(self):
        spec = {
            "loop_s": 3,
            "level_db": -26,
            "layers": [
                {"noise": [100, 900], "sway": [0.6, 1.5]},
                {"grains": [1500, 5000], "per_s": 40, "len_s": [0.004, 0.02], "db": -6},
                {"chirps": 4300, "pulses": 3, "pulse_s": 0.016, "every_s": 0.6, "voices": 2, "db": -9},
            ],
        }
        (x,) = sounds.build("bed", spec, RATE, "")
        self.assertEqual(len(x), 3 * RATE)
        self.assertAlmostEqual(sounds.loudness(x, RATE, True), -26, delta=0.3)
        steps = np.abs(np.diff(x))
        self.assertLess(abs(x[0] - x[-1]), steps.max(), "the seam is no bigger than any other step")
        ends = [np.sqrt(np.mean(part**2)) for part in (x[: RATE // 20], x[-RATE // 20 :])]
        self.assertLess(abs(20 * np.log10(ends[0] / ends[1])), 4.0)

    def test_a_recording_closes_too(self):
        x = np.sin(np.arange(RATE * 2) * 0.05) * np.linspace(0.2, 1.0, RATE * 2)
        y = sounds.closed(x, RATE * 5, RATE // 2)
        self.assertEqual(len(y), RATE * 5)
        self.assertLess(abs(y[0] - y[-1]), 0.12)

    def test_one_shots_have_the_asked_level_and_count(self):
        spec = {
            "level_db": -20,
            "max_s": 0.25,
            "speeds": [0.9, 1.1],
            "with": [{"thump": 80, "len_s": 0.1, "db": -3}],
            "takes": [{"whoosh": [300, 2000], "len_s": 0.3}, {"grains": [800, 3000], "per_s": 200, "len_s": [0.005, 0.02]}],
        }
        takes = sounds.build("hit", spec, RATE, "")
        self.assertEqual(len(takes), 4)
        for x in takes:
            self.assertLessEqual(len(x), int(0.25 * RATE) + 1)
            self.assertAlmostEqual(sounds.loudness(x, RATE, False), -20, delta=0.8)
            self.assertAlmostEqual(x[-1], 0.0, delta=1e-6)
            self.assertLessEqual(np.abs(x).max(), sounds.PEAK)

    def test_filters_take_away_what_they_should(self):
        rng = np.random.default_rng(1)
        x = sounds.band(rng.standard_normal(RATE), 1000, 3000, RATE)
        power = np.abs(np.fft.rfft(x)) ** 2
        f = np.fft.rfftfreq(len(x), 1 / RATE)
        inside = power[(f > 1200) & (f < 2500)].mean()
        self.assertLess(power[f < 200].mean(), inside * 0.02)
        self.assertLess(power[f > 9000].mean(), inside * 0.02)

    def test_files_are_the_same_every_time(self):
        preset = {"rate": RATE, "sounds": {"a": {"level_db": -20, "takes": [{"whoosh": [200, 900], "len_s": 0.2}]}}}
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, "p.json")
            with open(path, "w", encoding="utf-8") as f:
                json.dump(preset, f)
            for out in ("one", "two"):
                self.assertEqual(sounds.main(["--preset", path, "--out", os.path.join(d, out)]), 0)
            one, rate = samples(os.path.join(d, "one", "a_1.wav"))
            two, _ = samples(os.path.join(d, "two", "a_1.wav"))
            self.assertEqual(rate, RATE)
            self.assertTrue(np.array_equal(one, two))
            self.assertEqual(sounds.main(["--preset", path, "--out", d, "--only", "b"]), 1)


if __name__ == "__main__":
    unittest.main()

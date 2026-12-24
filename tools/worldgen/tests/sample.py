"""A small made-up sketch for the stage tests (2,048 m map), and the world made
from it, which most tests start from."""
import copy
import os
import pickle

from tools.worldgen import pipeline
from tools.worldgen.grid import Grid

SAMPLE = {
    "version": 1,
    "world_seed": 11,
    "size_m": 2048,
    "sample_m": 2,
    "height_encoding": {"scale": 0.02, "offset_m": 64.0},
    "ramp": {"h0": 10.0, "kx": 0.01, "kz": 0.02, "z_ref": 2048.0},
    "bumps": [
        {"id": "big", "x": 1500.0, "z": 400.0, "r": 600.0, "h": 300.0},
        {"id": "small", "x": 600.0, "z": 1400.0, "r": 200.0, "h": 20.0},
    ],
    "coast": {
        "west": {"base": 200.0, "amp": 60.0, "wavelength": 300.0},
        "south": {"base": 1850.0, "amp": 50.0, "wavelength": 300.0},
        "blend_m": 300.0,
        "shore_h": -6.0,
        "sea_slope": 0.02,
        "sea_min_h": -40.0,
    },
    "lake": {"id": "pond", "x": 1000.0, "z": 1000.0, "level": 50.0, "a": 200.0, "b": 120.0, "max_depth": 5.0, "shore_blend_m": 30.0},
    "lines": [
        {"id": "lane", "kind": "road", "width_m": 7, "shoulder_m": 3, "points": [[300.0, 1700.0], [900.0, 1500.0], [1800.0, 1600.0]]},
        {"id": "path", "kind": "track", "width_m": 3, "points": [[900.0, 1500.0], [1300.0, 1250.0], [1500.0, 900.0]]},
        {"id": "brook", "kind": "river", "chain": "b", "width_m": [4, 8], "depth_m": [0.3, 1.0], "points": [[1600.0, 1000.0], [1200.0, 1000.0]]},
        {"id": "brook_low", "kind": "river", "chain": "b", "start": "lake", "width_m": [4, 8], "depth_m": [0.3, 1.0], "points": [[800.0, 1000.0], [500.0, 1300.0], [150.0, 1400.0]]},
        {"id": "ditch", "kind": "stream", "width_m": [2, 2], "depth_m": [0.3, 0.3], "points": [[1100.0, 1350.0], [1150.0, 1750.0]]},
        {"id": "rill", "kind": "stream", "width_m": [2, 2], "depth_m": [0.3, 0.3], "points": [[1500.0, 300.0], [1450.0, 900.0]]},
    ],
    "pois": [
        {"id": "village", "x": 500.0, "z": 500.0, "y": 0.0, "contents": "cabin; 2 sheds; well"},
        {"id": "farm", "x": 1700.0, "z": 1200.0, "y": 0.0, "contents": "farmhouse; barn; 2 sheds"},
        {"id": "pit", "x": 1250.0, "z": 450.0, "y": 0.0, "contents": ""},
        {"id": "cove", "x": 300.0, "z": 1700.0, "y": 0.0, "contents": "village_house_a; shop; jetty"},
        {"id": "hamlet", "x": 650.0, "z": 1590.0, "y": 0.0, "contents": "village: 3 village_house_a; shop; 2 sheds"},
        {"id": "town", "x": 1520.0, "z": 1560.0, "y": 0.0, "contents": "town: 4 village_house_a; 2 shops; warehouse; 2 sheds"},
    ],
    "quarry": {"poi": "village", "bench_m": [200.0, 80.0], "face_m": 25.0, "face_samples": 2},
    "mine": {"poi": "pit", "bench_m": [120.0, 40.0], "trench_m": {"w": 4.0, "l": 30.0, "depth_max": 6.0}},
    "buildings": {
        "cabin": {"w": 6.0, "d": 4.0},
        "shed": {"w": 4.0, "d": 3.0},
        "farmhouse": {"w": 10.0, "d": 8.0},
        "barn": {"w": 12.0, "d": 18.0},
        "village_house_a": {"w": 8.0, "d": 8.0},
        "shop": {"w": 12.0, "d": 8.0},
        "warehouse": {"w": 20.0, "d": 12.0},
    },
    "biomes": [
        {"id": 0, "name": "sea", "rule": {"height_below": 0, "not_water": True}},
        {"id": 1, "name": "beach", "rule": {"any": [{"height_between": [0, 2.5], "near_sea_m": 60}, {"near_lake_edge_m": 12}]}},
        {"id": 7, "name": "high", "rule": {"height_above": 250}, "trees": {"pine": 15}, "tree_limits": {"full_below": 300, "none_above": 340}},
        {"id": 6, "name": "hills", "rule": {"any": [{"bumps_above": {"ids": ["big"], "m": 100}}, {"slope_above_deg": 32}]}, "trees": {"pine": 25, "birch": 15}},
        {"id": 4, "name": "wet", "rule": {"any": [{"near_point": {"x": 1800, "z": 1800, "m": 150}}, {"near_water_m": 40, "slope_below_deg": 3}]}, "trees": {"willow": 45}, "stunted": True},
        {"id": 9, "name": "town", "rule": {"near_pois": {"village": 100}}},
        {"id": 3, "name": "field", "rule": {"rects": [[100, 1500, 600, 1800]]}, "trees": {"mixed": 8}},
        {"id": 2, "name": "forest", "rule": {}, "trees": {"oak": 56, "pine": 56, "willow": 14}},
    ],
    "noise": {
        "octaves": 5,
        "wavelength": 300.0,
        "gain": 0.5,
        "lacunarity": 2.0,
        "blend_m": 100.0,
        "amplitude": {"forest": 14.0, "field": 6.0, "wet": 2.0, "town": 3.0, "hills": 45.0, "high": 70.0, "beach": 1.0},
        "ridged": {"wavelength": 150.0, "amplitude": {"hills": 40.0, "high": 80.0}},
        "worst_case_m": 150.0,
    },
    "corridor": {"d0": 20.0, "d1": 160.0, "poi_r_m": {"default": 0.0, "village": 100.0}, "discs": [{"x": 1700.0, "z": 300.0, "r": 40.0}]},
    "vista": {"from": [1200.0, 1300.0], "bearing_deg": 43.0, "width_m": 60.0, "length_m": 400.0, "grass_m": 150.0, "young_max_per_ha": 15},
    "rivers": {"bank_deg": 30.0, "valley_m": 150.0, "valley_depth_m": 12.0, "max_incision_m": 14.0},
    "road_grade": {"low": 0.12, "high": 0.18, "split_at": [900.0, 1500.0], "window_m": 100.0},
    "tracks": {"width_m": 3, "max_grade": 0.18, "route_to": ["farm"]},
    "crossings": {"road": "bridge_small", "track_stream": "footbridge", "track_river": "ford", "ford_max_depth_m": 0.3},
    "hairpins": {"radius_m": 30.0, "blend_m": 12.0, "points": [[1300.0, 1540.0]]},
    "routing": {"cell_m": 16.0, "turn_cost_m": 150.0, "profile_smooth_m": 60.0, "road_shoulder_m": 3.0, "blend_m": 6.0},
    "lots": {
        "margin_m": 3.0,
        "blend_m": 6.0,
        "setback_m": 6.0,
        "yard_m": 30.0,
        "farmstead": {"key": "farmhouse", "left": "barn"},
        "settlements": ["cove", "hamlet", "town"],
        "sizes_m": {"house": [22.0, 30.0], "shop": [30.0, 30.0], "warehouse": [40.0, 40.0]},
        "plot_class": {"village_house_a": "house", "shop": "shop", "warehouse": "warehouse"},
        "grid": {"poi": "town", "blocks": [2, 2], "block_m": [40.0, 60.0]},
        "garden": "shed",
        "side_street_m": 5.0,
        "shore_row": {"poi": "cove"},
        "street_cross": {"poi": "hamlet"},
        "list": [{"id": "hut", "x": 1650.0, "z": 1300.0, "w": 6.0, "d": 4.0, "yaw_deg": 30.0}],
        "extra": [{"id": "ring", "x": 1700.0, "z": 300.0, "r": 40.0, "blend_m": 12.0}, {"id": "pad", "poi": "farm", "w": 6.0, "d": 6.0, "blend_m": 12.0}],
    },
    "derive": {"rock_slope_deg": 38.0, "wet_biome": "wet", "wet_distance_m": 40.0, "minmax_lods": [0, 5], "minmax_node_m": 64.0,
        "macro": {
            "layers": {"grass": [90, 120, 60], "floor": [70, 80, 50], "sand": [200, 190, 150], "rock": [120, 120, 120], "scree": [150, 145, 140], "mud": [80, 70, 50], "dirt": [120, 100, 70]},
            "biome_layer": {"sea": "sand", "beach": "sand", "high": "scree", "hills": "grass", "wet": "mud", "town": "grass", "field": "grass", "forest": "floor"},
            "slope_layers": [[30.0, "scree"], [38.0, "rock"]],
            "wet_layer": "mud",
            "way_layer": "dirt",
            "placeholder": True,
        },
    },
    "erosion": {"iterations": 30, "talus_deg": 38.0},
    "cliffs": {"min_slope_deg": 50, "min_extent_m": 6, "face_m": [8, 6], "variants": ["face_a", "face_b"], "carry": ["iron_vein", "coal_seam"]},
    "nodes": [
        {"id": "boulder", "rules": [{"kind": "area", "biomes": ["hills", "high"], "river_beds": True, "count": 200}]},
        {"id": "limestone_outcrop", "rules": [{"kind": "cut_face", "cut": "quarry", "count": 10}, {"kind": "area", "biomes": ["high", "hills"], "x_min": 800, "facing": "south", "count": 20}]},
        {"id": "iron_vein", "rules": [{"kind": "area", "biomes": ["hills"], "bumps": ["big"], "slope_min": 30, "face_out": True, "count": 15}, {"kind": "area", "biomes": ["hills"], "steepest": True, "count": 6}, {"kind": "cut_face", "cut": "bench", "count": 5}]},
        {"id": "coal_seam", "rules": [{"kind": "road_cut", "line": "lane", "from": [900.0, 1500.0], "to": [1800.0, 1600.0], "count": 8}]},
        {"id": "clay_bank", "rules": [{"kind": "banks", "biomes": ["wet"], "count": 30}]},
        {"id": "sand_patch", "rules": [{"kind": "area", "biomes": ["beach"], "lake_banks": True, "count": 30}]},
        {"id": "gravel_bar", "rules": [{"kind": "bends", "river_kind": "river", "count": 5}]},
        {"id": "car_wreck", "rules": [{"kind": "along", "line": "lane", "every_m": [150, 400], "yaw_deg": 45, "side_m": 2}, {"kind": "area", "biomes": ["town"], "fill_to": 12}]},
    ],
    "placement": {
        "tree_radius_factor": 1.2,
        "max_slope_deg": 40,
        "size_mix": {"young": 0.3, "mature": 0.55, "old": 0.15},
        "snag": 0.03,
        "fallen_log": 0.04,
        "forest_biomes": ["forest"],
        "edge_band_m": 30,
        "hazel_edge_per_ha": 6,
        "hedgerow_every_m": 9,
        "hedgerow_species": ["oak", "birch"],
        "antenna_snags": {"count": 12, "from_poi": "pit", "r_m": [60, 150]},
        "forage": {"berry_edge_per_ha": 2, "mushroom_forest_per_ha": 3, "reed_lake_shore": 0.35, "marsh_biomes": ["wet"], "marsh_reed_per_ha": 2, "reed_every_m": 8, "reed_stretches": 4},
        "pickups": {"m2_per_item": {"stick_under_trees": 60, "stone": 400, "stone_river_beds_hills": 40, "flint_river_beds_beaches": 2000}, "hill_biomes": ["hills"], "beach_biomes": ["beach"]},
    },
    "outer": {"cell_m": 128.0, "range": [-1024.0, 3072.0], "cells": 32, "skirt_m": 16.0, "bumps": [{"id": "backdrop", "x": 1000.0, "z": -600.0, "r": 800.0, "h": 200.0}]},
    "checks": {"start_poi": "farm", "walk_slope_deg": 42.0, "walk_depth_m": 1.2, "poi_slope_deg": 8.0, "outer_band_m": 64.0, "outer_band_edges": ["north", "east"]},
    "scarp": {"edges": ["north", "east"], "band_m": 200.0, "height_m": 160.0, "full_at_m": 110.0, "noise_free_m": 64.0},
}


def sketch():
    return copy.deepcopy(SAMPLE)


# The stages after which store() keeps the whole sample world; None: the last.
KEPT = ("roads", "lots", "relief", "mine", "quarry", None)


def _file(until):
    folder = os.environ.get("WORLDGEN_TEST_CACHE", "")
    return os.path.join(folder, f"{until}.pickle") if folder and until in KEPT else ""


def _whole(sk):
    return Grid.full(sk["size_m"], sk["sample_m"])


def store():
    """Runs the pipeline once over the whole sample map and writes the context
    after each of KEPT into the folder WORLDGEN_TEST_CACHE."""
    sk = sketch()
    pipeline.load_stages()
    ctx = pipeline.Context(sk, _whole(sk), sk["world_seed"])
    x, z = ctx.x, ctx.z
    for i, (name, fn) in enumerate(pipeline.STAGES):
        fn(ctx)
        for until in [name] + [None] * (i == len(pipeline.STAGES) - 1):
            if _file(until):
                ctx.x = ctx.z = None  # known from the grid
                with open(_file(until), "wb") as f:
                    pickle.dump(ctx, f, 5)
                ctx.x, ctx.z = x, z


def run(sk, grid, seed, stages=None, until=None, noise=True):
    """pipeline.run, read from the folder of store() when it is exactly the
    whole, unchanged sample map; every other run is worked out."""
    path = _file(until)
    if not path or stages is not None or not noise or seed != SAMPLE["world_seed"] or not os.path.exists(path) or sk != SAMPLE or grid != _whole(sk):
        return pipeline.run(sk, grid, seed, stages, until, noise)
    with open(path, "rb") as f:
        ctx = pickle.load(f)
    ctx.sketch = sk
    ctx.x, ctx.z = grid.coords()
    return ctx

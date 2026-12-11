"""Step 7 (LDtk): write level 2 as an LDtk 1.5.3 project.

    python3 games/gem-grove/art/pipeline/7_ldtk_level2.py <ldtk_samples_dir> <game_dir>

LDtk has no command line, so it is driven through its file format. Rather than
inventing that format, this starts from the top-down sample project LDtk ships
(extraFiles/samples/Typical_TopDown_example.ldtk) for the header, project
settings and the full field layout of each definition, then replaces the
contents: two tilesets (LÖVE's terrain, TIC-80's props), four layers in the
same convention as the Tiled level (Entities, Props, Solid, Ground; anything on
Solid blocks movement) and one 20x11 level. Opening the result in LDtk
(`tools/studio.sh ldtk maps/level2.ldtk`) shows it as a normal project.
"""

import copy
import json
import os
import sys
import uuid

W, H, GRID = 20, 11, 16

# Level 2: a walled garden split by a stream with one crossing.
LAYOUT = """
####################
#........~~........#
#..f.....~~..b.....#
#........~~........#
#..###...==...###..#
#........==........#
#..###...~~...###..#
#.....r..~~....s...#
#........~~........#
#...f....~~.....f..#
####################
"""
# # wall, ~ water (both solid), = path crossing, . grass;
# b bush, r rock, f flowers, s stump on the props layer (over grass).
PROP = {"b": 0, "r": 1, "f": 2, "s": 3}
TERRAIN = {"grass": 0, "tufts": 1, "path": 2, "wall": 3, "water": 4}
ENTITIES = [("Player", 2, 2), ("Gem", 4, 8), ("Gem", 15, 2), ("Gem", 17, 8), ("Gem", 10, 9),
            ("Slime", 5, 5), ("Slime", 14, 5), ("Slime", 16, 3)]


def iid() -> str:
    return str(uuid.uuid4())


def main() -> None:
    samples, game = sys.argv[1], sys.argv[2]
    src = json.load(open(os.path.join(samples, "Typical_TopDown_example.ldtk")))
    rows = LAYOUT.strip("\n").split("\n")
    assert len(rows) == H and all(len(r) == W for r in rows)

    project = {k: copy.deepcopy(v) for k, v in src.items() if k not in ("defs", "levels", "toc")}
    project.update({
        "iid": iid(), "worldLayout": "Free", "defaultGridSize": GRID,
        "defaultLevelWidth": W * GRID, "defaultLevelHeight": H * GRID,
        "toc": [], "tutorialDesc": None, "externalLevels": False,
        "levelNamePattern": "Level_%idx", "bgColor": "#1A1C2C",
    })
    project.pop("__header__", None)
    project["__header__"] = src["__header__"]

    uid = iter(range(1, 1000))
    tilesets = []
    base_ts = src["defs"]["tilesets"][0]
    for ident, rel, pw, ph in (("Terrain", "../assets/tiles/terrain.png", 80, 16),
                               ("Props", "../assets/tiles/props.png", 128, 128)):
        ts = {k: copy.deepcopy(v) for k, v in base_ts.items()}
        ts.update({"identifier": ident, "uid": next(uid), "relPath": rel, "pxWid": pw, "pxHei": ph,
                   "__cWid": pw // GRID, "__cHei": ph // GRID, "tileGridSize": GRID,
                   "spacing": 0, "padding": 0, "tags": [], "tagsSourceEnumUid": None,
                   "enumTags": [], "customData": [], "savedSelections": [], "cachedPixelData": None})
        tilesets.append(ts)
    terrain_ts, props_ts = tilesets

    tiles_def = next(l for l in src["defs"]["layers"] if l["__type"] == "Tiles")
    ent_def = next(l for l in src["defs"]["layers"] if l["__type"] == "Entities")

    def layer_def(base: dict, ident: str, ts: dict | None) -> dict:
        d = copy.deepcopy(base)
        d.update({"identifier": ident, "uid": next(uid), "doc": None, "gridSize": GRID,
                  "tilesetDefUid": ts["uid"] if ts else None, "autoRuleGroups": [],
                  "intGridValues": [], "intGridValuesGroups": [], "autoSourceLayerDefUid": None})
        return d

    # LDtk lists layers top-most first.
    l_entities = layer_def(ent_def, "Entities", None)
    l_props = layer_def(tiles_def, "Props", props_ts)
    l_solid = layer_def(tiles_def, "Solid", terrain_ts)
    l_ground = layer_def(tiles_def, "Ground", terrain_ts)
    layers = [l_entities, l_props, l_solid, l_ground]

    ent_base = src["defs"]["entities"][0]
    entity_defs = {}
    for ident, color in (("Player", "#FF7D57"), ("Gem", "#41A6F6"), ("Slime", "#38B764")):
        e = copy.deepcopy(ent_base)
        e.update({"identifier": ident, "uid": next(uid), "tags": [], "exportToToc": False,
                  "width": GRID, "height": GRID, "color": color, "renderMode": "Rectangle",
                  "tilesetId": None, "tileRect": None, "uiTileRect": None, "fieldDefs": [],
                  "maxCount": 1 if ident == "Player" else 0, "pivotX": 0.5, "pivotY": 0.5,
                  "doc": None})
        entity_defs[ident] = e

    project["defs"] = {"layers": layers, "entities": list(entity_defs.values()),
                       "tilesets": tilesets, "enums": [], "externalEnums": [], "levelFields": []}

    level_uid = next(uid)

    def tile(ts: dict, tile_id: int, cx: int, cy: int) -> dict:
        cw = ts["__cWid"]
        return {"px": [cx * GRID, cy * GRID], "src": [(tile_id % cw) * GRID, (tile_id // cw) * GRID],
                "f": 0, "t": tile_id, "d": [cx + cy * W], "a": 1}

    ground, solid, props = [], [], []
    for cy, row in enumerate(rows):
        for cx, ch in enumerate(row):
            base = TERRAIN["path"] if ch == "=" else (TERRAIN["tufts"] if (cx * 5 + cy * 3) % 7 == 0 else TERRAIN["grass"])
            ground.append(tile(terrain_ts, base, cx, cy))
            if ch == "#":
                solid.append(tile(terrain_ts, TERRAIN["wall"], cx, cy))
            elif ch == "~":
                solid.append(tile(terrain_ts, TERRAIN["water"], cx, cy))
            elif ch in PROP:
                props.append(tile(props_ts, PROP[ch], cx, cy))

    tiles_inst_base = next(l for l in src["levels"][0]["layerInstances"] if l["__type"] == "Tiles")

    def instance(ldef: dict, ts: dict | None, grid_tiles: list, entities: list) -> dict:
        li = copy.deepcopy(tiles_inst_base)
        li.update({"__identifier": ldef["identifier"], "__type": ldef["__type"], "__cWid": W, "__cHei": H,
                   "__gridSize": GRID, "__tilesetDefUid": ts["uid"] if ts else None,
                   "__tilesetRelPath": ts["relPath"] if ts else None, "iid": iid(), "levelId": level_uid,
                   "layerDefUid": ldef["uid"], "gridTiles": grid_tiles, "entityInstances": entities,
                   "intGridCsv": [], "autoLayerTiles": [], "optionalRules": [], "overrideTilesetUid": None,
                   "seed": 1000 + ldef["uid"]})
        return li

    entities = []
    for ident, cx, cy in ENTITIES:
        e = entity_defs[ident]
        entities.append({"__identifier": ident, "__grid": [cx, cy], "__pivot": [0.5, 0.5], "__tags": [],
                         "__tile": None, "__smartColor": e["color"], "iid": iid(), "width": GRID,
                         "height": GRID, "defUid": e["uid"],
                         "px": [cx * GRID + GRID // 2, cy * GRID + GRID // 2], "fieldInstances": [],
                         "__worldX": cx * GRID + GRID // 2, "__worldY": cy * GRID + GRID // 2})

    level = {k: copy.deepcopy(v) for k, v in src["levels"][0].items() if k != "layerInstances"}
    level.update({"identifier": "Level_0", "iid": iid(), "uid": level_uid, "worldX": 0, "worldY": 0,
                  "pxWid": W * GRID, "pxHei": H * GRID, "__neighbours": [], "fieldInstances": [],
                  "bgRelPath": None, "bgPos": None, "__bgPos": None, "externalRelPath": None,
                  "bgColor": None, "__bgColor": "#1A1C2C"})
    level["layerInstances"] = [
        instance(l_entities, None, [], entities),
        instance(l_props, props_ts, props, []),
        instance(l_solid, terrain_ts, solid, []),
        instance(l_ground, terrain_ts, ground, []),
    ]
    project["levels"] = [level]
    project["nextUid"] = next(uid)

    out = os.path.join(game, "maps", "level2.ldtk")
    with open(out, "w") as fh:
        json.dump(project, fh, indent="\t")
    print(f"ldtk: wrote {out} ({W}x{H}, {len(solid)} solid tiles, {len(entities)} entities)")


if __name__ == "__main__":
    main()

// Step 6 (Tiled): build level 1 with Tiled's scripting API and save it as TMX.
//
//   tiled --evaluate 6_tiled_level1.js <game_dir>
//
// Layers: "ground" (grass, tufts, path), "solid" (walls and water; the game
// makes every tile on a layer called solid block movement), "props" (TIC-80's
// bush, rock, flowers and stump) and the object layer "entities" with point
// objects whose class is player, gem or slime.
const game = tiled.scriptArguments[0];
const W = 20, H = 11;

const terrain = new Tileset("terrain");
terrain.setTileSize(16, 16);
terrain.image = game + "/assets/tiles/terrain.png";
const props = new Tileset("props");
props.setTileSize(16, 16);
props.image = game + "/assets/tiles/props.png";

const map = new TileMap();
map.setSize(W, H);
map.setTileSize(16, 16);
map.orientation = TileMap.Orthogonal;
map.addTileset(terrain);
map.addTileset(props);

const T = { grass: 0, tufts: 1, path: 2, wall: 3, water: 4 };
const ground = new TileLayer("ground");
const solid = new TileLayer("solid");
const deco = new TileLayer("props");
for (const layer of [ground, solid, deco]) {
	layer.width = W;
	layer.height = H;
	map.addLayer(layer);
}

const g = ground.edit(), s = solid.edit(), d = deco.edit();
for (let y = 0; y < H; ++y) {
	for (let x = 0; x < W; ++x) {
		const onPath = y === 5 || (x === 10 && y > 5);
		g.setTile(x, y, terrain.tile(onPath ? T.path : ((x * 7 + y * 3) % 5 === 0 ? T.tufts : T.grass)));
		const border = x === 0 || y === 0 || x === W - 1 || y === H - 1;
		const pond = x >= 14 && x <= 16 && y >= 1 && y <= 3;
		const wallRun = y === 8 && x >= 3 && x <= 7;
		if (border || wallRun) s.setTile(x, y, terrain.tile(T.wall));
		else if (pond) s.setTile(x, y, terrain.tile(T.water));
	}
}
const decoAt = [[3, 2, 0], [6, 3, 2], [12, 8, 1], [17, 7, 3], [8, 2, 2], [2, 6, 0]];
for (const [x, y, i] of decoAt) d.setTile(x, y, props.tile(i));
g.apply(); s.apply(); d.apply();

const entities = new ObjectGroup("entities");
map.addLayer(entities);
function spawn(cls, tx, ty) {
	const o = new MapObject(MapObject.Point, cls);
	o.className = cls;
	o.x = tx * 16 + 8;
	o.y = ty * 16 + 8;
	entities.addObject(o);
}
spawn("player", 2, 3);
spawn("gem", 5, 6); spawn("gem", 17, 5); spawn("gem", 12, 2);
spawn("slime", 9, 3); spawn("slime", 14, 7);

const out = game + "/maps/level1.tmx";
const error = tiled.mapFormat("tmx").write(map, out);
if (error) throw new Error(error);
tiled.log("tiled: wrote " + out + " (" + W + "x" + H + ", " + entities.objectCount + " entities)");

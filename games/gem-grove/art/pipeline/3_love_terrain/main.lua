-- Step 3 (LÖVE): generate the terrain tileset procedurally.
--
--   love games/gem-grove/art/pipeline/3_love_terrain <out.png>
--
-- Five 16x16 tiles in one row: grass, grass with tufts, dirt path, stone wall
-- and water. A fixed seed makes every run produce the same pixels.

local TILE = 16
local NAMES = { "grass", "tufts", "path", "wall", "water" }

local function hex(h)
	return tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255
end

local P = {
	grass = { hex("38b764") }, grass_dark = { hex("257179") }, grass_light = { hex("a7f070") },
	dirt = { hex("c8925a") }, dirt_dark = { hex("9b6a3c") }, pebble = { hex("e2bf8a") },
	stone = { hex("94b0c2") }, stone_dark = { hex("566c86") }, mortar = { hex("333c57") }, stone_light = { hex("dbe7ef") },
	water = { hex("3b5dc9") }, water_light = { hex("41a6f6") }, foam = { hex("73eff7") },
}

local rng

local function fill(img, ox, color)
	for y = 0, TILE - 1 do
		for x = 0, TILE - 1 do
			img:setPixel(ox + x, y, color[1], color[2], color[3], 1)
		end
	end
end

local function speckle(img, ox, color, count)
	for _ = 1, count do
		local x, y = rng:random(0, TILE - 1), rng:random(0, TILE - 1)
		img:setPixel(ox + x, y, color[1], color[2], color[3], 1)
	end
end

local painters
painters = {
	grass = function(img, ox)
		fill(img, ox, P.grass)
		speckle(img, ox, P.grass_dark, 18)
		speckle(img, ox, P.grass_light, 6)
	end,
	tufts = function(img, ox)
		painters.grass(img, ox)
		for _ = 1, 4 do
			local x, y = rng:random(1, TILE - 2), rng:random(2, TILE - 1)
			for dy = 0, 1 do
				img:setPixel(ox + x, y - dy, P.grass_light[1], P.grass_light[2], P.grass_light[3], 1)
			end
			img:setPixel(ox + x - 1, y - 1, P.grass_light[1], P.grass_light[2], P.grass_light[3], 1)
			img:setPixel(ox + x + 1, y - 1, P.grass_light[1], P.grass_light[2], P.grass_light[3], 1)
		end
	end,
	path = function(img, ox)
		fill(img, ox, P.dirt)
		speckle(img, ox, P.dirt_dark, 20)
		speckle(img, ox, P.pebble, 8)
	end,
	wall = function(img, ox)
		fill(img, ox, P.stone)
		-- Two courses of bricks, offset by half a brick.
		for y = 0, TILE - 1 do
			for x = 0, TILE - 1 do
				local course = math.floor(y / 8)
				local bx = (x + course * 4) % 8
				if y % 8 == 7 or bx == 7 then
					img:setPixel(ox + x, y, P.mortar[1], P.mortar[2], P.mortar[3], 1)
				elseif y % 8 == 0 or bx == 0 then
					img:setPixel(ox + x, y, P.stone_light[1], P.stone_light[2], P.stone_light[3], 1)
				elseif y % 8 == 6 then
					img:setPixel(ox + x, y, P.stone_dark[1], P.stone_dark[2], P.stone_dark[3], 1)
				end
			end
		end
	end,
	water = function(img, ox)
		fill(img, ox, P.water)
		for y = 2, TILE - 1, 5 do
			local x0 = rng:random(0, 8)
			for x = x0, math.min(x0 + 5, TILE - 1) do
				img:setPixel(ox + x, y, P.water_light[1], P.water_light[2], P.water_light[3], 1)
			end
			img:setPixel(ox + x0 + 2, y - 1, P.foam[1], P.foam[2], P.foam[3], 1)
		end
	end,
}

function love.load(args)
	local out = args[1] or "terrain.png"
	rng = love.math.newRandomGenerator(20261113)
	local img = love.image.newImageData(TILE * #NAMES, TILE)
	for i, name in ipairs(NAMES) do
		painters[name](img, (i - 1) * TILE)
	end
	local fh = assert(io.open(out, "wb"))
	fh:write(img:encode("png"):getString())
	fh:close()
	print(("love: wrote %s (%d tiles: %s)"):format(out, #NAMES, table.concat(NAMES, ", ")))
	love.event.quit(0)
end

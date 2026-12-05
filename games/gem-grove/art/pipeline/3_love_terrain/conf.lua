-- Step 3 (LÖVE): a windowless LÖVE program. Only the image and math modules
-- are needed to build pixels and encode a PNG.
function love.conf(t)
	t.identity = "gem-grove-terrain"
	t.window = false
	t.modules.graphics = false
	t.modules.audio = false
	t.modules.sound = false
	t.modules.joystick = false
end

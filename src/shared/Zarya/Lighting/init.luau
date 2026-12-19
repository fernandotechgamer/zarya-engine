--!strict
-- baked gi / lightmaps

local Lighting = {
	Surface = require(script.Surface),
	Lights = require(script.Lights),
	Direct = require(script.Direct),
	Indirect = require(script.Indirect),
	Baker = require(script.Baker),
}

return Lighting

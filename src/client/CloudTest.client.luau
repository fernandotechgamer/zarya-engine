--!strict
-- starts the volumetric clouds. fly up with the camera to go inside them

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Zarya = require(ReplicatedStorage.Shared.Zarya)

local clouds = Zarya.Sky.CloudRenderer.start({
	width = 160,
	height = 90,
	interlace = 2,
	workers = 8,
	clouds = {
		coverage = 0.55,
	},
})

print("[Zarya] clouds running")

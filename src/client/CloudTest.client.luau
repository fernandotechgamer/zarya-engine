--!strict
-- starts the volumetric clouds. fly up with freecam (shift+p) to go inside them

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Zarya = require(ReplicatedStorage.Shared.Zarya)

local clouds = Zarya.Sky.CloudRenderer.start({
	width = 128,
	height = 72,
	clouds = {
		coverage = 0.55,
	},
})

print("[Zarya] clouds running")

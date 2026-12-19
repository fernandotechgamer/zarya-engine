--!strict
-- test scene for the baker: floor, wall, a box and one soft point light
-- OUTDOOR turns on the sun and the sky (masha's idea)
-- delete once we have a real demo place

local OUTDOOR = true

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Zarya = require(ReplicatedStorage.Shared.Zarya)

local scene = Instance.new("Folder")
scene.Name = "ZaryaBakeTest"
scene.Parent = workspace

local ORIGIN = Vector3.new(40, 0, 0)

local function block(name: string, size: Vector3, offset: Vector3, color: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.Size = size
	part.Position = ORIGIN + offset
	part.Color = color
	part.Parent = scene
	return part
end

local floor = block("Floor", Vector3.new(30, 1, 30), Vector3.new(0, 0.5, 0), Color3.fromRGB(200, 200, 200))
local wall = block("Wall", Vector3.new(30, 15, 1), Vector3.new(0, 8.5, -15.5), Color3.fromRGB(200, 80, 70))
local box = block("Box", Vector3.new(5, 5, 5), Vector3.new(3, 3.5, -3), Color3.fromRGB(90, 140, 220))

local bulb = block("Bulb", Vector3.new(1, 1, 1), Vector3.new(-4, 9, 2), Color3.fromRGB(255, 220, 170))
bulb.Shape = Enum.PartType.Ball
bulb.Material = Enum.Material.Neon
bulb.CanCollide = false
bulb.CanQuery = false

local light = Instance.new("PointLight")
light.Range = 40
light.Brightness = 2
light.Color = Color3.fromRGB(255, 220, 170)
light.Shadows = true
light:SetAttribute("ZaryaSize", 2) -- soft shadows
light.Parent = bulb

task.wait(1)

local result = Zarya.Lighting.Baker.bake({ floor, wall, box }, scene, {
	texelsPerStud = 2,
	sun = OUTDOOR,
	sunIntensity = 2.5,
	sky = if OUTDOOR then Zarya.Sky.new() else nil,
	bounces = 1,
	bounceSamples = 32,
	blurRadius = 2,
	workers = 8,
})

print(string.format(
	"[Zarya] baked %d pixels in %.2fs (direct %.2fs, bounces %.2fs)",
	result.pixels,
	result.seconds,
	result.directSeconds,
	result.bounceSeconds
))

--!strict
-- quick test: draws a gradient on a part through ImageBuffer -> EditableImage
-- if you see a smooth warm to cool gradient on a part next to spawn, the pipeline works
-- delete this once lighting is in

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Zarya = require(ReplicatedStorage.Shared.Zarya)
local ImageBuffer = Zarya.Util.ImageBuffer
local Color = Zarya.Util.Color
local Math = Zarya.Util.Math

local SIZE = 128

local warm = Color.fromKelvin(2700)
local cool = Color.fromKelvin(10000)

local image = ImageBuffer.new(SIZE, SIZE)
for y = 0, SIZE - 1 do
	for x = 0, SIZE - 1 do
		local t = x / (SIZE - 1)
		local brightness = 1 - y / (SIZE - 1) -- fades to black going down
		local c = Math.lerpVector(warm, cool, t) * brightness
		image:set(x, y, c.X, c.Y, c.Z)
	end
end

local editable = AssetService:CreateEditableImage({ Size = Vector2.new(SIZE, SIZE) })
image:writeTo(editable, 1, false)

local part = Instance.new("Part")
part.Name = "ZaryaGradientTest"
part.Anchored = true
part.Size = Vector3.new(10, 10, 1)
part.Position = Vector3.new(0, 6, -15)
part.Parent = workspace

local gui = Instance.new("SurfaceGui")
gui.Face = Enum.NormalId.Back
gui.LightInfluence = 0 -- show the raw image, no roblox lighting on top
gui.Parent = part

local label = Instance.new("ImageLabel")
label.Size = UDim2.fromScale(1, 1)
label.BackgroundTransparency = 1
label.ImageContent = Content.fromObject(editable)
label.Parent = gui

print("[Zarya] gradient test ok")

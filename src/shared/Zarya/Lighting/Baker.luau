--!strict
-- bakes lighting onto parts and shows it with SurfaceGuis + EditableImages
-- direct light only for now, bounces come next
--
--   Baker.bake(parts, workspace, { texelsPerStud = 4 })

local AssetService = game:GetService("AssetService")

local Util = script.Parent.Parent.Util
local Color = require(Util.Color)
local ImageBuffer = require(Util.ImageBuffer)
local Blur = require(Util.Blur)
local Surface = require(script.Parent.Surface)
local Lights = require(script.Parent.Lights)
local Direct = require(script.Parent.Direct)

type ImageBuffer = ImageBuffer.ImageBuffer
type Face = Surface.Face

local Baker = {}

Baker.defaults = {
	texelsPerStud = 2,
	maxResolution = 256,
	shadowSamples = 8,
	blurRadius = 1,
	exposure = 1,
	lightIntensity = 40, -- roblox brightness is tiny compared to real units, this scales it up
	ambient = Vector3.new(0.02, 0.02, 0.03),
	sun = true,
	sunIntensity = 1,
	sunColor = Vector3.new(1, 0.95, 0.88),
	frameBudget = 1 / 120, -- seconds of work per frame before yielding
	seed = 1,
}

export type Options = typeof(Baker.defaults)

local GUI_PREFIX = "ZaryaLightmap_"

local function withDefaults(options: { [string]: any }?): Options
	local settings = table.clone(Baker.defaults)
	if options then
		for key, value in options do
			(settings :: any)[key] = value
		end
	end
	return settings
end

local function isBakeable(part: Instance): boolean
	return part:IsA("Part") and part.Shape == Enum.PartType.Block and part.Transparency < 1
end

-- puts a finished lightmap on its face, replacing an old one if there is one
function Baker.apply(face: Face, image: ImageBuffer, exposure: number)
	local name = GUI_PREFIX .. face.normalId.Name
	local old = face.part:FindFirstChild(name)
	if old then
		old:Destroy()
	end

	local editable = AssetService:CreateEditableImage({ Size = Vector2.new(image.width, image.height) })
	image:writeTo(editable, exposure, true)

	local gui = Instance.new("SurfaceGui")
	gui.Name = name
	gui.Face = face.normalId
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false

	local label = Instance.new("ImageLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.ImageContent = Content.fromObject(editable)
	label.Parent = gui

	gui.Parent = face.part
end

function Baker.clear(parts: { BasePart })
	for _, part in parts do
		for _, child in part:GetChildren() do
			if child:IsA("SurfaceGui") and string.sub(child.Name, 1, #GUI_PREFIX) == GUI_PREFIX then
				child:Destroy()
			end
		end
	end
end

-- bakes every block part in `parts`, using lights found under `lightRoot`
-- yields, so run it in its own thread if you need to
function Baker.bake(parts: { BasePart }, lightRoot: Instance, options: { [string]: any }?): { pixels: number, seconds: number }
	local settings = withDefaults(options)
	local lights, holders = Lights.collect(lightRoot)

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = holders

	local rng = Random.new(settings.seed)
	local startTime = os.clock()
	local sliceStart = startTime
	local pixels = 0

	for _, part in parts do
		if not isBakeable(part) then
			continue
		end

		local albedo = Color.toLinear(part.Color)

		for _, face in Surface.getFaces(part, settings.texelsPerStud, settings.maxResolution) do
			local image = ImageBuffer.new(face.resX, face.resY)

			for y = 0, face.resY - 1 do
				for x = 0, face.resX - 1 do
					local position = Surface.patchPosition(face, x, y)
					local light = Direct.shade(position, face.normal, lights, settings, params, rng) + settings.ambient
					local c = light * albedo
					image:set(x, y, c.X, c.Y, c.Z)
					pixels += 1
				end

				-- dont freeze the game
				if os.clock() - sliceStart > settings.frameBudget then
					task.wait()
					sliceStart = os.clock()
				end
			end

			Blur.gaussian(image, settings.blurRadius)
			Baker.apply(face, image, settings.exposure)
		end
	end

	return { pixels = pixels, seconds = os.clock() - startTime }
end

return Baker

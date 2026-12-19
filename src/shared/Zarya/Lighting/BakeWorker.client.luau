--!strict
-- runs inside an Actor, bakes rows of a face in parallel
-- this is a template, it doesnt do anything sitting in ReplicatedStorage.
-- Baker clones it into actors and sends it jobs.

local actor = script:GetActor()
if not actor then
	return
end

local lightingFolder = (actor:WaitForChild("ZaryaLighting") :: ObjectValue).Value :: Instance
local Util = (lightingFolder.Parent :: Instance):WaitForChild("Util")

-- the modules are found at runtime (this script gets cloned into actors),
-- so the type checker cant follow them. going through `load` keeps it quiet
local load = require :: any

local ImageBuffer = load(Util:WaitForChild("ImageBuffer"))
local Surface = load(lightingFolder:WaitForChild("Surface"))
local Direct = load(lightingFolder:WaitForChild("Direct"))
local Indirect = load(lightingFolder:WaitForChild("Indirect"))

local resultEvent: BindableEvent? = nil
local scene: any = nil

-- the scene gets resent before every pass, so bounces see the latest light
-- broadcast puts the worker index first
actor:BindToMessage("scene", function(_workerIndex: number, data: any)
	resultEvent = data.event
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = data.holders

	local records = {}
	for _, partData in data.parts do
		local faces = {}
		for _, faceData in partData.faces do
			local face = faceData.face
			table.insert(faces, {
				face = face,
				direct = nil,
				current = ImageBuffer.fromBuffer(face.resX, face.resY, faceData.data),
			})
		end
		records[partData.part] = { part = partData.part, albedo = partData.albedo, faces = faces }
	end

	scene = {
		lights = data.lights,
		settings = data.settings,
		params = params,
		records = records,
	}

	-- tell the baker we have it, it waits for every worker before sending jobs
	data.event:Fire(-1)
end)

local function send(id: number, data: buffer)
	task.synchronize()
	if resultEvent then
		resultEvent:Fire(id, data)
	end
end

actor:BindToMessageParallel("direct", function(job: any)
	local face = job.face
	local settings = scene.settings
	local rng = Random.new(settings.seed + job.id)
	local out = ImageBuffer.new(face.resX, job.last - job.first + 1)

	for y = job.first, job.last do
		for x = 0, face.resX - 1 do
			local position = Surface.patchPosition(face, x, y)
			local light = Direct.shade(position, face.normal, scene.lights, settings, scene.params, rng) + settings.ambient
			local c = light * job.albedo
			out:set(x, y - job.first, c.X, c.Y, c.Z)
		end
	end

	send(job.id, out.data)
end)

actor:BindToMessageParallel("bounce", function(job: any)
	local face = job.face
	local settings = scene.settings
	local rng = Random.new(settings.seed * 7 + job.id)
	local out = ImageBuffer.new(face.resX, job.last - job.first + 1)

	for y = job.first, job.last do
		for x = 0, face.resX - 1 do
			local position = Surface.patchPosition(face, x, y)
			local incoming = Indirect.gather(position, face.normal, scene.records, settings, scene.params, rng)
			local c = incoming * job.albedo
			out:set(x, y - job.first, c.X, c.Y, c.Z)
		end
	end

	send(job.id, out.data)
end)

-- everything is bound, the baker can start talking to us
actor:SetAttribute("ZaryaReady", true)

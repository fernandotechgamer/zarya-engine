--!strict
-- bakes lighting onto parts and shows it with SurfaceGuis + EditableImages
--
--   1. direct pass: lights + shadows for every pixel
--   2. bounce passes: every pixel gathers light from the surfaces around it
--   3. blur, tonemap, put it on the parts
--
-- with workers > 0 the passes are split into row jobs and run on Actors (client only)
--
--   Baker.bake(parts, workspace, { bounces = 2, workers = 8 })

local AssetService = game:GetService("AssetService")
local LightingService = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Util = script.Parent.Parent.Util
local Color = require(Util.Color)
local ImageBuffer = require(Util.ImageBuffer)
local Blur = require(Util.Blur)
local Parallel = require(Util.Parallel)
local Surface = require(script.Parent.Surface)
local Lights = require(script.Parent.Lights)
local Direct = require(script.Parent.Direct)
local Indirect = require(script.Parent.Indirect)

type ImageBuffer = ImageBuffer.ImageBuffer
type Face = Surface.Face
type PartRecord = Indirect.PartRecord
type FaceRecord = Indirect.FaceRecord

local Baker = {}

Baker.defaults = {
	texelsPerStud = 2,
	maxResolution = 256,
	shadowSamples = 8,
	bounces = 1,
	bounceSamples = 16,
	bounceDistance = 200,
	skyColor = Vector3.zero, -- light from rays that hit nothing
	sky = nil :: any, -- a Sky.new() table for a real sky, replaces skyColor
	blurRadius = 1,
	exposure = 1,
	lightIntensity = 40, -- roblox brightness is tiny compared to real units, this scales it up
	ambient = Vector3.new(0.01, 0.01, 0.015),
	sun = true,
	sunIntensity = 1,
	sunColor = Vector3.new(1, 0.95, 0.88),
	sunDirection = Vector3.yAxis, -- filled in from Lighting when the bake starts
	workers = 8, -- 0 = run everything on the main thread
	pixelsPerJob = 512,
	frameBudget = 1 / 120, -- seconds of work per frame before yielding (serial mode)
	seed = 1,
}

export type Options = typeof(Baker.defaults)

export type Result = {
	pixels: number,
	seconds: number,
	directSeconds: number,
	bounceSeconds: number,
}

local GUI_PREFIX = "ZaryaLightmap_"

local function withDefaults(options: { [string]: any }?): Options
	local settings = table.clone(Baker.defaults)
	if options then
		for key, value in options do
			(settings :: any)[key] = value
		end
	end
	settings.sunDirection = LightingService:GetSunDirection()
	return settings
end

local function isBakeable(part: Instance): boolean
	return part:IsA("Part") and part.Shape == Enum.PartType.Block and part.Transparency < 1
end

-- yields when we've used up this frame's budget so the game doesnt freeze
local sliceStart = 0
local function maybeYield(budget: number)
	if os.clock() - sliceStart > budget then
		task.wait()
		sliceStart = os.clock()
	end
end

-- adds `source` on top of `target`, float by float
local function addInto(target: ImageBuffer, source: ImageBuffer)
	local a, b = target.data, source.data
	for o = 0, buffer.len(a) - 4, 4 do
		buffer.writef32(a, o, buffer.readf32(a, o) + buffer.readf32(b, o))
	end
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

-- serial passes -------------------------------------------------------------

local function directSerial(record: PartRecord, faceRecord: FaceRecord, lights, settings: Options, params, rng)
	local face = faceRecord.face
	for y = 0, face.resY - 1 do
		for x = 0, face.resX - 1 do
			local position = Surface.patchPosition(face, x, y)
			local light = Direct.shade(position, face.normal, lights, settings, params, rng) + settings.ambient
			local c = light * record.albedo
			faceRecord.direct:set(x, y, c.X, c.Y, c.Z)
		end
		maybeYield(settings.frameBudget)
	end
end

local function bounceSerial(record: PartRecord, faceRecord: FaceRecord, records, settings: Options, params, rng): ImageBuffer
	local face = faceRecord.face
	local result = faceRecord.direct:clone()
	for y = 0, face.resY - 1 do
		for x = 0, face.resX - 1 do
			local position = Surface.patchPosition(face, x, y)
			local c = Indirect.gather(position, face.normal, records, settings, params, rng) * record.albedo
			result:add(x, y, c.X, c.Y, c.Z)
		end
		maybeYield(settings.frameBudget)
	end
	return result
end

-- parallel passes -------------------------------------------------------------

type Job = {
	id: number,
	face: Face,
	albedo: Vector3,
	first: number,
	last: number,
	target: FaceRecord,
}

local function makeJobs(order: { PartRecord }, pixelsPerJob: number): { Job }
	local jobs = {}
	for _, record in order do
		for _, faceRecord in record.faces do
			local face = faceRecord.face
			local rowsPerJob = math.max(1, pixelsPerJob // face.resX)
			local chunks = math.ceil(face.resY / rowsPerJob)
			for _, range in Parallel.chunkRange(face.resY, chunks) do
				table.insert(jobs, {
					id = #jobs + 1,
					face = face,
					albedo = record.albedo,
					first = range.first - 1, -- rows start at 0
					last = range.last - 1,
					target = faceRecord,
				})
			end
		end
	end
	return jobs
end

-- sends the latest light to every worker and waits until they all say they got it
local function sendScene(pool, resultEvent: BindableEvent, order: { PartRecord }, lights, holders, settings: Options)
	local parts = {}
	for _, record in order do
		local faces = {}
		for _, faceRecord in record.faces do
			table.insert(faces, { face = faceRecord.face, data = faceRecord.current.data })
		end
		table.insert(parts, { part = record.part, albedo = record.albedo, faces = faces })
	end

	local waiting = pool:size()
	local connection = resultEvent.Event:Connect(function(id: number)
		if id == -1 then
			waiting -= 1
		end
	end)

	pool:broadcast("scene", {
		event = resultEvent,
		lights = lights,
		holders = holders,
		settings = settings,
		parts = parts,
	})

	while waiting > 0 do
		task.wait()
	end
	connection:Disconnect()
end

-- sends every job, waits for all of them, calls onResult with each one
local function runJobs(pool, resultEvent: BindableEvent, topic: string, jobs: { Job }, onResult: (Job, ImageBuffer) -> ())
	local remaining = #jobs
	local connection = resultEvent.Event:Connect(function(id: number, data: buffer)
		local job = jobs[id]
		if not job then
			return
		end
		onResult(job, ImageBuffer.fromBuffer(job.face.resX, job.last - job.first + 1, data))
		remaining -= 1
	end)

	for _, job in jobs do
		-- the target field stays on this side, workers dont need it
		pool:dispatch(topic, {
			id = job.id,
			face = job.face,
			albedo = job.albedo,
			first = job.first,
			last = job.last,
		})
	end

	while remaining > 0 do
		task.wait()
	end
	connection:Disconnect()
end

-- copies rows from a job result into the right spot of a full face image
local function writeRows(target: ImageBuffer, job: Job, rows: ImageBuffer)
	local offset = job.first * target.width * 12
	buffer.copy(target.data, offset, rows.data)
end

local function createPool(count: number): any
	local template = script.Parent:FindFirstChild("BakeWorker")
	local player = Players.LocalPlayer
	if not (template and player and RunService:IsClient()) then
		return nil
	end

	local playerScripts = player:WaitForChild("PlayerScripts")
	local pool = Parallel.WorkerPool.new(template :: BaseScript, count, playerScripts, function(actor)
		local link = Instance.new("ObjectValue")
		link.Name = "ZaryaLighting"
		link.Value = script.Parent
		link.Parent = actor
	end)

	-- wait until every worker has bound its messages, otherwise they get lost
	local deadline = os.clock() + 10
	for _, actor in pool.actors do
		while not actor:GetAttribute("ZaryaReady") do
			if os.clock() > deadline then
				warn("[Zarya] workers didnt start, baking on the main thread instead")
				pool:destroy()
				return nil
			end
			task.wait()
		end
	end

	return pool
end

-- the bake --------------------------------------------------------------------

-- bakes every block part in `parts`, using lights found under `lightRoot`
-- yields, so run it in its own thread if you need to
function Baker.bake(parts: { BasePart }, lightRoot: Instance, options: { [string]: any }?): Result
	local settings = withDefaults(options)
	local lights, holders = Lights.collect(lightRoot)

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = holders

	local rng = Random.new(settings.seed)
	local startTime = os.clock()
	sliceStart = startTime

	-- set up a record for every face
	local records: { [BasePart]: PartRecord } = {}
	local order: { PartRecord } = {}
	local pixels = 0

	for _, part in parts do
		if not isBakeable(part) then
			continue
		end

		local record: PartRecord = { part = part, albedo = Color.toLinear(part.Color), faces = {} }
		for _, face in Surface.getFaces(part, settings.texelsPerStud, settings.maxResolution) do
			local direct = ImageBuffer.new(face.resX, face.resY)
			table.insert(record.faces, { face = face, direct = direct, current = direct })
			pixels += face.resX * face.resY
		end

		records[part] = record
		table.insert(order, record)
	end

	local pool = if settings.workers > 0 then createPool(settings.workers) else nil
	local resultEvent = Instance.new("BindableEvent")
	local jobs: { Job } = {}

	if pool then
		jobs = makeJobs(order, settings.pixelsPerJob)
	end

	-- direct
	if pool then
		sendScene(pool, resultEvent, order, lights, holders, settings)
		runJobs(pool, resultEvent, "direct", jobs, function(job, rows)
			writeRows(job.target.direct, job, rows)
		end)
	else
		for _, record in order do
			for _, faceRecord in record.faces do
				directSerial(record, faceRecord, lights, settings, params, rng)
			end
		end
	end

	for _, record in order do
		for _, faceRecord in record.faces do
			faceRecord.current = faceRecord.direct:clone()
		end
	end

	local directDone = os.clock()

	-- bounces
	-- each pass only reads the last pass and writes new images, so order doesnt matter
	for _ = 1, settings.bounces do
		local nextImages: { [FaceRecord]: ImageBuffer } = {}

		if pool then
			for _, record in order do
				for _, faceRecord in record.faces do
					nextImages[faceRecord] = ImageBuffer.new(faceRecord.face.resX, faceRecord.face.resY)
				end
			end

			sendScene(pool, resultEvent, order, lights, holders, settings)
			runJobs(pool, resultEvent, "bounce", jobs, function(job, rows)
				writeRows(nextImages[job.target], job, rows)
			end)

			for faceRecord, image in nextImages do
				addInto(image, faceRecord.direct)
			end
		else
			for _, record in order do
				for _, faceRecord in record.faces do
					nextImages[faceRecord] = bounceSerial(record, faceRecord, records, settings, params, rng)
				end
			end
		end

		for faceRecord, image in nextImages do
			faceRecord.current = image
		end
	end

	local bouncesDone = os.clock()

	if pool then
		pool:destroy()
	end
	resultEvent:Destroy()

	-- show it
	for _, record in order do
		for _, faceRecord in record.faces do
			local image = faceRecord.current
			Blur.gaussian(image, settings.blurRadius)
			Baker.apply(faceRecord.face, image, settings.exposure)
		end
	end

	return {
		pixels = pixels,
		seconds = os.clock() - startTime,
		directSeconds = directDone - startTime,
		bounceSeconds = bouncesDone - directDone,
	}
end

return Baker

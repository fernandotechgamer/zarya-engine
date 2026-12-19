--!strict
-- draws the clouds over the screen every frame (client only)
--
--   local clouds = Zarya.Sky.CloudRenderer.start({ width = 128, height = 72 })
--   clouds:stop()
--
-- it's all cpu, so:
--   * low res, and only some rows each frame (interlacing)
--   * every job has a time budget so it never stalls the frame, unfinished rows carry over
--   * temporal accumulation: rays are nudged by a fraction of a pixel every frame
--     and blended with the last frames, so it looks sharper than the real resolution

local AssetService = game:GetService("AssetService")
local LightingService = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Parallel = require(script.Parent.Parent.Util.Parallel)
local Clouds = require(script.Parent.Clouds)

local CloudRenderer = {}
CloudRenderer.__index = CloudRenderer

export type Options = {
	width: number?,
	height: number?,
	interlace: number?, -- 3 = a third of the rows each frame
	workers: number?,
	budget: number?, -- seconds a worker may spend per frame
	blendStill: number?, -- how much of a new frame goes in when the camera is still (lower = smoother)
	blendMoving: number?, -- same while moving (higher = less smearing)
	clouds: { [string]: any }?, -- overrides for Clouds settings
	useRobloxClouds: boolean?, -- read cover/density from Terrain.Clouds and hide them
}

-- low discrepancy sequence for the sub pixel jitter
local function halton(index: number, base: number): number
	local result, f = 0, 1
	while index > 0 do
		f /= base
		result += f * (index % base)
		index //= base
	end
	return result
end

function CloudRenderer.start(options: Options?)
	local opts = options or {}
	local width = opts.width or 128
	local height = opts.height or 72
	local interlace = opts.interlace or 3
	local workerCount = opts.workers or 4
	local budget = opts.budget or 0.002
	local blendStill = opts.blendStill or 0.2
	local blendMoving = opts.blendMoving or 0.6

	local player = Players.LocalPlayer
	assert(player and RunService:IsClient(), "CloudRenderer only runs on the client")

	-- settings, optionally from the roblox clouds
	local robloxClouds = workspace.Terrain:FindFirstChildOfClass("Clouds")
	local settings
	if robloxClouds and opts.useRobloxClouds ~= false then
		settings = Clouds.fromRoblox(robloxClouds, opts.clouds)
	else
		settings = Clouds.new(opts.clouds)
	end
	local robloxWasEnabled = robloxClouds and robloxClouds.Enabled
	if robloxClouds then
		robloxClouds.Enabled = false
	end

	-- workers
	local resultEvent = Instance.new("BindableEvent")
	local template = script.Parent:FindFirstChild("CloudWorker") :: BaseScript
	local pool = Parallel.WorkerPool.new(template, workerCount, player:WaitForChild("PlayerScripts"), function(actor)
		local sky = Instance.new("ObjectValue")
		sky.Name = "ZaryaSky"
		sky.Value = script.Parent
		sky.Parent = actor

		local event = Instance.new("ObjectValue")
		event.Name = "ZaryaCloudEvent"
		event.Value = resultEvent
		event.Parent = actor
	end)
	for _, actor in pool.actors do
		while not actor:GetAttribute("ZaryaReady") do
			task.wait()
		end
	end

	-- the image on screen
	local editable = AssetService:CreateEditableImage({ Size = Vector2.new(width, height) })
	local history = buffer.create(width * height * 4) -- what's on screen, new rows blend into it

	local gui = Instance.new("ScreenGui")
	gui.Name = "ZaryaClouds"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = -10 -- under the rest of the ui

	local label = Instance.new("ImageLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.ImageContent = Content.fromObject(editable)
	label.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")

	local self = setmetatable({
		settings = settings,
		pool = pool,
		gui = gui,
		editable = editable,
		connections = {} :: { RBXScriptConnection },
		robloxClouds = robloxClouds,
		robloxWasEnabled = robloxWasEnabled,
	}, CloudRenderer)

	-- freecam (shift+p) hides every ScreenGui, the clouds are part of the world so keep them on
	-- checked every frame instead of on the changed signal, freecam sets it more than once
	table.insert(self.connections, RunService.Heartbeat:Connect(function()
		if not gui.Enabled then
			gui.Enabled = true
		end
	end))

	-- state of the frame being rendered
	local frame = 0
	local jobs: { [number]: any } = {}
	local queue: { any } = {} -- unfinished jobs waiting for the next frame
	local inFlight = 0
	local moving = false
	local blend = blendStill
	local lastCamera = CFrame.identity
	local startTime = os.clock()
	local rowBytes = width * 4

	local readu8, writeu8 = buffer.readu8, buffer.writeu8

	-- blends finished pixels into what's on screen
	local function blendPixels(job: any, done: number, pixels: buffer)
		for i = 0, done - 1 do
			local index = job.first + i
			local x = index % width
			local y = job.phase + (index // width) * interlace
			local base = (y * width + x) * 4
			local src = i * 4

			for c = 0, 3 do
				local old = readu8(history, base + c)
				local new = readu8(pixels, src + c)
				writeu8(history, base + c, (old + (new - old) * blend + 0.5) // 1)
			end

			-- while moving, the rows from the other interlace phases are from an old view,
			-- so copy this pixel down over them until they get redrawn
			if moving then
				for extra = 1, interlace - 1 do
					if y + extra < height then
						buffer.copy(history, base + extra * rowBytes, history, base, 4)
					end
				end
			end
		end
	end

	table.insert(self.connections, resultEvent.Event:Connect(function(id: number, jobFrame: number, done: number, rows: buffer)
		inFlight -= 1
		local job = jobs[id]
		if jobFrame ~= frame or not job then
			return
		end

		blendPixels(job, done, rows)

		-- ran out of time, the rest goes next frame
		if done < job.count then
			local rest = table.clone(job)
			rest.first = job.first + done
			rest.count = job.count - done
			table.insert(queue, rest)
		end

		if inFlight == 0 and #queue == 0 then
			editable:WritePixelsBuffer(Vector2.zero, Vector2.new(width, height), history)
		end
	end))

	table.insert(self.connections, RunService.RenderStepped:Connect(function()
		if inFlight > 0 then
			return
		end

		-- finish leftovers before starting something new
		if #queue > 0 then
			for _, job in queue do
				jobs[job.id] = job
				inFlight += 1
				pool:dispatch("pixels", job)
			end
			table.clear(queue)
			return
		end

		local camera = workspace.CurrentCamera
		local viewport = camera.ViewportSize
		local cameraCFrame = camera.CFrame
		moving = (cameraCFrame.Position - lastCamera.Position).Magnitude > 0.05
			or cameraCFrame.LookVector:Dot(lastCamera.LookVector) < 0.99999
		lastCamera = cameraCFrame
		blend = if moving then blendMoving else blendStill

		frame += 1
		local phase = frame % interlace
		local pixelsThisFrame = math.ceil((height - phase) / interlace) * width

		local shared = {
			width = width,
			height = height,
			camera = cameraCFrame,
			tanHalfFov = math.tan(math.rad(camera.FieldOfView / 2)),
			aspect = viewport.X / math.max(viewport.Y, 1),
			sunDir = LightingService:GetSunDirection(),
			time = os.clock() - startTime,
			frame = frame,
			budget = budget,
			jitterX = halton(frame % 16 + 1, 2) - 0.5,
			jitterY = halton(frame % 16 + 1, 3) - 0.5,
			clouds = self.settings,
		}

		table.clear(jobs)
		for index, range in Parallel.chunkRange(pixelsThisFrame, pool:size()) do
			local job = table.clone(shared)
			job.id = index
			job.phase = phase
			job.interlace = interlace
			job.first = range.first - 1
			job.count = range.last - range.first + 1
			jobs[index] = job
			inFlight += 1
			pool:dispatch("pixels", job)
		end
	end))

	return self
end

function CloudRenderer.stop(self: any)
	for _, connection in self.connections do
		connection:Disconnect()
	end
	self.pool:destroy()
	self.gui:Destroy()
	if self.robloxClouds then
		self.robloxClouds.Enabled = self.robloxWasEnabled
	end
end

return CloudRenderer

--!strict
-- draws the clouds over the screen every frame (client only)
--
--   local clouds = Zarya.Sky.CloudRenderer.start({ width = 160, height = 90 })
--   clouds:stop()
--
-- low res + interlacing because it's all cpu. each frame only some rows update.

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
	interlace: number?, -- 2 = half the rows each frame
	workers: number?,
	clouds: { [string]: any }?, -- overrides for Clouds settings
	useRobloxClouds: boolean?, -- read cover/density from Terrain.Clouds and hide them
}

function CloudRenderer.start(options: Options?)
	local opts = options or {}
	local width = opts.width or 160
	local height = opts.height or 90
	local interlace = opts.interlace or 2
	local workerCount = opts.workers or 8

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
	local pixels = buffer.create(width * height * 4)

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

	-- loop
	local frame = 0
	local inFlight = 0
	local startTime = os.clock()

	local moving = false
	local lastCamera = CFrame.identity

	table.insert(self.connections, resultEvent.Event:Connect(function(_id, start, stride, count, rows: buffer)
		local rowBytes = width * 4
		for k = 0, count - 1 do
			local y = start + k * stride
			buffer.copy(pixels, y * rowBytes, rows, k * rowBytes, rowBytes)

			-- when the camera moves the other rows are from an old view and show as stripes,
			-- so fill them with this row until they get redrawn
			if moving then
				for extra = 1, stride - 1 do
					if y + extra < height then
						buffer.copy(pixels, (y + extra) * rowBytes, rows, k * rowBytes, rowBytes)
					end
				end
			end
		end
		inFlight -= 1
		if inFlight == 0 then
			editable:WritePixelsBuffer(Vector2.zero, Vector2.new(width, height), pixels)
		end
	end))

	table.insert(self.connections, RunService.RenderStepped:Connect(function()
		if inFlight > 0 then
			return -- last frame isnt done yet, dont pile up work
		end

		local camera = workspace.CurrentCamera
		local viewport = camera.ViewportSize
		local cameraCFrame = camera.CFrame
		moving = (cameraCFrame.Position - lastCamera.Position).Magnitude > 0.05
			or cameraCFrame.LookVector:Dot(lastCamera.LookVector) < 0.99999
		lastCamera = cameraCFrame
		frame += 1
		local phase = frame % interlace
		local rowsThisFrame = math.ceil((height - phase) / interlace)

		local shared = {
			width = width,
			height = height,
			camera = camera.CFrame,
			tanHalfFov = math.tan(math.rad(camera.FieldOfView / 2)),
			aspect = viewport.X / math.max(viewport.Y, 1),
			sunDir = LightingService:GetSunDirection(),
			time = os.clock() - startTime,
			frame = frame,
			clouds = self.settings,
		}

		for index, range in Parallel.chunkRange(rowsThisFrame, pool:size()) do
			local job = table.clone(shared)
			job.id = index
			job.start = phase + (range.first - 1) * interlace
			job.stride = interlace
			job.count = range.last - range.first + 1
			inFlight += 1
			pool:dispatch("rows", job)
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

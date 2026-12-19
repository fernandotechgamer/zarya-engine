--!strict
-- renders rows of the cloud image inside an Actor
-- template, CloudRenderer clones it into actors
--
-- parallel work has to finish before the frame can end, so each job stops after
-- job.budget seconds and tells the renderer how many pixels it got through.
-- the rest gets sent again next frame.

local actor = script:GetActor()
if not actor then
	return
end

local skyFolder = (actor:WaitForChild("ZaryaSky") :: ObjectValue).Value :: Instance
local resultEvent = (actor:WaitForChild("ZaryaCloudEvent") :: ObjectValue).Value :: BindableEvent

-- found at runtime, see BakeWorker for why this goes through `load`
local load = require :: any
local Clouds = load(skyFolder:WaitForChild("Clouds"))
local Noise = load(skyFolder:WaitForChild("Noise"))
local Color = load((skyFolder.Parent :: Instance):WaitForChild("Util"):WaitForChild("Color"))

local tex = Noise.texture(1)
local params = RaycastParams.new()

local writeu8 = buffer.writeu8
local aces = Color.acesTonemap
local toByte = Color.linearToByte
local OCCLUSION_DISTANCE = 4000 -- past this, nothing realistically blocks the clouds

actor:BindToMessageParallel("pixels", function(job: any)
	local started = os.clock()
	local width, height = job.width, job.height
	local out = buffer.create(job.count * 4)

	local cf: CFrame = job.camera
	local origin = cf.Position
	local right, up, look = cf.RightVector, cf.UpVector, cf.LookVector
	local tanY = job.tanHalfFov
	local tanX = tanY * job.aspect
	local cs = job.clouds
	local jx, jy = job.jitterX, job.jitterY
	local first, phase, interlace = job.first, job.phase, job.interlace

	-- pixels are numbered across the rows of this interlace phase
	local done = 0
	for i = 0, job.count - 1 do
		local index = first + i
		local x = index % width
		local y = phase + (index // width) * interlace
		local u = (x + 0.5 + jx) / width * 2 - 1
		local v = 1 - (y + 0.5 + jy) / height * 2
		local dir = (look + right * (u * tanX) + up * (v * tanY)).Unit
		local o = i * 4

		local t0, t1 = Clouds.slab(cs, origin, dir)
		if t0 and t1 then
			-- stop at whatever is in the way, this is the occlusion
			if t0 < OCCLUSION_DISTANCE then
				local hit = workspace:Raycast(origin, dir * math.min(t1, OCCLUSION_DISTANCE), params)
				if hit then
					t1 = math.min(t1, hit.Distance)
				end
			end

			if t1 > t0 then
				local jitter = ((x * 7 + y * 13 + job.frame * 5) % 16) / 16
				local r, g, b, transmittance = Clouds.march(cs, tex, origin, dir, t0, t1, job.sunDir, job.time, jitter)
				local alpha = 1 - transmittance
				if alpha > 0.004 then
					writeu8(out, o, toByte(aces(r)))
					writeu8(out, o + 1, toByte(aces(g)))
					writeu8(out, o + 2, toByte(aces(b)))
					writeu8(out, o + 3, math.clamp(alpha * 255 + 0.5, 0, 255) // 1)
				end
			end
		end

		done = i + 1
		if done % 16 == 0 and os.clock() - started > job.budget then
			break
		end
	end

	task.synchronize()
	resultEvent:Fire(job.id, job.frame, done, out)
end)

actor:SetAttribute("ZaryaReady", true)

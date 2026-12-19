--!strict
-- renders rows of the cloud image inside an Actor
-- template, CloudRenderer clones it into actors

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

actor:BindToMessageParallel("rows", function(job: any)
	local width, height = job.width, job.height
	local out = buffer.create(job.count * width * 4)

	local cf: CFrame = job.camera
	local origin = cf.Position
	local right, up, look = cf.RightVector, cf.UpVector, cf.LookVector
	local tanY = job.tanHalfFov
	local tanX = tanY * job.aspect
	local cs = job.clouds

	for k = 0, job.count - 1 do
		local y = job.start + k * job.stride
		local v = 1 - (y + 0.5) / height * 2

		for x = 0, width - 1 do
			local u = (x + 0.5) / width * 2 - 1
			local dir = (look + right * (u * tanX) + up * (v * tanY)).Unit
			local o = (k * width + x) * 4

			local t0, t1 = Clouds.slab(cs, origin, dir)
			if t0 and t1 then
				-- stop at whatever is in the way, this is the occlusion
				local hit = workspace:Raycast(origin, dir * t1, params)
				if hit then
					t1 = hit.Distance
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
		end
	end

	task.synchronize()
	resultEvent:Fire(job.id, job.start, job.stride, job.count, out)
end)

actor:SetAttribute("ZaryaReady", true)

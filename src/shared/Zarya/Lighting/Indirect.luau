--!strict
-- bounce light (the radiosity part)
-- each patch shoots rays over its hemisphere, and whatever surface the ray hits
-- gives back the light it had from the previous pass. do it twice and you get 2 bounces.

local Util = script.Parent.Parent.Util
local ImageBuffer = require(Util.ImageBuffer)
local Sampling = require(Util.Sampling)
local Surface = require(script.Parent.Surface)
local Sky = require(script.Parent.Parent.Sky)

type ImageBuffer = ImageBuffer.ImageBuffer
type Face = Surface.Face

export type FaceRecord = {
	face: Face,
	direct: ImageBuffer, -- direct light * albedo, never changes
	current: ImageBuffer, -- latest result, what bounces read from
}

export type PartRecord = {
	part: BasePart,
	albedo: Vector3,
	faces: { FaceRecord },
}

export type Settings = {
	bounceSamples: number,
	bounceDistance: number,
	skyColor: Vector3,
	sky: Sky.Settings?, -- if set, used instead of skyColor
	sunDirection: Vector3,
}

local Indirect = {}

local SURFACE_OFFSET = 0.05

local cosineHemisphereAround = Sampling.cosineHemisphereAround
local hammersley = Sampling.hammersley
local floor = math.floor
local clamp = math.clamp

-- which face of the part did the ray hit (the one whose normal matches best)
local function faceFromNormal(record: PartRecord, normal: Vector3): FaceRecord
	local best = record.faces[1]
	local bestDot = -2
	for _, faceRecord in record.faces do
		local d = faceRecord.face.normal:Dot(normal)
		if d > bestDot then
			best, bestDot = faceRecord, d
		end
	end
	return best
end

-- light stored on a surface at a world position
local function lookup(record: PartRecord, position: Vector3, normal: Vector3): (number, number, number)
	local faceRecord = faceFromNormal(record, normal)
	local face = faceRecord.face
	local offset = position - face.center

	local u = offset:Dot(face.right) / face.width + 0.5
	local v = 0.5 - offset:Dot(face.up) / face.height
	local x = clamp(floor(u * face.resX), 0, face.resX - 1)
	local y = clamp(floor(v * face.resY), 0, face.resY - 1)

	return faceRecord.current:get(x, y)
end

-- average light coming in to this point from the hemisphere
-- cosine sampling means a plain average is already the right weight
function Indirect.gather(
	position: Vector3,
	normal: Vector3,
	records: { [BasePart]: PartRecord },
	settings: Settings,
	params: RaycastParams,
	rng: Random
): Vector3
	local origin = position + normal * SURFACE_OFFSET
	local samples = settings.bounceSamples
	local jitter = rng:NextNumber()
	local r, g, b = 0, 0, 0

	for i = 0, samples - 1 do
		local u1, u2 = hammersley(i, samples)
		local direction = cosineHemisphereAround(normal, u1, (u2 + jitter) % 1)
		local hit = workspace:Raycast(origin, direction * settings.bounceDistance, params)

		if hit then
			local record = records[hit.Instance :: BasePart]
			if record then
				local hr, hg, hb = lookup(record, hit.Position, hit.Normal)
				r += hr
				g += hg
				b += hb
			end
		else
			local sky = if settings.sky then Sky.sample(settings.sky, direction, settings.sunDirection) else settings.skyColor
			r += sky.X
			g += sky.Y
			b += sky.Z
		end
	end

	return Vector3.new(r, g, b) / samples
end

return Indirect

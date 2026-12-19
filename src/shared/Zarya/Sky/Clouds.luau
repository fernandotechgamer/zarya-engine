--!strict
-- volumetric clouds, raymarched on the cpu
-- beer's law for light dying inside the cloud, powder for the dark edges,
-- and a short march toward the sun for self shadowing.
-- everything here is pure math so workers can run it.

local Noise = require(script.Parent.Noise)

local Clouds = {}

export type Settings = {
	bottom: number, -- altitude of the cloud layer in studs
	top: number,
	coverage: number, -- 0 = clear sky, 1 = overcast
	density: number, -- how thick the cloud is per stud
	scale: number, -- size of the big shapes (smaller = bigger clouds)
	detailScale: number,
	detailStrength: number,
	wind: Vector3, -- studs per second
	steps: number,
	lightSteps: number,
	lightStepLength: number,
	maxDistance: number,
	sunColor: Vector3,
	ambientColor: Vector3,
	powder: number, -- 0 = no dark edges, 1 = full
	forwardScatter: number, -- silver lining when you look toward the sun
	backScatter: number,
	scatterMix: number,
}

local defaults: Settings = {
	bottom = 400,
	top = 1000,
	coverage = 0.5,
	density = 0.06,
	scale = 1 / 900,
	detailScale = 1 / 220,
	detailStrength = 0.35,
	wind = Vector3.new(12, 0, 4),
	steps = 24,
	lightSteps = 3,
	lightStepLength = 80,
	maxDistance = 7000,
	sunColor = Vector3.new(3, 2.85, 2.6),
	ambientColor = Vector3.new(0.45, 0.55, 0.7),
	powder = 0.7,
	forwardScatter = 0.75,
	backScatter = -0.25,
	scatterMix = 0.7,
}
Clouds.defaults = defaults

function Clouds.new(overrides: { [string]: any }?): Settings
	local settings = table.clone(defaults)
	if overrides then
		for key, value in overrides do
			(settings :: any)[key] = value
		end
	end
	return settings
end

-- takes cover/density/color from a roblox Clouds instance, like the default clouds
function Clouds.fromRoblox(clouds: Clouds, overrides: { [string]: any }?): Settings
	local settings = Clouds.new(overrides)
	settings.coverage = clouds.Cover
	settings.density = 0.01 + clouds.Density * 0.05
	local c = clouds.Color
	settings.ambientColor = settings.ambientColor * Vector3.new(c.R, c.G, c.B)
	return settings
end

local exp = math.exp
local max = math.max
local fbm = Noise.fbm
local sample = Noise.sample
local INV_4PI = 1 / (4 * math.pi)

-- henyey-greenstein, scaled so 1 = same in every direction
local function hg(cosTheta: number, g: number): number
	local g2 = g * g
	return (1 - g2) / ((1 + g2 - 2 * g * cosTheta) ^ 1.5) * (4 * math.pi) * INV_4PI
end

-- cheap = fewer octaves and no detail, good enough for the shadow march
local function density(cs: Settings, tex: buffer, x: number, y: number, z: number, time: number, cheap: boolean?): number
	local h = (y - cs.bottom) / (cs.top - cs.bottom)
	if h <= 0 or h >= 1 then
		return 0
	end

	-- rounder bottoms, softer tops
	local shape = math.min(h * 4, 1) * (1 - h) * (1 - h) * 1.8

	local wx, wz = x + cs.wind.X * time, z + cs.wind.Z * time
	local s = cs.scale
	local base = fbm(tex, wx * s, y * s, wz * s, if cheap then 2 else 3)
	local d = (base - (1 - cs.coverage)) * shape
	if d <= 0 then
		return 0
	end
	if cheap then
		return d * cs.density
	end

	-- eat away at the edges with small noise
	local ds = cs.detailScale
	local detail = sample(tex, wx * ds + 7.3, y * ds, wz * ds + 3.1)
	d -= detail * cs.detailStrength * (1 - d)
	return if d > 0 then d * cs.density else 0
end

-- where does the ray enter and leave the cloud layer. nil if it never does
function Clouds.slab(cs: Settings, origin: Vector3, dir: Vector3): (number?, number?)
	local oy, dy = origin.Y, dir.Y
	local t0, t1

	if math.abs(dy) < 1e-5 then
		if oy < cs.bottom or oy > cs.top then
			return nil, nil
		end
		t0, t1 = 0, cs.maxDistance
	else
		local a = (cs.bottom - oy) / dy
		local b = (cs.top - oy) / dy
		t0, t1 = math.min(a, b), math.max(a, b)
	end

	t0 = max(t0, 0)
	t1 = math.min(t1, cs.maxDistance)
	if t1 <= t0 then
		return nil, nil
	end
	return t0, t1
end

-- marches from t0 to t1, returns the light the cloud adds (r, g, b)
-- and how much of the background still shows through (transmittance)
function Clouds.march(
	cs: Settings,
	tex: buffer,
	origin: Vector3,
	dir: Vector3,
	t0: number,
	t1: number,
	sunDir: Vector3,
	time: number,
	jitter: number
): (number, number, number, number)
	local steps = cs.steps
	local stepLength = (t1 - t0) / steps
	local transmittance = 1
	local r, g, b = 0, 0, 0

	local cosTheta = dir:Dot(sunDir)
	local phase = hg(cosTheta, cs.forwardScatter) * cs.scatterMix + hg(cosTheta, cs.backScatter) * (1 - cs.scatterMix)

	local sun, amb = cs.sunColor, cs.ambientColor
	local ox, oy, oz = origin.X, origin.Y, origin.Z
	local dx, dy, dz = dir.X, dir.Y, dir.Z
	local sx, sy, sz = sunDir.X, sunDir.Y, sunDir.Z
	local lightSteps, lightLength = cs.lightSteps, cs.lightStepLength

	local t = t0 + stepLength * jitter
	for _ = 1, steps do
		local px, py, pz = ox + dx * t, oy + dy * t, oz + dz * t
		local d = density(cs, tex, px, py, pz, time)

		if d > 0 then
			-- how much cloud is between here and the sun
			local opticalDepth = 0
			for i = 1, lightSteps do
				local lt = lightLength * (i - 0.5)
				opticalDepth += density(cs, tex, px + sx * lt, py + sy * lt, pz + sz * lt, time, true) * lightLength
			end

			local beer = exp(-opticalDepth)
			local powder = 1 - exp(-opticalDepth * 2 - d * 40)
			local light = beer * (1 - cs.powder + cs.powder * powder) * phase

			local h = (py - cs.bottom) / (cs.top - cs.bottom)
			local ambient = 0.4 + 0.6 * h -- tops see more sky than bottoms

			local stepTransmittance = exp(-d * stepLength)
			local absorbed = transmittance * (1 - stepTransmittance)
			r += (sun.X * light + amb.X * ambient) * absorbed
			g += (sun.Y * light + amb.Y * ambient) * absorbed
			b += (sun.Z * light + amb.Z * ambient) * absorbed

			transmittance *= stepTransmittance
			if transmittance < 0.02 then
				break
			end
			t += stepLength
		else
			-- empty air, take a bigger step
			t += stepLength * 2
		end

		if t > t1 then
			break
		end
	end

	-- far clouds fade into the haze
	local fade = math.clamp(1 - t0 / cs.maxDistance, 0, 1)
	fade *= fade
	-- color comes back un-premultiplied (what an ImageLabel wants), fade only touches alpha
	local opacity = 1 - transmittance
	local scale = if opacity > 0 then 1 / opacity else 0
	return r * scale, g * scale, b * scale, 1 - opacity * fade
end

return Clouds

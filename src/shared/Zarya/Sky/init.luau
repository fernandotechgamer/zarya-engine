--!strict
-- sky and fog
-- the sky is just numbers so it can be sent to workers. Sky.sample gives the light
-- coming from a direction, bounce rays that dont hit anything use it.

local Sky = {}

export type Settings = {
	zenith: Vector3, -- straight up
	horizon: Vector3,
	ground: Vector3, -- rays going down that hit nothing (far ground)
	sunGlow: Vector3, -- extra light around the sun
	sunGlowSharpness: number, -- higher = smaller glow
	intensity: number,
}

-- a clear afternoon, all linear
local defaults: Settings = {
	zenith = Vector3.new(0.10, 0.22, 0.55),
	horizon = Vector3.new(0.55, 0.68, 0.85),
	ground = Vector3.new(0.10, 0.09, 0.08),
	sunGlow = Vector3.new(1.0, 0.85, 0.6),
	sunGlowSharpness = 8,
	intensity = 1,
}
Sky.defaults = defaults

Sky.Noise = require(script.Noise)
Sky.Clouds = require(script.Clouds)
Sky.CloudRenderer = require(script.CloudRenderer)

function Sky.new(overrides: { [string]: any }?): Settings
	local sky = table.clone(defaults)
	if overrides then
		for key, value in overrides do
			(sky :: any)[key] = value
		end
	end
	return sky
end

function Sky.sample(sky: Settings, direction: Vector3, sunDirection: Vector3): Vector3
	local y = direction.Y
	if y <= 0 then
		return sky.ground * sky.intensity
	end

	-- most of the blue is near the top, horizon stays pale
	local t = 1 - (1 - y) ^ 3
	local color = sky.horizon:Lerp(sky.zenith, t)

	local facing = direction:Dot(sunDirection)
	if facing > 0 then
		color += sky.sunGlow * (facing ^ sky.sunGlowSharpness)
	end

	return color * sky.intensity
end

return Sky

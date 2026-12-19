--!strict
-- direct light on one patch: light falloff, spot cones, shadow rays
-- returns irradiance (light hitting the surface), multiply by albedo after

local LightingService = game:GetService("Lighting")

local Util = script.Parent.Parent.Util
local Math = require(Util.Math)
local Sampling = require(Util.Sampling)
local Lights = require(script.Parent.Lights)

type Light = Lights.Light

export type Settings = {
	shadowSamples: number,
	lightIntensity: number,
	sun: boolean,
	sunIntensity: number,
	sunColor: Vector3,
}

local Direct = {}

local SURFACE_OFFSET = 0.05 -- push ray origins off the surface so they dont hit it
local SUN_DISTANCE = 2000

local falloff = Math.lightFalloff
local smoothstep = Math.smoothstep
local hammersley = Sampling.hammersley
local pointOnSphere = Sampling.pointOnSphere

-- how much of the light can this point see (0 to 1)
local function visibility(origin: Vector3, light: Light, settings: Settings, params: RaycastParams, rng: Random): number
	if not light.shadows then
		return 1
	end

	if light.radius <= 0 then
		return if workspace:Raycast(origin, light.position - origin, params) then 0 else 1
	end

	-- area light: shoot rays at random points on the light, count how many get through
	local samples = settings.shadowSamples
	local jitter = rng:NextNumber() -- rotates the pattern per pixel, blur cleans it up
	local blocked = 0
	for i = 0, samples - 1 do
		local u1, u2 = hammersley(i, samples)
		local target = pointOnSphere(light.position, light.radius, u1, (u2 + jitter) % 1)
		if workspace:Raycast(origin, target - origin, params) then
			blocked += 1
		end
	end
	return 1 - blocked / samples
end

function Direct.shade(position: Vector3, normal: Vector3, lights: { Light }, settings: Settings, params: RaycastParams, rng: Random): Vector3
	local origin = position + normal * SURFACE_OFFSET
	local total = Vector3.zero

	for _, light in lights do
		local toLight = light.position - origin
		local distance = toLight.Magnitude
		if distance > light.range or distance < 1e-4 then
			continue
		end

		local direction = toLight / distance
		local nDotL = normal:Dot(direction)
		if nDotL <= 0 then
			continue
		end

		local cone = 1
		if light.kind == "spot" then
			cone = smoothstep(light.cosOuter, light.cosInner, (-direction):Dot(light.direction))
			if cone <= 0 then
				continue
			end
		end

		local strength = nDotL * cone * falloff(distance, light.range) * settings.lightIntensity
		if strength <= 1e-4 then
			continue
		end

		local visible = visibility(origin, light, settings, params, rng)
		if visible > 0 then
			total += light.color * (strength * visible)
		end
	end

	if settings.sun then
		local sunDirection = LightingService:GetSunDirection()
		local nDotL = normal:Dot(sunDirection)
		if nDotL > 0 and not workspace:Raycast(origin, sunDirection * SUN_DISTANCE, params) then
			total += settings.sunColor * (nDotL * settings.sunIntensity)
		end
	end

	return total
end

return Direct

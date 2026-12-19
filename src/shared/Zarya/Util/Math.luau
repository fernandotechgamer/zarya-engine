--!strict
-- math stuff used everywhere

local Math = {}

local sqrt = math.sqrt
local max = math.max
local min = math.min

Math.EPSILON = 1e-5
Math.PI = math.pi
Math.TAU = math.pi * 2
Math.INV_PI = 1 / math.pi

-- scalars
function Math.clamp01(x: number): number
	return if x < 0 then 0 elseif x > 1 then 1 else x
end

function Math.lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

function Math.inverseLerp(a: number, b: number, x: number): number
	if a == b then
		return 0
	end
	return (x - a) / (b - a)
end

function Math.remap(x: number, inMin: number, inMax: number, outMin: number, outMax: number): number
	return outMin + (x - inMin) * (outMax - outMin) / (inMax - inMin)
end

function Math.smoothstep(edge0: number, edge1: number, x: number): number
	local t = Math.clamp01((x - edge0) / (edge1 - edge0))
	return t * t * (3 - 2 * t)
end

-- vectors
function Math.reflect(direction: Vector3, normal: Vector3): Vector3
	return direction - normal * (2 * direction:Dot(normal))
end

function Math.safeUnit(v: Vector3, fallback: Vector3?): Vector3
	local length = v.Magnitude
	if length < Math.EPSILON then
		return fallback or Vector3.yAxis
	end
	return v / length
end

function Math.lerpVector(a: Vector3, b: Vector3, t: number): Vector3
	return a + (b - a) * t
end

-- tangent + bitangent from a normal (duff et al 2017)
function Math.orthonormalBasis(normal: Vector3): (Vector3, Vector3)
	local nx, ny, nz = normal.X, normal.Y, normal.Z
	local sign = if nz >= 0 then 1 else -1
	local a = -1 / (sign + nz)
	local b = nx * ny * a

	local tangent = Vector3.new(1 + sign * nx * nx * a, sign * b, -sign * nx)
	local bitangent = Vector3.new(b, sign + ny * ny * a, -ny)
	return tangent, bitangent
end

-- tangent space to world, Z is the normal
function Math.tangentToWorld(local_: Vector3, normal: Vector3): Vector3
	local tangent, bitangent = Math.orthonormalBasis(normal)
	return tangent * local_.X + bitangent * local_.Y + normal * local_.Z
end

-- light falloff
-- inverse square but it actually hits 0 at the radius (same as unreal)
function Math.lightFalloff(distance: number, radius: number): number
	local ratio = distance / radius
	local window = Math.clamp01(1 - ratio * ratio * ratio * ratio)
	return (window * window) / max(distance * distance, 0.01)
end

-- beer's law, for the clouds/fog later
function Math.beerLambert(density: number, distance: number): number
	return math.exp(-density * distance)
end

-- ray tests
-- returns near, far or nil if it misses
function Math.rayBox(origin: Vector3, inverseDirection: Vector3, boxMin: Vector3, boxMax: Vector3): (number?, number?)
	local t1 = (boxMin - origin) * inverseDirection
	local t2 = (boxMax - origin) * inverseDirection

	local tNear = max(min(t1.X, t2.X), min(t1.Y, t2.Y), min(t1.Z, t2.Z))
	local tFar = min(max(t1.X, t2.X), max(t1.Y, t2.Y), max(t1.Z, t2.Z))

	if tFar < max(tNear, 0) then
		return nil, nil
	end
	return tNear, tFar
end

function Math.raySphere(origin: Vector3, direction: Vector3, center: Vector3, radius: number): number?
	local offset = origin - center
	local b = offset:Dot(direction)
	local c = offset:Dot(offset) - radius * radius
	local discriminant = b * b - c
	if discriminant < 0 then
		return nil
	end

	local root = sqrt(discriminant)
	local t = -b - root
	if t < 0 then
		t = -b + root
	end
	return if t >= 0 then t else nil
end

return Math

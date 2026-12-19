--!strict
-- random directions/points for light sampling and bounces
-- takes u1 u2 (0-1) so you can use random or hammersley

local Sampling = {}

local sqrt = math.sqrt
local cos = math.cos
local sin = math.sin
local TAU = math.pi * 2

local Math = require(script.Parent.Math)

-- cosine weighted around +Z, good for diffuse
function Sampling.cosineHemisphere(u1: number, u2: number): Vector3
	local r = sqrt(u1)
	local phi = TAU * u2
	return Vector3.new(r * cos(phi), r * sin(phi), sqrt(math.max(0, 1 - u1)))
end

function Sampling.cosineHemisphereAround(normal: Vector3, u1: number, u2: number): Vector3
	return Math.tangentToWorld(Sampling.cosineHemisphere(u1, u2), normal)
end

function Sampling.uniformSphere(u1: number, u2: number): Vector3
	local z = 1 - 2 * u1
	local r = sqrt(math.max(0, 1 - z * z))
	local phi = TAU * u2
	return Vector3.new(r * cos(phi), r * sin(phi), z)
end

-- concentric disk (shirley)
function Sampling.concentricDisk(u1: number, u2: number): (number, number)
	local x = 2 * u1 - 1
	local y = 2 * u2 - 1
	if x == 0 and y == 0 then
		return 0, 0
	end

	local r, theta
	if math.abs(x) > math.abs(y) then
		r = x
		theta = (math.pi / 4) * (y / x)
	else
		r = y
		theta = (math.pi / 2) - (math.pi / 4) * (x / y)
	end
	return r * cos(theta), r * sin(theta)
end

-- for soft shadows from sphere lights
function Sampling.pointOnSphere(center: Vector3, radius: number, u1: number, u2: number): Vector3
	return center + Sampling.uniformSphere(u1, u2) * radius
end

-- hammersley
local function radicalInverseBase2(index: number): number
	local bits = bit32.bor(bit32.lshift(index, 16), bit32.rshift(index, 16))
	bits = bit32.bor(bit32.lshift(bit32.band(bits, 0x55555555), 1), bit32.rshift(bit32.band(bits, 0xAAAAAAAA), 1))
	bits = bit32.bor(bit32.lshift(bit32.band(bits, 0x33333333), 2), bit32.rshift(bit32.band(bits, 0xCCCCCCCC), 2))
	bits = bit32.bor(bit32.lshift(bit32.band(bits, 0x0F0F0F0F), 4), bit32.rshift(bit32.band(bits, 0xF0F0F0F0), 4))
	bits = bit32.bor(bit32.lshift(bit32.band(bits, 0x00FF00FF), 8), bit32.rshift(bit32.band(bits, 0xFF00FF00), 8))
	return bits * 2.3283064365386963e-10 -- / 2^32
end

function Sampling.hammersley(index: number, count: number): (number, number)
	return index / count, radicalInverseBase2(index)
end

-- give each worker its own
function Sampling.newRandom(seed: number?): Random
	return Random.new(seed or os.clock() * 1e6)
end

return Sampling

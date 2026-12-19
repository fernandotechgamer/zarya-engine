--!strict
-- tiling 3d value noise stored in a buffer (32x32x32 floats)
-- way faster than hashing every sample, and every worker builds the same one from the seed

local Noise = {}

local SIZE = 32
local MASK = SIZE - 1

local floor = math.floor
local band = bit32.band
local readf32 = buffer.readf32

function Noise.texture(seed: number): buffer
	local rng = Random.new(seed)
	local data = buffer.create(SIZE * SIZE * SIZE * 4)
	for i = 0, SIZE * SIZE * SIZE - 1 do
		buffer.writef32(data, i * 4, rng:NextNumber())
	end
	return data
end

-- smooth value noise, 0..1. one unit = one cell, wraps every 32 units
function Noise.sample(tex: buffer, x: number, y: number, z: number): number
	local xi, yi, zi = floor(x), floor(y), floor(z)
	local fx, fy, fz = x - xi, y - yi, z - zi
	fx = fx * fx * (3 - 2 * fx)
	fy = fy * fy * (3 - 2 * fy)
	fz = fz * fz * (3 - 2 * fz)

	local x0, y0, z0 = band(xi, MASK), band(yi, MASK), band(zi, MASK)
	local x1, y1, z1 = band(xi + 1, MASK), band(yi + 1, MASK), band(zi + 1, MASK)

	local r00 = (z0 * SIZE + y0) * SIZE
	local r10 = (z0 * SIZE + y1) * SIZE
	local r01 = (z1 * SIZE + y0) * SIZE
	local r11 = (z1 * SIZE + y1) * SIZE

	local a = readf32(tex, (r00 + x0) * 4)
	local b = readf32(tex, (r00 + x1) * 4)
	local c = readf32(tex, (r10 + x0) * 4)
	local d = readf32(tex, (r10 + x1) * 4)
	local e = readf32(tex, (r01 + x0) * 4)
	local f = readf32(tex, (r01 + x1) * 4)
	local g = readf32(tex, (r11 + x0) * 4)
	local h = readf32(tex, (r11 + x1) * 4)

	local ab = a + (b - a) * fx
	local cd = c + (d - c) * fx
	local ef = e + (f - e) * fx
	local gh = g + (h - g) * fx
	local near = ab + (cd - ab) * fy
	local far = ef + (gh - ef) * fy
	return near + (far - near) * fz
end

-- a few octaves stacked, 0..1
function Noise.fbm(tex: buffer, x: number, y: number, z: number, octaves: number): number
	local sum, amplitude, total = 0, 0.5, 0
	for _ = 1, octaves do
		sum += Noise.sample(tex, x, y, z) * amplitude
		total += amplitude
		x, y, z = x * 2.03, y * 2.03, z * 2.03
		amplitude *= 0.5
	end
	return sum / total
end

return Noise

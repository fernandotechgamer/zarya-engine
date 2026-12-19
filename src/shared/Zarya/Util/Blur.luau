--!strict
-- gaussian blur, used to clean up noise in the lightmaps
-- done as 2 passes (horizontal then vertical) cause it's way faster than one 2d pass

local ImageBuffer = require(script.Parent.ImageBuffer)

local readf32 = buffer.readf32
local writef32 = buffer.writef32
local exp = math.exp
local clamp = math.clamp

type ImageBuffer = ImageBuffer.ImageBuffer

local Blur = {}

-- cache kernels, we keep using the same radius anyway
local kernelCache: { [string]: { number } } = {}

function Blur.gaussianKernel(radius: number, sigma: number?): { number }
	local s = sigma or math.max(radius / 2, 0.5)
	local key = radius .. ":" .. s
	local cached = kernelCache[key]
	if cached then
		return cached
	end

	local weights = table.create(radius * 2 + 1, 0) :: { number }
	local total = 0
	for i = -radius, radius do
		local w = exp(-(i * i) / (2 * s * s))
		weights[i + radius + 1] = w
		total += w
	end
	for i = 1, #weights do
		weights[i] /= total
	end

	kernelCache[key] = weights
	return weights
end

-- edges just repeat the border pixel
local function blurPass(source: ImageBuffer, target: ImageBuffer, kernel: { number }, radius: number, horizontal: boolean)
	local width, height = source.width, source.height
	local src, dst = source.data, target.data
	local maxX, maxY = width - 1, height - 1

	for y = 0, maxY do
		for x = 0, maxX do
			local r, g, b = 0, 0, 0

			for k = -radius, radius do
				local sx, sy
				if horizontal then
					sx, sy = clamp(x + k, 0, maxX), y
				else
					sx, sy = x, clamp(y + k, 0, maxY)
				end

				local o = (sy * width + sx) * 12
				local w = kernel[k + radius + 1]
				r += readf32(src, o) * w
				g += readf32(src, o + 4) * w
				b += readf32(src, o + 8) * w
			end

			local o = (y * width + x) * 12
			writef32(dst, o, r)
			writef32(dst, o + 4, g)
			writef32(dst, o + 8, b)
		end
	end
end

-- blurs in place. pass a scratch buffer if you blur a lot so it doesnt allocate every time
function Blur.gaussian(image: ImageBuffer, radius: number, sigma: number?, scratch: ImageBuffer?)
	if radius <= 0 then
		return
	end

	local kernel = Blur.gaussianKernel(radius, sigma)
	local temp = scratch or ImageBuffer.new(image.width, image.height)

	blurPass(image, temp, kernel, radius, true)
	blurPass(temp, image, kernel, radius, false)
end

return Blur

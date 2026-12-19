--!strict
-- float rgb image in a buffer (3 f32 per pixel)
-- lighting gets added up here, then converted to rgba8 for the EditableImage at the end

local Color = require(script.Parent.Color)

local readf32 = buffer.readf32
local writef32 = buffer.writef32
local writeu8 = buffer.writeu8

local BYTES_PER_PIXEL = 12

local ImageBuffer = {}
ImageBuffer.__index = ImageBuffer

export type ImageBuffer = typeof(setmetatable(
	{} :: {
		width: number,
		height: number,
		data: buffer,
	},
	ImageBuffer
))

function ImageBuffer.new(width: number, height: number): ImageBuffer
	return setmetatable({
		width = width,
		height = height,
		data = buffer.create(width * height * BYTES_PER_PIXEL),
	}, ImageBuffer)
end

-- wraps an existing buffer (like one that came back from a worker)
function ImageBuffer.fromBuffer(width: number, height: number, data: buffer): ImageBuffer
	return setmetatable({
		width = width,
		height = height,
		data = data,
	}, ImageBuffer)
end

-- x and y start at 0
local function offsetOf(self: ImageBuffer, x: number, y: number): number
	return (y * self.width + x) * BYTES_PER_PIXEL
end

function ImageBuffer.get(self: ImageBuffer, x: number, y: number): (number, number, number)
	local o = offsetOf(self, x, y)
	return readf32(self.data, o), readf32(self.data, o + 4), readf32(self.data, o + 8)
end

function ImageBuffer.set(self: ImageBuffer, x: number, y: number, r: number, g: number, b: number)
	local o = offsetOf(self, x, y)
	writef32(self.data, o, r)
	writef32(self.data, o + 4, g)
	writef32(self.data, o + 8, b)
end

function ImageBuffer.add(self: ImageBuffer, x: number, y: number, r: number, g: number, b: number)
	local o = offsetOf(self, x, y)
	local data = self.data
	writef32(data, o, readf32(data, o) + r)
	writef32(data, o + 4, readf32(data, o + 4) + g)
	writef32(data, o + 8, readf32(data, o + 8) + b)
end

function ImageBuffer.fill(self: ImageBuffer, r: number, g: number, b: number)
	local data = self.data
	for o = 0, buffer.len(data) - 1, BYTES_PER_PIXEL do
		writef32(data, o, r)
		writef32(data, o + 4, g)
		writef32(data, o + 8, b)
	end
end

-- add N samples then scale by 1/N to average
function ImageBuffer.scale(self: ImageBuffer, factor: number)
	local data = self.data
	for o = 0, buffer.len(data) - 4, 4 do
		writef32(data, o, readf32(data, o) * factor)
	end
end

function ImageBuffer.clone(self: ImageBuffer): ImageBuffer
	local copy = ImageBuffer.new(self.width, self.height)
	buffer.copy(copy.data, 0, self.data)
	return copy
end

-- set tonemap to false if the data is already 0..1
function ImageBuffer.toRGBA8(self: ImageBuffer, exposure: number?, tonemap: boolean?): buffer
	local scale = exposure or 1
	local useTonemap = tonemap ~= false
	local pixelCount = self.width * self.height
	local out = buffer.create(pixelCount * 4)
	local src = self.data

	local aces = Color.acesTonemap
	local toByte = Color.linearToByte

	for i = 0, pixelCount - 1 do
		local s = i * BYTES_PER_PIXEL
		local d = i * 4
		local r = readf32(src, s) * scale
		local g = readf32(src, s + 4) * scale
		local b = readf32(src, s + 8) * scale

		if useTonemap then
			r, g, b = aces(r), aces(g), aces(b)
		end

		writeu8(out, d, toByte(r))
		writeu8(out, d + 1, toByte(g))
		writeu8(out, d + 2, toByte(b))
		writeu8(out, d + 3, 255)
	end

	return out
end

function ImageBuffer.writeTo(self: ImageBuffer, image: EditableImage, exposure: number?, tonemap: boolean?)
	image:WritePixelsBuffer(Vector2.zero, Vector2.new(self.width, self.height), self:toRGBA8(exposure, tonemap))
end

return ImageBuffer

--!strict
-- do all the lighting math in linear, roblox colors are srgb
-- if stuff looks washed out you probably forgot to convert somewhere

local Color = {}

local clamp = math.clamp

function Color.srgbToLinear(c: number): number
	if c <= 0.04045 then
		return c / 12.92
	end
	return ((c + 0.055) / 1.055) ^ 2.4
end

function Color.linearToSrgb(c: number): number
	if c <= 0.0031308 then
		return c * 12.92
	end
	return 1.055 * c ^ (1 / 2.4) - 0.055
end

-- lookup table so we dont call ^2.4 for every texture pixel
local SRGB_BYTE_TO_LINEAR = table.create(256, 0) :: { number }
for i = 0, 255 do
	SRGB_BYTE_TO_LINEAR[i + 1] = Color.srgbToLinear(i / 255)
end

function Color.byteToLinear(byte: number): number
	return SRGB_BYTE_TO_LINEAR[byte + 1]
end

function Color.linearToByte(c: number): number
	return clamp(Color.linearToSrgb(clamp(c, 0, 1)) * 255 + 0.5, 0, 255) // 1
end

-- colors as Vector3 so we can just do math on them

function Color.toLinear(color: Color3): Vector3
	return Vector3.new(Color.srgbToLinear(color.R), Color.srgbToLinear(color.G), Color.srgbToLinear(color.B))
end

function Color.fromLinear(rgb: Vector3): Color3
	return Color3.new(
		Color.linearToSrgb(clamp(rgb.X, 0, 1)),
		Color.linearToSrgb(clamp(rgb.Y, 0, 1)),
		Color.linearToSrgb(clamp(rgb.Z, 0, 1))
	)
end

function Color.luminance(rgb: Vector3): number
	return rgb.X * 0.2126 + rgb.Y * 0.7152 + rgb.Z * 0.0722
end

-- aces tonemap (narkowicz version)
function Color.acesTonemap(x: number): number
	return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0, 1)
end

function Color.acesTonemapRGB(rgb: Vector3): Vector3
	return Vector3.new(Color.acesTonemap(rgb.X), Color.acesTonemap(rgb.Y), Color.acesTonemap(rgb.Z))
end

-- kelvin to rgb. 2700 = warm bulb, 6500 = daylight
function Color.fromKelvin(kelvin: number): Vector3
	local t = clamp(kelvin, 1000, 40000) / 100
	local r, g, b

	if t <= 66 then
		r = 255
		g = 99.4708025861 * math.log(t) - 161.1195681661
		b = if t <= 19 then 0 else 138.5177312231 * math.log(t - 10) - 305.0447927307
	else
		r = 329.698727446 * (t - 60) ^ -0.1332047592
		g = 288.1221695283 * (t - 60) ^ -0.0755148492
		b = 255
	end

	return Vector3.new(
		Color.srgbToLinear(clamp(r, 0, 255) / 255),
		Color.srgbToLinear(clamp(g, 0, 255) / 255),
		Color.srgbToLinear(clamp(b, 0, 255) / 255)
	)
end

return Color

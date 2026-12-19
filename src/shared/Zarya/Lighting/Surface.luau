--!strict
-- splits part faces into a grid of patches (one patch = one lightmap pixel)
-- only works on block parts for now

local Surface = {}

export type Face = {
	part: BasePart,
	normalId: Enum.NormalId,
	normal: Vector3,
	right: Vector3,
	up: Vector3,
	center: Vector3,
	width: number,
	height: number,
	resX: number,
	resY: number,
}

local FACES = {
	Enum.NormalId.Front,
	Enum.NormalId.Back,
	Enum.NormalId.Left,
	Enum.NormalId.Right,
	Enum.NormalId.Top,
	Enum.NormalId.Bottom,
}

-- which way is "up" on the SurfaceGui for each face (part local space)
-- top/bottom checked in studio with colored frames, they point along X not Z
local FACE_UP: { [Enum.NormalId]: Vector3 } = {
	[Enum.NormalId.Front] = Vector3.yAxis,
	[Enum.NormalId.Back] = Vector3.yAxis,
	[Enum.NormalId.Left] = Vector3.yAxis,
	[Enum.NormalId.Right] = Vector3.yAxis,
	[Enum.NormalId.Top] = Vector3.new(-1, 0, 0),
	[Enum.NormalId.Bottom] = Vector3.new(1, 0, 0),
}

function Surface.getFace(part: BasePart, normalId: Enum.NormalId, texelsPerStud: number, maxResolution: number): Face
	local normal = Vector3.FromNormalId(normalId)
	local up = FACE_UP[normalId]
	local right = (-normal):Cross(up) -- right side when you look at the face from outside

	local size = part.Size
	local width = math.abs(right:Dot(size))
	local height = math.abs(up:Dot(size))
	local depth = math.abs(normal:Dot(size))

	local cf = part.CFrame
	return {
		part = part,
		normalId = normalId,
		normal = cf:VectorToWorldSpace(normal),
		right = cf:VectorToWorldSpace(right),
		up = cf:VectorToWorldSpace(up),
		center = cf:PointToWorldSpace(normal * (depth / 2)),
		width = width,
		height = height,
		resX = math.clamp(math.ceil(width * texelsPerStud), 1, maxResolution),
		resY = math.clamp(math.ceil(height * texelsPerStud), 1, maxResolution),
	}
end

function Surface.getFaces(part: BasePart, texelsPerStud: number, maxResolution: number): { Face }
	local faces = table.create(6) :: { Face }
	for _, normalId in FACES do
		table.insert(faces, Surface.getFace(part, normalId, texelsPerStud, maxResolution))
	end
	return faces
end

-- world position of the center of pixel (x, y), x and y start at 0
function Surface.patchPosition(face: Face, x: number, y: number): Vector3
	local u = (x + 0.5) / face.resX - 0.5
	local v = 0.5 - (y + 0.5) / face.resY
	return face.center + face.right * (u * face.width) + face.up * (v * face.height)
end

return Surface

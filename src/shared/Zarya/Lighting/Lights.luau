--!strict
-- grabs PointLights and SpotLights and turns them into plain tables
-- so we don't touch instances in the hot loop
--
-- set a "ZaryaSize" number attribute on a light to give it a size in studs (soft shadows)

local Color = require(script.Parent.Parent.Util.Color)

local Lights = {}

export type Light = {
	kind: string, -- "point" or "spot"
	position: Vector3,
	color: Vector3, -- linear, already multiplied by brightness
	range: number,
	radius: number,
	shadows: boolean,
	direction: Vector3, -- spot only
	cosOuter: number,
	cosInner: number,
}

-- returns the lights plus the parts holding them (so shadow rays can ignore those)
function Lights.collect(root: Instance): ({ Light }, { Instance })
	local lights = {} :: { Light }
	local holders = {} :: { Instance }

	for _, item in root:GetDescendants() do
		if not (item:IsA("PointLight") or item:IsA("SpotLight")) then
			continue
		end
		local light = item :: any
		if not light.Enabled then
			continue
		end

		local parent = light.Parent
		local cf: CFrame
		if parent and parent:IsA("Attachment") then
			cf = parent.WorldCFrame
			if parent.Parent then
				table.insert(holders, parent.Parent)
			end
		elseif parent and parent:IsA("BasePart") then
			cf = parent.CFrame
			table.insert(holders, parent)
		else
			continue
		end

		local size = light:GetAttribute("ZaryaSize")
		local entry: Light = {
			kind = "point",
			position = cf.Position,
			color = Color.toLinear(light.Color) * light.Brightness,
			range = light.Range,
			radius = if typeof(size) == "number" then size / 2 else 0,
			shadows = light.Shadows,
			direction = Vector3.zero,
			cosOuter = -1,
			cosInner = -1,
		}

		if item:IsA("SpotLight") then
			local halfAngle = math.rad(item.Angle / 2)
			entry.kind = "spot"
			entry.direction = cf:VectorToWorldSpace(Vector3.FromNormalId(item.Face))
			entry.cosOuter = math.cos(halfAngle)
			entry.cosInner = math.cos(halfAngle * 0.8)
		end

		table.insert(lights, entry)
	end

	return lights, holders
end

return Lights

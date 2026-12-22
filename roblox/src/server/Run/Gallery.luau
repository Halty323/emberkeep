--!nonstrict
-- The paintings on a floor's walls (Shared/Paintings): which works hang in
-- the frames WorldBuilder made, and what happens when someone looks at one.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Paintings = require(Shared.Paintings)

local Profiles = require(script.Parent.Parent.Profiles)
local Retention = require(script.Parent.Parent.Retention)

local Gallery = {}

local WIDTH, HEIGHT = 10, 8.4 -- the most a work may take of its wall
local EDGE = 0.7
local GILT = Color3.fromHex("8a6a3c")
local CLOTH = Color3.fromHex("6b6155")

local show = Net.event("Painting")

local function piece(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material
	p.Parent = parent
	return p
end

local function look(run, player: Player, id: string)
	local climber = run.climbers[player]
	if not climber or climber.downed then
		return
	end
	Profiles.update(player, function(data)
		show:FireClient(player, Retention.lookAt(player, data, id))
	end, true)
end

local function dress(run, mount, painting: Paintings.Painting)
	local canvas: BasePart = mount.canvas
	local at = canvas.CFrame
	local w, h = Paintings.fit(painting.aspect, WIDTH, HEIGHT)
	canvas.Size = Vector3.new(w, h, 0.2)
	canvas:SetAttribute("Painting", painting.id)
	for _, side in { -1, 1 } do
		local across = at * CFrame.new(0, side * (h + EDGE) / 2, 0)
		piece(canvas, "Frame", Vector3.new(w + EDGE * 2, EDGE, 0.5), across, GILT, Enum.Material.Wood)
		piece(canvas, "Frame", Vector3.new(EDGE, h, 0.5), at * CFrame.new(side * (w + EDGE) / 2, 0, 0), GILT, Enum.Material.Wood)
	end
	local image = Paintings.image(painting.id)
	if image then
		canvas.Color = Color3.new(1, 1, 1)
		canvas.Material = Enum.Material.SmoothPlastic
		local picture = Instance.new("Decal")
		picture.Face = Enum.NormalId.Front
		picture.Texture = image
		picture.Parent = canvas
	else
		-- A dust cloth: the picture is not on Roblox yet.
		canvas.Color = Color3.fromHex("5c5348")
		for i = -1, 1 do
			piece(
				canvas,
				"Fold",
				Vector3.new(w * 0.08, h * 0.92, 0.12),
				at * CFrame.new(i * w * 0.28, -h * 0.04, -0.12),
				CLOTH,
				Enum.Material.Fabric
			)
		end
	end
	piece(
		canvas,
		"Plaque",
		Vector3.new(math.min(3, w * 0.6), 0.6, 0.15),
		at * CFrame.new(0, -h / 2 - EDGE - 0.7, 0),
		Color3.fromHex("b39258"),
		Enum.Material.Metal
	)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Look"
	prompt.ObjectText = painting.title
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 11
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.Parent = canvas
	prompt.Triggered:Connect(function(player)
		look(run, player, painting.id)
	end)
end

-- Fills a new floor's frames, for the climbers who are to see them. Waits
-- for their profiles, which may still be on their way to a new climb.
local function fill(run, players: { Player })
	local world = run.world
	local mounts = {}
	for _, id in world.plan.order do
		for _, mount in world.rooms[id].mounts do
			table.insert(mounts, mount)
		end
	end
	if #mounts == 0 then
		return
	end
	local seen = {}
	for _, player in players do
		local data = Profiles.get(player, 15)
		if data then
			table.insert(seen, data.paintings)
		end
	end
	if run.world ~= world then
		return
	end
	run.hung = run.hung or {}
	for i, id in Paintings.hang(run.seed, run.floorNumber, #mounts, seen, run.hung) do
		run.hung[id] = true
		dress(run, mounts[i], Paintings.byId[id])
	end
end

function Gallery.hang(run, players: { Player })
	task.spawn(fill, run, players)
end

return Gallery

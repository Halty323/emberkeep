--!nonstrict
-- Familiars: each client draws every player's familiar (their
-- Cos_familiar) and moves it itself, so it follows smoothly with no
-- network lag. Flyers bob at the shoulder; walkers trot at the heel.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Cosmetics = require(Shared.Cosmetics)
local LookKit = require(Shared.LookKit)

local Wearables = {}

local folder = Instance.new("Folder")
folder.Name = "Familiars"
folder.Parent = Workspace

type Pet = {
	id: string,
	model: Model,
	ground: boolean,
	parts: { BasePart },
	offsets: { CFrame },
	pos: Vector3,
	facing: Vector3,
	seed: number,
}

local pets: { [Player]: Pet } = {}
local FAR = 160

local function build(id: string): Pet?
	local c = Cosmetics.byId[id]
	if not c or c.slot ~= "familiar" then
		return nil
	end
	local model, ground = LookKit.familiar(c.look)
	local root = model.PrimaryPart :: BasePart
	local parts, offsets = {}, {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(parts, d)
			table.insert(offsets, root.CFrame:ToObjectSpace(d.CFrame))
		end
	end
	model.Parent = folder
	return {
		id = id,
		model = model,
		ground = ground,
		parts = parts,
		offsets = offsets,
		pos = Vector3.zero,
		facing = Vector3.new(0, 0, -1),
		seed = math.random() * 10,
	}
end

local function drop(player: Player)
	local pet = pets[player]
	if pet then
		pet.model:Destroy()
		pets[player] = nil
	end
end

local function step(dt: number)
	local camera = Workspace.CurrentCamera
	local eye = camera and camera.CFrame.Position or Vector3.zero
	local now = os.clock()
	local moveParts, moveFrames = {}, {}
	for _, player in Players:GetPlayers() do
		local id = player:GetAttribute("Cos_familiar")
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local pet = pets[player]
		if type(id) ~= "string" or not root or not humanoid or humanoid.Health <= 0 then
			drop(player)
			continue
		end
		if pet and pet.id ~= id then
			drop(player)
			pet = nil
		end
		if not pet then
			pet = build(id)
			if not pet then
				continue
			end
			pets[player] = pet
			pet.pos = root.Position
		end
		local far = (root.Position - eye).Magnitude > FAR
		for _, p in pet.parts do
			p.LocalTransparencyModifier = if far then 1 else 0
		end
		if far then
			continue
		end
		local cf = root.CFrame
		local t = now + pet.seed
		local target: Vector3
		if pet.ground then
			local feet = root.Position.Y - root.Size.Y / 2 - humanoid.HipHeight
			target = (cf * CFrame.new(2.2, 0, 1.8)).Position
			target = Vector3.new(target.X, feet + 0.8, target.Z)
		else
			target = (cf * CFrame.new(1.9, 1.3 + math.sin(t * 2.2) * 0.25, 1.2)).Position
		end
		if (pet.pos - target).Magnitude > 30 then
			pet.pos = target
		end
		local before = pet.pos
		pet.pos = pet.pos:Lerp(target, 1 - math.exp(-dt * (if pet.ground then 7 else 5)))
		local moved = Vector3.new(pet.pos.X - before.X, 0, pet.pos.Z - before.Z)
		local speed = moved.Magnitude / math.max(dt, 1e-3)
		local want = if speed > 1 then moved.Unit else Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z).Unit
		pet.facing = pet.facing:Lerp(want, math.min(1, dt * 6))
		if pet.facing.Magnitude < 0.01 then
			pet.facing = Vector3.new(0, 0, -1)
		end
		local hop = if pet.ground and speed > 2 then math.abs(math.sin(t * 12)) * 0.25 else 0
		local base = CFrame.lookAt(pet.pos + Vector3.new(0, hop, 0), pet.pos + Vector3.new(0, hop, 0) + pet.facing)
		for i, p in pet.parts do
			local offset = pet.offsets[i]
			local flap = p:GetAttribute("Flap")
			if flap then
				offset *= CFrame.Angles(0, 0, math.sin(t * 14) * 0.6 * flap)
			elseif p:GetAttribute("Wag") then
				offset *= CFrame.Angles(0, math.sin(t * 8) * 0.5, 0)
			end
			table.insert(moveParts, p)
			table.insert(moveFrames, base * offset)
		end
	end
	if #moveParts > 0 then
		Workspace:BulkMoveTo(moveParts, moveFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

function Wearables.start()
	Players.PlayerRemoving:Connect(drop)
	RunService.RenderStepped:Connect(step)
end

return Wearables

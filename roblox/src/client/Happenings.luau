--!nonstrict
-- The Hearth's hourly happenings, as this client sees them. The server
-- says where each ember of the Ember Shower lands; this side draws it
-- falling, and asks to catch the ones the player runs into. The server
-- checks every catch and pays it.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Wardrobe = require(Shared.Wardrobe)

local MetaState = require(script.Parent.MetaState)
local Sounds = require(script.Parent.Sounds)
local SpellFx = require(script.Parent.SpellFx)

local Happenings = {}

local player = Players.LocalPlayer
local event = Net.event("Happening")
local folder = Instance.new("Folder")
folder.Name = "Happenings"
folder.Parent = Workspace

local CATCH = 4.5 -- studs
local FALL = 2.4 -- seconds from the roof to the floor
local LINGER = 9 -- seconds an ember glows on the floor

type Drop = { id: number, at: Vector3, part: Part, landsAt: number, goneAt: number, asked: boolean }
local drops: { [number]: Drop } = {}

local function spawnDrop(id: number, at: Vector3)
	local p = Instance.new("Part")
	p.Name = "ShowerEmber"
	p.Shape = Enum.PartType.Ball
	p.Size = Vector3.one * 1.1
	p.Material = Enum.Material.Neon
	p.Color = Color3.fromHex("ffb14e")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.CFrame = CFrame.new(at + Vector3.new(0, 28, 0))
	local light = Instance.new("PointLight")
	light.Color = Color3.fromHex("ffb14e")
	light.Range = 8
	light.Brightness = 1
	light.Parent = p
	local trail = Instance.new("ParticleEmitter")
	trail.Color = ColorSequence.new(Color3.fromHex("ffd27a"), Color3.fromHex("ff7a2a"))
	trail.LightEmission = 1
	trail.Size = NumberSequence.new(0.35, 0)
	trail.Lifetime = NumberRange.new(0.3, 0.6)
	trail.Rate = 20
	trail.Speed = NumberRange.new(0.5, 1.5)
	trail.Parent = p
	p.Parent = folder
	TweenService
		:Create(
			p,
			TweenInfo.new(FALL, Enum.EasingStyle.Sine, Enum.EasingDirection.In),
			{ CFrame = CFrame.new(at + Vector3.new(0, 0.8, 0)) }
		)
		:Play()
	local now = os.clock()
	drops[id] = { id = id, at = at, part = p, landsAt = now + FALL * 0.6, goneAt = now + FALL + LINGER, asked = false }
end

local function remove(id: number, caught: boolean)
	local d = drops[id]
	if not d then
		return
	end
	drops[id] = nil
	if caught then
		SpellFx.burst(d.part.Position, Color3.fromHex("ffd27a"), 8, 0.4)
	end
	d.part:Destroy()
end

local function step()
	local now = os.clock()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	for id, d in drops do
		if now > d.goneAt then
			remove(id, false)
		elseif root and not d.asked and now >= d.landsAt then
			local offset = root.Position - d.part.Position
			if Vector3.new(offset.X, 0, offset.Z).Magnitude < CATCH and math.abs(offset.Y) < 8 then
				d.asked = true
				event:FireServer({ op = "catch", id = id })
			end
		end
	end
end

function Happenings.start()
	-- Studio may move the Hearth's clock (Config.STUDIO_CLOCK).
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local function follow()
		local shift = ReplicatedStorage:GetAttribute("HearthClock")
		Wardrobe.shift = if type(shift) == "number" then shift else 0
	end
	follow()
	ReplicatedStorage:GetAttributeChangedSignal("HearthClock"):Connect(follow)
	event.OnClientEvent:Connect(function(message)
		if type(message) ~= "table" then
			return
		end
		if message.op == "drops" then
			for _, entry in message.list do
				spawnDrop(entry[1], entry[2])
			end
		elseif message.op == "gone" then
			for _, id in message.ids do
				remove(id, true)
			end
		elseif message.op == "caught" then
			Sounds.play("ember", 1, 0.94 + math.random() * 0.14)
		elseif message.op == "pedlar" then
			MetaState.ask("state")
		end
	end)
	RunService.Heartbeat:Connect(step)
end

-- For the Events panel: what the Hearth's clock says now.
function Happenings.clock()
	return Wardrobe.clock(os.time())
end

return Happenings

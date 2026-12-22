--!strict
-- Puts what a player wears on their character, in the Hearth and in
-- climbs: the lantern on their back, the nameplate over their head (guild
-- tag, name and title), and the dash trail, which lights up while they dash.
-- Everything reads the Cos_<slot> attributes Satchel sets on the Player.
--
-- Familiars, finishers and spell skins are drawn by each client from the
-- same attributes (client/Wearables, client/SpellFx).

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Cosmetics = require(Shared.Cosmetics)
local LookKit = require(Shared.LookKit)
local Net = require(Shared.Net)

local Looks = {}

type Worn = { trail: Trail?, sparks: ParticleEmitter?, dashAt: number }
local worn: { [Player]: Worn } = {}

local function lookOf(player: Player, slot: string): { [string]: any }?
	local id = player:GetAttribute(`Cos_{slot}`)
	local c = type(id) == "string" and Cosmetics.byId[id] or nil
	return if c and c.slot == slot then c.look else nil
end

local function clear(character: Model, name: string)
	for _, child in character:GetDescendants() do
		if child.Name == name then
			child:Destroy()
		end
	end
end

local function hangLantern(player: Player, character: Model)
	clear(character, "CosLantern")
	local look = lookOf(player, "lantern")
	local torso = (character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")) :: BasePart?
	if not look or not torso then
		return
	end
	local lantern = LookKit.lantern(look, true)
	local root = lantern.PrimaryPart :: BasePart
	lantern:PivotTo(torso.CFrame * CFrame.new(0.35, 0.1, 0.85) * CFrame.Angles(0, 0, math.rad(-8)))
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = torso
	weld.Part1 = root
	weld.Parent = root
	lantern.Parent = character
end

local function showNameplate(player: Player, character: Model)
	clear(character, "CosNameplate")
	local head = character:FindFirstChild("Head") :: BasePart?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not head or not humanoid then
		return
	end
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	local title = player:GetAttribute("Title")
	local color = player:GetAttribute("TitleColor")
	local tag = player:GetAttribute("GuildTag")
	local gui = LookKit.nameplate(
		lookOf(player, "nameplate"),
		player.DisplayName,
		if type(title) == "string" then title else "",
		if type(color) == "string" then Cosmetics.color(color, Color3.fromHex("d9c9a0")) else nil,
		if type(tag) == "string" then tag else nil,
		player:GetAttribute("Keeper") == true
	)
	gui.PlayerToHideFrom = player
	gui.Parent = head
end

local function fitTrail(player: Player, character: Model)
	local state = worn[player]
	if not state then
		return
	end
	if state.trail then
		state.trail:Destroy()
		state.trail = nil
	end
	if state.sparks then
		state.sparks:Destroy()
		state.sparks = nil
	end
	clear(character, "CosTrailTop")
	clear(character, "CosTrailFoot")
	local look = lookOf(player, "trail")
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not look or not root then
		return
	end
	local a = Cosmetics.color(look.a, Color3.fromHex("ffb14e"))
	local b = Cosmetics.color(look.b, Color3.fromHex("7a2e24"))
	local width = look.width or 1.6
	local top = Instance.new("Attachment")
	top.Name = "CosTrailTop"
	top.Position = Vector3.new(0, -2.6 + width, 0)
	top.Parent = root
	local foot = Instance.new("Attachment")
	foot.Name = "CosTrailFoot"
	foot.Position = Vector3.new(0, -2.6, 0)
	foot.Parent = root
	local trail = Instance.new("Trail")
	trail.Name = "CosTrail"
	trail.Attachment0 = top
	trail.Attachment1 = foot
	trail.Color = ColorSequence.new(a, b)
	trail.LightEmission = 0.7
	trail.Lifetime = 0.45
	trail.Transparency = NumberSequence.new(0.15, 1)
	trail.FaceCamera = true
	trail.Enabled = false
	trail.Parent = root
	state.trail = trail
	if look.sparks then
		local sparks = Instance.new("ParticleEmitter")
		sparks.Name = "CosTrailSparks"
		sparks.Color = ColorSequence.new(a, b)
		sparks.LightEmission = 1
		sparks.Size = NumberSequence.new(0.25, 0)
		sparks.Lifetime = NumberRange.new(0.4, 0.8)
		sparks.Rate = 60
		sparks.Speed = NumberRange.new(1, 3)
		sparks.SpreadAngle = Vector2.new(60, 60)
		sparks.Acceleration = Vector3.new(0, -6, 0)
		sparks.Enabled = false
		sparks.Parent = foot
		state.sparks = sparks
	end
end

local function dress(player: Player)
	local character = player.Character
	if not character then
		return
	end
	hangLantern(player, character)
	showNameplate(player, character)
	fitTrail(player, character)
end

local function watch(player: Player)
	worn[player] = { trail = nil, sparks = nil, dashAt = 0 }
	player.CharacterAdded:Connect(function(character)
		character:WaitForChild("HumanoidRootPart", 10)
		character:WaitForChild("Head", 10)
		task.wait(0.2)
		if player.Character == character then
			dress(player)
		end
	end)
	local function on(names: { string }, fn: (Player, Model) -> ())
		for _, name in names do
			player:GetAttributeChangedSignal(name):Connect(function()
				local character = player.Character
				if character then
					fn(player, character)
				end
			end)
		end
	end
	on({ "Cos_lantern" }, hangLantern)
	on({ "Cos_nameplate", "Title", "TitleColor", "GuildTag", "Keeper" }, showNameplate)
	on({ "Cos_trail" }, fitTrail)
	if player.Character then
		task.spawn(dress, player)
	end
end

-- A dash lights the trail for as long as the dash lasts.
local function onDash(player: Player)
	local state = worn[player]
	local now = os.clock()
	if not state or not state.trail or now - state.dashAt < 0.25 then
		return
	end
	state.dashAt = now
	local trail, sparks = state.trail, state.sparks
	trail.Enabled = true
	if sparks then
		sparks.Enabled = true
	end
	task.delay(Config.DASH_TIME + 0.12, function()
		if state.dashAt == now then
			trail.Enabled = false
			if sparks then
				sparks.Enabled = false
			end
		end
	end)
end

function Looks.start()
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		worn[player] = nil
	end)
	Net.event("Dash").OnServerEvent:Connect(onDash)
end

return Looks

--!strict
-- The Guild Halls in the Hearth: a banner for each guild with a member on
-- this server, the most members first, up to as many as there are poles.
-- The rest hang plain cloth. A guild's level dresses its pole: a brass bar
-- and tassels, then lanterns, then a golden crest (Guilds.HALL).
--
-- Everything here comes from the attributes GuildHall puts on players.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local GuildKit = require(Shared.GuildKit)

local Hearth = require(script.Parent.Hearth)

local GuildBanners = {}

type Hung = { id: string, name: string, tag: string, emblem: string, level: number, here: number }

local BRASS = Color3.fromHex("d8b25a")
local PLAIN = { "4a3a34", "3f4640", "3d4048", "4a4238", "42383f", "3a4444" }

local function present(): { Hung }
	local byId: { [string]: Hung } = {}
	local out = {}
	for _, player in Players:GetPlayers() do
		local id = player:GetAttribute("GuildId")
		if type(id) == "string" then
			local hung = byId[id]
			if not hung then
				hung = {
					id = id,
					name = tostring(player:GetAttribute("GuildName") or ""),
					tag = tostring(player:GetAttribute("GuildTag") or ""),
					emblem = tostring(player:GetAttribute("GuildEmblem") or ""),
					level = (player:GetAttribute("GuildLevel") :: number?) or 1,
					here = 0,
				}
				byId[id] = hung
				table.insert(out, hung)
			end
			hung.here += 1
		end
	end
	table.sort(out, function(a: Hung, b: Hung)
		if a.here ~= b.here then
			return a.here > b.here
		elseif a.level ~= b.level then
			return a.level > b.level
		end
		return a.id < b.id
	end)
	return out
end

local function text(parent: Instance, value: string, y: number, height: number, color: Color3)
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Position = UDim2.fromScale(0.06, y)
	label.Size = UDim2.fromScale(0.88, height)
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = color
	label.TextStrokeColor3 = Color3.fromHex("0c0f0d")
	label.TextStrokeTransparency = 0
	label.Text = value
	label.Parent = parent
end

local function cloth(model: Model, pole: CFrame, color: Color3): Part
	local p = Hearth.part(model, "Banner", Vector3.new(4.4, 7, 0.15), pole * CFrame.new(0, 9.8, -0.4), color, Enum.Material.Fabric)
	p.CanCollide = false
	return p
end

local function decorate(model: Model, pole: CFrame, level: number)
	local function bit(name: string, size: Vector3, at: CFrame, color: Color3, material: Enum.Material): Part
		local p = Hearth.part(model, name, size, pole * at, color, material)
		p.CanCollide = false
		return p
	end
	if level >= 5 then
		bit("BrassBar", Vector3.new(5.4, 0.5, 0.5), CFrame.new(0, 13.5, -0.35), BRASS, Enum.Material.Metal)
		for _, x in { -2, 2 } do
			bit("Tassel", Vector3.new(0.3, 1.3, 0.3), CFrame.new(x, 5.7, -0.4), BRASS, Enum.Material.Fabric)
		end
	end
	if level >= 10 then
		for _, x in { -2.8, 2.8 } do
			local lamp = bit("BannerLamp", Vector3.one * 0.9, CFrame.new(x, 12.6, -0.4), Color3.fromHex("ffc68a"), Enum.Material.Neon)
			lamp.Shape = Enum.PartType.Ball
			local glow = Instance.new("PointLight")
			glow.Color = Color3.fromHex("ffc68a")
			glow.Range = 12
			glow.Brightness = 0.9
			glow.Parent = lamp
		end
	end
	if level >= 15 then
		bit(
			"BannerCrest",
			Vector3.new(1.5, 1.5, 0.5),
			CFrame.new(0, 14.9, -0.2) * CFrame.Angles(0, 0, math.rad(45)),
			Color3.fromHex("ffd76a"),
			Enum.Material.Neon
		)
	end
end

local function hang(model: Model, pole: CFrame, guild: Hung)
	local emblem = GuildKit.read(guild.emblem)
	local metal = GuildKit.metal(emblem)
	local face = cloth(model, pole, GuildKit.cloth(emblem))
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.6
	gui.MaxDistance = 140
	local upper = Instance.new("Frame")
	upper.BackgroundTransparency = 1
	upper.Position = UDim2.fromScale(0.1, 0.06)
	upper.Size = UDim2.fromScale(0.8, 0.52)
	upper.Parent = gui
	GuildKit.draw(upper, emblem)
	text(gui, guild.tag, 0.6, 0.15, metal)
	text(gui, guild.name, 0.76, 0.09, metal)
	text(gui, `Level {guild.level}`, 0.87, 0.07, metal)
	gui.Parent = face
	decorate(model, pole, guild.level)
end

function GuildBanners.start(parent: Instance, poles: { CFrame })
	local shown: string? = nil
	local model: Model? = nil
	local function draw()
		local guilds = present()
		local parts = {}
		for i = 1, math.min(#poles, #guilds) do
			local g = guilds[i]
			table.insert(parts, `{g.id}/{g.name}/{g.tag}/{g.emblem}/{g.level}`)
		end
		local key = table.concat(parts, "|")
		if key == shown then
			return
		end
		shown = key
		if model then
			model:Destroy()
		end
		local built = Instance.new("Model")
		built.Name = "GuildBanners"
		model = built
		for i, pole in poles do
			if guilds[i] then
				hang(built, pole, guilds[i])
			else
				cloth(built, pole, Color3.fromHex(PLAIN[(i - 1) % #PLAIN + 1]))
			end
		end
		built.Parent = parent
	end
	task.spawn(function()
		while true do
			draw()
			task.wait(3)
		end
	end)
end

return GuildBanners

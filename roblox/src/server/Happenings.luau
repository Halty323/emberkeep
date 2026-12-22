--!strict
-- The Hearth's hourly happenings (Shared/Wardrobe keeps the clock):
--   on the hour     the Ember Shower: embers fall over the great rug for two
--                   minutes, and each one caught pays a few Embers;
--   Friday 18:00    Weekend Kindling begins (Shared/Calendar), with a word
--                   to everyone here;
--   at half past    the Wandering Pedlar's cart stays ten minutes, with three
--                   cosmetic offers, the same for everyone.
-- The server picks where each ember lands and checks every catch; clients
-- draw them falling (client/Happenings).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Calendar = require(Shared.Calendar)
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Wardrobe = require(Shared.Wardrobe)

local Hearth = require(script.Parent.Hearth)
local Profiles = require(script.Parent.Profiles)

local Happenings = {}

local event = Net.event("Happening")
local notify = Net.event("Notify")

local FALL = 2.4
local LINGER = 9
local CATCH = 7 -- studs, a little looser than the client asks at
local GOLD = Color3.fromHex("ffd27a")
local PEDLAR = Color3.fromHex("cdb6ef")

type Drop = { at: Vector3, landsAt: number, goneAt: number }

local drops: { [number]: Drop } = {}
local nextId = 0
local caught: { [Player]: number } = {}
local showering = false
local cart: Model? = nil

local function inHearth(player: Player): boolean
	return player:GetAttribute("InRun") ~= true
end

local function tellAll(title: string, line: string, color: Color3, kind: string)
	for _, player in Players:GetPlayers() do
		if inHearth(player) then
			notify:FireClient(player, { title = title, line = line, color = color, kind = kind })
		end
	end
end

local function startShower()
	showering = true
	caught = {}
	tellAll(
		"The Ember Shower",
		`Embers are falling in the middle of the Hearth for two minutes. Catch them: {Wardrobe.SHOWER_EMBERS} Embers each.`,
		GOLD,
		"banner"
	)
end

local function endShower()
	showering = false
	for player, n in caught do
		if player.Parent and n > 0 then
			notify:FireClient(player, {
				title = "The shower has passed",
				line = `You caught {n} Embers. The next one falls on the hour.`,
				color = GOLD,
				kind = "small",
			})
		end
	end
	caught = {}
end

-- A few embers somewhere in the ring round the middle of the hall.
local function rain(built: Hearth.Built, count: number)
	local list = {}
	local now = os.clock()
	for _ = 1, count do
		local angle = math.random() * math.pi * 2
		local reach = 9 + math.sqrt(math.random()) * (built.showerRadius - 9)
		local at = built.middle + Vector3.new(math.cos(angle) * reach, 0, math.sin(angle) * reach)
		nextId += 1
		drops[nextId] = { at = at, landsAt = now + FALL * 0.6, goneAt = now + FALL + LINGER }
		table.insert(list, { nextId, at })
	end
	for _, player in Players:GetPlayers() do
		if inHearth(player) then
			event:FireClient(player, { op = "drops", list = list })
		end
	end
end

local function onCatch(player: Player, message: any)
	if type(message) ~= "table" or message.op ~= "catch" or type(message.id) ~= "number" then
		return
	end
	local drop = drops[message.id]
	if not drop or not inHearth(player) then
		return
	end
	local now = os.clock()
	if now < drop.landsAt - 0.4 or now > drop.goneAt + 0.5 then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local offset = root.Position - drop.at
	if Vector3.new(offset.X, 0, offset.Z).Magnitude > CATCH then
		return
	end
	local have = caught[player] or 0
	if have >= Wardrobe.SHOWER_CAP then
		return
	end
	drops[message.id] = nil
	local pay = math.min(Wardrobe.SHOWER_EMBERS, Wardrobe.SHOWER_CAP - have)
	caught[player] = have + pay
	Profiles.addEmbers(player, pay)
	event:FireAllClients({ op = "gone", ids = { message.id } })
	event:FireClient(player, { op = "caught", n = pay })
	if caught[player] >= Wardrobe.SHOWER_CAP then
		notify:FireClient(player, {
			title = "Your pockets are full",
			line = `{Wardrobe.SHOWER_CAP} Embers from this shower. Leave the rest for the others.`,
			color = GOLD,
			kind = "small",
		})
	end
end

local function pedlarArrives(built: Hearth.Built)
	if cart then
		return
	end
	cart = Hearth.cart(built.model, built.cartAt)
	tellAll(
		"The Wandering Pedlar is here",
		"The cart is by the Market for ten minutes, with three rare things for Embers.",
		PEDLAR,
		"banner"
	)
	event:FireAllClients({ op = "pedlar", here = true })
end

local function pedlarLeaves()
	if not cart then
		return
	end
	cart:Destroy()
	cart = nil
	event:FireAllClients({ op = "pedlar", here = false })
end

-- In Studio, moves the clock so a happening starts 15 seconds in.
local function studioShift()
	if not RunService:IsStudio() or Config.STUDIO_CLOCK == "real" then
		return
	end
	local into = os.time() % 3600
	local target = if Config.STUDIO_CLOCK == "pedlar" then Wardrobe.PEDLAR_AT else 0
	Wardrobe.shift = (target - into - 15) % 3600
	ReplicatedStorage:SetAttribute("HearthClock", Wardrobe.shift)
	print(`[Emberkeep] Studio: the Hearth's clock is moved so the {if target == 0 then "Ember Shower" else "Pedlar"} comes in 15 seconds`)
end

function Happenings.start(built: Hearth.Built)
	studioShift()
	event.OnServerEvent:Connect(onCatch)
	Players.PlayerRemoving:Connect(function(player)
		caught[player] = nil
	end)
	task.spawn(function()
		local kindling = Calendar.kindling(os.time()).on
		while true do
			local lit = Calendar.kindling(os.time()).on
			if lit and not kindling then
				tellAll(
					"Weekend Kindling",
					"Every climb pays half again as much XP, and twice the holiday tokens, until it burns down.",
					Calendar.KINDLING_COLOR,
					"banner"
				)
			end
			kindling = lit
			local clock = Wardrobe.clock(os.time())
			if clock.shower and not showering then
				startShower()
			elseif not clock.shower and showering then
				endShower()
			end
			if showering then
				rain(built, 2)
			end
			if clock.pedlar then
				pedlarArrives(built)
			else
				pedlarLeaves()
			end
			local now = os.clock()
			for id, drop in drops do
				if now > drop.goneAt + 1 then
					drops[id] = nil
				end
			end
			task.wait(0.45)
		end
	end)
end

return Happenings

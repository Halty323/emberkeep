--!strict
-- Moving parties between the Hearth (a public server of this place) and a
-- climb (a reserved server of the same place). One place keeps publishing
-- simple: the server decides what it is by whether it is reserved.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Heat = require(Shared.Heat)
local Net = require(Shared.Net)
local Parties = require(Shared.Parties)
local Twists = require(Shared.Twists)
local Waking = require(Shared.Waking)

local Links = require(script.Parent.Links)

local Teleport = {}

local notify = Net.event("Notify")

-- The Hearth a climb left from, so that it can return there.
export type Home = { job: string, vip: string }

export type RunTicket = {
	seed: number,
	party: { number },
	kind: string,
	heat: number,
	daily: boolean,
	mode: string, -- Shared/Climbs.MODES
	gentle: boolean,
	twists: { string }, -- the climb's twists (Shared/Twists)
	resume: boolean, -- picking up a saved solo climb
	floor: number, -- the floor it starts on
	tower: Waking.Tower, -- what its party has woken, and who waits for them
	server: string, -- the reserved server's id, for friends who join later
	home: Home?, -- where this player goes afterwards
	codes: { [string]: string }, -- party codes by user id
}

export type Options = {
	heat: number,
	daily: boolean,
	mode: string?,
	gentle: boolean?,
	twists: { string }?,
	resume: boolean?,
	floor: number?,
	tower: Waking.Tower?,
	home: Home?, -- a climb passes on the Hearth it came from
	server: string?, -- a raid group's server, which other Hearths go to as well
	party: { number }?, -- everyone on their way there, when that is more than these players
}

-- Why a player came to this server, when it was not to start a climb:
--   home   back from a climb, perhaps with a party code
--   party  accepted an invite or picked a party on the Quick Join board
--   visit  came to a friend's Hearth
--   guest  joins a friend's climb in progress
export type Arrival = { kind: string, code: string?, open: boolean, friend: number? }

-- The party each player here belongs to, carried along on every teleport.
-- Kept off the player's attributes: the code lets people in.
local codes: { [Player]: string } = {}
-- On a climb server: the Hearth each player came from. The Raid Finder's
-- groups come from several.
local homes: { [Player]: Home } = {}

function Teleport.setCode(player: Player, code: string?)
	codes[player] = code
end

-- Keeps what a climber's ticket says about the way back.
function Teleport.keep(player: Player, ticket: RunTicket)
	codes[player] = ticket.codes[tostring(player.UserId)]
	homes[player] = ticket.home
end

function Teleport.codeOf(player: Player): string?
	return codes[player]
end

-- A reserved server has a PrivateServerId but no owner.
function Teleport.isRunServer(): boolean
	return game.PrivateServerId ~= "" and game.PrivateServerOwnerId == 0
end

-- A private server a player owns is a Private Hearth.
function Teleport.isPrivateHearth(): boolean
	return game.PrivateServerId ~= "" and game.PrivateServerOwnerId ~= 0
end

function Teleport.here(): Home
	return { job = game.JobId, vip = if Teleport.isPrivateHearth() then game.PrivateServerId else "" }
end

local function tell(players: { Player }, title: string, line: string)
	for _, player in players do
		notify:FireClient(player, { title = title, line = line, color = Color3.fromHex("e0a18b"), kind = "banner" })
	end
end

-- Sends a party to a fresh climb. Returns false if Roblox refused.
function Teleport.toNewRun(players: { Player }, seed: number, opts: Options): boolean
	local party = {}
	local carried = {}
	local back = {}
	for _, player in players do
		table.insert(party, player.UserId)
		carried[tostring(player.UserId)] = codes[player]
		back[tostring(player.UserId)] = homes[player]
	end
	local ok, err = pcall(function()
		-- A new id makes a new reserved server; using it again reaches the
		-- same one, which is how a friend joins a climb in progress.
		local server = opts.server or HttpService:GenerateGUID(false)
		-- The bundled type definitions miss these documented properties.
		local options: any = Instance.new("TeleportOptions")
		options.ReservedServerId = server
		options:SetTeleportData({
			seed = seed,
			party = opts.party or party,
			kind = "climb",
			heat = opts.heat,
			daily = opts.daily,
			mode = opts.mode or (if opts.daily then "daily" else "climb"),
			gentle = opts.gentle == true,
			twists = opts.twists or {},
			resume = opts.resume == true,
			floor = opts.floor or 1,
			tower = opts.tower,
			server = server,
			home = opts.home or Teleport.here(),
			homes = back,
			codes = carried,
		})
		TeleportService:TeleportAsync(game.PlaceId, players, options)
	end)
	if not ok then
		warn("[Emberkeep] Teleport to a climb failed:", err)
		tell(players, "The tower door is stuck", "Teleport failed. Try again in a moment.")
	end
	return ok
end

-- Going home --------------------------------------------------------------------

-- Players on their way back to a Hearth. If the one they left from is gone
-- or full, they are sent to any public one instead of being stranded.
local goingHome: { [Player]: { code: string?, fellBack: boolean } } = {}

local function anyHearth(player: Player)
	local trip = goingHome[player] or { fellBack = false }
	goingHome[player] = trip
	if trip.fellBack then
		player:Kick("Returning to the Hearth failed. Rejoin Emberkeep to play again.")
		return
	end
	trip.fellBack = true
	local ok, err = pcall(function()
		local options: any = Instance.new("TeleportOptions")
		options.ForcePublicServer = true
		options:SetTeleportData({ kind = "home", code = trip.code })
		TeleportService:TeleportAsync(game.PlaceId, { player }, options)
	end)
	if not ok then
		warn("[Emberkeep] Teleport to the Hearth failed:", err)
		player:Kick("Returning to the Hearth failed. Rejoin Emberkeep to play again.")
	end
end

local function goHome(players: { Player }, code: string?, home: Home?)
	for _, player in players do
		goingHome[player] = { code = code, fellBack = false }
	end
	local ok, err = pcall(function()
		local options: any = Instance.new("TeleportOptions")
		if home and home.vip ~= "" then
			options.VipServerId = home.vip
		elseif home and home.job ~= "" then
			options.ServerInstanceId = home.job
		end
		options:SetTeleportData({ kind = "home", code = code })
		TeleportService:TeleportAsync(game.PlaceId, players, options)
	end)
	if not ok then
		warn("[Emberkeep] Could not return to the same Hearth:", err)
		for _, player in players do
			if player.Parent then
				task.spawn(anyHearth, player)
			end
		end
	end
end

-- Back to the Hearth each left from (`home`, when they do not know). A
-- party goes where its first returning member is, so it finds itself
-- together again.
function Teleport.toLobby(players: { Player }, home: Home?)
	type Group = { players: { Player }, code: string, home: Home? }
	local groups: { [string]: Group } = {}
	for _, player in players do
		if player.Parent then
			local code = codes[player] or ""
			local from = homes[player] or home
			local key = if code ~= "" then code elseif from then `{from.job}/{from.vip}` else ""
			groups[key] = groups[key] or { players = {}, code = code, home = from }
			table.insert(groups[key].players, player)
		end
	end
	for _, group in groups do
		task.spawn(function()
			local code, where = group.code, group.home
			if code ~= "" then
				local found = Links.homeOf(code)
				if found then
					where = { job = found.job, vip = found.vip }
				end
			end
			goHome(group.players, if code ~= "" then code else nil, where)
		end)
	end
end

-- To someone else's server --------------------------------------------------------

-- To another Hearth: a friend's, or a party's.
function Teleport.toHearth(player: Player, job: string, vip: string, data: Arrival): boolean
	local ok, err = pcall(function()
		local options: any = Instance.new("TeleportOptions")
		if vip ~= "" then
			options.VipServerId = vip
		else
			options.ServerInstanceId = job
		end
		options:SetTeleportData(data)
		TeleportService:TeleportAsync(game.PlaceId, { player }, options)
	end)
	if not ok then
		warn("[Emberkeep] Teleport to a friend's Hearth failed:", err)
		tell({ player }, "Could not get there", "That Hearth may be full or closed. Try again in a moment.")
	end
	return ok
end

-- Into a climb in progress, as its party's guest.
function Teleport.toClimb(player: Player, server: string, code: string?): boolean
	local ok, err = pcall(function()
		local options: any = Instance.new("TeleportOptions")
		options.ReservedServerId = server
		options:SetTeleportData({ kind = "guest", code = code })
		TeleportService:TeleportAsync(game.PlaceId, { player }, options)
	end)
	if not ok then
		warn("[Emberkeep] Teleport into a friend's climb failed:", err)
		tell({ player }, "Could not reach the climb", "Teleport failed. Ask again on the next floor.")
	end
	return ok
end

-- Arriving ------------------------------------------------------------------------

local function dataOf(player: Player): any
	local ok, data = pcall(function()
		return player:GetJoinData()
	end)
	if not ok or type(data) ~= "table" then
		return nil
	end
	local sent = (data :: any).TeleportData
	return if type(sent) == "table" then sent else nil
end

function Teleport.arrivalOf(player: Player): Arrival?
	local data = dataOf(player)
	if not data then
		return nil
	end
	local kind = data.kind
	if kind ~= "home" and kind ~= "party" and kind ~= "visit" and kind ~= "guest" then
		return nil
	end
	return {
		kind = kind,
		code = Parties.cleanCode(data.code),
		open = data.open == true,
		friend = if type(data.friend) == "number" then data.friend else nil,
	}
end

local function cleanHome(raw: any): Home?
	if type(raw) ~= "table" or type(raw.job) ~= "string" then
		return nil
	end
	return { job = raw.job, vip = if type(raw.vip) == "string" then raw.vip else "" }
end

-- The ticket a player arrived with, if it is one of ours.
function Teleport.ticketOf(player: Player): RunTicket?
	local ticket = dataOf(player)
	if not ticket or type(ticket.seed) ~= "number" then
		return nil
	end
	local party = {}
	if type(ticket.party) == "table" then
		for _, id in ticket.party do
			if type(id) == "number" then
				table.insert(party, id)
			end
		end
	end
	local carried = {}
	if type(ticket.codes) == "table" then
		for id, code in ticket.codes do
			carried[tostring(id)] = Parties.cleanCode(code)
		end
	end
	local own = if type(ticket.homes) == "table" then ticket.homes[tostring(player.UserId)] else nil
	local home = cleanHome(own) or cleanHome(ticket.home)
	local heat = if type(ticket.heat) == "number" then math.clamp(math.floor(ticket.heat), 0, Heat.MAX) else 0
	local mode = if type(ticket.mode) == "string" then ticket.mode else (if ticket.daily == true then "daily" else "climb")
	local floor = if type(ticket.floor) == "number" and ticket.floor == ticket.floor then math.clamp(math.floor(ticket.floor), 1, 5) else 1
	return {
		seed = math.floor(ticket.seed) % 2147483647,
		party = party,
		kind = "climb",
		heat = heat,
		daily = ticket.daily == true,
		mode = mode,
		gentle = ticket.gentle == true,
		twists = Twists.clean(ticket.twists),
		resume = ticket.resume == true,
		floor = floor,
		tower = Waking.cleanTower(ticket.tower),
		server = if type(ticket.server) == "string" then ticket.server else "",
		home = home,
		codes = carried,
	}
end

TeleportService.TeleportInitFailed:Connect(function(player: Player, result: Enum.TeleportResult, message: string)
	warn("[Emberkeep] Teleport failed for", player.Name, result, message)
	if goingHome[player] then
		anyHearth(player)
		return
	end
	if result == Enum.TeleportResult.GameFull then
		tell({ player }, "That server is full", "Try again in a moment.")
	elseif result == Enum.TeleportResult.Unauthorized then
		tell({ player }, "That Hearth is private", "Its owner has to let you in first.")
	else
		tell({ player }, "Teleport failed", "Try again in a moment.")
	end
end)

Players.PlayerRemoving:Connect(function(player)
	codes[player] = nil
	homes[player] = nil
	goingHome[player] = nil
end)

return Teleport

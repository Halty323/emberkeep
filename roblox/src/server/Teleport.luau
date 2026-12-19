--!strict
-- Moving parties between the Hearth (a public server of this place) and a
-- climb (a reserved server of the same place). One place keeps publishing
-- simple: the server decides what it is by whether it is reserved.

local TeleportService = game:GetService("TeleportService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)

local Teleport = {}

local notify = Net.event("Notify")

export type RunTicket = { seed: number, party: { number }, kind: string, heat: number, daily: boolean }

-- A reserved server made by TeleportService:ReserveServer has a
-- PrivateServerId but no owner.
function Teleport.isRunServer(): boolean
	return game.PrivateServerId ~= "" and game.PrivateServerOwnerId == 0
end

local function tell(players: { Player }, title: string, line: string)
	for _, player in players do
		notify:FireClient(player, { title = title, line = line, color = Color3.fromHex("e0a18b"), kind = "banner" })
	end
end

-- Sends a party to a fresh climb. Returns false if Roblox refused.
function Teleport.toNewRun(players: { Player }, seed: number, heat: number, daily: boolean): boolean
	local party = {}
	for _, player in players do
		table.insert(party, player.UserId)
	end
	local ok, err = pcall(function()
		local code = TeleportService:ReserveServer(game.PlaceId)
		-- The bundled type definitions miss this documented property.
		local options: any = Instance.new("TeleportOptions")
		options.ReservedServerAccessCode = code
		options:SetTeleportData({ seed = seed, party = party, kind = "climb", heat = heat, daily = daily } :: RunTicket)
		TeleportService:TeleportAsync(game.PlaceId, players, options)
	end)
	if not ok then
		warn("[Emberkeep] Teleport to a climb failed:", err)
		tell(players, "The tower door is stuck", "Teleport failed. Try again in a moment.")
	end
	return ok
end

-- Back to a public Hearth server.
function Teleport.toLobby(players: { Player }): boolean
	local ok, err = pcall(function()
		TeleportService:TeleportAsync(game.PlaceId, players)
	end)
	if not ok then
		warn("[Emberkeep] Teleport to the Hearth failed:", err)
		for _, player in players do
			player:Kick("Returning to the Hearth failed. Rejoin Emberkeep to play again.")
		end
	end
	return ok
end

-- The ticket a player arrived with, if it is one of ours.
function Teleport.ticketOf(player: Player): RunTicket?
	local ok, data = pcall(function()
		return player:GetJoinData()
	end)
	if not ok or type(data) ~= "table" then
		return nil
	end
	local ticket = (data :: any).TeleportData
	if type(ticket) ~= "table" or type(ticket.seed) ~= "number" then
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
	local heat = if type(ticket.heat) == "number" then math.clamp(math.floor(ticket.heat), 0, 10) else 0
	return { seed = math.floor(ticket.seed) % 2147483647, party = party, kind = "climb", heat = heat, daily = ticket.daily == true }
end

TeleportService.TeleportInitFailed:Connect(function(player: Player, result: Enum.TeleportResult, message: string)
	warn("[Emberkeep] Teleport failed for", player.Name, result, message)
	tell({ player }, "Teleport failed", "Step back on the pad to try again.")
end)

return Teleport

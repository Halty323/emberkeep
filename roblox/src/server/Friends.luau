--!strict
-- Whether two players are Roblox friends, asked from the server so a
-- client's word is never taken for it. Test players in Studio have no
-- friends list, so there everyone counts as a friend (Config.STUDIO_FRIENDS).

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)

local Friends = {}

local known: { [Player]: { [number]: boolean } } = {}

-- Yields on the first ask about a pair. A failed ask is a no, and is asked
-- again next time.
function Friends.are(player: Player, userId: number): boolean
	if player.UserId == userId then
		return false
	end
	if RunService:IsStudio() then
		return Config.STUDIO_FRIENDS
	end
	local mine = known[player]
	if not mine then
		mine = {}
		known[player] = mine
	end
	if mine[userId] == nil then
		local ok, result = pcall(function()
			return (player :: any):IsFriendsWithAsync(userId)
		end)
		if not ok then
			return false
		end
		mine[userId] = result == true
		-- Asked again later: people become friends while they play.
		task.delay(60, function()
			mine[userId] = nil
		end)
	end
	return mine[userId] == true
end

-- How many of these players are friends of `player`.
function Friends.count(player: Player, others: { Player }): number
	local n = 0
	for _, other in others do
		if other ~= player and Friends.are(player, other.UserId) then
			n += 1
		end
	end
	return n
end

Players.PlayerRemoving:Connect(function(player)
	known[player] = nil
end)

return Friends

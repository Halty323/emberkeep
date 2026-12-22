--!strict
-- Remote events, made by the server and found by clients.
--
-- Client to server: Cast, Dash, Act (held item, bomb), Choose, Lobby,
--                   Settings, Journal (asks), Heat (a heat choice),
--                   Meta (calendar box, quest reroll, daily board),
--                   Tree (learn, forget, respec, builds),
--                   Callout (a ping or a quick-chat line, relayed to the party),
--                   Satchel (wear, outfits, buy, seen), Happening (an ember caught),
--                   Yard (the Training Yard's lectern and exit),
--                   Social (parties, friends, Quick Join, answers to prompts),
--                   Guild (founding, joining, ranks, the banner),
--                   Store (gifts, bundles, the premium pass for Glimmers)
-- Server to client: Spell, ShotEnd, Hits, Fx, Notify, Offer, Results,
--                   Pickups, Profile, Journal (answers), Map,
--                   Meta (quests and calendar state, board, box opened),
--                   Callout (a teammate's ping or line),
--                   Happening (the Ember Shower's embers, the Pedlar),
--                   Social (your party, friends' places, open parties, prompts),
--                   Guild (your guild, guilds to join, the week's board),
--                   Painting (the one you look at)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = {}

Net.NAMES = {
	"Cast",
	"Dash",
	"Act",
	"Choose",
	"Lobby",
	"Spell",
	"ShotEnd",
	"Hits",
	"Fx",
	"Notify",
	"Offer",
	"Results",
	"Pickups",
	"Profile",
	"Settings",
	"Journal",
	"Map",
	"Heat",
	"Meta",
	"Tree",
	"Callout",
	"Satchel",
	"Happening",
	"Yard",
	"Social",
	"Guild",
	"Store",
	"Painting",
}

local folder: Folder
if RunService:IsServer() then
	local existing = ReplicatedStorage:FindFirstChild("Remotes")
	if existing then
		folder = existing :: Folder
	else
		folder = Instance.new("Folder")
		folder.Name = "Remotes"
		for _, name in Net.NAMES do
			local event = Instance.new("RemoteEvent")
			event.Name = name
			event.Parent = folder
		end
		folder.Parent = ReplicatedStorage
	end
	-- Run-wide numbers the HUD reads (floor name, boss health...).
	if not ReplicatedStorage:FindFirstChild("RunState") then
		local state = Instance.new("Folder")
		state.Name = "RunState"
		state.Parent = ReplicatedStorage
	end
else
	folder = ReplicatedStorage:WaitForChild("Remotes") :: Folder
end

function Net.event(name: string): RemoteEvent
	return folder:WaitForChild(name) :: RemoteEvent
end

return Net

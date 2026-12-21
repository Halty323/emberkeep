--!nonstrict
-- What the server last said about your party, your friends in Emberkeep and
-- the open parties, and the asks the screens send back. Screens redraw on
-- `changed`.

local Players = game:GetService("Players")
local SocialService = game:GetService("SocialService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Parties = require(Shared.Parties)

local SocialState = {}

local player = Players.LocalPlayer
local event = Net.event("Social")
local changed = Instance.new("BindableEvent")
local prompted = Instance.new("BindableEvent")

SocialState.party = nil -- Social's view of your party, or nil
SocialState.friends = nil -- rows of friends in Emberkeep, once asked for
SocialState.names = {} -- [userId] = display name, for friends online
SocialState.elsewhere = 0 -- friends online, but not in Emberkeep
SocialState.board = nil -- open parties, once asked for
SocialState.waiting = nil -- { friend, state } while a friend's climb decides
SocialState.finder = nil -- { difficulty, since, waiting } while the Raid Finder looks for you
SocialState.changed = changed.Event
SocialState.prompted = prompted.Event -- (op, prompt or key)

function SocialState.ask(op: string, extra: { [string]: any }?)
	local message = extra or {}
	message.op = op
	event:FireServer(message)
end

function SocialState.answer(key: string, yes: boolean)
	event:FireServer({ op = "answer", key = key, yes = yes })
end

function SocialState.leads(): boolean
	local party = SocialState.party
	return party ~= nil and party.leader == player.UserId
end

-- Asks Roblox which friends are online, then the server where the ones in
-- Emberkeep are. Only a client can ask for its own friends list.
local asking = false
function SocialState.refreshFriends()
	if asking then
		return
	end
	asking = true
	task.spawn(function()
		local ok, online = pcall(function()
			return (player :: any):GetFriendsOnlineAsync(200)
		end)
		local ids = {}
		local elsewhere = 0
		if ok and type(online) == "table" then
			for _, friend in online do
				-- A climb is a server of this same place, so this finds
				-- friends in the tower too.
				SocialState.names[friend.VisitorId] = friend.DisplayName or friend.UserName
				if friend.PlaceId == game.PlaceId then
					table.insert(ids, friend.VisitorId)
				else
					elsewhere += 1
				end
			end
		end
		SocialState.elsewhere = elsewhere
		if #ids > 0 then
			SocialState.ask("friends", { ids = ids })
		else
			SocialState.friends = {}
			changed:Fire("friends")
		end
		task.wait(5)
		asking = false
	end)
end

-- Opens Roblox's own invite window. The invite carries the party's code, so
-- whoever accepts lands in the party.
function SocialState.robloxInvite()
	task.spawn(function()
		if not SocialState.party then
			SocialState.ask("make")
			local deadline = os.clock() + 4
			while not SocialState.party and os.clock() < deadline do
				task.wait(0.1)
			end
		end
		local party = SocialState.party
		local can, allowed = pcall(function()
			return SocialService:CanSendGameInviteAsync(player)
		end)
		if not party or not can or not allowed then
			return
		end
		pcall(function()
			local options = Instance.new("ExperienceInviteOptions")
			options.PromptMessage = "Ask a friend to climb the tower with you"
			options.LaunchData = Parties.launchData(party.code)
			SocialService:PromptGameInvite(player, options)
		end)
	end)
end

function SocialState.start()
	event.OnClientEvent:Connect(function(message)
		local op = message.op
		if op == "prompt" then
			prompted:Fire("ask", message.prompt)
			return
		elseif op == "unprompt" then
			prompted:Fire("clear", message.key)
			return
		elseif op == "party" then
			SocialState.party = message.party
		elseif op == "finder" then
			SocialState.finder = if message.difficulty
				then { difficulty = message.difficulty, since = message.since, waiting = message.waiting or 1 }
				else nil
		elseif op == "friends" then
			SocialState.friends = message.rows
		elseif op == "board" then
			SocialState.board = message.rows
		elseif op == "waiting" then
			SocialState.waiting = if message.state then { friend = message.friend, state = message.state } else nil
		end
		changed:Fire(op)
	end)
end

return SocialState

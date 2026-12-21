--!strict
-- Guild chat: guildmates on the same server share a chat channel, which
-- Roblox's own chat window shows as a tab. "/g hello" sends to it from any
-- tab (client/GuildState sends it: only a client can). Roblox filters the
-- channel as it does all chat. There is no chat between servers.

local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")

local GuildChat = {}

type Room = { channel: TextChannel, tag: string }
local rooms: { [string]: Room } = {} -- by guild id
local inside: { [Player]: string } = {} -- the guild whose channel they are in

local function leave(player: Player)
	local id = inside[player]
	inside[player] = nil
	player:SetAttribute("GuildChannel", nil)
	local room = id and rooms[id]
	if not room then
		return
	end
	for _, source in room.channel:GetChildren() do
		if source:IsA("TextSource") and source.UserId == player.UserId then
			source:Destroy()
		end
	end
	for _, other in inside do
		if other == id then
			return
		end
	end
	rooms[id] = nil
	room.channel:Destroy()
end

local function follow(player: Player)
	local id = player:GetAttribute("GuildId")
	local tag = player:GetAttribute("GuildTag")
	if type(id) ~= "string" or type(tag) ~= "string" then
		id = nil
	end
	if inside[player] == id then
		return
	end
	if inside[player] then
		leave(player)
	end
	if type(id) ~= "string" then
		return
	end
	inside[player] = id
	local room = rooms[id]
	if not room then
		local channel = Instance.new("TextChannel")
		-- The tab's name. Tags are unique, so channel names are too.
		channel.Name = if tag ~= "" then `Guild {tag}` else `Guild {string.sub(id, 1, 6)}`
		channel.Parent = TextChatService
		room = { channel = channel, tag = tostring(tag) }
		rooms[id] = room
	end
	local ok, source = pcall(function()
		return (room.channel:AddUserAsync(player.UserId))
	end)
	if inside[player] ~= id then
		-- They left the guild, or the game, while that was asked.
		if ok and source then
			(source :: Instance):Destroy()
		end
		return
	end
	-- No source: their chat is off.
	if ok and source then
		player:SetAttribute("GuildChannel", room.channel.Name)
	elseif not ok then
		warn("[Emberkeep] Guild chat failed:", source)
	end
end

function GuildChat.start()
	local command = Instance.new("TextChatCommand")
	command.Name = "GuildCommand"
	command.PrimaryAlias = "/g"
	command.SecondaryAlias = "/guild"
	command.Parent = TextChatService
	local function added(player: Player)
		player:GetAttributeChangedSignal("GuildId"):Connect(function()
			follow(player)
		end)
		follow(player)
	end
	Players.PlayerAdded:Connect(added)
	for _, player in Players:GetPlayers() do
		task.spawn(added, player)
	end
	Players.PlayerRemoving:Connect(leave)
end

return GuildChat

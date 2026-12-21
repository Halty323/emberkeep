--!nonstrict
-- What the server last said about your guild, the guilds looking for
-- members and the week's board, and the asks the guild screen sends back.
-- Also sends "/g" lines to guild chat. Screens redraw on `changed`.

local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)

local GuildState = {}

local player = Players.LocalPlayer
local event = Net.event("Guild")
local changed = Instance.new("BindableEvent")

GuildState.loaded = false -- whether the first answer has come
GuildState.guild = nil -- GuildHall's view of your guild, or nil
GuildState.ask = nil -- { id, name } of the guild you asked to join
GuildState.unread = false -- you have a guild, but the store has not answered
GuildState.list = nil -- guilds looking for members, once asked for
GuildState.search = nil -- { tag, row } of the last search
GuildState.board = nil -- the week's leading guilds, once asked for
GuildState.changed = changed.Event

function GuildState.send(op: string, extra: { [string]: any }?)
	local message = extra or {}
	message.op = op
	event:FireServer(message)
end

-- Whether you may invite, answer requests and write the message.
function GuildState.helps(): boolean
	local g = GuildState.guild
	return g ~= nil and (g.rank == "leader" or g.rank == "officer")
end

function GuildState.leads(): boolean
	local g = GuildState.guild
	return g ~= nil and g.rank == "leader"
end

-- Someone waits for an answer from you.
function GuildState.waiting(): boolean
	return GuildState.helps() and #GuildState.guild.requests > 0
end

-- Guild chat ----------------------------------------------------------------

local function channel(): TextChannel?
	local name = player:GetAttribute("GuildChannel")
	return if name then TextChatService:FindFirstChild(name) else nil
end

local function startChat()
	local tabs = TextChatService:FindFirstChildOfClass("ChannelTabsConfiguration")
	local function follow()
		-- Tabs only once there is more than one to choose from.
		if tabs then
			tabs.Enabled = player:GetAttribute("GuildChannel") ~= nil
		end
	end
	player:GetAttributeChangedSignal("GuildChannel"):Connect(follow)
	follow()
	local command = TextChatService:WaitForChild("GuildCommand", 30)
	if not command then
		return
	end
	command.Triggered:Connect(function(source, text)
		if source.UserId ~= player.UserId then
			return
		end
		local line = string.match(text, "^/%a+%s+(.+)$")
		local room = channel()
		if room and line then
			room:SendAsync(line)
			return
		end
		local general = TextChatService:FindFirstChild("RBXGeneral", true)
		if general then
			general:DisplaySystemMessage(
				if room then "Write a message after /g to send it to your guild." else "You have no guild chat here. Join a guild first."
			)
		end
	end)
end

function GuildState.start()
	event.OnClientEvent:Connect(function(message)
		local op = message.op
		if op == "state" then
			GuildState.loaded = true
			GuildState.guild = message.guild
			GuildState.ask = message.ask
			GuildState.unread = message.unread == true
		elseif op == "list" then
			GuildState.list = message.rows
		elseif op == "search" then
			GuildState.search = { tag = message.tag, row = message.row }
		elseif op == "board" then
			GuildState.board = message.rows
		end
		changed:Fire(op)
	end)
	GuildState.send("state")
	task.spawn(startChat)
end

return GuildState

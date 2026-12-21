--!strict
-- Starts everything that runs on the calendar, and looks after each player
-- it owes something: boards that closed while they were away, last week's
-- community goal, tomorrow's reminder.

local Players = game:GetService("Players")

local Boards = require(script.Parent.Boards)
local CommunityGoal = require(script.Parent.CommunityGoal)
local Festival = require(script.Parent.Festival)
local LiveOps = require(script.Parent.LiveOps)
local Reminders = require(script.Parent.Reminders)

local Events = {}

local SETTLE_SECONDS = 300

-- Before Profiles: loading a profile asks what is on.
function Events.start()
	LiveOps.start()
	LiveOps.listen()
end

-- Once profiles load. `hearth` is false on a climb server, where nothing
-- should interrupt. `nightOf` says when a player's guild raids next.
function Events.follow(access: Boards.Access, hearth: boolean, nightOf: (Player) -> number?)
	CommunityGoal.start(access)
	Reminders.start(access, nightOf)
	if not hearth then
		return
	end
	local function arrived(player: Player)
		if not access.get(player) then
			return
		end
		task.wait(12) -- after the greetings of a new day
		if player.Parent then
			Boards.settle(player, access)
			CommunityGoal.settle(player)
			Reminders.arrived(player)
		end
	end
	Players.PlayerAdded:Connect(arrived)
	for _, player in Players:GetPlayers() do
		task.spawn(arrived, player)
	end
	Festival.refresh()
	LiveOps.onChange(Festival.refresh)
	task.spawn(function()
		while true do
			task.wait(SETTLE_SECONDS)
			Festival.refresh()
			for _, player in Players:GetPlayers() do
				task.spawn(Boards.settle, player, access)
			end
		end
	end)
end

return Events

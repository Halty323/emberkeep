--!strict
-- Questions a player answers with one tap (or Y and N) without stopping:
-- a party invite, a ready check, a friend who wants to join the climb.
-- One question per key at a time; asking again replaces it.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)

local Prompts = {}

export type Prompt = { key: string, title: string, line: string, yes: string, no: string, seconds: number }

local event = Net.event("Social")
type Waiting = { onAnswer: (boolean?) -> () }
local waiting: { [Player]: { [string]: Waiting } } = {}

local function settle(player: Player, key: string, answer: boolean?)
	local mine = waiting[player]
	local entry = mine and mine[key]
	if mine and entry then
		mine[key] = nil
		entry.onAnswer(answer)
	end
end

-- Asks. `onAnswer` gets true, false, or nil when the time ran out or the
-- question was taken back.
function Prompts.ask(player: Player, prompt: Prompt, onAnswer: (boolean?) -> ())
	settle(player, prompt.key, nil)
	local entry: Waiting = { onAnswer = onAnswer }
	waiting[player] = waiting[player] or {}
	waiting[player][prompt.key] = entry
	event:FireClient(player, { op = "prompt", prompt = prompt })
	task.delay(prompt.seconds, function()
		local mine = waiting[player]
		if mine and mine[prompt.key] == entry then
			settle(player, prompt.key, nil)
		end
	end)
end

-- Takes a question back.
function Prompts.clear(player: Player, key: string)
	if waiting[player] and waiting[player][key] then
		settle(player, key, nil)
		if player.Parent then
			event:FireClient(player, { op = "unprompt", key = key })
		end
	end
end

event.OnServerEvent:Connect(function(player, message)
	if type(message) == "table" and message.op == "answer" and type(message.key) == "string" then
		settle(player, message.key, message.yes == true)
	end
end)

Players.PlayerRemoving:Connect(function(player)
	local mine = waiting[player]
	waiting[player] = nil
	for _, entry in mine or {} do
		entry.onAnswer(nil)
	end
end)

return Prompts

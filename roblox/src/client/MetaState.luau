--!nonstrict
-- The latest quests-and-calendar state the server sent (Retention.state),
-- for the menu bar's dots and the panels. Panels redraw on `changed`.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)

local MetaState = {}

local event = Net.event("Meta")
local changed = Instance.new("BindableEvent")

MetaState.state = nil -- Retention.state's table, once it arrives
MetaState.board = nil -- { day, rows = { { name, score } } }
MetaState.changed = changed.Event

function MetaState.ask(op: string, extra: { [string]: any }?)
	local message = { op = op }
	if extra then
		for k, v in extra do
			message[k] = v
		end
	end
	event:FireServer(message)
end

function MetaState.claim()
	MetaState.ask("claim")
end

function MetaState.reroll(weekly: boolean, index: number)
	MetaState.ask("reroll", { weekly = weekly, index = index })
end

function MetaState.askBoard()
	MetaState.ask("board")
end

-- What waits for the player on each menu button.
function MetaState.waiting(): { [string]: boolean }
	local s = MetaState.state
	if not s then
		return {}
	end
	return { quests = s.boxReady == true }
end

function MetaState.start()
	event.OnClientEvent:Connect(function(message)
		if message.op == "state" then
			MetaState.state = message
		elseif message.op == "board" then
			MetaState.board = message
		end
		changed:Fire(message.op)
	end)
	MetaState.ask("state")
end

return MetaState

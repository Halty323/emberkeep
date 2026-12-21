--!nonstrict
-- The latest quests-and-calendar state the server sent (Retention.state),
-- for the menu bar's dots and the panels, the leaderboards it has read, and
-- the owner's live record (server/LiveOps), which bends the calendar.
-- Panels redraw on `changed`.

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Calendar = require(Shared.Calendar)
local Daily = require(Shared.Daily)
local Net = require(Shared.Net)
local Season = require(Shared.Season)

local MetaState = {}

local event = Net.event("Meta")
local changed = Instance.new("BindableEvent")

export type Board = { rows: { { userId: number, name: string, score: string } }, day: number, at: number }

-- The server drops asks that come faster than this.
local GAP = 0.45
local BOARD_SECONDS = 60 -- how long a board stays fresh

MetaState.state = nil -- Retention.state's table, once it arrives
MetaState.changed = changed.Event

local boards: { [string]: Board } = {} -- by "which/league"
local asked: { [string]: number } = {}
local free = 0 -- when the next ask may go

function MetaState.ask(op: string, extra: { [string]: any }?)
	local message = { op = op }
	if extra then
		for k, v in extra do
			message[k] = v
		end
	end
	local now = os.clock()
	local at = math.max(now, free)
	free = at + GAP
	if at > now then
		task.delay(at - now, function()
			event:FireServer(message)
		end)
	else
		event:FireServer(message)
	end
end

function MetaState.claim()
	MetaState.ask("claim")
end

function MetaState.reroll(weekly: boolean, index: number)
	MetaState.ask("reroll", { weekly = weekly, index = index })
end

-- Collects every Lantern Pass tier reached.
function MetaState.collectPass()
	MetaState.ask("pass")
end

-- A board's rows ("daily", "gauntlet" or "heat"), or nil while they are on
-- their way. Asks the server for them when there are none, or old ones.
function MetaState.board(which: string, league: string): { { userId: number, name: string, score: string } }?
	local key = `{which}/{league}`
	local now = os.clock()
	local today = Daily.dayOf(os.time())
	local board = boards[key]
	if board and board.day ~= today then
		board = nil -- another day's
		boards[key] = nil
	end
	if (not board or now - board.at > BOARD_SECONDS) and now - (asked[key] or -math.huge) > 5 then
		asked[key] = now
		MetaState.ask("board", { which = which, league = league })
	end
	return if board then board.rows else nil
end

-- What waits for the player on each menu button.
function MetaState.waiting(): { [string]: boolean }
	local s = MetaState.state
	if not s then
		return {}
	end
	return { quests = s.boxReady == true, events = s.season ~= nil and Season.waiting(s.season) > 0 }
end

-- The owner's record reaches clients as an attribute.
local function followLive()
	local text = ReplicatedStorage:GetAttribute("LiveOps")
	if type(text) == "string" then
		local ok, raw = pcall(HttpService.JSONDecode, HttpService, text)
		if ok then
			Calendar.live = Calendar.cleanLive(raw)
			changed:Fire("live")
		end
	end
end

function MetaState.start()
	event.OnClientEvent:Connect(function(message)
		if message.op == "state" then
			MetaState.state = message
		elseif message.op == "board" then
			boards[`{message.which}/{message.league}`] = { rows = message.rows, day = message.day, at = os.clock() }
		end
		changed:Fire(message.op)
	end)
	followLive()
	ReplicatedStorage:GetAttributeChangedSignal("LiveOps"):Connect(followLive)
	for _, name in { "GoalTotal", "GoalNeed", "GoalWeek" } do
		ReplicatedStorage:GetAttributeChangedSignal(name):Connect(function()
			changed:Fire("goal")
		end)
	end
	MetaState.ask("state")
end

return MetaState

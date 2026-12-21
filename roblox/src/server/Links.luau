--!strict
-- What servers tell each other: who is where, where each party's Hearth
-- is, which parties are open to anyone, which guilds look for members, who
-- waits for a raid, and short messages between two servers (an invite, a friend asking to join a
-- climb).
--
-- Who and where live in MemoryStore maps that expire on their own, so a
-- server that stops leaves nothing behind for long. Messages go to one
-- inbox per server through MessagingService.
--
-- In Studio nothing leaves the server: the maps are plain tables and a
-- message to this server is delivered directly, so a local test with two
-- players can still form parties and join each other's climbs.

local MemoryStoreService = game:GetService("MemoryStoreService")
local MessagingService = game:GetService("MessagingService")
local RunService = game:GetService("RunService")

local Links = {}

-- Where a player is.
export type Presence = {
	job: string,
	vip: string, -- a Private Hearth's id, or ""
	where: string, -- hearth or climb
	mode: string,
	floor: number,
	last: number,
	count: number, -- climbers, or party members in a Hearth
}

export type PartyHome = { job: string, vip: string }

-- A line on the Quick Join board.
export type OpenParty = {
	code: string,
	job: string,
	leader: string,
	level: number,
	mode: string,
	heat: number,
	count: number,
}

export type Message = { [string]: any }

Links.REFRESH_SECONDS = 45 -- how often a server renews what it wrote
local LIFETIME = 120
local RECRUITING_LIFETIME = 900

local live = not RunService:IsStudio()
local here = game.JobId
Links.live = live

-- Maps ------------------------------------------------------------------------

local offline: { [string]: { [string]: any } } = { presence = {}, homes = {}, open = {}, guilds = {}, raids = {} }
local maps: { [string]: any } = {}

local function map(name: string): any
	if not maps[name] then
		if name == "open" then
			maps[name] = MemoryStoreService:GetSortedMap("EmberkeepOpenParties")
		elseif name == "guilds" then
			maps[name] = MemoryStoreService:GetSortedMap("EmberkeepRecruiting")
		else
			maps[name] = MemoryStoreService:GetHashMap(`Emberkeep_{name}`)
		end
	end
	return maps[name]
end

local function attempt(what: string, fn: () -> any): any
	local ok, result = pcall(fn)
	if not ok then
		warn(`[Emberkeep] {what} failed:`, result)
		return nil
	end
	return result
end

local function put(name: string, key: string, value: any)
	if not live then
		offline[name][key] = value
		return
	end
	task.spawn(attempt, `Writing {name}`, function()
		if value == nil then
			map(name):RemoveAsync(key)
		elseif name == "open" then
			map(name):SetAsync(key, value, LIFETIME, os.time())
		elseif name == "guilds" then
			map(name):SetAsync(key, value, RECRUITING_LIFETIME, os.time())
		else
			map(name):SetAsync(key, value, LIFETIME)
		end
		return nil
	end)
end

local function take(name: string, key: string): any
	if not live then
		return offline[name][key]
	end
	return attempt(`Reading {name}`, function()
		return map(name):GetAsync(key)
	end)
end

-- Changes one shared value that several servers write. Yields; nil when it
-- could not be done. `fn` may run more than once and must not yield.
function Links.edit(name: string, key: string, fn: (any) -> any): any
	if not live then
		local value = fn(offline[name][key])
		offline[name][key] = value
		return value
	end
	return attempt(`Changing {name}`, function()
		return map(name):UpdateAsync(key, fn, LIFETIME)
	end)
end

function Links.setPresence(userId: number, presence: Presence)
	put("presence", tostring(userId), presence)
end

-- Yields. Nil when they are not in Emberkeep.
function Links.presenceOf(userId: number): Presence?
	return take("presence", tostring(userId))
end

-- Set while a party waits in a Hearth; cleared (nil) when it climbs or
-- breaks up.
function Links.setHome(code: string, home: PartyHome?)
	put("homes", code, home)
end

function Links.homeOf(code: string): PartyHome?
	return take("homes", code)
end

function Links.setOpen(code: string, row: OpenParty?)
	put("open", code, row)
end

local BOARD_SECONDS = 8
type Board = { at: number, busy: boolean, rows: { any } }
local boards: { [string]: Board } = {}

-- The newest rows of a sorted map, from every server. Read at most once
-- every few seconds however many players look.
local function newest(name: string, most: number): { any }
	if not live then
		local rows = {}
		for _, row in offline[name] do
			table.insert(rows, row)
		end
		return rows
	end
	local board = boards[name] or { at = -math.huge, busy = false, rows = {} }
	boards[name] = board
	if os.clock() - board.at < BOARD_SECONDS or board.busy then
		return board.rows
	end
	board.busy = true
	local found = attempt(`Reading {name}`, function()
		return map(name):GetRangeAsync(Enum.SortDirection.Descending, most)
	end)
	board.busy = false
	board.at = os.clock()
	if type(found) == "table" then
		board.rows = {}
		for _, item in found do
			if type(item.value) == "table" then
				table.insert(board.rows, item.value)
			end
		end
	end
	return board.rows
end

-- The newest open parties, everywhere.
function Links.openParties(): { OpenParty }
	return newest("open", 30)
end

-- A guild that takes new members and has someone playing, or nil to take
-- it off the list.
function Links.setRecruiting(id: string, row: { [string]: any }?)
	put("guilds", id, row)
end

function Links.recruiting(): { { [string]: any } }
	return newest("guilds", 40)
end

-- Messages ----------------------------------------------------------------------

local handlers: { [string]: (Message) -> () } = {}

function Links.on(op: string, fn: (Message) -> ())
	handlers[op] = fn
end

local function deliver(message: any)
	if type(message) ~= "table" then
		return
	end
	local fn = handlers[message.op]
	if fn then
		task.spawn(fn, message)
	end
end

-- Sends a message to the server with this JobId. It arrives with `job`
-- set to this server, for the answer.
function Links.send(job: string, op: string, message: Message)
	message.op = op
	message.job = here
	if job == here then
		deliver(message)
		return
	end
	if live then
		task.spawn(attempt, `Sending {op}`, function()
			MessagingService:PublishAsync(`inbox-{job}`, message)
			return nil
		end)
	end
end

function Links.start()
	if not live then
		return
	end
	task.spawn(function()
		for wait = 1, 5 do
			local ok, err = pcall(function()
				MessagingService:SubscribeAsync(`inbox-{here}`, function(packet)
					deliver(packet.Data)
				end)
			end)
			if ok then
				return
			end
			warn("[Emberkeep] Listening for other servers failed:", err)
			task.wait(wait * 3)
		end
	end)
end

return Links

--!strict
-- The Raid Finder: brings players and parties too small for a raid
-- together with others, on any server.
--
-- Each difficulty has one list in MemoryStore. Every few seconds a server
-- with someone waiting renews its parties on that list, and makes any group
-- that can go (Shared/Raids.match). A group stays on the list for a minute,
-- so that each server whose party is in it sees it and sends its own
-- players to the group's raid; a message to those servers only makes it
-- quicker. A party is known by its code here, as everywhere.
--
-- Social owns the parties and tells this module who looks and who stops.

local HttpService = game:GetService("HttpService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Raids = require(Shared.Raids)

local Links = require(script.Parent.Links)

local RaidFinder = {}

RaidFinder.TICK_SECONDS = 5

-- A group that goes: the reserved server's id, everyone in it, the parties
-- it is made of and their servers, and the wing it starts from.
export type Found = {
	id: string,
	at: number,
	wing: number,
	members: { number },
	parties: { string },
	jobs: { string },
}

export type Looking = { difficulty: string, since: number, waiting: number }

type Row = Raids.Entry & { members: { number } }
type List = { rows: { [string]: Row }, found: { Found } }
type Party = { code: string, difficulty: string, members: { number }, need: number, at: number, waiting: number }

local FOUND_SECONDS = 60
local MOST_ROWS = 150 -- one value holds 32 KB, and a row takes about 150 bytes

local looking: { [string]: Party } = {}
local busy: { [string]: boolean } = {}
local again: { [string]: boolean } = {}
local onFound: (code: string, difficulty: string, group: Found) -> ()
local onChange: (code: string) -> ()

function RaidFinder.of(code: string): Looking?
	local p = looking[code]
	return if p then { difficulty = p.difficulty, since = p.at, waiting = p.waiting } else nil
end

-- Whether a group on the list is for this party's present search, not one
-- from before.
local function isFor(group: Found, p: Party): boolean
	return group.at >= p.at and table.find(group.parties, p.code) ~= nil
end

local function take(difficulty: string, group: Found)
	for _, code in group.parties do
		local p = looking[code]
		if p and p.difficulty == difficulty and isFor(group, p) then
			looking[code] = nil
			onFound(code, difficulty, group)
		end
	end
end

-- Moves a difficulty's list on: this server's parties are renewed, lost
-- ones dropped, and the groups that can go are made. Returns the new list
-- and the groups made just now.
local function advance(old: List, difficulty: string, now: number): (List, { Found })
	local rows: { [string]: Row } = {}
	local count = 0
	for code, row in old.rows do
		local ours = row.job == game.JobId
		if not ours and now - row.seen <= Raids.STALE_SECONDS then
			rows[code] = row
			count += 1
		end
	end
	local found: { Found } = {}
	for _, group in old.found do
		if now - group.at < FOUND_SECONDS then
			table.insert(found, group)
		end
	end
	for code, p in looking do
		if p.difficulty ~= difficulty then
			continue
		end
		local placed = false
		for _, group in found do
			placed = placed or isFor(group, p)
		end
		if not placed and count < MOST_ROWS then
			count += 1
			rows[code] = { id = code, size = #p.members, need = p.need, at = p.at, seen = now, job = game.JobId, members = p.members }
		end
	end
	local entries: { Raids.Entry } = {}
	for _, row in rows do
		table.insert(entries, row)
	end
	local made: { Found } = {}
	for _, match in Raids.match(entries, now) do
		local group: Found = { id = HttpService:GenerateGUID(false), at = now, wing = match.wing, members = {}, parties = {}, jobs = {} }
		for _, e in match.entries do
			for _, id in rows[e.id].members do
				table.insert(group.members, id)
			end
			table.insert(group.parties, e.id)
			if not table.find(group.jobs, e.job) then
				table.insert(group.jobs, e.job)
			end
			rows[e.id] = nil
		end
		table.insert(found, group)
		table.insert(made, group)
	end
	return { rows = rows, found = found }, made
end

local function visit(difficulty: string)
	if busy[difficulty] then
		again[difficulty] = true
		return
	end
	busy[difficulty] = true
	local made: { Found } = {}
	local list: List? = Links.edit("raids", difficulty, function(raw: any): any
		local old: List = { rows = {}, found = {} }
		if type(raw) == "table" then
			old = { rows = raw.rows or {}, found = raw.found or {} }
		end
		local new
		new, made = advance(old, difficulty, os.time())
		return new
	end)
	if list then
		local waiting = 0
		for _, row in list.rows do
			waiting += row.size
		end
		for _, group in list.found do
			take(difficulty, group)
		end
		for _, group in made do
			for _, job in group.jobs do
				if job ~= game.JobId then
					Links.send(job, "raidfound", { difficulty = difficulty, group = group })
				end
			end
		end
		for code, p in looking do
			if p.difficulty == difficulty then
				p.waiting = math.max(waiting, #p.members)
				onChange(code)
			end
		end
	end
	busy[difficulty] = nil
	if again[difficulty] then
		again[difficulty] = nil
		visit(difficulty)
	end
end

Links.on("raidfound", function(message)
	if type(message.group) == "table" and Raids.byId[message.difficulty] then
		take(message.difficulty, message.group)
	end
end)

-- Puts a party on the list, or tells the list who is in it now. `need` is
-- the wing it would start from.
function RaidFinder.seek(code: string, difficulty: string, members: { number }, need: number)
	local before = looking[code]
	if before and before.difficulty ~= difficulty then
		RaidFinder.stop(code)
		before = nil
	end
	looking[code] = {
		code = code,
		difficulty = difficulty,
		members = members,
		need = need,
		at = if before then before.at else os.time(),
		waiting = if before then before.waiting else #members,
	}
	task.spawn(visit, difficulty)
end

function RaidFinder.stop(code: string)
	local p = looking[code]
	if p then
		looking[code] = nil
		task.spawn(visit, p.difficulty)
	end
end

function RaidFinder.start(found: (code: string, difficulty: string, group: Found) -> (), change: (code: string) -> ())
	onFound, onChange = found, change
	task.spawn(function()
		while true do
			task.wait(RaidFinder.TICK_SECONDS)
			local wanted = {}
			for _, p in looking do
				wanted[p.difficulty] = true
			end
			for difficulty in wanted do
				task.spawn(visit, difficulty)
			end
		end
	end)
end

return RaidFinder

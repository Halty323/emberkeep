--!strict
-- The kinds of climb a pad can start, the gentle start for new players,
-- and the record that lets a dropped solo climb carry on.
--
--   climb: the whole tower, five floors, at the party's heat.
--   quick: two floors in about eight minutes, for a short session. It
--          pays less, never counts as a win (heat, Oaths and "win" quests
--          need the whole tower) and is always at no heat, but every quest
--          that counts rooms, foes or bosses counts it.
--   daily: today's tower, the same for everyone, at no heat.
--   gauntlet: this week's tower with three twists, the same for everyone,
--          at no heat. Your best climb counts (Shared/Gauntlet).
--   raid, raid_heroic, raid_mythic: the Hollow Crown (Shared/Raids), three
--          floors for two to four climbers. Each floor, a wing, pays and
--          saves on its own.
--   yard:  the Training Yard, one room of dummies for trying a build. It
--          pays nothing and counts for nothing; leave by the gate.
--
-- A solo climb saves at the start of each floor. If the game drops (a
-- call, a closed app, a lost connection) the player can pick it up from the
-- Climb screen within a day: the floor rebuilds from the seed, with their
-- book, relics, hearts and pockets as they were when it began. Each floor
-- can be picked up once, so quitting a fight that is going badly is not a
-- free retry.

local Folk = require(script.Parent.Folk)
local Gauntlet = require(script.Parent.Gauntlet)
local Raids = require(script.Parent.Raids)
local Twists = require(script.Parent.Twists)
local Waking = require(script.Parent.Waking)

local Climbs = {}

export type Mode = {
	id: string,
	name: string,
	floors: number,
	completeXp: number,
	countsAsWin: boolean,
	heat: boolean, -- whether heat applies
	resumable: boolean,
	color: Color3,
	line: string,
	seeded: boolean?, -- one tower for everyone, with a leaderboard
	level: number?, -- the account level that opens it
	practice: boolean?, -- the yard: no rewards, quests, saves or results
	queue: number?, -- seconds a pad waits for more players
	raid: string?, -- the raid difficulty (Raids.byId)
	minParty: number?, -- the fewest climbers it takes
}

Climbs.MODES = {
	climb = {
		id = "climb",
		name = "Climb",
		floors = 5,
		completeXp = 120,
		countsAsWin = true,
		heat = true,
		resumable = true,
		color = Color3.fromHex("ffbf73"),
		line = "Five floors, a new tower every time.",
	},
	quick = {
		id = "quick",
		name = "Quick Climb",
		floors = 2,
		completeXp = 50,
		countsAsWin = false,
		heat = false,
		resumable = true,
		color = Color3.fromHex("b7ddc0"),
		line = "Two floors in about eight minutes. Pays less, counts for quests.",
	},
	daily = {
		id = "daily",
		name = "Daily Climb",
		floors = 5,
		completeXp = 120,
		countsAsWin = true,
		heat = false,
		resumable = false, -- the daily board must be the same for everyone
		color = Color3.fromHex("9fd3ff"),
		line = "Everyone climbs the same tower today.",
		seeded = true,
		level = 3, -- Quests.DAILY_LEVEL
	},
	gauntlet = {
		id = "gauntlet",
		name = "Weekly Gauntlet",
		floors = 5,
		completeXp = 160,
		countsAsWin = true,
		heat = false,
		resumable = false,
		color = Gauntlet.COLOR,
		line = "One tower and three twists, the same for everyone until Sunday. Your best counts.",
		seeded = true,
		level = Gauntlet.LEVEL,
	},
	yard = {
		id = "yard",
		name = "Training Yard",
		floors = 1,
		completeXp = 0,
		countsAsWin = false,
		heat = false,
		resumable = false,
		color = Color3.fromHex("e0c8a0"),
		line = "Dummies and a damage meter. Try a book, your tree and a relic or two.",
		practice = true,
		queue = 5,
	},
} :: { [string]: Mode }

for _, d in Raids.list do
	Climbs.MODES[d.mode] = {
		id = d.mode,
		name = if d.id == "normal" then Raids.NAME else `{Raids.NAME} · {d.name}`,
		floors = Raids.WINGS,
		completeXp = 120, -- for each wing
		countsAsWin = false,
		heat = false, -- its heat is fixed, not chosen
		resumable = false,
		color = d.color,
		line = d.line,
		level = d.level,
		raid = d.id,
		minParty = Raids.MIN_PARTY,
	}
end

function Climbs.mode(id: string?): Mode
	return Climbs.MODES[id or ""] or Climbs.MODES.climb
end

-- The account level that opens a kind of climb.
function Climbs.requiredLevel(id: string): number
	return Climbs.mode(id).level or 1
end

-- Whether a kind of climb is shaped by what its players have woken, who
-- holds a grudge and which bosses have learned (Shared/Waking). A tower
-- that is the same for everyone is not.
function Climbs.remembers(id: string): boolean
	local m = Climbs.mode(id)
	return not (m.seeded or m.raid or m.practice)
end

-- Whether a finished climb wakes something new.
function Climbs.wakes(id: string, floorsCleared: number): boolean
	local m = Climbs.mode(id)
	return floorsCleared >= 1 and not m.raid and not m.practice
end

-- The gentle start: a player's first climbs have fewer foes per room.
Climbs.GENTLE_CLIMBS = 3
Climbs.GENTLE_CROWD = 0.7

-- A party climbs gently only if every member is still new, never at heat
-- and never on a tower with a leaderboard.
function Climbs.gentle(runs: { number }, mode: string, heat: number): boolean
	local m = Climbs.mode(mode)
	if m.seeded or m.raid or heat > 0 or #runs == 0 then
		return false
	end
	for _, n in runs do
		if n >= Climbs.GENTLE_CLIMBS then
			return false
		end
	end
	return true
end

-- Joining a climb in progress ------------------------------------------------

Climbs.CATCH_UP_RELICS = 2

-- Relics handed to someone who joins on this floor, for the ones they missed.
function Climbs.catchUp(floor: number): number
	return Climbs.CATCH_UP_RELICS * math.max(0, floor - 1)
end

-- Whether a win counts as one for a climber who joined on this floor: only
-- when they climbed at least half of the tower.
function Climbs.countsFrom(floor: number, floors: number): boolean
	return floor <= math.ceil(floors / 2)
end

-- Resuming ------------------------------------------------------------------

Climbs.RESUME_SECONDS = 24 * 3600

export type Resume = {
	seed: number,
	mode: string,
	heat: number,
	floor: number, -- the floor to pick up at
	at: number, -- when it was saved (os.time)
	retried: number, -- the floor already picked up once, or 0
	gentle: boolean,
	twists: { string }, -- the climb's twists, which hold to the end
	seconds: number, -- time already climbed
	book: number, -- which of the seed's starter books, in saves before living books
	bookId: string?, -- the book carried, pages and all
	secondId: string?, -- the other book, with Two Books
	relics: { string },
	hp: number,
	coins: number,
	keys: number,
	bombs: number,
	wards: number,
	active: string,
	curses: { { id: string, amount: number } },
	summary: { [string]: number },
	discoveries: { string },
	roomsCleared: number,
	bossesKilled: number,
	floorIds: { string },
	floorRooms: { [string]: number },
	bossesBeaten: { string },
	tower: Waking.Tower?, -- what the climb's tower remembers
	met: { string }?, -- fresh wakings already faced
	deeds: { [string]: number }?, -- what its deeds have counted (Shared/Deeds)
	tuned: { string }?, -- relics the Tinker has worked on
	told: { id: string, from: number }?, -- the Fortune Teller's feat under way
	calling: string?, -- how the climber climbs (Shared/Callings)
}

local NUMBER_FIELDS = {
	"seed",
	"heat",
	"floor",
	"at",
	"retried",
	"seconds",
	"book",
	"hp",
	"coins",
	"keys",
	"bombs",
	"wards",
	"roomsCleared",
	"bossesKilled",
}

local function strings(list: any, limit: number): { string }
	local out = {}
	if type(list) == "table" then
		for _, v in list do
			if type(v) == "string" and #out < limit then
				table.insert(out, v)
			end
		end
	end
	return out
end

-- A saved climb as it came out of the store: repaired, or nil if it is
-- not one at all.
function Climbs.clean(record: any): Resume?
	if type(record) ~= "table" then
		return nil
	end
	for _, key in NUMBER_FIELDS do
		local v = record[key]
		if type(v) ~= "number" or v ~= v then
			return nil
		end
		record[key] = math.floor(v)
	end
	local mode = Climbs.MODES[record.mode]
	if not mode or not mode.resumable then
		return nil
	end
	if record.floor < 1 or record.floor > mode.floors or record.book < 1 or record.book > 4 then
		return nil
	end
	record.gentle = record.gentle == true
	record.twists = Twists.clean(record.twists)
	record.active = if type(record.active) == "string" then record.active else ""
	record.bookId = if type(record.bookId) == "string" and #record.bookId < 200 then record.bookId else nil
	record.secondId = if type(record.secondId) == "string" and #record.secondId < 200 then record.secondId else nil
	record.relics = strings(record.relics, 200)
	record.discoveries = strings(record.discoveries, 200)
	record.floorIds = strings(record.floorIds, 10)
	record.bossesBeaten = strings(record.bossesBeaten, 10)
	local curses = {}
	if type(record.curses) == "table" then
		for _, c in record.curses do
			if type(c) == "table" and type(c.id) == "string" and type(c.amount) == "number" then
				table.insert(curses, { id = c.id, amount = c.amount })
			end
		end
	end
	record.curses = curses
	local summary = {}
	if type(record.summary) == "table" then
		for k, v in record.summary do
			if type(k) == "string" and type(v) == "number" and v == v then
				summary[k] = v
			end
		end
	end
	record.summary = summary
	local rooms = {}
	if type(record.floorRooms) == "table" then
		for k, v in record.floorRooms do
			if type(k) == "string" and type(v) == "number" then
				rooms[k] = v
			end
		end
	end
	record.floorRooms = rooms
	record.calling = if type(record.calling) == "string" then record.calling else nil
	record.tower = Waking.cleanTower(record.tower)
	record.met = strings(record.met, 20)
	record.tuned = strings(record.tuned, 20)
	local told = record.told
	record.told = if type(told) == "table"
			and Folk.featById[told.id or ""]
			and type(told.from) == "number"
		then { id = told.id, from = told.from }
		else nil
	local deeds = {}
	if type(record.deeds) == "table" then
		for k, v in record.deeds do
			if type(k) == "string" and type(v) == "number" and v == v then
				deeds[k] = v
			end
		end
	end
	record.deeds = deeds
	return record :: Resume
end

-- Whether a saved climb can still be picked up, and why not.
function Climbs.canResume(record: Resume?, now: number): (boolean, string?)
	if not record then
		return false, "No climb to pick up."
	end
	if now - record.at > Climbs.RESUME_SECONDS then
		return false, "That climb went cold: it was saved more than a day ago."
	end
	if record.retried == record.floor then
		return false, "You already picked this floor up once."
	end
	return true, nil
end

-- "Floor 3 of 5 · heat 2", for the Climb screen.
function Climbs.resumeLine(record: Resume): string
	local mode = Climbs.mode(record.mode)
	local line = `{mode.name} · floor {record.floor} of {mode.floors}`
	if record.heat > 0 then
		line ..= ` · heat {record.heat}`
	end
	return line
end

return Climbs

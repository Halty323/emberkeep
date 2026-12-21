--!strict
-- Guilds: up to fifty players with a name, a banner and a shared goal each
-- week. Pure rules over a guild's record; the server's GuildHall keeps the
-- records in a DataStore and applies these inside its updates, so two
-- servers changing one guild never undo each other.
--
--   Ranks: the leader, officers and members. Officers invite, answer
--   requests, remove members and write the message of the day. The leader
--   also names officers, sets who may join, and chooses the banner.
--   Level: the XP members earn in climbs also counts for the guild. Levels
--   open banner shapes and colours, hall decorations and member places.
--   Never power.
--   Contract: one goal a week, sized to the members who play. When it is
--   met, everyone who helped is paid Marks, once.
--
-- Names, tags and the message of the day are text a player typed: the
-- server filters them before anyone sees them.

local Rng = require(script.Parent.Rng)

export type Member = {
	n: string, -- display name when last seen
	r: string, -- leader, officer or member
	j: number, -- when they joined
	s: number, -- when they were last seen
	w: number, -- XP earned this week
	t: number, -- XP earned for the guild, ever
}
export type Contract = { week: number, kind: string, goal: number, have: number, by: { [string]: number } }
export type Emblem = { shape: string, cloth: string, metal: string }
export type Guild = {
	id: string,
	name: string,
	tag: string,
	founded: number,
	leader: number,
	members: { [string]: Member }, -- by user id
	xp: number,
	join: string, -- open, request or invite
	requests: { [string]: { n: string, at: number } },
	invites: { [string]: number },
	motd: string,
	emblem: Emblem,
	week: number,
	weekXp: number,
	contract: Contract?,
	past: Contract?, -- last week's, until everyone has been paid
	raidAt: number?, -- the guild's next raid night
}

local Guilds = {}

Guilds.LEVEL = 10 -- the account level to found one
Guilds.COST = 2500 -- Embers
Guilds.MOTD_LENGTH = 120
Guilds.INVITE_SECONDS = 7 * 86400
Guilds.MOST_REQUESTS = 30
Guilds.JOIN = { open = "Anyone may join", request = "By request", invite = "By invite only" }
Guilds.RANKS = { leader = "Leader", officer = "Officer", member = "Member" }
Guilds.EMBER_BONUS = 0.05 -- for climbing with a guildmate

-- Names -----------------------------------------------------------------------

function Guilds.cleanName(text: any): string?
	if type(text) ~= "string" or #text > 200 then
		return nil
	end
	local name = string.gsub(string.gsub(text, "%s+", " "), "^ ", "")
	name = string.gsub(name, " $", "")
	local length = utf8.len(name)
	-- Markup and control characters never belong in a name; the byte limit
	-- keeps it inside a DataStore key.
	if not length or length < 3 or length > 20 or #name > 44 or string.find(name, '[%c<>&"`{}]') then
		return nil
	end
	return name
end

function Guilds.nameKey(name: string): string
	return string.lower(name)
end

function Guilds.cleanTag(text: any): string?
	if type(text) ~= "string" or not string.find(text, "^%a%a%a%a?$") then
		return nil
	end
	return string.upper(text)
end

-- One line, cut to MOTD_LENGTH letters.
function Guilds.cleanMotd(text: any): string?
	if type(text) ~= "string" or #text > 2000 or not utf8.len(text) then
		return nil
	end
	local line = string.gsub(string.gsub(text, "[%c%s]+", " "), "^ ", "")
	line = string.gsub(line, " $", "")
	local cut = utf8.offset(line, Guilds.MOTD_LENGTH + 1)
	return if cut then string.sub(line, 1, cut - 1) else line
end

-- Levels ---------------------------------------------------------------------------

Guilds.MAX_LEVEL = 20

-- XP a guild has earned in all when it reaches a level: 5,000 for level 2,
-- 5,000 more for each level after.
function Guilds.xpFor(level: number): number
	return 2500 * level * (level - 1)
end

function Guilds.levelOf(xp: number): number
	local level = 1
	while level < Guilds.MAX_LEVEL and xp >= Guilds.xpFor(level + 1) do
		level += 1
	end
	return level
end

-- Places for members: 40, and one more for each level past 10.
function Guilds.slots(level: number): number
	return 40 + math.clamp(level - 10, 0, 10)
end

-- What a hall's banner gains at a level.
Guilds.HALL = {
	{ level = 5, text = "a brass bar and tassels" },
	{ level = 10, text = "lanterns on the pole" },
	{ level = 15, text = "a golden crest" },
}

-- Banners. A shape is a few plain pieces on a square: d a diamond, c a
-- circle, b a bar (x, y its centre, w, h its size, turn in degrees). A
-- piece marked `cut` is drawn in the cloth's colour, to cut into another.
export type Piece = { k: string, x: number, y: number, w: number, h: number, turn: number?, cut: boolean? }
export type Shape = { id: string, name: string, level: number, pieces: { Piece } }
export type Colour = { id: string, name: string, level: number, hex: string }

Guilds.SHAPES = {
	{ id = "ember", name = "Ember", level = 1, pieces = { { k = "d", x = 0.5, y = 0.5, w = 0.5, h = 0.5 } } },
	{ id = "lamp", name = "Lamp", level = 1, pieces = { { k = "c", x = 0.5, y = 0.5, w = 0.62, h = 0.62 } } },
	{
		id = "cross",
		name = "Crossing",
		level = 1,
		pieces = {
			{ k = "b", x = 0.5, y = 0.5, w = 0.18, h = 0.76, turn = 45 },
			{ k = "b", x = 0.5, y = 0.5, w = 0.18, h = 0.76, turn = -45 },
		},
	},
	{
		id = "ring",
		name = "Ring",
		level = 3,
		pieces = {
			{ k = "c", x = 0.5, y = 0.5, w = 0.7, h = 0.7 },
			{ k = "c", x = 0.5, y = 0.5, w = 0.44, h = 0.44, cut = true },
		},
	},
	{
		id = "moon",
		name = "Moon",
		level = 5,
		pieces = {
			{ k = "c", x = 0.46, y = 0.5, w = 0.7, h = 0.7 },
			{ k = "c", x = 0.62, y = 0.42, w = 0.56, h = 0.56, cut = true },
		},
	},
	{
		id = "tower",
		name = "Tower",
		level = 8,
		pieces = {
			{ k = "b", x = 0.5, y = 0.58, w = 0.34, h = 0.56 },
			{ k = "b", x = 0.36, y = 0.24, w = 0.12, h = 0.16 },
			{ k = "b", x = 0.5, y = 0.24, w = 0.1, h = 0.16 },
			{ k = "b", x = 0.64, y = 0.24, w = 0.12, h = 0.16 },
			{ k = "b", x = 0.5, y = 0.76, w = 0.12, h = 0.2, cut = true },
		},
	},
	{
		id = "eye",
		name = "Watcher",
		level = 12,
		pieces = {
			{ k = "d", x = 0.5, y = 0.5, w = 0.56, h = 0.56 },
			{ k = "c", x = 0.5, y = 0.5, w = 0.4, h = 0.4, cut = true },
			{ k = "c", x = 0.5, y = 0.5, w = 0.18, h = 0.18 },
		},
	},
	{
		id = "star",
		name = "Morning Star",
		level = 16,
		pieces = {
			{ k = "d", x = 0.5, y = 0.5, w = 0.4, h = 0.4 },
			{ k = "b", x = 0.5, y = 0.5, w = 0.4, h = 0.4 },
			{ k = "b", x = 0.5, y = 0.5, w = 0.08, h = 0.92 },
			{ k = "b", x = 0.5, y = 0.5, w = 0.92, h = 0.08 },
		},
	},
} :: { Shape }

Guilds.CLOTHS = {
	{ id = "ember", name = "Ember red", level = 1, hex = "7a2e24" },
	{ id = "moss", name = "Moss", level = 1, hex = "3d5a3a" },
	{ id = "slate", name = "Slate", level = 1, hex = "3f4a5a" },
	{ id = "tide", name = "Tide", level = 2, hex = "2e5f66" },
	{ id = "wax", name = "Candle wax", level = 4, hex = "c8a878" },
	{ id = "violet", name = "Dusk violet", level = 7, hex = "5a3a7a" },
	{ id = "frost", name = "Frost", level = 11, hex = "8fb4cc" },
	{ id = "night", name = "Midnight", level = 14, hex = "15182a" },
} :: { Colour }

Guilds.METALS = {
	{ id = "brass", name = "Brass", level = 1, hex = "d8b25a" },
	{ id = "bone", name = "Bone", level = 1, hex = "f0e4c8" },
	{ id = "iron", name = "Iron", level = 1, hex = "2a2622" },
	{ id = "copper", name = "Copper", level = 6, hex = "e08a54" },
	{ id = "jade", name = "Jade", level = 9, hex = "8fe0b0" },
	{ id = "gold", name = "First gold", level = 18, hex = "ffd76a" },
} :: { Colour }

Guilds.shapeById = {} :: { [string]: Shape }
for _, s in Guilds.SHAPES do
	Guilds.shapeById[s.id] = s
end
Guilds.clothById = {} :: { [string]: Colour }
for _, c in Guilds.CLOTHS do
	Guilds.clothById[c.id] = c
end
Guilds.metalById = {} :: { [string]: Colour }
for _, m in Guilds.METALS do
	Guilds.metalById[m.id] = m
end

local function cleanEmblem(raw: any): Emblem
	local e = if type(raw) == "table" then raw else {}
	return {
		shape = if Guilds.shapeById[e.shape or ""] then e.shape else "ember",
		cloth = if Guilds.clothById[e.cloth or ""] then e.cloth else "ember",
		metal = if Guilds.metalById[e.metal or ""] then e.metal else "brass",
	}
end
Guilds.cleanEmblem = cleanEmblem

-- What a level opens, for the guild screen.
function Guilds.opensAt(level: number): { string }
	local out = {}
	for _, s in Guilds.SHAPES do
		if s.level == level then
			table.insert(out, `the {s.name} emblem`)
		end
	end
	for _, c in Guilds.CLOTHS do
		if c.level == level then
			table.insert(out, `{string.lower(c.name)} cloth`)
		end
	end
	for _, m in Guilds.METALS do
		if m.level == level then
			table.insert(out, `{string.lower(m.name)} emblems`)
		end
	end
	for _, h in Guilds.HALL do
		if h.level == level then
			table.insert(out, h.text)
		end
	end
	if level > 1 and Guilds.slots(level) > Guilds.slots(level - 1) then
		table.insert(out, "room for one more member")
	end
	return out
end

-- Members --------------------------------------------------------------------------------

local function key(userId: number): string
	return tostring(userId)
end

function Guilds.count(g: Guild): number
	local n = 0
	for _ in g.members do
		n += 1
	end
	return n
end

local function member(name: string, rank: string, now: number): Member
	return { n = name, r = rank, j = now, s = now, w = 0, t = 0 }
end

function Guilds.new(id: string, name: string, tag: string, userId: number, userName: string, now: number): Guild
	return {
		id = id,
		name = name,
		tag = tag,
		founded = now,
		leader = userId,
		members = { [key(userId)] = member(userName, "leader", now) },
		xp = 0,
		join = "request",
		requests = {},
		invites = {},
		motd = "",
		emblem = cleanEmblem(nil),
		week = 0,
		weekXp = 0,
		contract = nil,
		past = nil,
	}
end

function Guilds.rankOf(g: Guild, userId: number): string?
	local m = g.members[key(userId)]
	return if m then m.r else nil
end

local function leads(g: Guild, userId: number): boolean
	return g.leader == userId and g.members[key(userId)] ~= nil
end

local function helps(g: Guild, userId: number): boolean
	local rank = Guilds.rankOf(g, userId)
	return rank == "leader" or rank == "officer"
end

local function addMember(g: Guild, userId: number, name: string, now: number): (boolean, string?)
	if Guilds.count(g) >= Guilds.slots(Guilds.levelOf(g.xp)) then
		return false, "That guild is full."
	end
	g.members[key(userId)] = member(name, "member", now)
	g.requests[key(userId)] = nil
	g.invites[key(userId)] = nil
	return true, nil
end

-- Joins, or leaves a request (then the reason is "requested").
function Guilds.join(g: Guild, userId: number, name: string, now: number): (boolean, string?)
	if g.members[key(userId)] then
		return false, "You are already in it."
	end
	local invited = g.invites[key(userId)]
	if g.join == "open" or (invited and now - invited <= Guilds.INVITE_SECONDS) then
		return addMember(g, userId, name, now)
	end
	if g.join ~= "request" then
		return false, "That guild takes new members by invite only."
	end
	local waiting = 0
	for _ in g.requests do
		waiting += 1
	end
	if waiting >= Guilds.MOST_REQUESTS then
		return false, "That guild has too many requests waiting."
	end
	g.requests[key(userId)] = { n = name, at = now }
	return false, "requested"
end

-- Takes a request back. Someone who was let in after joining another
-- guild meanwhile comes off this one's list too. False when there was
-- nothing to take back.
function Guilds.withdraw(g: Guild, userId: number): boolean
	local k = key(userId)
	local m = g.members[k]
	if m and m.r ~= "leader" then
		g.members[k] = nil
		return true
	end
	if g.requests[k] then
		g.requests[k] = nil
		return true
	end
	return false
end

function Guilds.invite(g: Guild, by: number, userId: number, now: number): (boolean, string?)
	if not helps(g, by) then
		return false, "Only the leader and officers invite."
	end
	if g.members[key(userId)] then
		return false, "They are already in your guild."
	end
	for id, at in g.invites do
		if now - at > Guilds.INVITE_SECONDS then
			g.invites[id] = nil
		end
	end
	g.invites[key(userId)] = now
	return true, nil
end

-- Answers a request to join.
function Guilds.decide(g: Guild, by: number, userId: number, yes: boolean, now: number): (boolean, string?)
	local request = g.requests[key(userId)]
	if not helps(g, by) or not request then
		return false, "That request is gone."
	end
	if yes then
		return addMember(g, userId, request.n, now)
	end
	g.requests[key(userId)] = nil
	return true, nil
end

-- "left", or "closed" when nobody remains. A leaving leader hands over to
-- the officer who has been there longest, or else the oldest member.
function Guilds.leave(g: Guild, userId: number): string
	g.members[key(userId)] = nil
	local best: string? = nil
	for id, m in g.members do
		local b = if best then g.members[best] else nil
		if not b or (m.r == "officer" and b.r ~= "officer") or (m.r == b.r and (m.j < b.j or (m.j == b.j and id < best :: string))) then
			best = id
		end
	end
	if not best then
		return "closed"
	end
	if g.leader == userId then
		g.leader = tonumber(best) :: number
		g.members[best].r = "leader"
	end
	return "left"
end

function Guilds.remove(g: Guild, by: number, userId: number): (boolean, string?)
	local rank = Guilds.rankOf(g, userId)
	if not rank or by == userId then
		return false, "They are not in your guild."
	end
	if not (leads(g, by) or (helps(g, by) and rank == "member")) then
		return false, "Your rank can't remove them."
	end
	g.members[key(userId)] = nil
	return true, nil
end

function Guilds.setRank(g: Guild, by: number, userId: number, rank: string): (boolean, string?)
	local m = g.members[key(userId)]
	if not leads(g, by) or by == userId or not m or (rank ~= "officer" and rank ~= "member") then
		return false, "Only the leader names officers."
	end
	m.r = rank
	return true, nil
end

function Guilds.setLead(g: Guild, by: number, userId: number): (boolean, string?)
	local m = g.members[key(userId)]
	if not leads(g, by) or by == userId or not m then
		return false, "Only the leader hands the guild on."
	end
	g.members[key(by)].r = "officer"
	m.r = "leader"
	g.leader = userId
	return true, nil
end

function Guilds.setJoin(g: Guild, by: number, join: string): (boolean, string?)
	if not leads(g, by) or not (Guilds.JOIN :: any)[join] then
		return false, "Only the leader decides who may join."
	end
	g.join = join
	return true, nil
end

-- `text` is already filtered.
function Guilds.setMotd(g: Guild, by: number, text: string): (boolean, string?)
	if not helps(g, by) then
		return false, "Only the leader and officers write it."
	end
	g.motd = text
	return true, nil
end

-- Raid nights: an hour the leader or an officer sets for the guild's raid.
-- Everyone in the guild is told an hour before, just before and when it
-- begins.
Guilds.RAID_AHEAD = 7 * 86400
Guilds.RAID_OPEN = 3600 -- how long after its hour a raid night lasts

-- Sets the hour, or calls the raid night off with nil.
function Guilds.setRaid(g: Guild, by: number, at: number?, now: number): (boolean, string?)
	if not helps(g, by) then
		return false, "Only the leader and officers set the raid night."
	end
	if at and (at ~= at or at < now or at > now + Guilds.RAID_AHEAD) then
		return false, "Choose a time within the next seven days."
	end
	g.raidAt = if at then math.floor(at) else nil
	return true, nil
end

-- Which notice a raid night calls for now, if any: "hour", "soon" (ten
-- minutes) or "now".
function Guilds.raidNotice(at: number?, now: number): string?
	if not at then
		return nil
	end
	local left = at - now
	if left > 3600 or left < -Guilds.RAID_OPEN then
		return nil
	end
	return if left > 600 then "hour" elseif left > 0 then "soon" else "now"
end

function Guilds.setEmblem(g: Guild, by: number, emblem: any): (boolean, string?)
	if not leads(g, by) then
		return false, "Only the leader chooses the banner."
	end
	local e = cleanEmblem(emblem)
	local level = Guilds.levelOf(g.xp)
	if Guilds.shapeById[e.shape].level > level or Guilds.clothById[e.cloth].level > level or Guilds.metalById[e.metal].level > level then
		return false, "Your guild has not reached the level for that."
	end
	g.emblem = e
	return true, nil
end

-- The weekly contract ------------------------------------------------------------------------

Guilds.CONTRACT_MARKS = 60
Guilds.AWAY_SECONDS = 14 * 86400
Guilds.MOST_COUNTED = 25

-- What each active member is counted for: two or three climbs' worth.
Guilds.CONTRACTS = {
	kills = { each = 400, text = "Defeat %s foes" },
	rooms = { each = 60, text = "Clear %s rooms" },
	bosses = { each = 6, text = "Beat %s bosses" },
	reactions = { each = 150, text = "Set off %s reactions" },
	climbs = { each = 4, text = "Climb past the first floor %s times" },
} :: { [string]: { each: number, text: string } }
local KINDS = { "kills", "rooms", "bosses", "reactions", "climbs" }

-- "20,000".
function Guilds.number(n: number): string
	local text = tostring(math.floor(n))
	local out = string.gsub(string.reverse(text), "(%d%d%d)", "%1,")
	return (string.gsub(string.reverse(out), "^,", ""))
end

function Guilds.contractText(c: Contract): string
	local def = Guilds.CONTRACTS[c.kind]
	return if def then string.format(def.text, Guilds.number(c.goal)) else "This week's contract"
end

-- Moves a record on to `week`: this week's contract becomes last week's and
-- a new one is drawn. Called at the start of every change to a record.
function Guilds.startWeek(g: Guild, week: number, now: number)
	if g.week == week and g.contract then
		return
	end
	g.past = if g.contract and g.contract.week == week - 1 then g.contract else nil
	g.week = week
	g.weekXp = 0
	local active = 0
	for _, m in g.members do
		m.w = 0
		if now - m.s <= Guilds.AWAY_SECONDS then
			active += 1
		end
	end
	local kind = KINDS[Rng.hash(`contract:{g.id}:{week}`) % #KINDS + 1]
	g.contract = {
		week = week,
		kind = kind,
		goal = Guilds.CONTRACTS[kind].each * math.clamp(active, 1, Guilds.MOST_COUNTED),
		have = 0,
		by = {},
	}
end

-- A member's climb: XP for the member, the week and the guild, and what it
-- did toward the contract.
function Guilds.contribute(g: Guild, userId: number, numbers: { [string]: number }, week: number, now: number)
	Guilds.startWeek(g, week, now)
	local m = g.members[key(userId)]
	if not m then
		return
	end
	local xp = math.max(0, math.floor(numbers.xp or 0))
	m.s = now
	m.w += xp
	m.t += xp
	g.xp += xp
	g.weekXp += xp
	local c = g.contract
	local did = if c then math.floor(numbers[c.kind] or 0) else 0
	if c and did > 0 then
		c.have += did
		c.by[key(userId)] = (c.by[key(userId)] or 0) + did
	end
end

-- The week whose contract this member is owed Marks for, or nil.
-- `paidWeek` is the last week they were paid for.
function Guilds.owed(g: Guild, userId: number, paidWeek: number): number?
	for _, c in { g.past or false, g.contract or false } :: { any } do
		if c and c.have >= c.goal and c.week > paidWeek and (c.by[key(userId)] or 0) > 0 then
			return c.week
		end
	end
	return nil
end

-- Records from the store ------------------------------------------------------------------------

local function cleanContract(raw: any): Contract?
	if
		type(raw) ~= "table"
		or not Guilds.CONTRACTS[raw.kind or ""]
		or type(raw.week) ~= "number"
		or type(raw.goal) ~= "number"
		or type(raw.have) ~= "number"
		or type(raw.by) ~= "table"
	then
		return nil
	end
	return raw
end

-- A record as it came out of the store: repaired, or nil if it is not one.
function Guilds.clean(raw: any): Guild?
	if type(raw) ~= "table" or type(raw.id) ~= "string" or type(raw.name) ~= "string" or type(raw.tag) ~= "string" then
		return nil
	end
	if type(raw.members) ~= "table" or next(raw.members) == nil then
		return nil
	end
	for id, m in raw.members do
		if type(m) ~= "table" or not tonumber(id) then
			raw.members[id] = nil
			continue
		end
		m.n = if type(m.n) == "string" then m.n else "A climber"
		m.r = if (Guilds.RANKS :: any)[m.r] then m.r else "member"
		for _, field in { "j", "s", "w", "t" } do
			m[field] = tonumber(m[field]) or 0
		end
	end
	raw.founded = tonumber(raw.founded) or 0
	raw.xp = math.max(0, tonumber(raw.xp) or 0)
	raw.week = tonumber(raw.week) or 0
	raw.weekXp = tonumber(raw.weekXp) or 0
	raw.join = if (Guilds.JOIN :: any)[raw.join] then raw.join else "request"
	raw.requests = if type(raw.requests) == "table" then raw.requests else {}
	raw.invites = if type(raw.invites) == "table" then raw.invites else {}
	raw.motd = if type(raw.motd) == "string" then raw.motd else ""
	raw.emblem = cleanEmblem(raw.emblem)
	raw.raidAt = if type(raw.raidAt) == "number" and raw.raidAt == raw.raidAt then raw.raidAt else nil
	raw.contract = cleanContract(raw.contract)
	raw.past = cleanContract(raw.past)
	local g = raw :: Guild
	if type(g.leader) ~= "number" or not g.members[key(g.leader)] then
		-- Nobody leads it: hand it on as if the leader had left.
		g.leader = -1
		Guilds.leave(g, -1)
	end
	return g
end

return Guilds

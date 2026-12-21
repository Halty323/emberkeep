--!strict
-- What is on, and when. Every event is worked out from the clock (UTC), so
-- all servers agree without asking each other:
--   Weekend Kindling   Friday 18:00 to Monday 00:00: more XP, double tokens
--   the Weekly Twist   changes every Monday (Twists.WEEKLY)
--   the Gauntlet       a seed and three twists, Monday to Sunday
--   the raid           its three books and Mythic's affix, Monday to Sunday
--   seasons            eight weeks each, one after another (Season)
--   holidays           on their dates every year (Holidays)
--
-- The owner can bend this without publishing (server/LiveOps): hold or end
-- a Kindling, choose the twist, call or end a holiday, post news. That
-- record is `Calendar.live`, and every function takes one for the tests.

local Daily = require(script.Parent.Daily)
local Gauntlet = require(script.Parent.Gauntlet)
local Holidays = require(script.Parent.Holidays)
local Raids = require(script.Parent.Raids)
local Rng = require(script.Parent.Rng)
local Season = require(script.Parent.Season)
local Twists = require(script.Parent.Twists)

export type Live = {
	kindling: string, -- auto, on, off
	kindlingUntil: number, -- when "on" or "off" runs out; 0 for never
	twist: string, -- "" for the week's own, "none", or a twist
	holiday: string, -- "" for the date's own, "none", or a holiday
	news: string,
	newsUntil: number,
}

local Calendar = {}

local DAY = 86400
local WEEK = 7 * DAY

Calendar.KINDLING_XP = 0.5 -- added to what a climb pays
Calendar.KINDLING_COLOR = Color3.fromHex("ff9a4a")
local KINDLING_FROM = 4 * DAY + 18 * 3600 -- Friday 18:00, from Monday 00:00

-- Season 1 begins on Monday 21 December 2026.
Calendar.FIRST_SEASON_DAY = 20808

Calendar.live = {
	kindling = "auto",
	kindlingUntil = 0,
	twist = "",
	holiday = "",
	news = "",
	newsUntil = 0,
} :: Live

local function weekAt(now: number): (number, number)
	local week = Daily.weekOf(Daily.dayOf(now))
	return week, Daily.weekStart(week) * DAY
end

-- Weekend Kindling ---------------------------------------------------------------

export type Kindling = { on: boolean, left: number, nextIn: number }

function Calendar.kindling(now: number, live: any?): Kindling
	local l = live or Calendar.live
	local _, monday = weekAt(now)
	local opens = monday + KINDLING_FROM
	local weekend = now >= opens
	local till = l.kindlingUntil or 0
	local held = till == 0 or now < till
	if held and l.kindling == "off" then
		return { on = false, left = 0, nextIn = (if weekend then opens + WEEK else opens) - now }
	elseif held and l.kindling == "on" and not weekend then
		return { on = true, left = (if till > 0 then till else opens + WEEK) - now, nextIn = 0 }
	end
	return {
		on = weekend,
		left = if weekend then monday + WEEK - now else 0,
		nextIn = if weekend then 0 else opens - now,
	}
end

-- The Weekly Twist -----------------------------------------------------------------

-- The one of `list` whose turn a week is: they come in rounds, each in an
-- order of its own.
local function inTurn(label: string, list: { string }, week: number): string
	local n = #list
	local function round(block: number): { string }
		return Rng.derive(label, block):shuffle(table.clone(list))
	end
	local block, at = week // n, week % n + 1
	local order = round(block)
	-- Never the same two weeks running, where two rounds meet.
	local before = round(block - 1)
	-- (The round before may have had its own swap, but only of its first two.)
	if order[1] == before[n] then
		order[1], order[2] = order[2], order[1]
	end
	return order[at]
end

function Calendar.weeklyTwist(now: number, live: any?): string?
	local l = live or Calendar.live
	if l.twist == "none" then
		return nil
	elseif l.twist and l.twist ~= "" and Twists.byId[l.twist] then
		return l.twist
	end
	return inTurn("weekly-twist", Twists.WEEKLY, (weekAt(now)))
end

-- The twists a normal climb starting now carries: the week's, and the
-- holiday's.
function Calendar.climbTwists(now: number, live: any?): { string }
	local out = {}
	local weekly = Calendar.weeklyTwist(now, live)
	if weekly then
		table.insert(out, weekly)
	end
	local holiday = Calendar.holiday(now, live)
	if holiday then
		table.insert(out, holiday.def.twist)
	end
	return out
end

-- What a climb of this kind starts with now: the seed everyone shares, if
-- it has one, and its twists. A new player's gentle climbs carry none.
function Calendar.launch(mode: string, now: number, gentle: boolean, live: any?): { seed: number?, twists: { string } }
	if mode == "daily" then
		return { seed = Daily.seedOf(Daily.dayOf(now)), twists = {} }
	elseif mode == "gauntlet" then
		local g = Calendar.gauntlet(now)
		return { seed = g.seed, twists = g.twists }
	end
	local raid = Raids.ofMode(mode)
	if raid then
		local week = Calendar.raid(now)
		return { seed = week.seed, twists = if raid.affix then { week.affix } else {} }
	elseif mode == "yard" or gentle then
		return { seed = nil, twists = {} }
	end
	return { seed = nil, twists = Calendar.climbTwists(now, live) }
end

-- Boards stay open an hour past the reset, for climbs that began before it.
Calendar.GRACE = 3600

-- The day whose daily climb has this seed, while its board is open.
function Calendar.openDay(seed: number, now: number): number?
	local today = Daily.dayOf(now)
	if seed == Daily.seedOf(today) then
		return today
	elseif seed == Daily.seedOf(today - 1) and now % DAY < Calendar.GRACE then
		return today - 1
	end
	return nil
end

-- The Gauntlet -----------------------------------------------------------------------

export type GauntletWeek = { week: number, seed: number, twists: { string }, starts: number, ends: number }

function Calendar.gauntlet(now: number): GauntletWeek
	local week, monday = weekAt(now)
	local rng = Rng.derive("gauntlet", week)
	local seed = rng:int(1, 2147483646)
	local twists: { string } = {}
	local groups: { [string]: boolean } = {}
	for _, id in rng:shuffle(table.clone(Twists.GAUNTLET)) do
		local group = Twists.byId[id].group
		if #twists < Gauntlet.TWISTS and not groups[group] then
			groups[group] = true
			table.insert(twists, id)
		end
	end
	return { week = week, seed = seed, twists = twists, starts = monday, ends = monday + WEEK }
end

function Calendar.openGauntlet(seed: number, now: number): GauntletWeek?
	for _, at in { now, now - Calendar.GRACE } do
		local g = Calendar.gauntlet(at)
		if g.seed == seed then
			return g
		end
	end
	return nil
end

-- The raid ------------------------------------------------------------------------------

export type RaidWeek = { week: number, seed: number, affix: string, starts: number, ends: number }

function Calendar.raid(now: number): RaidWeek
	local week, monday = weekAt(now)
	return {
		week = week,
		seed = Raids.seedOf(week),
		affix = inTurn("raid-affix", Twists.RAID, week),
		starts = monday,
		ends = monday + WEEK,
	}
end

-- Seasons -----------------------------------------------------------------------------

export type SeasonNow = { number: number, def: Season.Def, starts: number, ends: number }

function Calendar.season(now: number): SeasonNow
	local span = Season.WEEKS * 7
	local number = math.max(1, (Daily.dayOf(now) - Calendar.FIRST_SEASON_DAY) // span + 1)
	local first = Calendar.FIRST_SEASON_DAY + (number - 1) * span
	return { number = number, def = Season.defOf(number), starts = first * DAY, ends = (first + span) * DAY }
end

-- Holidays -------------------------------------------------------------------------------

export type HolidayNow = { def: Holidays.Def, run: string, starts: number, ends: number }

-- The day number of a date.
local function dayNumber(year: number, month: number, day: number): number
	local y = if month <= 2 then year - 1 else year
	local era = y // 400
	local ofEra = y - era * 400
	local ofYear = (153 * (month + (if month > 2 then -3 else 9)) + 2) // 5 + day - 1
	return era * 146097 + ofEra * 365 + ofEra // 4 - ofEra // 100 + ofYear - 719468
end

local function yearOf(now: number): number
	return (os.date("!*t", now) :: any).year
end

local function runOf(def: Holidays.Def, year: number): HolidayNow
	local first = dayNumber(year, def.month, def.day)
	return { def = def, run = `{def.id}:{year}`, starts = first * DAY, ends = (first + def.days) * DAY }
end

function Calendar.holiday(now: number, live: any?): HolidayNow?
	local l = live or Calendar.live
	if l.holiday == "none" then
		return nil
	end
	local year = yearOf(now)
	local called = Holidays.byId[l.holiday or ""]
	-- One that began in December may still be on in January.
	for _, y in { year - 1, year } do
		for _, def in Holidays.list do
			local h = runOf(def, y)
			if now >= h.starts and now < h.ends and (not called or called == def) then
				return h
			end
		end
	end
	if called then
		-- Called out of season: it runs until the owner ends it.
		return { def = called, run = `{called.id}:{year}`, starts = now, ends = math.huge }
	end
	return nil
end

-- The next holiday to begin.
function Calendar.nextHoliday(now: number): HolidayNow
	local best: HolidayNow? = nil
	local year = yearOf(now)
	for _, y in { year, year + 1 } do
		for _, def in Holidays.list do
			local h = runOf(def, y)
			if h.starts > now and (not best or h.starts < best.starts) then
				best = h
			end
		end
	end
	return best :: HolidayNow
end

-- The owner's record ------------------------------------------------------------------------

local NEWS_LENGTH = 200
local NEWS_SECONDS = 3 * DAY

local function time(v: any): number
	return if type(v) == "number" and v == v then math.max(0, math.floor(v)) else 0
end

-- Whatever a store or a message held, as a record that is safe to use.
function Calendar.cleanLive(raw: any): Live
	local r: any = if type(raw) == "table" then raw else {}
	local kindling = if r.kindling == "on" or r.kindling == "off" then r.kindling else "auto"
	local twist = if type(r.twist) == "string" and (r.twist == "none" or Twists.byId[r.twist]) then r.twist else ""
	local holiday = if type(r.holiday) == "string" and (r.holiday == "none" or Holidays.byId[r.holiday]) then r.holiday else ""
	return {
		kindling = kindling,
		kindlingUntil = time(r.kindlingUntil),
		twist = twist,
		holiday = holiday,
		news = if type(r.news) == "string" then string.sub(r.news, 1, NEWS_LENGTH) else "",
		newsUntil = time(r.newsUntil),
	}
end

-- The news to show now, or nil.
function Calendar.news(now: number, live: any?): string?
	local l = live or Calendar.live
	if (l.news or "") ~= "" and now < (l.newsUntil or 0) then
		return l.news
	end
	return nil
end

Calendar.HELP = "Try: status · kindling on 48 (hours) · kindling off · kindling auto · twist <name>, none or auto · "
	.. "holiday <name>, none or auto · news <text> · news off"

local function names(ids: { string }): string
	return table.concat(ids, ", ")
end

-- What the owner typed after /live. Returns the new record and a reply, or
-- nil and why not.
function Calendar.command(live: any, text: string, now: number): (Live?, string)
	local new = Calendar.cleanLive(live)
	local what, rest = string.match(text, "^%s*(%a+)%s*(.-)%s*$")
	what = string.lower(what or "")
	local word = string.lower(string.match(rest or "", "^%S*") or "")
	if what == "kindling" then
		if word == "on" or word == "off" then
			local hours = tonumber(string.match(rest or "", "%s(%d+)$") or "")
			new.kindling = word
			new.kindlingUntil = if hours then now + hours * 3600 else 0
			return new, `Kindling is {word}{if hours then ` for {hours} hours` else " until you change it"}.`
		elseif word == "auto" then
			new.kindling, new.kindlingUntil = "auto", 0
			return new, "Kindling follows the weekend again."
		end
	elseif what == "twist" then
		if word == "auto" then
			new.twist = ""
			return new, "The Weekly Twist follows the calendar again."
		elseif word == "none" then
			new.twist = "none"
			return new, "No Weekly Twist until you change it."
		elseif table.find(Twists.WEEKLY, word) then
			new.twist = word
			return new, `The Weekly Twist is {Twists.byId[word].name} until you change it.`
		end
		return nil, `No such twist. There are: {names(Twists.WEEKLY)}.`
	elseif what == "holiday" then
		if word == "auto" then
			new.holiday = ""
			return new, "Holidays follow the calendar again."
		elseif word == "none" then
			new.holiday = "none"
			return new, "No holiday until you change it."
		elseif Holidays.byId[word] then
			new.holiday = word
			return new, `{Holidays.byId[word].name} is on until you change it.`
		end
		local ids = {}
		for _, def in Holidays.list do
			table.insert(ids, def.id)
		end
		return nil, `No such holiday. There are: {names(ids)}.`
	elseif what == "news" and rest and rest ~= "" then
		if word == "off" and rest == "off" then
			new.news, new.newsUntil = "", 0
			return new, "The news is taken down."
		end
		new.news = string.sub(rest, 1, NEWS_LENGTH)
		new.newsUntil = now + NEWS_SECONDS
		return new, "Posted for three days."
	end
	return nil, Calendar.HELP
end

-- "Kindling auto · twist slow_fuse · holiday midwinter", for /live status.
function Calendar.status(now: number, live: any?): string
	local k = Calendar.kindling(now, live)
	local h = Calendar.holiday(now, live)
	local news = Calendar.news(now, live)
	return `Kindling {if k.on then "on" else "off"} · twist {Calendar.weeklyTwist(now, live) or "none"} · holiday {if h
		then h.def.id
		else "none"} · season {Calendar.season(now).number} · news {if news then `"{news}"` else "none"}`
end

return Calendar

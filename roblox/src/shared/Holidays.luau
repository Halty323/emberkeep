--!strict
-- Holidays: two or three weeks each year with their own quests, a token
-- found on every climb, a shop that takes it, a touch on the tower and
-- decorations in the Hearth (server/Festival hangs them). The cosmetics
-- come back each year, so nobody has missed one for good.
--
-- Adding a holiday is one entry below, its cosmetics in Cosmetics, and
-- (if it changes the tower) a twist in Twists.

export type Quest = { id: string, text: string, stat: string, need: number }
export type Offer = { id: string, tokens: number }
export type Def = {
	id: string,
	name: string,
	line: string,
	color: Color3,
	month: number,
	day: number, -- the first day, UTC
	days: number,
	token: string, -- one of them
	tokens: string,
	twist: string,
	decor: string, -- what server/Festival hangs
	quests: { Quest },
	shop: { Offer },
}
export type Record = {
	run: string, -- "midwinter:2026", or "" between holidays
	tokens: number,
	quests: { [string]: number },
	done: { [string]: boolean },
}

local Holidays = {}

Holidays.QUEST_TOKENS = 40
Holidays.TOKEN_EMBERS = 2 -- what a token left over turns into

Holidays.list = {
	{
		id = "midwinter",
		name = "Midwinter",
		line = "Snow over the Hearth, ice on the first floor, and a warm light in every window.",
		color = Color3.fromHex("cfeeff"),
		month = 12,
		day = 21,
		days = 17,
		token = "Snowdrop",
		tokens = "Snowdrops",
		twist = "midwinter",
		decor = "snow",
		quests = {
			{ id = "h_rooms", text = "Clear %d rooms", stat = "roomsCleared", need = 40 },
			{ id = "h_lanterns", text = "Relight %d lanterns", stat = "relights", need = 40 },
			{ id = "h_bosses", text = "Defeat %d bosses", stat = "bossKills", need = 6 },
			{ id = "h_reactions", text = "Set off %d reactions", stat = "reactions", need = 120 },
			{ id = "h_chests", text = "Open %d chests", stat = "chests", need = 10 },
		},
		shop = {
			{ id = "title_snowbound", tokens = 100 },
			{ id = "trail_garland", tokens = 200 },
			{ id = "familiar_snowmoth", tokens = 300 },
			{ id = "lantern_yule", tokens = 450 },
		},
	},
	{
		id = "thaw",
		name = "Spring Thaw",
		line = "The ice lets go, and the courtyard is in flower.",
		color = Color3.fromHex("ffc8dc"),
		month = 3,
		day = 20,
		days = 17,
		token = "Petal",
		tokens = "Petals",
		twist = "spring_thaw",
		decor = "flowers",
		quests = {
			{ id = "h_rooms", text = "Clear %d rooms", stat = "roomsCleared", need = 40 },
			{ id = "h_props", text = "Break %d crates and barrels", stat = "props", need = 40 },
			{ id = "h_bosses", text = "Defeat %d bosses", stat = "bossKills", need = 6 },
			{ id = "h_foes", text = "Defeat %d foes", stat = "kills", need = 250 },
			{ id = "h_secrets", text = "Find %d secret rooms", stat = "secrets", need = 3 },
		},
		shop = {
			{ id = "title_thawed", tokens = 100 },
			{ id = "trail_blossom", tokens = 200 },
			{ id = "familiar_nestling", tokens = 300 },
			{ id = "lantern_bloom", tokens = 450 },
		},
	},
} :: { Def }

Holidays.byId = {} :: { [string]: Def }
for _, def in Holidays.list do
	Holidays.byId[def.id] = def
end

-- The holiday a run ("thaw:2027") belongs to.
function Holidays.defOf(run: string): Def?
	return Holidays.byId[string.match(run, "^(%a+):") or ""]
end

-- What one climb finds. Weekend Kindling doubles it.
function Holidays.tokens(climb: { rooms: number, bosses: number, won: boolean }, kindling: boolean): number
	local n = climb.rooms + climb.bosses * 5 + (if climb.won then 10 else 0)
	return if kindling then n * 2 else n
end

local function whole(v: any): number
	return if type(v) == "number" and v == v then math.max(0, math.floor(v)) else 0
end

-- A saved record repaired, or a fresh one for `run`.
function Holidays.clean(raw: any, run: string): Record
	local r: Record = { run = run, tokens = 0, quests = {}, done = {} }
	if type(raw) ~= "table" or type(raw.run) ~= "string" then
		return r
	end
	r.run = raw.run
	r.tokens = whole(raw.tokens)
	local def = Holidays.defOf(r.run)
	if def then
		for _, q in def.quests do
			if type(raw.quests) == "table" and whole(raw.quests[q.id]) > 0 then
				r.quests[q.id] = math.min(whole(raw.quests[q.id]), q.need)
			end
			if type(raw.done) == "table" and raw.done[q.id] == true then
				r.done[q.id] = true
			end
		end
	end
	return r
end

-- Moves on to the holiday that is on now (nil for none). Returns the record
-- to keep, and Embers for the tokens the last one left behind.
function Holidays.roll(r: Record, run: string?): (Record, number)
	local now = run or ""
	if r.run == now then
		return r, 0
	end
	return Holidays.clean(nil, now), r.tokens * Holidays.TOKEN_EMBERS
end

function Holidays.progress(r: Record, quest: Quest): number
	return if r.done[quest.id] then quest.need else math.min(quest.need, r.quests[quest.id] or 0)
end

function Holidays.text(quest: Quest): string
	return string.format(quest.text, quest.need)
end

-- Adds a climb's numbers to the holiday's quests, and their tokens to the
-- purse. Returns the quests it finished.
function Holidays.advance(r: Record, def: Def, numbers: { [string]: number }): { Quest }
	local finished = {}
	for _, quest in def.quests do
		local n = numbers[quest.stat] or 0
		if n > 0 and not r.done[quest.id] then
			r.quests[quest.id] = math.min(quest.need, (r.quests[quest.id] or 0) + n)
			if r.quests[quest.id] >= quest.need then
				r.done[quest.id] = true
				r.tokens += Holidays.QUEST_TOKENS
				table.insert(finished, quest)
			end
		end
	end
	return finished
end

function Holidays.price(def: Def, id: string): number?
	for _, offer in def.shop do
		if offer.id == id then
			return offer.tokens
		end
	end
	return nil
end

return Holidays

--!strict
-- Deeds: one-time feats that open the bigger things in the tower. Eight
-- open Great Relics, seven open Callings and two open whole floors. The
-- wall in the Hearth shows each deed and how far along it is, and a player
-- can pin three to their screen.
--
-- `climb` deeds count within one climb and keep the best; `total` deeds add
-- up over every climb. What a deed opens arrives with its own update: a
-- deed done before that is kept, and opens it the moment it arrives.
--
-- Pure data and rules: no Instances.

local Floors = require(script.Parent.Floors)

local Deeds = {}

export type Deed = {
	id: string,
	text: string, -- what to do
	need: number,
	how: string, -- climb or total
	opens: string, -- great, calling or floor
	name: string, -- the name of what it opens
	line: string, -- what that is
}
export type Record = {
	counts: { [string]: number },
	done: { [string]: boolean },
	pins: { string },
}
-- What the rest of a profile already says.
export type Facts = { wins: number, bosses: { [string]: number } }

local function deed(id: string, text: string, need: number, how: string, opens: string, name: string, line: string): Deed
	return { id = id, text = text, need = need, how = how, opens = opens, name = name, line = line }
end

Deeds.list = {
	deed("wax_twin", "Beat the Chandler", 1, "total", "great", "Wax Twin", "A wax copy of you that casts when you cast."),
	deed(
		"comet_stride",
		"Win a fight with only dashes and bombs",
		1,
		"climb",
		"great",
		"Comet Stride",
		"A long dash that strikes everything in its way."
	),
	deed(
		"lamplit_choir",
		"Relight 10 lanterns in one climb",
		10,
		"climb",
		"great",
		"Lamplit Choir",
		"Every lantern you relight casts your spell."
	),
	deed(
		"blood_candle",
		"Beat a boss on your last heart",
		1,
		"climb",
		"great",
		"Blood Candle",
		"A single heart, and three wards for every fight."
	),
	deed(
		"storm_kite",
		"Beat the Hour Keeper without his hands touching you",
		1,
		"climb",
		"great",
		"Storm Kite",
		"Jump twice, and rain spells down from the air."
	),
	deed(
		"cinder_chain",
		"Fell five foes within three seconds",
		5,
		"climb",
		"great",
		"Cinder Chain",
		"Chained foes share what each of them suffers."
	),
	deed(
		"orbit_heart",
		"Take three of Death's bargains in one climb",
		3,
		"climb",
		"great",
		"Orbit Heart",
		"Your spells circle you before they fly."
	),
	deed("two_books", "Cause eight different reactions in one climb", 8, "climb", "great", "Two Books", "Carry a second spellbook."),
	deed("bombardier", "Fell 20 foes with bombs", 20, "total", "calling", "Bombardier", "Bombs first, books second."),
	deed("lamplighter", "Relight 100 lanterns", 100, "total", "calling", "Lamplighter", "The light itself fights for you."),
	deed("dancer", "Clear a floor without being hurt", 1, "climb", "calling", "Dancer", "Never where the blow lands."),
	deed("waxwright", "Beat the Chandler twice", 2, "total", "calling", "Waxwright", "Wax that walks and works."),
	deed("gambler", "Buy something from every merchant in a climb you win", 1, "climb", "calling", "Gambler", "Trust the dice."),
	deed("warden", "Block 50 hits", 50, "total", "calling", "Warden", "A guard that strikes back."),
	deed("lifelight", "Rekindle allies 10 times, or win alone", 10, "total", "calling", "Lifelight", "Keeps every light burning."),
	deed(
		"theatre",
		"Beat four different bosses from the middle floors",
		4,
		"total",
		"floor",
		"The Keepers' Theatre",
		"A new middle floor, and its boss."
	),
	deed("observatory", "Win a climb", 1, "total", "floor", "The Observatory", "A new middle floor, and its boss."),
} :: { Deed }

Deeds.byId = {} :: { [string]: Deed }
for _, d in Deeds.list do
	Deeds.byId[d.id] = d
end

Deeds.PINS = 3
Deeds.LAST_HEART = 2 -- half hearts
Deeds.QUICK_FALLS = 3 -- seconds for five foes
Deeds.SMALL_FIGHT = 3 -- a fight of fewer foes is no feat

Deeds.COLORS = {
	great = Color3.fromHex("ffcf6a"),
	calling = Color3.fromHex("9fd3ff"),
	floor = Color3.fromHex("b7ddc0"),
}
Deeds.KINDS = { great = "Great Relic", calling = "Calling", floor = "Floor" }

-- What has arrived in the game. Every update that brings one adds it here.
Deeds.ARRIVED = {
	wax_twin = true,
	comet_stride = true,
	lamplit_choir = true,
	blood_candle = true,
	storm_kite = true,
	cinder_chain = true,
	orbit_heart = true,
	two_books = true,
	bombardier = true,
	lamplighter = true,
	dancer = true,
	waxwright = true,
	gambler = true,
	warden = true,
	lifelight = true,
	theatre = true,
	observatory = true,
} :: { [string]: boolean }

function Deeds.newRecord(): Record
	return { counts = {}, done = {}, pins = {} }
end

function Deeds.clean(raw: any): Record
	local out = Deeds.newRecord()
	if type(raw) ~= "table" then
		return out
	end
	if type(raw.counts) == "table" then
		for id, n in raw.counts do
			if Deeds.byId[id] and type(n) == "number" and n == n and n > 0 then
				out.counts[id] = math.floor(n)
			end
		end
	end
	if type(raw.done) == "table" then
		for id, v in raw.done do
			if Deeds.byId[id] and v == true then
				out.done[id] = true
			end
		end
	end
	if type(raw.pins) == "table" then
		for _, id in raw.pins do
			if type(id) == "string" and Deeds.byId[id] and not table.find(out.pins, id) and #out.pins < Deeds.PINS then
				table.insert(out.pins, id)
			end
		end
	end
	return out
end

-- What the profile itself proves, so wins and bosses from before the wall
-- was built count.
local function proven(id: string, facts: Facts): number
	if id == "observatory" then
		return facts.wins
	elseif id == "wax_twin" or id == "waxwright" then
		return if facts.bosses.crypt then 1 else 0
	elseif id == "theatre" then
		local n = 0
		for _, floor in Floors.list do
			if floor.band == "middle" and facts.bosses[floor.id] then
				n += 1
			end
		end
		for _, floor in Floors.versions do
			if floor.band == "middle" and facts.bosses[floor.id] then
				n += 1
			end
		end
		return n
	end
	return 0
end

-- How far along a deed is, with what this climb has counted so far.
function Deeds.progress(d: Deed, record: Record, facts: Facts, climb: { [string]: number }?): number
	if record.done[d.id] then
		return d.need
	end
	local kept = record.counts[d.id] or 0
	local now = climb and climb[d.id] or 0
	local n = if d.how == "total" then kept + now else math.max(kept, now)
	return math.clamp(math.max(n, proven(d.id, facts)), 0, d.need)
end

-- Every deed that is done by now, marked or not.
function Deeds.reached(record: Record, facts: Facts): { [string]: boolean }
	local out = {}
	for _, d in Deeds.list do
		if Deeds.progress(d, record, facts) >= d.need then
			out[d.id] = true
		end
	end
	return out
end

-- Marks what is now done, and answers which deeds are new.
function Deeds.settle(record: Record, facts: Facts, climb: { [string]: number }?): { Deed }
	local new = {}
	for _, d in Deeds.list do
		if not record.done[d.id] and Deeds.progress(d, record, facts, climb) >= d.need then
			record.done[d.id] = true
			table.insert(new, d)
		end
	end
	return new
end

-- A climb is over: its counts are kept.
function Deeds.keep(record: Record, climb: { [string]: number })
	for id, n in climb do
		local d = Deeds.byId[id]
		if d and n > 0 then
			local kept = record.counts[id] or 0
			record.counts[id] = math.min(d.need, if d.how == "total" then kept + n else math.max(kept, n))
		end
	end
end

-- Pins a deed, or takes the pin out. The oldest pin makes room.
function Deeds.pin(record: Record, id: string): boolean
	if not Deeds.byId[id] or record.done[id] then
		return false
	end
	local at = table.find(record.pins, id)
	if at then
		table.remove(record.pins, at)
		return true
	end
	table.insert(record.pins, id)
	while #record.pins > Deeds.PINS do
		table.remove(record.pins, 1)
	end
	return true
end

-- The pins worth showing: deeds done leave the screen.
function Deeds.pinned(record: Record): { Deed }
	local out = {}
	for _, id in record.pins do
		if not record.done[id] then
			table.insert(out, Deeds.byId[id])
		end
	end
	return out
end

return Deeds

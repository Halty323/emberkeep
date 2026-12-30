--!strict
-- The tower remembers. What each player has woken, who holds a grudge
-- against them, which bosses have learned from being beaten, and how all of
-- that shapes the next climb.
--
--   woken    things asleep in the tower: elite traits, champions, foes and
--            second versions of its floors (those only once the floor's usual
--            boss is beaten). After
--            a climb that cleared a floor the player picks one card, and
--            that thing is part of the tower from then on. It is certain to
--            be in the very next climb, and its gift (a relic or a held
--            item) is offered there. Until then its gift is in no pool.
--            Two whole floors open by a deed instead of a card, and are
--            kept in the same list from then on ("place").
--   grudge   whoever felled the player waits on that floor next climb. It
--            has a name, casts the book they carried and holds a relic it
--            took from them.
--   learned  a boss beaten once has a new move from then on.
--
-- A party shares one tower: everything any member has woken. The daily
-- tower, the Gauntlet, raids and the yard are the same for everyone, so
-- nobody's memory touches them.
--
-- Waking makes the tower wider, not harder: a woken thing takes the place
-- of another foe. Heat is what makes it harder.
--
-- Pure data and rules: no Instances.

local FloorGen = require(script.Parent.FloorGen)
local Folk = require(script.Parent.Folk)
local Floors = require(script.Parent.Floors)
local Foes = require(script.Parent.Foes)
local Mastery = require(script.Parent.Mastery)
local Rng = require(script.Parent.Rng)

local Waking = {}

export type Gift = { kind: string, id: string } -- kind: relic or item
export type Thing = {
	id: string, -- an elite trait or a foe kind
	kind: string, -- elite, champion, foe, floor or place
	name: string,
	line: string, -- what it does, for its card
	gift: Gift,
	color: Color3,
	gifts: { Gift }?, -- all of them, when it brings more than one
	home: string?, -- the floor a foe keeps to, none if it turns up on any; the floor a version is of
}
export type Grudge = {
	name: string,
	kind: string, -- the foe kind, or a boss's
	boss: boolean,
	floor: number,
	book: string, -- the book it copied
	relics: { string }, -- what it took
	wins: number, -- how many times it has felled this player
}
export type Held = { user: number, grudge: Grudge } -- a grudge in a party's tower
export type Tower = {
	woken: { string },
	fresh: { string }, -- woken since the last climb: certain to be in this one
	learned: { string }, -- the floors whose bosses know their new move
	grudges: { Held },
	-- The people of the tower (Shared/Folk).
	freed: { string }, -- by anyone in the party
	missing: { string }, -- still locked up somewhere
	captive: string?, -- who sits in this climb's cage, "" once it is open
	cage: number?, -- the floor of the cage
	visits: { string }, -- whose room each floor had, "" for nobody's
	ways: { [string]: Folk.Way }, -- the stairs taken, by the floor they led to
}
export type Record = {
	woken: { string }, -- in the order they were woken
	fresh: { string },
	offer: { string }, -- cards waiting for a choice
	grudge: Grudge?,
}

local function thing(
	id: string,
	kind: string,
	name: string,
	line: string,
	giftKind: string,
	gift: string,
	color: string,
	home: string?
): Thing
	return {
		id = id,
		kind = kind,
		name = name,
		line = line,
		gift = { kind = giftKind, id = gift },
		color = Color3.fromHex(color),
		home = home,
	}
end

Waking.list = {
	thing(
		"mirrored",
		"elite",
		"Mirrored foes",
		"Every few seconds the next spell to hit one flies straight back.",
		"relic",
		"return_to_sender",
		"d5e6f2"
	),
	thing(
		"tethered",
		"elite",
		"Tethered foes",
		"Chained to a dead lantern. Light it, or nothing hurts them.",
		"relic",
		"lamp_oil",
		"e8a94a"
	),
	thing("leeching", "elite", "Leeching foes", "They heal whenever they hurt you.", "relic", "shared_bread", "d9596a"),
	thing("blinking", "elite", "Blinking foes", "Hit one and it vanishes, then steps out behind you.", "relic", "swap_charm", "7fe0c8"),
	thing("stormbound", "elite", "Stormbound foes", "Lightning strikes where you stood a moment ago.", "relic", "elemental_dice", "a99cff"),
	thing("haunted", "elite", "Haunted foes", "When one falls, its ghost fights on for five seconds.", "relic", "bone_candle", "dfe6cf"),
	thing(
		"grand_mimic",
		"champion",
		"The Grand Mimic",
		"A vault with teeth that throws its own treasure at you.",
		"item",
		"hungry_chest",
		"e0b050"
	),
	thing(
		"kegmaster",
		"champion",
		"The Kegmaster",
		"Rolls kegs down the room. Hit one and it rolls back.",
		"item",
		"rolling_keg",
		"c9803f"
	),
	thing(
		"lamp_thief",
		"champion",
		"The Lamp Thief King",
		"Steals the lanterns and wears their light as armour.",
		"item",
		"pocket_dark",
		"ffcf6a"
	),
	thing(
		"swarm_mother",
		"champion",
		"The Swarm Mother",
		"Her brood shields her. Thin it out, or lead it away from her.",
		"item",
		"paper_swarm",
		"b7a6d8"
	),
	thing("duelist", "champion", "The Duelist", "One on one: dashes, parries and honest tells.", "item", "parry_glove", "e06a5a"),
	thing("bellringer", "champion", "The Bellringer", "Every toll changes the beat of the whole room.", "item", "stopped_watch", "d8c07a"),
	thing(
		"doorkeeper",
		"foe",
		"The Doorkeeper",
		"Its door stops every spell. Go round it, or dash right through.",
		"relic",
		"spring_heels",
		"b08a5a"
	),
	thing("pilferer", "foe", "The Pilferer", "Steals coins and runs. Catch it for twice what it took.", "relic", "coin_shot", "a9b86a"),
	thing("mender", "foe", "The Mender", "Heals its friends along a thread. Walk through it.", "relic", "tug_rope", "f0a8b8"),
	thing("kegling", "foe", "The Kegling", "A keg on legs with a lit fuse. Pop it among its friends.", "relic", "powder_trail", "ff9a5a"),
	thing(
		"sighter",
		"foe",
		"The Sighter",
		"Draws a line of light, then fires along it. Get behind a pillar.",
		"relic",
		"shadow_cloak",
		"e06a5a"
	),
	thing("mimic", "foe", "The Mimic", "Not every chest is one. Watch for the blink, and strike first.", "relic", "trophy_hook", "e0b050"),
	thing("angler", "foe", "The Angler", "That light over the water is its lure. Shoot it.", "relic", "leaky_boots", "6fc0c4", "cistern"),
	thing("tocker", "foe", "The Tocker", "It moves only while you do. Stand still and aim.", "relic", "porcelain_doll", "d8c890", "belfry"),
	thing(
		"shade",
		"foe",
		"The Keeper's Shade",
		"Dashes and casts as you do. Strike while it is winded.",
		"relic",
		"keepers_mirror",
		"9a90e0",
		"hearth"
	),
	thing("sunspot", "foe", "The Sunspot", "Burning floor that spreads. Strike it early.", "relic", "second_sun", "ffb04a", "hearth"),
	thing(
		"stores",
		"floor",
		"The Shattered Stores",
		"Another cellar: jars of sparks to break, and the Collector.",
		"relic",
		"ember_net",
		"c9b0ff",
		"cellar"
	),
	thing(
		"tidal",
		"floor",
		"The Tidal Cistern",
		"Another cistern: the water comes and goes, and the Old Diver walks in it.",
		"relic",
		"bottle_rocket",
		"8fe0cc",
		"cistern"
	),
	thing(
		"burnt",
		"floor",
		"The Burnt Halls",
		"Other halls: fire runs across them, and behind it the Stag of Ash.",
		"relic",
		"spore_pouch",
		"ff9f5e",
		"halls"
	),
	thing(
		"blind",
		"floor",
		"The Blind Crypt",
		"Another crypt: no light but your own, and the Gravedigger.",
		"relic",
		"moth_lantern",
		"a6acd8",
		"crypt"
	),
	thing(
		"inked",
		"floor",
		"The Inkbound Archive",
		"Another archive: ink in the aisles, shelves to topple, and the Misprint.",
		"relic",
		"ink_well",
		"b49ae0",
		"archive"
	),
	thing(
		"glassworks",
		"floor",
		"The Glassworks",
		"Another kiln: hot glass that splits spells, and the Glassblower.",
		"relic",
		"glaziers_heel",
		"ffc9a8",
		"kiln"
	),
	thing(
		"stopped",
		"floor",
		"The Stopped Belfry",
		"Another belfry: spells hang until the bell strikes. The Cuckoo does not wait.",
		"relic",
		"alchemists_spoon",
		"bfe0d8",
		"belfry"
	),
	thing(
		"dying",
		"floor",
		"The Dying Hearth",
		"Another way to end: the light runs low, and the First Keeper sits by it.",
		"relic",
		"jugglers_gloves",
		"ff9a6a",
		"hearth"
	),
} :: { Thing }

-- The floors that open by a deed of the same id. Each brings three relics.
local function place(id: string, line: string, color: string, gifts: { string }): Thing
	local list = {}
	for _, gift in gifts do
		table.insert(list, { kind = "relic", id = gift })
	end
	return {
		id = id,
		kind = "place",
		name = Floors.byId[id].name,
		line = line,
		gift = list[1],
		gifts = list,
		color = Color3.fromHex(color),
	}
end
Waking.places = {
	place(
		"theatre",
		"Scenery drops in mid-fight, puppets hang from strings, and the boss plays those you beat.",
		"e08a8a",
		{ "paper_birds", "tin_soldier", "stained_glass" }
	),
	place(
		"observatory",
		"You jump high and fall slowly under a dome of glass, and the stars come down.",
		"a9bcff",
		{ "piggy_bank", "slow_match", "dragons_throat" }
	),
} :: { Thing }

Waking.byId = {} :: { [string]: Thing }
Waking.ELITES = {} :: { string }
Waking.CHAMPIONS = {} :: { string }
Waking.FOES = {} :: { string }
Waking.VERSIONS = {} :: { string }
local GROUPS =
	{ elite = Waking.ELITES, champion = Waking.CHAMPIONS, foe = Waking.FOES, floor = Waking.VERSIONS } :: { [string]: { string } }
for _, t in Waking.list do
	Waking.byId[t.id] = t
	table.insert(GROUPS[t.kind], t.id)
end
for _, t in Waking.places do
	Waking.byId[t.id] = t
end

Waking.CARDS = 3 -- cards to choose from after a climb
Waking.CHAMPION_CHANCE = 0.5 -- of a champion on a floor above the first
Waking.VERSION_CHANCE = 0.5 -- of a floor being its other version, once that is awake
Waking.PLACE_CHANCE = 0.4 -- of each floor that opened by a deed being on the way
Waking.GRUDGE_RELICS = 3 -- the most a grudge can hold
Waking.GUESTS = 3 -- how many kinds of woken foes a floor has, besides those at home there
Waking.GUEST_WEIGHT = 1 -- in a floor's crowd (its own foes add up to about ten)
Waking.FAR_HOME = 3 -- a fresh foe that lives higher than this comes down to meet you

-- What each boss does from its first defeat on (server Kinds/Lessons).
Waking.LESSONS = {
	cellar = "Now he throws the lantern. Follow the light.",
	cistern = "Now she drags an island under. Watch which lantern shakes.",
	halls = "Now it grows false hearts. They burst into spores.",
	crypt = "Now she lights the wax from both ends.",
	archive = "Now it freezes your spells and sends them back.",
	kiln = "Now she throws half-fired Clinkers out of her door.",
	belfry = "Now he stops the hands dead, then sweeps the other way.",
	hearth = "Now it casts your own spellbook, exactly as you do.",
	stores = "Now he throws the jar before you can fill it.",
	tidal = "Now he leaves mines in the high water. Watch for bubbles.",
	burnt = "Now its ashes charge back the way it came.",
	blind = "Now the graves you leave open wake the dead.",
	inked = "Now he strikes orders out. Do the opposite of those.",
	glassworks = "Now her bubbles burst into splinters.",
	stopped = "Now a second bird answers from the clock across the room.",
	dying = "Now they dash straight at you when they have cast.",
	theatre = "Now he plays two parts at once.",
	observatory = "Now she draws a second figure over the first.",
} :: { [string]: string }

-- What a player keeps -----------------------------------------------------------

function Waking.newRecord(): Record
	return { woken = {}, fresh = {}, offer = {}, grudge = nil }
end

-- Known ids, each once.
local function known(list: any, among: { string }?): { string }
	local out: { string } = {}
	if type(list) == "table" then
		for _, id in list do
			if type(id) == "string" and Waking.byId[id] and not table.find(out, id) then
				if not among or table.find(among, id) then
					table.insert(out, id)
				end
			end
		end
	end
	return out
end

function Waking.cleanGrudge(raw: any): Grudge?
	if type(raw) ~= "table" or type(raw.name) ~= "string" or type(raw.kind) ~= "string" or type(raw.floor) ~= "number" then
		return nil
	end
	local def = Foes[raw.kind]
	if type(def) ~= "table" or not def.health or raw.floor ~= raw.floor then
		return nil
	end
	local relics = {}
	if type(raw.relics) == "table" then
		for _, id in raw.relics do
			if type(id) == "string" and #relics < Waking.GRUDGE_RELICS then
				table.insert(relics, id)
			end
		end
	end
	return {
		name = string.sub(raw.name, 1, 40),
		kind = raw.kind,
		boss = def.boss == true,
		floor = math.clamp(math.floor(raw.floor), 1, 5),
		book = if type(raw.book) == "string" and #raw.book < 200 then raw.book else "",
		relics = relics,
		wins = if type(raw.wins) == "number" and raw.wins == raw.wins then math.clamp(math.floor(raw.wins), 1, 99) else 1,
	}
end

-- A record as it came out of the store.
function Waking.clean(raw: any): Record
	if type(raw) ~= "table" then
		return Waking.newRecord()
	end
	local woken = known(raw.woken)
	local offer = {}
	for _, id in known(raw.offer) do
		if not table.find(woken, id) and #offer < Waking.CARDS then
			table.insert(offer, id)
		end
	end
	return {
		woken = woken,
		fresh = known(raw.fresh, woken),
		offer = offer,
		grudge = Waking.cleanGrudge(raw.grudge),
	}
end

-- Choosing what wakes -------------------------------------------------------------

-- Whether a thing may be woken yet: a floor's other version waits until its
-- usual boss is beaten.
function Waking.ready(id: string, bosses: { [string]: number }?): boolean
	local t = Waking.byId[id]
	return t.kind ~= "floor" or (bosses ~= nil and bosses[t.home :: string] ~= nil)
end

local ORDER = { "elite", "champion", "foe" }

-- The cards after a climb, in an order of the player's own: three of
-- different kinds while there are, or else more of the rest. A floor's other
-- version is among them whenever one is ready, in place of another kind, a
-- different one each time. `bosses` is who the player has beaten.
function Waking.offer(record: Record, user: number, bosses: { [string]: number }?): { string }
	local rng = Rng.derive("waking", user, #record.woken)
	local asleep = { elite = {}, champion = {}, foe = {}, floor = {} } :: { [string]: { string } }
	for _, t in Waking.list do
		if not table.find(record.woken, t.id) and Waking.ready(t.id, bosses) then
			table.insert(asleep[t.kind], t.id)
		end
	end
	local out: { string } = {}
	local function take(list: { string })
		if #list > 0 and #out < Waking.CARDS then
			table.insert(out, table.remove(list, rng:int(1, #list)) :: string)
		end
	end
	local without = if #asleep.floor > 0 then ORDER[#record.woken % #ORDER + 1] else ""
	for _, kind in ORDER do
		if kind ~= without then
			take(asleep[kind])
		end
	end
	take(asleep.floor)
	local rest = {}
	for _, list in { asleep.elite, asleep.champion, asleep.foe, asleep.floor } do
		for _, id in list do
			table.insert(rest, id)
		end
	end
	while #out < Waking.CARDS and #rest > 0 do
		take(rest)
	end
	return out
end

-- Takes one of the cards on offer. False if it is not one of them.
function Waking.wake(record: Record, id: string): boolean
	if not table.find(record.offer, id) or table.find(record.woken, id) or not Waking.byId[id] then
		return false
	end
	table.insert(record.woken, id)
	table.insert(record.fresh, id)
	record.offer = {}
	return true
end

-- Opens the floors whose deeds are done: each is certain to be in the next
-- climb. Answers what is new.
function Waking.open(record: Record, done: { [string]: boolean }): { string }
	local new = {}
	for _, t in Waking.places do
		if done[t.id] and not table.find(record.woken, t.id) then
			table.insert(record.woken, t.id)
			table.insert(record.fresh, t.id)
			table.insert(new, t.id)
		end
	end
	return new
end

-- How many of the cards are awake.
function Waking.awake(record: Record): number
	local n = 0
	for _, id in record.woken do
		n += if Waking.byId[id].kind ~= "place" then 1 else 0
	end
	return n
end

-- Whether a gift may turn up for a climber: anything that is nobody's gift,
-- and the gifts of what they have woken.
local GIFTS: { [string]: string } = {} -- gift id -> what it takes
for _, t in Waking.list do
	GIFTS[t.gift.id] = t.id
end
for _, t in Waking.places do
	for _, gift in t.gifts :: { Gift } do
		GIFTS[gift.id] = t.id
	end
end
function Waking.giftOf(id: string): string?
	return GIFTS[id]
end
function Waking.has(woken: { string }?, gift: string): boolean
	local needs = GIFTS[gift]
	return needs == nil or (woken ~= nil and table.find(woken, needs) ~= nil)
end

-- Grudges -------------------------------------------------------------------------

local NAMES = {
	"Skarn",
	"Mirrow",
	"Old Tamsin",
	"Pell",
	"Grizzock",
	"Ottoline",
	"Vesk",
	"Brindle",
	"Morrow",
	"Hask",
	"Little Odd",
	"Quill",
	"Sorrel",
	"Dunmore",
	"Fetch",
	"Ibbot",
	"Wick",
	"Marrow",
	"Nettle",
	"Rook",
}
local BYNAMES = {
	"the Unpaid",
	"Who Waited",
	"Candle-Eater",
	"the Patient",
	"of the Third Step",
	"Page-Thief",
	"the Loud",
	"Light-Fingers",
	"the Twice-Fed",
	"Who Counts",
	"the Unburnt",
	"Heart-Collector",
	"the Polite",
	"Door-Holder",
	"the Late",
	"Soot-Tongue",
}

function Waking.nameFor(rng: Rng.Rng): string
	return `{rng:pick(NAMES)} {rng:pick(BYNAMES)}`
end

-- Every floor with a boss a climb can meet: the eight, their versions, and
-- the two that open by a deed.
function Waking.floors(): { Floors.Floor }
	local out = table.clone(Floors.list)
	table.move(Floors.versions, 1, #Floors.versions, #out + 1, out)
	table.move(Floors.more, 1, #Floors.more, #out + 1, out)
	return out
end

-- A foe kind in words: "the Hearth Warden", "a charger".
function Waking.kindName(kind: string): string
	local t = Waking.byId[kind]
	if t then
		return if t.kind == "foe" then "a " .. string.gsub(t.name, "^The ", "") else t.name
	end
	for _, floor in Waking.floors() do
		if floor.boss.kind == kind then
			local words = string.gsub(string.lower(floor.boss.name), "(%a)([%w']*)", function(a, b)
				return string.upper(a) .. b
			end)
			-- "The Stag of Ash"
			return (string.gsub(words, " Of ", " of "))
		end
	end
	return "a " .. string.gsub(kind, "_", " ")
end

-- Whoever felled a player remembers it. `by` is who they were to begin
-- with: a grudge that wins again keeps its name and everything it took.
function Waking.fell(
	record: Record,
	user: number,
	kind: string,
	floor: number,
	book: string,
	relics: { string },
	seed: number,
	again: boolean
): Grudge?
	local def = (Foes :: any)[kind]
	if type(def) ~= "table" or not def.health or def.inert then
		return nil
	end
	local rng = Rng.derive("grudge", user, seed, floor)
	local old = record.grudge
	local grudge: Grudge
	if again and old then
		grudge = old
		grudge.wins += 1
		grudge.floor = floor
	else
		grudge = {
			name = Waking.nameFor(rng),
			kind = kind,
			boss = def.boss == true,
			floor = floor,
			book = "",
			relics = {},
			wins = 1,
		}
	end
	grudge.book = book
	local left = {}
	for _, id in relics do
		if not table.find(grudge.relics, id) then
			table.insert(left, id)
		end
	end
	if #left > 0 and #grudge.relics < Waking.GRUDGE_RELICS then
		table.insert(grudge.relics, rng:pick(left))
	end
	record.grudge = grudge
	return grudge
end

-- The tower a party climbs --------------------------------------------------------

function Waking.emptyTower(): Tower
	return { woken = {}, fresh = {}, learned = {}, grudges = {}, freed = {}, missing = {}, visits = {}, ways = {} }
end

-- Every floor whose boss a player has beaten.
function Waking.learnedOf(bosses: { [string]: number }): { string }
	local out = {}
	for _, floor in Waking.floors() do
		if Mastery.bossTier(bosses[floor.id]) > 0 then
			table.insert(out, floor.id)
		end
	end
	return out
end

export type Member = { user: number, record: Record, bosses: { [string]: number }, freed: { string }? }

-- Everything any member has woken, everyone's fresh wakings and grudges,
-- and the new moves of every boss any of them has beaten. (Which climbs
-- are shaped by it: Climbs.remembers.)
function Waking.tower(members: { Member }): Tower
	local tower = Waking.emptyTower()
	local function add(list: { string }, ids: { string })
		for _, id in ids do
			if not table.find(list, id) then
				table.insert(list, id)
			end
		end
	end
	for _, m in members do
		add(tower.woken, m.record.woken)
		add(tower.fresh, m.record.fresh)
		add(tower.learned, Waking.learnedOf(m.bosses))
		if m.record.grudge then
			table.insert(tower.grudges, { user = m.user, grudge = table.clone(m.record.grudge) })
		end
		add(tower.freed, m.freed or {})
	end
	-- Still locked up: whoever nobody here has freed, or else whoever is
	-- new to one of them.
	for _, person in Folk.list do
		if not table.find(tower.freed, person.id) then
			table.insert(tower.missing, person.id)
		end
	end
	if #tower.missing == 0 then
		for _, m in members do
			for _, person in Folk.list do
				if not table.find(m.freed or {}, person.id) then
					add(tower.missing, { person.id })
				end
			end
		end
	end
	return tower
end

-- A tower as it came out of a teleport or a saved climb.
function Waking.cleanTower(raw: any): Tower
	local tower = Waking.emptyTower()
	if type(raw) ~= "table" then
		return tower
	end
	tower.woken = known(raw.woken)
	tower.fresh = known(raw.fresh, tower.woken)
	if type(raw.learned) == "table" then
		for _, id in raw.learned do
			if type(id) == "string" and Floors.byId[id] and not table.find(tower.learned, id) then
				table.insert(tower.learned, id)
			end
		end
	end
	if type(raw.grudges) == "table" then
		for _, held in raw.grudges do
			local grudge = if type(held) == "table" then Waking.cleanGrudge(held.grudge) else nil
			if grudge and type(held.user) == "number" and #tower.grudges < 4 then
				table.insert(tower.grudges, { user = held.user, grudge = grudge })
			end
		end
	end
	tower.freed = Folk.known(raw.freed)
	tower.missing = Folk.known(raw.missing)
	if type(raw.captive) == "string" and (raw.captive == "" or Folk.byId[raw.captive]) and type(raw.cage) == "number" then
		tower.captive, tower.cage = raw.captive, raw.cage
	end
	if type(raw.visits) == "table" then
		for floor = 1, Floors.FLOORS do
			local who = raw.visits[floor]
			if type(who) ~= "string" then
				break
			end
			table.insert(tower.visits, if Folk.byId[who] then who else "")
		end
	end
	if type(raw.ways) == "table" then
		for floor = 1, Floors.FLOORS do
			tower.ways[tostring(floor)] = Folk.cleanWay(raw.ways[tostring(floor)])
		end
	end
	return tower
end

-- Where a floor's memories wait -----------------------------------------------------

export type Placed = {
	champion: { room: string, id: string, fresh: boolean }?,
	elites: { [string]: string }, -- room id -> the fresh trait certain to be there
	foes: { [string]: string }, -- room id -> the fresh foe certain to be there
	grudges: { [string]: { number } }, -- room id -> which of the tower's grudges
	boss: { number }, -- grudges the floor's boss carries on
}

-- The eight floors' themes as a climb's memory leads through them: the
-- seed's own, but a version just woken is certain to be met, so a climb
-- that would miss its floor goes there first. A floor that opened by a deed
-- is certain once, and later takes a middle floor's place now and then.
function Waking.themes(tower: Tower, seed: number): { string }
	local themes = table.clone(Floors.climb(seed).themes)
	local taken: { [number]: boolean } = {}
	local missing = {}
	for _, id in tower.fresh do
		local t = Waking.byId[id]
		if t.kind == "floor" then
			local at = table.find(themes, t.home :: string)
			if at then
				taken[at] = true
			else
				table.insert(missing, t.home :: string)
			end
		end
	end
	for _, home in missing do
		for number, band in Floors.BANDS do
			if band == Floors.byId[home].band and not taken[number] then
				themes[number] = home
				taken[number] = true
				break
			end
		end
	end
	for _, t in Waking.places do
		local fresh = table.find(tower.fresh, t.id) ~= nil
		if table.find(tower.woken, t.id) then
			local rng = Rng.derive("place", seed, t.id)
			local here = rng:chance(Waking.PLACE_CHANCE)
			local free = {}
			for number, band in Floors.BANDS do
				if band == Floors.byId[t.id].band and not taken[number] then
					table.insert(free, number)
				end
			end
			if (fresh or here) and #free > 0 then
				local number = rng:pick(free)
				themes[number] = t.id
				taken[number] = true
			end
		end
	end
	return themes
end

-- Which version of a floor a climb meets.
function Waking.version(tower: Tower, seed: number, home: string): string
	local version = Floors.versionOf[home]
	if not version or not table.find(tower.woken, version.id) then
		return home
	end
	if table.find(tower.fresh, version.id) then
		return version.id
	end
	return if Rng.derive("version", seed, home):chance(Waking.VERSION_CHANCE) then version.id else home
end

-- The floor of a climb a fresh foe is met on: its own, or the first; one
-- that lives far up, or on a floor this climb does not pass, comes down to
-- the second.
function Waking.meets(id: string, seed: number, tower: Tower?): number
	local home = Waking.byId[id].home
	if not home then
		return 1
	end
	local at = table.find(if tower then Waking.themes(tower, seed) else Floors.climb(seed).themes, home)
	return if at and at <= Waking.FAR_HOME then at else 2
end

export type Guest = { kind: string, weight: number, cap: number, guest: boolean }

-- The woken foes in a floor's crowd: those that live there, and a few of
-- the others, a different few on every floor.
function Waking.guests(tower: Tower, seed: number, number: number, floorId: string): { Guest }
	local out: { Guest } = {}
	local free = {}
	for _, id in tower.woken do
		local t = Waking.byId[id]
		if t.kind == "foe" then
			if t.home == Floors.home(floorId) then
				table.insert(out, { kind = id, weight = Waking.GUEST_WEIGHT * 1.5, cap = 1, guest = true })
			elseif not t.home then
				table.insert(free, id)
			end
		end
	end
	local rng = Rng.derive("guests", seed, number)
	for _ = 1, math.min(Waking.GUESTS, #free) do
		local id = table.remove(free, rng:int(1, #free)) :: string
		table.insert(out, { kind = id, weight = Waking.GUEST_WEIGHT, cap = if id == "kegling" then 2 else 1, guest = true })
	end
	return out
end

-- Decided apart from the layout, with its own dice: waking something never
-- moves a wall.
function Waking.place(plan: FloorGen.FloorPlan, tower: Tower): Placed
	local out: Placed = { champion = nil, elites = {}, foes = {}, grudges = {}, boss = {} }
	local rng = Rng.derive("woken", plan.seed, plan.number)
	local rooms = {}
	for _, id in plan.order do
		if plan.rooms[id].type == "combat" then
			table.insert(rooms, plan.rooms[id])
		end
	end
	table.sort(rooms, function(a, b)
		return if a.depth ~= b.depth then a.depth < b.depth else a.id < b.id
	end)
	if #rooms == 0 then
		return out
	end
	-- Fresh wakings come first: one champion a floor, traits from the first
	-- fight of the first floor on.
	local freshChampions, freshElites, freshFoes = {}, {}, {}
	for _, id in tower.fresh do
		local kind = Waking.byId[id].kind
		if kind == "champion" then
			table.insert(freshChampions, id)
		elseif kind == "elite" then
			table.insert(freshElites, id)
		elseif kind == "foe" and Waking.meets(id, plan.seed, tower) == plan.number then
			table.insert(freshFoes, id)
		end
	end
	local champion = freshChampions[plan.number]
	local fresh = champion ~= nil
	if not champion and plan.number > 1 and rng:chance(Waking.CHAMPION_CHANCE) then
		local awake = {}
		for _, id in tower.woken do
			if Waking.byId[id].kind == "champion" and not table.find(tower.fresh, id) then
				table.insert(awake, id)
			end
		end
		champion = if #awake > 0 then rng:pick(awake) else nil
	end
	local free = table.clone(rooms)
	if champion then
		-- Not the first room if there is another, nor one that already gives
		-- a relic if that can be helped.
		local best = nil
		for i, room in rooms do
			if (i > 1 or #rooms == 1) and not room.awardsRelic and #room.cells >= 1 then
				best = best or room
				if rng:chance(0.4) then
					best = room
				end
			end
		end
		local room = best or rooms[#rooms]
		out.champion = { room = room.id, id = champion, fresh = fresh }
		if #free > 1 then
			table.remove(free, table.find(free, room) :: number)
		end
	end
	if plan.number == 1 then
		for i, id in freshElites do
			local room = free[(i - 1) % #free + 1]
			if out.elites[room.id] == nil then
				out.elites[room.id] = id
			end
		end
	end
	-- A foe takes a room nothing else woke in, while there is one.
	for _, id in freshFoes do
		local best = nil
		for _, room in free do
			if out.foes[room.id] == nil and (best == nil or (out.elites[best.id] ~= nil and out.elites[room.id] == nil)) then
				best = room
			end
		end
		if best then
			out.foes[best.id] = id
		end
	end
	for i, held in tower.grudges do
		if held.grudge.floor == plan.number then
			if held.grudge.boss then
				table.insert(out.boss, i)
			else
				-- Deeper in, where there is time to hear of it first.
				local room = free[rng:int(math.min(2, #free), #free)]
				out.grudges[room.id] = out.grudges[room.id] or {}
				table.insert(out.grudges[room.id], i)
			end
		end
	end
	return out
end

return Waking

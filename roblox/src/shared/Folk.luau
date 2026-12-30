--!strict
-- The people of the tower. Six of them are locked up in it, one in each
-- climb that has somebody left to free. Whoever is freed moves into the
-- Hearth and keeps a room of their own on the floors of later climbs,
-- where they do their work for every climber once.
--
-- Pure rules: who is where, what they offer and what they say. The
-- server's Run/Folk plays them; Shared/Figures draws them.

local Floors = require(script.Parent.Floors)
local Relics = require(script.Parent.Relics)
local Rng = require(script.Parent.Rng)

export type Person = {
	id: string,
	name: string,
	color: Color3,
	work: string, -- what they do, as the freed line and the Hearth tell it
	verb: string, -- the prompt in their room
	plea: string, -- from the cage
	thanks: string, -- on being let out
	hello: { string }, -- in their room
	last: { won: string, lost: string }, -- of your last climb: {by} {floor} {book}
	home: string, -- in the Hearth
}

-- What a player's last climb left to talk about.
export type Last = { won: boolean, by: string, floor: string, book: string, beat: string }
export type Record = { freed: { string }, last: Last? }

local Folk = {}

Folk.list = {
	{
		id = "tinker",
		name = "The Tinker",
		color = Color3.fromHex("ffb36b"),
		work = "She makes one of your relics half as strong again, once a climb.",
		verb = "Show her your relics",
		plea = "You there! These bars are cheap work. Break them and I will show you good work.",
		thanks = "Free! Hand me something that glows. I owe you a favour.",
		hello = {
			"Mind the sparks. What have you brought me?",
			"Every relic has a loose screw. I tighten them.",
			"Do not touch the blue one. Everyone touches the blue one.",
		},
		last = {
			won = "You carried {book} into the light? With those hinges?",
			lost = "I heard about {by}. A better tuned relic would have helped.",
		},
		home = "I have a bench upstairs again. Look for my sparks.",
	},
	{
		id = "mapmaker",
		name = "The Mapmaker",
		color = Color3.fromHex("9fd3ff"),
		work = "After each boss he finds a second stair, so you choose where to go.",
		verb = "Study his map",
		plea = "Forty doors I have drawn, and I am stuck behind this one!",
		thanks = "There is never only one way up. From now on I will mark you the other.",
		hello = {
			"Hold the corner down, would you? It curls.",
			"The tower moved a wall last night. I heard it.",
			"You are here. That is the only part I am sure of.",
		},
		last = {
			won = "You found the top! I had it drawn a finger too low.",
			lost = "I put a small cross on {floor}, where {by} stopped you.",
		},
		home = "Two stairs after every boss, if you know where to knock.",
	},
	{
		id = "nurse",
		name = "The Nurse",
		color = Color3.fromHex("ff9fa8"),
		work = "She trades a relic for full hearts, or hearts for a relic.",
		verb = "Ask what she can do",
		plea = "If you are bleeding, come closer. If you have a crowbar, come much closer.",
		thanks = "Thank you. Now sit down, you look dreadful.",
		hello = {
			"Sit. Breathe. Which of these do you need less?",
			"I take hearts and I give hearts. The books must balance.",
			"That is not all your blood, is it? Good.",
		},
		last = {
			won = "Not a scratch on you worth sewing. I am almost sorry.",
			lost = "So that is what {by} does to people. Hold still.",
		},
		home = "Bed three is yours. It usually is.",
	},
	{
		id = "toymaker",
		name = "The Toymaker",
		color = Color3.fromHex("ffd76b"),
		work = "He swaps the item you hold for one of three others.",
		verb = "Look at his toys",
		plea = "Psst! They took my toys and gave me a spoon. A SPOON.",
		thanks = "Ha! Pick something from the shelf. Not the bear. The bear is mine.",
		hello = {
			"Everything on the shelf works. Mostly on purpose.",
			"Swap you! That one has started to smell of you.",
			"Wind it twice. Never three times.",
		},
		last = {
			won = "All the way up! Which toy did it? Do not say the book.",
			lost = "{by}, was it? I shall make a small wooden one, and we can throw it.",
		},
		home = "I am building a bird that finds its own way down. It is on its fourth.",
	},
	{
		id = "teller",
		name = "The Fortune Teller",
		color = Color3.fromHex("cdb6ef"),
		work = "She names a feat for your climb, and pays you if you manage it.",
		verb = "Have your fortune told",
		plea = "I knew you would come. I did think it would be Tuesday.",
		thanks = "I saw this too. I did not see how you smell of candle, but the rest, yes.",
		hello = {
			"Three futures. Choose one and then go and do it.",
			"I only tell fortunes that you can help along.",
			"The cards say yes. They always say yes. It is a problem.",
		},
		last = {
			won = "I told everyone you would reach the top. Now they all owe me coins.",
			lost = "{by}, on {floor}. I did see it. I hoped I was wrong.",
		},
		home = "Your next climb? Taller than the last. That one is free.",
	},
	{
		id = "warden",
		name = "The Old Warden",
		color = Color3.fromHex("b7ddc0"),
		work = "He lets you add a rule against yourself for a better prize at the next boss.",
		verb = "Hear his terms",
		plea = "I built this cage. The irony has been pointed out to me.",
		thanks = "I kept this tower with rules once. Take one on, and I will see you are paid for it.",
		hello = {
			"A rule kept is worth more than a rule broken.",
			"I offer a burden and a wage. Nobody has to take it.",
			"You run in the corridors. I shall allow it.",
		},
		last = {
			won = "Out at the top, and every lantern lit behind you. Good.",
			lost = "{by} is against regulations. So was your dodging.",
		},
		home = "Hearth rules: feed the fire, feed the cat, wipe your boots.",
	},
} :: { Person }

Folk.byId = {} :: { [string]: Person }
for _, person in Folk.list do
	Folk.byId[person.id] = person
end

-- Not one of the six: the merchant was never caught.
Folk.MERCHANT = {
	name = "The Merchant",
	color = Color3.fromHex("afcfaa"),
	hello = {
		"Fresh relics! Lightly haunted!",
		"No refunds after the boss.",
		"I came up by the back stairs. No, I will not say where they are.",
		"Look with your eyes. Then look with your coins.",
	},
	last = {
		won = {
			"The one who walked into the light! My prices did not hear about it.",
			"They sing about you and {book} downstairs. Badly, but they sing.",
		},
		lost = {
			"Back from {floor}? I had {by} down as a customer.",
			"{by} got you, I heard. I sold it nothing. I swear on this apron.",
			"You left {book} up there last time. I would never sell it. Not cheaply.",
		},
		beat = { "{beat} still limps when you are mentioned.", "I hear {beat} asks for you by name now." },
	},
}

Folk.ROOM = "folk" -- a room's type
Folk.CAGE_FLOORS = 3 -- the highest floor anyone is locked up on

-- What a player keeps ---------------------------------------------------------

local function text(raw: any): string
	return if type(raw) == "string" then string.sub(raw, 1, 80) else ""
end

function Folk.known(list: any): { string }
	local out: { string } = {}
	if type(list) == "table" then
		for _, id in list do
			if type(id) == "string" and Folk.byId[id] and not table.find(out, id) then
				table.insert(out, id)
			end
		end
	end
	return out
end

function Folk.newRecord(): Record
	return { freed = {}, last = nil }
end

function Folk.clean(raw: any): Record
	local record = Folk.newRecord()
	if type(raw) ~= "table" then
		return record
	end
	record.freed = Folk.known(raw.freed)
	local last = raw.last
	if type(last) == "table" then
		record.last = {
			won = last.won == true,
			by = text(last.by),
			floor = text(last.floor),
			book = text(last.book),
			beat = text(last.beat),
		}
	end
	return record
end

-- What they say ----------------------------------------------------------------

local function fill(line: string, last: Last): string?
	local whole = true
	local said = string.gsub(line, "{(%a+)}", function(key: string): string
		local word = (last :: any)[key]
		if type(word) ~= "string" or word == "" then
			whole = false
			return ""
		end
		return word
	end)
	if not whole then
		return nil
	end
	return (string.gsub(said, "^%l", string.upper))
end

-- One line for a climber who comes near. The first meeting of a climb is
-- about the last one, if there was one; after that they talk shop.
function Folk.line(who: string, last: Last?, first: boolean, rng: Rng.Rng): string
	local person = Folk.byId[who]
	if last and first then
		local pool: { string } = {}
		local function offer(line: string)
			local said = fill(line, last)
			if said then
				table.insert(pool, said)
			end
		end
		if person then
			offer(if last.won then person.last.won else person.last.lost)
		else
			for _, line in if last.won then Folk.MERCHANT.last.won else Folk.MERCHANT.last.lost do
				offer(line)
			end
			for _, line in Folk.MERCHANT.last.beat do
				offer(line)
			end
		end
		if #pool > 0 then
			return rng:pick(pool)
		end
	end
	return rng:pick(if person then person.hello else Folk.MERCHANT.hello)
end

-- Who is where -------------------------------------------------------------------

-- Who sits in the cage of a climb, and on which floor. The very first is on
-- the first floor, so that nobody has to climb far to learn of them.
function Folk.captive(seed: number, freed: { string }, missing: { string }, lastFloor: number): (string?, number)
	if #missing == 0 then
		return nil, 0
	end
	local rng = Rng.derive("captive", seed)
	local pool = table.clone(missing)
	table.sort(pool)
	local floor = rng:int(1, math.min(Folk.CAGE_FLOORS, lastFloor))
	return rng:pick(pool), if #freed == 0 then 1 else floor
end

-- What nobody could use at the top of a climb is not offered there.
local function works(id: string, floor: number, lastFloor: number): boolean
	return floor < lastFloor or (id ~= "warden" and id ~= "teller")
end

-- Whose room a floor has: everyone freed once, in an order of the seed's,
-- spread over the floors when they are few. "" for nobody's.
function Folk.resident(seed: number, floor: number, lastFloor: number, freed: { string }, visited: { string }): string
	local rng = Rng.derive("folk-room", seed, floor)
	local waiting = {}
	for _, id in freed do
		if not table.find(visited, id) and works(id, floor, lastFloor) then
			table.insert(waiting, id)
		end
	end
	if #waiting == 0 then
		return ""
	end
	table.sort(waiting)
	if floor == lastFloor - 1 then
		-- Whoever is no use at the top goes now, so that the top has someone.
		local now = {}
		for _, id in waiting do
			if not works(id, lastFloor, lastFloor) then
				table.insert(now, id)
			end
		end
		if #now > 0 and #waiting - #now == 1 then
			waiting = now
		end
	end
	local floorsLeft = lastFloor - floor + 1
	local roll, who = rng:next(), rng:pick(waiting)
	return if roll < #waiting / floorsLeft then who else ""
end

-- The Tinker -----------------------------------------------------------------------

-- The numbers she can raise, and how a card says them. "%" is a share, "n"
-- a count, "half" half hearts.
local RAISE: { [string]: { string } } = {
	damage = { "damage", "%" },
	rate = { "casting speed", "%" },
	speed = { "walking speed", "%" },
	max_hp = { "hearts", "half" },
	shot_speed = { "spell speed", "%" },
	range = { "reach", "%" },
	shots = { "spells a cast", "n" },
	pierce = { "foes pierced", "n" },
	bounce = { "bounces", "n" },
	split = { "splits", "n" },
	chain = { "chain", "n" },
	size = { "spell size", "%" },
	crit = { "critical chance", "%" },
	crit_damage = { "critical damage", "%" },
	shield = { "wards a fight", "n" },
	dash_cd = { "dash speed", "%" },
	coin_bonus = { "coins", "%" },
	knockback = { "push", "%" },
	burn = { "burn", "%" },
	chill = { "chill", "%" },
	poison = { "poison", "%" },
	thorns = { "thorns", "n" },
	orbitals = { "orbiting lights", "n" },
	kill_haste = { "haste", "%" },
	magnet = { "pull", "n" },
	luck = { "luck", "n" },
	execute = { "finishing blow", "%" },
	dash_damage = { "dash damage", "n" },
}

-- One effect of a tuned relic. What a relic takes away stays as it was.
function Folk.raised(stat: string, amount: number): number
	if not RAISE[stat] or amount <= 0 then
		return amount
	end
	return if amount % 1 == 0 then amount + math.ceil(amount / 2) else amount * 1.5
end

-- What a relic gains from her, or nil if she can do nothing with it.
function Folk.tuning(id: string): string?
	local relic = Relics.byId[id]
	if not relic or relic.rarity == "great" then
		return nil
	end
	local parts = {}
	for stat, amount in relic.effects do
		local say = RAISE[stat]
		if say and amount > 0 then
			local function show(v: number): string
				if say[2] == "%" then
					return `{math.floor(v * 100 + 0.5)}%`
				elseif say[2] == "half" then
					return `{v / 2}`
				end
				return `{math.floor(v * 10 + 0.5) / 10}`
			end
			table.insert(parts, `{say[1]} +{show(amount)}, now +{show(Folk.raised(stat, amount))}`)
		end
	end
	if #parts == 0 then
		return nil
	end
	table.sort(parts)
	local said = table.concat(parts, "; ")
	return (string.gsub(said, "^%l", string.upper))
end

-- What tuned relics add on top of what they already give.
function Folk.extra(relics: { string }, tuned: { [string]: boolean }?): { [string]: number }
	local out: { [string]: number } = {}
	if not tuned then
		return out
	end
	local done: { [string]: boolean } = {}
	for _, id in relics do
		local relic = Relics.byId[id]
		if relic and tuned[id] and not done[id] then
			done[id] = true -- one of them, however many are carried
			for stat, amount in relic.effects do
				local more = Folk.raised(stat, amount) - amount
				if more ~= 0 then
					out[stat] = (out[stat] or 0) + more
				end
			end
		end
	end
	return out
end

-- The Fortune Teller --------------------------------------------------------------

export type Feat = { id: string, text: string, need: number, count: string, best: boolean? }

-- `count` is a number of the climber's summary: how far it rises from the
-- telling on, or with `best` how high it stands.
Folk.FEATS = {
	{ id = "breaker", text = "Break 25 things that belong to the tower", need = 25, count = "props" },
	{ id = "brewer", text = "Set off 25 reactions", need = 25, count = "reactions" },
	{ id = "lamplighter", text = "Relight 6 lanterns", need = 6, count = "relights" },
	{ id = "untouched", text = "Win 3 fights without a scratch", need = 3, count = "clean" },
	{ id = "reaper", text = "Fell 40 foes", need = 40, count = "kills" },
	{ id = "wizard", text = "Use the item you hold 5 times", need = 5, count = "itemsUsed" },
	{ id = "giant", text = "Beat a boss while hurt no more than twice", need = 1, count = "cleanBoss" },
	{ id = "chain", text = "Set off 8 reactions in one chain", need = 8, count = "bestChain", best = true },
	{ id = "reader", text = "Lay 2 torn pages in your book", need = 2, count = "pages" },
	{ id = "seeker", text = "Open 3 chests", need = 3, count = "chests" },
} :: { Feat }
Folk.featById = {} :: { [string]: Feat }
for _, feat in Folk.FEATS do
	Folk.featById[feat.id] = feat
end
Folk.FEAT_COINS = 25

export type Told = { id: string, from: number }

local function counted(feat: Feat, summary: { [string]: any }): number
	return tonumber(summary[feat.count]) or 0
end

function Folk.tell(id: string, summary: { [string]: any }): Told
	local feat = Folk.featById[id]
	return { id = id, from = if feat.best then 0 else counted(feat, summary) }
end

function Folk.progress(told: Told, summary: { [string]: any }): number
	local feat = Folk.featById[told.id]
	return math.clamp(math.floor(counted(feat, summary) - told.from), 0, feat.need)
end

-- Three feats that this climber has not done already.
function Folk.feats(summary: { [string]: any }, holdsItem: boolean, rng: Rng.Rng): { Feat }
	local pool = {}
	for _, feat in Folk.FEATS do
		if not (feat.best and counted(feat, summary) >= feat.need) and (feat.id ~= "wizard" or holdsItem) then
			table.insert(pool, feat)
		end
	end
	local out = {}
	while #out < 3 and #pool > 0 do
		table.insert(out, table.remove(pool, rng:int(1, #pool)) :: Feat)
	end
	return out
end

-- The Mapmaker's stairs ---------------------------------------------------------------

export type Prize = {
	id: string,
	name: string,
	coins: number?,
	hearts: number?,
	keys: number?,
	bombs: number?,
	wards: number?,
	relic: boolean?,
}
export type Way = { floor: string, twist: string, prize: string }

Folk.PRIZES = {
	{ id = "coins", name = "30 coins", coins = 30 },
	{ id = "hearts", name = "Two hearts mended", hearts = 4 },
	{ id = "tools", name = "Two keys and two bombs", keys = 2, bombs = 2 },
	{ id = "wards", name = "Two ward charms", wards = 2 },
	{ id = "relic", name = "A relic", relic = true },
} :: { Prize }
Folk.prizeById = {} :: { [string]: Prize }
for _, prize in Folk.PRIZES do
	Folk.prizeById[prize.id] = prize
end

function Folk.cleanWay(raw: any): Way?
	if type(raw) ~= "table" or not Floors.byId[raw.floor or ""] then
		return nil
	end
	return {
		floor = raw.floor,
		twist = if Floors.twistById[raw.twist or ""] then raw.twist else "",
		prize = if Folk.prizeById[raw.prize or ""] then raw.prize else "",
	}
end

-- The two stairs up to a floor. The first leads where the seed would have
-- led, the second somewhere else if the tower has anywhere else to go; the
-- floors already climbed are never offered again. Their twists and their
-- prizes always differ.
--
-- `themes` is where the tower's memory leads instead (Waking.themes).
function Folk.ways(seed: number, number: number, climbed: { string }, themes: { string }?): { Way }
	local rng = Rng.derive("two-stairs", seed, number)
	local climb = { themes = themes or Floors.climb(seed).themes, twists = Floors.climb(seed).twists }
	local band = Floors.BANDS[number]
	local fresh, later = {}, {}
	for _, floor in Floors.list do
		if floor.band == band and not table.find(climbed, floor.id) then
			table.insert(if table.find(climb.themes, floor.id) then later else fresh, floor.id)
		end
	end
	local first = climb.themes[number]
	local at = table.find(later, first)
	if at then
		table.remove(later, at)
	elseif Floors.byId[first].open == nil or table.find(climbed, first) then
		-- That floor was climbed early, by another stair.
		local pool = if #fresh > 0 then fresh else later
		first = if #pool > 0 then table.remove(pool, rng:int(1, #pool)) :: string else first
	end
	local pool = if #fresh > 0 then fresh else later
	local second = if #pool > 0 then rng:pick(pool) else first
	local function twistFor(floor: string, not_: string): string
		local options = {}
		for _, twist in Floors.twists do
			if number >= twist.minDepth and twist.id ~= not_ and not table.find(Floors.byId[floor].excludeTwists, twist.id) then
				table.insert(options, twist)
			end
		end
		return (rng:pick(options) :: Floors.Twist).id
	end
	local twist = climb.twists[number]
	if twist == "" or table.find(Floors.byId[first].excludeTwists, twist) then
		twist = twistFor(first, "")
	end
	local prizes = table.clone(Folk.PRIZES)
	local one = table.remove(prizes, rng:int(1, #prizes)) :: Prize
	local two = rng:pick(prizes) :: Prize
	return {
		{ floor = first, twist = twist, prize = one.id },
		{ floor = second, twist = twistFor(second, twist), prize = two.id },
	}
end

return Folk

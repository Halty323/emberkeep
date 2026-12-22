--!strict
-- The Satchel's rules, with no Instances so the tests can check them: what
-- a player may wear, saved outfits, the Ember shop's daily six, the
-- Wandering Pedlar's three, the Glimmer shop's four and weekly bundle, and
-- the Hearth's hourly clock.
--
-- The clock runs on UTC like the rest of the game:
--   on the hour     the Ember Shower, 2 minutes
--   at half past    the Wandering Pedlar, 10 minutes

local Calendar = require(script.Parent.Calendar)
local Cosmetics = require(script.Parent.Cosmetics)
local Holidays = require(script.Parent.Holidays)
local Rng = require(script.Parent.Rng)

export type Equipped = { [string]: string }
export type Outfit = { name: string, equipped: Equipped }
export type Offer = { id: string, price: number, deal: boolean }
export type Bundle = { id: string, name: string, line: string, items: { string } }

local Wardrobe = {}

Wardrobe.LEVEL = 5 -- the wardrobe opens (the plan's level gate)
Wardrobe.OUTFITS = 3
Wardrobe.SHOP_SIZE = 6
Wardrobe.PEDLAR_SIZE = 3
Wardrobe.GLIMMER_SIZE = 4
Wardrobe.BUNDLE_DISCOUNT = 0.7 -- of what its pieces cost one by one
Wardrobe.PEDLAR_DISCOUNT = 0.75 -- what the Pedlar charges for a shop item
Wardrobe.SHOWER_SECONDS = 120
Wardrobe.PEDLAR_AT = 1800 -- seconds past the hour
Wardrobe.PEDLAR_SECONDS = 600
Wardrobe.PEDLAR_GRACE = 30 -- a purchase started as the cart leaves still counts
Wardrobe.SHOWER_EMBERS = 3 -- each ember caught
Wardrobe.SHOWER_CAP = 60 -- the most one player catches in one shower
Wardrobe.LEVEL_TITLE = "level:" -- a level title's id is "level:25"

-- Seconds added to the clock for the Shower and the Pedlar. Always 0 on a
-- published server; Studio moves it so the happenings can be tried at once
-- (Config.STUDIO_CLOCK), and tells clients through the HearthClock
-- attribute on ReplicatedStorage.
Wardrobe.shift = 0

local wearable: { [string]: boolean } = {}
for _, slot in Cosmetics.WEARABLE do
	wearable[slot] = true
end

-- Keeps only what can be a slot and an id, from an old or damaged save.
function Wardrobe.cleanEquipped(raw: any): Equipped
	local out: Equipped = {}
	if type(raw) ~= "table" then
		return out
	end
	for slot, id in raw do
		if type(slot) == "string" and wearable[slot] and type(id) == "string" and #id <= 40 then
			out[slot] = id
		end
	end
	return out
end

function Wardrobe.cleanOutfits(raw: any): { Outfit }
	local out: { Outfit } = {}
	if type(raw) ~= "table" then
		raw = {}
	end
	for i = 1, Wardrobe.OUTFITS do
		local o = raw[i]
		if type(o) == "table" then
			out[i] = {
				name = if type(o.name) == "string" then string.sub(o.name, 1, 24) else `Outfit {i}`,
				equipped = Wardrobe.cleanEquipped(o.equipped),
			}
		else
			out[i] = { name = `Outfit {i}`, equipped = {} }
		end
	end
	return out
end

-- The level a level title is earned at, from its id.
function Wardrobe.levelTitleAt(id: string): number?
	if string.sub(id, 1, #Wardrobe.LEVEL_TITLE) ~= Wardrobe.LEVEL_TITLE then
		return nil
	end
	return tonumber(string.sub(id, #Wardrobe.LEVEL_TITLE + 1))
end

-- Whether a player may wear this in this slot, and if not, why.
function Wardrobe.canWear(
	owned: { [string]: boolean },
	level: number,
	titles: { [number]: string },
	slot: string,
	id: string
): (boolean, string?)
	if not wearable[slot] then
		return false, "Nothing goes there yet."
	end
	if level < Wardrobe.LEVEL then
		return false, `The wardrobe opens at level {Wardrobe.LEVEL}.`
	end
	if slot == "title" then
		local at = Wardrobe.levelTitleAt(id)
		if at then
			if titles[at] and at <= level then
				return true, nil
			end
			return false, `That title comes at level {at}.`
		end
	end
	local c = Cosmetics.byId[id]
	if not c or c.slot ~= slot then
		return false, "That does not go there."
	end
	if not owned[id] then
		return false, "You do not have that yet."
	end
	return true, nil
end

-- The titles a player can wear: every level title earned, then the
-- cosmetic titles owned.
function Wardrobe.titleOptions(
	owned: { [string]: boolean },
	level: number,
	titles: { [number]: string }
): { { id: string, name: string, color: string? } }
	local levels = {}
	for at in titles do
		if at <= level then
			table.insert(levels, at)
		end
	end
	table.sort(levels, function(a, b)
		return a > b
	end)
	local out = {}
	for _, at in levels do
		table.insert(out, { id = `{Wardrobe.LEVEL_TITLE}{at}`, name = titles[at], color = nil })
	end
	for _, c in Cosmetics.list do
		if c.slot == "title" and owned[c.id] then
			table.insert(out, { id = c.id, name = c.name, color = c.look.color })
		end
	end
	return out
end

-- The title shown over a player's head: the one they chose, or the best
-- level title.
function Wardrobe.titleText(equipped: Equipped, level: number, titles: { [number]: string }, fallback: string): string
	local id = equipped.title
	if id then
		local at = Wardrobe.levelTitleAt(id)
		if at and titles[at] and at <= level then
			return titles[at]
		end
		local c = Cosmetics.byId[id]
		if c and c.slot == "title" then
			return c.name
		end
	end
	return fallback
end

-- An outfit worn: each piece the player may still wear goes on, the rest of
-- the slots come off.
function Wardrobe.wearOutfit(outfit: Outfit, owned: { [string]: boolean }, level: number, titles: { [number]: string }): Equipped
	local out: Equipped = {}
	for slot, id in outfit.equipped do
		if Wardrobe.canWear(owned, level, titles, slot, id) then
			out[slot] = id
		end
	end
	return out
end

-- Shop ----------------------------------------------------------------

local function pool(source: string): { Cosmetics.Cosmetic }
	local out = {}
	for _, c in Cosmetics.list do
		if c.source == source then
			table.insert(out, c)
		end
	end
	return out
end

-- The Ember shop's six for a day, the same on every server.
function Wardrobe.shopFor(day: number): { Offer }
	local rng = Rng.derive("ember-shop", day)
	local list = rng:shuffle(pool("shop"))
	local out: { Offer } = {}
	local perSlot: { [string]: number } = {}
	-- At most two of one slot, so a day's shop always has some range.
	for _, c in list do
		if #out >= Wardrobe.SHOP_SIZE then
			break
		end
		if (perSlot[c.slot] or 0) < 2 then
			perSlot[c.slot] = (perSlot[c.slot] or 0) + 1
			table.insert(out, { id = c.id, price = c.price or 0, deal = false })
		end
	end
	return out
end

-- The hour a Pedlar visit belongs to, when it opens and closes, and
-- whether it is here now.
function Wardrobe.pedlarWindow(real: number): (number, number, number, boolean)
	local now = real + Wardrobe.shift
	local hour = now // 3600
	local opens = hour * 3600 + Wardrobe.PEDLAR_AT
	local closes = opens + Wardrobe.PEDLAR_SECONDS
	-- Opens and closes in real seconds.
	return hour, opens - Wardrobe.shift, closes - Wardrobe.shift, now >= opens and now < closes
end

-- The Pedlar's three for one visit: two that only the Pedlar sells, and
-- one from the shop for a quarter less. The same for everyone.
function Wardrobe.pedlarFor(hour: number): { Offer }
	local rng = Rng.derive("pedlar", hour)
	local own = rng:shuffle(pool("pedlar"))
	local shop = rng:shuffle(pool("shop"))
	local out: { Offer } = {}
	for i = 1, math.min(Wardrobe.PEDLAR_SIZE - 1, #own) do
		table.insert(out, { id = own[i].id, price = own[i].price or 0, deal = false })
	end
	if shop[1] then
		local c = shop[1]
		local price = math.floor((c.price or 0) * Wardrobe.PEDLAR_DISCOUNT / 10 + 0.5) * 10
		table.insert(out, { id = c.id, price = price, deal = true })
	end
	return out
end

-- The Glimmer shop's four for a day. The shelf is shuffled and dealt out
-- four at a time, so everything comes round again within two weeks and nobody
-- waits on luck for the one thing they want.
function Wardrobe.glimmerFor(day: number): { Offer }
	local shelf = pool("glimmer")
	local days = math.max(1, math.ceil(#shelf / Wardrobe.GLIMMER_SIZE))
	local list = Rng.derive("glimmer-shop", day // days):shuffle(shelf)
	local out: { Offer } = {}
	for i = 1, math.min(Wardrobe.GLIMMER_SIZE, #list) do
		local c = list[((day % days) * Wardrobe.GLIMMER_SIZE + i - 1) % #list + 1]
		table.insert(out, { id = c.id, price = c.glimmers or 0, deal = false })
	end
	return out
end

-- Sets sold together, a new one each Monday.
Wardrobe.BUNDLES = {
	{
		id = "stormcaller",
		name = "The Stormcaller's Set",
		line = "Weather, by appointment.",
		items = { "lantern_thunderhead", "familiar_stormbat", "trail_lightning", "finisher_thunderclap" },
	},
	{
		id = "deepwater",
		name = "The Diver's Set",
		line = "From the bottom of the Cistern, and then some.",
		items = { "lantern_deepwater", "familiar_moonjelly", "trail_undertow", "finisher_breaker" },
	},
	{
		id = "glazier",
		name = "The Glazier's Set",
		line = "Coloured glass, handled with care.",
		items = { "lantern_rosewindow", "skin_prism", "nameplate_stained", "finisher_shatter" },
	},
	{
		id = "sexton",
		name = "The Sexton's Set",
		line = "For those who keep the quiet company.",
		items = { "lantern_cryptmoon", "familiar_gravecat", "trail_marigold", "finisher_souls" },
	},
	{
		id = "clockmaker",
		name = "The Clockmaker's Set",
		line = "Everything in it runs on time.",
		items = { "lantern_gearcage", "familiar_windup", "skin_clockwork", "nameplate_cogs" },
	},
	{
		id = "beekeeper",
		name = "The Beekeeper's Set",
		line = "Sweet, golden, and a little loud.",
		items = { "lantern_hive", "familiar_honeybee", "trail_honey", "nameplate_honeycomb" },
	},
} :: { Bundle }

function Wardrobe.bundleFor(week: number): Bundle
	return Wardrobe.BUNDLES[week % #Wardrobe.BUNDLES + 1]
end

-- A bundle's price counts only what the player does not have, so owning a
-- piece already never wastes a Glimmer. nil when they have all of it.
function Wardrobe.bundlePrice(bundle: Bundle, owned: { [string]: boolean }): number?
	local full = 0
	for _, id in bundle.items do
		local c = Cosmetics.byId[id]
		if c and not owned[id] then
			full += c.glimmers or 0
		end
	end
	return if full > 0 then math.floor(full * Wardrobe.BUNDLE_DISCOUNT / 10 + 0.5) * 10 else nil
end

-- What each shop takes: the profile field it is paid from, and its name.
Wardrobe.CURRENCY = {
	shop = { field = "embers", name = "Embers" },
	pedlar = { field = "embers", name = "Embers" },
	valor = { field = "marks", name = "Marks" },
	glimmer = { field = "glimmers", name = "Glimmers" },
	holiday = { field = "tokens", name = "tokens" }, -- kept in the holiday's own record
}

-- Whether an offer is on sale right now, and its price in that shop's
-- currency.
function Wardrobe.priceNow(where: string, id: string, now: number): number?
	if where == "valor" then
		local c = Cosmetics.byId[id]
		return if c and c.source == "valor" then c.marks else nil
	elseif where == "holiday" then
		local holiday = Calendar.holiday(now)
		return if holiday then Holidays.price(holiday.def, id) else nil
	elseif where == "glimmer" then
		for _, offer in Wardrobe.glimmerFor(now // 86400) do
			if offer.id == id then
				return offer.price
			end
		end
	elseif where == "shop" then
		for _, offer in Wardrobe.shopFor(now // 86400) do
			if offer.id == id then
				return offer.price
			end
		end
	elseif where == "pedlar" then
		local hour, opens, closes = Wardrobe.pedlarWindow(now)
		if now >= opens and now < closes + Wardrobe.PEDLAR_GRACE then
			for _, offer in Wardrobe.pedlarFor(hour) do
				if offer.id == id then
					return offer.price
				end
			end
		end
	end
	return nil
end

-- The Hearth's clock ------------------------------------------------------

export type Clock = {
	shower: boolean,
	showerLeft: number, -- seconds left, while it falls
	showerNext: number, -- seconds to the next one
	pedlar: boolean,
	pedlarLeft: number,
	pedlarNext: number,
}

function Wardrobe.clock(now: number): Clock
	local into = (now + Wardrobe.shift) % 3600
	local shower = into < Wardrobe.SHOWER_SECONDS
	local _, opens, closes, here = Wardrobe.pedlarWindow(now)
	return {
		shower = shower,
		showerLeft = if shower then Wardrobe.SHOWER_SECONDS - into else 0,
		showerNext = 3600 - into,
		pedlar = here,
		pedlarLeft = if here then closes - now else 0,
		pedlarNext = if now < opens then opens - now else opens + 3600 - now,
	}
end

-- What's new: owned cosmetics the player has not looked at yet.
function Wardrobe.unseen(owned: { [string]: boolean }, seen: { [string]: boolean }): number
	local n = 0
	for id in owned do
		if Cosmetics.byId[id] and not seen[id] then
			n += 1
		end
	end
	return n
end

return Wardrobe

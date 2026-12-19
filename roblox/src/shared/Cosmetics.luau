--!strict
-- The cosmetic catalog. Everything a player owns between climbs is
-- cosmetic: power only comes from the Ember Tree and from what a climb
-- finds. This first part of the catalog holds what the Ember Calendar
-- gives; the Satchel update adds the build recipes and the rest.
--
-- Free rewards that land on something already owned turn into Embers.

export type Cosmetic = {
	id: string,
	name: string,
	slot: string,
	rarity: string,
	source: string,
	line: string,
}

local Cosmetics = {}

Cosmetics.SLOTS = {
	skin = "Spell skin",
	lantern = "Lantern",
	familiar = "Familiar",
	trail = "Dash trail",
	finisher = "Finisher",
	title = "Title",
	nameplate = "Nameplate",
	banner = "Banner",
	emote = "Emote",
}

Cosmetics.RARITY_COLOR = {
	common = Color3.fromHex("c4bda7"),
	rare = Color3.fromHex("8ec5ff"),
	epic = Color3.fromHex("cdb6ef"),
	legendary = Color3.fromHex("ffcf6e"),
}

-- What a duplicate from a free reward turns into.
Cosmetics.DUPLICATE_EMBERS = { common = 40, rare = 100, epic = 200, legendary = 400 }

local function item(id: string, name: string, slot: string, rarity: string, source: string, line: string): Cosmetic
	return { id = id, name = name, slot = slot, rarity = rarity, source = source, line = line }
end

Cosmetics.list = {
	-- The Ember Calendar, first cycle.
	item("trail_cinder", "Cinder Trail", "trail", "rare", "calendar", "Your dash leaves a line of falling cinders."),
	item("title_hearthbound", "Hearthbound", "title", "rare", "calendar", "For two weeks of coming home."),
	item("familiar_wisp", "Ember Wisp", "familiar", "epic", "calendar", "A small flame that bobs at your shoulder."),
	item("lantern_first", "First Flame Lantern", "lantern", "legendary", "calendar", "A brass lantern holding the first flame you kept."),
	-- Later cycles rotate these into the same days.
	item("trail_rime", "Rime Trail", "trail", "rare", "calendar", "Your dash leaves frost on the stone."),
	item("title_faithful", "The Faithful", "title", "rare", "calendar", "For coming back, again and again."),
	item("familiar_moth", "Wax Moth", "familiar", "epic", "calendar", "A soft white moth that circles your light."),
	item("lantern_tide", "Tidewater Lantern", "lantern", "legendary", "calendar", "Green glass, and a flame that sways like water."),
	item("trail_static", "Static Trail", "trail", "rare", "calendar", "Your dash crackles and sparks."),
	item("title_unbroken", "Unbroken", "title", "rare", "calendar", "Twelve weeks, and the flame never went out."),
	item("familiar_finch", "Glass Finch", "familiar", "epic", "calendar", "A little bird of coloured glass."),
	item("lantern_dawn", "Dawn Lantern", "lantern", "legendary", "calendar", "It burns the colour of first light."),
	-- The Journey's reward.
	item("lantern_journey", "Wayfarer's Lantern", "lantern", "rare", "journey", "A plain tin lantern that has seen every first step."),
	item("title_wayfinder", "Wayfinder", "title", "rare", "journey", "For finishing the Journey."),
	-- The welcome-back gift.
	item("title_returned", "Returned", "title", "common", "welcome", "For finding the way back to the Hearth."),
} :: { Cosmetic }

Cosmetics.byId = {} :: { [string]: Cosmetic }
for _, c in Cosmetics.list do
	Cosmetics.byId[c.id] = c
end

-- "Rare dash trail".
function Cosmetics.kindText(c: Cosmetic): string
	local slot = Cosmetics.SLOTS[c.slot] or c.slot
	return `{string.upper(string.sub(c.rarity, 1, 1))}{string.sub(c.rarity, 2)} {string.lower(slot)}`
end

return Cosmetics

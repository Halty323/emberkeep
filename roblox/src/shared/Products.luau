--!strict
-- Everything Robux buys, in one list. Looks, Glimmers (which buy looks) and
-- a quest reroll: never Embers, Marks, levels, relics, revives or odds, and
-- nothing random.
--
-- tools/sync_roblox.py reads this list (tools/catalog.luau prints it) and
-- makes the products on Roblox, so a price here is the price a product
-- starts with. The game always shows the price Roblox gives for the player,
-- which can be lower where they live or with Roblox Plus.
--
-- The Hearth Keeper subscription can only be made by hand in Creator Hub:
-- its id goes in Config.KEEPER_SUBSCRIPTION.

local AssetIds = require(script.Parent.AssetIds)

export type Gives = {
	glimmers: number?,
	premium: boolean?, -- this season's premium Lantern Pass
	rerolls: number?,
	cosmetics: { string }?,
}
export type Product = {
	key: string,
	kind: string, -- "product" can be bought again; "pass" once
	name: string,
	description: string,
	price: number, -- in Robux
	gives: Gives,
}
export type Pack = { product: Product, bonus: number } -- how much more per Robux than the smallest, in percent

local Products = {}

local function product(key: string, name: string, price: number, description: string, gives: Gives): Product
	return { key = key, kind = "product", name = name, description = description, price = price, gives = gives }
end

Products.list = {
	product("glimmers_80", "80 Glimmers", 79, "Glimmers buy looks in the Glimmer shop, and the premium Lantern Pass.", { glimmers = 80 }),
	product(
		"glimmers_240",
		"240 Glimmers",
		219,
		"Glimmers buy looks in the Glimmer shop, and the premium Lantern Pass.",
		{ glimmers = 240 }
	),
	product(
		"glimmers_540",
		"540 Glimmers",
		449,
		"Glimmers buy looks in the Glimmer shop, and the premium Lantern Pass.",
		{ glimmers = 540 }
	),
	product(
		"glimmers_1200",
		"1,200 Glimmers",
		929,
		"Glimmers buy looks in the Glimmer shop, and the premium Lantern Pass.",
		{ glimmers = 1200 }
	),
	product(
		"glimmers_2800",
		"2,800 Glimmers",
		1999,
		"Glimmers buy looks in the Glimmer shop, and the premium Lantern Pass.",
		{ glimmers = 2800 }
	),
	product(
		"premium_pass",
		"Premium Lantern Pass",
		399,
		"This season's premium track: 25 looks and 416 Glimmers as you climb the tiers. Tiers you have already reached are yours at once.",
		{ premium = true }
	),
	product("quest_reroll", "Quest Reroll", 15, "Swap one daily or weekly quest you do not like for another.", { rerolls = 1 }),
	{
		key = "founder",
		kind = "pass",
		name = "Founder's Pack",
		description = "The Founder title, the Founder's Lantern, the First Drake familiar and 500 Glimmers. Sold only in the game's first months.",
		price = 599,
		gives = { glimmers = 500, cosmetics = { "title_founder", "lantern_founder", "familiar_founder" } },
	},
} :: { Product }

Products.byKey = {} :: { [string]: Product }
for _, p in Products.list do
	Products.byKey[p.key] = p
end

-- A product's id on Roblox, or 0 while it has not been made.
function Products.idOf(key: string): number
	local p = Products.byKey[key]
	if not p then
		return 0
	end
	return (if p.kind == "pass" then AssetIds.passes[key] else AssetIds.products[key]) or 0
end

function Products.byRobloxId(kind: string, id: number): Product?
	if id == 0 then
		return nil
	end
	for _, p in Products.list do
		if p.kind == kind and Products.idOf(p.key) == id then
			return p
		end
	end
	return nil
end

-- The Glimmer packs, smallest first.
function Products.packs(): { Pack }
	local out: { Pack } = {}
	for _, p in Products.list do
		if string.sub(p.key, 1, 9) == "glimmers_" then
			table.insert(out, { product = p, bonus = 0 })
		end
	end
	table.sort(out, function(a, b)
		return a.product.price < b.product.price
	end)
	local base = (out[1].product.gives.glimmers :: number) / out[1].product.price
	for _, pack in out do
		local each = (pack.product.gives.glimmers :: number) / pack.product.price
		pack.bonus = math.floor((each / base - 1) * 100 + 0.5)
	end
	return out
end

-- The smallest pack that covers what a player is short of.
function Products.packFor(short: number): Product
	local packs = Products.packs()
	for _, pack in packs do
		if (pack.product.gives.glimmers :: number) >= short then
			return pack.product
		end
	end
	return packs[#packs].product
end

-- Prices differ between regions, so a gift only goes to someone whose
-- prices are the same or lower. The levels are Roblox's (1 to 1000), and
-- nil while it does not say.
function Products.mayGift(from: number?, to: number?): boolean
	return from ~= nil and to ~= nil and from >= to
end

return Products

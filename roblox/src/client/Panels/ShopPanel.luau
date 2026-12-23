--!nonstrict
-- The Shop, in five tabs:
--   Ember shop    six looks for today, for Embers, which are never sold
--   Pedlar        three more while the cart is in the Hearth
--   Glimmers      four looks for today and the week's set, for Glimmers
--   Get Glimmers  the packs, with the price Roblox gives this player
--   Support       Hearth Keeper, the Founder's Pack and a Private Hearth
-- Robux only ever buys looks and small comforts. Nothing random is sold,
-- nothing opens by itself, and everything asks before it spends.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Calendar = require(Shared.Calendar)
local Cosmetics = require(Shared.Cosmetics)
local Config = require(Shared.Config)
local Daily = require(Shared.Daily)
local Keeper = require(Shared.Keeper)
local Products = require(Shared.Products)
local Raids = require(Shared.Raids)
local Wardrobe = require(Shared.Wardrobe)

local MetaState = require(script.Parent.Parent.MetaState)
local Purchases = require(script.Parent.Parent.Purchases)
local Ui = require(script.Parent.Parent.Ui)
local Panel = require(script.Parent.Panel)
local SatchelPanel = require(script.Parent.SatchelPanel)
local Swatch = require(script.Parent.Swatch)

local ShopPanel = {}

local C = Ui.colors
local PEDLAR = Color3.fromHex("cdb6ef")
local GLIMMER = Color3.fromHex("a9d8ff")
local KEEPER = Color3.fromHex("ffb870")
local player = Players.LocalPlayer

function ShopPanel.owned(): { [string]: boolean }
	local set = {}
	for _, id in (MetaState.state or {}).owned or {} do
		set[id] = true
	end
	return set
end

local function embers(): number
	return (player:GetAttribute("Embers") :: number?) or 0
end

-- What the player holds of a shop's currency, and what it is called.
local function purse(where: string): (number, string)
	local currency = Wardrobe.CURRENCY[where]
	if currency.field == "marks" then
		return (player:GetAttribute("Marks") :: number?) or 0, currency.name
	elseif currency.field == "tokens" then
		local holiday = Calendar.holiday(os.time())
		return (player:GetAttribute("Tokens") :: number?) or 0, if holiday then holiday.def.tokens else currency.name
	end
	return embers(), currency.name
end

local function glimmers(): number
	return (player:GetAttribute("Glimmers") :: number?) or 0
end

-- One thing for sale. Also draws the Valor shop's, on the guild screen, and
-- a holiday's, on the Events screen.
function ShopPanel.offerCard(grid: Frame, offer, where: string, order: number, mine: { [string]: boolean })
	local c = Cosmetics.byId[offer.id]
	if not c then
		return
	end
	local slab = Ui.frame(grid, { BackgroundTransparency = 1, LayoutOrder = order })
	local have = mine[c.id] == true
	local held, name = purse(where)
	local price = `{offer.price} {name}` .. (if offer.deal then ` (was {c.price})` else "")
	Swatch.tile(slab, c, {
		width = Swatch.SHOP.X,
		height = Swatch.SHOP.Y,
		sub = `{Cosmetics.kindText(c)}\n{c.line}`,
	})
	local inRun = player:GetAttribute("InRun") == true
	local afford = held >= offer.price
	-- Some of the Valor shop is for those who cleared the raid.
	local s = MetaState.state
	local locked = not Raids.mayBuy(Raids.clean(s and s.raid, 0), c)
	local label = if have then "Owned" elseif locked then `Clear {Raids.byId[c.raid].name}` elseif inRun then "In the Hearth" else price
	local b = Panel.button(slab, label, function()
		SatchelPanel.ask("buy", { where = where, id = c.id })
	end, {
		Position = UDim2.fromOffset(0, Swatch.SHOP.Y + 6),
		Size = UDim2.fromOffset(Swatch.SHOP.X, 36),
		TextSize = 15,
	}, not have and not inRun and afford and not locked)
	if not have and not afford and not locked then
		b.TextColor3 = C.danger
	end
end

local function buildShop(body: ScrollingFrame)
	local s = MetaState.state or {}
	local now = os.time()
	Panel.para(body, `You have <b>{embers()}</b> Embers. New stock in {Daily.countdown(Daily.untilTomorrow(now))}.`, C.text)
	local card = Panel.card(body, C.warm)
	Panel.heading(card, "Today in the Ember shop").TextColor3 = C.warm
	local grid = Swatch.grid(card, Panel.nextOrder(card), Swatch.SHOP.X, Swatch.SHOP.Y + 42)
	local mine = ShopPanel.owned()
	for i, offer in s.shop or Wardrobe.shopFor(now // 86400) do
		ShopPanel.offerCard(grid, offer, "shop", i, mine)
	end
	Panel.para(body, "What you buy goes on at once if that slot is empty. Change it any time in the Satchel.")
end

local function buildPedlar(body: ScrollingFrame)
	local s = MetaState.state or {}
	local clock = Wardrobe.clock(os.time())
	local card = Panel.card(body, PEDLAR)
	Panel.heading(card, "The Wandering Pedlar").TextColor3 = PEDLAR
	if not s.pedlar then
		Panel.para(
			card,
			`The Pedlar's cart comes to the Hearth at half past every hour and stays ten minutes. Next visit in {Daily.countdown(
				clock.pedlarNext
			)}.`,
			C.text
		)
		Panel.para(
			card,
			"Two things only the Pedlar sells, and one from the Ember shop for a quarter less. Everyone in the Hearth sees the same three."
		)
		return
	end
	Panel.para(
		card,
		`Leaving in {Daily.countdown(math.max(0, s.pedlarLeft or clock.pedlarLeft))}. You have <b>{embers()}</b> Embers.`,
		C.text
	)
	local grid = Swatch.grid(card, Panel.nextOrder(card), Swatch.SHOP.X, Swatch.SHOP.Y + 42)
	local mine = ShopPanel.owned()
	for i, offer in s.pedlar do
		ShopPanel.offerCard(grid, offer, "pedlar", i, mine)
	end
end

-- Glimmers ---------------------------------------------------------------------------

local GET_TAB = 4

type Gift = { what: string, id: string?, name: string, price: number }
local gift: Gift? = nil -- being given: the shop is asking who to
local wanted: { name: string, short: number }? = nil -- what more Glimmers are for

-- Opens the packs with the one that covers what is missing picked out.
local function getGlimmers(name: string, price: number)
	wanted = { name = name, short = price - glimmers() }
	Panel.showTab(GET_TAB)
end

-- A price in Glimmers. The first tap asks, unless there are too few: then
-- it shows how to get the rest.
function ShopPanel.glimmerButton(parent: Instance, name: string, price: number, onBuy: () -> (), props: { [string]: any })
	local text = `{price} Glimmers`
	if glimmers() < price then
		local b = Panel.button(parent, text, function()
			if Panel.current() ~= "shop" then
				Panel.close()
				ShopPanel.open(GET_TAB)
			end
			getGlimmers(name, price)
		end, props)
		b.TextColor3 = C.danger
		return b
	end
	return Panel.confirm(parent, text, onBuy, props)
end

-- Players in this server who are not this one.
local function neighbours(): { Player }
	local list = {}
	for _, other in Players:GetPlayers() do
		if other ~= player and other.UserId ~= player.UserId then
			table.insert(list, other)
		end
	end
	table.sort(list, function(a, b)
		return string.lower(a.DisplayName) < string.lower(b.DisplayName)
	end)
	return list
end

function ShopPanel.mayGift(): boolean
	return player:GetAttribute("MayGift") ~= false
end

-- Starts a gift from any screen: the Glimmers tab asks who it is for.
function ShopPanel.give(what: string, id: string?, name: string, price: number)
	gift = { what = what, id = id, name = name, price = price }
	if Panel.current() == "shop" then
		Panel.showTab(3)
	else
		Panel.close()
		ShopPanel.open(3)
	end
end

local function giftCard(body: ScrollingFrame, giving: Gift)
	local card = Panel.card(body, C.gold)
	Panel.heading(card, `A gift: {giving.name}`)
	local list = neighbours()
	if #list == 0 then
		Panel.para(card, "Nobody else is here just now. Gifts go to someone in the same server as you.", C.text)
	else
		Panel.para(card, "Who is it for? Nothing is spent if they have it already.", C.text)
	end
	for _, other in list do
		local right = Panel.person(card, other.DisplayName, `@{other.Name}`, nil, 170)
		if glimmers() >= giving.price then
			Panel.confirm(right, `Send for {giving.price}`, function()
				Purchases.ask("gift", { to = other.UserId, what = giving.what, id = giving.id })
				gift = nil
				Panel.refresh()
			end, { Size = UDim2.fromOffset(160, 32), TextSize = 15 })
		else
			ShopPanel.glimmerButton(right, giving.name, giving.price, function() end, { Size = UDim2.fromOffset(160, 32), TextSize = 15 })
		end
	end
	Panel.button(card, "Not now", function()
		gift = nil
		Panel.refresh()
	end, { Size = UDim2.fromOffset(120, 32), TextSize = 15, LayoutOrder = Panel.nextOrder(card) })
end

local function glimmerCard(grid: Frame, offer, order: number, mine: { [string]: boolean })
	local c = Cosmetics.byId[offer.id]
	if not c then
		return
	end
	local slab = Ui.frame(grid, { BackgroundTransparency = 1, LayoutOrder = order })
	Swatch.tile(slab, c, { width = Swatch.SHOP.X, height = Swatch.SHOP.Y, sub = `{Cosmetics.kindText(c)}\n{c.line}` })
	local gifts = ShopPanel.mayGift()
	local place = {
		Position = UDim2.fromOffset(0, Swatch.SHOP.Y + 6),
		Size = UDim2.fromOffset(if gifts then Swatch.SHOP.X - 62 else Swatch.SHOP.X, 36),
		TextSize = 15,
	}
	if mine[c.id] then
		Panel.button(slab, "Owned", function() end, place, false)
	elseif player:GetAttribute("InRun") == true then
		Panel.button(slab, "In the Hearth", function() end, place, false)
	else
		ShopPanel.glimmerButton(slab, c.name, offer.price, function()
			SatchelPanel.ask("buy", { where = "glimmer", id = c.id })
		end, place)
	end
	if gifts then
		Panel.button(slab, "Gift", function()
			ShopPanel.give("item", c.id, c.name, offer.price)
		end, { Position = UDim2.fromOffset(Swatch.SHOP.X - 58, Swatch.SHOP.Y + 6), Size = UDim2.fromOffset(58, 36), TextSize = 15 })
	end
end

local function buildGlimmers(body: ScrollingFrame)
	local s = MetaState.state or {}
	local now = os.time()
	local today = Daily.dayOf(now)
	local mine = ShopPanel.owned()
	if gift then
		giftCard(body, gift)
		return
	end
	Panel.para(
		body,
		`You have <b>{glimmers()}</b> Glimmers. New stock in {Daily.countdown(Daily.untilTomorrow(now))}; everything comes round again within two weeks. Looks only: nothing here makes a climb easier.`,
		C.text
	)
	local card = Panel.card(body, GLIMMER)
	Panel.heading(card, "Today in the Glimmer shop").TextColor3 = GLIMMER
	local grid = Swatch.grid(card, Panel.nextOrder(card), Swatch.SHOP.X, Swatch.SHOP.Y + 42)
	for i, offer in s.glimmerShop or Wardrobe.glimmerFor(today) do
		glimmerCard(grid, offer, i, mine)
	end

	local bundle = Wardrobe.bundleFor(Daily.weekOf(today))
	local price = Wardrobe.bundlePrice(bundle, mine)
	local set = Panel.card(body, GLIMMER)
	Panel.heading(set, bundle.name).TextColor3 = GLIMMER
	local off = math.floor((1 - Wardrobe.BUNDLE_DISCOUNT) * 100 + 0.5)
	Panel.para(
		set,
		`{bundle.line} The week's set, {off}% less than its pieces one by one, and what you already have is taken off the price. A new set on Monday, in {Daily.countdown(
			Daily.untilNextWeek(now)
		)}.`,
		C.text
	)
	local pieces = Swatch.grid(set, Panel.nextOrder(set), Swatch.SHOP.X, Swatch.SHOP.Y)
	for i, id in bundle.items do
		local c = Cosmetics.byId[id]
		Swatch.tile(pieces, c, {
			width = Swatch.SHOP.X,
			height = Swatch.SHOP.Y,
			order = i,
			sub = if mine[id] then "Yours already" else `{Cosmetics.kindText(c)}\n{c.line}`,
		})
	end
	local row = Panel.row(set, 36)
	Ui.list(row, Enum.FillDirection.Horizontal, 8)
	local place = { Size = UDim2.fromOffset(180, 34), TextSize = 16, LayoutOrder = 1 }
	if not price then
		Panel.button(row, "All yours", function() end, place, false)
	elseif player:GetAttribute("InRun") == true then
		Panel.button(row, "In the Hearth", function() end, place, false)
	else
		ShopPanel.glimmerButton(row, bundle.name, price, function()
			Purchases.ask("bundle", { id = bundle.id })
		end, place)
	end
	if ShopPanel.mayGift() then
		Panel.button(row, "Gift the set", function()
			-- They pay for what the other player is missing: at most the whole set.
			ShopPanel.give("bundle", bundle.id, bundle.name, Wardrobe.bundlePrice(bundle, {}) :: number)
		end, { Size = UDim2.fromOffset(130, 34), TextSize = 16, LayoutOrder = 2 })
	end
end

local function buildPacks(body: ScrollingFrame)
	local short = wanted and wanted.short or 0
	local pick = if short > 0 then Products.packFor(short) else nil
	Panel.para(
		body,
		`You have <b>{glimmers()}</b> Glimmers. They buy looks in the Glimmer shop, sets, gifts and the premium Lantern Pass. They are never needed to climb, and nothing they buy makes one easier.`,
		C.text
	)
	if wanted and pick then
		Panel.para(body, `{wanted.name} takes {short} more. The marked pack covers it.`, C.gold)
	end
	local any = false
	for _, pack in Products.packs() do
		local p = pack.product
		if not Purchases.has(p.key) then
			continue
		end
		any = true
		local card = Panel.card(body, if p == pick then C.gold else GLIMMER)
		local row = Panel.row(card, 40)
		Ui.diamond(row, Vector2.new(20, 20), 12, GLIMMER)
		Ui.text(row, p.name, 20, C.text, { Position = UDim2.fromOffset(46, 0), Size = UDim2.new(0.5, -46, 1, 0) })
		if pack.bonus > 0 then
			Ui.text(row, `{pack.bonus}% more for your Robux`, 15, C.gold, {
				Position = UDim2.fromScale(0.5, 0),
				Size = UDim2.new(0.5, -170, 1, 0),
				Font = Ui.bodyFont,
			})
		end
		local price = Purchases.price(p.key)
		Panel.button(row, price or "...", function()
			Purchases.buy(p.key)
		end, {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.fromScale(1, 0.5),
			Size = UDim2.fromOffset(150, 36),
		}, price ~= nil)
	end
	if not any then
		Panel.para(body, "The Glimmer counter opens soon. The Ember Calendar and the Lantern Pass give some in the meantime.")
	end
end

-- Support ------------------------------------------------------------------------------

local function bullet(card: Frame, text: string)
	Panel.para(card, `◆  {text}`, C.text)
end

local function keeperCard(body: ScrollingFrame, s)
	local card = Panel.card(body, KEEPER)
	Panel.heading(card, Keeper.NAME).TextColor3 = KEEPER
	local months = if s.keeper then s.keeper.months else 0
	if player:GetAttribute("Keeper") == true then
		Panel.para(
			card,
			`You keep the fire. Thank you: {months} month{if months == 1 then "" else "s"} so far. To stop or start renewing, see Subscriptions in your Roblox settings.`,
			C.text
		)
	else
		Panel.para(card, "A subscription for those who want to help the Hearth burn.", C.text)
	end
	bullet(card, `{Keeper.GLIMMERS} Glimmers each month`)
	bullet(card, `A lantern in a new colour each month, {#Keeper.LANTERNS} in all, yours to keep`)
	bullet(card, "A flame beside your name")
	bullet(card, `{math.floor(Keeper.EMBERS * 100 + 0.5)}% more Embers from climbs, and {Keeper.BUILD_SLOTS} more build slots`)
	if player:GetAttribute("Keeper") == true then
		return
	end
	local price = Purchases.keeperPrice()
	Panel.para(
		card,
		if price
			then `{price} until you cancel. Cancel any time in your Roblox settings; what you were given stays yours.`
			else "Asking Roblox for the price...",
		C.gold
	)
	Panel.button(
		card,
		"Subscribe",
		Purchases.buyKeeper,
		{ Size = UDim2.fromOffset(180, 36), LayoutOrder = Panel.nextOrder(card) },
		price ~= nil
	)
end

local function founderCard(body: ScrollingFrame, s)
	local def = Products.byKey.founder
	local card = Panel.card(body, C.gold)
	Panel.heading(card, def.name)
	if s.founder then
		Panel.para(card, "You were here at the start. Thank you.", C.text)
		return
	end
	Panel.para(
		card,
		`For the first months only, until {(string.gsub(os.date("!%d %B %Y", Config.FOUNDER_ENDS), "^0", ""))}. These looks will not be sold again. Bought once.`,
		C.text
	)
	local grid = Swatch.grid(card, Panel.nextOrder(card), Swatch.SHOP.X, Swatch.SHOP.Y)
	for i, id in def.gives.cosmetics do
		local c = Cosmetics.byId[id]
		Swatch.tile(grid, c, { width = Swatch.SHOP.X, height = Swatch.SHOP.Y, order = i, sub = `{Cosmetics.kindText(c)}\n{c.line}` })
	end
	bullet(card, `And {def.gives.glimmers} Glimmers`)
	local price = Purchases.price("founder")
	Panel.button(card, price or "...", function()
		Purchases.buy("founder")
	end, { Size = UDim2.fromOffset(180, 36), LayoutOrder = Panel.nextOrder(card) }, price ~= nil)
end

local function buildSupport(body: ScrollingFrame)
	local s = MetaState.state or {}
	Panel.para(
		body,
		"Emberkeep is free, and every climb, relic and raid is open to everyone. If you like it and want to help, these keep it going.",
		C.text
	)
	local any = false
	if Purchases.hasKeeper() or player:GetAttribute("Keeper") == true then
		any = true
		keeperCard(body, s)
	end
	if s.founder or (Purchases.has("founder") and os.time() < Config.FOUNDER_ENDS) then
		any = true
		founderCard(body, s)
	end
	if Config.PRIVATE_HEARTHS then
		any = true
		local card = Panel.card(body, C.ward)
		Panel.heading(card, "Private Hearth").TextColor3 = C.ward
		Panel.para(card, "A Hearth of your own, for the friends you invite. Climbs, quests and events all count as usual.", C.text)
		Panel.button(card, "Get a Private Hearth", Purchases.privateHearth, {
			Size = UDim2.fromOffset(220, 36),
			LayoutOrder = Panel.nextOrder(card),
		})
	end
	if Purchases.mayOfferPlus() then
		local card = Panel.card(body)
		Panel.heading(card, "Roblox Plus").TextColor3 = C.text
		Panel.para(card, "Roblox's own membership. If you were thinking of it anyway, joining from here also supports Emberkeep.", C.text)
		Panel.button(card, "See Roblox Plus", Purchases.plus, {
			Size = UDim2.fromOffset(180, 36),
			LayoutOrder = Panel.nextOrder(card),
		})
	end
	if not any then
		Panel.para(body, "This corner opens soon. Climbing with a friend helps just as much.")
	end
end

function ShopPanel.start()
	Purchases.changed:Connect(function()
		local key = Panel.current()
		if key == "shop" or key == "events" or key == "quests" then
			Panel.refresh()
		end
	end)
	for _, name in { "Glimmers", "Keeper", "MayGift", "MaySubscribe" } do
		player:GetAttributeChangedSignal(name):Connect(function()
			if Panel.current() == "shop" then
				Panel.refresh()
			end
		end)
	end
	-- A gift or a wish is forgotten when the shop closes.
	Panel.onChange(function(key)
		if key ~= "shop" then
			gift, wanted = nil, nil
		end
	end)
end

function ShopPanel.open(tab: number?)
	MetaState.ask("state")
	Panel.open({
		key = "shop",
		title = "Shop",
		tab = tab or (if Wardrobe.clock(os.time()).pedlar then 2 else 1),
		tabs = {
			{ name = "Ember shop", build = buildShop },
			{ name = "Pedlar", build = buildPedlar },
			{ name = "Glimmers", build = buildGlimmers },
			{ name = "Get Glimmers", build = buildPacks },
			{ name = "Support", build = buildSupport },
		},
	})
end

return ShopPanel

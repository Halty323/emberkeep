--!nonstrict
-- The Shop: the Ember shop's six for today, and the Wandering Pedlar's
-- three while the cart is in the Hearth. Everything is cosmetic and paid
-- in Embers, which are never sold. Nothing random is sold.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Calendar = require(Shared.Calendar)
local Cosmetics = require(Shared.Cosmetics)
local Daily = require(Shared.Daily)
local Raids = require(Shared.Raids)
local Wardrobe = require(Shared.Wardrobe)

local MetaState = require(script.Parent.Parent.MetaState)
local Ui = require(script.Parent.Parent.Ui)
local Panel = require(script.Parent.Panel)
local SatchelPanel = require(script.Parent.SatchelPanel)
local Swatch = require(script.Parent.Swatch)

local ShopPanel = {}

local C = Ui.colors
local PEDLAR = Color3.fromHex("cdb6ef")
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
		width = 170,
		height = 168,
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
		Position = UDim2.fromOffset(0, 174),
		Size = UDim2.fromOffset(170, 34),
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
	local grid = Swatch.grid(card, Panel.nextOrder(card), 170, 214)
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
	local grid = Swatch.grid(card, Panel.nextOrder(card), 170, 214)
	local mine = ShopPanel.owned()
	for i, offer in s.pedlar do
		ShopPanel.offerCard(grid, offer, "pedlar", i, mine)
	end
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
		},
	})
end

return ShopPanel

--!nonstrict
-- The Satchel: everything a player owns between climbs, all of it
-- cosmetic. Four tabs:
--   Wardrobe     wear cosmetics by slot, and three saved outfits
--   Collection   every cosmetic in the game; locked ones say how to get them
--   Currencies   what you hold and where each one comes from
--   Keepsakes    badges, paintings and boss trophies
-- Anything new carries a dot until you have looked at it.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Badges = require(Shared.Badges)
local Cosmetics = require(Shared.Cosmetics)
local Mastery = require(Shared.Mastery)
local Net = require(Shared.Net)
local Pages = require(Shared.Pages)
local Paintings = require(Shared.Paintings)
local Wardrobe = require(Shared.Wardrobe)
local Woven = require(Shared.Woven)

local MetaState = require(script.Parent.Parent.MetaState)
local Ui = require(script.Parent.Parent.Ui)
local PaintingPanel = require(script.Parent.PaintingPanel)
local Panel = require(script.Parent.Panel)
local Swatch = require(script.Parent.Swatch)

local SatchelPanel = {}

local C = Ui.colors
local player = Players.LocalPlayer
local event = Net.event("Satchel")

local function ask(op: string, extra: { [string]: any }?)
	local message = { op = op }
	for k, v in extra or {} do
		message[k] = v
	end
	event:FireServer(message)
end
SatchelPanel.ask = ask

local function state()
	return MetaState.state or {}
end

local function ownedSet(): { [string]: boolean }
	local set = {}
	for _, id in state().owned or {} do
		set[id] = true
	end
	return set
end

local function seenSet(): { [string]: boolean }
	local set = {}
	for _, id in state().seen or {} do
		set[id] = true
	end
	return set
end

-- New things seen on this screen stop carrying a dot (after the player
-- has had a moment to spot them).
local function markSeen(ids: { string })
	if #ids == 0 then
		return
	end
	task.delay(1.5, function()
		ask("seen", { ids = ids })
	end)
end

function SatchelPanel.unseen(): number
	return (player:GetAttribute("Unseen") :: number?) or 0
end

local function level(): number
	return (player:GetAttribute("Level") :: number?) or 1
end

-- Wardrobe -----------------------------------------------------------------

local function outfitsRow(body: ScrollingFrame)
	local card = Panel.card(body)
	Panel.heading(card, "Outfits")
	Panel.para(card, "Save what you are wearing to a slot, and put it all back on with one tap.")
	local row = Panel.row(card, 40)
	Ui.list(row, Enum.FillDirection.Horizontal, 10)
	for i, outfit in state().outfits or {} do
		local filled = next(outfit.equipped or {}) ~= nil
		local wear = Panel.button(row, `Wear {outfit.name}`, function()
			ask("outfit", { index = i })
		end, { Size = UDim2.fromOffset(140, 34), LayoutOrder = i * 2 }, filled)
		Ui.sizeText(wear, 15)
		local save = Panel.button(row, "Save", function()
			ask("save", { index = i })
		end, { Size = UDim2.fromOffset(70, 34), LayoutOrder = i * 2 + 1 })
		Ui.sizeText(save, 15)
	end
end

local function slotRow(body: ScrollingFrame, slot: string, owned, seen, fresh: { string })
	local s = state()
	local equipped = s.equipped or {}
	local card = Panel.card(body)
	local wearing = equipped[slot]
	local name = "nothing"
	if slot == "title" then
		for _, t in s.titles or {} do
			if t.id == wearing then
				name = t.name
			end
		end
		if not wearing then
			name = "your best level title"
		end
	elseif wearing and Cosmetics.byId[wearing] then
		name = Cosmetics.byId[wearing].name
	end
	Panel.heading(card, `{Cosmetics.SLOTS[slot]} · {name}`)
	if slot == "title" then
		local grid = Swatch.grid(card, Panel.nextOrder(card), 194, 36)
		local function choice(id: string?, text: string, color: Color3, order: number)
			local on = wearing == id
			local b = Panel.button(grid, text, function()
				if id then
					ask("wear", { slot = "title", id = id })
				else
					ask("off", { slot = "title" })
				end
			end, { LayoutOrder = order })
			Ui.sizeText(b, 15)
			b.TextColor3 = color
			if on then
				Ui.choose(b)
			end
		end
		choice(nil, "Best level title", C.muted, 0)
		for i, t in s.titles or {} do
			choice(t.id, t.name, Cosmetics.color(t.color, C.text), i)
			if not Wardrobe.levelTitleAt(t.id) and not seen[t.id] then
				table.insert(fresh, t.id)
			end
		end
		return
	end
	local grid = Swatch.grid(card, Panel.nextOrder(card), 128, 166)
	local none = Ui.button(grid, "None", C.shadow, { TextSize = 16, TextColor3 = C.muted, BackgroundTransparency = 0.25, LayoutOrder = 0 })
	if wearing == nil then
		Ui.choose(none)
	end
	none.Activated:Connect(function()
		ask("off", { slot = slot })
	end)
	local any = false
	for i, c in Cosmetics.list do
		if c.slot == slot and owned[c.id] then
			any = true
			local isNew = not seen[c.id]
			if isNew then
				table.insert(fresh, c.id)
			end
			Swatch.tile(grid, c, {
				width = 128,
				height = 166,
				order = i,
				selected = wearing == c.id,
				fresh = isNew,
				sub = if wearing == c.id then "Wearing" else c.rarity,
				onClick = function()
					ask("wear", { slot = slot, id = c.id })
				end,
			})
		end
	end
	if not any then
		Panel.para(card, "None yet. The Collection says where to find them.")
	end
end

local function buildWardrobe(body: ScrollingFrame)
	if level() < Wardrobe.LEVEL then
		local card = Panel.card(body, C.gold)
		Panel.heading(card, `The wardrobe opens at level {Wardrobe.LEVEL}`)
		Panel.para(
			card,
			"Everything you collect before then waits in your Satchel. Every climb pays XP, win or lose. Look through the Collection to see what's out there.",
			C.text
		)
		return
	end
	local owned, seen = ownedSet(), seenSet()
	local fresh = {}
	outfitsRow(body)
	for _, slot in Cosmetics.WEARABLE do
		slotRow(body, slot, owned, seen, fresh)
	end
	markSeen(fresh)
end

-- Collection -------------------------------------------------------------

-- One slot at a time: there are far too many lanterns and familiars to turn
-- all at once on a phone.
local shelf = Cosmetics.WEARABLE[1]

local function buildCollection(body: ScrollingFrame)
	local owned, seen = ownedSet(), seenSet()
	local have = 0
	for _, c in Cosmetics.list do
		if owned[c.id] then
			have += 1
		end
	end
	Panel.para(body, `You have {have} of {#Cosmetics.list}. Tap a locked one to see how to get it.`, C.text)
	local detail = Panel.para(body, "", C.gold)
	local fresh = {}
	local choices = Panel.row(body, 34)
	Ui.list(choices, Enum.FillDirection.Horizontal, 6)
	for i, slot in Cosmetics.WEARABLE do
		local b = Panel.button(choices, Cosmetics.SLOTS[slot], function()
			shelf = slot
			Panel.refresh()
		end, {
			Size = UDim2.fromOffset(0, 32),
			AutomaticSize = Enum.AutomaticSize.X,
			TextSize = 15,
			LayoutOrder = i,
			TextColor3 = if slot == shelf then C.gold else C.muted,
		})
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 12)
		pad.PaddingRight = UDim.new(0, 12)
		pad.Parent = b
	end
	local card = Panel.card(body)
	local heading = Panel.heading(card, "")
	local grid = Swatch.grid(card, Panel.nextOrder(card), 128, 166)
	local got, all = 0, 0
	for i, c in Cosmetics.list do
		if c.slot ~= shelf then
			continue
		end
		local mine = owned[c.id] == true
		local isNew = mine and not seen[c.id]
		all += 1
		got += if mine then 1 else 0
		if isNew then
			table.insert(fresh, c.id)
		end
		Swatch.tile(grid, c, {
			width = 128,
			height = 166,
			order = i,
			locked = not mine,
			fresh = isNew,
			sub = if mine then c.rarity else Cosmetics.sourceName(c),
			onClick = function()
				detail.Text = `<b>{c.name}</b> · {Cosmetics.kindText(c)}. {c.line} {if mine then "It's yours." else Cosmetics.howToGet(c)}`
			end,
		})
	end
	heading.Text = `{Cosmetics.SLOTS[shelf]} · {got} of {all}`
	markSeen(fresh)
end

-- Currencies -------------------------------------------------------------

local function buildCurrencies(body: ScrollingFrame)
	local s = state()
	local embers = Panel.card(body, C.warm)
	Panel.heading(embers, `Embers · {s.embers or player:GetAttribute("Embers") or 0}`).TextColor3 = C.warm
	Panel.para(
		embers,
		"Every climb pays Embers, win or lose. So do daily and weekly quests, your login streak, the Ember Calendar and the Ember Shower on the hour.",
		C.text
	)
	Panel.para(embers, "Spend them in the Ember shop, at the Wandering Pedlar, and on extra build slots. Embers are never sold for Robux.")
	local marks = Panel.card(body, Color3.fromHex("e08a54"))
	Panel.heading(marks, `Marks · {s.marks or 0}`).TextColor3 = Color3.fromHex("e08a54")
	Panel.para(
		marks,
		"Your guild's weekly contract pays Marks to everyone who helped with it. Spend them in the Valor shop, under Guild.",
		C.text
	)
	local glimmers = Panel.card(body, Color3.fromHex("cdb6ef"))
	Panel.heading(glimmers, `Glimmers · {s.glimmers or 0}`).TextColor3 = Color3.fromHex("cdb6ef")
	Panel.para(
		glimmers,
		"The Ember Calendar and the Lantern Pass give some, and the Shop sells them. They buy looks in the Glimmer shop, sets, gifts and the premium Lantern Pass: never anything that makes a climb easier.",
		C.text
	)
end

-- Keepsakes --------------------------------------------------------------

local function buildKeepsakes(body: ScrollingFrame)
	local s = state()
	local earned = {}
	for _, key in s.badges or {} do
		earned[key] = true
	end
	local kept = Pages.read(s.shelf)
	local shelfCard = Panel.card(body, Pages.COLOR)
	Panel.heading(shelfCard, "Your shelf").TextColor3 = Pages.COLOR
	Panel.para(
		shelfCard,
		if kept
			then `<b>{Woven.LINE_NAMES[kept.line]}:</b> {Pages.say(kept)}. One of the four books your next climb deals is written with it.`
			else "Nothing yet. When a climb ends, one line of the book you carried stays here, and one of the next four books is written with it."
	)
	local card = Panel.card(body)
	local count = 0
	for _, b in Badges.list do
		if earned[b.key] then
			count += 1
		end
	end
	Panel.heading(card, `Badges · {count} of {#Badges.list}`)
	for _, b in Badges.list do
		local row = Panel.row(card, 22)
		local got = earned[b.key] == true
		Ui.text(row, `{if got then "◆" else "◇"}  {b.name}`, 16, if got then C.gold else C.muted, { Size = UDim2.new(0.42, 0, 1, 0) })
		Ui.text(row, b.description, 15, C.muted, {
			Position = UDim2.fromScale(0.42, 0),
			Size = UDim2.new(0.58, 0, 1, 0),
			Font = Ui.bodyFont,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
	end
	local seen = s.paintings or {}
	local gallery = Panel.card(body, Color3.fromHex("c9a04a"))
	Panel.heading(gallery, `Paintings · {Paintings.found(seen)} of {#Paintings.list}`)
	Panel.para(gallery, "One hangs in each floor's resting room, and more in the hidden galleries. All ten earn the Gilt Frame nameplate.")
	for _, work in Paintings.list do
		if seen[work.id] then
			local row = Panel.person(gallery, work.title, `{work.artist}, {work.date}`, nil, 100)
			Panel.button(row, "Look", function()
				PaintingPanel.open({
					id = work.id,
					back = function()
						SatchelPanel.open(4)
					end,
				})
			end, { Size = UDim2.fromOffset(90, 32) })
		end
	end
	local m = s.mastery or { b = {} }
	local trophies = Panel.card(body, Color3.fromHex("da9b80"))
	Panel.heading(trophies, "Boss trophies")
	Panel.para(trophies, "A trophy for each boss you have beaten, one step brighter at heat 3, 6 and 10.")
	for _, id in Mastery.FLOORS do
		local tier = Mastery.bossTier((m.b or {})[id])
		local row = Panel.row(trophies, 22)
		local marks = string.rep("★", tier) .. string.rep("☆", #Mastery.BOSS_TIERS - tier)
		Ui.text(row, Mastery.bossName(id), 16, if tier > 0 then C.text else C.muted, { Size = UDim2.new(0.6, 0, 1, 0) })
		Ui.text(row, marks, 16, if tier > 0 then C.gold else C.ring, {
			Position = UDim2.fromScale(0.6, 0),
			Size = UDim2.new(0.4, 0, 1, 0),
			TextXAlignment = Enum.TextXAlignment.Right,
		})
	end
end

function SatchelPanel.open(tab: number?)
	Panel.open({
		key = "satchel",
		title = "Satchel",
		tab = tab,
		tabs = {
			{ name = "Wardrobe", build = buildWardrobe },
			{ name = "Collection", build = buildCollection },
			{ name = "Currencies", build = buildCurrencies },
			{ name = "Keepsakes", build = buildKeepsakes },
		},
	})
end

return SatchelPanel

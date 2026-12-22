--!nonstrict
-- Two tabs of the Events screen: the Lantern Pass with its season's quests,
-- and the holiday that is on, with its quests and shop.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Calendar = require(Shared.Calendar)
local Cosmetics = require(Shared.Cosmetics)
local Daily = require(Shared.Daily)
local Holidays = require(Shared.Holidays)
local Season = require(Shared.Season)

local MetaState = require(script.Parent.Parent.MetaState)
local Purchases = require(script.Parent.Parent.Purchases)
local Ui = require(script.Parent.Parent.Ui)
local Panel = require(script.Parent.Panel)
local ShopPanel = require(script.Parent.ShopPanel)
local Swatch = require(script.Parent.Swatch)

local PassTabs = {}

local C = Ui.colors
local PREMIUM = Color3.fromHex("a9d8ff")
local TILE, GAP = 98, 6

-- Where the track was scrolled to, so a redraw does not move it. It goes
-- back to the player's own tier when that changes or the screen reopens.
local scrolled: { at: number, x: number }? = nil

function PassTabs.reset()
	scrolled = nil
end

-- A quest's line, bar and count, for a season or a holiday.
local function questRow(card: Frame, text: string, have: number, need: number, pays: string, color: Color3)
	local done = have >= need
	local top = Panel.row(card, 22)
	Ui.text(top, text, 17, if done then C.ward else C.text, { Size = UDim2.new(1, -230, 1, 0) })
	Ui.text(top, if done then "Done" else `{have} / {need}   ·   {pays}`, 15, if done then C.ward else C.muted, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, 230, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Right,
		Font = Ui.bodyFont,
	})
	Panel.bar(card, have / need, if done then C.ward else color)
end

-- One tier of a track: the free one, or the premium one under it.
local function tierTile(track: ScrollingFrame, def, tier: number, record, premium: boolean)
	local reward = if premium then Season.premiumReward(def, tier) else Season.reward(def, tier)
	local collected = tier <= (if premium then record.claimedPremium else record.claimed)
	local reached = tier <= Season.tier(record) and (record.premium or not premium)
	local cosmetic = reward.cosmetic and Cosmetics.byId[reward.cosmetic]
	local edge = if reached and not collected then C.gold elseif cosmetic then Cosmetics.RARITY_COLOR[cosmetic.rarity] else C.panelEdge
	local tile = Ui.frame(track, {
		Position = UDim2.fromOffset((tier - 1) * (TILE + GAP) + 2, if premium then 146 else 2),
		Size = UDim2.fromOffset(TILE, 138),
		BackgroundColor3 = if reached then C.ring else C.shadow,
		BackgroundTransparency = if collected then 0.45 else 0.15,
	})
	Ui.corner(tile, 6)
	Ui.stroke(tile, edge, if reached and not collected then 2.5 else 1)
	Ui.text(tile, if premium then `{tier} ◆` else tostring(tier), 14, if reached then C.gold else C.muted, {
		Position = UDim2.fromOffset(6, 2),
		Size = UDim2.fromOffset(40, 16),
	})
	local middle = Ui.frame(tile, {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(8, 20),
		Size = UDim2.new(1, -16, 0, 64),
	})
	local label
	if cosmetic then
		Swatch.draw(middle, cosmetic)
		label = `{cosmetic.name}\n{Cosmetics.kindText(cosmetic)}`
	else
		local amount, color = reward.embers, C.warm
		if reward.glimmers > 0 then
			amount, color = reward.glimmers, C.curse
		end
		Ui.diamond(middle, Vector2.zero, 25, color, {
			Position = UDim2.fromScale(0.5, 0.5),
			BackgroundTransparency = 0.75,
		})
		Ui.text(middle, tostring(amount), 24, color, {
			Size = UDim2.fromScale(1, 1),
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		label = if reward.glimmers > 0 then "Glimmers" else "Embers"
	end
	Ui.text(tile, if collected then "Collected" else label, 13, if collected then C.muted elseif cosmetic then edge else C.text, {
		Position = UDim2.fromOffset(4, 88),
		Size = UDim2.new(1, -8, 0, 46),
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
		Font = Ui.bodyFont,
	})
end

-- The premium track: what it adds and how to open it, or that it is open.
local function premiumCard(body: ScrollingFrame, def, record)
	local card = Panel.card(body, PREMIUM)
	Panel.heading(card, "Premium track ◆").TextColor3 = PREMIUM
	if record.premium then
		Panel.para(card, "It's yours this season. Its tiers are collected together with the free ones.", C.text)
		return
	end
	local first = Cosmetics.byId[def.premium[1]]
	local tier = Season.tier(record)
	Panel.para(
		card,
		`Beside the free track: {#def.premium} looks made for {def.name}, and {Season.PREMIUM_BACK_ALL} Glimmers back along the way. <b>{first.name}</b> is yours at once{if tier
				> 0
			then `, with everything up to tier {math.min(tier, Season.TIERS)}`
			else ""}. Looks only: it does not make Light come faster or a climb easier.`,
		C.text
	)
	local left = Calendar.season(os.time()).ends - os.time()
	if left < 21 * 86400 then
		Panel.para(card, `This season ends in {Daily.countdown(left)}. Tiers you have not reached by then are not given.`, C.danger)
	end
	local row = Panel.row(card, 36)
	Ui.list(row, Enum.FillDirection.Horizontal, 8)
	ShopPanel.glimmerButton(row, "The premium Lantern Pass", Season.PREMIUM_GLIMMERS, function()
		Purchases.ask("premium")
	end, { Size = UDim2.fromOffset(170, 34), TextSize = 16, LayoutOrder = 1 })
	if Purchases.has("premium_pass") then
		local price = Purchases.price("premium_pass")
		Panel.button(row, price or "...", function()
			Purchases.buy("premium_pass")
		end, { Size = UDim2.fromOffset(150, 34), TextSize = 16, LayoutOrder = 2 }, price ~= nil)
	end
	if ShopPanel.mayGift() then
		Panel.button(row, "Gift it", function()
			ShopPanel.give("premium", nil, "The premium Lantern Pass", Season.PREMIUM_GLIMMERS)
		end, { Size = UDim2.fromOffset(100, 34), TextSize = 16, LayoutOrder = 3 })
	end
end

function PassTabs.pass(body: ScrollingFrame)
	local s = MetaState.state
	if not s then
		Panel.para(body, "Reading your Lantern Pass...")
		return
	end
	local record = s.season
	local def = Season.defOf(record.number)
	local tier, waiting = Season.tier(record), Season.waiting(record)
	local now = os.time()

	local card = Panel.card(body, def.color)
	Panel.heading(card, `Season {record.number}: {def.name}`).TextColor3 = def.color
	Panel.para(card, `{def.line} It ends in {Daily.countdown(Calendar.season(now).ends - now)}.`, C.text)
	Panel.bar(card, (record.light % Season.TIER_LIGHT) / Season.TIER_LIGHT, def.color)
	local line = Panel.row(card, 36)
	Ui.text(line, `Tier {tier}   ·   {record.light % Season.TIER_LIGHT} / {Season.TIER_LIGHT} Light to the next`, 17, C.text, {
		Size = UDim2.new(1, -230, 1, 0),
	})
	Panel.button(
		line,
		if waiting == 0 then "Nothing to collect" elseif waiting == 1 then "Collect 1 tier" else `Collect {waiting} tiers`,
		MetaState.collectPass,
		{
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.fromOffset(220, 36),
			BackgroundColor3 = if waiting > 0 then Color3.fromHex("7a5a2e") else C.ring,
		},
		waiting > 0
	)

	-- The track, scrolled to where the player is.
	local track = Instance.new("ScrollingFrame")
	track.BackgroundTransparency = 1
	track.BorderSizePixel = 0
	track.Size = UDim2.new(1, 0, 0, 296)
	track.CanvasSize = UDim2.fromOffset(Season.TIERS * (TILE + GAP) + 4, 0)
	track.ScrollingDirection = Enum.ScrollingDirection.X
	track.ScrollBarThickness = 6
	track.ScrollBarImageColor3 = C.panelEdge
	track.LayoutOrder = Panel.nextOrder(card)
	track.Parent = card
	for n = 1, Season.TIERS do
		tierTile(track, def, n, record, false)
		tierTile(track, def, n, record, true)
	end
	local behind = if record.premium then math.min(record.claimed, record.claimedPremium) else record.claimed
	local at = if waiting > 0 then behind else tier
	if not scrolled or scrolled.at ~= at then
		scrolled = { at = at, x = math.max(0, math.min(at, Season.TIERS) - 2) * (TILE + GAP) }
	end
	local kept = scrolled :: { at: number, x: number }
	track.CanvasPosition = Vector2.new(kept.x, 0)
	-- The track clamps itself to 0 until it has been laid out once.
	task.defer(function()
		if track.Parent then
			track.CanvasPosition = Vector2.new(kept.x, 0)
			track:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
				kept.x = track.CanvasPosition.X
			end)
		end
	end)

	Panel.para(
		card,
		`The upper row is free for everyone. Light comes from daily quests ({Season.DAILY_LIGHT}), weekly quests ({Season.WEEKLY_LIGHT}), season quests ({Season.QUEST_LIGHT}), the Gauntlet's chest and the community goal. Past tier {Season.TIERS}, each tier pays {Season.OVER_EMBERS} Embers. What you reach and forget to collect is handed over when the season ends.`
	)

	premiumCard(body, def, record)

	local quests = Panel.card(body, def.color)
	Panel.heading(quests, "Season quests").TextColor3 = def.color
	local finished = 0
	for _, quest in def.quests do
		local have = Season.progress(record, quest)
		finished += if have >= quest.need then 1 else 0
		questRow(quests, Season.text(quest), have, quest.need, `{Season.QUEST_LIGHT} Light`, def.color)
	end
	local prize = Cosmetics.byId[def.questReward]
	if prize then
		Panel.para(
			quests,
			`{finished} of {#def.quests} done. Finish them all for the {string.lower(Cosmetics.kindText(prize))} <b>{prize.name}</b>.`,
			C.gold
		)
	end
end

function PassTabs.holiday(body: ScrollingFrame)
	local s = MetaState.state
	local now = os.time()
	local holiday = Calendar.holiday(now)
	if not s or not holiday then
		Panel.para(body, if s then "The holiday is over. It comes back next year." else "Reading the calendar...")
		return
	end
	local def = holiday.def
	local record = s.holiday
	if record.run ~= holiday.run then
		record = Holidays.clean(nil, holiday.run) -- the server has not opened it for this player yet
	end
	local left = if holiday.ends == math.huge then "It stays until further notice." else `It ends in {Daily.countdown(holiday.ends - now)}.`

	local card = Panel.card(body, def.color)
	Panel.heading(card, def.name).TextColor3 = def.color
	Panel.para(card, `{def.line} {left}`, C.text)
	Panel.para(
		card,
		`You have <b>{record.tokens} {if record.tokens == 1 then def.token else def.tokens}</b>. Every climb finds some: 1 for each room, 5 for each boss and 10 for reaching the top, doubled during Weekend Kindling. What you have left at the end turns into {Holidays.TOKEN_EMBERS} Embers each.`,
		C.text
	)

	local shop = Panel.card(body, def.color)
	Panel.heading(shop, `{def.name} shop`).TextColor3 = def.color
	local grid = Swatch.grid(shop, Panel.nextOrder(shop), 170, 214)
	local mine = ShopPanel.owned()
	for i, offer in def.shop do
		ShopPanel.offerCard(grid, { id = offer.id, price = offer.tokens }, "holiday", i, mine)
	end
	Panel.para(shop, "These come back every year, so nothing you miss is gone for good.")

	local quests = Panel.card(body, def.color)
	Panel.heading(quests, `{def.name} quests`).TextColor3 = def.color
	for _, quest in def.quests do
		questRow(
			quests,
			Holidays.text(quest),
			Holidays.progress(record, quest),
			quest.need,
			`{Holidays.QUEST_TOKENS} {def.tokens}`,
			def.color
		)
	end
end

return PassTabs

--!strict
-- Everything paid for with Robux, and the parts of the Glimmer shop that
-- involve more than one item or more than one player.
--
-- Roblox calls ProcessReceipt for each developer product bought, on
-- whichever server the player is, and keeps calling until we answer
-- PurchaseGranted. We only answer that once the profile holding the
-- purchase is saved (Profiles.receipt).
--
-- The Founder's Pack is a game pass and Hearth Keeper a subscription: both
-- can be bought outside the game, so they are looked up when a player
-- arrives as well as when they buy.

local AdService = game:GetService("AdService")
local AnalyticsService = game:GetService("AnalyticsService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Cosmetics = require(Shared.Cosmetics)
local Daily = require(Shared.Daily)
local Keeper = require(Shared.Keeper)
local Net = require(Shared.Net)
local Products = require(Shared.Products)
local Progression = require(Shared.Progression)
local Season = require(Shared.Season)
local Wardrobe = require(Shared.Wardrobe)

local Profiles = require(script.Parent.Profiles)
local Retention = require(script.Parent.Retention)
local Satchel = require(script.Parent.Satchel)

local Store = {}

local GLIMMER = Color3.fromHex("a9d8ff")
local SOFT = Color3.fromHex("e0a18b")
local RETRIES = { 5, 25, 120 } -- seconds before asking Roblox again

local notify = Net.event("Notify")
local function tell(player: Player, title: string, line: string, color: Color3?, kind: string?, sound: string?)
	if player.Parent then
		notify:FireClient(player, { title = title, line = line, color = color or GLIMMER, kind = kind or "small", sound = sound })
	end
end

-- Glimmers coming in and going out, for the Economy page in Creator Hub.
local function log(player: Player, into: boolean, amount: number, balance: number, how: string, sku: string)
	task.spawn(pcall, function()
		AnalyticsService:LogEconomyEvent(
			player,
			if into then Enum.AnalyticsEconomyFlowType.Source else Enum.AnalyticsEconomyFlowType.Sink,
			"Glimmers",
			amount,
			balance,
			how,
			sku
		)
	end)
end

-- Puts what a product holds on a profile, and says so.
local function give(player: Player, data: Progression.Profile, product: Products.Product)
	local gives = product.gives
	local parts = {}
	for _, id in gives.cosmetics or {} do
		data.owned[id] = true
		table.insert(parts, Cosmetics.byId[id].name)
	end
	if gives.glimmers then
		data.glimmers += gives.glimmers
		table.insert(parts, `{gives.glimmers} Glimmers`)
		log(player, true, gives.glimmers, data.glimmers, "IAP", product.key)
	end
	if gives.rerolls then
		data.rerollTokens += gives.rerolls
		table.insert(parts, "a quest reroll")
	end
	if gives.premium and not Retention.openPremium(player, data, os.time()) then
		-- Bought twice (from two devices, say): worth its Glimmers instead.
		data.glimmers += Season.PREMIUM_GLIMMERS
		table.insert(parts, `{Season.PREMIUM_GLIMMERS} Glimmers, since the premium pass is already yours`)
		log(player, true, Season.PREMIUM_GLIMMERS, data.glimmers, "IAP", product.key)
	end
	if #parts > 0 then
		tell(player, "Thank you", `You have {table.concat(parts, ", ")}.`, GLIMMER, "banner", "bought")
	end
end

local function onReceipt(receipt: { [string]: any }): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	local product = Products.byRobloxId("product", receipt.ProductId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if not product then
		warn(`[Emberkeep] Bought product {receipt.ProductId}, which AssetIds.luau does not know`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local saved = Profiles.receipt(player, tostring(receipt.PurchaseId), function(data)
		give(player, data, product)
	end)
	return if saved then Enum.ProductPurchaseDecision.PurchaseGranted else Enum.ProductPurchaseDecision.NotProcessedYet
end

-- Asks Roblox something, and again a little later if it does not answer.
local function ask(player: Player, what: string, question: () -> any): any
	for try = 1, #RETRIES + 1 do
		if try > 1 then
			task.wait(RETRIES[try - 1])
		end
		if not player.Parent then
			return nil
		end
		local ok, answer = pcall(question)
		if ok then
			return answer
		end
		warn(`[Emberkeep] {what} for {player.Name} failed:`, answer)
	end
	return nil
end

-- The Founder's Pack ----------------------------------------------------------------

local function giveFounder(player: Player)
	if not Profiles.get(player, 20) then
		return
	end
	Profiles.receipt(player, "founder", function(data)
		if not data.founder then
			data.founder = true
			give(player, data, Products.byKey.founder)
		end
	end)
end

local function checkFounder(player: Player)
	local pass = Products.idOf("founder")
	local data = Profiles.get(player, 20)
	if pass == 0 or not data or data.founder then
		return
	end
	local owns = ask(player, "Looking up the Founder's Pack", function()
		return MarketplaceService:UserOwnsGamePassAsync(player.UserId, pass)
	end)
	if owns then
		giveFounder(player)
	end
end

-- Hearth Keeper ------------------------------------------------------------------------

local function giveMonth(player: Player, data: Progression.Profile, start: number)
	local gift = Keeper.give(data.keeper, start, data.owned)
	data.glimmers += gift.glimmers
	log(player, true, gift.glimmers, data.glimmers, "TimedReward", "keeper")
	local lantern = gift.lantern and Cosmetics.byId[gift.lantern]
	if lantern then
		data.owned[lantern.id] = true
	end
	tell(
		player,
		`{Keeper.NAME}, month {data.keeper.months}`,
		`{gift.glimmers} Glimmers{if lantern then ` and {lantern.name}` else ""}. Thank you for keeping the fire.`,
		GLIMMER,
		"banner",
		"gift"
	)
end

local function checkKeeper(player: Player)
	local id = Config.KEEPER_SUBSCRIPTION
	if id == "" then
		return
	end
	local status = ask(player, "Looking up Hearth Keeper", function()
		return MarketplaceService:GetUserSubscriptionStatusAsync(player, id)
	end)
	if not status then
		return -- no answer: leave things as they were
	end
	player:SetAttribute("Keeper", if status.IsSubscribed then true else nil)
	-- Months are given even after it has ended: they were paid for.
	local history = ask(player, "Looking up Hearth Keeper's months", function()
		return MarketplaceService:GetUserSubscriptionPaymentHistoryAsync(player, id)
	end)
	local data = Profiles.get(player, 20)
	if not history or not data then
		return
	end
	local months: { Keeper.Month } = {}
	for _, month in history do
		table.insert(months, {
			start = month.CycleStartTime.UnixTimestamp,
			paid = month.PaymentStatus == Enum.SubscriptionPaymentStatus.Paid,
		})
	end
	if #Keeper.due(data.keeper, months) > 0 then
		Profiles.update(player, function(profile)
			for _, start in Keeper.due(profile.keeper, months) do
				giveMonth(player, profile, start)
			end
		end, true)
	end
end

-- What Roblox lets this player do, for the shop to show or leave out.
local function checkPolicy(player: Player)
	local policy = ask(player, "Looking up the shop's rules", function()
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end)
	if policy then
		player:SetAttribute("MayGift", policy.IsPaidItemTradingAllowed == true)
		player:SetAttribute("MaySubscribe", policy.IsEligibleToPurchaseSubscription == true)
	end
end

-- Gifts -----------------------------------------------------------------------------------

-- Whether Roblox allows a paid gift from one player to another: paid items
-- may change hands where both live, and prices are not lower for the giver.
-- Returns why not, in words. Yields.
local function giftBarrier(from: Player, to: Player): string?
	if RunService:IsStudio() then
		return nil
	end
	local ok, why = pcall(function(): string?
		for _, player in { from, to } do
			if not PolicyService:GetPolicyInfoForPlayerAsync(player).IsPaidItemTradingAllowed then
				return if player == from
					then "Roblox does not allow gifts of paid items where you live."
					else `Roblox does not allow gifts of paid items where {to.DisplayName} lives.`
			end
		end
		local levels: { [number]: number } = {}
		for _, info in (MarketplaceService :: any):GetUsersPriceLevelsAsync({ from.UserId, to.UserId }) do
			levels[info.UserId] = info.PriceLevel
		end
		if not Products.mayGift(levels[from.UserId], levels[to.UserId]) then
			return `Prices are different where {to.DisplayName} lives, so Roblox does not allow this gift.`
		end
		return nil
	end)
	if not ok then
		warn("[Emberkeep] Checking a gift failed:", why)
		return "Roblox did not answer. Try again in a moment."
	end
	return why
end

type Gift = { name: string, price: number, has: (Progression.Profile) -> boolean, put: (Player, Progression.Profile) -> () }

-- What is being given and its price now, or nil if it is not for sale.
local function giftOf(what: any, id: any, to: Progression.Profile, now: number): Gift?
	if what == "premium" then
		return {
			name = "the premium Lantern Pass",
			price = Season.PREMIUM_GLIMMERS,
			has = function(data)
				return data.season.premium
			end,
			put = function(player, data)
				Retention.openPremium(player, data, now)
			end,
		}
	elseif what == "item" and type(id) == "string" then
		local c = Cosmetics.byId[id]
		local price = c and Wardrobe.priceNow("glimmer", id, now)
		return if c and price
			then {
				name = c.name,
				price = price,
				has = function(data)
					return data.owned[id] == true
				end,
				put = function(_, data)
					data.owned[id] = true
				end,
			}
			else nil
	elseif what == "bundle" then
		local bundle = Wardrobe.bundleFor(Daily.weekOf(now // 86400))
		-- Priced for what they are missing, like buying it oneself.
		return if bundle.id == id
			then {
				name = bundle.name,
				price = Wardrobe.bundlePrice(bundle, to.owned) or 0,
				has = function(data)
					return Wardrobe.bundlePrice(bundle, data.owned) == nil
				end,
				put = function(_, data)
					for _, piece in bundle.items do
						data.owned[piece] = true
					end
				end,
			}
			else nil
	end
	return nil
end

local giving: { [Player]: boolean } = {}

local function gift(from: Player, message: any)
	local to = if type(message.to) == "number" and message.to == message.to then Players:GetPlayerByUserId(message.to) else nil
	if not to or to == from then
		tell(from, "They have left", "Gifts go to someone in the same place as you.", SOFT)
		return
	end
	local mine, theirs = Profiles.get(from, 0), Profiles.get(to, 0)
	if not mine or not theirs then
		return
	end
	-- Whether it can still go ahead. Asked again after each wait.
	local function look(): Gift?
		local thing = giftOf(message.what, message.id, theirs, os.time())
		if not thing then
			tell(from, "Not for sale now", "The shop has changed its stock.", SOFT)
			return nil
		elseif not to.Parent then
			tell(from, "They have left", "Nothing was spent.", SOFT)
			return nil
		elseif thing.has(theirs) then
			tell(from, "They have it already", `{to.DisplayName} has {thing.name}.`, SOFT)
			return nil
		elseif mine.glimmers < thing.price then
			tell(from, "Not enough Glimmers", `{thing.name} costs {thing.price}.`, SOFT)
			return nil
		end
		return thing
	end
	if not look() then
		return
	end
	local barrier = giftBarrier(from, to)
	if barrier then
		tell(from, "This gift can't be sent", barrier, SOFT)
		return
	end
	local thing = look()
	if not thing then
		return
	end
	-- Paid for and saved first, so a gift is never made from nothing.
	mine.glimmers -= thing.price
	local paid = Profiles.save(from) or RunService:IsStudio()
	if not paid or not to.Parent or thing.has(theirs) then
		Profiles.update(from, function(data)
			data.glimmers += thing.price
		end, true)
		tell(from, "This gift can't be sent", "Nothing was spent. Try again in a moment.", SOFT)
		return
	end
	log(from, false, thing.price, mine.glimmers, "Gift", tostring(message.id or message.what))
	Profiles.update(from, function() end, true)
	Profiles.update(to, function(data)
		thing.put(to, data)
	end, true)
	tell(from, "Gift sent", `{to.DisplayName} has {thing.name}, for {thing.price} Glimmers.`, GLIMMER, "banner", "bought")
	tell(
		to,
		`A gift from {from.DisplayName}`,
		`{string.upper(string.sub(thing.name, 1, 1))}{string.sub(thing.name, 2)} is in your Satchel.`,
		GLIMMER,
		"banner",
		"gift"
	)
end

-- What the shop asks for -------------------------------------------------------------------

local function buyPremium(player: Player)
	Profiles.update(player, function(data)
		if data.season.premium then
			tell(player, "Already yours", "You have this season's premium Lantern Pass.", SOFT)
		elseif data.glimmers < Season.PREMIUM_GLIMMERS then
			tell(player, "Not enough Glimmers", `The premium pass costs {Season.PREMIUM_GLIMMERS}.`, SOFT)
		elseif Retention.openPremium(player, data, os.time()) then
			data.glimmers -= Season.PREMIUM_GLIMMERS
			log(player, false, Season.PREMIUM_GLIMMERS, data.glimmers, "Shop", "premium_pass")
		end
	end, true)
end

local function buyBundle(player: Player, id: string)
	Profiles.update(player, function(data)
		local had = data.glimmers
		if Satchel.buyBundle(player, data, id, os.time()) then
			log(player, false, had - data.glimmers, data.glimmers, "Shop", id)
		end
	end, true)
end

-- Studio only: a product with no id yet, given for nothing.
local function free(player: Player, key: string)
	if not RunService:IsStudio() or not Config.STUDIO_FREE_SHOP then
		return
	end
	if key == "keeper" then
		player:SetAttribute("Keeper", true)
		Profiles.update(player, function(data)
			giveMonth(player, data, os.time())
		end, true)
		return
	end
	local product = Products.byKey[key]
	if not product or Products.idOf(key) ~= 0 then
		return
	elseif key == "founder" then
		giveFounder(player)
	else
		Profiles.receipt(player, `studio-{os.clock()}`, function(data)
			give(player, data, product)
		end)
	end
end

-- A quest reroll for watching a video. Roblox pays it out through
-- ProcessReceipt, like a purchase.
local function watchAd(player: Player)
	local id = Products.idOf("quest_reroll")
	if not Config.REWARDED_ADS or id == 0 then
		return
	end
	local ok, err = pcall(function()
		local ads = AdService :: any
		ads:ShowRewardedVideoAdAsync(player, ads:CreateAdRewardFromDevProductId(id))
	end)
	if not ok then
		warn("[Emberkeep] A rewarded video failed:", err)
		tell(player, "No video just now", "Try again in a little while.", SOFT)
	end
end

local lastAsk: { [Player]: number } = {}
local function onStore(player: Player, message: any)
	if type(message) ~= "table" or type(message.op) ~= "string" then
		return
	end
	local now = os.clock()
	if now - (lastAsk[player] or -1) < 0.5 or giving[player] or not Profiles.get(player, 0) then
		return
	end
	lastAsk[player] = now
	local op = message.op
	if op == "premium" then
		buyPremium(player)
	elseif op == "bundle" and type(message.id) == "string" then
		buyBundle(player, message.id)
	elseif op == "gift" then
		giving[player] = true
		local ok, err = pcall(gift, player, message)
		giving[player] = nil
		if not ok then
			warn("[Emberkeep] A gift failed:", err)
		end
	elseif op == "free" and type(message.key) == "string" then
		free(player, message.key)
	elseif op == "ad" then
		watchAd(player)
	end
end

function Store.start()
	MarketplaceService.ProcessReceipt = onReceipt
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, bought)
		if bought and passId ~= 0 and passId == Products.idOf("founder") then
			giveFounder(player)
		end
	end)
	Players.UserSubscriptionStatusChanged:Connect(function(player, id)
		if id == Config.KEEPER_SUBSCRIPTION then
			checkKeeper(player)
		end
	end)
	Net.event("Store").OnServerEvent:Connect(onStore)
	local function arrive(player: Player)
		task.spawn(checkPolicy, player)
		task.spawn(checkFounder, player)
		task.spawn(checkKeeper, player)
	end
	Players.PlayerAdded:Connect(arrive)
	for _, player in Players:GetPlayers() do
		arrive(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastAsk[player] = nil
		giving[player] = nil
	end)
end

return Store

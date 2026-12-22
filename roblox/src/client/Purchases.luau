--!nonstrict
-- Asking Roblox to sell something. Prices always come from Roblox, because
-- they differ by region and with Roblox Plus; until one has arrived nothing
-- can be pressed. The server gives what was bought (server/Store).

local AdService = game:GetService("AdService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Products = require(Shared.Products)

local Purchases = {}

local ROBUX = utf8.char(0xE002) -- Roblox's own sign for Robux
local RETRY = 20 -- seconds before asking for a price again

local player = Players.LocalPlayer
local store = Net.event("Store")
local changed = Instance.new("BindableEvent")
Purchases.changed = changed.Event -- a price, or a video, has arrived

-- Prices and the video, remembered with when they were asked for.
local prices: { [string]: string } = {}
local asked: { [string]: number } = {}
local video = false

-- Told a moment later: the answer may come while a screen is being drawn.
local function arrived()
	task.defer(function()
		changed:Fire()
	end)
end

local function fetch(key: string, read: () -> string?)
	local now = os.clock()
	if prices[key] or now - (asked[key] or -math.huge) < RETRY then
		return
	end
	asked[key] = now
	task.spawn(function()
		local ok, text = pcall(read)
		if ok and text then
			prices[key] = text
			arrived()
		end
	end)
end

function Purchases.ask(op: string, extra: { [string]: any }?)
	local message = { op = op }
	for k, v in extra or {} do
		message[k] = v
	end
	store:FireServer(message)
end

-- Whether Studio gives this away because it is not on Roblox yet.
local function free(id: number | string): boolean
	return (id == 0 or id == "") and Config.STUDIO_FREE_SHOP and RunService:IsStudio()
end

-- Whether there is anything to sell under this key.
function Purchases.has(key: string): boolean
	local id = Products.idOf(key)
	return id ~= 0 or free(id)
end

-- What to write on a product's button, or nil while the price is coming.
function Purchases.price(key: string): string?
	local id = Products.idOf(key)
	if free(id) then
		return "Free in Studio"
	elseif id == 0 then
		return nil
	end
	local kind = if Products.byKey[key].kind == "pass" then Enum.InfoType.GamePass else Enum.InfoType.Product
	fetch(key, function()
		local info = MarketplaceService:GetProductInfoAsync(id, kind)
		return if info.PriceInRobux then `{ROBUX}{info.PriceInRobux}` else nil
	end)
	return prices[key]
end

function Purchases.buy(key: string)
	local id = Products.idOf(key)
	if free(id) then
		Purchases.ask("free", { key = key })
	elseif id == 0 then
		return
	elseif Products.byKey[key].kind == "pass" then
		MarketplaceService:PromptGamePassPurchase(player, id)
	else
		MarketplaceService:PromptProductPurchase(player, id)
	end
end

-- The Hearth Keeper subscription -------------------------------------------------

function Purchases.hasKeeper(): boolean
	local id = Config.KEEPER_SUBSCRIPTION
	return free(id) or (id ~= "" and player:GetAttribute("MaySubscribe") == true)
end

-- Its price and how often it is paid, as Roblox words them for this player.
function Purchases.keeperPrice(): string?
	local id = Config.KEEPER_SUBSCRIPTION
	if free(id) then
		return "Free in Studio"
	end
	fetch("keeper", function()
		local info = (MarketplaceService :: any):GetSubscriptionProductInfoAsync(id)
		return `{info.DisplayPrice} every {string.lower(info.DisplaySubscriptionPeriod)}`
	end)
	return prices.keeper
end

function Purchases.buyKeeper()
	local id = Config.KEEPER_SUBSCRIPTION
	if free(id) then
		Purchases.ask("free", { key = "keeper" })
	else
		MarketplaceService:PromptSubscriptionPurchase(player, id)
	end
end

-- Offers Roblox runs itself ----------------------------------------------------------

function Purchases.privateHearth()
	(MarketplaceService :: any):PromptVIPServerPurchase(player)
end

-- Roblox pays a game for members who join from inside it.
function Purchases.mayOfferPlus(): boolean
	if not Config.ROBLOX_PLUS then
		return false
	end
	local ok, member = pcall(function()
		return (player :: any).HasRobloxSubscription
	end)
	return ok and member == false
end

function Purchases.plus()
	(MarketplaceService :: any):PromptRobloxSubscriptionPurchase(player)
end

-- A video for a quest reroll -----------------------------------------------------------

-- Whether Roblox has a video for this player now. Asked when a screen that
-- offers one opens, as Roblox recommends, and again after each video.
function Purchases.video(): boolean
	if not Config.REWARDED_ADS or Products.idOf("quest_reroll") == 0 then
		return false
	end
	local now = os.clock()
	if now - (asked.video or -math.huge) >= RETRY then
		asked.video = now
		task.spawn(function()
			local ok, result = pcall(function()
				return (AdService :: any):GetAdAvailabilityNowAsync(Enum.AdFormat.RewardedVideo).AdAvailabilityResult
			end)
			local ready = ok and result == Enum.AdAvailabilityResult.IsAvailable
			if ready ~= video then
				video = ready
				arrived()
			end
		end)
	end
	return video
end

function Purchases.watch()
	video = false
	Purchases.ask("ad")
end

return Purchases

--!strict
-- The Satchel on the server: wearing cosmetics, outfits, the Ember shop,
-- the Pedlar, the Valor shop and the Glimmer shop, and the gifts every 10 levels. Profiles calls these with the
-- player's profile and saves when one returns true.
--
-- What a player wears goes on the Player as Cos_<slot> attributes, which
-- every server and client can read: Looks (server) hangs the lantern and
-- the nameplate from them, and each client draws familiars, trails,
-- finishers and spell skins from them.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Cosmetics = require(Shared.Cosmetics)
local Daily = require(Shared.Daily)
local Holidays = require(Shared.Holidays)
local Net = require(Shared.Net)
local Progression = require(Shared.Progression)
local Raids = require(Shared.Raids)
local Wardrobe = require(Shared.Wardrobe)

local Satchel = {}

local notify = Net.event("Notify")
local GOLD = Color3.fromHex("ffd27a")
local SOFT = Color3.fromHex("e0a18b")

local function levelOf(data: Progression.Profile): number
	return (Progression.levelOf(data.xp))
end

local function tell(player: Player, title: string, line: string, color: Color3?, kind: string?, sound: string?)
	notify:FireClient(player, { title = title, line = line, color = color or GOLD, kind = kind or "small", sound = sound })
end

-- The title shown over the player's head.
function Satchel.titleOf(data: Progression.Profile): string
	local level = levelOf(data)
	return Wardrobe.titleText(data.equipped, level, Progression.TITLES, data.title or Progression.titleFor(level))
end

-- Puts what the player wears on their Player for everyone to see.
function Satchel.publish(player: Player, data: Progression.Profile)
	local level = levelOf(data)
	for _, slot in Cosmetics.WEARABLE do
		local id = data.equipped[slot]
		if slot == "title" or not id or not Wardrobe.canWear(data.owned, level, Progression.TITLES, slot, id) then
			id = nil
		end
		player:SetAttribute(`Cos_{slot}`, id)
	end
	player:SetAttribute("Title", Satchel.titleOf(data))
	local title = data.equipped.title
	local c = title and Cosmetics.byId[title]
	player:SetAttribute("TitleColor", if c then c.look.color else nil)
	player:SetAttribute("Marks", data.marks)
	player:SetAttribute("Unseen", Wardrobe.unseen(data.owned, data.seen))
end

-- What the Satchel and Shop screens show (merged into Retention.state).
function Satchel.state(data: Progression.Profile, now: number): { [string]: any }
	local seen = {}
	for id in data.seen do
		table.insert(seen, id)
	end
	local hour, _, closes, here = Wardrobe.pedlarWindow(now)
	local badges = {}
	for key in data.badges do
		table.insert(badges, key)
	end
	return {
		marks = data.marks,
		shelf = data.shelf,
		badges = badges,
		equipped = data.equipped,
		outfits = data.outfits,
		seen = seen,
		titles = Wardrobe.titleOptions(data.owned, levelOf(data), Progression.TITLES),
		shop = Wardrobe.shopFor(now // 86400),
		glimmerShop = Wardrobe.glimmerFor(now // 86400),
		bundle = Wardrobe.bundleFor(Daily.weekOf(now // 86400)).id,
		pedlar = if here then Wardrobe.pedlarFor(hour) else nil,
		pedlarLeft = if here then closes - now else 0,
	}
end

function Satchel.wear(player: Player, data: Progression.Profile, slot: string, id: string): boolean
	local ok, why = Wardrobe.canWear(data.owned, levelOf(data), Progression.TITLES, slot, id)
	if not ok then
		tell(player, "Can't wear that", why or "", SOFT)
		return false
	end
	if data.equipped[slot] == id then
		return false
	end
	data.equipped[slot] = id
	data.seen[id] = true
	return true
end

function Satchel.takeOff(_player: Player, data: Progression.Profile, slot: string): boolean
	if data.equipped[slot] == nil then
		return false
	end
	data.equipped[slot] = nil
	return true
end

function Satchel.saveOutfit(player: Player, data: Progression.Profile, index: number): boolean
	local outfit = data.outfits[index]
	if not outfit then
		return false
	end
	outfit.equipped = table.clone(data.equipped)
	tell(player, `{outfit.name} saved`, "Wear it again from the Satchel any time.")
	return true
end

function Satchel.wearOutfit(player: Player, data: Progression.Profile, index: number): boolean
	local outfit = data.outfits[index]
	if not outfit then
		return false
	end
	if next(outfit.equipped) == nil then
		tell(player, `{outfit.name} is empty`, "Dress up, then save it here.", SOFT)
		return false
	end
	data.equipped = Wardrobe.wearOutfit(outfit, data.owned, levelOf(data), Progression.TITLES)
	return true
end

-- How to earn each currency, for a player who is short of it.
local EARN = {
	embers = "Climbs, quests and the Ember Shower all pay Embers.",
	marks = "Your guild's weekly contract pays Marks.",
	glimmers = "The Ember Calendar and the Lantern Pass give some, and the Shop sells them.",
	tokens = "Every climb finds some while the holiday is on, and its quests pay more.",
}

-- Buys from the Ember shop, the Pedlar, the Valor shop or the Glimmer
-- shop, at today's (or
-- this visit's) price, and wears it at once if that slot is free.
function Satchel.buy(player: Player, data: Progression.Profile, where: string, id: string, now: number): boolean
	local c = Cosmetics.byId[id]
	local currency = (Wardrobe.CURRENCY :: any)[where]
	if not c or not currency then
		return false
	end
	if data.owned[id] then
		tell(player, "Already yours", `{c.name} is in your Satchel.`, SOFT)
		return false
	end
	if not Raids.mayBuy(data.raid, c) then
		tell(player, "Not earned yet", `{c.name} is for those who cleared {Raids.NAME} on {Raids.byId[c.raid :: string].name}.`, SOFT)
		return false
	end
	local price = Wardrobe.priceNow(where, id, now)
	if not price then
		tell(player, "Not for sale now", if where == "pedlar" then "The Pedlar has moved on." else "The shop has changed its stock.", SOFT)
		return false
	end
	local holiday = Holidays.defOf(data.holiday.run)
	local money = if where == "holiday" and holiday then holiday.tokens else currency.name
	local purse = (if where == "holiday" then data.holiday else data) :: any
	if purse[currency.field] < price then
		tell(player, `Not enough {money}`, `{c.name} costs {price}. {EARN[currency.field]}`, SOFT)
		return false
	end
	purse[currency.field] -= price
	data.owned[id] = true
	local level = levelOf(data)
	local worn = false
	if not data.equipped[c.slot] and Wardrobe.canWear(data.owned, level, Progression.TITLES, c.slot, id) then
		data.equipped[c.slot] = id
		data.seen[id] = true
		worn = true
	end
	tell(
		player,
		`{c.name} is yours`,
		`{Cosmetics.kindText(c)}, for {price} {money}.{if worn then " You're wearing it now." else " Wear it from the Satchel."}`,
		Cosmetics.RARITY_COLOR[c.rarity],
		"banner",
		"bought"
	)
	return true
end

-- The week's bundle, for what the player does not have of it yet.
function Satchel.buyBundle(player: Player, data: Progression.Profile, id: string, now: number): boolean
	local bundle = Wardrobe.bundleFor(Daily.weekOf(now // 86400))
	if bundle.id ~= id then
		tell(player, "Not for sale now", "A new set came in on Monday.", SOFT)
		return false
	end
	local price = Wardrobe.bundlePrice(bundle, data.owned)
	if not price then
		tell(player, "Already yours", `You have all of {bundle.name}.`, SOFT)
		return false
	end
	if data.glimmers < price then
		tell(player, "Not enough Glimmers", `{bundle.name} costs {price}. {EARN.glimmers}`, SOFT)
		return false
	end
	data.glimmers -= price
	for _, piece in bundle.items do
		data.owned[piece] = true
	end
	tell(player, `{bundle.name} is yours`, `All of it, for {price} Glimmers. Wear it from the Satchel.`, GOLD, "banner", "bought")
	return true
end

function Satchel.markSeen(data: Progression.Profile, ids: { any }): boolean
	local changed = false
	for i, id in ids do
		if i > 80 then
			break
		end
		if type(id) == "string" and data.owned[id] and not data.seen[id] then
			data.seen[id] = true
			changed = true
		end
	end
	return changed
end

-- Gives every level reward the player's level has reached and they do not
-- have yet (on load, so nobody misses one, and after each payout).
function Satchel.levelGifts(player: Player, data: Progression.Profile, announce: boolean): boolean
	local changed = false
	for _, c in Cosmetics.levelRewards(levelOf(data)) do
		if not data.owned[c.id] then
			data.owned[c.id] = true
			changed = true
			if announce then
				task.delay(3, function()
					if player.Parent then
						tell(
							player,
							`Level {c.level} gift: {c.name}`,
							`{Cosmetics.kindText(c)}. Find it in your Satchel.`,
							Cosmetics.RARITY_COLOR[c.rarity],
							"banner",
							"gift"
						)
					end
				end)
			end
		end
	end
	return changed
end

return Satchel

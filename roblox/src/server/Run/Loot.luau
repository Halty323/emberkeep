--!nonstrict
-- Personal loot: every climber gets their own drops from each foe, their
-- own pick at every reliquary and their own purchases at the merchant, so
-- nobody steals and nobody waits (design doc, co-op rules).
--
-- Drop rates follow content/drop_tables.json (enemy_common_hard,
-- breakable_small, room_clear).

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Relics = require(Shared.Relics)
local Rng = require(Shared.Rng)

local Party = require(script.Parent.Party)

local Loot = {}

local pickupsEvent = Net.event("Pickups")
local offerEvent = Net.event("Offer")
local notify = Net.event("Notify")

local MAGNET = 5.5
local PRICES = { common = 12, uncommon = 15, rare = 20, mythic = 28 }
local HEART_PRICE = 4

local function coinsFrom(rng, expected: number): number
	local whole = math.floor(expected)
	return whole + (if rng:next() < expected - whole then 1 else 0)
end

function Loot.drop(run, climber, kind: string, position: Vector3, amount: number)
	run.nextPickupId += 1
	local id = run.nextPickupId
	local scatter = Vector3.new(run.rng:float(-2.5, 2.5), 0, run.rng:float(-2.5, 2.5))
	local at = Vector3.new(position.X, run.world.origin.Y + 1.2, position.Z) + scatter
	run.pickups[id] = { id = id, owner = climber, kind = kind, position = at, amount = amount, born = os.clock() }
	pickupsEvent:FireClient(climber.player, { op = "add", id = id, kind = kind, p = at, n = amount })
end

function Loot.foeDrops(run, foe)
	local gilded = run.world.plan.twist == "gilded"
	for _, climber in run.climbersList do
		local coins = coinsFrom(run.rng, foe.def.coins * (1 + climber.stats.coin_bonus) * (if gilded then 2 else 1))
		if coins > 0 then
			Loot.drop(run, climber, "coin", foe.position, coins)
		end
		if run.rng:next() < 0.08 + 0.025 * climber.stats.luck then
			Loot.drop(run, climber, "heart", foe.position, 1)
		end
	end
end

function Loot.roomCleared(run, room)
	for _, climber in run.climbersList do
		if run.rng:next() < 0.4 then
			Loot.drop(run, climber, "heart", room.center, 1)
		end
	end
end

function Loot.breakProp(run, prop, climber)
	if prop.hp <= 0 then
		return
	end
	prop.hp = 0
	run.Spells.fx(run, { t = "burst", p = prop.position, c = Color3.fromHex("a08462"), n = 10 })
	run.Spells.makeNoise(run, prop.position, 1)
	prop.part:Destroy()
	if not climber then
		return
	end
	local coins = coinsFrom(run.rng, 0.45 * (1 + climber.stats.coin_bonus))
	if coins > 0 then
		Loot.drop(run, climber, "coin", prop.position, coins)
	end
	if run.rng:next() < 0.06 then
		Loot.drop(run, climber, "heart", prop.position, 1)
	end
end

function Loot.step(run)
	for id, pickup in run.pickups do
		local climber = pickup.owner
		if not climber.player.Parent then
			run.pickups[id] = nil
			continue
		end
		local root = Party.root(climber)
		if not root or climber.downed then
			continue
		end
		local d = Vector3.new(root.Position.X - pickup.position.X, 0, root.Position.Z - pickup.position.Z).Magnitude
		if d > run.Powers.magnet(climber, MAGNET) or os.clock() - pickup.born < 0.35 then
			continue
		end
		if pickup.kind == "coin" then
			climber.coins += pickup.amount
			run.Powers.onCoin(run, climber)
		elseif pickup.kind == "heart" then
			if climber.hp >= climber.stats.max_hp then
				continue -- hearts wait until you need them
			end
			Party.heal(climber, pickup.amount)
		end
		run.pickups[id] = nil
		Party.publish(climber)
		pickupsEvent:FireClient(climber.player, { op = "take", id = id })
	end
end

local function markTaken(prompt: ProximityPrompt, climber)
	local taken = prompt:GetAttribute("Taken") or ","
	prompt:SetAttribute("Taken", `{taken}{climber.player.UserId},`)
end

-- A relic offer for one climber, the same every time they ask.
function Loot.offerRelics(run, climber, key: string, count: number, boost: number): { string }
	local level = climber.player:GetAttribute("Level") or 1
	local rng = Rng.derive("relic-offer", run.seed, key, climber.player.UserId)
	local owned = {}
	for _, id in climber.relics do
		owned[id] = true
	end
	local pool = {}
	for _, relic in Relics.poolFor(level) do
		if not owned[relic.id] then
			table.insert(pool, relic)
		end
	end
	local picks = {}
	for _ = 1, count do
		local relic = rng:weighted(pool, function(r)
			local w = Relics.RARITY_WEIGHT[r.rarity] or 1
			if r.rarity == "rare" or r.rarity == "mythic" then
				w *= boost
			end
			return w
		end)
		if not relic then
			break
		end
		table.insert(picks, relic.id)
		table.remove(pool, table.find(pool, relic) :: number)
	end
	return picks
end

local function relicCard(id: string)
	local relic = Relics.byId[id]
	return {
		id = id,
		name = relic.name,
		description = relic.description,
		rarity = relic.rarity,
		tag = relic.tag,
		color = Relics.RARITY_COLOR[relic.rarity],
	}
end

local function pedestal(run, position: Vector3, color: Color3, label: string): (Part, ProximityPrompt)
	local stone = Instance.new("Part")
	stone.Name = "Pedestal"
	stone.Anchored = true
	stone.Size = Vector3.new(5, 3.5, 5)
	stone.CFrame = CFrame.new(position + Vector3.new(0, 1.75, 0))
	stone.Color = Color3.fromHex("5b5348")
	stone.Material = Enum.Material.Slate
	stone.Parent = run.world.interact
	local glow = Instance.new("Part")
	glow.Name = "Glow"
	glow.Anchored = true
	glow.CanCollide = false
	glow.CanQuery = false
	glow.Shape = Enum.PartType.Ball
	glow.Size = Vector3.one * 1.8
	glow.CFrame = CFrame.new(position + Vector3.new(0, 5, 0))
	glow.Color = color
	glow.Material = Enum.Material.Neon
	glow.Parent = stone
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 14
	light.Brightness = 1.4
	light.Parent = glow
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = label
	prompt.ObjectText = ""
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 11
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt:SetAttribute("Taken", ",")
	prompt.Parent = stone
	return stone, prompt
end

-- A reliquary: every climber picks one of `count` relics of their own.
function Loot.reliquary(run, position: Vector3, count: number, boost: number, key: string)
	local _, prompt = pedestal(run, position, Color3.fromHex("ffd27a"), "Choose a relic")
	prompt.ObjectText = "Reliquary"
	prompt.Triggered:Connect(function(player)
		local climber = run.climbers[player]
		if not climber or climber.downed then
			return
		end
		if climber.takenHere[key] then
			notify:FireClient(player, { title = "You took your relic here", line = "", color = Color3.fromHex("d8c8a8"), kind = "small" })
			return
		end
		local ids = Loot.offerRelics(run, climber, key, count, boost)
		if #ids == 0 then
			return
		end
		climber.offers = climber.offers or {}
		climber.offers[key] = { ids = ids, prompt = prompt }
		local cards = {}
		for _, id in ids do
			table.insert(cards, relicCard(id))
		end
		offerEvent:FireClient(player, { kind = "relic", key = key, options = cards, title = "Choose a relic" })
	end)
end

-- The merchant's stands: two relics and a heart, each climber buys their own.
function Loot.shop(run, room)
	local rng = Rng.derive("shop", run.seed, run.floorNumber, room.id)
	local spots = {
		room.anchor + Vector3.new(-9, 0, -4),
		room.anchor + Vector3.new(0, 0, -8),
		room.anchor + Vector3.new(9, 0, -4),
	}
	local level = 1
	for _, climber in run.climbersList do
		level = math.max(level, climber.player:GetAttribute("Level") or 1)
	end
	local pool = Relics.poolFor(level)
	local wares = {}
	for _ = 1, 2 do
		local relic = rng:weighted(pool, function(r)
			return if table.find(wares, r.id) then 0 else (Relics.RARITY_WEIGHT[r.rarity] or 1)
		end)
		if relic then
			table.insert(wares, relic.id)
		end
	end
	table.insert(wares, "heart")
	for i, ware in wares do
		local isHeart = ware == "heart"
		local relic = Relics.byId[ware]
		local price = if isHeart then HEART_PRICE else PRICES[relic.rarity]
		local name = if isHeart then "A whole heart" else relic.name
		local color = if isHeart then Color3.fromHex("e86a6a") else Relics.RARITY_COLOR[relic.rarity]
		local stand, prompt = pedestal(run, spots[i], color, `Buy for {price} coins`)
		prompt.ObjectText = name
		local billboard = Instance.new("BillboardGui")
		billboard.Size = UDim2.fromOffset(220, 60)
		billboard.StudsOffset = Vector3.new(0, 7, 0)
		billboard.MaxDistance = 40
		billboard.LightInfluence = 0
		local text = Instance.new("TextLabel")
		text.Size = UDim2.fromScale(1, 1)
		text.BackgroundTransparency = 1
		text.Font = Enum.Font.FredokaOne
		text.TextScaled = true
		text.TextColor3 = color
		text.TextStrokeTransparency = 0.4
		text.Text = `{name}\n{price} coins`
		text.Parent = billboard
		billboard.Parent = stand
		local key = `shop:{room.id}:{i}`
		prompt.Triggered:Connect(function(player)
			local climber = run.climbers[player]
			if not climber or climber.downed then
				return
			end
			if climber.takenHere[key] then
				notify:FireClient(player, { title = "Already bought", line = "", color = Color3.fromHex("d8c8a8"), kind = "small" })
				return
			end
			if isHeart and climber.hp >= climber.stats.max_hp then
				notify:FireClient(player, { title = "Your hearts are full", line = "", color = Color3.fromHex("d8c8a8"), kind = "small" })
				return
			end
			if climber.coins < price then
				notify:FireClient(
					player,
					{ title = "Not enough coins", line = `{price} needed`, color = Color3.fromHex("e0a18b"), kind = "small" }
				)
				return
			end
			climber.coins -= price
			climber.takenHere[key] = true
			markTaken(prompt, climber)
			if isHeart then
				Party.heal(climber, 2)
			else
				run.Director.giveRelic(run, climber, ware)
			end
			Party.publish(climber)
		end)
	end
end

-- A climber's pick from an offer.
function Loot.choose(run, climber, key: string, index: number)
	local offer = climber.offers and climber.offers[key]
	if not offer or climber.takenHere[key] then
		return
	end
	local id = offer.ids[index]
	if not id then
		return
	end
	climber.takenHere[key] = true
	climber.offers[key] = nil
	markTaken(offer.prompt, climber)
	run.Director.giveRelic(run, climber, id)
end

function Loot.clearAll(run)
	for id, pickup in run.pickups do
		pickupsEvent:FireClient(pickup.owner.player, { op = "take", id = id, silent = true })
	end
	run.pickups = {}
end

return Loot

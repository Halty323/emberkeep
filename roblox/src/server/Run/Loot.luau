--!nonstrict
-- Personal loot: every climber gets their own drops from each foe, their
-- own pick at every reliquary and their own purchases at the merchant, so
-- nobody steals and nobody waits (design doc, co-op rules).
--
-- Drop rates come from the drop tables in Shared/Items (content/drop_tables.json).

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Callings = require(Shared.Callings)
local Config = require(Shared.Config)
local Death = require(Shared.Death)
local Gauge = require(Shared.Gauge)
local Items = require(Shared.Items)
local Net = require(Shared.Net)
local Relics = require(Shared.Relics)
local Rng = require(Shared.Rng)

local Above = require(script.Parent.Above)
local Profiles = require(script.Parent.Parent.Profiles)
local Party = require(script.Parent.Party)
local Rules = require(script.Parent.Rules)
local Stages = require(script.Parent.Stages)
local Versions = require(script.Parent.Versions)
local WorldBuilder = require(script.Parent.WorldBuilder)

local Loot = {}

local S = Config.STUDS_PER_METRE

local pickupsEvent = Net.event("Pickups")
local offerEvent = Net.event("Offer")
local notify = Net.event("Notify")

local MAGNET = 5.5
local PRICES = { common = 12, uncommon = 15, rare = 20, mythic = 28 }
local HEART_PRICE = 4

-- The floor where something dropped comes to lie: never in a pit, and
-- never inside a wall or a table.
function Loot.lie(run, at: Vector3): Vector3
	local world = run.world
	local room = world.rooms[WorldBuilder.roomAt(world, at) or ""]
	if room and #room.blocks + #room.pits > 0 and WorldBuilder.blocked(world, room, at, 0.6) then
		return WorldBuilder.clearNear(world, room, at, 1.2)
	end
	return WorldBuilder.onFloor(world, at)
end

-- One pickup for one climber, by its Items.pickups id.
function Loot.place(run, climber, def: string, position: Vector3, spread: number?)
	run.nextPickupId += 1
	local id = run.nextPickupId
	local r = spread or 2.5
	local scatter = Vector3.new(run.rng:float(-r, r), 0, run.rng:float(-r, r))
	local at = Loot.lie(run, position + scatter) + Vector3.new(0, 1.2, 0)
	run.pickups[id] = { id = id, owner = climber, def = def, position = at, born = os.clock() }
	pickupsEvent:FireClient(climber.player, { op = "add", id = id, d = def, p = at })
end

-- The old shorthand: "coin" with an amount, or "heart" in half-hearts.
function Loot.drop(run, climber, kind: string, position: Vector3, amount: number)
	if kind == "coin" then
		for _, d in Items.coins(amount) do
			Loot.place(run, climber, d.def :: string, position)
		end
	elseif kind == "heart" then
		Loot.place(run, climber, if amount >= 2 then "full_heart" else "half_heart", position)
	else
		for _ = 1, amount do
			Loot.place(run, climber, kind, position)
		end
	end
end

local function coinBonus(run, climber): number
	return climber.stats.coin_bonus + (if run.world.plan.twist == "gilded" then 0.6 else 0) + run.rules.coins
end

-- Rolls a table for each climber and scatters what it gives.
function Loot.rollFor(run, climber, tableId: string, position: Vector3, rng, source: string?)
	local drops = Items.roll(tableId, rng or run.rng, climber.stats.luck, coinBonus(run, climber), climber.active, source, climber.woken)
	for _, d in drops do
		if d.def then
			Loot.place(run, climber, d.def, position, if #drops > 1 then 3 else 0.5)
		elseif d.active then
			Loot.heldItem(run, climber, d.active, position + Vector3.new(0, 0, 4))
		end
	end
	return drops
end

function Loot.foeDrops(run, foe)
	for _, climber in run.climbersList do
		Loot.rollFor(run, climber, if foe.boss then "boss" else "enemy_common", foe.position)
	end
end

function Loot.roomCleared(run, room)
	for _, climber in run.climbersList do
		Loot.rollFor(run, climber, "room_clear", room.center)
	end
end

-- One blow against something breakable: a crate is gone at once, a table
-- or a bookcase takes a few.
function Loot.hitProp(run, prop, climber)
	local now = os.clock()
	if prop.hp > 1 then
		if now - (prop.hitAt or 0) > 0.12 then
			prop.hitAt = now
			prop.hp -= 1
			run.Spells.fx(run, { t = "burst", p = prop.position, c = Color3.fromHex("a08462"), n = 4, s = "break_wood" })
		end
	elseif now - (prop.hitAt or 0) > 0.12 then
		Loot.breakProp(run, prop, climber)
	end
end

local KEG_WAIT = 0.55
local KEG_REACH = 3.4 * S
local KEG_DAMAGE = 34

-- A powder keg: a ring on the floor, a beat to get away, and everything
-- near it feels it.
local function goOff(run, prop, climber)
	local at = Vector3.new(prop.position.X, WorldBuilder.groundAt(run.world, prop.position), prop.position.Z)
	run.Spells.fx(run, { t = "warn", p = at, r = KEG_REACH, d = KEG_WAIT, c = Color3.fromHex("ff8a3a") })
	table.insert(run.lobs, {
		at = at,
		time = KEG_WAIT,
		always = true,
		land = function()
			run.Spells.fx(run, { t = "burst", p = at + Vector3.new(0, 2, 0), c = Color3.fromHex("ffb070"), n = 22, s = "blast" })
			run.Spells.fx(run, { t = "ring", p = at + Vector3.new(0, 1, 0), r = KEG_REACH, c = Color3.fromHex("ff8a3a") })
			run.Spells.fx(run, { t = "shake", m = 0.4, p = at })
			run.Spells.makeNoise(run, at, 2.5)
			for _, foe in table.clone(run.foes) do
				if foe.alive and run.Foes.dist2(foe.position, at) < KEG_REACH + foe.radius then
					local away = Vector3.new(foe.position.X - at.X, 0, foe.position.Z - at.Z)
					run.Foes.damage(run, foe, KEG_DAMAGE * (1 + 0.35 * (run.depth - 1)), {
						owner = climber,
						cause = "blast",
						dir = if away.Magnitude > 0.1 then away.Unit else Vector3.new(1, 0, 0),
						knockback = 3,
					})
				end
			end
			run.Foes.hurtNear(run, at, KEG_REACH, "A powder keg")
			local room = run.world.rooms[prop.room]
			for _, other in if room then table.clone(room.props) else {} do
				if other.hp > 0 and WorldBuilder.propWithin(run.world, other, at, KEG_REACH * 0.8) then
					Loot.breakProp(run, other, climber)
				end
			end
		end,
	})
end

function Loot.breakProp(run, prop, climber)
	if prop.hp <= 0 then
		return
	end
	prop.hp = 0
	WorldBuilder.propGone(run.world, prop)
	run.Spells.fx(run, {
		t = "burst",
		p = prop.position,
		c = Color3.fromHex("a08462"),
		n = 10,
		s = "break_wood",
	})
	run.Spells.makeNoise(run, prop.position, 1)
	prop.part:Destroy()
	if prop.kind == "powder" then
		goOff(run, prop, climber)
	end
	if prop.kind == "sparks" then
		Versions.shelfBroken(run, prop)
	elseif prop.kind == "case" then
		Above.topple(run, prop, climber)
	elseif prop.kind == "flat" then
		Stages.topple(run, prop, climber)
	end
	if prop.loot == false then
		return -- a table is only a table
	end
	-- Broken for everyone; each climber gets their own drops from it.
	for _, c in run.climbersList do
		local rng = Rng.derive("prop", run.seed, run.floorNumber, prop.id, c.player.UserId)
		Loot.rollFor(run, c, "breakable_small", prop.position, rng)
	end
	if climber then
		climber.summary.props = (climber.summary.props or 0) + 1
	end
end

-- Whether a pickup would help right now (pickup_rules.gd): hearts wait
-- until you are hurt, supplies until you are under their cap, batteries
-- until your held item is recharging.
function Loot.canCollect(climber, def: string): boolean
	local pickup = Items.pickups[def]
	if not pickup then
		return false
	end
	local cap = pickup.cap or 99
	local kind = pickup.kind
	if kind == "coin" then
		return true
	elseif kind == "heal" then
		-- With a Blood Orange a full heart is not wasted either.
		return climber.hp < climber.stats.max_hp or ((climber.stats.squeeze or 0) > 0 and (climber.squeezed or 0) < Rules.SQUEEZE)
	elseif kind == "ward" then
		return climber.wards < cap
	elseif kind == "key" then
		return climber.keys < cap
	elseif kind == "bomb" then
		return climber.bombs < cap
	elseif kind == "battery" or kind == "battery_full" then
		return climber.active ~= nil and climber.activeWait > 0
	end
	return false
end

function Loot.apply(run, climber, def: string)
	local pickup = Items.pickups[def]
	local cap = pickup.cap or 99
	local kind = pickup.kind
	Rules.onPickup(climber)
	if kind == "coin" then
		climber.coins += pickup.value
		run.Powers.onCoin(run, climber)
	elseif kind == "heal" then
		Party.heal(climber, pickup.value)
	elseif kind == "ward" then
		climber.wards = math.min(cap, climber.wards + pickup.value)
	elseif kind == "key" then
		climber.keys = math.min(cap, climber.keys + pickup.value)
	elseif kind == "bomb" then
		climber.bombs = math.min(cap, climber.bombs + pickup.value)
	elseif kind == "battery" then
		climber.activeWait = math.max(0, climber.activeWait - pickup.value)
	elseif kind == "battery_full" then
		climber.activeWait = 0
	end
	if kind ~= "coin" and kind ~= "heal" then
		notify:FireClient(climber.player, { title = pickup.name, line = "", color = pickup.color, kind = "small" })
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
		if not Loot.canCollect(climber, pickup.def) then
			continue -- it waits until it can help
		end
		Loot.apply(run, climber, pickup.def)
		run.pickups[id] = nil
		Party.publish(climber)
		pickupsEvent:FireClient(climber.player, { op = "take", id = id })
	end
end

local function markTaken(prompt: ProximityPrompt, climber)
	local taken = prompt:GetAttribute("Taken") or ","
	prompt:SetAttribute("Taken", `{taken}{climber.player.UserId},`)
end

-- How likely a relic is to turn up. Those that cut both ways come a little
-- oftener than their rarity says: they are the ones worth a thought.
function Loot.weight(relic): number
	return (Relics.RARITY_WEIGHT[relic.rarity] or 1) * (if relic.both then Relics.BOTH_WEIGHT else 1)
end

-- `list` without the relics that only add to a number, once `picks` has
-- one: a choice holds at most one of those.
local function varied(list, picks: { string })
	local plain = false
	for _, id in picks do
		plain = plain or Relics.byId[id].simple == true
	end
	if not plain then
		return list
	end
	local out = {}
	for _, relic in list do
		if not relic.simple then
			table.insert(out, relic)
		end
	end
	return if #out > 0 then out else list
end

-- A relic offer for one climber, the same every time they ask.
-- `sure` are relics that must be among them, if they can still be had.
function Loot.offerRelics(run, climber, key: string, count: number, boost: number, sure: { string }?, but: { string }?): { string }
	local level = climber.player:GetAttribute("Level") or 1
	local rng = Rng.derive("relic-offer", run.seed, key, climber.player.UserId)
	local owned = {}
	for _, id in climber.relics do
		owned[id] = true
	end
	for _, id in but or {} do
		owned[id] = true -- on the table already
	end
	local pool = {}
	-- A Root's relics join once the climber's tree holds one of its notables.
	local roots = if climber.tree then climber.tree.roots else nil
	for _, relic in Relics.poolFor(level, roots, climber.woken) do
		if not owned[relic.id] then
			table.insert(pool, relic)
		end
	end
	-- Attunement (Ember Tree): an element's relics turn up 25% more often,
	-- except on a seeded tower, where everyone must see the same rolls.
	local attuned: { [string]: boolean } = {}
	if not run.mode.seeded and climber.tree then
		for element in climber.tree.attune do
			local entry = Relics.resonance[element]
			for _, id in (entry and entry.relics) or {} do
				attuned[id] = true
			end
		end
	end
	local picks = {}
	for _, relic in table.clone(pool) do
		if sure and table.find(sure, relic.id) and #picks < count then
			table.insert(picks, relic.id)
			table.remove(pool, table.find(pool, relic) :: number)
		end
	end
	for _ = #picks + 1, count do
		local relic = rng:weighted(varied(pool, picks), function(r)
			local w = Loot.weight(r)
			if r.rarity == "rare" or r.rarity == "mythic" then
				w *= boost
			end
			if attuned[r.id] then
				w *= 1.25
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

-- What a relic does to the book this climber holds, for its card: words,
-- and whether they are good news (1), bad (-1) or some of both (0).
function Loot.gauge(climber, id: string): (string?, number?)
	return Gauge.line(climber.book, id, {
		relics = Party.live(climber),
		extra = climber.extra,
		curses = Death.statChanges(climber.curses),
		coins = climber.coins,
		hp = climber.hp,
	})
end

local function relicCard(climber, id: string)
	local relic = Relics.byId[id]
	local says, good = Loot.gauge(climber, id)
	return {
		id = id,
		name = relic.name,
		description = relic.description,
		rarity = relic.rarity,
		tag = relic.tag,
		color = Relics.RARITY_COLOR[relic.rarity],
		says = says,
		good = good,
	}
end

-- What a face-down card tells: nothing.
local FACE_DOWN = {
	id = "face_down",
	name = "Face down",
	description = "It could be anything. Rare ones like to hide.",
	rarity = "unknown",
	tag = "THE GAMBLE",
	color = Callings.byId.gambler.color,
	take = "Turn it over",
}

-- Lays relics out for one climber to pick from, the same ones each time
-- the same key is asked for. Returns false if there are none left to offer.
function Loot.offer(
	run,
	climber,
	key: string,
	count: number,
	boost: number,
	title: string,
	prompt: ProximityPrompt?,
	sure: { string }?
): boolean
	-- Treasure Sense (Ember Tree): one more relic to choose from.
	local extra = if climber.tree and climber.tree.flags.treasure_sense then 1 else 0
	local ids = Loot.offerRelics(run, climber, key, count + extra, boost, sure)
	if #ids == 0 then
		return false
	end
	climber.offers = climber.offers or {}
	climber.offers[key] = { ids = ids, prompt = prompt }
	-- A Gambler has one more, face down: the same one each time they look.
	local down = if run.Called.is(climber, "gambler")
		then Loot.offerRelics(run, climber, `{key}:down`, 1, boost * run.Called.DOWN_BOOST, nil, ids)[1]
		else nil
	if down then
		table.insert(ids, down)
	end
	local cards = {}
	for _, id in ids do
		table.insert(cards, if id == down then FACE_DOWN else relicCard(climber, id))
	end
	offerEvent:FireClient(climber.player, { kind = "relic", key = key, options = cards, title = title })
	return true
end

-- Three Great Relics: out of those this climber's deeds have opened, or on
-- a seeded tower the same three of all twelve for everyone.
function Loot.offerGreats(run, climber, key: string): { string }
	local done = nil
	local rng
	if run.mode.seeded then
		rng = Rng.derive("great", run.seed, key)
	else
		rng = Rng.derive("great", run.seed, key, climber.player.UserId)
		if not run.mode.practice then
			local data = Profiles.get(climber.player, 0)
			done = if data then data.deeds.done else {}
		end
	end
	local pool = Relics.openGreats(done)
	local out = {}
	while #out < 3 and #pool > 0 do
		table.insert(out, table.remove(pool, rng:int(1, #pool)).id)
	end
	return out
end

local GIFT_COLOR = Color3.fromHex("cdb6ef")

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
function Loot.reliquary(run, position: Vector3, count: number, boost: number, key: string, sure: { string }?)
	local _, prompt = pedestal(run, position, Color3.fromHex("ffd27a"), "Choose a relic")
	prompt.ObjectText = "Reliquary"
	prompt.Triggered:Connect(function(player)
		local climber = run.climbers[player]
		if not climber or climber.downed then
			return
		end
		-- The Training Yard's shelf refills: a fresh three every time.
		local offerKey = key
		if run.mode.practice then
			climber.shelfUses = (climber.shelfUses or 0) + 1
			offerKey = `{key}:{climber.shelfUses}`
		elseif climber.takenHere[key] then
			notify:FireClient(player, { title = "You took your relic here", line = "", color = Color3.fromHex("d8c8a8"), kind = "small" })
			return
		end
		Loot.offer(run, climber, offerKey, count, boost, "Choose a relic", prompt, sure)
	end)
end

-- Relics for one climber alone, on a stone of their own.
function Loot.gift(run, climber, position: Vector3, count: number, boost: number, key: string, title: string)
	local index = table.find(run.climbersList, climber) or 1
	local at = Loot.lie(run, position + Vector3.new(0, 0, (index - 1) * 6))
	local _, prompt = pedestal(run, at, GIFT_COLOR, "Choose a relic")
	prompt.ObjectText = title
	prompt:SetAttribute("Owner", climber.player.UserId)
	prompt.Triggered:Connect(function(player)
		if player == climber.player and not climber.downed and not climber.takenHere[key] then
			Loot.offer(run, climber, key, count, boost, title, prompt)
		end
	end)
	Loot.offer(run, climber, key, count, boost, title, prompt)
end

-- After a boss: a Great Relic for whoever carries none.
function Loot.greatStand(run, position: Vector3, key: string)
	local stone, prompt = pedestal(run, position, Relics.RARITY_COLOR.great, "Choose a Great Relic")
	stone.Name = "GreatPedestal"
	stone.Color = Color3.fromHex("6a5a3c")
	prompt.ObjectText = "It changes how you play"
	prompt.Triggered:Connect(function(player)
		local climber = run.climbers[player]
		if not climber or climber.downed then
			return
		end
		local offerKey = key
		if run.mode.practice then
			climber.shelfUses = (climber.shelfUses or 0) + 1
			offerKey = `{key}:{climber.shelfUses}`
		elseif Relics.greatOf(climber.relics) then
			notify:FireClient(player, {
				title = "You carry a Great Relic already",
				line = "One is all a climber can hold.",
				color = Relics.RARITY_COLOR.great,
				kind = "small",
			})
			return
		end
		climber.offers = climber.offers or {}
		local ids = Loot.offerGreats(run, climber, offerKey)
		climber.offers[offerKey] = { ids = ids, prompt = prompt }
		local cards = {}
		for _, id in ids do
			table.insert(cards, relicCard(climber, id))
		end
		offerEvent:FireClient(player, {
			kind = "relic",
			key = offerKey,
			options = cards,
			title = "Choose a Great Relic",
			line = "You can carry only one. It changes how you play from here on.",
		})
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
		local relic = rng:weighted(varied(pool, wares), function(r)
			return if table.find(wares, r.id) then 0 else Loot.weight(r)
		end)
		if relic then
			table.insert(wares, relic.id)
		end
	end
	table.insert(wares, "heart")
	for i, ware in wares do
		local isHeart = ware == "heart"
		local relic = Relics.byId[ware]
		local price = math.floor((if isHeart then HEART_PRICE else PRICES[relic.rarity]) * (run.heatPrices or 1) + 0.5)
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
		text.TextStrokeColor3 = Color3.fromHex("0c0f0d")
		text.TextStrokeTransparency = 0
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
			-- The Haggler (Ember Tree) pays 10% less; the Merchant's Ledger less again.
			local scale = (if climber.tree and climber.tree.flags.haggler then 0.9 else 1)
				* (1 - math.min(0.6, climber.stats.discount or 0))
				* Rules.prices(climber)
			local cost = math.max(1, math.floor(price * scale + 0.5))
			if climber.coins < cost then
				notify:FireClient(
					player,
					{ title = "Not enough coins", line = `{cost} needed`, color = Color3.fromHex("e0a18b"), kind = "small" }
				)
				return
			end
			climber.coins -= cost
			climber.boughtOn = climber.boughtOn or {}
			climber.boughtOn[run.floorNumber] = true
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
	if not offer or not offer.ids or climber.takenHere[key] then
		return
	end
	local id = offer.ids[index]
	if not id then
		return
	end
	if Relics.byId[id].rarity == "great" and Relics.greatOf(climber.relics) then
		if not run.mode.practice then
			return
		end
		run.Greats.makeRoom(run, climber)
	end
	climber.takenHere[key] = true
	climber.offers[key] = nil
	if offer.prompt and not run.mode.practice then
		markTaken(offer.prompt, climber)
	end
	run.Director.giveRelic(run, climber, id)
end

-- Held items ----------------------------------------------------------------

local function itemModel(run, def, position: Vector3, owner): (BasePart, ProximityPrompt)
	local jar = Instance.new("Part")
	jar.Name = "HeldItem"
	jar.Anchored = true
	jar.CanCollide = false
	jar.Shape = Enum.PartType.Ball
	jar.Size = Vector3.one * 2.2
	jar.Material = Enum.Material.Neon
	jar.Color = def.color
	jar.CFrame = CFrame.new(Loot.lie(run, position) + Vector3.new(0, 3, 0))
	jar:SetAttribute("Owner", owner.player.UserId)
	jar:SetAttribute("Bob", true)
	local light = Instance.new("PointLight")
	light.Color = def.color
	light.Range = 10
	light.Brightness = 1.2
	light.Parent = jar
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = if owner.active then "Swap for" else "Take"
	prompt.ObjectText = def.name
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt:SetAttribute("Owner", owner.player.UserId)
	prompt.Parent = jar
	jar.Parent = run.world.interact
	return jar, prompt
end

-- A held item lying on the floor for one climber. Taking it swaps it with
-- the one in hand, which is set down where they stand with its timer kept.
function Loot.heldItem(run, climber, id: string, position: Vector3, wait: number?)
	local def = Items.activeById[id]
	if not def then
		return
	end
	run.items = run.items or {}
	local record = { id = id, owner = climber, wait = wait or 0 }
	local jar, prompt = itemModel(run, def, position, climber)
	record.part = jar
	table.insert(run.items, record)
	prompt.Triggered:Connect(function(player)
		if player ~= climber.player or climber.downed or not jar.Parent then
			return
		end
		local index = table.find(run.items, record)
		if index then
			table.remove(run.items, index)
		end
		jar:Destroy()
		local previous, previousWait = climber.active, climber.activeWait
		climber.active = id
		climber.activeWait = record.wait
		if previous then
			local root = Party.root(climber)
			Loot.heldItem(run, climber, previous, if root then root.Position else position, previousWait)
		end
		Party.publish(climber)
		notify:FireClient(player, { title = def.name, line = def.description, color = def.color, kind = "item" })
	end)
end

-- Chests ----------------------------------------------------------------------

-- A chest each climber opens for themselves: a locked one costs a key.
function Loot.chest(run, room, spec, position: Vector3)
	local toward = Vector3.new(room.center.X - position.X, 0, room.center.Z - position.Z)
	local front = if toward.Magnitude > 1 then toward.Unit else Vector3.new(0, 0, 1)
	local body = Instance.new("Part")
	body.Name = "Chest"
	body.Anchored = true
	body.Size = Vector3.new(5, 3, 3.4)
	body.CFrame = CFrame.lookAt(position + Vector3.new(0, 1.5, 0), position + Vector3.new(0, 1.5, 0) + front)
	body.Color = if spec.locked then Color3.fromHex("6b4a2a") else Color3.fromHex("8a6a3a")
	body.Material = Enum.Material.WoodPlanks
	local lid = Instance.new("Part")
	lid.Name = "Lid"
	lid.Anchored = true
	lid.CanCollide = false
	lid.Size = Vector3.new(5.2, 1.1, 3.6)
	lid.CFrame = body.CFrame * CFrame.new(0, 2, 0)
	lid.Color = body.Color:Lerp(Color3.new(0, 0, 0), 0.15)
	lid.Material = Enum.Material.WoodPlanks
	lid.Parent = body
	for _, x in { -1.9, 1.9 } do
		local band = Instance.new("Part")
		band.Name = "Band"
		band.Anchored = true
		band.CanCollide = false
		band.Size = Vector3.new(0.4, 4.2, 3.7)
		band.CFrame = body.CFrame * CFrame.new(x, 0.55, 0)
		band.Color = Color3.fromHex("c9a45a")
		band.Material = Enum.Material.Metal
		band.Parent = body
	end
	if spec.locked then
		local lock = Instance.new("Part")
		lock.Name = "Lock"
		lock.Anchored = true
		lock.CanCollide = false
		lock.Size = Vector3.new(0.9, 1.1, 0.4)
		lock.CFrame = body.CFrame * CFrame.new(0, 1.2, -1.8)
		lock.Color = Color3.fromHex("e3c27a")
		lock.Material = Enum.Material.Metal
		lock.Parent = body
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = if spec.locked then "Unlock (1 key)" else "Open"
	prompt.ObjectText = if spec.locked then "Locked chest" else "Chest"
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt:SetAttribute("Taken", ",")
	prompt.Parent = body
	body.Parent = run.world.interact
	local key = `chest:{run.floorNumber}:{spec.id}`
	prompt.Triggered:Connect(function(player)
		local climber = run.climbers[player]
		if not climber or climber.downed or climber.takenHere[key] then
			return
		end
		if spec.locked and climber.keys < 1 then
			notify:FireClient(player, {
				title = "This chest needs a key",
				line = "Keys drop from foes, crates and bosses.",
				color = Color3.fromHex("e8c39a"),
				kind = "small",
			})
			return
		end
		if spec.locked then
			climber.keys -= 1
		end
		climber.takenHere[key] = true
		markTaken(prompt, climber)
		run.Spells.fx(run, { t = "burst", p = position + Vector3.new(0, 3, 0), c = Color3.fromHex("ffd27a"), n = 14 })
		local rng = Rng.derive("loot", run.seed, run.floorNumber, spec.id, player.UserId)
		Loot.rollFor(run, climber, spec.table, position + front * 4, rng, "chest")
		climber.summary.chests = (climber.summary.chests or 0) + 1
		Party.publish(climber)
	end)
end

function Loot.clearAll(run)
	run.items = {}
	for id, pickup in run.pickups do
		pickupsEvent:FireClient(pickup.owner.player, { op = "take", id = id, silent = true })
	end
	run.pickups = {}
end

return Loot

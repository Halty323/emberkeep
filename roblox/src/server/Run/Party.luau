--!strict
-- Each climber's run state: hearts, relics, spellbook, coins, kindle,
-- sparks, dash, and being downed. Everything here is personal: in co-op each
-- player keeps their own relics, book, coins and loot.
--
-- The HUD reads these numbers from attributes on the Player.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Death = require(Shared.Death)
local Forge = require(Shared.Forge)
local Relics = require(Shared.Relics)
local Stats = require(Shared.Stats)
local Tree = require(Shared.Tree)
local Net = require(Shared.Net)
local Woven = require(Shared.Woven)

export type Summary = {
	kills: number,
	reactions: number,
	crossReactions: number,
	relights: number,
	newDiscoveries: { string },
}

export type Climber = {
	player: Player,
	hp: number,
	relics: { string },
	stats: Stats.Stats,
	book: Forge.Book?,
	coins: number,
	kindleHeat: number,
	kindleQuiet: number,
	sparks: number,
	nextCastAt: number,
	dashReadyAt: number,
	dashUntil: number,
	graceUntil: number,
	downed: boolean,
	rekindle: number,
	shieldLeft: number,
	killHasteUntil: number,
	casts: number,
	spiral: number,
	elements: { string },
	pairings: { [string]: boolean },
	summary: Summary,
	takenHere: { [string]: boolean }, -- reliquaries and stands already used
	footing: number?, -- how much the floor underfoot drags (1 is none)
	spectating: boolean?,
	kindleCooling: number?, -- a draughty floor cools kindle faster
	pace: number?, -- the climb's twists make everyone quicker or slower
	lastHarm: string?,
	keys: number,
	bombs: number,
	wards: number, -- kept between rooms, spent after relic shields
	active: string?, -- the held item
	activeWait: number, -- seconds until it is ready
	kettleUntil: number,
	shelterUntil: number,
}

local Party = {}

local notify = Net.event("Notify")

function Party.new(player: Player): Climber
	local climber: Climber = {
		player = player,
		hp = Config.START_HALF_HEARTS,
		relics = {},
		stats = Stats.fromRelics({}),
		book = nil,
		coins = Config.START_COINS,
		kindleHeat = 0,
		kindleQuiet = 0,
		sparks = 0,
		nextCastAt = 0,
		dashReadyAt = 0,
		dashUntil = 0,
		graceUntil = 0,
		downed = false,
		rekindle = 0,
		shieldLeft = 0,
		killHasteUntil = 0,
		casts = 0,
		spiral = 0,
		elements = {},
		pairings = {},
		summary = { kills = 0, reactions = 0, crossReactions = 0, relights = 0, newDiscoveries = {} },
		takenHere = {},
		keys = 0,
		bombs = Config.START_BOMBS,
		wards = 0,
		active = nil,
		activeWait = 0,
		kettleUntil = 0,
		shelterUntil = 0,
	}
	Party.rebuild(climber)
	return climber
end

function Party.root(climber: Climber): BasePart?
	local character = climber.player.Character
	if not character then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

function Party.humanoid(climber: Climber): Humanoid?
	local character = climber.player.Character
	return if character then character:FindFirstChildOfClass("Humanoid") else nil
end

function Party.kindleLevel(climber: Climber): number
	local level = 0
	for _, step in Config.KINDLE_STEPS do
		if climber.kindleHeat >= step then
			level += 1
		end
	end
	return level
end

function Party.kindleDamage(climber: Climber): number
	return Config.KINDLE_DAMAGE[Party.kindleLevel(climber) + 1]
end

-- Publishes the numbers the HUD shows.
function Party.publish(climber: Climber)
	local p = climber.player
	p:SetAttribute("InRun", true)
	p:SetAttribute("HP", climber.hp)
	p:SetAttribute("MaxHP", climber.stats.max_hp)
	p:SetAttribute("Coins", climber.coins)
	p:SetAttribute("Kindle", Party.kindleLevel(climber))
	p:SetAttribute("Sparks", climber.sparks)
	p:SetAttribute("Downed", climber.downed)
	p:SetAttribute("Rekindle", climber.rekindle)
	p:SetAttribute("Shield", climber.shieldLeft)
	p:SetAttribute("Relics", table.concat(climber.relics, ","))
	local book = climber.book
	p:SetAttribute("Book", if book then book.id else "")
	p:SetAttribute("BookName", if book then book.name else "")
	p:SetAttribute("BookColor", if book then book.color else Color3.new(1, 1, 1))
	p:SetAttribute("BookElement", if book then book.element else "")
	p:SetAttribute("BookCooldown", if book then Party.cooldown(climber) else 0.3)
	p:SetAttribute("DashCooldown", Party.dashCooldown(climber))
	p:SetAttribute("Keys", climber.keys)
	p:SetAttribute("Bombs", climber.bombs)
	p:SetAttribute("Wards", climber.wards)
	p:SetAttribute("Active", climber.active or "")
	p:SetAttribute("ActiveWait", math.ceil(climber.activeWait))
	local curses = {}
	for _, curse in (climber :: any).curses or {} do
		table.insert(curses, `{Death.curseName(curse)}: {Death.curseText(curse)}`)
	end
	p:SetAttribute("Curses", table.concat(curses, "\n"))
end

function Party.cooldown(climber: Climber): number
	local book = climber.book
	if not book then
		return 0.3
	end
	local now = os.clock()
	local rate = climber.stats.rate
	if climber.killHasteUntil > now then
		rate += 0.25 + climber.stats.kill_haste
	end
	if ((climber :: any).frenzyUntil or 0) > now then
		rate *= 2
	end
	if climber.kettleUntil > now then
		rate *= 1.3 -- the Copper Kettle's boil
	end
	-- A building rhythm: slow at first, faster the longer you cast.
	return book.cooldown * ((climber :: any).beatPace or 1) / rate
end

function Party.dashCooldown(climber: Climber): number
	return Config.DASH_COOLDOWN / (1 + climber.stats.dash_cd)
end

-- Recomputes stats from relics and applies walk speed.
function Party.rebuild(climber: Climber)
	local oldMax = climber.stats.max_hp
	-- The Ember Tree's layer: its book-element nodes follow the book carried,
	-- and Kinship or Lone Flame nodes follow the party's size.
	local c0 = climber :: any
	local effects = Tree.effects(c0.treeSet or {}, if climber.book then climber.book.element else "", c0.partySize or 1)
	c0.tree = effects
	climber.stats = Stats.fromRelics(climber.relics, Death.statChanges(c0.curses), effects.stats)
	if climber.stats.max_hp > oldMax then
		climber.hp = math.min(climber.stats.max_hp, climber.hp + climber.stats.max_hp - oldMax)
	end
	climber.hp = math.min(climber.hp, climber.stats.max_hp)
	climber.elements = if climber.book then Stats.elementsOf(climber.book.element, climber.relics) else {}
	climber.pairings = Relics.pairingsOf(climber.relics)
	-- Resonance: relics that sing with the spellbook's element.
	local c = climber :: any
	c.resonance = if climber.book then Relics.resonanceOf(climber.book.element, climber.relics) else 0
	if climber.book and climber.book.element == "tide" and c.resonance > 0 then
		climber.stats.undertow = 0.12 * c.resonance
	end
	climber.player:SetAttribute("Orbitals", math.min(8, math.floor(climber.stats.orbitals)))
	local humanoid = Party.humanoid(climber)
	if humanoid then
		local footing = climber.footing or 1
		humanoid.WalkSpeed = if climber.downed
			then Config.WALK_SPEED * 0.8
			else Config.WALK_SPEED * climber.stats.speed * footing * (climber.pace or 1)
	end
	Party.publish(climber)
end

function Party.setBook(climber: Climber, book: Forge.Book)
	climber.book = book
	local c = climber :: any
	c.held = 0
	c.beatPace = if book.lines then Woven.build(book.lines.rhythm, 0) else 1
	Party.rebuild(climber)
end

-- Adds a relic; returns any pairing it completes.
function Party.giveRelic(climber: Climber, id: string): { string }
	local before = table.clone(climber.pairings)
	table.insert(climber.relics, id)
	Party.rebuild(climber)
	local completed = {}
	for pairingId in climber.pairings do
		if not before[pairingId] then
			table.insert(completed, pairingId)
		end
	end
	local relic = Relics.byId[id]
	if relic then
		notify:FireClient(
			climber.player,
			{ title = relic.name, line = relic.description, color = (Relics.RARITY_COLOR :: any)[relic.rarity], kind = "relic" }
		)
	end
	for _, pairingId in completed do
		for _, pairing in Relics.pairings do
			if pairing.id == pairingId then
				task.delay(1.2, function()
					notify:FireClient(climber.player, {
						title = `Pairing: {pairing.name}`,
						line = pairing.description,
						color = Color3.fromHex("ffd27a"),
						kind = "pairing",
					})
				end)
			end
		end
	end
	return completed
end

function Party.heal(climber: Climber, halfHearts: number)
	if climber.downed then
		return
	end
	climber.hp = math.min(climber.stats.max_hp, climber.hp + halfHearts)
	Party.publish(climber)
	Party.onHeal(climber, halfHearts)
end

-- What else healing does (Gifts: Shared Bread).
Party.onHeal = function(_climber: Climber, _halfHearts: number) end

-- A quick kill feeds the flame.
function Party.stoke(climber: Climber)
	-- Bellows stokes it twice as hot.
	climber.kindleHeat = math.min(climber.kindleHeat + 1 + (climber.stats.stoke or 0), Config.KINDLE_MAX)
	climber.kindleQuiet = 0
	Party.publish(climber)
end

-- One hit gutters it back to nothing.
function Party.gutter(climber: Climber)
	climber.kindleHeat = 0
	Party.publish(climber)
end

-- Damage in half-hearts. Returns true if it landed.
-- `onFall`, when given, may catch a fall (a trial of Death's): it returns
-- true and the climber is not downed.
function Party.hurt(climber: Climber, amount: number, now: number, onDowned: (Climber) -> (), onFall: ((Climber) -> boolean)?): boolean
	if climber.downed or now < climber.graceUntil or now < climber.dashUntil or os.clock() < climber.shelterUntil then
		return false
	end
	-- Relic shields refresh each fight and go first; wards are kept until spent.
	if climber.shieldLeft > 0 or climber.wards > 0 then
		if climber.shieldLeft > 0 then
			climber.shieldLeft -= 1
		else
			climber.wards -= 1
		end
		climber.graceUntil = now + Config.HURT_GRACE * 0.6
		notify:FireClient(climber.player, { title = "Blocked", line = "", color = Color3.fromHex("ffe0a0"), kind = "small" })
		Party.publish(climber)
		return false
	end
	climber.hp = math.max(0, climber.hp - amount)
	climber.graceUntil = now + Config.HURT_GRACE
	Party.gutter(climber)
	if climber.hp <= 0 and onFall and onFall(climber) then
		Party.publish(climber)
		return true
	end
	if climber.hp <= 0 then
		climber.downed = true
		climber.rekindle = 0
		Party.rebuild(climber)
		onDowned(climber)
	end
	Party.publish(climber)
	return true
end

function Party.revive(climber: Climber)
	climber.downed = false
	climber.rekindle = 0
	climber.hp = math.min(climber.stats.max_hp, 2)
	climber.graceUntil = os.clock() + 2
	Party.rebuild(climber)
end

-- Each fight restores the shields relics grant.
function Party.newRoom(climber: Climber)
	climber.shieldLeft = math.floor(climber.stats.shield)
	Party.publish(climber)
end

-- How far the glow a climber carries reaches: brighter as kindle rises.
function Party.lightRadius(climber: Climber): number
	return (3.2 + 0.6 * Party.kindleLevel(climber)) * Config.STUDS_PER_METRE
end

function Party.tick(climber: Climber, dt: number)
	climber.kindleQuiet += dt
	if climber.kindleQuiet > Config.KINDLE_FADE_AFTER and climber.kindleHeat > 0 then
		local before = Party.kindleLevel(climber)
		climber.kindleHeat = math.max(0, climber.kindleHeat - dt * (climber.kindleCooling or 1))
		if Party.kindleLevel(climber) ~= before then
			Party.publish(climber)
		end
	end
	-- A downed climber is a faint wisp.
	local character = climber.player.Character
	if character then
		local want = if climber.downed then 0.65 else 0
		for _, d in character:GetDescendants() do
			if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" and d.Transparency ~= want and d.Transparency < 0.95 then
				d.Transparency = want
			end
		end
	end
end

function Party.clear(player: Player)
	for _, name in
		{
			"InRun",
			"HP",
			"MaxHP",
			"Coins",
			"Kindle",
			"Sparks",
			"Downed",
			"Rekindle",
			"Shield",
			"Relics",
			"Book",
			"BookName",
			"BookColor",
			"BookElement",
			"BookCooldown",
			"DashCooldown",
			"Orbitals",
			"Keys",
			"Bombs",
			"Wards",
			"Active",
			"ActiveWait",
			"Curses",
			"TrialLine",
			"Pins",
		}
	do
		player:SetAttribute(name, nil)
	end
end

return Party

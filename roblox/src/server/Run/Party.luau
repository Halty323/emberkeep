--!strict
-- Each climber's run state: hearts, relics, spellbook, coins, kindle,
-- sparks, dash, and being downed. Everything here is personal: in co-op each
-- player keeps their own relics, book, coins and loot.
--
-- The HUD reads these numbers from attributes on the Player.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Callings = require(Shared.Callings)
local Config = require(Shared.Config)
local Dashes = require(Shared.Dashes)
local Death = require(Shared.Death)
local Folk = require(Shared.Folk)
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
	dashes: Dashes.Dashes,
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

Party.BUBBLED = 0.12 -- how fast anyone goes in a Glassblower's bubble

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
		dashes = Dashes.new(),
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
	local c = climber :: any
	local cracked = {}
	for id in c.cracked or {} do
		table.insert(cracked, id)
	end
	p:SetAttribute("Cracked", table.concat(cracked, ","))
	p:SetAttribute("SecondBook", if c.second then c.second.name else nil)
	p:SetAttribute("Charge", if (climber.stats.charged_wick or 0) > 0 then c.charge or 0 else nil)
	p:SetAttribute("DashCharges", Party.dashCount(climber))
	p:SetAttribute("DashReach", Party.dashReach(climber))
	p:SetAttribute("Jumps", if (climber.stats.storm_kite or 0) > 0 then 2 else 1)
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
	local tuned = {}
	for id in c.tuned or {} do
		table.insert(tuned, id)
	end
	p:SetAttribute("Tuned", table.concat(tuned, ","))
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
	if Party.rushed(climber) then
		rate *= Party.RUSH
	end
	-- Two books take turns, so the wait is what lies between theirs.
	local second = (climber :: any).second
	local wait = if second then (book.cooldown + second.cooldown) / 2 else book.cooldown
	-- A building rhythm: slow at first, faster the longer you cast.
	return wait * ((climber :: any).beatPace or 1) / rate
end

-- Sugar Rush: quicker hands and feet for a while after a pickup.
Party.RUSH = 1.33
function Party.rushed(climber: Climber): boolean
	return ((climber :: any).rushUntil or 0) > os.clock()
end

-- Toll Shoes: no rest at all while there are coins to pay with.
Party.TOLL_REST = 0.25
function Party.dashCooldown(climber: Climber): number
	if (climber.stats.toll or 0) > 0 and climber.coins >= 1 then
		return Party.TOLL_REST
	end
	return Config.DASH_COOLDOWN / (1 + climber.stats.dash_cd)
end

-- Moth Wings: a second dash before the first is back. A Dancer has one more.
function Party.dashCount(climber: Climber): number
	return (if (climber.stats.wings or 0) > 0 then 2 else 1) + (if (climber :: any).calling == "dancer" then 1 else 0)
end

-- How many times as far as usual a dash goes (Comet Stride).
function Party.dashReach(climber: Climber): number
	return if (climber.stats.comet_stride or 0) > 0 then 3 else 1
end

-- The relics that work just now: a Glass Sun cracks one with every hit.
function Party.live(climber: Climber): { string }
	local cracked = (climber :: any).cracked
	if not cracked or not next(cracked) then
		return climber.relics
	end
	local out = {}
	for _, id in climber.relics do
		if not cracked[id] then
			table.insert(out, id)
		end
	end
	return out
end

-- Recomputes stats from relics and applies walk speed.
-- What circles a climber: motes of their relics, and sparks they juggle.
function Party.orbit(climber: Climber)
	local juggled = (climber :: any).juggled or 0
	climber.player:SetAttribute("Orbitals", math.min(10, math.min(8, math.floor(climber.stats.orbitals)) + juggled))
end

function Party.rebuild(climber: Climber)
	local oldMax = climber.stats.max_hp
	-- The Ember Tree's layer: its book-element nodes follow the book carried,
	-- and Kinship or Lone Flame nodes follow the party's size.
	local c0 = climber :: any
	local effects = Tree.effects(c0.treeSet or {}, if climber.book then climber.book.element else "", c0.partySize or 1)
	c0.tree = effects
	local relics = Party.live(climber)
	-- What the Tinker has added to the relics carried counts beside the tree.
	local extra = Folk.extra(relics, c0.tuned)
	for k, v in effects.stats do
		extra[k] = (extra[k] or 0) + v
	end
	-- Trophy Hook: the trait of the last elite felled.
	for k, v in c0.trophyStats or {} do
		extra[k] = (extra[k] or 0) + v
	end
	-- What their Calling gives and takes.
	local calling = Callings.byId[c0.calling or ""]
	for k, v in if calling then calling.effects else {} do
		extra[k] = (extra[k] or 0) + v
	end
	c0.extra = extra
	climber.stats = Stats.fromRelics(relics, Death.statChanges(c0.curses), extra)
	for k, v in if calling then calling.times else {} do
		climber.stats[k] = (climber.stats[k] or 1) * v
	end
	if climber.stats.max_hp > oldMax then
		climber.hp = math.min(climber.stats.max_hp, climber.hp + climber.stats.max_hp - oldMax)
	end
	climber.hp = math.min(climber.hp, climber.stats.max_hp)
	climber.elements = if climber.book then Stats.elementsOf(climber.book.element, relics) else {}
	climber.pairings = Relics.pairingsOf(relics)
	-- Resonance: relics that sing with the spellbook's element.
	local c = climber :: any
	c.secondElements = if c.second then Stats.elementsOf(c.second.element, relics) else nil
	c.resonance = if climber.book then Relics.resonanceOf(climber.book.element, relics) else 0
	if climber.book and (climber.stats.single or 0) > 0 then
		c.resonance = c.resonance * 2 + 1 -- one flame, and it sings twice as loud
	end
	if climber.book and climber.book.element == "tide" and c.resonance > 0 then
		climber.stats.undertow = 0.12 * c.resonance
	end
	Party.orbit(climber)
	local humanoid = Party.humanoid(climber)
	if humanoid then
		local footing = climber.footing or 1
		humanoid.WalkSpeed = if climber.downed
			then Config.WALK_SPEED * 0.8
			else Config.WALK_SPEED
				* climber.stats.speed
				* footing
				* (climber.pace or 1)
				* (if c.bubble then Party.BUBBLED else 1)
				* (if Party.rushed(climber) then Party.RUSH else 1)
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
	if climber.downed or climber.stats.mendless > 0 then
		return
	end
	local spare = climber.hp + halfHearts - climber.stats.max_hp
	climber.hp = math.min(climber.stats.max_hp, climber.hp + halfHearts)
	Party.publish(climber)
	Party.onHeal(climber, halfHearts)
	if spare > 0 then
		Party.onSpare(climber)
	end
end

-- What healing past full hearts does (Rules: Blood Orange).
Party.onSpare = function(_climber: Climber) end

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
	climber.hp = math.max(0, climber.hp - amount - climber.stats.bruise)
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
-- Caught sparks a climber can hold (more with an Ember Net).
function Party.mostSparks(climber: Climber): number
	return Config.MAX_SPARKS + math.floor((climber.stats :: any).ember_net or 0)
end

function Party.lightRadius(climber: Climber): number
	return (3.2 + 0.6 * Party.kindleLevel(climber)) * Config.STUDS_PER_METRE
end

-- A bubble closes round a climber: they can hardly walk until it bursts or
-- they dash. False if one held them a moment ago.
function Party.trap(climber: Climber, seconds: number, folder: Instance): boolean
	local c = climber :: any
	local now = os.clock()
	local root = Party.root(climber)
	if not root or climber.downed or c.bubble or (c.bubbleAgain or 0) > now or now < climber.dashUntil then
		return false
	end
	local ball = Instance.new("Part")
	ball.Name = "Bubble"
	ball.Shape = Enum.PartType.Ball
	ball.Size = Vector3.one * 8
	ball.Color = Color3.fromHex("ffd8c4")
	ball.Material = Enum.Material.Glass
	ball.Transparency = 0.6
	ball.CanCollide, ball.CanQuery, ball.CanTouch, ball.CastShadow, ball.Massless = false, false, false, false, true
	ball.CFrame = root.CFrame
	local weld = Instance.new("WeldConstraint")
	weld.Part0, weld.Part1 = root, ball
	weld.Parent = ball
	ball.Parent = folder
	c.bubble = { untilAt = now + seconds, part = ball }
	c.bubbleAgain = now + seconds + 2.5
	Party.rebuild(climber)
	return true
end

function Party.untrap(climber: Climber)
	local c = climber :: any
	if c.bubble then
		c.bubble.part:Destroy()
		c.bubble = nil
		Party.rebuild(climber)
	end
end

function Party.tick(climber: Climber, dt: number)
	local c = climber :: any
	if c.bubble and (os.clock() > c.bubble.untilAt or os.clock() < climber.dashUntil or climber.downed) then
		Party.untrap(climber)
	end
	if c.rushing and not Party.rushed(climber) then
		c.rushing = false
		Party.rebuild(climber)
	end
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
		local want = if climber.downed then 0.65 elseif c.cloaked then 0.5 else 0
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
			"Cracked",
			"SecondBook",
			"Charge",
			"DashCharges",
			"DashReach",
			"Jumps",
			"Calling",
		}
	do
		player:SetAttribute(name, nil)
	end
end

return Party

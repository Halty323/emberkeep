--!nonstrict
-- The tower's memory inside a climb (rules: Shared/Waking and Shared/Deeds).
--
--   * Puts what is woken into the floors: a champion in a room of its own, a
--     fresh trait on a certain elite, a fresh foe in a certain fight, and
--     the gift each one brings.
--   * Lets a grudge wait on its floor: it has a name, more life than its
--     kind, casts the climber's old book and gives back what it took.
--   * Knows which bosses have learned from being beaten.
--   * Remembers who felled each climber, and counts deeds as they happen.
--
-- run.tower is the party's Waking.Tower; run.remembers is false on towers
-- that are the same for everyone, and then nothing here changes the climb.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Climbs = require(Shared.Climbs)
local Deeds = require(Shared.Deeds)
local FoeKinds = require(Shared.Foes)
local Forge = require(Shared.Forge)
local Items = require(Shared.Items)
local Net = require(Shared.Net)
local Relics = require(Shared.Relics)
local Rng = require(Shared.Rng)
local Waking = require(Shared.Waking)

local Profiles = require(script.Parent.Parent.Profiles)
local Loot = require(script.Parent.Loot)
local Party = require(script.Parent.Party)

local Memory = {}

local notify = Net.event("Notify")
local GRUDGE_COLOR = Color3.fromHex("f0806c")

Memory.GRUDGE_HEALTH = 2.6
Memory.GRUDGE_LEAST = 75 -- a mote with a grudge is still a fight
Memory.CAST_EVERY = 3.4
Memory.BOSS_CAST_EVERY = 6.5
Memory.ITEM_CHANCE = 0.35 -- of a champion's item, once it is no longer fresh

function Memory.begin(run, tower)
	run.remembers = Climbs.remembers(run.mode.id)
	run.tower = if run.remembers then Waking.cleanTower(tower) else Waking.emptyTower()
	run.placed = nil
end

function Memory.floorBuilt(run)
	run.placed = if run.remembers then Waking.place(run.world.plan, run.tower) else nil
	run.shopFloors = run.shopFloors or {}
	for _, room in run.world.plan.rooms do
		if room.type == "shop" then
			run.shopFloors[run.floorNumber] = true
		end
	end
end

-- Whether this floor's boss has its new move.
function Memory.learned(run): boolean
	return run.remembers == true and table.find(run.tower.learned, run.world.floor.id) ~= nil
end

-- What the map marks a room with.
function Memory.markOf(run, roomId: string): string?
	if run.cage and run.cage.room == roomId then
		return "captive"
	end
	local placed = run.placed
	if not placed then
		return nil
	end
	if placed.champion and placed.champion.room == roomId then
		return "champion"
	end
	for _, index in placed.grudges[roomId] or {} do
		if Memory.owner(run, run.tower.grudges[index]) then
			return "grudge"
		end
	end
	return if placed.elites[roomId] or placed.foes[roomId] then "woken" else nil
end

-- The climber a grudge is against, while they are here.
function Memory.owner(run, held)
	for _, climber in run.climbersList do
		if climber.player.UserId == held.user then
			return climber
		end
	end
	return nil
end

-- Traits an elite can have on this tower.
function Memory.traits(run): { string }
	local list = table.clone(FoeKinds.ELITES)
	for _, id in run.tower and run.tower.woken or {} do
		if Waking.byId[id].kind == "elite" then
			table.insert(list, id)
		end
	end
	return list
end

-- Fights ------------------------------------------------------------------------

local ESCORT = { kegmaster = 2, lamp_thief = 2, bellringer = 3 }

-- A room's foes as the tower's memory changes them. `plan` is what
-- Foes.compose made of it.
function Memory.reshape(run, room, plan, compose)
	local placed = run.placed
	if not placed then
		return plan
	end
	if placed.champion and placed.champion.room == room.id then
		plan = compose(ESCORT[placed.champion.id] or 0)
		table.insert(plan, 1, { kind = placed.champion.id, elite = "" })
		for _, entry in plan do
			-- The champion went in first: partners moved up by one.
			if entry.partner then
				entry.partner += 1
			end
			if entry.twin then
				entry.twin += 1
			end
		end
	end
	local trait = placed.elites[room.id]
	if trait then
		local host = nil
		for _, entry in plan do
			if not FoeKinds[entry.kind].noElite and entry.elite == "" then
				host = host or entry
			end
		end
		if host then
			host.elite = trait
		else
			table.insert(plan, { kind = "charger", elite = trait })
		end
	end
	-- A foe on its first evening takes someone's place.
	local newcomer = placed.foes[room.id]
	if newcomer then
		local here = false
		for _, entry in plan do
			here = here or entry.kind == newcomer
		end
		for i = #plan, 1, -1 do
			local entry = plan[i]
			if not here and entry.elite == "" and not entry.partner and not FoeKinds[entry.kind].champion then
				entry.kind = newcomer
				here = true
			end
		end
		if not here then
			table.insert(plan, { kind = newcomer, elite = "" })
		end
	end
	-- A grudge takes someone's place.
	for _, index in placed.grudges[room.id] or {} do
		local last = plan[#plan]
		if
			Memory.owner(run, run.tower.grudges[index])
			and #plan > 2
			and last.elite == ""
			and not last.partner
			and last.kind ~= newcomer
		then
			table.remove(plan)
		end
	end
	return plan
end

-- A foe's name over its head, for champions and grudges.
local function plate(foe, name: string, line: string?, color: Color3)
	local gui = Instance.new("BillboardGui")
	gui.Name = "NamePlate"
	gui.Size = UDim2.fromOffset(260, 46)
	gui.StudsOffset = Vector3.new(0, foe.height / 2 + 3, 0)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.MaxDistance = 140
	gui.Adornee = foe.body
	for i, text in { name, line or "" } do
		local label = Instance.new("TextLabel")
		label.Name = `Line{i}`
		label.BackgroundTransparency = 1
		label.Size = UDim2.new(1, 0, 0, if i == 1 then 26 else 20)
		label.Position = UDim2.fromOffset(0, if i == 1 then 0 else 25)
		label.Font = Enum.Font.FredokaOne
		label.TextSize = if i == 1 then 22 else 16
		label.TextColor3 = if i == 1 then color else Color3.fromHex("f3e6cf")
		label.TextStrokeColor3 = Color3.fromHex("0c0f0d")
		label.TextStrokeTransparency = 0
		label.Text = text
		label.Parent = gui
	end
	gui.Parent = foe.body
end

local function bookOf(grudge)
	return if grudge.book ~= "" then Forge.lookup(grudge.book) else nil
end

local function carry(foe, held)
	foe.grudges = foe.grudges or {}
	table.insert(foe.grudges, held)
	foe.castWait = 2.5
	foe.castTurn = 0
end

-- The kind a grudge comes back as: foes that cannot stand alone send
-- something that can.
local function bodyFor(kind: string): string
	local def = FoeKinds[kind]
	if def.champion then
		return kind
	end
	if def.boss or def.inert or def.noElite or def.speed <= 0 then
		return "brute"
	end
	return kind
end

local function comeBack(run, room, held, climber, rng)
	local grudge = held.grudge
	local foe = run.Foes.spawn(run, bodyFor(grudge.kind), room, run.Foes.spot(run, room, rng, {}), nil)
	foe.grudge = true
	foe.harmName = grudge.name
	if not foe.def.champion then
		local scale = foe.maxHp / foe.def.health
		foe.maxHp = math.max(foe.maxHp * Memory.GRUDGE_HEALTH, Memory.GRUDGE_LEAST * scale) * (1 + 0.15 * math.min(3, grudge.wins - 1))
		foe.hp = foe.maxHp
	end
	-- It has grown on what it took.
	foe.radius *= 1.2
	foe.baseSize *= 1.2
	foe.lift += foe.height * 0.1
	run.Foes.sized(foe)
	foe.model:SetAttribute("H", foe.height * 1.2)
	carry(foe, held)
	plate(foe, grudge.name, `beat {climber.player.DisplayName}{if grudge.wins > 1 then ` {grudge.wins} times` else ""}`, GRUDGE_COLOR)
	return foe
end

-- Every boss's new move, in a line for the moment its fight begins.
local function named(kind: string): string
	return Waking.kindName(kind)
end
Memory.named = named

-- Called once a room's foes stand in it.
function Memory.fightBegan(run, room)
	local placed = run.placed
	if not placed then
		return
	end
	local rng = Rng.derive("memory", run.seed, run.floorNumber, room.id)
	if room.plan.type == "boss" then
		local boss = run.boss
		if boss and boss.learned then
			local id = run.world.floor.id
			task.delay(3.5, function()
				if boss.alive then
					run.Director.announce(run, "It remembers being beaten", Waking.LESSONS[id], Color3.fromHex("e0a18b"))
				end
			end)
		end
		for _, index in placed.boss do
			local held = run.tower.grudges[index]
			local climber = Memory.owner(run, held)
			if boss and climber then
				carry(boss, held)
				notify:FireClient(climber.player, {
					title = `{named(held.grudge.kind)} sent word`,
					line = "This keeper has your book, and what was taken from you.",
					color = GRUDGE_COLOR,
					kind = "banner",
				})
			end
		end
		return
	end
	if placed.champion and placed.champion.room == room.id then
		local t = Waking.byId[placed.champion.id]
		run.Director.announce(run, t.name, t.line, t.color)
		for _, foe in run.foes do
			if foe.alive and foe.room == room and foe.kind == placed.champion.id and not foe.grudge then
				foe.championHere = true
				plate(foe, t.name, nil, t.color)
			end
		end
	end
	for _, id in { placed.elites[room.id] or placed.foes[room.id] } do
		local t = Waking.byId[id]
		run.Director.announce(run, `Awake: {t.name}`, t.line, t.color)
	end
	for _, index in placed.grudges[room.id] or {} do
		local held = run.tower.grudges[index]
		local climber = Memory.owner(run, held)
		if climber and not held.settled then
			comeBack(run, room, held, climber, rng)
			local took = held.grudge.relics[1] and Relics.byId[held.grudge.relics[1]]
			run.Director.announce(
				run,
				held.grudge.name,
				if took
					then `It has {climber.player.DisplayName}'s book, and their {took.name}.`
					else `It has {climber.player.DisplayName}'s book.`,
				GRUDGE_COLOR
			)
		end
	end
end

-- A foe that holds a grudge casts the book it copied, with a tell first.
function Memory.step(run, foe, dt: number)
	foe.castWait -= dt
	if foe.castWait > 0 or not foe.targetable or foe.windup > 0 or foe.chargeTime > 0 or foe.frozenUntil > os.clock() then
		return
	end
	local at = run.Foes.targetPosition(run, foe)
	if not at then
		return
	end
	foe.castTurn = foe.castTurn % #foe.grudges + 1
	local grudge = foe.grudges[foe.castTurn].grudge
	local book = bookOf(grudge)
	foe.castWait = if foe.boss then Memory.BOSS_CAST_EVERY else Memory.CAST_EVERY
	if not book then
		return
	end
	run.Spells.fx(run, { t = "warn", p = foe.position, r = foe.radius + 2, d = 0.5, c = book.color })
	-- Nothing lands here: it is only the breath before the cast.
	table.insert(run.lobs, {
		foe = foe,
		at = at,
		time = 0.5,
		land = function()
			local now = run.Foes.targetPosition(run, foe) or at
			run.Weaving.hostile(run, foe, book, now, if foe.boss then nil else grudge.name)
		end,
	})
end

-- Falls ---------------------------------------------------------------------------

local function settle(run, held)
	held.settled = true
	local climber = Memory.owner(run, held)
	if not climber then
		return
	end
	local grudge = held.grudge
	local back = {}
	for _, id in grudge.relics do
		local relic = Relics.byId[id]
		if relic then
			run.Director.giveRelic(run, climber, id)
			table.insert(back, relic.name)
		end
	end
	if #back == 0 then
		for _ = 1, 6 do
			run.Loot.drop(run, climber, "coin", (Party.root(climber) or { Position = run.world.startPosition }).Position, 1)
		end
	end
	Profiles.update(climber.player, function(data)
		local mine = data.waking.grudge
		if mine and mine.name == grudge.name then
			data.waking.grudge = nil
		end
	end)
	run.Director.announce(
		run,
		"A grudge settled",
		if #back > 0
			then `{climber.player.DisplayName} takes back {table.concat(back, " and ")}.`
			else `{grudge.name} had taken nothing but the book. It leaves its coins.`,
		Color3.fromHex("ffd27a")
	)
end

-- A foe fell for good.
function Memory.defeated(run, foe)
	for _, held in foe.grudges or {} do
		if not held.settled then
			settle(run, held)
		end
	end
	if foe.championHere then
		local placed = run.placed and run.placed.champion
		local gift = Waking.byId[foe.kind].gift.id
		for _, climber in run.climbersList do
			local certain = placed and placed.fresh
			if Waking.has(climber.woken, gift) and climber.active ~= gift and (certain or run.rng:chance(Memory.ITEM_CHANCE)) then
				Loot.heldItem(run, climber, gift, foe.position + Vector3.new(0, 0, 4))
				if certain then
					notify:FireClient(climber.player, {
						title = `{Waking.byId[foe.kind].name} left something`,
						line = `{Items.activeById[gift].name}: {Items.activeById[gift].description}`,
						color = Waking.byId[foe.kind].color,
						kind = "item",
					})
				end
			end
		end
	end
end

-- The players' own list no longer has to promise it.
local function met(run, id: string)
	for _, climber in run.climbersList do
		Profiles.update(climber.player, function(data)
			local at = table.find(data.waking.fresh, id)
			if at then
				table.remove(data.waking.fresh, at)
			end
		end)
	end
end

-- Another version of a floor, just woken: a fight won there is meeting it.
local function arrived(run)
	local id = run.world.floor.id
	if Waking.byId[id] and table.find(run.tower.fresh, id) then
		met(run, id)
	end
end

-- What its boss leaves among its relics, the first time: the gift, or all
-- three of a floor that opened by a deed.
function Memory.floorGift(run): { string }?
	local t = Waking.byId[run.world.floor.id]
	if not run.remembers or not t or not table.find(run.tower.fresh, t.id) then
		return nil
	end
	local ids = {}
	for _, gift in t.gifts or { t.gift } do
		table.insert(ids, gift.id)
	end
	return ids
end

-- The fight is won: what woke here leaves its gift.
function Memory.roomCleared(run, room)
	local placed = run.placed
	if not placed then
		return
	end
	arrived(run)
	local at = room.center + Vector3.new(9, 0, 0)
	local trait = placed.elites[room.id]
	if trait then
		placed.elites[room.id] = nil
		Loot.reliquary(run, at, 3, 1.2, `woken:{run.floorNumber}:{room.id}`, { Waking.byId[trait].gift.id })
		run.Director.announce(run, "The tower gives something back", "What you woke brought a relic with it.", Waking.byId[trait].color)
		met(run, trait)
	end
	local newcomer = placed.foes[room.id]
	if newcomer then
		placed.foes[room.id] = nil
		-- Two at once stand apart.
		local place = if trait then room.center - Vector3.new(9, 0, 0) else at
		Loot.reliquary(run, place, 3, 1.2, `met:{run.floorNumber}:{room.id}`, { Waking.byId[newcomer].gift.id })
		run.Director.announce(run, "The tower gives something back", "What you woke brought a relic with it.", Waking.byId[newcomer].color)
		met(run, newcomer)
	end
	if placed.champion and placed.champion.room == room.id then
		if not room.plan.awardsRelic and not trait then
			Loot.reliquary(run, at, 2, 1.5, `champion:{run.floorNumber}:{room.id}`)
		end
		if placed.champion.fresh then
			met(run, placed.champion.id)
		end
	end
	run.Director.unmark(run, room.id)
end

-- Who felled a climber ----------------------------------------------------------------

-- The foe behind the blow, or the nearest one standing when a hazard, a
-- trap or a bomb did it.
function Memory.blame(run, climber)
	local foe = run.actor
	if not foe or foe.inert and not foe.keeper then
		foe = nil
	elseif foe.keeper and FoeKinds[foe.kind].inert then
		foe = foe.keeper
	end
	local root = Party.root(climber)
	if not foe and root then
		local near = math.huge
		for _, other in run.foes do
			if other.alive and not other.inert then
				local d = run.Foes.dist2(other.position, root.Position)
				if d < near then
					foe, near = other, d
				end
			end
		end
	end
	if not foe then
		return
	end
	local again = false
	for _, held in foe.grudges or {} do
		again = again or held.user == climber.player.UserId
	end
	climber.killer = {
		kind = if foe.keeper and FoeKinds[foe.keeper.kind].boss then foe.keeper.kind else foe.kind,
		floor = run.floorNumber,
		again = again,
	}
end

local function factsOf(data)
	return { wins = data.wins, bosses = data.mastery.b }
end

-- What this climb has counted toward deeds, taken out of it: a raid pays
-- wing by wing, and nothing may count twice.
function Memory.tally(run, climber): { [string]: number }
	if run.mode.practice then
		return {}
	end
	local counts = climber.deeds
	local c = climber.summary
	counts.lamplit_choir = c.relights
	counts.lamplighter = c.relights
	counts.orbit_heart = c.bargains or 0
	local kinds = 0
	for _ in c.reactionsSeen or {} do
		kinds += 1
	end
	counts.two_books = math.max(counts.two_books or 0, kinds)
	climber.deeds = {}
	return counts
end

-- A climb is over: writes down the grudge and the cards to choose from.
-- Runs inside the climb's payout, on the profile.
function Memory.settleClimb(run, climber, profile, won: boolean, floorsCleared: number, counts: { [string]: number })
	local out = { wake = nil, grudge = nil, deeds = nil }
	Deeds.keep(profile.deeds, counts)
	for _, deed in Deeds.settle(profile.deeds, factsOf(profile)) do
		table.insert(climber.newDeeds, deed.id)
	end
	if #climber.newDeeds > 0 then
		out.deeds = table.clone(climber.newDeeds)
	end
	Waking.open(profile.waking, profile.deeds.done)
	local user = climber.player.UserId
	if not won and run.remembers and climber.killer and climber.book then
		local k = climber.killer
		local relics = {}
		for _, id in climber.relics do
			local relic = Relics.byId[id]
			if relic and relic.rarity ~= "dark" and relic.rarity ~= "great" then
				table.insert(relics, id)
			end
		end
		local grudge = Waking.fell(profile.waking, user, k.kind, k.floor, climber.book.id, relics, run.seed, k.again)
		if grudge then
			local took = {}
			for _, id in grudge.relics do
				table.insert(took, Relics.byId[id] and Relics.byId[id].name or nil)
			end
			out.grudge = {
				name = grudge.name,
				kind = named(grudge.kind),
				boss = grudge.boss,
				floor = grudge.floor,
				wins = grudge.wins,
				took = took,
				book = climber.book.name,
			}
		end
	end
	if Climbs.wakes(run.mode.id, floorsCleared) then
		profile.waking.offer = Waking.offer(profile.waking, user, profile.mastery.b)
	end
	if #profile.waking.offer > 0 then
		out.wake = table.clone(profile.waking.offer)
	end
	return out
end

-- Deeds -----------------------------------------------------------------------------------

local function tell(run, climber, deed)
	notify:FireClient(climber.player, {
		title = `Deed done: {deed.text}`,
		line = `{Deeds.KINDS[deed.opens]}: {deed.name}{if Deeds.ARRIVED[deed.id] then " is yours" else ", kept for you until it arrives"}`,
		color = Deeds.COLORS[deed.opens],
		kind = "banner",
	})
	run.Director.feed(run, climber, `did a deed: {deed.text}`, Deeds.COLORS[deed.opens])
end

local function publish(climber, data)
	-- "id:progress:need" for each pin, for the player's own screen.
	local parts = {}
	for _, deed in Deeds.pinned(data.deeds) do
		table.insert(parts, `{deed.id}:{Deeds.progress(deed, data.deeds, factsOf(data), climber.deeds)}`)
	end
	climber.player:SetAttribute("Pins", table.concat(parts, ","))
end

-- Checks a climber's deeds against what the climb has counted, and tells
-- them of any just done. A deed is written down at once: a dropped game
-- does not take it back.
function Memory.check(run, climber)
	if run.mode.practice or not climber.deeds then
		return
	end
	local data = Profiles.get(climber.player, 0)
	if not data then
		return
	end
	climber.deeds = Memory.tally(run, climber)
	local before = 0
	for _ in data.deeds.done do
		before += 1
	end
	local new = Deeds.settle(data.deeds, factsOf(data), climber.deeds)
	if #new > 0 then
		Profiles.update(climber.player, function() end)
		for i, deed in new do
			table.insert(climber.newDeeds, deed.id)
			-- The first look at an old save finds many: one line for those.
			if before > 0 or #new == 1 or i == 1 then
				task.delay((i - 1) * 2.5, tell, run, climber, deed)
			end
		end
	end
	publish(climber, data)
end

-- Counts toward a deed, in this climb.
function Memory.count(run, climber, id: string, n: number?)
	if run.mode.practice then
		return
	end
	climber.deeds = climber.deeds or {}
	climber.deeds[id] = (climber.deeds[id] or 0) + (n or 1)
end

local function best(run, climber, id: string, n: number)
	if run.mode.practice then
		return
	end
	climber.deeds = climber.deeds or {}
	climber.deeds[id] = math.max(climber.deeds[id] or 0, n)
end

function Memory.fightStarts(run, climber)
	climber.fight = { cast = false, kills = 0, hurts = 0, room = run.activeRoom }
	climber.falls = {}
end

function Memory.casts(climber)
	if climber.fight then
		climber.fight.cast = true
	end
end

function Memory.felled(run, climber, foe)
	if foe.inert then
		return
	end
	local now = os.clock()
	if climber.fight then
		climber.fight.kills += 1
	end
	climber.falls = climber.falls or {}
	table.insert(climber.falls, now)
	while #climber.falls > 0 and now - climber.falls[1] > Deeds.QUICK_FALLS do
		table.remove(climber.falls, 1)
	end
	best(run, climber, "cinder_chain", #climber.falls)
end

function Memory.fightWon(run, climber)
	local fight = climber.fight
	if fight and not fight.cast and fight.kills >= Deeds.SMALL_FIGHT then
		best(run, climber, "comet_stride", 1)
	end
	if fight then
		-- For the Fortune Teller's feats.
		local s = climber.summary
		if fight.hurts == 0 then
			s.clean = (s.clean or 0) + 1
		end
		if fight.hurts <= 2 and run.world.rooms[fight.room].plan.type == "boss" then
			s.cleanBoss = (s.cleanBoss or 0) + 1
		end
	end
	climber.fight = nil
end

function Memory.bossFell(run)
	for _, climber in run.climbersList do
		local floor = run.world.floor.id
		if floor == "crypt" then
			Memory.count(run, climber, "wax_twin")
			Memory.count(run, climber, "waxwright")
		elseif floor == "belfry" and not climber.handTouched and not climber.downed then
			best(run, climber, "storm_kite", 1)
		end
		if not climber.downed and climber.hp <= Deeds.LAST_HEART then
			best(run, climber, "blood_candle", 1)
		end
	end
end

-- A floor is behind the party: up the stair, or out at the top.
function Memory.floorCleared(run)
	for _, climber in run.climbersList do
		if climber.floorBegan == run.floorNumber and not climber.hurtHere then
			best(run, climber, "dancer", 1)
		end
	end
end

function Memory.floorStarts(run, climber)
	climber.floorBegan = run.floorNumber
	climber.hurtHere = false
end

function Memory.won(run)
	Memory.floorCleared(run)
	if not run.mode.countsAsWin then
		return
	end
	for _, climber in run.climbersList do
		if (run.maxParty or 1) == 1 then
			Memory.count(run, climber, "lifelight", 10)
		end
		local shops, bought = 0, 0
		for floor in run.shopFloors or {} do
			shops += 1
			if climber.boughtOn and climber.boughtOn[floor] then
				bought += 1
			end
		end
		if shops > 0 and bought == shops then
			best(run, climber, "gambler", 1)
		end
	end
end

return Memory

--!nonstrict
-- The people of the tower in a climb (Shared/Folk): the one in the cage,
-- the one whose room is on this floor, and the merchant, who never had to
-- be freed. What each of them does for a climber happens here, and so do
-- the two stairs that the Mapmaker finds.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Death = require(Shared.Death)
local Figures = require(Shared.Figures)
local FolkRules = require(Shared.Folk)
local Floors = require(Shared.Floors)
local Items = require(Shared.Items)
local Net = require(Shared.Net)
local Relics = require(Shared.Relics)
local Rng = require(Shared.Rng)
local Waking = require(Shared.Waking)

local Profiles = require(script.Parent.Parent.Profiles)
local Memory = require(script.Parent.Memory)
local Party = require(script.Parent.Party)
local WorldBuilder = require(script.Parent.WorldBuilder)

local Folk = {}

local notify = Net.event("Notify")
local offerEvent = Net.event("Offer")
local runState = ReplicatedStorage:WaitForChild("RunState")

local TALK_RANGE = 20 -- studs
local HANG = 8.6 -- how high the cage hangs until its room is won
local RULE_BOOST = 8 -- how much likelier the Warden's prize is to be rare
local FEAT_BOOST = 3
local CAT_CHANCE = 0.4 -- of a floor that a cat walks along on
local GOLD = Color3.fromHex("ffd27a")

local function tell(climber, who: string?, title: string, line: string, kind: string?)
	local person = FolkRules.byId[who or ""]
	notify:FireClient(climber.player, {
		title = title,
		line = line,
		color = if person then person.color else GOLD,
		kind = kind or "small",
	})
end

-- The climb -------------------------------------------------------------------

function Folk.begin(run)
	run.figures = {}
	if not run.remembers then
		return
	end
	local tower = run.tower
	if tower.captive == nil then
		local who, floor = FolkRules.captive(run.seed, tower.freed, tower.missing, run.lastFloor)
		tower.captive, tower.cage = who or "", floor
	end
end

-- What this climb bends about the floor it is about to build.
function Folk.bent(run)
	if not run.remembers then
		return nil
	end
	local tower, floor = run.tower, run.floorNumber
	while #tower.visits < floor do
		local at = #tower.visits + 1
		table.insert(tower.visits, FolkRules.resident(run.seed, at, run.lastFloor, tower.freed, tower.visits))
	end
	local way = tower.ways[tostring(floor)]
	local home = Floors.home(way and way.floor or Waking.themes(tower, run.seed)[floor])
	return { folk = tower.visits[floor], floor = Waking.version(tower, run.seed, home), twist = way and way.twist }
end

local function stands(run, who: string, at: CFrame, parent: Instance)
	local figure = { who = who, at = at.Position, model = Figures.build(who, at, parent), heard = {} }
	table.insert(run.figures, figure)
	return figure
end

-- Facing the middle of the room from a spot in it.
local function facing(at: Vector3, middle: Vector3): CFrame
	local to = Vector3.new(middle.X, at.Y, middle.Z)
	return if (to - at).Magnitude > 1 then CFrame.lookAt(at, to) else CFrame.new(at)
end

local function promptOn(figure, action: string, name: string, hold: number)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = action
	prompt.ObjectText = name
	prompt.HoldDuration = hold
	prompt.MaxActivationDistance = 13
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt:SetAttribute("Taken", ",")
	prompt.Parent = figure.model.PrimaryPart
	return prompt
end

-- Whoever stands here can be asked for what they do.
local function serves(run, figure)
	local person = FolkRules.byId[figure.who]
	local prompt = promptOn(figure, person.verb, person.name, 0)
	figure.prompt = prompt
	figure.key = `folk:{figure.who}:{run.floorNumber}`
	prompt.Triggered:Connect(function(player)
		local climber = run.climbers[player]
		if climber and not climber.downed and run.phase == "play" then
			Folk.open(run, climber, figure)
		end
	end)
end

-- The room with the cage: a fight, if possible one that nothing else has
-- claimed, and never a champion's or a grudge's.
local function cageRoom(run)
	local rng = Rng.derive("cage-room", run.seed, run.floorNumber)
	local placed = run.placed or {}
	local best, most = nil, -1
	for _, id in run.world.plan.order do
		local room = run.world.rooms[id]
		local plan = room.plan
		if plan.type ~= "combat" then
			continue
		end
		local score = rng:next()
			+ (if placed.champion and placed.champion.room == id then 0 else 8)
			+ (if placed.grudges and placed.grudges[id] then 0 else 4)
			+ (if plan.awardsRelic or plan.bell then 0 else 2)
			+ (if run.pageRoom == id then 0 else 1)
		if score > most then
			best, most = room, score
		end
	end
	return best, rng
end

local function hangCage(run)
	local who = run.tower.captive
	local room, rng = cageRoom(run)
	if not room then
		return
	end
	local ground = WorldBuilder.chestSpot(run.world, room, rng) or room.anchor
	-- The page of this floor may lie on the same spot.
	for _ = 1, 6 do
		local clear = true
		for _, stand in run.pageStands or {} do
			clear = clear and (stand.stone.CFrame.Position - ground).Magnitude > 7
		end
		if clear then
			break
		end
		ground = WorldBuilder.chestSpot(run.world, room, rng) or room.anchor
	end
	local at = facing(ground, room.middle or room.center)
	local up = CFrame.new(0, HANG, 0)
	local cage = Figures.cage(up * at, run.world.interact)
	local chain = Instance.new("Part")
	chain.Name = "Chain"
	chain.Anchored = true
	chain.CanCollide = false
	chain.CanQuery = false
	chain.Size = Vector3.new(0.35, 12, 0.35)
	chain.CFrame = up * at * CFrame.new(0, 14, 0)
	chain.Color = Color3.fromHex("6d7274")
	chain.Material = Enum.Material.Metal
	chain.Parent = cage
	local figure = stands(run, who, up * at, run.world.interact)
	figure.at = ground
	figure.room = room.id
	run.cage = { who = who, room = room.id, model = cage, figure = figure, at = at }
	room.plan.cage = who
end

local function lower(run, cage)
	local parts = {}
	for _, model in { cage.model, cage.figure.model } do
		for _, piece in model:GetDescendants() do
			if piece:IsA("BasePart") then
				table.insert(parts, { part = piece, from = piece.CFrame })
			end
		end
	end
	local function set(share: number)
		for _, p in parts do
			if p.part.Parent then
				p.part.CFrame = CFrame.new(0, -HANG * share, 0) * p.from
			end
		end
	end
	task.spawn(function()
		for i = 1, 15 do
			set((i / 16) ^ 2)
			task.wait(0.05)
		end
		set(1)
		if run.alive and cage.model.Parent then
			run.Spells.fx(run, { t = "shake", m = 0.3, p = cage.at.Position })
			run.Spells.fx(run, { t = "ring", p = cage.at.Position, r = 9, c = Color3.fromHex("c9b89a") })
		end
	end)
end

-- Out of the cage: free for good, for everyone in the party.
local function free(run, cage, by)
	local who = cage.who
	local person = FolkRules.byId[who]
	local tower = run.tower
	run.cage = nil
	tower.captive = ""
	if not table.find(tower.freed, who) then
		table.insert(tower.freed, who)
	end
	local index = table.find(tower.missing, who)
	if index then
		table.remove(tower.missing, index)
	end
	for _, climber in run.climbersList do
		climber.freedNow = who
		Profiles.update(climber.player, function(data)
			if not table.find(data.folk.freed, who) then
				table.insert(data.folk.freed, who)
			end
		end)
	end
	for _, piece in cage.model:GetDescendants() do
		if piece:GetAttribute("Door") or piece.Name == "CageLock" then
			piece:Destroy()
		end
	end
	run.Director.announce(run, `{person.name} is free`, person.work, person.color)
	run.Director.feed(run, by, `freed {person.name}`, person.color)
	run.Director.unmark(run, cage.room)
	run.Spells.fx(run, { t = "beat", p = cage.at.Position, c = person.color })
	run.Spells.fx(run, { t = "burst", p = cage.at.Position + Vector3.new(0, 4, 0), c = person.color, n = 22 })
	Folk.say(run, cage.figure, nil, person.thanks)
	cage.figure.quiet = os.clock() + 6
	serves(run, cage.figure)
end

function Folk.floorBuilt(run)
	run.figures = {}
	run.cage = nil
	-- Nobody owns the cat. On some floors it picks one of the party, and the
	-- clients draw it (client Critters).
	runState:SetAttribute("Cat", nil)
	run.cat = not run.raid and not run.mode.practice and Rng.derive("cat", run.seed, run.floorNumber):chance(CAT_CHANCE)
	for _, room in run.world.rooms do
		if room.plan.type == "shop" then
			local at = facing(room.anchor + Vector3.new(0, 0, -15), room.center)
			stands(run, "merchant", at, run.world.interact)
		elseif room.plan.folk then
			local at = facing(room.center + Vector3.new(0, 0, -7), room.center)
			-- Never with their back to the only door.
			for _, side in { Vector3.new(0, 0, -7), Vector3.new(7, 0, 0), Vector3.new(0, 0, 7), Vector3.new(-7, 0, 0) } do
				local open = false
				for _, id in room.plan.portals do
					local portal = run.world.plan.portals[id]
					local out = if portal.a == room.id then 1 else -1
					open = open or (portal.dir.x * out * side.X + portal.dir.z * out * side.Z) > 0
				end
				if not open then
					at = facing(room.center + side, room.center)
					break
				end
			end
			Figures.corner(room.plan.folk, at, run.world.interact)
			serves(run, stands(run, room.plan.folk, at, run.world.interact))
		end
	end
	if not run.remembers then
		return
	end
	if run.tower.captive ~= "" and run.tower.cage == run.floorNumber then
		hangCage(run)
	end
	local way = run.tower.ways[tostring(run.floorNumber)]
	local prize = way and FolkRules.prizeById[way.prize]
	if prize and prize.relic then
		run.Loot.reliquary(run, run.world.startPosition + Vector3.new(0, -3, -10), 2, 1, `stairs:{run.floorNumber}`)
	end
end

-- Talk ------------------------------------------------------------------------------

-- A line over someone's head, for one climber or for all.
function Folk.say(run, figure, climber, line: string)
	local person = FolkRules.byId[figure.who] or FolkRules.MERCHANT
	for _, other in run.climbersList do
		if not climber or other == climber then
			notify:FireClient(other.player, {
				kind = "say",
				title = person.name,
				line = line,
				color = person.color,
				figure = figure.model,
			})
		end
	end
end

local function lineFor(run, climber, figure): string
	if run.cage and run.cage.figure == figure then
		return FolkRules.byId[figure.who].plea
	end
	climber.met = climber.met or {}
	local first = not climber.met[figure.who]
	climber.met[figure.who] = true
	local rng = Rng.derive("talk", run.seed, run.floorNumber, figure.who, climber.player.UserId)
	return FolkRules.line(figure.who, climber.last, first, rng)
end

-- Ten times a second: greetings, and the Fortune Teller's count.
function Folk.step(run)
	local now = os.clock()
	if run.cat and not run.activeRoom and #run.climbersList > 0 then
		local owner = runState:GetAttribute("Cat")
		local here = false
		for _, climber in run.climbersList do
			here = here or climber.player.UserId == owner
		end
		if not here then
			runState:SetAttribute("Cat", Rng.derive("whose-cat", run.seed, run.floorNumber):pick(run.climbersList).player.UserId)
		end
	end
	for _, climber in run.climbersList do
		if climber.told then
			Folk.count(run, climber)
		end
		local root = Party.root(climber)
		if not root or run.activeRoom then
			continue
		end
		for _, figure in run.figures do
			if figure.heard[climber] or now < (figure.quiet or 0) then
				continue
			end
			local d = root.Position - figure.at
			if d.X * d.X + d.Z * d.Z < TALK_RANGE * TALK_RANGE then
				figure.heard[climber] = true
				Folk.say(run, figure, climber, lineFor(run, climber, figure))
			end
		end
	end
	local cage = run.cage
	if cage and run.activeRoom == cage.room and not cage.called then
		cage.called = true
		Folk.say(run, cage.figure, nil, FolkRules.byId[cage.who].plea)
	end
end

-- Asking them -------------------------------------------------------------------------

local function option(id: string, name: string, description: string, take: string, color: Color3, foot: string?, good: number?)
	return { id = id, name = name, description = description, take = take, color = color, says = foot, good = good }
end

local offers = {}
local acts = {}

local function relicsOf(climber): { string }
	local out = {}
	for _, id in climber.relics do
		if not table.find(out, id) then
			table.insert(out, id)
		end
	end
	return out
end

function offers.tinker(_run, climber, rng)
	local tuned = climber.tuned or {}
	local pool = {}
	for _, id in relicsOf(climber) do
		if not tuned[id] and FolkRules.tuning(id) then
			table.insert(pool, id)
		end
	end
	rng:shuffle(pool)
	local out = {}
	for i = 1, math.min(3, #pool) do
		local relic = Relics.byId[pool[i]]
		table.insert(
			out,
			option(
				relic.id,
				relic.name,
				FolkRules.tuning(relic.id),
				"Tune this one",
				Relics.RARITY_COLOR[relic.rarity],
				"HALF AS STRONG AGAIN",
				1
			)
		)
	end
	return out,
		"Which one shall she work on? She does one a climb.",
		"Nothing here for me yet",
		"Come back with a relic that has a number in it."
end

function acts.tinker(run, climber, id: string)
	if not table.find(climber.relics, id) then
		return false
	end
	climber.tuned = climber.tuned or {}
	climber.tuned[id] = true
	climber.tunedOnce = true
	Party.rebuild(climber)
	tell(climber, "tinker", `{Relics.byId[id].name}, tuned`, FolkRules.tuning(id), "item")
	run.Director.feed(run, climber, `had {Relics.byId[id].name} tuned`, FolkRules.byId.tinker.color)
	return true
end

function offers.mapmaker()
	local color = FolkRules.byId.mapmaker.color
	return {
		option(
			"map",
			"The whole floor",
			"Every room is drawn on your map, the hidden one too. He throws in a bomb for the wall.",
			"Copy the map",
			color
		),
	},
		"He draws faster than the tower moves."
end

function acts.mapmaker(run, climber)
	climber.bombs = math.min(9, climber.bombs + 1)
	run.Director.showMap(run, climber.player)
	Party.publish(climber)
	tell(climber, "mapmaker", "The whole floor is on your map", "The hidden room is behind a cracked wall. +1 bomb", "item")
	return true
end

function offers.nurse(_run, climber, rng)
	local red = Color3.fromHex("ff8f9b")
	local pool = {}
	for _, id in relicsOf(climber) do
		if Relics.byId[id] and Relics.byId[id].rarity ~= "great" then
			table.insert(pool, id)
		end
	end
	rng:shuffle(pool)
	local out = {}
	if climber.hp < climber.stats.max_hp then
		for i = 1, math.min(2, #pool) do
			local relic = Relics.byId[pool[i]]
			table.insert(
				out,
				option(
					relic.id,
					`For your {relic.name}`,
					`She fills every heart, and keeps it. {relic.description}`,
					"Give it up",
					red,
					"FULL HEARTS",
					1
				)
			)
		end
	end
	if climber.hp > 4 then
		table.insert(
			out,
			option(
				"hearts",
				"For two hearts",
				"She takes two hearts out of you, very politely, and opens her cabinet: one of three relics is yours.",
				"Give two hearts",
				GOLD,
				"ONE OF THREE RELICS",
				1
			)
		)
	end
	return out, "The books must balance.", "Nothing to trade", "You need a wound and a relic, or more than two hearts."
end

function acts.nurse(run, climber, id: string, figure)
	if id == "hearts" then
		if climber.hp <= 4 then
			return false
		end
		climber.hp -= 4
		Party.publish(climber)
		run.Loot.offer(run, climber, `{figure.key}:cabinet`, 3, 2, "The Nurse's cabinet")
		return true
	end
	local index = table.find(climber.relics, id)
	if not index then
		return false
	end
	table.remove(climber.relics, index)
	if climber.tuned and not table.find(climber.relics, id) then
		climber.tuned[id] = nil
	end
	Party.rebuild(climber)
	climber.hp = climber.stats.max_hp
	Party.publish(climber)
	tell(climber, "nurse", "Good as new", `She keeps {Relics.byId[id].name}.`, "item")
	return true
end

function offers.toymaker(_run, climber, rng)
	local pool = {}
	for _, item in Items.actives do
		if item.id ~= climber.active and (item.wakes == nil or table.find(climber.woken or {}, item.wakes)) then
			table.insert(pool, item)
		end
	end
	rng:shuffle(pool)
	local held = Items.activeById[climber.active or ""]
	local out = {}
	for i = 1, 3 do
		local item = pool[i]
		table.insert(
			out,
			option(
				item.id,
				item.name,
				item.description,
				if held then "Swap for it" else "Take it",
				item.color,
				`EVERY {item.cooldown} SECONDS`,
				0
			)
		)
	end
	return out, if held then `For your {held.name}, he will give you one of these.` else "Your hands are empty. He cannot bear to see it."
end

function acts.toymaker(_run, climber, id: string)
	local item = Items.activeById[id]
	climber.active = id
	climber.activeWait = 0
	Party.publish(climber)
	tell(climber, nil, item.name, item.description, "item")
	return true
end

function offers.teller(run, climber, rng)
	if climber.told then
		return {}, "", "One fortune at a time", `First: {string.lower(FolkRules.featById[climber.told.id].text)}.`
	end
	local out = {}
	for _, feat in FolkRules.feats(climber.summary, climber.active ~= nil, rng) do
		if feat.id == "giant" and run.floorNumber >= run.lastFloor then
			continue
		end
		table.insert(
			out,
			option(
				feat.id,
				feat.text,
				"Manage it before this climb ends, and a relic and some coins are yours.",
				"This one",
				FolkRules.byId.teller.color,
				`A RELIC AND {FolkRules.FEAT_COINS} COINS`,
				1
			)
		)
	end
	return out, "She turns three cards. Choose the one you will make true."
end

function acts.teller(run, climber, id: string)
	climber.told = FolkRules.tell(id, climber.summary)
	Folk.count(run, climber)
	tell(climber, "teller", "It is told", FolkRules.featById[id].text .. ".", "item")
	return true
end

local function ruleOf(climber)
	for i, curse in climber.curses or {} do
		if Death.CURSES[curse.id] and Death.CURSES[curse.id].rule then
			return curse, i
		end
	end
	return nil
end

function offers.warden(_run, climber, rng)
	local held = ruleOf(climber)
	if held then
		return {}, "", "One rule at a time", Death.curseText(held)
	end
	local out = {}
	for i, rule in rng:shuffle(table.clone(Death.RULES)) do
		if i > 3 then
			break
		end
		table.insert(
			out,
			option(
				rule.id,
				Death.curseName(rule),
				`{Death.curseText(rule)} Until this floor's boss falls.`,
				"Take the rule",
				FolkRules.byId.warden.color,
				"THREE FINE RELICS, PICK ONE",
				1
			)
		)
	end
	return out, "Keep one of these until the boss falls, and choose from three fine relics over its body."
end

function acts.warden(_run, climber, id: string)
	for _, rule in Death.RULES do
		if rule.id == id then
			climber.curses = climber.curses or {}
			table.insert(climber.curses, { id = rule.id, amount = rule.amount })
			Party.rebuild(climber)
			tell(climber, "warden", Death.curseName(rule), Death.curseText(rule), "item")
			return true
		end
	end
	return false
end

-- Opens what someone has for a climber. Each does their work for each
-- climber once a visit; the Tinker once a climb.
function Folk.open(run, climber, figure)
	local who, key = figure.who, figure.key
	local person = FolkRules.byId[who]
	local cabinet = `{key}:cabinet`
	if climber.takenHere[key] or (who == "tinker" and climber.tunedOnce) then
		if climber.offers and climber.offers[cabinet] and not climber.takenHere[cabinet] then
			run.Loot.offer(run, climber, cabinet, 3, 2, "The Nurse's cabinet") -- paid for, not chosen
			return
		end
		tell(climber, who, "That is all for today", "Find me again on another climb.")
		return
	end
	if not climber.book then
		tell(climber, who, "Choose your spellbook first", "")
		return
	end
	local rng = Rng.derive("folk-offer", run.seed, key, climber.player.UserId)
	local list, line, title, why = offers[who](run, climber, rng)
	if #list == 0 then
		tell(climber, who, title, why)
		return
	end
	climber.folkOffer = { figure = figure, list = list }
	offerEvent:FireClient(
		climber.player,
		{ kind = "folk", key = key, title = person.name, line = line, color = person.color, options = list }
	)
end

function Folk.choose(run, climber, key: string, index: number)
	local offer = climber.folkOffer
	if not offer or offer.figure.key ~= key or climber.takenHere[key] or climber.downed or run.phase ~= "play" then
		return
	end
	local picked = offer.list[index]
	if not picked or not table.find(run.figures, offer.figure) then
		return
	end
	climber.folkOffer = nil
	if acts[offer.figure.who](run, climber, picked.id, offer.figure) then
		climber.takenHere[key] = true
		if offer.figure.who ~= "nurse" or picked.id ~= "hearts" then
			local prompt = offer.figure.prompt
			prompt:SetAttribute("Taken", `{prompt:GetAttribute("Taken") or ","}{climber.player.UserId},`)
		end
		local root = Party.root(climber)
		if root then
			run.Spells.fx(
				run,
				{ t = "ring", p = root.Position - Vector3.new(0, 2.5, 0), r = 7, c = FolkRules.byId[offer.figure.who].color }
			)
		end
	end
end

-- The Fortune Teller's feat --------------------------------------------------------------

function Folk.count(run, climber)
	local told = climber.told
	local feat = FolkRules.featById[told.id]
	local done = FolkRules.progress(told, climber.summary)
	local shown = `{feat.text}|{done}|{feat.need}`
	if climber.toldShown ~= shown then
		climber.toldShown = shown
		climber.player:SetAttribute("Feat", shown)
	end
	-- She pays between fights, never in one.
	if done < feat.need or run.activeRoom or run.phase ~= "play" or climber.downed then
		return
	end
	climber.told = nil
	climber.toldShown = nil
	climber.player:SetAttribute("Feat", nil)
	climber.featsPaid = (climber.featsPaid or 0) + 1
	climber.coins += FolkRules.FEAT_COINS
	run.Powers.onCoin(run, climber)
	Party.publish(climber)
	tell(climber, "teller", "The fortune came true", `{feat.text}. +{FolkRules.FEAT_COINS} coins and a relic`, "banner")
	-- It lies where they stand until they choose.
	local root = Party.root(climber)
	run.Loot.gift(
		run,
		climber,
		if root then root.Position else run.world.startPosition,
		3,
		FEAT_BOOST,
		`feat:{run.floorNumber}:{climber.featsPaid}`,
		"The Fortune Teller pays"
	)
end

-- Rooms ----------------------------------------------------------------------------------

function Folk.roomCleared(run, room)
	local cage = run.cage
	if cage and cage.room == room.id and not cage.down then
		cage.down = true
		lower(run, cage)
		local person = FolkRules.byId[cage.who]
		run.Director.announce(run, `{person.name} is in there`, "Break the lock and let them out.", person.color)
		local prompt = promptOn(cage.figure, "Break the lock", person.name, 1)
		prompt.Triggered:Connect(function(player)
			local climber = run.climbers[player]
			if climber and not climber.downed and run.cage == cage then
				prompt:Destroy()
				free(run, cage, climber)
			end
		end)
	end
	if room.plan.type ~= "boss" then
		return
	end
	-- The Old Warden keeps his word.
	for _, climber in run.climbersList do
		local rule, index = ruleOf(climber)
		if rule then
			table.remove(climber.curses, index)
			Party.rebuild(climber)
			tell(climber, "warden", "The rule is kept", "It is lifted, and here is your wage: three fine relics, pick one.", "banner")
			run.Loot.gift(
				run,
				climber,
				room.center + Vector3.new(14, 0, -6),
				3,
				RULE_BOOST,
				`rule:{run.floorNumber}`,
				"The Old Warden's wage"
			)
		end
	end
end

-- The stairs --------------------------------------------------------------------------------

-- Two ways up from a boss's room, once the Mapmaker is free. Nil for the
-- one stair there always was.
function Folk.ways(run)
	if not run.remembers or run.floorNumber >= run.lastFloor or not table.find(run.tower.freed, "mapmaker") then
		return nil
	end
	local climbed = {}
	for _, id in run.floorIds or {} do
		table.insert(climbed, Floors.home(id))
	end
	local ways = FolkRules.ways(run.seed, run.floorNumber + 1, climbed, Waking.themes(run.tower, run.seed))
	for _, way in ways do
		way.floor = Waking.version(run.tower, run.seed, way.floor)
		way.twist = Floors.twistOn(way.floor, way.twist)
	end
	return ways
end

-- What a stair's sign says.
function Folk.sign(way): (string, string, string)
	local twist = Floors.twistById[way.twist]
	return Floors.byId[way.floor].name, if twist then twist.name else "", FolkRules.prizeById[way.prize].name
end

function Folk.take(run, way)
	run.tower.ways[tostring(run.floorNumber + 1)] = way
end

-- Up the chosen stair: its prize, for everyone. (A relic waits on a stone
-- by the stair, built with the floor.)
function Folk.arrive(run)
	local way = run.remembers and run.tower.ways[tostring(run.floorNumber)]
	local prize = way and FolkRules.prizeById[way.prize]
	if not prize then
		return
	end
	for _, climber in run.climbersList do
		climber.coins += prize.coins or 0
		climber.keys = math.min(9, climber.keys + (prize.keys or 0))
		climber.bombs = math.min(9, climber.bombs + (prize.bombs or 0))
		climber.wards = math.min(3, climber.wards + (prize.wards or 0))
		if prize.hearts then
			Party.heal(climber, prize.hearts)
		end
		Party.publish(climber)
		task.delay(1.2, function()
			if run.alive and climber.player.Parent then
				tell(climber, "mapmaker", prize.name, "The stair you chose keeps its word.", "item")
			end
		end)
	end
end

function Folk.clearFloor(run)
	runState:SetAttribute("Cat", nil)
	run.cat = false
	run.figures = {}
	run.cage = nil
	for _, climber in run.climbersList do
		climber.folkOffer = nil
	end
end

-- After the climb --------------------------------------------------------------------------

-- What the next climb will hear about this one.
function Folk.remember(run, climber, profile, won: boolean)
	if run.mode.practice or run.raid then
		return
	end
	local floors = run.floorIds or {}
	local here = Floors.byId[floors[#floors] or ""]
	local beaten = run.bossesBeaten or {}
	local boss = Floors.byId[beaten[#beaten] or ""]
	profile.folk.last = {
		won = won,
		by = if not won and climber.killer then Memory.named(climber.killer.kind) else "",
		floor = if here then here.name else "",
		book = if climber.book then climber.book.name else "",
		beat = if boss then Memory.named(boss.boss.kind) else "",
	}
end

return Folk

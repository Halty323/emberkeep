--!nonstrict
-- Runs a raid inside a climb server: the gate at the start of each wing
-- (books, relic drafts, waiting for everyone), the party's second chances,
-- and what each wing's room asks for. The rules are in Shared/Raids, the
-- wardens in Kinds/Raid.
--
-- RunDirector owns the climb and calls in here where a raid differs.

local AnalyticsService = game:GetService("AnalyticsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Raids = require(Shared.Raids)

local Altar = require(script.Parent.Altar)
local Foes = require(script.Parent.Foes)
local Hazards = require(script.Parent.Hazards)
local Loot = require(script.Parent.Loot)
local Party = require(script.Parent.Party)
local Spells = require(script.Parent.Spells)
local WorldBuilder = require(script.Parent.WorldBuilder)

local Raid = {}

local runState = ReplicatedStorage:WaitForChild("RunState") :: Folder
local notify = Net.event("Notify")
local offerEvent = Net.event("Offer")

local ANSWER = 35 -- seconds to pick a book or a relic
local AWAY = 6 -- and after the first one left unanswered
local ARRIVE = 30 -- how long the gate waits for the rest of the party
local ALONE = 60 -- and for anyone at all
local FALLEN = 2.5 -- seconds a fallen party lies there
local SECOND_WIND = 6 -- half-hearts to try again with, at least

local function tell(player: Player, title: string, line: string)
	notify:FireClient(player, { title = title, line = line, color = Raids.COLOR, kind = "small" })
end

-- What the HUD shows of a raid; nil clears a line.
local function show(name: string, value: any)
	if runState:GetAttribute(name) ~= value then
		runState:SetAttribute(name, value)
	end
end

function Raid.begin(run, difficulty: Raids.Difficulty, party: number)
	run.raid = {
		difficulty = difficulty,
		books = Raids.books(run.seed),
		party = party, -- how many are on their way
		gate = true,
		since = os.clock(), -- when this wing's gate shut
		chances = Raids.CHANCES,
	}
end

-- The gate ----------------------------------------------------------------------

local function startRoom(run)
	return run.world.rooms[run.world.plan.order[1]]
end

local function setGate(run, shut: boolean)
	run.raid.gate = shut
	for _, id in startRoom(run).doors do
		WorldBuilder.setDoor(run.world, id, shut)
	end
end

-- Whether the party may go with only one climber: in Studio, where Nikita
-- tests, or when the others have left since.
local function enough(run): boolean
	return #run.climbersList >= Raids.MIN_PARTY or run.raid.begun or (run.studio and Config.STUDIO_SOLO_RAID)
end

-- The books the others hold, as slots of the week's three.
local function taken(run, climber): ({ number }, { [number]: { string } })
	local slots, names = {}, {}
	for _, other in run.climbersList do
		if other ~= climber and other.bookSlot then
			table.insert(slots, other.bookSlot)
			names[other.bookSlot] = names[other.bookSlot] or {}
			table.insert(names[other.bookSlot], other.player.DisplayName)
		end
	end
	return slots, names
end

local function partySize(run): number
	return math.max(#run.climbersList, if run.raid.begun then 0 else run.raid.party)
end

local function offerBooks(run, climber)
	local slots, names = taken(run, climber)
	local cards = {}
	for slot, book in run.raid.books do
		table.insert(cards, {
			id = book.id,
			name = book.name,
			description = book.description,
			color = book.color,
			kind = book.kind,
			element = book.element,
			pattern = book.pattern,
			damage = book.damage,
			cooldown = book.cooldown,
			held = if names[slot] then table.concat(names[slot], ", ") else nil,
			full = not Raids.mayTake(slots, slot, partySize(run)),
		})
	end
	offerEvent:FireClient(climber.player, {
		kind = "book",
		key = "book",
		options = cards,
		title = "Choose your spellbook",
		line = "Different elements react with each other. The Crown's shield breaks to nothing else.",
	})
end

local function offerDraft(run, climber)
	local pick = climber.drafted + 1
	climber.answerBy = os.clock() + (if climber.away then AWAY else ANSWER)
	Loot.offer(run, climber, `draft:{pick}`, Raids.DRAFT_OFFERS, 1, `Relic draft · {pick} of {climber.draftSize}`)
end

local function afterDraft(run, climber)
	if climber.drafted < climber.draftSize then
		offerDraft(run, climber)
	else
		climber.answerBy = nil
	end
end

-- A climber arrives: a book first, then the draft.
function Raid.join(run, climber)
	climber.drafted = 0
	climber.draftSize = Raids.picks(run.floorNumber)
	climber.answerBy = os.clock() + ANSWER
	offerBooks(run, climber)
end

local function takeBook(run, climber, slot: number)
	climber.bookSlot = slot
	Party.setBook(climber, run.raid.books[slot])
	for _, other in run.climbersList do
		if not other.book then
			offerBooks(run, other) -- the cards say who took what
		end
	end
	afterDraft(run, climber)
end

function Raid.chooseBook(run, climber, slot: number)
	if climber.book or not run.raid.books[slot] then
		return
	end
	local slots, names = taken(run, climber)
	if not Raids.mayTake(slots, slot, partySize(run)) then
		tell(climber.player, `{table.concat(names[slot], " and ")} carries that book`, "Take another: two elements react, and one can't.")
		offerBooks(run, climber)
		return
	end
	takeBook(run, climber, slot)
end

-- A relic was picked from an offer.
function Raid.chose(run, climber, key: string)
	if climber.drafted and key == `draft:{climber.drafted + 1}` and climber.takenHere[key] then
		climber.drafted += 1
		afterDraft(run, climber)
	end
end

-- Answers for someone who has not.
local function answerFor(run, climber)
	climber.away = true
	offerEvent:FireClient(climber.player, { kind = "close" })
	if not climber.book then
		local slots = taken(run, climber)
		for slot = 1, Raids.BOOKS do
			if Raids.mayTake(slots, slot, partySize(run)) then
				takeBook(run, climber, slot)
				return
			end
		end
		return
	end
	local key = `draft:{climber.drafted + 1}`
	Loot.choose(run, climber, key, 1)
	if not climber.takenHere[key] then
		climber.takenHere[key] = true -- nothing left to offer
	end
	Raid.chose(run, climber, key)
end

-- What a climber has as the wing begins, to begin it with again.
local KEPT = { "coins", "keys", "bombs", "wards", "active", "activeWait", "hp" }
local function remember(climber)
	local snap =
		{ relics = table.clone(climber.relics), curses = table.clone(climber.curses or {}), taken = table.clone(climber.takenHere) }
	for _, key in KEPT do
		snap[key] = climber[key]
	end
	climber.snap = snap
end

local function openGate(run)
	run.raid.begun = true
	run.raid.wingBegan = run.raid.wingBegan or os.clock()
	for _, climber in run.climbersList do
		remember(climber)
	end
	setGate(run, false)
	show("Gate", nil)
	run.Director.announce(run, "The gate opens", "", Raids.COLOR)
end

local function tickGate(run)
	local raid = run.raid
	local now = os.clock()
	local waiting = {}
	for _, climber in run.climbersList do
		if climber.answerBy then
			table.insert(waiting, climber.player.DisplayName)
			if now >= climber.answerBy then
				answerFor(run, climber)
			end
		end
	end
	local waited = now - raid.since
	local here = #run.climbersList
	if here == 0 then
		return
	end
	if not enough(run) then
		show("Gate", "Nobody raids alone. Waiting for the others to arrive.")
		if waited >= ALONE then
			local player = run.climbersList[1].player
			notify:FireClient(player, {
				title = "Nobody else came",
				line = "A raid takes two or more. Back to the Hearth.",
				color = Raids.COLOR,
				kind = "banner",
			})
			raid.since = now
			run.Director.leave(run, player, "lobby")
		end
		return
	end
	local missing = raid.party - here
	if #waiting > 0 then
		show("Gate", `The gate opens when everyone is ready. Waiting for {table.concat(waiting, ", ")}.`)
	elseif missing > 0 and waited < ARRIVE then
		show("Gate", `Waiting for {missing} more to arrive.`)
	else
		openGate(run)
	end
end

-- Falling ------------------------------------------------------------------------------

-- The spot outside a room's door, on the side the party came from.
local function outside(run, room): Vector3?
	local plan = run.world.plan
	for _, id in room.doors do
		local portal = plan.portals[id]
		local other = if portal.a == room.id then portal.b else portal.a
		if plan.rooms[other].depth < room.plan.depth then
			local door = run.world.doors[id].shut.Position
			for _, way in { 1, -1 } do
				local at = door + Vector3.new(portal.dir.x, 0, portal.dir.z) * way * 10
				if WorldBuilder.roomAt(run.world, at) == other then
					return Vector3.new(at.X, run.world.origin.Y, at.Z)
				end
			end
		end
	end
	return nil
end

local function stand(climber, least: number)
	climber.downed = false
	climber.rekindle = 0
	climber.hp = math.min(climber.stats.max_hp, math.max(climber.hp, least))
	climber.graceUntil = os.clock() + 3
	Party.rebuild(climber)
end

-- The room as it was before the fight, and the party at its door.
local function resetFight(run)
	local room = run.activeRoom and run.world.rooms[run.activeRoom]
	Altar.fightLost(run)
	Foes.clearAll(run)
	Spells.clearAll(run)
	show("Remaining", nil)
	show("BossName", nil)
	local at = nil
	if room then
		Raid.fightOver(run, room)
		run.activeRoom = nil
		run.roomState[room.id] = nil
		for _, id in room.doors do
			WorldBuilder.setDoor(run.world, id, false)
		end
		for _, lantern in room.lanterns do
			if lantern.burning ~= lantern.first then
				WorldBuilder.setLantern(lantern, lantern.first)
			end
		end
		run.residue:clearRoom(room)
		Hazards.layRoom(run, room)
		at = outside(run, room)
	end
	for i, climber in run.climbersList do
		stand(climber, math.max(SECOND_WIND, climber.hpBefore or 0))
		local character = climber.player.Character
		if character and at then
			character:PivotTo(CFrame.new(at + Vector3.new((i % 2) * 5 - 2.5, 3, (i // 2) * 5 - 5)))
		end
	end
end

-- The wing from its first room, with what everyone brought to it.
local function restartWing(run)
	for _, climber in run.climbersList do
		local snap = climber.snap
		if snap then
			for _, key in KEPT do
				climber[key] = snap[key]
			end
			climber.relics = table.clone(snap.relics)
			climber.curses = table.clone(snap.curses)
			climber.takenHere = table.clone(snap.taken)
			climber.offers = {}
			climber.trial = nil
		end
		stand(climber, SECOND_WIND)
		offerEvent:FireClient(climber.player, { kind = "close" })
	end
	run.Director.toFloor(run, run.floorNumber)
end

-- The whole party is down. A second chance starts the fight over; without
-- one, the wing starts over. Nobody is ever sent home.
function Raid.fell(run)
	local raid = run.raid
	run.phase = "ending"
	local last = raid.chances <= 0
	raid.chances = math.max(0, raid.chances - 1)
	local first = run.climbersList[1]
	local room = run.activeRoom and run.world.rooms[run.activeRoom]
	if first then
		-- Which fight and what blow, so a mechanic that stops too many parties
		-- can be found.
		pcall(function()
			AnalyticsService:LogCustomEvent(first.player, "RaidWipe", 1, {
				[Enum.AnalyticsCustomFieldKeys.CustomField01.Name] = `{raid.difficulty.id} {run.floorNumber}`,
				[Enum.AnalyticsCustomFieldKeys.CustomField02.Name] = if room then `{room.plan.type} {room.id}` else "path",
				[Enum.AnalyticsCustomFieldKeys.CustomField03.Name] = first.lastHarm or "",
			})
		end)
	end
	run.Director.announce(
		run,
		"The party has fallen",
		if last
			then "No second chances left. The wing begins again."
			elseif raid.chances == 0 then "That was the last second chance: fall again and the wing begins again."
			elseif raid.chances == 1 then "One more second chance in this wing."
			else `{raid.chances} second chances left in this wing.`,
		Color3.fromHex("e0a18b")
	)
	task.delay(FALLEN, function()
		if not run.alive or run.phase ~= "ending" or #run.climbersList == 0 then
			return
		end
		if last then
			restartWing(run)
		else
			resetFight(run)
			show("Chances", raid.chances)
			run.phase = "play"
		end
	end)
end

-- A wing begins, or begins again ----------------------------------------------------

-- A way out at any time, for one: what is cleared stays cleared.
function Raid.wayHome(run, at: Vector3)
	local post = Instance.new("Part")
	post.Name = "WayHome"
	post.Anchored = true
	post.Size = Vector3.new(2.4, 5, 2.4)
	post.CFrame = CFrame.new(at + Vector3.new(0, 2.5, 0))
	post.Color = Color3.fromHex("4a4456")
	post.Material = Enum.Material.Slate
	local flame = Instance.new("Part")
	flame.Name = "HomeLight"
	flame.Anchored = true
	flame.CanCollide = false
	flame.CanQuery = false
	flame.Shape = Enum.PartType.Ball
	flame.Size = Vector3.one * 1.6
	flame.CFrame = CFrame.new(at + Vector3.new(0, 6, 0))
	flame.Color = Raids.COLOR
	flame.Material = Enum.Material.Neon
	flame.Parent = post
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Leave the raid"
	prompt.ObjectText = "Cleared wings stay cleared"
	prompt.HoldDuration = 1.5
	prompt.MaxActivationDistance = 9
	prompt.RequiresLineOfSight = false
	prompt.Parent = post
	prompt.Triggered:Connect(function(player)
		if run.phase == "play" and not run.activeRoom then
			run.Director.depart(run, player)
		end
	end)
	post.Parent = run.world.interact
end

function Raid.floorBuilt(run)
	local raid = run.raid
	if raid.wing ~= run.floorNumber then
		raid.wing = run.floorNumber
		raid.wingBegan = nil -- a wing begun again is still on its first clock
	end
	Raid.wayHome(run, startRoom(run).center + Vector3.new(-14, 0, 14))
	raid.since = os.clock()
	raid.chances = Raids.CHANCES
	show("Raid", raid.difficulty.id)
	show("Chances", raid.chances)
	setGate(run, true)
end

-- A fight begins: what they had going in is theirs again if they fall.
function Raid.fightBegan(run)
	for _, climber in run.climbersList do
		climber.hpBefore = climber.hp
	end
end

-- However a fight ended: nothing of it is left on the screen or the floor.
function Raid.fightOver(_run, room)
	for _, name in { "BossNote", "Boss2Name", "Boss2HP", "Boss2MaxHP" } do
		show(name, nil)
	end
	room.sungUntil, room.lostAt = nil, nil
	if room.shrink > 0 then
		WorldBuilder.raiseTiles(room)
	end
end

-- Lanterns that must burn together ----------------------------------------------------

local SONG_LASTS = 14 -- seconds the lanterns burn once they are all lit

local function snuffAll(run, room)
	for _, lantern in room.lanterns do
		run.Director.snuff(run, room, lantern)
	end
end

local function tickVerse(run, room)
	local now = os.clock()
	local need = room.plan.verse
	if room.sungUntil then
		if now < room.sungUntil then
			show("BossNote", `Strike while the lanterns burn: {math.ceil(room.sungUntil - now)}`)
			return
		end
		room.sungUntil = nil
		snuffAll(run, room)
	end
	local lit = {}
	for _, lantern in room.lanterns do
		if lantern.burning then
			table.insert(lit, lantern.litAt or now)
		end
	end
	local up = 0
	for _, climber in run.climbersList do
		up += if climber.downed then 0 else 1
	end
	local verse = Raids.verse(lit, need, Raids.window(up), now)
	if verse == "sung" then
		room.sungUntil = now + SONG_LASTS
		for _, lantern in room.lanterns do
			Spells.fx(run, { t = "ring", p = lantern.position, r = 10, c = Color3.fromHex("ffcf7a") })
		end
	elseif verse == "lost" then
		room.lostAt = now
		snuffAll(run, room)
		lit = {}
	end
	show("BossNote", `Light the lanterns together: {#lit} of {need}`)
end

-- A floor that falls ----------------------------------------------------------------------

function Raid.dropRing(run, room, ring: number)
	WorldBuilder.dropRing(room, ring)
	-- What lay on the floor goes with it.
	if run.residue then
		for _, t in run.residue:roomTiles(room) do
			if not WorldBuilder.inside(run.world, room, run.residue:center(t[1], t[2]), 0) then
				run.residue:setTile(t[1], t[2], "")
			end
		end
	end
end

-- Whoever falls is back on what is left of the floor, a heart poorer.
local function catch(run, room)
	for _, climber in run.climbersList do
		local root = Party.root(climber)
		if root and root.Position.Y < run.world.origin.Y - 5 then
			local from = root.Position - room.center
			local reach = Config.CELL - room.shrink - 6
			local character = climber.player.Character
			character:PivotTo(
				CFrame.new(room.center + Vector3.new(math.clamp(from.X, -reach, reach), 4, math.clamp(from.Z, -reach, reach)))
			)
			root.AssemblyLinearVelocity = Vector3.zero
			run.Director.hurtClimber(run, climber, 2, "the fall")
		end
	end
end

function Raid.step(run)
	local room = run.activeRoom and run.world.rooms[run.activeRoom]
	if room and room.plan.verse then
		tickVerse(run, room)
	end
	if room and room.shrink > 0 then
		catch(run, room)
	end
	if run.raid.gate then
		tickGate(run)
	end
end

function Raid.clear()
	for _, name in { "Raid", "Chances", "Gate", "BossNote", "Boss2Name", "Boss2HP", "Boss2MaxHP" } do
		show(name, nil)
	end
end

return Raid

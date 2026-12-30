--!nonstrict
-- Death's altar and its trials, ported from main.gd (open_bargain,
-- seal_bargain) and scripts/items/death_trials.gd.
--
-- Each climber deals with Death once per altar, for their own offers. A
-- curse is paid at once; a trial holds the curse back until it is won or
-- lost. Trials fought at once seal Death's room; friends inside may fight
-- beside the challenger (Roblox co-op, where Godot made them watch), but
-- Death faces one challenger at a time.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Death = require(Shared.Death)
local Forge = require(Shared.Forge)
local Net = require(Shared.Net)
local Pages = require(Shared.Pages)
local Relics = require(Shared.Relics)
local Rng = require(Shared.Rng)
local Woven = require(Shared.Woven)

local PageStand = require(script.Parent.PageStand)
local Party = require(script.Parent.Party)
local WorldBuilder = require(script.Parent.WorldBuilder)

local Altar = {}

local S = Config.STUDS_PER_METRE
local notify = Net.event("Notify")
local offerEvent = Net.event("Offer")

local GRACE = 1.6
local CATCH = 1.05 * S

local function tell(climber, title: string, line: string, kind: string?)
	notify:FireClient(climber.player, { title = title, line = line, color = Death.COLOR, kind = kind or "item" })
end

local function setDoors(run, room, closed: boolean)
	for _, portalId in room.doors do
		WorldBuilder.setDoor(run.world, portalId, closed)
	end
end

local function offerCard(run, offer, climber)
	local curse = `{Death.curseName(offer.curse)}: {Death.curseText(offer.curse)}`
	local trial = `{Death.trialName(offer.trial)}: {Death.trialText(offer.trial)}`
	if offer.kind == "book" then
		local book = Forge.lookup(offer.id)
		return {
			name = book.name,
			description = book.description or "A spellbook forged in the dark.",
			color = book.color,
			tag = "Dark-forged spellbook",
			rarity = "dark",
			book = book.id,
			curse = curse,
			trial = trial,
		}
	end
	if offer.kind == "page" then
		local page = Pages.read(offer.id)
		local made = Forge.lay(climber.book, page.line, page.root, true)
		local becomes = if made then `Your book becomes {made.name}, and hits {Forge.DARK_PAGE_BOOST}% harder.` else ""
		return {
			name = `Dark page: {string.lower(Woven.LINE_NAMES[page.line])}`,
			description = `{Pages.say(page)}. {becomes}`,
			color = Death.COLOR,
			tag = "Torn from another's book",
			rarity = "dark",
			book = if made then made.id else nil,
			curse = curse,
			trial = trial,
		}
	end
	local relic = Relics.byId[offer.id]
	return {
		name = relic.name,
		description = relic.description,
		color = Relics.RARITY_COLOR[relic.rarity],
		tag = run.Loot.gauge(climber, offer.id) or relic.tag,
		rarity = relic.rarity,
		curse = curse,
		trial = trial,
	}
end

-- The altar: a low black stone with a cold flame, and Death behind it.
function Altar.build(run, room)
	local at = room.center
	local stone = Instance.new("Part")
	stone.Name = "Altar"
	stone.Anchored = true
	stone.Size = Vector3.new(6, 3.4, 4.4)
	stone.CFrame = CFrame.new(at + Vector3.new(0, 1.7, 0))
	stone.Color = Color3.fromHex("1e1a22")
	stone.Material = Enum.Material.Basalt
	local cap = Instance.new("Part")
	cap.Name = "Cap"
	cap.Anchored = true
	cap.CanCollide = false
	cap.Size = Vector3.new(7, 0.4, 5.4)
	cap.CFrame = CFrame.new(at + Vector3.new(0, 3.6, 0))
	cap.Color = Color3.fromHex("3a2a3e")
	cap.Material = Enum.Material.Slate
	cap.Parent = stone
	local flame = Instance.new("Part")
	flame.Name = "ColdFlame"
	flame.Anchored = true
	flame.CanCollide = false
	flame.Shape = Enum.PartType.Ball
	flame.Size = Vector3.new(1, 1.6, 1)
	flame.CFrame = CFrame.new(at + Vector3.new(0, 4.6, 0))
	flame.Color = Color3.fromHex("9b74c9")
	flame.Material = Enum.Material.Neon
	flame.Parent = stone
	local light = Instance.new("PointLight")
	light.Color = Color3.fromHex("9b74c9")
	light.Range = 22
	light.Brightness = 1.6
	light.Parent = flame
	-- Death: a tall hooded shape, and two pale points where eyes would be.
	local robe = Instance.new("Part")
	robe.Name = "Death"
	robe.Anchored = true
	robe.CanCollide = false
	robe.Size = Vector3.new(4.6, 11, 2.6)
	robe.CFrame = CFrame.new(at + Vector3.new(0, 5.5, -6))
	robe.Color = Color3.fromHex("120e16")
	robe.Material = Enum.Material.Fabric
	robe.Parent = stone
	for _, x in { -0.6, 0.6 } do
		local eye = Instance.new("Part")
		eye.Name = "Eye"
		eye.Anchored = true
		eye.CanCollide = false
		eye.Shape = Enum.PartType.Ball
		eye.Size = Vector3.one * 0.35
		eye.CFrame = CFrame.new(at + Vector3.new(x, 9.6, -4.65))
		eye.Color = Death.COLOR
		eye.Material = Enum.Material.Neon
		eye.Parent = stone
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Bargain with Death"
	prompt.ObjectText = "Dark altar"
	prompt.HoldDuration = 0.8
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt:SetAttribute("Taken", ",")
	prompt.Parent = stone
	stone.Parent = run.world.interact
	local key = `dark:{run.floorNumber}:{room.id}`
	prompt.Triggered:Connect(function(player)
		local climber = run.climbers[player]
		if not climber or climber.downed then
			return
		end
		if climber.takenHere[key] then
			tell(climber, "Death has dealt with you", "", "small")
			return
		end
		local offers =
			Death.offers(run.seed, run.floorNumber, room.id, player.UserId, climber.relics, player:GetAttribute("Level") or 1, climber.book)
		climber.offers = climber.offers or {}
		climber.offers[key] = { bargain = offers, prompt = prompt, room = room }
		local cards = {}
		for _, offer in offers do
			table.insert(cards, offerCard(run, offer, climber))
		end
		offerEvent:FireClient(player, { kind = "bargain", key = key, options = cards, title = "Death's bargain" })
	end)
end

-- A curse for the rest of the climb.
function Altar.addCurse(climber, curse)
	climber.curses = climber.curses or {}
	table.insert(climber.curses, { id = curse.id, amount = curse.amount })
	Party.rebuild(climber)
end

local function challengerIn(run, room)
	for _, c in run.climbersList do
		if c.trial and c.trial.state == "running" and Death.AT_ONCE[c.trial.kind] and c.trial.room == room then
			return c
		end
	end
	return nil
end

-- Seals one bargain: what is taken is the climber's at once; the price is
-- a curse now, or a trial that holds the curse back.
function Altar.seal(run, climber, key: string, index: number, price: string)
	local pending = climber.offers and climber.offers[key]
	if not pending or not pending.bargain or climber.takenHere[key] then
		return
	end
	local offer = pending.bargain[index]
	if not offer or (price ~= "curse" and price ~= "trial") then
		return
	end
	if price == "trial" then
		if climber.trial then
			return tell(climber, "You already owe Death a trial", "Finish it first, or pay with a curse.", "small")
		end
		local other = challengerIn(run, pending.room)
		if other and Death.AT_ONCE[offer.trial] then
			return tell(climber, "Death is busy", `Wait until {other.player.DisplayName}'s trial is done.`, "small")
		end
	end
	local page = if offer.kind == "page" then Pages.read(offer.id) else nil
	if page and not PageStand.lay(run, climber, page) then
		return -- nothing taken, nothing owed
	end
	climber.takenHere[key] = true
	climber.offers[key] = nil
	local taken
	if offer.kind == "book" then
		local book = Forge.lookup(offer.id)
		Party.setBook(climber, book)
		taken = book.name
	elseif page then
		taken = `Dark page: {string.lower(Woven.LINE_NAMES[page.line])}`
	else
		run.Director.giveRelic(run, climber, offer.id)
		taken = Relics.byId[offer.id].name
	end
	local taker = pending.prompt:GetAttribute("Taken") or ","
	pending.prompt:SetAttribute("Taken", `{taker}{climber.player.UserId},`)
	run.Spells.fx(run, { t = "shake", m = 0.2, p = pending.room.center })
	climber.summary.bargains = (climber.summary.bargains or 0) + 1
	if price == "curse" then
		Altar.addCurse(climber, offer.curse)
		run.Director.feed(run, climber, `took Death's curse: {Death.curseName(offer.curse)}`, Color3.fromHex("cdb6ef"))
		tell(climber, `{taken} · {Death.curseName(offer.curse)}`, `{Death.curseText(offer.curse)} For the rest of the climb.`)
	else
		run.Director.feed(run, climber, `faces a trial: {Death.trialName(offer.trial)}`, Color3.fromHex("cdb6ef"))
		Altar.begin(run, climber, offer.trial, offer.curse, pending.room)
	end
end

-- Trials ----------------------------------------------------------------------

function Altar.begin(run, climber, kind: string, curse, room)
	climber.trial = { kind = kind, curse = curse, room = room, state = "waiting", foes = {}, wisps = {}, wave = 0, caught = 0 }
	if Death.AT_ONCE[kind] then
		Altar.start(run, climber)
	else
		tell(climber, Death.trialName(kind), Death.trialText(kind))
	end
	Altar.publish(climber)
end

function Altar.start(run, climber)
	local trial = climber.trial
	trial.state = "running"
	trial.clock = Death.TRIALS[trial.kind].time
	trial.grace = GRACE
	if trial.kind == "last_breath" then
		trial.hp = climber.hp
		climber.hp = math.min(climber.hp, 1)
		Party.publish(climber)
	end
	if Death.AT_ONCE[trial.kind] then
		setDoors(run, trial.room, true)
		local line = Death.trialText(trial.kind)
		if #run.climbersList > 1 then
			line ..= " Friends in the room may fight beside you."
		end
		tell(climber, Death.trialName(trial.kind), line)
	end
end

local function waveSize(run): number
	return 3 + run.depth // 2
end

-- Raises a trial's foes around its challenger.
local function raise(run, climber, op: string)
	local trial = climber.trial
	local root = Party.root(climber)
	local center = if root then root.Position else trial.room.center
	local rng = Rng.derive("trial", run.seed, trial.room.id, climber.player.UserId, trial.kind, trial.wave)
	local roster = {}
	for _, entry in run.Foes.rosterFor(run) do
		if entry.kind ~= "rootling" and not entry.guest then
			table.insert(roster, entry)
		end
	end
	local function around(near: number, far: number): Vector3
		for _ = 1, 8 do
			local angle = rng:float(0, math.pi * 2)
			local p = center + Vector3.new(math.cos(angle), 0, math.sin(angle)) * rng:float(near, far) * S
			if WorldBuilder.inside(run.world, trial.room, p, 4) then
				return p
			end
		end
		return WorldBuilder.randomPoint(run.world, trial.room, rng, 6)
	end
	if op == "champion" then
		local pick = if #roster > 0 then roster[rng:int(1, #roster)].kind else "brute"
		local foe = run.Foes.spawn(run, pick, trial.room, around(4.5, 6.5), nil)
		run.Foes.makeElite(run, foe, ({ "gilded", "volatile", "warded" })[rng:int(1, 3)], nil)
		foe.maxHp *= 2.6 + 0.3 * run.depth
		foe.hp = foe.maxHp
		run.Spells.fx(run, { t = "burst", p = foe.position + Vector3.new(0, 2, 0), c = Death.COLOR, n = 16 })
		table.insert(trial.foes, foe)
		trial.pending = true
		return
	end
	local count = if op == "wave" then waveSize(run) else 2 + run.depth // 2
	for _, entry in run.Foes.compose(roster, run.Foes.eliteChance(run), count, rng) do
		local foe = run.Foes.spawn(run, entry.kind, trial.room, around(3.5, 6.5), nil)
		if entry.elite ~= "" and entry.elite ~= "twinned" and entry.elite ~= "twinned-mate" then
			run.Foes.makeElite(run, foe, entry.elite, nil)
		end
		run.Spells.fx(run, { t = "burst", p = foe.position + Vector3.new(0, 2, 0), c = Death.COLOR, n = 10 })
		table.insert(trial.foes, foe)
	end
	-- Hunters only hunt; a wave owes its fall to the challenger.
	trial.pending = op ~= "hunters"
end

local function banish(run, trial)
	for _, foe in trial.foes do
		run.Foes.banish(run, foe)
	end
	trial.foes = {}
	for _, wisp in trial.wisps do
		wisp.part:Destroy()
	end
	trial.wisps = {}
end

local function scatterWisps(run, climber)
	local trial = climber.trial
	local rng = Rng.derive("wisps", run.seed, trial.room.id, climber.player.UserId)
	for _ = 1, Death.WISPS do
		local spot = WorldBuilder.randomPoint(run.world, trial.room, rng, 6)
		local wisp = Instance.new("Part")
		wisp.Name = "SoulWisp"
		wisp.Anchored = true
		wisp.CanCollide = false
		wisp.CanQuery = false
		wisp.Shape = Enum.PartType.Ball
		wisp.Size = Vector3.one * 1.1
		wisp.Material = Enum.Material.Neon
		wisp.Color = Color3.fromHex("efe9ff")
		wisp.Transparency = 0.15
		local glow = Instance.new("PointLight")
		glow.Color = Death.COLOR
		glow.Range = 9
		glow.Brightness = 1.2
		glow.Parent = wisp
		local home = Vector3.new(spot.X, run.world.origin.Y + 3, spot.Z)
		wisp.CFrame = CFrame.new(home)
		wisp.Parent = run.world.folder
		table.insert(trial.wisps, { part = wisp, home = home, phase = rng:float(0, math.pi * 2) })
	end
end

local function finish(run, climber)
	local trial = climber.trial
	local sealed = trial.state == "running" and Death.AT_ONCE[trial.kind]
	banish(run, trial)
	climber.trial = nil
	if sealed and not challengerIn(run, trial.room) then
		setDoors(run, trial.room, false)
	end
	Altar.publish(climber)
	return trial
end

function Altar.succeed(run, climber)
	local trial = finish(run, climber)
	if trial.hp then
		climber.hp = math.clamp(trial.hp, 1, climber.stats.max_hp)
	end
	climber.summary.trialsWon = (climber.summary.trialsWon or 0) + 1
	Party.publish(climber)
	tell(climber, "Death keeps its word", "The trial is won. No curse falls.")
end

function Altar.fail(run, climber, reason: string)
	local trial = finish(run, climber)
	Altar.addCurse(climber, trial.curse)
	if trial.hp then
		climber.hp = math.clamp(trial.hp, 1, climber.stats.max_hp)
	end
	Party.publish(climber)
	run.Spells.fx(run, { t = "shake", m = 0.15, p = trial.room.center })
	tell(climber, `The curse falls · {Death.curseName(trial.curse)}`, `{reason} {Death.curseText(trial.curse)}`)
end

-- A fall during a trial fought at once fails the trial instead of putting
-- the challenger down. Returns true when it caught the fall.
function Altar.catchFall(run, climber): boolean
	local trial = climber.trial
	if not trial or trial.state ~= "running" or not Death.AT_ONCE[trial.kind] then
		return false
	end
	local rekindle = trial.hp == nil
	Altar.fail(run, climber, "You fell.")
	if rekindle then
		climber.hp = math.min(climber.stats.max_hp, 2)
	end
	climber.graceUntil = os.clock() + 2
	Party.publish(climber)
	return true
end

function Altar.onDash(run, climber)
	local trial = climber.trial
	if trial and trial.kind == "no_dash" and trial.state == "running" then
		Altar.fail(run, climber, "You dashed.")
	end
end

-- No dashing waits for the next fight to shut its doors.
function Altar.fightBegan(run, room)
	for _, climber in run.climbersList do
		local trial = climber.trial
		if trial and trial.kind == "no_dash" and trial.state == "waiting" then
			trial.state = "running"
			trial.fight = room.id
			tell(climber, "No dashing", "The fight begins. Death is watching your feet.", "small")
			Altar.publish(climber)
		end
	end
end

-- The party fell and will fight again: so does the trial.
function Altar.fightLost(run)
	for _, climber in run.climbersList do
		local trial = climber.trial
		if trial and trial.kind == "no_dash" and trial.state == "running" then
			trial.state = "waiting"
			trial.fight = nil
			Altar.publish(climber)
		end
	end
end

function Altar.roomCleared(run, room)
	for _, climber in run.climbersList do
		local trial = climber.trial
		if trial and trial.kind == "no_dash" and trial.state == "running" and trial.fight == room.id then
			Altar.succeed(run, climber)
		end
	end
end

-- The trial's line for the top of the screen.
function Altar.line(climber): string
	local trial = climber.trial
	if not trial then
		return ""
	end
	local title = string.upper(Death.trialName(trial.kind))
	if trial.state ~= "running" then
		return `{title} · AT YOUR NEXT FIGHT`
	end
	if (trial.grace or 0) > 0 then
		return `{title} · DEATH IS WATCHING`
	end
	local seconds = math.max(0, math.ceil(trial.clock or 0))
	if trial.kind == "waves" then
		return `{title} · WAVE {trial.wave} / {Death.WAVES} · {seconds} s`
	elseif trial.kind == "quarry" then
		return `{title} · {seconds} s`
	elseif trial.kind == "harvest" then
		return `{title} · {trial.caught} / {Death.WISPS} · {seconds} s`
	elseif trial.kind == "no_dash" then
		return `{title} · DO NOT DASH`
	end
	return `{title} · SURVIVE THE WAVE`
end

function Altar.publish(climber)
	local line = Altar.line(climber)
	if climber.player:GetAttribute("TrialLine") ~= line then
		climber.player:SetAttribute("TrialLine", line)
	end
end

local function cleared(trial): boolean
	for _, foe in trial.foes do
		if foe.alive then
			return false
		end
	end
	return true
end

function Altar.step(run, dt: number)
	for _, climber in run.climbersList do
		local trial = climber.trial
		if not trial or trial.state ~= "running" or trial.kind == "no_dash" then
			continue
		end
		if not climber.player.Parent then
			finish(run, climber)
			continue
		end
		if trial.grace > 0 then
			trial.grace -= dt
			if trial.grace <= 0 then
				if trial.kind == "waves" then
					trial.wave = 1
					raise(run, climber, "wave")
				elseif trial.kind == "quarry" then
					raise(run, climber, "champion")
				elseif trial.kind == "harvest" then
					scatterWisps(run, climber)
					raise(run, climber, "hunters")
				else
					raise(run, climber, "wave")
				end
			end
			Altar.publish(climber)
			continue
		end
		if Death.TRIALS[trial.kind].time > 0 then
			trial.clock -= dt
			if trial.clock <= 0 then
				Altar.fail(run, climber, "Time ran out.")
				continue
			end
		end
		if trial.kind == "harvest" then
			local root = Party.root(climber)
			local now = os.clock()
			for i = #trial.wisps, 1, -1 do
				local wisp = trial.wisps[i]
				local phase = wisp.phase + now * 0.9
				local at = wisp.home + Vector3.new(math.cos(phase) * 0.7 * S, math.sin(phase * 1.7) * 0.5, math.sin(phase) * 0.5 * S)
				wisp.part.CFrame = CFrame.new(at)
				if root and Vector3.new(at.X - root.Position.X, 0, at.Z - root.Position.Z).Magnitude < CATCH + 1.5 then
					trial.caught += 1
					run.Spells.fx(run, { t = "burst", p = at, c = Death.COLOR, n = 8 })
					wisp.part:Destroy()
					table.remove(trial.wisps, i)
				end
			end
			if trial.caught >= Death.WISPS then
				Altar.succeed(run, climber)
				continue
			end
		elseif trial.pending and cleared(trial) then
			trial.pending = false
			trial.foes = {}
			if trial.kind == "waves" and trial.wave < Death.WAVES then
				trial.wave += 1
				raise(run, climber, "wave")
				tell(climber, `Wave {trial.wave} of {Death.WAVES}`, "Death raises more.", "small")
			else
				Altar.succeed(run, climber)
				continue
			end
		end
		Altar.publish(climber)
	end
end

-- Leaving a floor in the middle of a trial fought at once loses it; a
-- trial that waits for the next fight comes along.
function Altar.leaveFloor(run)
	for _, climber in run.climbersList do
		local trial = climber.trial
		if trial and Death.AT_ONCE[trial.kind] then
			Altar.fail(run, climber, "You left Death's room.")
		elseif trial and trial.kind == "no_dash" and trial.state == "running" then
			-- The fight it was watching is gone with the floor: it waits again.
			trial.state = "waiting"
			trial.fight = nil
			Altar.publish(climber)
		end
	end
end

return Altar

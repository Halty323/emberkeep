--!nonstrict
-- What the reworked relics do, and those that cut both ways (Shared/Relics,
-- `both`). Relics that bend the spell itself are in Shared/Bends and
-- Shared/Stats; here is everything that answers to the room, the purse, the
-- pickups, the hearts and the clock.
--
-- Every rule is a stat on the relic. Powers, Party, Loot and the director
-- call in at the moment each one answers.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local Relics = require(Shared.Relics)

local Gifts = require(script.Parent.Gifts)
local Party = require(script.Parent.Party)

local Rules = {}

local S = Config.STUDS_PER_METRE
local notify = Net.event("Notify")

local HONEY = Color3.fromHex("ffc545")
local EMBER = Color3.fromHex("ffb070")

local function has(climber, stat: string): boolean
	return (climber.stats[stat] or 0) > 0
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function word(run, at: Vector3, text: string, color: Color3)
	table.insert(run.hitQueue, { p = at + Vector3.new(0, 4, 0), r = text, c = color })
end

local function tell(climber, title: string, line: string, color: Color3)
	notify:FireClient(climber.player, { title = title, line = line, color = color, kind = "small" })
end

local function thing(run, name: string, size: Vector3, color: Color3, material: Enum.Material, at: CFrame): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = size
	p.Color = color
	p.Material = material
	p.CFrame = at
	p.Parent = run.world.folder
	return p
end

-- The room a fight is in, or the Training Yard's hall, where it always is.
function Rules.fightRoom(run)
	return run.world.rooms[run.activeRoom or run.yardRoom or ""]
end

-- Casting -------------------------------------------------------------------------

Rules.SQUEEZE = 5 -- Blood Orange: casts
Rules.SQUEEZED = 2 -- and how hard they strike
Rules.WICK_SECONDS = 4 -- Black Wick: casting for this long puts out a lantern

-- What Blood Orange adds to a cast. `n` is how many casts it is worth.
function Rules.castScale(climber, n: number): number
	local left = climber.squeezed or 0
	if left <= 0 then
		return 1
	end
	climber.squeezed = math.max(0, left - n)
	return Rules.SQUEEZED
end

Party.onSpare = function(climber)
	if has(climber, "squeeze") then
		climber.squeezed = Rules.SQUEEZE
	end
end

-- Black Wick: the nearest light goes out.
function Rules.afterCast(run, climber, n: number)
	if not has(climber, "black_wick") then
		return
	end
	climber.wick = (climber.wick or 0) + Party.cooldown(climber) * n
	local room = Rules.fightRoom(run)
	local root = Party.root(climber)
	if climber.wick < Rules.WICK_SECONDS or not room or not root then
		return
	end
	climber.wick = 0
	local best, near = nil, math.huge
	for _, lantern in room.lanterns do
		local d = flat(lantern.position - root.Position).Magnitude
		if lantern.burning and d < near then
			best, near = lantern, d
		end
	end
	if best then
		run.Director.snuff(run, room, best)
	end
end

-- Falls -----------------------------------------------------------------------------

Rules.HONEY_EVERY = 10

function Rules.onKill(run, climber, foe)
	local Spells = run.Spells
	-- Lucky Penny: a critical kill flips it.
	if has(climber, "penny") and foe.lastCrit and not foe.inert then
		if run.rng:next() < 0.5 then
			word(run, foe.position, "Heads!", Color3.fromHex("ffe08a"))
			if not foe.summoned then
				run.Loot.rollFor(run, climber, if foe.boss then "boss" else "enemy_common", foe.position)
			end
		else
			word(run, foe.position, "Tails!", EMBER)
			Spells.blast(run, climber, foe.position + Vector3.new(0, 1, 0), 2.2 * S, Spells.baseDamage(climber) * 1.5, foe)
		end
	end
	-- Honeycomb: every tenth fall leaves a drop for whoever needs it.
	if has(climber, "honey") and not foe.inert then
		climber.honeyKills = (climber.honeyKills or 0) + 1
		if climber.honeyKills >= Rules.HONEY_EVERY then
			climber.honeyKills = 0
			local at = Vector3.new(foe.position.X, run.world.origin.Y + 1.6, foe.position.Z)
			local drop = thing(run, "Honey", Vector3.one * 1.7, HONEY, Enum.Material.Neon, CFrame.new(at))
			drop.Shape = Enum.PartType.Ball
			drop.Transparency = 0.15
			drop:SetAttribute("Bob", true)
			local light = Instance.new("PointLight")
			light.Color = HONEY
			light.Range = 10
			light.Parent = drop
			run.honey = run.honey or {}
			table.insert(run.honey, { part = drop, at = at })
		end
	end
end

-- Being hurt --------------------------------------------------------------------------

-- Glass Sun: a blow that lands cracks another relic until the next floor.
function Rules.onHurt(run, climber)
	if not has(climber, "glass_sun") then
		return
	end
	climber.cracked = climber.cracked or {}
	local whole = {}
	for _, id in climber.relics do
		local relic = Relics.byId[id]
		if id ~= "glass_sun" and relic and relic.rarity ~= "great" and not climber.cracked[id] and not table.find(whole, id) then
			table.insert(whole, id)
		end
	end
	if #whole == 0 then
		return
	end
	local id = whole[run.rng:int(1, #whole)]
	climber.cracked[id] = true
	local before = climber.hp
	Party.rebuild(climber)
	climber.crackedHearts = (climber.crackedHearts or 0) + before - climber.hp
	tell(climber, `{Relics.byId[id].name} cracks`, "It is whole again on the next floor.", Color3.fromHex("e0a18b"))
	local root = Party.root(climber)
	if root then
		run.Spells.fx(run, { t = "burst", p = root.Position, c = Color3.fromHex("ffe9b0"), n = 12 })
	end
end

-- A new floor: what the sun cracked is whole again, hearts and all.
function Rules.mend(climber)
	if not climber.cracked or not next(climber.cracked) then
		return
	end
	climber.cracked = nil
	local hp = climber.hp + (climber.crackedHearts or 0)
	climber.crackedHearts = 0
	Party.rebuild(climber)
	climber.hp = math.min(climber.stats.max_hp, hp)
	Party.publish(climber)
end

-- Velvet Mantle: what the guard took goes back where it came from.
function Rules.onBlocked(run, climber)
	local root = Party.root(climber)
	if not has(climber, "mantle") or not root then
		return
	end
	run.Spells.fx(run, { t = "ring", p = root.Position - Vector3.new(0, 2.5, 0), r = 2 * S, c = Color3.fromHex("c98ad0") })
	local foe = run.actor
	if run.touching then
		Gifts.sendBack(run, climber, run.touching, root.Position, 20)
	elseif foe and foe.alive and foe.targetable and not foe.inert then
		word(run, root.Position, "Returned", Color3.fromHex("d5e6f2"))
		run.Foes.damage(
			run,
			foe,
			20 * climber.stats.damage,
			{ owner = climber, cause = "blast", dir = flat(foe.position - root.Position), knockback = 2 }
		)
	end
end

-- Pickups and dashes ---------------------------------------------------------------------

Rules.RUSH_SECONDS = 4

function Rules.onPickup(climber)
	if not has(climber, "rush") then
		return
	end
	local fresh = not Party.rushed(climber)
	climber.rushUntil = os.clock() + Rules.RUSH_SECONDS
	climber.rushing = true
	if fresh then
		Party.rebuild(climber)
	end
end

-- Toll Shoes: the coin a dash costs. Called once the dash has begun.
function Rules.toll(climber)
	if has(climber, "toll") and climber.coins >= 1 then
		climber.coins -= 1
		Party.publish(climber)
	end
end

-- What a merchant asks of this climber, times the price on the stand.
function Rules.prices(climber): number
	return if has(climber, "miser") then 2 else 1
end

-- Fights -----------------------------------------------------------------------------------

Rules.HEARTH_EVERY = 5 -- seconds beside it for half a heart
Rules.HEARTH_MOST = 4 -- half hearts a fight
Rules.HEARTH_REACH = 3 * S
Rules.CLOCK_EVERY = 12
Rules.CLOCK_STOPS = 0.9
Rules.CLOCK_BOSS = 0.4

local function lightHearth(run, climber, at: Vector3)
	local floor = Vector3.new(at.X, run.world.origin.Y, at.Z)
	local stones = thing(
		run,
		"SmallHearth",
		Vector3.new(0.8, 3, 3),
		Color3.fromHex("4a3a30"),
		Enum.Material.Slate,
		CFrame.new(floor + Vector3.new(0, 0.4, 0)) * CFrame.Angles(0, 0, math.rad(90))
	)
	stones.Shape = Enum.PartType.Cylinder
	local fire = Instance.new("Fire")
	fire.Size = 4
	fire.Heat = 6
	fire.Color = Color3.fromHex("ff9a4a")
	fire.SecondaryColor = Color3.fromHex("ffd27a")
	fire.Parent = stones
	local light = Instance.new("PointLight")
	light.Color = EMBER
	light.Range = 16
	light.Brightness = 1.4
	light.Parent = stones
	run.hearths = run.hearths or {}
	table.insert(run.hearths, { owner = climber, part = stones, at = floor, wait = Rules.HEARTH_EVERY, left = Rules.HEARTH_MOST })
end

function Rules.onFightBegan(run, climber)
	local root = Party.root(climber)
	climber.clockWait = Rules.CLOCK_EVERY
	if has(climber, "weeping") and climber.hp > 1 then
		climber.hp -= 1
		Party.publish(climber)
		if root then
			word(run, root.Position, "The candle weeps", Color3.fromHex("e9d8b8"))
		end
	end
	if has(climber, "hearth") and root then
		lightHearth(run, climber, root.Position)
	end
end

local function putOut(run)
	for _, hearth in run.hearths or {} do
		hearth.part:Destroy()
	end
	run.hearths = {}
end

function Rules.onRoomCleared(run)
	putOut(run)
end

local function stepHearths(run, dt: number)
	for _, hearth in run.hearths or {} do
		if hearth.left <= 0 then
			continue
		end
		-- One fire warms whoever stands by it, the most hurt first.
		local best = nil
		for _, climber in run.climbersList do
			local root = Party.root(climber)
			if root and not climber.downed and climber.hp < climber.stats.max_hp then
				if flat(root.Position - hearth.at).Magnitude < Rules.HEARTH_REACH and (not best or climber.hp < best.hp) then
					best = climber
				end
			end
		end
		if best then
			hearth.wait -= dt
			if hearth.wait <= 0 then
				hearth.wait = Rules.HEARTH_EVERY
				hearth.left -= 1
				Party.heal(best, 1)
				run.Spells.fx(run, { t = "ring", p = hearth.at, r = Rules.HEARTH_REACH, c = EMBER })
				if hearth.left <= 0 then
					hearth.part:ClearAllChildren()
				end
			end
		end
	end
end

local function stepHoney(run)
	local list = run.honey
	if not list then
		return
	end
	for i = #list, 1, -1 do
		local drop = list[i]
		for _, climber in run.climbersList do
			local root = Party.root(climber)
			if root and not climber.downed and run.Loot.canCollect(climber, "half_heart") then
				if flat(root.Position - drop.at).Magnitude < 5 then
					Party.heal(climber, 1)
					run.Spells.fx(run, { t = "burst", p = drop.at, c = HONEY, n = 10 })
					drop.part:Destroy()
					table.remove(list, i)
					break
				end
			end
		end
	end
end

-- Old Clock: the whole room holds its breath.
local function strikeClock(run, climber, room)
	local root = Party.root(climber)
	local now = os.clock()
	for _, foe in run.foes do
		if foe.alive and foe.room == room then
			foe.dazedUntil = math.max(foe.dazedUntil or 0, now + (if foe.boss then Rules.CLOCK_BOSS else Rules.CLOCK_STOPS))
		end
	end
	local shots = {}
	for _, shot in run.shots do
		if shot.alive and not shot.friendly then
			table.insert(shots, shot)
		end
	end
	run.Spells.hold(run, shots, Rules.CLOCK_STOPS)
	if root then
		run.Spells.fx(run, { t = "ring", p = root.Position - Vector3.new(0, 2.5, 0), r = 10 * S, c = Color3.fromHex("e8d9a8") })
		word(run, root.Position, "Tick.", Color3.fromHex("e8d9a8"))
	end
end

function Rules.step(run, dt: number)
	stepHearths(run, dt)
	stepHoney(run)
	local room = Rules.fightRoom(run)
	if not room or run.phase ~= "play" then
		return
	end
	for _, climber in run.climbersList do
		if has(climber, "old_clock") and not climber.downed then
			climber.clockWait = (climber.clockWait or Rules.CLOCK_EVERY) - dt
			if climber.clockWait <= 0 then
				climber.clockWait = Rules.CLOCK_EVERY
				strikeClock(run, climber, room)
			end
		end
	end
end

-- Nothing let loose on one floor follows to the next.
function Rules.clearFloor(run)
	putOut(run)
	for _, drop in run.honey or {} do
		drop.part:Destroy()
	end
	run.honey = {}
end

return Rules

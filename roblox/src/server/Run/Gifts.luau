--!nonstrict
-- What waking things brings a climber: the relics of the six elite traits
-- and the held items of the six champions (Shared/Waking says which).
--
-- Relics are stats on the climber like any other power; Powers, Spells and
-- the director call in here at the moment each one answers.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)

local Actives = require(script.Parent.Actives)
local Party = require(script.Parent.Party)
local WorldBuilder = require(script.Parent.WorldBuilder)

local Gifts = {}

local S = Config.STUDS_PER_METRE
local SENT_BACK = 14 -- damage of an ember returned to its sender
local ALLY_SECONDS = 25
local ALLY_DAMAGE = 7
local ALLY_SPEED = 4.2 * S

local function has(climber, stat: string): boolean
	return (climber.stats[stat] or 0) > 0
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function word(run, at: Vector3, text: string, color: Color3)
	table.insert(run.hitQueue, { p = at + Vector3.new(0, 4, 0), r = text, c = color })
end

local function thing(run, name: string, size: Vector3, color: Color3, material: Enum.Material, at: Vector3): Part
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
	p.CFrame = CFrame.new(at)
	p.Parent = run.world.folder
	return p
end

-- A foe that cannot move or strike for a moment. Bosses shake it off sooner.
function Gifts.daze(foe, seconds: number)
	foe.dazedUntil = math.max(foe.dazedUntil or 0, os.clock() + (if foe.boss then seconds / 3 else seconds))
end

-- Return to Sender, and the Parry Glove: an ember flies back at its caster.
function Gifts.sendBack(run, climber, shot, at: Vector3, damage: number?)
	local target = shot.from
	if not target or not target.alive or not target.targetable then
		target = run.Spells.nearestFoe(run, at, 30 * S, {})
	end
	if not target then
		return
	end
	local dir = run.Foes.center(target) - at
	if dir.Magnitude < 0.1 then
		return
	end
	run.Spells.mote(run, climber, at, dir.Unit, (damage or SENT_BACK) * climber.stats.damage)
	word(run, at, "Returned", Color3.fromHex("d5e6f2"))
end

-- Lamp Oil: a lantern relit throws fire all around it.
function Gifts.onRelight(run, climber, lantern)
	if has(climber, "lamp_oil") and run.phase == "play" then
		local count = math.min(20, 10 + 4 * math.floor(climber.stats.lamp_oil))
		run.Spells.nova(run, climber, lantern.position + Vector3.new(0, 3, 0), count, 7 * climber.stats.damage, { burn = 1.2 })
		run.Spells.fx(run, { t = "ring", p = lantern.position, r = 4 * S, c = Color3.fromHex("ff9a4a") })
	end
end

-- Shared Bread: healing reaches the nearest ally, or grows when alone.
local sharing = false
function Gifts.onHeal(climber, amount: number)
	local run = climber.run
	if sharing or not run or not has(climber, "shared_bread") or amount <= 0 then
		return
	end
	local root = Party.root(climber)
	local best, near = nil, math.huge
	for _, other in run.climbersList do
		local r = Party.root(other)
		if other ~= climber and not other.downed and root and r then
			local d = (r.Position - root.Position).Magnitude
			if d < near then
				best, near = other, d
			end
		end
	end
	sharing = true
	if best then
		Party.heal(best, amount / 2)
	elseif #run.climbersList == 1 then
		climber.breadCount = (climber.breadCount or 0) + 1
		if climber.breadCount % 2 == 0 then
			Party.heal(climber, 1)
		end
	end
	sharing = false
end
Party.onHeal = Gifts.onHeal

-- Swap Charm: trade places with the foe you dash into.
function Gifts.onDashThrough(run, climber, foe)
	if not has(climber, "swap_charm") or foe.inert or not foe.alive then
		return
	end
	local root = Party.root(climber)
	local character = climber.player.Character
	if not root or not character then
		return
	end
	Gifts.daze(foe, 1.2 * climber.stats.swap_charm)
	word(run, run.Foes.center(foe), "Swapped", Color3.fromHex("7fe0c8"))
	if foe.boss or foe.spec.moves == false or foe.def.speed == 0 or not foe.room then
		return -- too heavy to move: it is only stunned
	end
	local mine, theirs = root.Position, foe.position
	if not WorldBuilder.inside(run.world, foe.room, mine, 2) or not WorldBuilder.inside(run.world, foe.room, theirs, 2) then
		return
	end
	foe.position = Vector3.new(mine.X, foe.position.Y, mine.Z)
	character:PivotTo(CFrame.new(theirs.X, mine.Y, theirs.Z) * root.CFrame.Rotation)
	run.Spells.fx(run, { t = "burst", p = mine, c = Color3.fromHex("7fe0c8"), n = 8 })
end

-- Bone Candle: the first foe felled in a fight gets up on your side --------------

local function dismiss(run, index: number)
	local ally = table.remove(run.allies, index)
	ally.body:Destroy()
	ally.core:Destroy()
end

function Gifts.onFightBegan(_run, climber)
	climber.candleSpent = false
end

function Gifts.onKill(run, climber, foe)
	if not has(climber, "bone_candle") or climber.candleSpent or foe.boss or foe.inert or foe.ghostly then
		return
	end
	climber.candleSpent = true
	run.allies = run.allies or {}
	local size = math.clamp(foe.radius * 1.8, 2, 5)
	local at = foe.position + Vector3.new(0, size / 2 + 0.5, 0)
	local body =
		thing(run, "BoneAlly", Vector3.one * size, foe.def.color:Lerp(Color3.fromHex("fff0c0"), 0.55), Enum.Material.ForceField, at)
	body.Shape = Enum.PartType.Ball
	local core = thing(run, "BoneAllyCore", Vector3.one * size * 0.45, Color3.fromHex("ffd27a"), Enum.Material.Neon, at)
	core.Shape = Enum.PartType.Ball
	local light = Instance.new("PointLight")
	light.Color = Color3.fromHex("ffd27a")
	light.Range = 9
	light.Brightness = 1
	light.Parent = core
	table.insert(run.allies, {
		owner = climber,
		body = body,
		core = core,
		size = size,
		position = foe.position,
		untilAt = os.clock() + ALLY_SECONDS,
		bite = 0.4,
		age = 0,
	})
	word(run, at, "Risen", Color3.fromHex("ffd27a"))
end

local function stepAllies(run, dt: number)
	local list = run.allies
	if not list then
		return
	end
	local now = os.clock()
	for i = #list, 1, -1 do
		local ally = list[i]
		if now > ally.untilAt or not run.activeRoom or not run.climbers[ally.owner.player] then
			run.Spells.fx(run, { t = "burst", p = ally.core.CFrame.Position, c = Color3.fromHex("ffd27a"), n = 8 })
			dismiss(run, i)
			continue
		end
		ally.age += dt
		ally.bite -= dt
		local foe = run.Spells.nearestFoe(run, ally.position, 40 * S, {})
		if foe then
			local gap = flat(foe.position - ally.position)
			local reach = foe.radius + ally.size / 2 + 0.5
			if gap.Magnitude > reach then
				ally.position += gap.Unit * math.min(ALLY_SPEED * dt, gap.Magnitude - reach)
			elseif ally.bite <= 0 then
				ally.bite = 0.7
				run.Foes.damage(
					run,
					foe,
					ALLY_DAMAGE * ally.owner.stats.damage,
					{ owner = ally.owner, cause = "companion", dir = gap, knockback = 0.6 }
				)
			end
		end
		local at = run.Foes.groundOf(run, ally.position) + Vector3.new(0, ally.size / 2 + 0.4 + math.sin(ally.age * 8) * 0.2, 0)
		ally.body.CFrame = CFrame.new(at)
		ally.core.CFrame = CFrame.new(at)
	end
end

-- Held items ----------------------------------------------------------------------

local handlers = Actives.handlers

local function here(run, root)
	local id = run.activeRoom or WorldBuilder.roomAt(run.world, root.Position)
	return id and run.world.rooms[id]
end

local function foesHere(run, root, reach: number?)
	local room = here(run, root)
	local out = {}
	for _, foe in run.foes do
		if foe.alive and foe.targetable and not foe.inert and (not room or foe.room == room) then
			if not reach or flat(foe.position - root.Position).Magnitude < reach + foe.radius then
				table.insert(out, foe)
			end
		end
	end
	return out
end

function handlers.swallow(run, climber, def, root)
	local best, bestScore = nil, math.huge
	for _, foe in foesHere(run, root, def.params.range * S) do
		local ordinary = not foe.boss and not foe.def.champion and foe.elite == "" and not foe.grudge
		local score = flat(foe.position - root.Position).Magnitude + (if ordinary then 0 else 1000)
		if score < bestScore then
			best, bestScore = foe, score
		end
	end
	if not best then
		return "Nothing close enough to swallow"
	end
	local at = run.Foes.center(best)
	run.Spells.fx(run, { t = "beam", a = root.Position, b = at, c = def.color })
	if bestScore >= 1000 then
		word(run, at, "Too big!", def.color)
		run.Foes.damage(run, best, def.params.bite * climber.stats.damage, { owner = climber, cause = "item" })
		return nil
	end
	word(run, at, "Gulp", def.color)
	best.summoned = true -- it is eaten whole: nothing drops
	run.Foes.kill(run, best, climber)
	for _ = 1, def.params.coins do
		run.Loot.drop(run, climber, "coin", root.Position + Vector3.new(0, 0, 3), 1)
	end
	return nil
end

function handlers.keg(run, climber, def, root)
	run.kegs = run.kegs or {}
	local aim = flat(climber.aim or root.CFrame.LookVector)
	aim = if aim.Magnitude > 0.1 then aim.Unit else Vector3.new(0, 0, -1)
	local at = run.Foes.groundOf(run, root.Position) + Vector3.new(0, 1.5, 0) + aim * 3
	if run.Spells.wallHit(run, root.Position, at) then
		return "No room to roll it"
	end
	local body = thing(run, "RollingKeg", Vector3.new(3.4, 2.8, 2.8), Color3.fromHex("9a6a3a"), Enum.Material.WoodPlanks, at)
	body.Shape = Enum.PartType.Cylinder
	table.insert(run.kegs, { owner = climber, body = body, position = at, dir = aim, left = def.params.range * S, turn = 0, def = def })
	return nil
end

local function stepKegs(run, dt: number)
	local list = run.kegs
	if not list then
		return
	end
	for i = #list, 1, -1 do
		local keg = list[i]
		local params = keg.def.params
		local reach = params.speed * S * dt
		local to = keg.position + keg.dir * reach
		local over = keg.left <= 0 or run.Spells.wallHit(run, keg.position, to + keg.dir * 1.4) ~= nil
		for _, foe in run.foes do
			if foe.alive and foe.targetable and flat(foe.position - to).Magnitude < foe.radius + 1.8 then
				over = true
				break
			end
		end
		if over or not run.climbers[keg.owner.player] then
			table.remove(list, i)
			keg.body:Destroy()
			if run.climbers[keg.owner.player] then
				run.Spells.fx(run, { t = "burst", p = keg.position, c = Color3.fromHex("ffb070"), n = 18, s = "blast" })
				run.Spells.fx(run, { t = "shake", m = 0.25, p = keg.position })
				run.Spells.blast(run, keg.owner, keg.position, params.radius * S, params.damage * keg.owner.stats.damage, nil)
			end
			continue
		end
		keg.left -= reach
		keg.turn += dt * 9
		keg.position = to
		keg.body.CFrame = CFrame.lookAt(to, to + keg.dir) * CFrame.Angles(0, math.rad(90), 0) * CFrame.Angles(keg.turn, 0, 0)
	end
end

function handlers.dark(run, climber, def, root)
	if #foesHere(run, root) == 0 then
		return "No foes to hide from"
	end
	local room = here(run, root)
	for _, lantern in room and room.lanterns or {} do
		run.Director.snuff(run, room, lantern)
	end
	local untilAt = os.clock() + def.params.duration
	for _, other in run.climbersList do
		local r = Party.root(other)
		if other == climber or (r and room and WorldBuilder.inside(run.world, room, r.Position, 0)) then
			other.hiddenUntil = untilAt
		end
	end
	run.Spells.fx(run, { t = "ring", p = root.Position - Vector3.new(0, 2.5, 0), r = 9 * S, c = def.color })
	word(run, root.Position, "Lost in the dark", def.color)
	return nil
end

-- Foes chase the nearest flock instead of a climber.
function Gifts.lure(run, foe): Vector3?
	local twin = run.Greats.lure(run, foe)
	if twin then
		return twin
	end
	local golem = run.Called.lure(run, foe)
	if golem then
		return golem
	end
	if foe.boss then
		return nil
	end
	local lamp = run.Tricks.lure(run, foe)
	if lamp then
		return lamp
	end
	if not run.flocks then
		return nil
	end
	for _, flock in run.flocks do
		if flat(flock.position - foe.position).Magnitude < flock.range then
			return run.Foes.groundOf(run, flock.position)
		end
	end
	return nil
end

function handlers.flock(run, climber, def, root)
	if #foesHere(run, root) == 0 then
		return "No foes to lead away"
	end
	run.flocks = run.flocks or {}
	for _, flock in run.flocks do
		if flock.owner == climber then
			return "The flock is already out"
		end
	end
	local birds = {}
	for _ = 1, 7 do
		table.insert(
			birds,
			thing(run, "PaperBird", Vector3.new(1.5, 0.12, 0.7), Color3.fromHex("efe8d8"), Enum.Material.Neon, root.Position)
		)
	end
	local aim = flat(climber.aim or root.CFrame.LookVector)
	aim = if aim.Magnitude > 0.1 then aim.Unit else Vector3.new(0, 0, -1)
	table.insert(run.flocks, {
		owner = climber,
		birds = birds,
		position = root.Position + aim * 2,
		dir = aim,
		range = def.params.range * S,
		damage = def.params.damage,
		untilAt = os.clock() + def.params.duration,
		age = 0,
		nip = 0.4,
	})
	return nil
end

local function stepFlocks(run, dt: number)
	local list = run.flocks
	if not list then
		return
	end
	for i = #list, 1, -1 do
		local flock = list[i]
		if os.clock() > flock.untilAt or not run.climbers[flock.owner.player] then
			for _, bird in flock.birds do
				bird:Destroy()
			end
			table.remove(list, i)
			continue
		end
		flock.age += dt
		-- It flies off a little way, then circles there.
		if flock.age < 1.1 then
			local to = flock.position + flock.dir * 5 * S * dt
			if not run.Spells.wallHit(run, flock.position, to + flock.dir * 2) then
				flock.position = to
			end
		end
		for n, bird in flock.birds do
			local a = flock.age * (2.6 + n * 0.23) + n * 0.9
			local out = 2.2 + (n % 3) * 1.1
			local at = flock.position + Vector3.new(math.cos(a) * out, 1.5 + math.sin(a * 1.7 + n) * 1.2, math.sin(a) * out)
			local ahead = Vector3.new(-math.sin(a), 0, math.cos(a))
			bird.CFrame = CFrame.lookAt(at, at + ahead) * CFrame.Angles(0, 0, math.sin(flock.age * 22 + n) * 0.7)
		end
		flock.nip -= dt
		if flock.nip <= 0 then
			flock.nip = 0.5
			for _, foe in run.foes do
				if foe.alive and foe.targetable and not foe.inert and flat(foe.position - flock.position).Magnitude < 4.5 + foe.radius then
					run.Foes.damage(
						run,
						foe,
						flock.damage * flock.owner.stats.damage,
						{ owner = flock.owner, cause = "companion", knockback = 0 }
					)
				end
			end
		end
	end
end

function handlers.parry(run, climber, def, root)
	climber.parryUntil = os.clock() + def.params.window
	climber.parryDef = def
	run.Spells.fx(run, { t = "ring", p = root.Position - Vector3.new(0, 2.5, 0), r = 1.4 * S, c = def.color })
	return nil
end

-- A blow met by the Parry Glove. True if it was thrown back.
function Gifts.parried(run, climber): boolean
	if climber.downed or (climber.parryUntil or 0) < os.clock() then
		return false
	end
	local def = climber.parryDef
	local root = Party.root(climber)
	if not root then
		return false
	end
	climber.parryUntil = 0
	climber.graceUntil = math.max(climber.graceUntil, os.clock() + 0.5)
	climber.activeWait = math.min(climber.activeWait, 2) -- a good parry is ready again at once
	word(run, root.Position, "Parried!", def.color)
	run.Spells.fx(run, { t = "ring", p = root.Position - Vector3.new(0, 2.5, 0), r = 2.2 * S, c = def.color })
	local foe = run.actor
	if run.touching then
		Gifts.sendBack(run, climber, run.touching, root.Position, def.params.damage)
	elseif foe and foe.alive and not foe.inert then
		Gifts.daze(foe, def.params.stun)
		if foe.targetable then
			run.Foes.damage(
				run,
				foe,
				def.params.damage * climber.stats.damage,
				{ owner = climber, cause = "blast", dir = flat(foe.position - root.Position) }
			)
		end
	end
	return true
end

function handlers.stop_time(run, _climber, def, root)
	local foes = foesHere(run, root)
	local shots = {}
	for _, shot in run.shots do
		if shot.alive and not shot.friendly then
			table.insert(shots, shot)
		end
	end
	if #foes == 0 and #shots == 0 then
		return "Nothing to stop"
	end
	for _, foe in foes do
		foe.dazedUntil = math.max(foe.dazedUntil or 0, os.clock() + (if foe.boss then def.params.boss else def.params.duration))
	end
	run.Spells.hold(run, shots, def.params.duration)
	run.Spells.fx(run, { t = "ring", p = root.Position - Vector3.new(0, 2.5, 0), r = 10 * S, c = def.color })
	word(run, root.Position, "Tick.", def.color)
	return nil
end

function Gifts.step(run, dt: number)
	stepAllies(run, dt)
	stepKegs(run, dt)
	stepFlocks(run, dt)
end

-- A new floor: nothing let loose on the last one follows.
function Gifts.clearFloor(run)
	for i = #(run.allies or {}), 1, -1 do
		dismiss(run, i)
	end
	for _, keg in run.kegs or {} do
		keg.body:Destroy()
	end
	run.kegs = {}
	for _, flock in run.flocks or {} do
		for _, bird in flock.birds do
			bird:Destroy()
		end
	end
	run.flocks = {}
end

return Gifts

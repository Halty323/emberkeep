--!nonstrict
-- Held items and bombs, ported from scripts/items/active_items.gd and
-- scripts/interactions/game_actions.gd.
--
-- A held item is used with F (gamepad R1, touch ITEM). Only a useful use
-- spends anything or starts its timer: nothing to heal, slow or shelter
-- from, and nothing is lost. Timers tick down whether or not a fight is on,
-- and batteries cut them short.
--
-- A bomb (B, gamepad DPad down, touch BOMB) burns for 1.6 seconds, then
-- blasts foes, crates, the floor's residue and any hidden doorway in reach.
-- It hurts only the climber who lit it, so co-op stays friendly.

local Debris = game:GetService("Debris")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Items = require(Shared.Items)
local Net = require(Shared.Net)
local Reactions = require(Shared.Reactions)

local Party = require(script.Parent.Party)
local WorldBuilder = require(script.Parent.WorldBuilder)

local Actives = {}

local S = Config.STUDS_PER_METRE
local notify = Net.event("Notify")

Actives.BOMB_FUSE = 1.6
Actives.BOMB_RADIUS = 2.6 * S
Actives.BOMB_DAMAGE = 34
Actives.BOMB_SELF_DAMAGE = 1
Actives.MAX_PENDING_BOMBS = 3

local function refuse(climber, reason: string)
	notify:FireClient(climber.player, { title = reason, line = "", color = Color3.fromHex("e8c39a"), kind = "small" })
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function roomFoes(run, _climber, root)
	local list = {}
	local roomId = run.activeRoom or WorldBuilder.roomAt(run.world, root.Position)
	for _, foe in run.foes do
		if foe.alive and foe.targetable and (not roomId or foe.room == nil or foe.room.id == roomId) then
			table.insert(list, foe)
		end
	end
	return list
end

local function within(list, at: Vector3, radius: number)
	local out = {}
	for _, foe in list do
		if flat(foe.position - at).Magnitude < radius + (foe.radius or 0) then
			table.insert(out, foe)
		end
	end
	return out
end

local function hostileShots(run, at: Vector3, radius: number)
	local out = {}
	for _, shot in run.shots do
		if shot.alive and not shot.friendly and flat(shot.pos - at).Magnitude < radius then
			table.insert(out, shot)
		end
	end
	return out
end

-- Each handler returns nil when the use helped, or the reason it did not.
local handlers = {}

function handlers.heal(run, climber, def, root)
	if climber.hp >= climber.stats.max_hp then
		return "Already warm through"
	end
	Party.heal(climber, def.params.amount)
	run.Spells.fx(run, { t = "ring", p = root.Position - Vector3.new(0, 2.5, 0), r = 1.6 * S, c = def.color })
	-- The hearth's warmth sets foes close by alight.
	for _, foe in within(roomFoes(run, climber, root), root.Position, 3 * S) do
		run.Foes.applyStatus(run, foe, { burn = 1.2 }, climber)
		run.Foes.damage(run, foe, 6 * climber.stats.damage, { owner = climber, cause = "item" })
	end
	return nil
end

function handlers.gale(run, climber, def, root)
	local radius = def.params.radius * S
	local shots = hostileShots(run, root.Position, radius)
	local foes = roomFoes(run, climber, root)
	local near = within(foes, root.Position, radius)
	if #shots == 0 and #near == 0 then
		return "Nothing close enough to blow away"
	end
	for _, shot in shots do
		run.Spells.endShot(run, shot)
	end
	local now = os.clock()
	for _, foe in near do
		local away = flat(foe.position - root.Position)
		away = if away.Magnitude > 0.1 then away.Unit else Vector3.new(1, 0, 0)
		foe.knock += away * def.params.push * S / (if foe.boss then 2.5 else 1)
		-- The gust fans a burning foe's fire onto those around it.
		if foe.burnUntil > now then
			for _, other in within(foes, foe.position, 2.5 * S) do
				if other ~= foe then
					run.Foes.applyStatus(run, other, { burn = 1.2 }, climber)
				end
			end
		end
	end
	run.Spells.fx(run, { t = "ring", p = root.Position - Vector3.new(0, 2.5, 0), r = radius, c = def.color })
	return nil
end

function handlers.ember_burst(run, climber, def, root)
	if #roomFoes(run, climber, root) == 0 then
		return "No foes to burn"
	end
	run.Spells.nova(
		run,
		climber,
		root.Position + Vector3.new(0, 1, 0),
		def.params.count,
		def.params.damage * climber.stats.damage,
		{ burn = def.params.burn }
	)
	return nil
end

function handlers.slow_field(run, climber, def, root)
	local foes = roomFoes(run, climber, root)
	if #foes == 0 then
		return "No foes to slow"
	end
	local now = os.clock()
	for _, foe in foes do
		local factor = if foe.boss then def.params.boss_slow else def.params.slow
		foe.slowFactor = math.max(if (foe.slowUntil or 0) > now then foe.slowFactor or 0 else 0, factor)
		foe.slowUntil = math.max(foe.slowUntil or 0, now + def.params.duration)
		-- Winter frost: soaked foes freeze, burning ones shatter.
		run.Spells.strike(
			run,
			climber,
			foe,
			8 * climber.stats.damage,
			{ chill = 0.6 },
			{ "frost" },
			Vector3.zero,
			foe.position,
			"item",
			def.color
		)
	end
	run.Spells.fx(run, { t = "ring", p = root.Position - Vector3.new(0, 2.5, 0), r = 7 * S, c = def.color })
	return nil
end

function handlers.modifier(run, climber, def, root)
	if #roomFoes(run, climber, root) == 0 then
		return "No foes to face"
	end
	climber.kettleUntil = os.clock() + def.params.duration
	run.Spells.fx(run, { t = "burst", p = root.Position, c = def.color, n = 12 })
	return nil
end

function handlers.companions(run, climber, def, root)
	if #roomFoes(run, climber, root) == 0 then
		return "No foes for the moths"
	end
	run.moths = run.moths or {}
	for _, moth in run.moths do
		if moth.owner == climber then
			return "The moths are already out"
		end
	end
	for slot = 0, def.params.count - 1 do
		local body = Instance.new("Part")
		body.Name = "Moth"
		body.Anchored = true
		body.CanCollide = false
		body.CanQuery = false
		body.CanTouch = false
		body.Shape = Enum.PartType.Ball
		body.Size = Vector3.one * 0.8
		body.Material = Enum.Material.Neon
		body.Color = Color3.fromHex("efe2b4")
		body.CFrame = CFrame.new(root.Position + Vector3.new(0, 3, 0))
		local light = Instance.new("PointLight")
		light.Color = def.color
		light.Range = 8
		light.Brightness = 0.8
		light.Parent = body
		local wings = Instance.new("ParticleEmitter")
		wings.Color = ColorSequence.new(def.color)
		wings.LightEmission = 1
		wings.Size = NumberSequence.new(0.25, 0)
		wings.Lifetime = NumberRange.new(0.3)
		wings.Rate = 18
		wings.Speed = NumberRange.new(0.2)
		wings.Parent = body
		body.Parent = run.world.folder
		table.insert(run.moths, {
			owner = climber,
			slot = slot,
			part = body,
			position = body.CFrame.Position,
			damage = def.params.damage,
			untilAt = os.clock() + def.params.duration,
			bite = 0,
			retarget = 0,
			target = nil,
			age = 0,
		})
	end
	return nil
end

function handlers.secret_hint(run, climber, def, root)
	local roomId = WorldBuilder.roomAt(run.world, root.Position)
	local seam = roomId and WorldBuilder.hiddenSeam(run.world, roomId)
	if not seam then
		return "No hidden seam in this room"
	end
	run.Spells.fx(run, { t = "seam", u = climber.player.UserId, p = seam.point, d = def.params.duration, c = def.color })
	return nil
end

function handlers.invulnerable(run, climber, def, root)
	if #roomFoes(run, climber, root) == 0 and #hostileShots(run, root.Position, 40 * S) == 0 then
		return "Nothing to shelter from"
	end
	climber.shelterUntil = os.clock() + def.params.duration
	-- Roblox's own glassy shimmer reads as "untouchable" at a glance.
	local character = climber.player.Character
	if character then
		local glass = Instance.new("ForceField")
		glass.Visible = true
		glass.Parent = character
		Debris:AddItem(glass, def.params.duration)
	end
	return nil
end

-- Rally Horn: a ward and a burst of speed for everyone near, and a fallen
-- ally in reach is rekindled at once.
function handlers.rally(run, climber, def, root)
	local radius = def.params.radius * S
	local now = os.clock()
	local touched = 0
	for _, other in run.climbersList do
		local r = Party.root(other)
		if r and flat(r.Position - root.Position).Magnitude <= radius then
			if other.downed then
				Party.revive(other)
				run.Memory.count(run, climber, "lifelight")
				run.Director.announce(run, `{other.player.DisplayName} is rekindled`, `{climber.player.DisplayName}'s horn`, def.color)
			end
			other.wards = math.min(other.wards + 1, 3)
			other.killHasteUntil = math.max(other.killHasteUntil, now + def.params.duration)
			Party.publish(other)
			touched += 1
		end
	end
	if touched == 0 then
		return "Nobody in reach"
	end
	run.Spells.fx(run, { t = "ring", p = root.Position - Vector3.new(0, 2.5, 0), r = radius, c = def.color })
	return nil
end

-- Chain Hook: foes nearby are yanked in and laid bare.
function handlers.hook(run, climber, def, root)
	local near = within(roomFoes(run, climber, root), root.Position, def.params.radius * S)
	if #near == 0 then
		return "Nothing close enough to hook"
	end
	local now = os.clock()
	for _, foe in near do
		local gap = flat(root.Position - foe.position)
		if not foe.boss and gap.Magnitude > 2 then
			foe.knock += gap.Unit * gap.Magnitude * def.params.pull * 8 -- knock fades at 8 a second
		end
		foe.flareUntil = math.max(foe.flareUntil, now + def.params.duration)
		run.Spells.fx(run, { t = "beam", a = root.Position, b = foe.position + Vector3.new(0, 2, 0), c = def.color })
	end
	return nil
end

-- Mirror Lantern: hostile embers close by turn and fly at the nearest foe.
function handlers.reflect(run, climber, def, root)
	local shots = hostileShots(run, root.Position, def.params.radius * S)
	if #shots == 0 then
		return "No embers to turn"
	end
	for _, shot in shots do
		local at = shot.pos
		run.Spells.endShot(run, shot)
		local foe = run.Spells.nearestFoe(run, at, 30 * S, {})
		local dir = if foe then (run.Foes.center(foe) - at) else -flat(root.Position - at)
		if dir.Magnitude < 0.1 then
			dir = Vector3.new(0, 0, -1)
		end
		run.Spells.mote(run, climber, at, dir.Unit, def.params.damage * climber.stats.damage)
	end
	run.Spells.fx(run, { t = "ring", p = root.Position - Vector3.new(0, 2.5, 0), r = def.params.radius * S, c = def.color })
	return nil
end

-- Ember Totem: a small post of fire that casts at whatever is nearest.
function handlers.totem(run, climber, def, root)
	if #roomFoes(run, climber, root) == 0 then
		return "No foes for the totem"
	end
	run.totems = run.totems or {}
	for _, totem in run.totems do
		if totem.owner == climber then
			totem.untilAt = os.clock() + def.params.duration
			return nil
		end
	end
	local at = run.Foes.groundOf(run, root.Position)
	local post = Instance.new("Part")
	post.Name = "EmberTotem"
	post.Anchored = true
	post.CanCollide = false
	post.CanQuery = false
	post.Size = Vector3.new(1.4, 5, 1.4)
	post.CFrame = CFrame.new(at + Vector3.new(0, 2.5, 0))
	post.Color = Color3.fromHex("5b3a26")
	post.Material = Enum.Material.Wood
	local flame = Instance.new("Fire")
	flame.Size = 3
	flame.Heat = 4
	flame.Color = def.color
	flame.SecondaryColor = Color3.fromHex("ffd27a")
	flame.Parent = post
	local light = Instance.new("PointLight")
	light.Color = def.color
	light.Range = 14
	light.Brightness = 1.4
	light.Parent = post
	post.Parent = run.world.folder
	table.insert(run.totems, {
		owner = climber,
		part = post,
		top = at + Vector3.new(0, 5.4, 0),
		untilAt = os.clock() + def.params.duration,
		every = def.params.every,
		wait = 0,
		damage = def.params.damage,
		range = def.params.range * S,
	})
	return nil
end

local function stepTotems(run, dt: number)
	if not run.totems then
		return
	end
	local now = os.clock()
	for i = #run.totems, 1, -1 do
		local totem = run.totems[i]
		if now >= totem.untilAt or not run.climbers[totem.owner.player] then
			totem.part:Destroy()
			table.remove(run.totems, i)
			continue
		end
		totem.wait -= dt
		if totem.wait <= 0 and run.phase == "play" then
			local foe = run.Spells.nearestFoe(run, totem.top, totem.range, {})
			if foe then
				totem.wait = totem.every
				local dir = run.Foes.center(foe) - totem.top
				if dir.Magnitude > 0.1 then
					run.Spells.mote(run, totem.owner, totem.top, dir.Unit, totem.damage * totem.owner.stats.damage)
				end
			end
		end
	end
end

Actives.handlers = handlers

function Actives.use(run, climber)
	if run.phase ~= "play" or climber.downed or not climber.book then
		return
	end
	local def = climber.active and Items.activeById[climber.active]
	if not def then
		return refuse(climber, "No item in hand")
	end
	if climber.activeWait > 0 then
		return refuse(climber, `Still recharging ({math.ceil(climber.activeWait)}s)`)
	end
	if climber.coins < def.coinCost then
		return refuse(climber, `Needs {def.coinCost} coins`)
	end
	local root = Party.root(climber)
	if not root then
		return
	end
	local reason = handlers[def.handler](run, climber, def, root)
	if reason then
		return refuse(climber, reason)
	end
	run.Tricks.used(run, climber, def, handlers[def.handler])
	climber.coins -= def.coinCost
	climber.activeWait = def.cooldown
	climber.summary.itemsUsed = (climber.summary.itemsUsed or 0) + 1
	Party.publish(climber)
end

-- Bombs -----------------------------------------------------------------------

local function bombModel(run, at: Vector3): BasePart
	local ball = Instance.new("Part")
	ball.Name = "Bomb"
	ball.Anchored = true
	ball.CanCollide = false
	ball.CanQuery = false
	ball.Shape = Enum.PartType.Ball
	ball.Size = Vector3.one * 2
	ball.Color = Color3.fromHex("4b4f52")
	ball.Material = Enum.Material.Metal
	ball.CFrame = CFrame.new(at + Vector3.new(0, 1, 0))
	local spark = Instance.new("Sparkles")
	spark.SparkleColor = Color3.fromHex("ffd38a")
	spark.Parent = ball
	local light = Instance.new("PointLight")
	light.Color = Color3.fromHex("ffb070")
	light.Range = 8
	light.Brightness = 1.5
	light.Parent = ball
	ball.Parent = run.world.folder
	return ball
end

-- Bottle Rocket: a lit bomb in flight, until it meets something.
Actives.ROCKET_SPEED = 62
Actives.ROCKET_TIME = 1

local function flies(run, bomb, dt: number)
	local flight = bomb.flight
	local from = bomb.position + Vector3.new(0, 3, 0)
	local to = from + flight.dir * Actives.ROCKET_SPEED * dt
	local wall = run.Spells.wallHit(run, from, to, true)
	flight.left -= dt
	local at = if wall then wall.Position - flight.dir * 1.5 else to
	bomb.position = run.Foes.groundOf(run, at)
	bomb.part.Position = bomb.position + Vector3.new(0, 3, 0)
	local met = wall ~= nil or flight.left <= 0
	for _, foe in run.foes do
		met = met or (foe.alive and foe.targetable and flat(foe.position - at).Magnitude < foe.radius + 1.6)
	end
	if met then
		bomb.flight = nil
		bomb.fuse = 0
	end
end

-- `aim` is where the climber looks.
function Actives.placeBomb(run, climber, aim)
	if run.phase ~= "play" or climber.downed or not climber.book then
		return
	end
	if climber.bombs <= 0 then
		return refuse(climber, "No bombs left")
	end
	run.bombs = run.bombs or {}
	local lit = 0
	for _, bomb in run.bombs do
		if bomb.owner == climber and not bomb.powder then
			lit += 1
		end
	end
	if lit >= Actives.MAX_PENDING_BOMBS then
		return refuse(climber, "Too many lit bombs")
	end
	local root = Party.root(climber)
	if not root then
		return
	end
	local at = run.Foes.groundOf(run, root.Position)
	climber.bombs -= 1
	local bomb: any = { owner = climber, position = at, fuse = Actives.BOMB_FUSE, part = bombModel(run, at) }
	table.insert(run.bombs, bomb)
	if (climber.stats.bottle_rocket or 0) > 0 then
		if typeof(aim) ~= "Vector3" or not (aim.Magnitude < 1000) or flat(aim).Magnitude < 0.1 then
			aim = climber.aim or root.CFrame.LookVector
		end
		bomb.flight = { dir = flat(aim).Unit, left = Actives.ROCKET_TIME }
		run.Spells.fx(run, { t = "burst", p = at + Vector3.new(0, 3, 0), c = Color3.fromHex("ffd27a"), n = 8 })
	else
		run.Spells.fx(run, { t = "warn", p = at, r = Actives.BOMB_RADIUS, c = Color3.fromHex("e88a64"), d = Actives.BOMB_FUSE })
	end
	Party.publish(climber)
end

-- Powder Heart: a small one, left where a dash begins. Powder Trail: one
-- where a foe fell.
function Actives.dropPowder(run, climber, small: { fuse: number, radius: number, damage: number }, where: Vector3?)
	local root = Party.root(climber)
	if not root or run.phase ~= "play" then
		return
	end
	local at = run.Foes.groundOf(run, where or root.Position)
	local part = bombModel(run, at)
	part.Size = Vector3.one * 1.2
	run.bombs = run.bombs or {}
	table.insert(run.bombs, {
		owner = climber,
		position = at,
		fuse = small.fuse,
		part = part,
		powder = true,
		radius = small.radius,
		damage = small.damage,
	})
	run.Spells.fx(run, { t = "warn", p = at, r = small.radius, c = Color3.fromHex("e88a64"), d = small.fuse })
end

function Actives.detonate(run, bomb)
	local at = bomb.position
	local radius = bomb.radius or Actives.BOMB_RADIUS
	local climber = bomb.owner
	if bomb.part then
		bomb.part:Destroy()
	end
	run.Spells.fx(
		run,
		{ t = "burst", p = at + Vector3.new(0, 2, 0), c = Color3.fromHex("ffb070"), n = if bomb.powder then 12 else 22, s = "blast" }
	)
	run.Spells.fx(run, { t = "ring", p = at, r = radius, c = Color3.fromHex("e88a64") })
	run.Spells.fx(run, { t = "shake", m = if bomb.powder then 0.1 else 0.4, p = at })
	run.Spells.makeNoise(run, at, 3)
	if run.residue then
		run.lastIgniter = climber
		run.residue:ignite(at, radius * 0.8, true)
	end
	for _, foe in table.clone(run.foes) do
		if foe.alive and foe.targetable and flat(foe.position - at).Magnitude < radius + foe.radius then
			run.Foes.damage(
				run,
				foe,
				bomb.damage or run.Called.bombDamage(run, climber, Actives.BOMB_DAMAGE),
				{ owner = climber, cause = "blast", dir = flat(foe.position - at).Unit }
			)
			if not foe.alive and not foe.inert then
				run.Memory.count(run, climber, "bombardier")
				run.Tricks.bombed(run, climber, foe)
			end
		end
	end
	local root = Party.root(climber)
	local safe = (climber.stats.powder_heart or 0) > 0 or run.Called.is(climber, "bombardier")
	if root and not safe and not climber.downed and flat(root.Position - at).Magnitude < radius then
		climber.lastHarm = "Your own bomb"
		run.Director.hurtClimber(run, climber, Actives.BOMB_SELF_DAMAGE, "Your own bomb")
	end
	for _, prop in run.world.props do
		if prop.hp > 0 and WorldBuilder.propWithin(run.world, prop, at, radius) then
			run.Loot.breakProp(run, prop, climber)
		end
	end
	for id, seam in run.world.seams do
		if not seam.revealed and flat(seam.point - at).Magnitude <= radius + 0.6 * S then
			WorldBuilder.revealSeam(run.world, id)
			run.Director.revealOnMap(run, id)
			run.Spells.fx(run, { t = "burst", p = seam.point + Vector3.new(0, 4, 0), c = Color3.fromHex("d7c3e8"), n = 18 })
			run.Director.announce(run, "A hidden passage", "The old wall gives way.", Color3.fromHex("d7c3e8"))
			for _, c in run.climbersList do
				c.summary.secrets = (c.summary.secrets or 0) + 1
			end
		end
	end
end

-- Moths ---------------------------------------------------------------------

local function bite(run, moth, foe)
	local climber = moth.owner
	local element = climber.book and climber.book.element or ""
	local now = os.clock()
	if element ~= "" and now >= (foe.reactionWait or 0) then
		local reaction, used, arriving = Reactions.find(foe.marks, now, { element })
		if reaction and used then
			local holder = foe.markOwners[used]
			foe.marks[used] = nil
			run.Spells.react(run, foe, reaction, climber, holder, arriving, moth.damage)
		end
		if foe.alive then
			foe.marks[element] = now + Config.REACTION_MEMORY
			foe.markOwners[element] = climber
		end
	end
	if foe.alive then
		run.Foes.damage(run, foe, moth.damage * climber.stats.damage, { owner = climber, cause = "moth" })
	end
end

local function stepMoths(run, dt: number)
	if not run.moths then
		return
	end
	local now = os.clock()
	for i = #run.moths, 1, -1 do
		local moth = run.moths[i]
		local root = Party.root(moth.owner)
		if now > moth.untilAt or not moth.part.Parent or not root or not moth.owner.player.Parent then
			moth.part:Destroy()
			table.remove(run.moths, i)
			continue
		end
		moth.age += dt
		moth.retarget -= dt
		moth.bite -= dt
		if moth.retarget <= 0 then
			moth.retarget = 0.4
			moth.target = run.Spells.nearestFoe(run, moth.position, 7 * S, {})
		end
		local angle = moth.age * 2.6 + moth.slot * math.pi
		local goal = root.Position + Vector3.new(math.cos(angle) * 1.2 * S, 0.9 * S, math.sin(angle) * 1.2 * S)
		local target = moth.target
		if target and target.alive then
			goal = run.Foes.center(target)
			if (moth.position - goal).Magnitude < target.radius + 0.3 * S and moth.bite <= 0 then
				moth.bite = 0.45
				bite(run, moth, target)
			end
		end
		local step = goal - moth.position
		local reach = dt * 7.5 * S
		moth.position = if step.Magnitude <= reach then goal else moth.position + step.Unit * reach
		moth.part.CFrame = CFrame.new(moth.position)
	end
end

function Actives.step(run, dt: number)
	for _, climber in run.climbersList do
		if climber.activeWait > 0 then
			local before = math.ceil(climber.activeWait)
			climber.activeWait = math.max(0, climber.activeWait - dt)
			if math.ceil(climber.activeWait) ~= before then
				climber.player:SetAttribute("ActiveWait", math.ceil(climber.activeWait))
			end
		end
	end
	if run.bombs then
		for i = #run.bombs, 1, -1 do
			local bomb = run.bombs[i]
			run.Keepsakes.stick(run, bomb)
			if bomb.flight then
				flies(run, bomb, dt)
			else
				bomb.fuse -= dt
			end
			if bomb.fuse <= 0 then
				table.remove(run.bombs, i)
				Actives.detonate(run, bomb)
			end
		end
	end
	stepMoths(run, dt)
	stepTotems(run, dt)
end

-- A new floor: lit bombs and moths do not follow.
function Actives.clearFloor(run)
	for _, bomb in run.bombs or {} do
		if bomb.part then
			bomb.part:Destroy()
		end
	end
	run.bombs = {}
	for _, moth in run.moths or {} do
		moth.part:Destroy()
	end
	run.moths = {}
	for _, totem in run.totems or {} do
		totem.part:Destroy()
	end
	run.totems = {}
end

return Actives

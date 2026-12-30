--!nonstrict
-- What a Calling does in a climb, beyond its numbers (Shared/Callings).
--
--   Bombardier   bombs back for every fight, and one more now and then
--   Lamplighter  lanterns light at a walk past, and lit ones burn foes
--   Dancer       a second dash, and dashes that strike
--   Waxwright    a golem of wax that fights ahead, and casts for you
--   Gambler      one relic more in a choice, face down
--   Warden       a shield that throws foes back and grows again
--   Lifelight    allies in the line of a cast are mended; alone, a light
--                that fights beside you

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Callings = require(Shared.Callings)
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local Party = require(script.Parent.Party)

local Called = {}

local S = Config.STUDS_PER_METRE
local WAX = Color3.fromHex("f0dcb0")
local LIGHT = Color3.fromHex("a8e0b0")

local notify = Net.event("Notify")

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function is(climber, id: string): boolean
	return climber ~= nil and climber.calling == id
end
Called.is = is

local function fighting(run)
	return run.phase == "play" and run.activeRoom ~= nil
end

-- Foes that can be struck within `reach` of a spot on the floor.
local function around(run, at: Vector3, reach: number): { any }
	local out = {}
	for _, foe in run.foes do
		if foe.alive and foe.targetable and not foe.inert and flat(foe.position - at).Magnitude < reach + foe.radius then
			table.insert(out, foe)
		end
	end
	return out
end

-- A climber's Calling is settled once, when their profile is read or their
-- saved climb is picked up.
function Called.take(run, climber, id: string?)
	local calling = Callings.byId[id or ""] or Callings.byId[Callings.DEFAULT]
	if not Callings.allowed(run.mode.id) then
		calling = Callings.byId[Callings.DEFAULT]
	end
	local fresh = climber.calling == nil
	climber.calling = calling.id
	climber.player:SetAttribute("Calling", calling.id)
	Party.rebuild(climber)
	if not fresh or calling.id == Callings.DEFAULT then
		return
	end
	Called.onFightBegan(run, climber) -- bombs in hand from the first step
	notify:FireClient(climber.player, {
		title = `Calling: {calling.name}`,
		line = calling.gives,
		color = calling.color,
		kind = "small",
	})
end

-- Bombardier -------------------------------------------------------------------

Called.BOMBS = 3
Called.BOMB_BACK = 5 -- seconds in a fight for one more
Called.BOMB_FORCE = 1.4 -- a bomb's blow against anyone else's, on the first floor
Called.BOMB_DEPTH = 0.4 -- and more of it on every floor above

function Called.bombDamage(run, climber, usual: number): number
	if not is(climber, "bombardier") then
		return usual
	end
	return usual * (Called.BOMB_FORCE + Called.BOMB_DEPTH * (run.depth - 1))
end

local function stepBombs(run, climber, dt: number)
	if not fighting(run) or climber.bombs >= Called.BOMBS then
		climber.bombWait = Called.BOMB_BACK
		return
	end
	climber.bombWait = (climber.bombWait or Called.BOMB_BACK) - dt
	if climber.bombWait <= 0 then
		climber.bombWait = Called.BOMB_BACK
		climber.bombs += 1
		Party.publish(climber)
	end
end

-- Lamplighter ------------------------------------------------------------------

Called.LAMP_REACH = 9 -- studs from a lantern to light it
Called.LAMP_EVERY = 0.5
Called.LAMP_SHARE = 0.25 -- of a bolt of the book, each time

local function stepLamps(run, climber, root: BasePart, dt: number)
	local id = run.activeRoom or run.yardRoom or run.Builder.roomAt(run.world, root.Position)
	local room = run.world.rooms[id or ""]
	if not room then
		return
	end
	if not climber.downed then
		for _, lantern in room.lanterns do
			if not lantern.burning and flat(lantern.position - root.Position).Magnitude < Called.LAMP_REACH then
				run.Director.relight(run, room, lantern, climber)
			end
		end
	end
	climber.lampWait = (climber.lampWait or 0) - dt
	if climber.lampWait > 0 or not climber.book then
		return
	end
	climber.lampWait = Called.LAMP_EVERY
	-- Two Lamplighters do not burn a foe twice.
	for _, other in run.climbersList do
		if other == climber then
			break
		elseif is(other, "lamplighter") then
			return
		end
	end
	local damage = run.Spells.baseDamage(climber) * Called.LAMP_SHARE
	for _, foe in table.clone(run.foes) do
		if foe.alive and foe.targetable and not foe.inert then
			for _, lantern in room.lanterns do
				if lantern.burning and flat(lantern.position - foe.position).Magnitude < Config.LANTERN_REACH then
					run.Spells.fx(run, { t = "burst", p = run.Foes.center(foe), c = Callings.byId.lamplighter.color, n = 2 })
					run.Foes.damage(run, foe, damage, { owner = climber, cause = "dot" })
					break
				end
			end
		end
	end
end

-- Dancer -----------------------------------------------------------------------

Called.DANCE_WIDTH = 0.9 * S
Called.DANCE_SHARE = 1.35 -- bolts of the book

-- Waxwright --------------------------------------------------------------------

Called.GOLEM_HITS = 6
Called.GOLEM_REST = 7 -- seconds melted
Called.GOLEM_SPEED = 22
Called.GOLEM_AHEAD = 7 -- studs before its maker, with nobody to fight
Called.GOLEM_LEASH = 24
Called.GOLEM_EVERY = 0.9
Called.GOLEM_SHARE = 0.9 -- bolts of the book
Called.GOLEM_LURE = 9 * S

local function part(name: string, size: Vector3, color: Color3, offset: CFrame, ball: boolean?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = size
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	if ball then
		p.Shape = Enum.PartType.Ball
	end
	p:SetAttribute("Offset", offset)
	return p
end

local function sculpt(run, at: Vector3)
	local dark = WAX:Lerp(Color3.fromHex("a07840"), 0.35)
	local model = Instance.new("Model")
	model.Name = "WaxGolem"
	local soot = Color3.fromHex("3a2a22")
	local flame = part("Flame", Vector3.one * 0.8, Color3.fromHex("ffd27a"), CFrame.new(0, 7.1, -0.2), true)
	flame.Material = Enum.Material.Neon
	-- A candle that got up: a fat stub of wax, slumped at the foot, its wick alight.
	local parts = {
		part("Belly", Vector3.one * 3.9, WAX, CFrame.new(0, 2.6, 0), true),
		part("Head", Vector3.one * 2.5, WAX, CFrame.new(0, 5, -0.2), true),
		part("ArmL", Vector3.one * 1.6, dark, CFrame.new(-2.3, 2.7, -0.8), true),
		part("ArmR", Vector3.one * 1.6, dark, CFrame.new(2.3, 2.7, -0.8), true),
		part("FootL", Vector3.one * 1.7, dark, CFrame.new(-1.1, 0.7, -0.3), true),
		part("FootR", Vector3.one * 1.7, dark, CFrame.new(1.1, 0.7, -0.3), true),
		part("EyeL", Vector3.one * 0.45, soot, CFrame.new(-0.5, 5.2, -1.3), true),
		part("EyeR", Vector3.one * 0.45, soot, CFrame.new(0.5, 5.2, -1.3), true),
		part("Wick", Vector3.new(0.22, 0.9, 0.22), soot, CFrame.new(0, 6.5, -0.2)),
		flame,
	}
	local light = Instance.new("PointLight")
	light.Color = Color3.fromHex("ffd27a")
	light.Range = 12
	light.Parent = flame
	for _, p in parts do
		p.CFrame = CFrame.new(at) * p:GetAttribute("Offset")
		p.Parent = model
	end
	model.Parent = run.world.folder
	return model, parts
end

local function unmake(climber)
	local golem = climber.golem
	if golem then
		climber.golem = nil
		golem.model:Destroy()
	end
end

local function ahead(climber, root: BasePart): Vector3
	local face = flat(climber.aim or root.CFrame.LookVector)
	return if face.Magnitude > 0.1 then face.Unit else Vector3.new(0, 0, -1)
end

local function stepGolem(run, climber, root: BasePart, dt: number)
	local now = os.clock()
	local golem = climber.golem
	if climber.downed then
		unmake(climber)
		return
	end
	if not golem then
		if now < (climber.golemBack or 0) or not climber.book then
			return
		end
		local at = run.Foes.groundOf(run, root.Position + ahead(climber, root) * 3)
		local model, parts = sculpt(run, at)
		climber.golem =
			{ model = model, parts = parts, at = at, left = Called.GOLEM_HITS, hitAt = now + 0.5, swing = 0, face = ahead(climber, root) }
		run.Spells.fx(run, { t = "burst", p = at + Vector3.new(0, 3, 0), c = WAX, n = 10 })
		return
	end
	-- Whom it goes for: the nearest foe its maker is not far from.
	local target, best = nil, math.huge
	for _, foe in run.foes do
		if foe.alive and foe.targetable and not foe.inert and flat(foe.position - root.Position).Magnitude < Called.GOLEM_LEASH then
			local d = flat(foe.position - golem.at).Magnitude - foe.radius
			if d < best then
				target, best = foe, d
			end
		end
	end
	local goal = if target then target.position else root.Position + ahead(climber, root) * Called.GOLEM_AHEAD
	local gap = flat(goal - golem.at)
	local reach = if target then target.radius + 2.6 else 0.6
	if flat(golem.at - root.Position).Magnitude > Called.GOLEM_LEASH * 1.6 then
		golem.at = run.Foes.groundOf(run, root.Position) -- left behind by a door or a stair
	elseif gap.Magnitude > reach then
		local step = gap.Unit * math.min(Called.GOLEM_SPEED * dt, gap.Magnitude - reach * 0.9)
		if not run.Spells.wallHit(run, golem.at + Vector3.new(0, 2, 0), golem.at + step + gap.Unit * 1.5 + Vector3.new(0, 2, 0)) then
			golem.at = run.Foes.groundOf(run, golem.at + step)
		elseif flat(root.Position - golem.at).Magnitude > 6 then
			-- Something stands in the way: back to its maker, then round.
			golem.at = run.Foes.groundOf(run, golem.at + flat(root.Position - golem.at).Unit * Called.GOLEM_SPEED * dt)
		end
	end
	if gap.Magnitude > 0.5 then
		golem.face = gap.Unit
	end
	golem.swing = math.max(0, golem.swing - dt * 4)
	golem.wait = (golem.wait or 0) - dt
	if target and best < 3.2 and golem.wait <= 0 then
		golem.wait = Called.GOLEM_EVERY
		golem.swing = 1
		run.Foes.damage(run, target, run.Spells.baseDamage(climber) * Called.GOLEM_SHARE, {
			owner = climber,
			cause = "companion",
			dir = golem.face,
			knockback = 1.2,
		})
	end
	for _, foe in run.foes do
		if foe.alive and foe.contact and not foe.inert and flat(foe.position - golem.at).Magnitude < foe.radius + 2 then
			Called.strikeGolem(run, climber)
			break
		end
	end
	if not climber.golem then
		return
	end
	local stand = CFrame.lookAt(golem.at, golem.at + golem.face)
	local bob = if gap.Magnitude > reach then math.abs(math.sin(now * 9)) * 0.4 else 0
	for _, p in golem.parts do
		local offset = p:GetAttribute("Offset")
		if p.Name == "ArmL" or p.Name == "ArmR" then
			offset = offset * CFrame.new(0, golem.swing * 0.8, -golem.swing * 1.8)
		end
		p.CFrame = stand * CFrame.new(0, bob, 0) * offset
	end
end

-- A blow the golem takes. It stands six and melts for a while.
function Called.strikeGolem(run, climber)
	local golem = climber.golem
	local now = os.clock()
	if not golem or now < golem.hitAt then
		return
	end
	golem.hitAt = now + 0.5
	golem.left -= 1
	run.Spells.fx(run, { t = "burst", p = golem.at + Vector3.new(0, 3, 0), c = WAX, n = if golem.left <= 0 then 16 else 5 })
	if golem.left <= 0 then
		unmake(climber)
		climber.golemBack = now + Called.GOLEM_REST
	end
end

-- The golem an ember flies into, if there is one.
function Called.golemHit(run, from: Vector3, to: Vector3, radius: number)
	for _, climber in run.climbersList do
		local golem = climber.golem
		if golem and run.Spells.touch(from, to, golem.at + Vector3.new(0, 3, 0), 2 + radius, golem.at.Y, golem.at.Y + 6) then
			return climber
		end
	end
	return nil
end

-- Half of the foes near a golem go for it instead of its maker.
function Called.lure(run, foe): Vector3?
	if foe.boss or foe.id % 2 ~= 0 then
		return nil
	end
	for _, climber in run.climbersList do
		local golem = climber.golem
		if golem and flat(golem.at - foe.position).Magnitude < Called.GOLEM_LURE then
			return golem.at
		end
	end
	return nil
end

-- Where a cast leaves from and which way: the golem's hands, toward the
-- spot its maker aims at.
function Called.castFrom(run, climber, origin: Vector3, dir: Vector3): (Vector3, Vector3)
	local golem = climber.golem
	if not golem or not is(climber, "waxwright") then
		return origin, dir
	end
	local hands = golem.at + Vector3.new(0, 3.6, 0)
	-- Aimed away from the golem, or with a wall between, it is its maker who casts.
	if flat(hands - origin):Dot(flat(dir)) < 0 or run.Spells.wallHit(run, origin, hands) then
		return origin, dir
	end
	local far = origin + dir * 60
	local wall = run.Spells.wallHit(run, origin, far)
	local aim = if wall then wall.Position else far
	local nearest = (aim - origin).Magnitude
	for _, foe in run.foes do
		if foe.alive and foe.targetable then
			local center = run.Foes.center(foe)
			local t = run.Spells.touch(origin, aim, center, foe.radius + 0.8, run.Spells.low(foe), run.Spells.top(foe))
			if t and (center - origin).Magnitude < nearest then
				nearest = (center - origin).Magnitude
				aim = center
			end
		end
	end
	local to = aim - hands
	-- Something behind the golem is its maker's to hit.
	if to.Magnitude < 1 or flat(to).Magnitude < 0.5 or flat(to).Unit:Dot(flat(dir).Unit) < 0.2 then
		return origin, dir
	end
	return hands + flat(to).Unit * math.min(1.6, flat(to).Magnitude / 2), to.Unit
end

-- The same for the later beats of a cast, from the hand of its caster.
function Called.again(run, climber, hand: Vector3, dir: Vector3): (Vector3, Vector3)
	if climber.golem then
		local aim = climber.aim or dir
		return Called.castFrom(run, climber, hand + flat(aim) * 2, aim)
	end
	return hand + flat(dir) * 2, dir
end

-- Gambler ----------------------------------------------------------------------

Called.DOWN_BOOST = 3 -- how much likelier a rare one is, face down

-- Warden -----------------------------------------------------------------------

Called.SHIELD_BACK = 16 -- seconds after a blow
Called.SHIELD_REACH = 3 * S
Called.SHIELD_SHARE = 1.6 -- bolts of the book

local function stepShield(climber, dt: number)
	local most = math.floor(climber.stats.shield)
	if climber.downed or climber.shieldLeft >= most then
		climber.shieldWait = Called.SHIELD_BACK
		return
	end
	climber.shieldWait = (climber.shieldWait or Called.SHIELD_BACK) - dt
	if climber.shieldWait <= 0 then
		climber.shieldWait = Called.SHIELD_BACK
		climber.shieldLeft += 1
		Party.publish(climber)
	end
end

function Called.onBlocked(run, climber)
	if not is(climber, "warden") then
		return
	end
	climber.shieldWait = Called.SHIELD_BACK
	local root = Party.root(climber)
	if not root then
		return
	end
	run.Spells.fx(run, { t = "ring", p = run.Foes.groundOf(run, root.Position), r = Called.SHIELD_REACH, c = Callings.byId.warden.color })
	for _, foe in around(run, root.Position, Called.SHIELD_REACH) do
		local away = flat(foe.position - root.Position)
		run.Foes.damage(run, foe, run.Spells.baseDamage(climber) * Called.SHIELD_SHARE, {
			owner = climber,
			cause = "blast",
			dir = if away.Magnitude > 0.1 then away.Unit else Vector3.new(0, 0, -1),
			knockback = 3,
		})
	end
end

-- Lifelight --------------------------------------------------------------------

Called.MEND_WAIT = 6 -- seconds before the same ally can be mended again
Called.MEND_REACH = 45
Called.MEND_WIDTH = 4
Called.HELPER_EVERY = 1
Called.HELPER_REACH = 13 * S
Called.HELPER_SHARE = 0.75 -- of a bolt of the book

local function mendAllies(run, climber, origin: Vector3, dir: Vector3)
	local now = os.clock()
	local ahead_ = flat(dir)
	if ahead_.Magnitude < 0.01 then
		return
	end
	ahead_ = ahead_.Unit
	for _, ally in run.climbersList do
		local root = Party.root(ally)
		if ally == climber or not root or ally.downed or ally.hp >= ally.stats.max_hp or now < (ally.mendedUntil or 0) then
			continue
		end
		local to = flat(root.Position - origin)
		local along = to:Dot(ahead_)
		if along < 0 or along > Called.MEND_REACH or (to - ahead_ * along).Magnitude > Called.MEND_WIDTH then
			continue
		end
		if run.Spells.wallHit(run, origin, root.Position) then
			continue
		end
		ally.mendedUntil = now + Called.MEND_WAIT
		Party.heal(ally, 1)
		run.Spells.fx(run, { t = "burst", p = root.Position, c = LIGHT, n = 12 })
		run.Spells.fx(run, { t = "beam", a = origin, b = root.Position, c = LIGHT })
	end
end

local function dismiss(climber)
	if climber.helper then
		climber.helper:Destroy()
		climber.helper = nil
	end
end

local function stepHelper(run, climber, root: BasePart, dt: number)
	if #run.climbersList > 1 or climber.downed then
		dismiss(climber)
		return
	end
	local now = os.clock()
	local ball = climber.helper
	if not ball then
		ball = part("LifeSpark", Vector3.one * 1.1, LIGHT, CFrame.new(), true)
		ball.Material = Enum.Material.Neon
		local light = Instance.new("PointLight")
		light.Color = LIGHT
		light.Range = 14
		light.Parent = ball
		ball.Parent = run.world.folder
		climber.helper = ball
	end
	local at = root.Position + Vector3.new(math.cos(now * 1.7) * 3, 2.4 + math.sin(now * 2.3) * 0.5, math.sin(now * 1.7) * 3)
	ball.CFrame = CFrame.new(at)
	climber.helperWait = (climber.helperWait or 0) - dt
	if climber.helperWait > 0 or not fighting(run) or not climber.book then
		return
	end
	local foe = run.Spells.nearestFoe(run, at, Called.HELPER_REACH, {})
	if not foe or run.Spells.wallHit(run, at, run.Foes.center(foe)) then
		return
	end
	climber.helperWait = Called.HELPER_EVERY
	run.Spells.fx(run, { t = "beam", a = at, b = run.Foes.center(foe), c = LIGHT })
	run.Foes.damage(run, foe, run.Spells.baseDamage(climber) * Called.HELPER_SHARE, {
		owner = climber,
		cause = "companion",
		dir = (run.Foes.center(foe) - at).Unit,
		knockback = 0.3,
	})
end

-- The moments of a climb ---------------------------------------------------------

function Called.onFightBegan(_run, climber)
	if is(climber, "bombardier") and climber.bombs < Called.BOMBS then
		climber.bombs = Called.BOMBS
		Party.publish(climber)
	end
end

function Called.onDash(run, climber, dir: Vector3)
	local root = Party.root(climber)
	-- A Comet Stride strikes on its own, and harder.
	if is(climber, "dancer") and root and (climber.stats.comet_stride or 0) <= 0 then
		run.Greats.sweep(run, climber, root, dir, Called.DANCE_WIDTH, Called.DANCE_SHARE)
	end
end

function Called.afterCast(run, climber, origin: Vector3, dir: Vector3)
	if is(climber, "lifelight") and #run.climbersList > 1 then
		mendAllies(run, climber, origin, dir)
	end
end

function Called.onRoomCleared(run, climber)
	if is(climber, "lifelight") and #run.climbersList == 1 then
		Party.heal(climber, 1)
	end
end

function Called.step(run, dt: number)
	if run.phase ~= "play" then
		return
	end
	for _, climber in run.climbersList do
		local root = Party.root(climber)
		local id = climber.calling
		if not root or not id or id == Callings.DEFAULT then
			continue
		end
		if id == "bombardier" then
			stepBombs(run, climber, dt)
		elseif id == "lamplighter" then
			stepLamps(run, climber, root, dt)
		elseif id == "waxwright" then
			stepGolem(run, climber, root, dt)
		elseif id == "warden" then
			stepShield(climber, dt)
		elseif id == "lifelight" then
			stepHelper(run, climber, root, dt)
		end
	end
end

-- A climber leaves, or the floor goes: nothing of theirs stays behind.
function Called.clear(climber)
	unmake(climber)
	dismiss(climber)
end

return Called

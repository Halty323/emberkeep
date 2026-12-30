--!nonstrict
-- The six relics that come with the floors a deed opens (Shared/Waking):
--
--   Paper Birds      every fifth cast folds one; it follows, then dives
--   Tin Soldier      fights beside you, and stands up again for every fight
--   Stained Glass    lanterns have colours, and spells flying past them
--                    take on their element
--   Piggy Bank       coins held grow by a quarter as a floor ends
--   Slow Match       a bomb sticks to the first foe it touches (Actives)
--   Dragon's Throat  every tenth cast is a breath of your element

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Forge = require(Shared.Forge)
local Stats = require(Shared.Stats)

local Party = require(script.Parent.Party)

local Keepsakes = {}

local S = Config.STUDS_PER_METRE
local GOLD = Color3.fromHex("ffd27a")
local PAPER = Color3.fromHex("f6f0dc")

local function has(climber, stat: string): boolean
	return (climber.stats[stat] or 0) > 0
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function fighting(run, foe): boolean
	return foe.alive and foe.targetable and not foe.inert and foe.room ~= nil and foe.room.id == run.activeRoom
end

local function piece(name: string, size: Vector3, color: Color3, offset: CFrame, shape: Enum.PartType?): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = false, false, false, false
	p.Size = size
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	if shape then
		p.Shape = shape
	end
	p:SetAttribute("Offset", offset)
	return p
end

local function build(run, name: string, parts: { BasePart })
	local model = Instance.new("Model")
	model.Name = name
	for _, p in parts do
		p.Parent = model
	end
	model.Parent = run.world.folder
	return { model = model, parts = parts }
end

local function pose(body, at: CFrame)
	for _, p in body.parts do
		p.CFrame = at * p:GetAttribute("Offset")
	end
end

-- Paper Birds --------------------------------------------------------------------------

Keepsakes.FOLD_EVERY = 5 -- casts
Keepsakes.BIRDS = 3 -- the most that follow at once
Keepsakes.BIRD_SHARE = 1.1 -- bolts of the book
local BIRD_WAITS = 0.7 -- seconds before it looks for a foe
local BIRD_SEES = 11 * S
local BIRD_SPEED = 48

local function fold(run, climber, root: BasePart)
	climber.birds = climber.birds or {}
	if #climber.birds >= Keepsakes.BIRDS then
		return
	end
	local body = build(run, "PaperBird", {
		piece("Fold", Vector3.new(0.5, 0.35, 2), PAPER, CFrame.identity),
		piece("WingL", Vector3.new(1.7, 0.1, 1), PAPER, CFrame.new(-0.95, 0.25, 0.1) * CFrame.Angles(0, 0, math.rad(-24))),
		piece("WingR", Vector3.new(1.7, 0.1, 1), PAPER, CFrame.new(0.95, 0.25, 0.1) * CFrame.Angles(0, 0, math.rad(24))),
	})
	table.insert(climber.birds, { body = body, at = root.Position + Vector3.new(0, 3, 0), age = 0, face = Vector3.new(0, 0, -1) })
	run.Spells.fx(run, { t = "burst", p = root.Position + Vector3.new(0, 3, 0), c = PAPER, n = 5, s = "open" })
end

local function stepBirds(run, climber, root: BasePart?, dt: number)
	local birds = climber.birds
	for i = #birds, 1, -1 do
		local bird = birds[i]
		bird.age += dt
		local target = bird.target
		if target and not fighting(run, target) then
			target, bird.target = nil, nil
		end
		if not target and bird.age > BIRD_WAITS then
			local best = BIRD_SEES
			for _, foe in run.foes do
				if fighting(run, foe) then
					local d = (run.Foes.center(foe) - bird.at).Magnitude
					if d < best then
						target, best = foe, d
					end
				end
			end
			bird.target = target
		end
		local goal = if target
			then run.Foes.center(target)
			else (if root then root.Position else bird.at) + Vector3.new(
				math.cos(bird.age * 2 + i * 2.1) * 3.6,
				3 + math.sin(bird.age * 3 + i) * 0.5,
				math.sin(bird.age * 2 + i * 2.1) * 3.6
			)
		local gap = goal - bird.at
		local far = (if target then BIRD_SPEED else math.max(16, gap.Magnitude * 4)) * dt
		if gap.Magnitude > 0.05 then
			bird.at += gap.Unit * math.min(far, gap.Magnitude)
			bird.face = gap.Unit
		end
		if target and gap.Magnitude < target.radius + 1.2 then
			table.remove(birds, i)
			bird.body.model:Destroy()
			run.Spells.fx(run, { t = "burst", p = bird.at, c = PAPER, n = 7, s = "open" })
			run.Foes.damage(run, target, run.Spells.baseDamage(climber) * Keepsakes.BIRD_SHARE, {
				owner = climber,
				cause = "companion",
				dir = bird.face,
			})
		else
			pose(bird.body, CFrame.lookAt(bird.at, bird.at + bird.face))
		end
	end
end

-- Tin Soldier -----------------------------------------------------------------------------

Keepsakes.SOLDIER = { hits = 3, speed = 18, every = 1.1, share = 0.5, sees = 9 * S, leash = 13 * S }

local function enlist(run, at: Vector3)
	local red, blue = Color3.fromHex("c0453c"), Color3.fromHex("3a4a7a")
	local tin, skin = Color3.fromHex("c8ccd4"), Color3.fromHex("e8b894")
	local body = build(run, "TinSoldier", {
		piece("Coat", Vector3.new(1.3, 1.5, 0.9), red, CFrame.new(0, 2, 0)),
		piece("Belt", Vector3.new(1.35, 0.22, 0.95), Color3.fromHex("f4ead0"), CFrame.new(0, 1.6, 0)),
		piece("Head", Vector3.one * 1.05, skin, CFrame.new(0, 3.2, 0), Enum.PartType.Ball),
		piece("Shako", Vector3.new(0.95, 1.1, 0.95), blue, CFrame.new(0, 4.1, 0)),
		piece("Plume", Vector3.new(0.25, 0.6, 0.25), red, CFrame.new(0, 4.9, -0.35)),
		piece("LegL", Vector3.new(0.5, 1.3, 0.6), blue, CFrame.new(-0.35, 0.65, 0)),
		piece("LegR", Vector3.new(0.5, 1.3, 0.6), blue, CFrame.new(0.35, 0.65, 0)),
		piece("Musket", Vector3.new(0.22, 0.22, 2.6), Color3.fromHex("6a4a2c"), CFrame.new(0.8, 2.1, -0.9)),
		piece("Bayonet", Vector3.new(0.14, 0.14, 1), tin, CFrame.new(0.8, 2.1, -2.6)),
	})
	run.Spells.fx(run, { t = "burst", p = at + Vector3.new(0, 2, 0), c = tin, n = 8, s = "coin" })
	return body
end

local function stepSoldier(run, climber, root: BasePart, dt: number)
	local rules = Keepsakes.SOLDIER
	local now = os.clock()
	local tin = climber.soldier
	if not tin then
		local at = run.Foes.groundOf(run, root.Position + Vector3.new(2.5, 0, 0))
		tin = { body = enlist(run, at), at = at, face = Vector3.new(0, 0, -1), left = rules.hits, hitAt = 0, wait = 0.6, thrust = 0 }
		climber.soldier = tin
	end
	if tin.fellIn and tin.fellIn ~= run.activeRoom and run.activeRoom then
		-- The next fight: on his feet again.
		tin.fellIn, tin.left = nil, rules.hits
		tin.at = run.Foes.groundOf(run, root.Position + Vector3.new(2.5, 0, 0))
		run.Spells.fx(run, { t = "burst", p = tin.at + Vector3.new(0, 2, 0), c = GOLD, n = 10, s = "coin" })
	end
	if tin.fellIn then
		return
	end
	local target, best = nil, rules.sees
	for _, foe in run.foes do
		if fighting(run, foe) and flat(foe.position - root.Position).Magnitude < rules.leash then
			local d = flat(foe.position - tin.at).Magnitude - foe.radius
			if d < best then
				target, best = foe, d
			end
		end
	end
	local goal = if target then target.position else root.Position + root.CFrame.RightVector * 3
	local gap = flat(goal - tin.at)
	local reach = if target then target.radius + 2.8 else 1.2
	if flat(tin.at - root.Position).Magnitude > rules.leash * 1.5 then
		tin.at = run.Foes.groundOf(run, root.Position)
	elseif gap.Magnitude > reach then
		local step = gap.Unit * math.min(rules.speed * dt, gap.Magnitude - reach * 0.9)
		local up = Vector3.new(0, 2, 0)
		if run.Spells.wallHit(run, tin.at + up, tin.at + step + gap.Unit * 1.2 + up) then
			local home = flat(root.Position - tin.at)
			step = if home.Magnitude > 4 then home.Unit * rules.speed * dt else Vector3.zero
		end
		tin.at = run.Foes.groundOf(run, tin.at + step)
	end
	if gap.Magnitude > 0.5 then
		tin.face = gap.Unit
	end
	tin.wait -= dt
	tin.thrust = math.max(0, tin.thrust - dt * 5)
	if target and gap.Magnitude < target.radius + 3.6 and tin.wait <= 0 then
		tin.wait, tin.thrust = rules.every, 1
		run.Foes.damage(run, target, run.Spells.baseDamage(climber) * rules.share, { owner = climber, cause = "companion", dir = tin.face })
	end
	local down = false
	if now >= tin.hitAt then
		for _, foe in run.foes do
			if fighting(run, foe) and foe.contact and flat(foe.position - tin.at).Magnitude < foe.radius + 1.3 then
				tin.hitAt = now + 0.9
				tin.left -= 1
				run.Spells.fx(run, { t = "burst", p = tin.at + Vector3.new(0, 2, 0), c = Color3.fromHex("c8ccd4"), n = 5 })
				down = tin.left <= 0
				break
			end
		end
	end
	local stand = CFrame.lookAt(tin.at, tin.at + tin.face)
	if down then
		tin.fellIn = run.activeRoom or ""
		pose(tin.body, stand * CFrame.new(0, 0.5, 0) * CFrame.Angles(math.rad(88), 0, 0))
		return
	end
	-- Tin legs do not bend: he rocks from one to the other.
	local rock = if gap.Magnitude > reach then math.sin(now * 11) * 0.12 else 0
	pose(tin.body, stand * CFrame.Angles(0, 0, rock) * CFrame.new(0, 0, -tin.thrust * 1.1))
end

-- Stained Glass ------------------------------------------------------------------------------

Keepsakes.GLASS_REACH = 11 -- studs from the line a spell flew along
local COLOURS = { "ember", "frost", "storm", "venom", "tide", "radiance" }

function Keepsakes.glassOf(lantern): string
	return COLOURS[lantern.id % #COLOURS + 1]
end

-- The elements a hit brings, with whatever it flew past.
function Keepsakes.stained(run, climber, elements: { string }, at: Vector3): { string }
	local root = Party.root(climber)
	local room = run.world.rooms[run.activeRoom or ""]
	if not has(climber, "stained_glass") or not root or not room then
		return elements
	end
	local from = flat(root.Position)
	local way = flat(at) - from
	local best, near = nil, Keepsakes.GLASS_REACH
	for _, lantern in room.lanterns do
		if lantern.burning and not table.find(elements, Keepsakes.glassOf(lantern)) then
			local p = flat(lantern.position)
			local t = math.clamp((p - from):Dot(way) / math.max(1, way:Dot(way)), 0, 1)
			local d = (from + way * t - p).Magnitude
			if d < near then
				best, near = lantern, d
			end
		end
	end
	if not best then
		return elements
	end
	local out = table.clone(elements)
	table.insert(out, Keepsakes.glassOf(best))
	climber.stainedHits = (climber.stainedHits or 0) + 1
	return out
end

local function tint(run)
	local room = run.world.rooms[run.activeRoom or ""]
	for _, lantern in if room then room.lanterns else {} do
		if lantern.burning then
			local color = Color3.fromHex(Forge.ELEMENTS[Keepsakes.glassOf(lantern)].colors[1])
			lantern.flame.Color = color
			lantern.light.Color = color
		end
	end
end

-- Dragon's Throat --------------------------------------------------------------------------------

Keepsakes.BREATH = { every = 10, reach = 9.5 * S, half = math.rad(38), casts = 7, most = 14 }

-- Whether this cast is a breath instead; if so, it has happened.
function Keepsakes.breathes(run, climber, origin: Vector3, dir: Vector3, scale: number): boolean
	if not has(climber, "dragons_throat") then
		return false
	end
	climber.throat = (climber.throat or 0) + 1
	if climber.throat < Keepsakes.BREATH.every then
		return false
	end
	climber.throat = 0
	local breath, book = Keepsakes.BREATH, climber.book
	local way = flat(dir)
	way = if way.Magnitude > 0.05 then way.Unit else Vector3.new(0, 0, -1)
	local color = book.color or GOLD
	local ground = run.Foes.groundOf(run, origin)
	for i = 0, 2 do
		run.Spells.fx(run, { t = "gust", p = ground + Vector3.new(0, i * 1.5, 0), d = way, r = breath.reach, c = color })
	end
	run.Spells.fx(run, { t = "burst", p = origin + way * breath.reach * 0.5, c = color, n = 30, s = "blast" })
	run.Spells.fx(run, { t = "shake", m = 0.3, p = origin })
	run.Spells.makeNoise(run, origin, 2)
	local stats = Stats.forSpell(climber.stats, book.effects or {})
	local damage = run.Spells.baseDamage(climber) * breath.casts * scale
	local struck = 0
	for _, foe in table.clone(run.foes) do
		if not foe.alive or not foe.targetable or (foe.inert and not foe.mark) or struck >= breath.most then
			continue
		end
		local to = flat(foe.position - origin)
		local center = run.Foes.center(foe)
		local close = to.Magnitude < foe.radius + 3
		if
			to.Magnitude < breath.reach + foe.radius
			and (close or to.Unit:Dot(way) > math.cos(breath.half))
			and not run.Spells.wallHit(run, origin, center)
		then
			struck += 1
			-- As a shard would be: a breath throws no shards of its own.
			run.Spells.strike(run, climber, foe, damage, stats, climber.elements, way, center, "breath", color, true)
		end
	end
	climber.breaths = (climber.breaths or 0) + 1
	return true
end

-- Slow Match ---------------------------------------------------------------------------------------

-- A lit bomb looks for somebody to hold on to.
function Keepsakes.stick(run, bomb)
	if bomb.powder or not bomb.owner or not has(bomb.owner, "slow_match") then
		return
	end
	if not bomb.stuck then
		for _, foe in run.foes do
			if fighting(run, foe) and flat(foe.position - bomb.position).Magnitude < foe.radius + 2.4 then
				bomb.stuck = foe
				bomb.flight = nil
				table.insert(run.hitQueue, { p = run.Foes.center(foe) + Vector3.new(0, 3, 0), r = "Stuck!", c = Color3.fromHex("ffb070") })
				break
			end
		end
	end
	if bomb.stuck and bomb.stuck.alive then
		bomb.position = run.Foes.groundOf(run, bomb.stuck.position)
		bomb.part.Position = run.Foes.center(bomb.stuck) + Vector3.new(0, bomb.stuck.height / 2 + 0.6, 0)
	end
end

-- Piggy Bank ------------------------------------------------------------------------------------------

Keepsakes.PIG = { share = 0.25, most = 40 }

function Keepsakes.newFloor(run, climber)
	if not has(climber, "piggy_bank") or climber.coins <= 0 then
		return
	end
	local more = math.min(Keepsakes.PIG.most, math.ceil(climber.coins * Keepsakes.PIG.share))
	climber.coins += more
	Party.publish(climber)
	run.Director.feed(run, climber, `Piggy Bank: {more} more coins`, GOLD)
end

-- For Powers and the director ------------------------------------------------------------------------------

function Keepsakes.afterCast(run, climber)
	local root = Party.root(climber)
	if has(climber, "paper_birds") and root then
		climber.folds = (climber.folds or 0) + 1
		if climber.folds >= Keepsakes.FOLD_EVERY then
			climber.folds = 0
			fold(run, climber, root)
		end
	end
end

-- Whatever follows a climber about goes with them.
function Keepsakes.clear(climber)
	if climber.soldier then
		climber.soldier.body.model:Destroy()
		climber.soldier = nil
	end
	for _, bird in climber.birds or {} do
		bird.body.model:Destroy()
	end
	climber.birds = nil
end

function Keepsakes.step(run, dt: number)
	local glass = false
	for _, climber in run.climbersList do
		local root = Party.root(climber)
		glass = glass or has(climber, "stained_glass")
		if climber.birds then
			stepBirds(run, climber, root, dt)
		end
		if has(climber, "tin_soldier") and root and not climber.downed and not climber.spectating then
			stepSoldier(run, climber, root, dt)
		end
	end
	run.glassTick = (run.glassTick or 0) - dt
	if glass and run.glassTick <= 0 then
		run.glassTick = 0.5
		tint(run)
	end
end

return Keepsakes

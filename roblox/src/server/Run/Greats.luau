--!nonstrict
-- The twelve Great Relics (Shared/Relics, rarity "great"): each changes how
-- a climber plays, and nobody carries two. One is offered after a boss
-- falls (Loot.greatStand), out of those the climber's deeds have opened.
--
-- Orbit Heart and part of Storm Kite are in Shared/Bends, Blood Candle in
-- Shared/Stats. The rest is here.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Forge = require(Shared.Forge)
local Net = require(Shared.Net)
local Relics = require(Shared.Relics)
local Rng = require(Shared.Rng)
local Stats = require(Shared.Stats)

local Party = require(script.Parent.Party)
local Rules = require(script.Parent.Rules)

local Greats = {}

local S = Config.STUDS_PER_METRE
local HAND = Vector3.new(0, 1.4, 0)
local WAX = Color3.fromHex("f0dfb8")
local GOLD = Relics.RARITY_COLOR.great
local notify = Net.event("Notify")
local offerEvent = Net.event("Offer")

local function has(climber, stat: string): boolean
	return (climber.stats[stat] or 0) > 0
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function going(run): boolean
	return run.alive and run.phase == "play"
end

local function piece(name: string, size: Vector3, color: Color3, material: Enum.Material, at: CFrame, parent: Instance): Part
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
	p.Parent = parent
	return p
end

-- Charged Wick ----------------------------------------------------------------------

Greats.CHARGE_MOST = 5
Greats.CHARGE_EXTRA = 0.05 -- each cast gathered makes the whole this much better
Greats.CHARGE_SIZE = 0.35

-- One more cast gathered in the hand.
function Greats.gather(run, climber, aim: Vector3, assisted: boolean, now: number)
	local n = math.min(Greats.CHARGE_MOST, (climber.charge or 0) + 1)
	local grown = n ~= climber.charge
	climber.charge = n
	climber.gather = { aim = aim, assisted = assisted, at = now }
	if grown then
		climber.player:SetAttribute("Charge", n)
		local root = Party.root(climber)
		if root then
			local at = root.Position + HAND + flat(aim).Unit * 2
			run.Spells.fx(run, { t = "burst", p = at, c = climber.book.color, n = 2 + 2 * n })
		end
	end
end

-- Lets it go: how many casts this one is worth.
function Greats.letGo(climber): number
	local n = climber.charge or 0
	climber.charge = 0
	climber.gather = nil
	climber.player:SetAttribute("Charge", 0)
	return n
end

local function stepCharge(run, climber, now: number)
	local gather = climber.gather
	if not gather then
		return
	end
	if climber.downed or not has(climber, "charged_wick") then
		Greats.letGo(climber)
	elseif now - gather.at > Party.cooldown(climber) * 2 + 0.4 then
		-- The hand opened and the word of it got lost on the way.
		run.Spells.cast(run, climber, gather.aim, gather.assisted, true)
	end
end

-- Moth Queen ------------------------------------------------------------------------

Greats.MOTHS = 8
Greats.MOTH_BITE = 5

local function hatch(run, climber, at: Vector3)
	run.moths = run.moths or {}
	local mine, taken = 0, {}
	for _, moth in run.moths do
		if moth.owner == climber and moth.hatched then
			mine += 1
			taken[moth.slot] = true
		end
	end
	if mine >= Greats.MOTHS then
		return
	end
	local slot = 0
	while taken[slot] do
		slot += 1
	end
	local from = at + Vector3.new(0, 2.5, 0)
	local body = piece("Moth", Vector3.one * 0.8, Color3.fromHex("efe2b4"), Enum.Material.Neon, CFrame.new(from), run.world.folder)
	body.Shape = Enum.PartType.Ball
	local wings = Instance.new("ParticleEmitter")
	wings.Color = ColorSequence.new(GOLD)
	wings.LightEmission = 1
	wings.Size = NumberSequence.new(0.3, 0)
	wings.Lifetime = NumberRange.new(0.3)
	wings.Rate = 10
	wings.Speed = NumberRange.new(0.2)
	wings.Parent = body
	table.insert(run.moths, {
		owner = climber,
		hatched = true,
		slot = slot,
		part = body,
		position = from,
		damage = Greats.MOTH_BITE,
		untilAt = math.huge,
		bite = 0,
		retarget = 0,
		target = nil,
		age = slot * 0.37,
	})
end

-- Wild Page and Two Books --------------------------------------------------------------

local function rewrite(run, climber)
	climber.pagesTurned = (climber.pagesTurned or 0) + 1
	local user = climber.player.UserId
	local seed = Rng.hash(`wild:{run.seed}:{run.floorNumber}:{user}:{climber.pagesTurned}`)
	local book = Forge.write(seed, 1, 0)
	Party.setBook(climber, book)
	notify:FireClient(climber.player, {
		title = book.name,
		line = `The page turns: {book.description}`,
		color = book.color,
		kind = "small",
	})
end

-- Three books to choose a second from, none in the first one's element.
local function secondBooks(run, climber)
	local round = climber.secondRound or 0
	local seed = Rng.hash(`second:{run.seed}:{climber.player.UserId}:{round}`)
	local out = {}
	for _, book in Forge.spread(seed) do
		if #out < 3 and not (climber.book and book.element == climber.book.element) then
			table.insert(out, book)
		end
	end
	return out
end

function Greats.offerSecond(run, climber)
	climber.secondBooks = secondBooks(run, climber)
	local cards = {}
	for _, book in climber.secondBooks do
		table.insert(cards, run.Director.bookCard(book))
	end
	offerEvent:FireClient(climber.player, {
		kind = "book",
		key = "second",
		options = cards,
		title = "Choose your second book",
		line = "Your casts will go from one book to the other.",
	})
	-- Whoever never answers still gets what they took.
	task.delay(40, function()
		if run.alive and run.climbers[climber.player] and climber.secondBooks then
			offerEvent:FireClient(climber.player, { kind = "close" })
			Greats.takeSecond(run, climber, 1)
		end
	end)
end

function Greats.takeSecond(run, climber, index: number)
	local book = climber.secondBooks and climber.secondBooks[index]
	if not book then
		return
	end
	climber.secondBooks = nil
	if has(climber, "two_books") then
		climber.second = book
		Party.rebuild(climber)
		run.Director.saveClimb(run)
	end
end

-- Wax Twin ------------------------------------------------------------------------------

Greats.TWIN_SHARE = 0.6
Greats.TWIN_HITS = 4
Greats.TWIN_LURE = 9 * S

local function melt(run, climber)
	local twin = climber.twin
	if twin then
		climber.twin = nil
		run.Spells.fx(run, { t = "burst", p = twin.at + Vector3.new(0, 3, 0), c = WAX, n = 12 })
		twin.model:Destroy()
	end
end

local function standTwin(run, climber, root: BasePart)
	if climber.twin then
		climber.twin.model:Destroy()
	end
	local floor = run.Foes.groundOf(run, root.Position)
	local face = flat(root.CFrame.LookVector)
	local at = CFrame.lookAt(floor, floor + (if face.Magnitude > 0.1 then face else Vector3.zAxis))
	local model = Instance.new("Model")
	model.Name = "WaxTwin"
	local stuff = Enum.Material.SmoothPlastic
	piece("Legs", Vector3.new(1.8, 2, 1), WAX:Lerp(Color3.new(0, 0, 0), 0.12), stuff, at * CFrame.new(0, 1, 0), model)
	piece("Body", Vector3.new(2, 2, 1), WAX, stuff, at * CFrame.new(0, 3, 0), model)
	for _, x in { -1.4, 1.4 } do
		piece("Arm", Vector3.new(0.8, 2, 0.8), WAX, stuff, at * CFrame.new(x, 3, 0), model)
	end
	local head = piece("Head", Vector3.one * 1.5, WAX, stuff, at * CFrame.new(0, 4.7, 0), model)
	head.Shape = Enum.PartType.Ball
	local flame =
		piece("Flame", Vector3.new(0.4, 0.8, 0.4), Color3.fromHex("ffd27a"), Enum.Material.Neon, at * CFrame.new(0, 5.8, 0), model)
	flame.Shape = Enum.PartType.Ball
	local light = Instance.new("PointLight")
	light.Color = Color3.fromHex("ffd27a")
	light.Range = 10
	light.Parent = flame
	model.Parent = run.world.folder
	climber.twin = { model = model, at = floor, left = Greats.TWIN_HITS, hitAt = 0 }
end

-- A blow meant for the twin. It takes four and melts.
function Greats.strikeTwin(run, climber)
	local twin = climber.twin
	local now = os.clock()
	if not twin or now < twin.hitAt then
		return
	end
	twin.hitAt = now + 0.6
	twin.left -= 1
	if twin.left <= 0 then
		melt(run, climber)
	else
		run.Spells.fx(run, { t = "burst", p = twin.at + Vector3.new(0, 3, 0), c = WAX, n = 5 })
	end
end

-- The twin an ember flies into, if there is one.
function Greats.twinHit(run, from: Vector3, to: Vector3, radius: number)
	for _, climber in run.climbersList do
		local twin = climber.twin
		if twin and run.Spells.touch(from, to, twin.at + Vector3.new(0, 3, 0), 1.6 + radius, twin.at.Y, twin.at.Y + 6) then
			return climber
		end
	end
	return nil
end

-- Half of the foes near a twin go for it instead of its maker.
function Greats.lure(run, foe): Vector3?
	if foe.boss or foe.id % 2 ~= 0 then
		return nil
	end
	for _, climber in run.climbersList do
		local twin = climber.twin
		if twin and flat(twin.at - foe.position).Magnitude < Greats.TWIN_LURE then
			return twin.at
		end
	end
	return nil
end

local function twinCasts(run, climber, dir: Vector3, opts)
	local twin = climber.twin
	if not twin then
		return
	end
	local from = twin.at + Vector3.new(0, 4.4, 0)
	local foe = run.Spells.nearestFoe(run, from, 14 * S, {})
	if foe then
		local to = run.Foes.center(foe) - from
		if to.Magnitude > 0.5 and not run.Spells.wallHit(run, from, from + to) then
			dir = to.Unit
		end
	end
	run.Spells.release(run, climber, from + flat(dir) * 2, dir, {
		scale = opts.scale * Greats.TWIN_SHARE,
		size = opts.size,
		tint = 0.45,
		beat = opts.beat,
		book = opts.book,
	})
end

local function stepTwin(run, climber)
	local twin = climber.twin
	if not twin then
		return
	end
	if not has(climber, "wax_twin") then
		melt(run, climber)
		return
	end
	for _, foe in run.foes do
		if foe.alive and foe.contact and not foe.inert and flat(foe.position - twin.at).Magnitude < foe.radius + 2 then
			Greats.strikeTwin(run, climber)
			return
		end
	end
end

-- Lamplit Choir ----------------------------------------------------------------------------

Greats.CHOIR_SHARE = 0.5
Greats.CHOIR_OUT = 2

local function choirBegins(run, climber)
	climber.choir = {}
	local room = Rules.fightRoom(run)
	if not room or not has(climber, "lamplit_choir") then
		return
	end
	local burning = {}
	for _, lantern in room.lanterns do
		if lantern.burning then
			table.insert(burning, lantern)
		end
	end
	for _ = 1, math.min(Greats.CHOIR_OUT, #burning) do
		run.Director.snuff(run, room, table.remove(burning, run.rng:int(1, #burning)))
	end
end

function Greats.onRelight(climber, lantern)
	if has(climber, "lamplit_choir") then
		climber.choir = climber.choir or {}
		climber.choir[lantern] = 0.3
	end
end

local function stepChoir(run, climber, dt: number)
	if not climber.choir or not next(climber.choir) or not Rules.fightRoom(run) or not climber.book then
		return
	end
	for lantern, wait in climber.choir do
		if not lantern.burning then
			climber.choir[lantern] = nil
			continue
		end
		wait -= dt
		if wait > 0 then
			climber.choir[lantern] = wait
			continue
		end
		climber.choir[lantern] = 0.3
		local from = lantern.position + Vector3.new(0, 7, 0)
		local foe = run.Spells.nearestFoe(run, from, 15 * S, {})
		local to = foe and run.Foes.center(foe) - from
		if to and to.Magnitude > 0.5 and not run.Spells.wallHit(run, from, from + to) then
			climber.choir[lantern] = math.max(1, Party.cooldown(climber) * 2)
			run.Spells.release(run, climber, from + to.Unit * 2, to.Unit, { scale = Greats.CHOIR_SHARE, size = 0, tint = 0.35 })
		end
	end
end

-- Comet Stride ---------------------------------------------------------------------------------

Greats.COMET_WIDTH = 1.3 * S
Greats.COMET_SHARE = 2.2 -- what it strikes for, in bolts of the book

-- A dash that strikes all it passes, `width` studs to each side, for `share`
-- bolts of the book. The Dancer's dash uses it too (Called).
function Greats.sweep(run, climber, root: BasePart, dir: Vector3, width: number, share: number)
	local book = climber.book
	if not book then
		return
	end
	local from = root.Position
	local to = from + dir * Config.DASH_SPEED * Config.DASH_TIME * Party.dashReach(climber)
	local wall = run.Spells.wallHit(run, from, to)
	to = if wall then wall.Position else to
	local line = to - from
	local long = line.Magnitude
	run.Spells.fx(run, { t = "beam", a = from, b = to, c = book.color })
	run.Spells.fx(run, { t = "ring", p = to - Vector3.new(0, 2.5, 0), r = 1.6 * S, c = book.color })
	local stats = Stats.forSpell(climber.stats, book.effects)
	local damage = run.Spells.baseDamage(climber) * share
	for _, foe in table.clone(run.foes) do
		if not foe.alive or not foe.targetable or long < 0.5 then
			continue
		end
		local along = math.clamp(flat(foe.position - from):Dot(flat(line).Unit), 0, long)
		local at = from + line.Unit * along
		if flat(foe.position - at).Magnitude < width + foe.radius then
			-- Struck as the dash passes, not before.
			task.delay(Config.DASH_TIME * 1.7 * along / long, function()
				if going(run) and foe.alive then
					run.Spells.strike(run, climber, foe, damage, stats, climber.elements, dir, run.Foes.center(foe), "dash", book.color)
				end
			end)
		end
	end
	run.Spells.touchWorld(run, climber, from, to)
end

-- Powder Heart -----------------------------------------------------------------------------------

Greats.POWDER_FUSE = 0.7
Greats.POWDER_RADIUS = 1.9 * S
Greats.POWDER_SHARE = 2 -- bolts of the book

-- Cinder Chain -----------------------------------------------------------------------------------

Greats.CHAIN_SECONDS = 4
Greats.CHAIN_SHARE = 0.3
Greats.CHAIN_MOST = 5

local function chained(foe, now: number): boolean
	return foe.alive and (foe.chainedUntil or 0) > now
end

-- What one chained foe suffers, the others feel. Called for all damage.
function Greats.share(run, foe, dealt: number, owner)
	local now = os.clock()
	if not has(owner, "cinder_chain") or (foe.chainedUntil or 0) <= now or foe.chainedBy ~= owner then
		return
	end
	local n = 0
	for _, other in table.clone(run.foes) do
		if n >= Greats.CHAIN_MOST then
			return
		end
		if other ~= foe and chained(other, now) and other.chainedBy == owner and other.targetable then
			n += 1
			run.Foes.damage(run, other, dealt * Greats.CHAIN_SHARE, { owner = owner, cause = "link" })
		end
	end
end

local function drawChains(run)
	local now = os.clock()
	local last = nil
	for _, foe in run.foes do
		if chained(foe, now) then
			if last then
				run.Spells.fx(run, { t = "beam", a = run.Foes.center(last), b = run.Foes.center(foe), c = Color3.fromHex("ff8a4a") })
			end
			last = foe
		end
	end
end

-- When things happen ----------------------------------------------------------------------------

-- What a cast is, before it is made: how many gathered, which book, and
-- whether it falls from above.
function Greats.castOptions(run, climber, opts, gathered: number)
	if gathered > 1 then
		opts.scale *= gathered * (1 + Greats.CHARGE_EXTRA * (gathered - 1))
		opts.size += Greats.CHARGE_SIZE * (gathered - 1)
	end
	if climber.second and climber.casts % 2 == 0 then
		opts.book = climber.second
	end
	local root = Party.root(climber)
	if has(climber, "storm_kite") and root and not run.Foes.onGround(run, root) then
		opts.airborne = true
	end
end

function Greats.afterCast(run, climber, dir: Vector3, opts)
	if has(climber, "wax_twin") then
		twinCasts(run, climber, dir, opts)
	end
end

function Greats.afterHit(climber, foe)
	if has(climber, "cinder_chain") and foe.alive and not foe.inert then
		foe.chainedUntil = os.clock() + Greats.CHAIN_SECONDS
		foe.chainedBy = climber
	end
end

function Greats.onKill(run, climber, foe)
	if has(climber, "moth_queen") and not foe.inert then
		hatch(run, climber, foe.position)
	end
end

function Greats.onDash(run, climber, dir: Vector3)
	local root = Party.root(climber)
	if not root then
		return
	end
	if has(climber, "wax_twin") then
		standTwin(run, climber, root)
	end
	if has(climber, "comet_stride") then
		Greats.sweep(run, climber, root, flat(dir).Unit, Greats.COMET_WIDTH, Greats.COMET_SHARE)
	end
	if has(climber, "powder_heart") then
		run.Actives.dropPowder(run, climber, {
			fuse = Greats.POWDER_FUSE,
			radius = Greats.POWDER_RADIUS,
			damage = run.Spells.baseDamage(climber) * Greats.POWDER_SHARE,
		})
	end
end

function Greats.onFightBegan(run, climber)
	choirBegins(run, climber)
	if has(climber, "wild_page") and climber.book then
		rewrite(run, climber)
	end
end

function Greats.onRoomCleared(climber)
	climber.choir = {}
end

local function drop(run, climber)
	climber.second = nil
	climber.secondBooks = nil
	climber.choir = {}
	melt(run, climber)
	Greats.letGo(climber)
	for _, moth in run.moths or {} do
		if moth.owner == climber and moth.hatched then
			moth.untilAt = 0
		end
	end
end

-- A Great Relic is about to be theirs: any they carry gives way (only the
-- Training Yard hands out a second).
function Greats.makeRoom(run, climber)
	for i = #climber.relics, 1, -1 do
		if Relics.byId[climber.relics[i]].rarity == "great" then
			table.remove(climber.relics, i)
		end
	end
	drop(run, climber)
end

function Greats.taken(run, climber, id: string)
	if id == "two_books" then
		climber.secondRound = (climber.secondRound or 0) + 1
		Greats.offerSecond(run, climber)
	elseif id == "wild_page" then
		rewrite(run, climber)
	elseif id == "lamplit_choir" then
		choirBegins(run, climber)
	end
end

Greats.YARD_PAGE = 20 -- in the Training Yard no fight begins, so a page turns by the clock

function Greats.step(run, dt: number)
	local now = os.clock()
	local chains = false
	for _, climber in run.climbersList do
		stepCharge(run, climber, now)
		stepTwin(run, climber)
		stepChoir(run, climber, dt)
		chains = chains or has(climber, "cinder_chain")
		if run.yard and has(climber, "wild_page") and climber.book then
			climber.pageWait = (climber.pageWait or Greats.YARD_PAGE) - dt
			if climber.pageWait <= 0 then
				climber.pageWait = Greats.YARD_PAGE
				rewrite(run, climber)
			end
		end
	end
	if chains then
		run.chainTick = (run.chainTick or 0) - dt
		if run.chainTick <= 0 then
			run.chainTick = 0.35
			drawChains(run)
		end
	end
end

-- A new floor, or a climber gone.
function Greats.clear(climber)
	climber.choir = {}
	if climber.twin then
		climber.twin.model:Destroy()
		climber.twin = nil
	end
end

function Greats.clearFloor(run)
	for _, climber in run.climbersList do
		Greats.clear(climber)
	end
end

return Greats

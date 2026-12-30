--!nonstrict
-- What the foes and the floors that wake in the tower leave behind
-- (Shared/Waking says which leaves what). Each is a stat on the climber; Powers, Actives, Foes
-- and the director call in here at the moment each one answers.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local FoeKinds = require(Shared.Foes)
local Net = require(Shared.Net)

local Above = require(script.Parent.Above)
local Actives = require(script.Parent.Actives)
local Party = require(script.Parent.Party)
local WorldBuilder = require(script.Parent.WorldBuilder)

local Tricks = {}

local S = Config.STUDS_PER_METRE
local notify = Net.event("Notify")

local GOLD = Color3.fromHex("ffd27a")
local DUSK = Color3.fromHex("a8a0d8")
local THREAD = Color3.fromHex("ff9fb0")
local SUN = Color3.fromHex("ffc05a")

local function has(climber, stat: string): boolean
	return (climber.stats[stat] or 0) > 0
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function word(run, at: Vector3, text: string, color: Color3)
	table.insert(run.hitQueue, { p = at + Vector3.new(0, 4, 0), r = text, c = color })
end

local function fighting(run, foe): boolean
	return foe.alive and foe.targetable and not foe.inert and not foe.posing and foe.room ~= nil and foe.room.id == run.activeRoom
end

-- Coin Shot: a coin with every spell, while there are any -----------------------

Tricks.COIN_POWER = 2

function Tricks.castOptions(climber, opts, gathered: number)
	if has(climber, "coin_shot") and climber.coins >= gathered then
		climber.coins -= gathered
		opts.scale *= Tricks.COIN_POWER
		Party.publish(climber)
	end
	if climber.cloaked then
		opts.scale *= Tricks.CLOAK_POWER
	end
end

-- Shadow Cloak: nobody sees you in the dark ----------------------------------------

Tricks.CLOAK_POWER = 3
Tricks.CLOAK_AFTER = 2.5 -- seconds without a cast before the dark takes you

function Tricks.afterCast(run, climber)
	if not has(climber, "shadow_cloak") then
		return
	end
	climber.castAt = os.clock()
	if climber.cloaked then
		climber.cloaked = false
		local root = Party.root(climber)
		if root then
			word(run, root.Position, "Out of the dark!", DUSK)
		end
	end
end

local function stepCloak(run, climber, room)
	local root = Party.root(climber)
	local hide = false
	if has(climber, "shadow_cloak") and root and room and not climber.downed then
		hide = os.clock() - (climber.castAt or 0) > Tricks.CLOAK_AFTER and not run.Foes.litAt(run, room, root.Position, false)
	end
	if hide and not climber.cloaked and run.activeRoom then
		word(run, root.Position, "Hidden", DUSK)
	end
	climber.cloaked = hide
end

-- Spring Heels: land on a foe -------------------------------------------------------

local LEAST_FALL = 10 -- studs a second

local function stepHeels(run, climber, dt: number)
	local root = Party.root(climber)
	if not has(climber, "spring_heels") or not root or climber.downed then
		climber.heelsY = nil
		return
	end
	local at = root.Position
	local was = climber.heelsY or at.Y
	climber.heelsY = at.Y
	local now = os.clock()
	if (was - at.Y) / math.max(dt, 1e-3) < LEAST_FALL or (climber.heelsWait or 0) > now then
		return
	end
	local feet = at.Y - 3
	for _, foe in run.foes do
		local top = foe.position.Y + foe.lift + foe.height
		if
			fighting(run, foe)
			and flat(foe.position - at).Magnitude < foe.radius + 1.8
			and feet < top + 1.2
			and was - 3 > top - math.max(1.5, foe.height * 0.4)
		then
			climber.heelsWait = now + 0.25
			climber.graceUntil = math.max(climber.graceUntil, now + 0.5)
			climber.heelsY = nil
			run.Spells.push(run, climber, Vector3.zero, 62)
			run.Spells.fx(run, { t = "ring", p = Vector3.new(at.X, top, at.Z), r = 1.6 * S, c = GOLD, s = "break_wood" })
			local power = run.Spells.baseDamage(climber) * 1.6 * climber.stats.spring_heels
			run.Foes.damage(run, foe, power, { owner = climber, cause = "blast" })
			if foe.alive and not foe.boss then
				foe.dazedUntil = math.max(foe.dazedUntil or 0, now + 0.5)
			end
			return
		end
	end
end

-- Tug Rope: to an ally, or a foe to you ------------------------------------------------

local ROPE = 15 * S
local ROPE_ALONE = 6 * S
Tricks.ROPE_REST = 5 -- seconds between the wards it gives

local function ward(climber)
	climber.shieldLeft += 1
	Party.publish(climber)
end

function Tricks.onDash(run, climber, dir: Vector3)
	local root = Party.root(climber)
	if has(climber, "glaziers_heel") and root and flat(dir).Magnitude > 0.01 then
		Tricks.glassLine(run, climber, root.Position, flat(dir).Unit)
	end
	if not has(climber, "tug_rope") or not root or flat(dir).Magnitude < 0.01 then
		return
	end
	local ahead = flat(dir).Unit
	local best, bestScore = nil, 0.75
	for _, other in run.climbersList do
		local r = Party.root(other)
		if other ~= climber and r then
			local to = flat(r.Position - root.Position)
			if to.Magnitude > 2.5 * S and to.Magnitude < ROPE and to.Unit:Dot(ahead) > bestScore then
				best, bestScore = other, to.Unit:Dot(ahead)
			end
		end
	end
	if best then
		local there = (Party.root(best) :: BasePart).Position
		local here = WorldBuilder.roomAt(run.world, there)
		local character = climber.player.Character
		if here and character then
			local beside = WorldBuilder.clearNear(run.world, run.world.rooms[here], there - flat(there - root.Position).Unit * 4, 1)
			run.Spells.fx(run, { t = "beam", a = root.Position, b = there, c = THREAD })
			character:PivotTo(CFrame.new(beside.X, there.Y, beside.Z) * root.CFrame.Rotation)
			local now = os.clock()
			if now >= (climber.ropeWait or 0) then
				climber.ropeWait = now + Tricks.ROPE_REST
				ward(climber)
				ward(best)
				word(run, there, "Together!", THREAD)
			end
		end
		return
	end
	if #run.climbersList > 1 then
		return
	end
	-- Alone: whatever stands that way comes to you.
	for _, foe in run.foes do
		local to = flat(foe.position - root.Position)
		if
			fighting(run, foe)
			and not foe.boss
			and foe.def.speed > 0
			and foe.spec.moves ~= false
			and to.Magnitude > 1.5 * S
			and to.Magnitude < ROPE_ALONE
			and to.Unit:Dot(ahead) > 0.7
		then
			run.Spells.fx(run, { t = "beam", a = root.Position, b = run.Foes.center(foe), c = THREAD })
			-- A shove fades at eight a second.
			foe.knock -= to.Unit * (to.Magnitude - 1.3 * S) * 8
			foe.dazedUntil = math.max(foe.dazedUntil or 0, os.clock() + 0.7)
		end
	end
end

-- Powder Trail: bombs that make bombs -------------------------------------------------------

Tricks.TRAIL_CHANCE = 1 / 3
Tricks.TRAIL_BOMBS = 3 -- it comes with a few

function Tricks.bombed(run, climber, foe)
	if has(climber, "powder_trail") and run.rng:next() < Tricks.TRAIL_CHANCE * climber.stats.powder_trail then
		Actives.dropPowder(run, climber, { fuse = 0.9, radius = 2.3 * S, damage = Actives.BOMB_DAMAGE * 0.7 }, foe.position)
	end
end

function Tricks.taken(climber, id: string)
	if id == "powder_trail" or id == "bottle_rocket" then
		climber.bombs += Tricks.TRAIL_BOMBS
		Party.publish(climber)
	end
end

-- Trophy Hook: what an elite was, you are ------------------------------------------------------

-- What each trait is worth on a climber, and in words.
Tricks.TROPHIES = {
	gilded = { { coin_bonus = 0.6 }, "Foes drop more coins." },
	twinned = { { phantom = 1 }, "A twin at your shoulder casts along." },
	volatile = { { explosion = 0.9 }, "Your spells burst." },
	warded = { { shield = 2 }, "Two wards in every fight." },
	mirrored = { { return_to_sender = 1 }, "Dash into an ember to send it back." },
	tethered = { { lamp_oil = 1 }, "Lanterns you light throw fire." },
	leeching = { { lifesteal = 0.05 }, "Your spells heal you now and then." },
	blinking = { { dash_cd = 0.6 }, "Your dash comes back sooner." },
	stormbound = { { chain = 2 }, "Your spells leap on as lightning." },
	haunted = { { bone_candle = 1 }, "The first foe you fell each fight rises for you." },
}

function Tricks.onKill(run, climber, foe)
	if has(climber, "spore_pouch") and run.residue and not foe.inert then
		run.residue:addCloud(foe.position, Tricks.POUCH_REACH, "spores", true)
	end
	local trophy = Tricks.TROPHIES[foe.elite]
	if not has(climber, "trophy_hook") or not trophy or climber.trophy == foe.elite then
		return
	end
	climber.trophy = foe.elite
	climber.trophyStats = trophy[1]
	Party.rebuild(climber)
	climber.shieldLeft = math.max(climber.shieldLeft, math.floor(trophy[1].shield or 0))
	Party.publish(climber)
	notify:FireClient(climber.player, {
		title = `Trophy: {string.upper(string.sub(foe.elite, 1, 1))}{string.sub(foe.elite, 2)}`,
		line = `{trophy[2]} Yours until the floor ends.`,
		color = FoeKinds.ELITE_COLOR[foe.elite],
		kind = "item",
	})
	run.Spells.fx(run, { t = "ring", p = foe.position, r = 2 * S, c = FoeKinds.ELITE_COLOR[foe.elite] })
end

-- A new floor: the trophy has crumbled.
function Tricks.newFloor(climber)
	if climber.trophy then
		climber.trophy, climber.trophyStats = nil, nil
		Party.rebuild(climber)
	end
end

-- Leaky Boots: water where you walk -----------------------------------------------------------------

local function stepBoots(run, climber)
	local root = Party.root(climber)
	if not has(climber, "leaky_boots") or not root or climber.downed or not run.residue or not run.activeRoom then
		return
	end
	local at = run.Foes.groundOf(run, root.Position)
	if root.Position.Y - at.Y > 5 then
		return -- in the air
	end
	if not climber.bootsAt or flat(at - climber.bootsAt).Magnitude > 3 then
		climber.bootsAt = at
		run.residue:add("water", at, 1.2 * S)
	end
end

-- Porcelain Doll: on the last heart, the first blow passes, and every third after it --------------------

Tricks.LAST_HEART = 2
Tricks.DOLL_EVERY = 3

function Tricks.passes(run, climber, now: number): boolean
	if not has(climber, "porcelain_doll") or climber.hp > Tricks.LAST_HEART or climber.downed then
		return false
	end
	if now < climber.graceUntil or now < climber.dashUntil or now < climber.shelterUntil then
		return false -- nothing would have landed
	end
	climber.dollBlows = (climber.dollBlows or 0) + 1
	if climber.dollBlows % Tricks.DOLL_EVERY ~= 1 then
		return false
	end
	climber.graceUntil = now + Config.HURT_GRACE
	local root = Party.root(climber)
	if root then
		word(run, root.Position, "Right through!", Color3.fromHex("f4ead8"))
		run.Spells.fx(run, { t = "burst", p = root.Position, c = Color3.fromHex("f4ead8"), n = 10 })
	end
	return true
end

-- Keeper's Mirror: the held item, and once more --------------------------------------------------------------

-- Those that last work again once they are over; the rest, a moment later.
local LASTS = { slow_field = true, modifier = true, invulnerable = true, dark = true, stop_time = true }

function Tricks.used(run, climber, def, handler)
	if not has(climber, "keepers_mirror") then
		return
	end
	local wait = if LASTS[def.handler] and def.params then def.params.duration or 0.7 else 0.7
	task.delay(wait, function()
		local root = Party.root(climber)
		if run.alive and run.phase == "play" and not climber.downed and root then
			if not handler(run, climber, def, root) then
				word(run, root.Position, "Again!", DUSK)
			end
		end
	end)
end

-- Second Sun: one falls on the thickest of them ----------------------------------------------------------------

Tricks.SUN_EVERY = 8
Tricks.SUN_REACH = 2.4 * S
Tricks.SUN_POWER = 4

local function stepSun(run, climber, dt: number)
	if not has(climber, "second_sun") or climber.downed or not run.activeRoom then
		return
	end
	climber.sunWait = (climber.sunWait or 2) - dt
	if climber.sunWait > 0 then
		return
	end
	local best, most = nil, 0
	for _, foe in run.foes do
		if fighting(run, foe) then
			local count = if foe.boss then 3 else 1
			for _, other in run.foes do
				if other ~= foe and fighting(run, other) and flat(other.position - foe.position).Magnitude < Tricks.SUN_REACH then
					count += 1
				end
			end
			if count > most then
				best, most = foe, count
			end
		end
	end
	if not best then
		return
	end
	climber.sunWait = Tricks.SUN_EVERY / climber.stats.second_sun
	local at = run.Foes.groundOf(run, best.position)
	run.Spells.fx(run, { t = "fall", p = at, r = Tricks.SUN_REACH, d = 0.9, c = SUN, s = "conjure" })
	local floor = run.floorNumber
	task.delay(0.9, function()
		if not run.alive or run.phase ~= "play" or run.floorNumber ~= floor then
			return
		end
		run.Spells.fx(run, { t = "burst", p = at + Vector3.new(0, 2, 0), c = SUN, n = 20, s = "blast" })
		run.Spells.fx(run, { t = "shake", m = 0.2, p = at })
		local power = run.Spells.baseDamage(climber) * Tricks.SUN_POWER
		for _, foe in table.clone(run.foes) do
			if foe.alive and foe.targetable and flat(foe.position - at).Magnitude < Tricks.SUN_REACH + foe.radius then
				run.Foes.damage(run, foe, power, { owner = climber, cause = "blast", dir = flat(foe.position - at) })
				run.Foes.applyStatus(run, foe, { burn = 1.2 }, climber)
			end
		end
	end)
end

-- Spore Pouch: see Tricks.onKill -------------------------------------------------------------------------------

Tricks.POUCH_REACH = 2.2 * S

-- Moth Lantern: the lanterns first, then you -------------------------------------------------------------------

Tricks.MOTH_TIME = 6

function Tricks.lure(run, foe): Vector3?
	if not foe.room or foe.room.id ~= run.activeRoom or os.clock() - (run.foughtSince or 0) > Tricks.MOTH_TIME then
		return nil
	end
	local anyone = false
	for _, climber in run.climbersList do
		anyone = anyone or (has(climber, "moth_lantern") and not climber.downed)
	end
	if not anyone then
		return nil
	end
	-- The nearest, a burning one before a dead one.
	local best, least = nil, math.huge
	for _, lantern in foe.room.lanterns do
		local d = flat(lantern.position - foe.position).Magnitude + (if lantern.burning then 0 else 200)
		if d < least then
			best, least = lantern, d
		end
	end
	return best and run.Foes.groundOf(run, best.position)
end

-- The clock -----------------------------------------------------------------------------------------------------------

-- Glazier's Heel: a line of glass where you dashed ----------------------------------------------

Tricks.LAID = 5.5 -- seconds that the glass, and a splash of ink, last

local function lay(run, kind: string, at: Vector3, reach: number)
	run.residue:add(kind, at, reach)
	run.laid = run.laid or {}
	table.insert(run.laid, { kind = kind, at = at, reach = reach, left = Tricks.LAID })
end

function Tricks.glassLine(run, climber, from: Vector3, dir: Vector3)
	if not run.residue or not run.activeRoom then
		return
	end
	local far = Config.DASH_SPEED * Config.DASH_TIME * Party.dashReach(climber)
	for step = 2, far, 2.5 do
		local at = from + dir * step
		if run.world.rooms[run.activeRoom] and WorldBuilder.inside(run.world, run.world.rooms[run.activeRoom], at, 0.5) then
			lay(run, "glass", at, 0.42 * S)
		end
	end
	run.Spells.fx(run, { t = "burst", p = from + dir * far * 0.5, c = Color3.fromHex("ffe4d2"), n = 8, s = "rise_glass" })
end

-- Ink Well: a splash under whatever you hit, and nothing cast from it --------------------------

Tricks.SPLASH_EVERY = 1.2 -- seconds, for each foe

function Tricks.afterHit(run, climber, foe)
	local now = os.clock()
	if has(climber, "ink_well") and run.residue and not foe.inert and (foe.splashed or 0) < now then
		foe.splashed = now + Tricks.SPLASH_EVERY
		lay(run, "ink", foe.position, 0.85 * S)
	end
end

local function stepLaid(run, dt: number)
	local laid = run.laid
	if not laid then
		return
	end
	for i = #laid, 1, -1 do
		local one = laid[i]
		one.left -= dt
		if one.left <= 0 then
			table.remove(laid, i)
			Above.dry(run, one.at, one.reach, one.kind)
			-- What was laid over it since stays.
			for _, other in laid do
				if other.kind == one.kind and flat(other.at - one.at).Magnitude < other.reach + one.reach then
					run.residue:add(other.kind, other.at, other.reach)
				end
			end
		end
	end
end

-- Whether a foe stands in ink that keeps it from casting.
function Tricks.blotted(run, foe): boolean
	if not foe or foe.boss or not run.inky or not run.residue or run.residue:kindAt(foe.position) ~= "ink" then
		return false
	end
	local now = os.clock()
	if (foe.blottedAt or 0) < now - 1 then
		foe.blottedAt = now
		word(run, foe.position, "Blotted", Color3.fromHex("b49ae0"))
	end
	return true
end

-- Juggler's Gloves: what you catch goes round you too --------------------------------------------

local function stepGloves(climber)
	local caught = climber.sparks - (climber.sparksWere or 0)
	climber.sparksWere = climber.sparks
	local most = if has(climber, "jugglers_gloves") then Party.mostSparks(climber) else 0
	local juggled = math.clamp((climber.juggled or 0) + math.max(0, caught), 0, most)
	if juggled ~= (climber.juggled or 0) then
		climber.juggled = juggled
		Party.orbit(climber)
	end
end

-- An ember that would have landed.
function Tricks.juggles(run, climber, at: Vector3): boolean
	if (climber.juggled or 0) <= 0 then
		return false
	end
	climber.juggled -= 1
	Party.orbit(climber)
	word(run, at, "Juggled!", GOLD)
	run.Spells.fx(run, { t = "burst", p = at, c = Color3.fromHex("fff3c4"), n = 8, s = "ember" })
	return true
end

function Tricks.step(run, dt: number)
	local room = run.world.rooms[run.activeRoom or ""]
	stepLaid(run, dt)
	run.inky = false
	for _, climber in run.climbersList do
		run.inky = run.inky or has(climber, "ink_well")
		stepGloves(climber)
		stepHeels(run, climber, dt)
		stepBoots(run, climber)
		stepSun(run, climber, dt)
		climber.cloakWait = (climber.cloakWait or 0) - dt
		if climber.cloakWait <= 0 then
			climber.cloakWait = 0.2
			stepCloak(run, climber, room)
		end
	end
end

return Tricks

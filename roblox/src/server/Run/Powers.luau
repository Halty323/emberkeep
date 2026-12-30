--!nonstrict
-- Relics that do more than add numbers (scripts/items/relic_powers.gd,
-- adventurer.gd and main.gd), the 33 pairings and the 8 resonances
-- (scripts/items/synergies.gd). Each answers a moment of play: a cast, a
-- hit, a kill, a dash, a hurt, a cleared room or a coin picked up.
--
-- Spells, Foes and the director reach this module through run.Powers.

local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)

local Called = require(script.Parent.Called)
local Gifts = require(script.Parent.Gifts)
local Greats = require(script.Parent.Greats)
local Keepsakes = require(script.Parent.Keepsakes)
local Party = require(script.Parent.Party)
local RelicPowers = require(script.Parent.RelicPowers)
local Rules = require(script.Parent.Rules)
local TreePowers = require(script.Parent.TreePowers)
local Tricks = require(script.Parent.Tricks)

local Powers = {}

local S = Config.STUDS_PER_METRE
local ECHO_DELAY = 0.35
local ECHO_SHARE = 0.6
local PHANTOM_SHARE = 0.7
local PHANTOM_REACH = 1.25 * S
local ORBIT_RADIUS = 2.2 * S
local ORBIT_SPEED = 2.4

local function flat(v: Vector3): Vector3
	local f = Vector3.new(v.X, 0, v.Z)
	return if f.Magnitude > 1e-4 then f.Unit else Vector3.new(0, 0, -1)
end

local function yaw(dir: Vector3, angle: number): Vector3
	local c, s = math.cos(angle), math.sin(angle)
	return Vector3.new(dir.X * c - dir.Z * s, dir.Y, dir.X * s + dir.Z * c)
end

local function nearbyFoes(run, at: Vector3, metres: number, skip)
	local out = {}
	for _, foe in run.foes do
		if foe.alive and foe.targetable and not foe.inert and (not skip or not skip[foe.id]) then
			if Vector3.new(foe.position.X - at.X, 0, foe.position.Z - at.Z).Magnitude <= metres * S + foe.radius then
				table.insert(out, foe)
			end
		end
	end
	return out
end

local function word(run, at: Vector3, text: string, color: Color3)
	table.insert(run.hitQueue, { p = at + Vector3.new(0, 4, 0), r = text, c = color })
end

-- Damage and crit bonuses that come and go -------------------------------------

-- Recomputes the passing bonuses: the grail's hunger and the magpie's shine.
local function refreshBonus(climber)
	local now = os.clock()
	local damage = 1
	local crit = 0
	local hunger = climber.bloodlust or 0
	if hunger > 0 then
		damage += 0.08 * hunger
		if climber.pairings.blood_moon then
			crit += 0.04 * hunger
		end
	end
	local shine = 0
	for i = #(climber.magpie or {}), 1, -1 do
		if climber.magpie[i] > now then
			shine += 1
		else
			table.remove(climber.magpie, i)
		end
	end
	damage += 0.2 * shine
	climber.powerDamage = damage
	climber.powerCrit = crit
end
Powers.refreshBonus = refreshBonus

-- Casting ---------------------------------------------------------------------

-- What this cast is: War Drum's Great Cast every fourth (third with
-- Overture) cast is stronger and larger. `gathered` is how many casts a
-- Charged Wick has put into this one.
function Powers.castOptions(run, climber, gathered: number?)
	local opts = { scale = Rules.castScale(climber, gathered or 1), size = 0, gathered = gathered or 1 }
	if (climber.stats.crescendo or 0) > 0 then
		local every = if climber.pairings.overture then 3 else 4
		if climber.casts % every == 0 then
			opts.scale *= if climber.pairings.overture then 3 else 2
			opts.size = 0.5
			opts.great = true
		end
	end
	Greats.castOptions(run, climber, opts, gathered or 1)
	Tricks.castOptions(climber, opts, gathered or 1)
	return opts
end

-- After a cast: echoes, phantoms and falling stars.
function Powers.afterCast(run, climber, origin: Vector3, dir: Vector3, opts)
	local Spells = run.Spells
	local stats = climber.stats
	Rules.afterCast(run, climber, opts.gathered)
	Greats.afterCast(run, climber, dir, opts)
	Tricks.afterCast(run, climber)
	Called.afterCast(run, climber, origin, dir)
	Keepsakes.afterCast(run, climber)
	if opts.great then
		Spells.fx(run, { t = "ring", p = origin - Vector3.new(0, 3, 0), r = 1.8 * S, c = Color3.fromHex("ffd0a0") })
		Spells.fx(run, { t = "shake", m = 0.1, p = origin })
	end
	-- Phantom Veil: a phantom at your shoulder casts it too (both sides with Legion).
	if (stats.phantom or 0) > 0 then
		local side = flat(dir):Cross(Vector3.yAxis)
		local spots = { -side }
		if climber.pairings.legion then
			table.insert(spots, side)
		end
		for _, s in spots do
			Spells.release(run, climber, origin + s * PHANTOM_REACH, dir, {
				scale = opts.scale * PHANTOM_SHARE,
				size = opts.size,
				tint = 0.4,
				beat = opts.beat,
				book = opts.book,
				airborne = opts.airborne,
			})
		end
	end
	-- Echo Bell: the cast rings out again a moment later (twice with Choir).
	if (stats.echo or 0) > 0 then
		local count = if climber.pairings.choir then 2 else 1
		for i = 1, count do
			task.delay(ECHO_DELAY * i, function()
				local root = Party.root(climber)
				if root and not climber.downed and run.phase == "play" and run.alive then
					local from = root.Position + Vector3.new(0, 1.4, 0) + flat(dir) * 2
					Spells.release(run, climber, from, dir, {
						scale = opts.scale * ECHO_SHARE * (1 - 0.2 * (i - 1)),
						size = opts.size,
						tint = 0.3 + 0.15 * i,
						beat = opts.beat,
						book = opts.book,
						airborne = opts.airborne,
					})
				end
			end)
		end
	end
	-- Meteor Charm: now and then a falling star where you aim (three with Meteor Shower).
	if (stats.meteor or 0) > 0 and run.rng:next() < stats.meteor then
		local spread = if climber.pairings.meteor_shower then { -0.22, 0, 0.22 } else { 0 }
		local damage = Spells.baseDamage(climber) * 1.6
		for _, angle in spread do
			local aim = yaw(flat(dir), angle)
			local reach = 12 * S
			local wall = Spells.wallHit(run, origin, origin + aim * reach)
			local land = if wall then wall.Position - aim * 3 else origin + aim * reach
			land = run.Foes.groundOf(run, land)
			Spells.fx(run, { t = "warn", p = land, r = 1.6 * S, d = 0.6, c = Color3.fromHex("ffb070") })
			Spells.fx(run, { t = "beam", a = land + Vector3.new(0, 40, 0), b = land, c = Color3.fromHex("ffd27a") })
			task.delay(0.6, function()
				if run.alive and run.phase == "play" then
					Spells.blast(run, climber, land + Vector3.new(0, 1, 0), 1.6 * S, damage, nil)
					for _, foe in nearbyFoes(run, land, 1.6) do
						run.Foes.applyStatus(run, foe, { burn = 0.6 }, climber)
					end
					Spells.fx(run, { t = "shake", m = 0.15, p = land })
				end
			end)
		end
	end
end

-- Hitting ---------------------------------------------------------------------

-- How a hit is changed before it lands: the Spyglass reaches, Deadeye
-- never misses a far foe. (What the grail and the magpie add is in the
-- spell's damage already, Spells.damageOf.)
function Powers.beforeHit(_run, climber, foe, stats)
	local scale = 1
	local forcedCrit = false
	local root = Party.root(climber)
	if root and ((stats.focus or 0) > 0 or climber.pairings.deadeye) then
		local reach = Vector3.new(root.Position.X - foe.position.X, 0, root.Position.Z - foe.position.Z).Magnitude / S
		if (stats.focus or 0) > 0 then
			scale *= 1 + 0.6 * math.clamp((reach - 2) / 8, 0, 1)
		end
		if climber.pairings.deadeye and reach >= 8 then
			forcedCrit = true
		end
	end
	-- The Ember Tree's conditions (burning, chilled, poisoned foes; Dusk;
	-- the Tempered Lens, which never crits).
	local treeScale, treeForced, treeCrit = TreePowers.beforeHit(_run, climber, foe)
	scale *= treeScale
	forcedCrit = if treeCrit <= -10 then false else (forcedCrit or treeForced)
	local relicScale, relicCrit = RelicPowers.beforeHit(_run, climber, foe)
	scale *= relicScale
	return scale, forcedCrit, (climber.powerCrit or 0) + treeCrit + relicCrit
end

-- After a spell strikes: lightning from above, a prism's ray, a pearl's
-- pull, a lucky leap, the moon's mercy, and the element's resonance.
function Powers.afterHit(run, climber, foe, damage: number, stats, at: Vector3, crit: boolean, elements)
	TreePowers.afterHit(run, climber, foe, damage, crit, stats.shard ~= nil)
	RelicPowers.afterHit(run, climber, foe, damage, crit)
	Greats.afterHit(climber, foe)
	Tricks.afterHit(run, climber, foe)
	local Spells = run.Spells
	local Foes = run.Foes
	local now = os.clock()
	-- Storm Crown: lightning from above (oftener, and leaping on, with Supercell).
	local thunder = stats.thunder or 0
	if thunder > 0 and not stats.sky then
		local supercell = climber.pairings.supercell
		if run.rng:next() < (if supercell then math.max(thunder, 0.5) else thunder) then
			local top = Foes.center(foe) + Vector3.new(0, 12 * S, 0)
			Spells.fx(run, { t = "beam", a = top, b = Foes.center(foe), c = Color3.fromHex("c4b8ff") })
			if foe.alive then
				Foes.damage(run, foe, damage * 0.6, { owner = climber, cause = "chain" })
			end
			if supercell then
				local skip = { [foe.id] = true }
				local from = at
				for _ = 1, 2 do
					local next = Spells.nearestFoe(run, from, 6 * S, skip)
					if not next then
						break
					end
					skip[next.id] = true
					Spells.fx(run, { t = "beam", a = from, b = Foes.center(next), c = Color3.fromHex("c4b8ff") })
					Foes.damage(run, next, damage * 0.6, { owner = climber, cause = "chain" })
					from = Foes.center(next)
				end
			end
		end
	end
	-- Prism Lens: a ray at the nearest other foe (shards on striking, with Kaleidoscope).
	if (stats.prism or 0) > 0 then
		local other = Spells.nearestFoe(run, at, 9 * S, { [foe.id] = true })
		if other then
			Spells.fx(run, { t = "beam", a = at, b = Foes.center(other), c = Color3.fromHex("fff4d8") })
			Foes.damage(run, other, damage * 0.4, { owner = climber, cause = "ray" })
			if climber.pairings.kaleidoscope and other.alive and not stats.shard then
				Spells.shards(run, other, climber, 2, nil, damage * 0.3, math.pi, 0, Color3.fromHex("f0f8ff"))
			end
		end
	end
	-- Black Pearl: everything near is dragged in (and implodes, with Event Horizon).
	if (stats.vortex or 0) > 0 then
		local pulled = 0
		for _, other in run.foes do
			if other.alive and other ~= foe and not other.boss and not other.inert then
				local gap = Vector3.new(at.X - other.position.X, 0, at.Z - other.position.Z)
				if gap.Magnitude < 3.4 * S and gap.Magnitude > 1 then
					other.knock += gap.Unit * math.min(7 * S, gap.Magnitude * 3)
					pulled += 1
				end
			end
		end
		if pulled > 0 then
			Spells.fx(run, { t = "ring", p = Foes.groundOf(run, at), r = 1.4 * S, c = Color3.fromHex("8a7ae0") })
		end
		if pulled >= 3 and climber.pairings.event_horizon then
			Spells.blast(run, climber, at, 2.4 * S, damage * 1.2, nil)
			word(run, at, "Event Horizon", Color3.fromHex("8a7ae0"))
		end
	end
	-- Lucky Star: a critical hit leaps to a second foe at full strength.
	if crit and climber.pairings.lucky_star then
		local other = Spells.nearestFoe(run, at, 6 * S, { [foe.id] = true })
		if other then
			Spells.fx(run, { t = "beam", a = at, b = Foes.center(other), c = Color3.fromHex("ffe08a") })
			Foes.damage(run, other, damage, { owner = climber, cause = "chain", crit = true })
		end
	end
	-- Hunter's Moon: weaving spells finish off the badly wounded.
	if climber.pairings.hunters_moon and (stats.wave or 0) > 0 and foe.alive and not foe.boss and foe.hp < foe.maxHp * 0.25 then
		word(run, at, "Hunter's Moon", Color3.fromHex("d8d0ff"))
		Foes.damage(run, foe, foe.hp + 1, { owner = climber, cause = "reaction" })
	end
	-- Snow Angel: a dash nova's sparks freeze what they touch.
	if (stats.freeze or 0) > 0 and foe.alive then
		Spells.freeze(run, foe, 1.6)
	end
	-- Resonance with the spellbook's element.
	local n = climber.resonance or 0
	if n > 0 and foe.alive and climber.book then
		local element = climber.book.element
		if element == "frost" and table.find(elements, "frost") then
			-- Deep Cold: frost hits in quick succession freeze a foe solid.
			if (foe.coldUntil or 0) < now then
				foe.coldHits = 0
			end
			foe.coldHits = (foe.coldHits or 0) + (stats.weight or 1)
			foe.coldUntil = now + 2
			if foe.coldHits >= math.max(2, 5 - n) then
				foe.coldHits = 0
				Spells.freeze(run, foe, 1.4)
				word(run, at, "Deep Cold", Color3.fromHex("bfe8f5"))
			end
		elseif element == "venom" and (stats.poison or 0) > 0 then
			-- Virulence: poison builds with every hit.
			foe.poisonPower =
				math.min(foe.poisonPower + stats.poison * 0.7 * climber.stats.damage, stats.poison * 2.1 * climber.stats.damage * 4)
		elseif element == "radiance" then
			-- Dawn: laid bare a moment longer with each resonant relic.
			foe.flareUntil = math.max(foe.flareUntil, now + 0.6 + 0.4 * n)
		end
	end
end

-- Extra chain leaps from Thunderhead.
function Powers.extraChains(climber): number
	if climber.book and climber.book.element == "storm" then
		return climber.resonance or 0
	end
	return 0
end

-- Extra shards and their strength from Facets.
function Powers.facets(climber): (number, number)
	if climber.book and climber.book.element == "glass" then
		local n = climber.resonance or 0
		return n, 1 + 0.15 * n
	end
	return 0, 1
end

-- Killing -----------------------------------------------------------------------

-- When a foe falls to a climber: eruptions, hunger, haste and the rest.
function Powers.onKill(run, climber, foe)
	local Spells = run.Spells
	local Foes = run.Foes
	local stats = climber.stats
	local now = os.clock()
	local at = foe.position
	local power = Spells.baseDamage(climber)
	local burning = foe.burnUntil > now
	-- Phoenix Feather: every fall erupts in fire (with burning shards, with Pyroclasm).
	if (stats.phoenix or 0) > 0 then
		Spells.blast(run, climber, at + Vector3.new(0, 1, 0), 1.6 * S, 9 * stats.damage, foe)
		for _, other in nearbyFoes(run, at, 1.6) do
			Foes.applyStatus(run, other, { burn = 1 }, climber)
		end
		if climber.pairings.pyroclasm then
			Spells.shards(run, foe, climber, 4, "ember", power * 0.5, math.pi / 2, 0, Color3.fromHex("ff7040"))
		end
	end
	-- Powder Keg: foes you set burning explode when they fall.
	if climber.pairings.powder_keg and burning then
		Spells.blast(run, climber, at + Vector3.new(0, 1, 0), 2 * S, 8 * stats.damage, foe)
	end
	-- Royal Jelly: a poisoned foe heals you half a heart when it falls.
	if climber.pairings.royal_jelly and foe.poisonUntil > now then
		Party.heal(climber, 1)
	end
	-- Glass Cannon: the fallen shatter into glass shards.
	if climber.pairings.glass_cannon then
		Spells.shards(run, foe, climber, 4, "glass", power * 0.5, math.pi / 2, 0, Color3.fromHex("e0f8ff"))
	end
	-- Spreading Fire: a burning foe's fire leaps on, one foe per resonant relic.
	if burning and climber.book and climber.book.element == "ember" and (climber.resonance or 0) > 0 then
		local skip = { [foe.id] = true }
		for _ = 1, climber.resonance do
			local next = Spells.nearestFoe(run, Foes.center(foe), 4 * S, skip)
			if not next then
				break
			end
			skip[next.id] = true
			Spells.fx(run, { t = "beam", a = Foes.center(foe), b = Foes.center(next), c = Color3.fromHex("ff9a4a") })
			Foes.applyStatus(run, next, { burn = 1.5 }, climber)
		end
	end
	-- Crimson Grail: each kill feeds the hunger until you leave the room.
	if (stats.bloodlust or 0) > 0 then
		climber.bloodlust = math.min(10, (climber.bloodlust or 0) + 1)
		refreshBonus(climber)
	end
	-- Frenzy: each kill doubles your casting for two seconds.
	if climber.pairings.frenzy then
		climber.frenzyUntil = now + 2
	end
	-- Last Stand: below half health every kill heals a quarter heart.
	if climber.pairings.last_stand and climber.hp <= climber.stats.max_hp / 2 then
		Party.heal(climber, 0.5)
	end
	TreePowers.onKill(run, climber, foe)
	RelicPowers.onKill(run, climber, foe)
	Rules.onKill(run, climber, foe)
	Greats.onKill(run, climber, foe)
	Gifts.onKill(run, climber, foe)
	Tricks.onKill(run, climber, foe)
	run.Memory.felled(run, climber, foe)
end

-- Dashing -----------------------------------------------------------------------

function Powers.onDash(run, climber, dir: Vector3)
	local Spells = run.Spells
	local stats = climber.stats
	local root = Party.root(climber)
	if not root then
		return
	end
	TreePowers.onDash(run, climber, root)
	RelicPowers.onDash(run, climber, root)
	Greats.onDash(run, climber, dir)
	Tricks.onDash(run, climber, dir)
	dir = flat(dir)
	Called.onDash(run, climber, dir)
	-- Snowglobe and Comet Heart: a ring of icy sparks.
	if (stats.dash_nova or 0) > 0 then
		local count = math.clamp(math.floor(4 + stats.dash_nova * 2), 6, 12)
		local extra = { chill = stats.dash_nova }
		if climber.pairings.snow_angel then
			extra.freeze = 1
		end
		Spells.nova(run, climber, root.Position + Vector3.new(0, 1.4, 0), count, 5 * stats.damage * (1 + 0.3 * stats.dash_nova), extra)
	end
	-- Seismic Boots: where the dash ends, the floor erupts (twice with Aftershock).
	if (stats.quake or 0) > 0 then
		local land = root.Position + dir * Config.DASH_SPEED * Config.DASH_TIME * Party.dashReach(climber)
		land = run.Foes.groundOf(run, land)
		local element = if climber.book then climber.book.element else ""
		local status = ({ ember = { burn = 1 }, frost = { chill = 1 }, venom = { poison = 1 } })[element] or {}
		local function erupt()
			if not run.alive or run.phase ~= "play" then
				return
			end
			Spells.blast(run, climber, land + Vector3.new(0, 1, 0), 1.6 * S, 10 * stats.damage, nil)
			for _, foe in nearbyFoes(run, land, 1.6) do
				run.Foes.applyStatus(run, foe, status, climber)
			end
		end
		task.delay(Config.DASH_TIME, erupt)
		if climber.pairings.aftershock then
			task.delay(Config.DASH_TIME + 0.6, erupt)
		end
	end
end

-- Dashing through a foe: Cinder Steps burn it, Ember Dash marks it.
function Powers.onDashThrough(run, climber, foe)
	local stats = climber.stats
	if (stats.dash_damage or 0) > 0 then
		run.Foes.damage(run, foe, stats.dash_damage * stats.damage, { owner = climber, cause = "dash" })
		run.Foes.applyStatus(run, foe, { burn = 1 }, climber)
	end
	if climber.pairings.ember_dash and foe.alive then
		run.Foes.applyStatus(run, foe, { burn = 1.5 }, climber)
		if climber.book and climber.book.element ~= "" then
			foe.marks[climber.book.element] = os.clock() + Config.REACTION_MEMORY
			foe.markOwners[climber.book.element] = climber
		end
	end
	Gifts.onDashThrough(run, climber, foe)
end

-- Being hurt --------------------------------------------------------------------

-- A blow that landed: thorns sear every foe nearby.
function Powers.onHurt(run, climber)
	Rules.onHurt(run, climber)
	local stats = climber.stats
	if (stats.thorns or 0) <= 0 then
		return
	end
	local root = Party.root(climber)
	if not root then
		return
	end
	run.Spells.fx(run, { t = "ring", p = root.Position - Vector3.new(0, 2.5, 0), r = 2.5 * S, c = Color3.fromHex("b0d080") })
	for _, foe in nearbyFoes(run, root.Position, 2.5) do
		run.Foes.damage(run, foe, stats.thorns * 2 * stats.damage, { owner = climber, cause = "blast" })
		if table.find(climber.relics, "ash_mantle") then
			run.Foes.applyStatus(run, foe, { burn = 1.2 }, climber)
		end
	end
end

-- A blow the guard took: Bramble Ward throws a ring of thorns.
function Powers.onBlocked(run, climber)
	RelicPowers.onBlocked(run, climber)
	Rules.onBlocked(run, climber)
	Called.onBlocked(run, climber)
	if not climber.pairings.bramble_ward then
		return
	end
	local root = Party.root(climber)
	if root then
		run.Spells.nova(run, climber, root.Position + Vector3.new(0, 1.4, 0), 10, 6 * climber.stats.damage, {})
	end
end

-- Rooms and coins ---------------------------------------------------------------

function Powers.onRoomCleared(_run, climber)
	TreePowers.onRoomCleared(_run, climber)
	RelicPowers.onRoomCleared(_run, climber)
	Rules.onRoomCleared(_run)
	Greats.onRoomCleared(climber)
	Called.onRoomCleared(_run, climber)
	local stats = climber.stats
	climber.roomsCleared = (climber.roomsCleared or 0) + 1
	if (stats.heal_each_room or 0) > 0 then
		Party.heal(climber, stats.heal_each_room)
	end
	if (stats.room_heal or 0) > 0 and climber.roomsCleared % 3 == 0 then
		Party.heal(climber, stats.room_heal)
	end
	if climber.pairings.hearthkeeper then
		climber.shieldLeft += 1
		Party.publish(climber)
	end
	-- The grail's hunger is spent when you leave the room.
	if (climber.bloodlust or 0) > 0 then
		climber.bloodlust = 0
		refreshBonus(climber)
	end
end

-- A fight begins in the climber's room.
function Powers.onFightBegan(run, climber)
	RelicPowers.onFightBegan(run, climber)
	Rules.onFightBegan(run, climber)
	Greats.onFightBegan(run, climber)
	Gifts.onFightBegan(run, climber)
	Called.onFightBegan(run, climber)
end

-- A climber fell, or was about to: Phoenix Ash may catch it.
Powers.catchFall = RelicPowers.catchFall
Powers.onAllyDowned = RelicPowers.onAllyDowned

function Powers.onCoin(_run, climber)
	if not climber.pairings.magpie then
		return
	end
	climber.magpie = climber.magpie or {}
	if #climber.magpie >= 3 then
		table.remove(climber.magpie, 1)
	end
	table.insert(climber.magpie, os.clock() + 5)
	refreshBonus(climber)
end

-- How far pickups fly to you.
function Powers.magnet(climber, base: number): number
	if (climber.stats.magnet or 0) > 0 then
		return base + climber.stats.magnet * 30
	end
	return base
end

-- Orbiting lights -----------------------------------------------------------------

-- Fireflies, little worlds, comets and moths circle a climber and strike
-- the foes they touch. Clients draw them from the same clock.
local function orbitPositions(root: BasePart, count: number, now: number): { Vector3 }
	local out = {}
	local base = now * ORBIT_SPEED
	for i = 0, count - 1 do
		local angle = base + i * math.pi * 2 / count
		table.insert(out, root.Position + Vector3.new(math.cos(angle) * ORBIT_RADIUS, 0.6, math.sin(angle) * ORBIT_RADIUS))
	end
	return out
end
Powers.ORBIT_RADIUS = ORBIT_RADIUS
Powers.ORBIT_SPEED = ORBIT_SPEED

function Powers.step(run, dt: number)
	RelicPowers.step(run, dt)
	Rules.step(run, dt)
	Greats.step(run, dt)
	Tricks.step(run, dt)
	Called.step(run, dt)
	Keepsakes.step(run, dt)
	run.orbitTick = (run.orbitTick or 0) - dt
	if run.orbitTick > 0 then
		return
	end
	run.orbitTick = 0.1
	local now = Workspace:GetServerTimeNow()
	local clock = os.clock()
	for _, climber in run.climbersList do
		local count = math.min(8, math.floor(climber.stats.orbitals or 0))
		if climber.magpie and #climber.magpie > 0 then
			refreshBonus(climber)
		end
		if count <= 0 or climber.downed then
			continue
		end
		local root = Party.root(climber)
		if not root then
			continue
		end
		climber.orbitHits = climber.orbitHits or {}
		local burns = table.find(climber.relics, "firefly_jar") ~= nil
		local spots = orbitPositions(root, count, now)
		for _, foe in run.foes do
			if not foe.alive or not foe.targetable or foe.inert then
				continue
			end
			if (climber.orbitHits[foe.id] or 0) > clock then
				continue
			end
			local c = run.Foes.center(foe)
			for _, p in spots do
				if Vector3.new(c.X - p.X, 0, c.Z - p.Z).Magnitude < foe.radius + 1.6 then
					climber.orbitHits[foe.id] = clock + 0.5
					run.Foes.damage(run, foe, 5 * climber.stats.damage, { owner = climber, cause = "orbital" })
					if burns then
						run.Foes.applyStatus(run, foe, { burn = 0.8 }, climber)
					end
					break
				end
			end
		end
		-- Constellation: the lights cast little spells at foes close by.
		if climber.pairings.constellation then
			climber.starCast = (climber.starCast or 0) - 0.1
			if climber.starCast <= 0 then
				climber.starCast = 1.4
				for _, p in spots do
					local foe = run.Spells.nearestFoe(run, p, 8 * S, {})
					if foe then
						run.Spells.mote(run, climber, p, (run.Foes.center(foe) - p).Unit, 4 * climber.stats.damage)
					end
				end
			end
		end
	end
end

return Powers

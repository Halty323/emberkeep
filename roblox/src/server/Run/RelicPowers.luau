--!nonstrict
-- The powers of the relics added in the player-ready update: the eight
-- Roots' relics and the six that open with level (Shared/Relics). Powers
-- calls in here at the same moments as the older relic powers.
--
-- Every power is a stat on the relic (stats.pyre, stats.icicle...), so two
-- of one relic, or a curse against it, add up the usual way.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)
local Net = require(Shared.Net)

local Party = require(script.Parent.Party)

local RelicPowers = {}

local S = Config.STUDS_PER_METRE
local notify = Net.event("Notify")

local function has(climber, stat: string): boolean
	return (climber.stats[stat] or 0) > 0
end

local function flatDistance(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function nearbyFoes(run, at: Vector3, metres: number, skip)
	local out = {}
	for _, foe in run.foes do
		if foe.alive and foe.targetable and not foe.inert and foe ~= skip then
			if flatDistance(foe.position, at) <= metres * S + foe.radius then
				table.insert(out, foe)
			end
		end
	end
	return out
end

local function word(run, at: Vector3, text: string, color: Color3)
	table.insert(run.hitQueue, { p = at + Vector3.new(0, 4, 0), r = text, c = color })
end

-- Allies (not the climber) standing within `metres`.
local function alliesNear(run, climber, metres: number)
	local out = {}
	local root = Party.root(climber)
	if not root then
		return out
	end
	for _, other in run.climbersList do
		local r = Party.root(other)
		if other ~= climber and not other.downed and r and flatDistance(r.Position, root.Position) <= metres * S then
			table.insert(out, other)
		end
	end
	return out
end

-- Hitting -------------------------------------------------------------------------

-- Before a hit lands: a damage scale and a change to the crit chance.
function RelicPowers.beforeHit(run, climber, foe): (number, number)
	local stats = climber.stats
	local now = os.clock()
	local scale = 1
	local crit = 0
	-- Tinderbox: burning foes take more.
	if (stats.tinder or 0) > 0 and foe.burnUntil > now then
		scale *= 1 + stats.tinder
	end
	-- Widow's Kiss: poisoned foes are struck critically more often.
	if (stats.widow or 0) > 0 and foe.poisonUntil > now then
		crit += stats.widow
	end
	-- Halo Shard: full hearts, harder spells.
	if (stats.halo_power or 0) > 0 and climber.hp >= stats.max_hp then
		scale *= 1 + stats.halo_power
	end
	-- Drip Candle: foes standing in wax take more.
	if (stats.waxed or 0) > 0 and run.residue and run.residue:kindAt(foe.position) == "wax" then
		scale *= 1 + stats.waxed
	end
	-- Gambler's Die: this fight's roll.
	if (stats.gamble or 0) > 0 then
		scale *= climber.gambleScale or 1
	end
	-- Kindred Lantern: yours, or an ally's within six metres. One lantern is
	-- enough; two do not stack.
	local kindred = has(climber, "kindred")
	if not kindred then
		for _, ally in alliesNear(run, climber, 6) do
			if has(ally, "kindred") then
				kindred = true
				break
			end
		end
	end
	if kindred then
		scale *= 1.12
	end
	return scale, crit
end

-- After a spell strikes.
function RelicPowers.afterHit(run, climber, foe, damage: number, crit: boolean)
	local stats = climber.stats
	local Spells, Foes = run.Spells, run.Foes
	local now = os.clock()
	-- Sun Disc: the foe is laid bare a moment.
	if (stats.flare or 0) > 0 and foe.alive then
		foe.flareUntil = math.max(foe.flareUntil, now + stats.flare)
	end
	-- Icicle Crown: a frozen foe sheds ice shards, twice a second at most.
	if (stats.icicle or 0) > 0 and foe.alive and foe.frozenUntil > now and now >= (foe.icicleAt or 0) then
		foe.icicleAt = now + 0.5
		Spells.shards(run, foe, climber, 2, "frost", damage * 0.4, math.pi, 0, Color3.fromHex("cfefff"))
	end
	-- Thunderclap: a critical hit claps at everything beside it.
	if crit and (stats.thunderclap or 0) > 0 then
		local at = Foes.center(foe)
		Spells.fx(run, { t = "ring", p = at, r = 2 * S, c = Color3.fromHex("c4b8ff") })
		for _, other in nearbyFoes(run, at, 2, foe) do
			Foes.damage(run, other, damage * stats.thunderclap, { owner = climber, cause = "chain" })
		end
	end
	-- Maelstrom Pearl: every eighth hit, a whirlpool.
	if (stats.maelstrom or 0) > 0 then
		climber.maelstromHits = (climber.maelstromHits or 0) + (climber.hitWeight or 1)
		if climber.maelstromHits >= 8 then
			climber.maelstromHits = 0
			local at = foe.position
			Spells.fx(run, { t = "ring", p = Foes.groundOf(run, at), r = 3 * S, c = Color3.fromHex("7fd6c8") })
			word(run, at, "Maelstrom", Color3.fromHex("7fd6c8"))
			for _, other in nearbyFoes(run, at, 3.4) do
				local gap = Vector3.new(at.X - other.position.X, 0, at.Z - other.position.Z)
				if not other.boss and gap.Magnitude > 1 then
					other.knock += gap.Unit * math.min(7 * S, gap.Magnitude * 4)
				end
				other.marks.tide = now + Config.REACTION_MEMORY
				other.markOwners.tide = climber
			end
		end
	end
end

-- Killing ---------------------------------------------------------------------------

function RelicPowers.onKill(run, climber, foe)
	local stats = climber.stats
	local Spells, Foes = run.Spells, run.Foes
	local now = os.clock()
	local at = foe.position
	-- Pyre Lantern: every fifth kill, a firestorm around you.
	if (stats.pyre or 0) > 0 then
		climber.pyreKills = (climber.pyreKills or 0) + 1
		local root = Party.root(climber)
		if climber.pyreKills >= 5 and root then
			climber.pyreKills = 0
			local centre = root.Position
			Spells.fx(run, { t = "ring", p = centre - Vector3.new(0, 2.5, 0), r = 3.2 * S, c = Color3.fromHex("ff7a2a") })
			Spells.fx(run, { t = "shake", m = 0.15, p = centre })
			word(run, centre, "Pyre", Color3.fromHex("ff9a4a"))
			for _, other in nearbyFoes(run, centre, 3.2) do
				Foes.applyStatus(run, other, { burn = 1.5 }, climber)
				Foes.damage(run, other, Spells.baseDamage(climber) * 0.8, { owner = climber, cause = "blast" })
			end
		end
	end
	-- Bile Flask: a poisoned foe bursts.
	if (stats.bile or 0) > 0 and foe.poisonUntil > now then
		Spells.fx(run, { t = "burst", p = at, c = Color3.fromHex("b5e05a"), n = 10 })
		for _, other in nearbyFoes(run, at, 2, foe) do
			Foes.applyStatus(run, other, { poison = 1.2 }, climber)
			Foes.damage(run, other, 6 * stats.damage, { owner = climber, cause = "blast" })
		end
	end
end

-- Dashing ---------------------------------------------------------------------------

function RelicPowers.onDash(run, climber, root: BasePart)
	local stats = climber.stats
	local Spells, Foes = run.Spells, run.Foes
	-- Static Coat: the dash shocks everything beside you.
	if (stats.static or 0) > 0 then
		for _, foe in nearbyFoes(run, root.Position, 1.6) do
			Spells.fx(run, { t = "beam", a = root.Position, b = Foes.center(foe), c = Color3.fromHex("c4c2ff") })
			Foes.damage(run, foe, 6 * stats.damage * stats.static, { owner = climber, cause = "chain" })
		end
	end
	-- Winter's Breath: every third dash, a freezing ring.
	if (stats.winter_breath or 0) > 0 then
		climber.winterDashes = (climber.winterDashes or 0) + 1
		if climber.winterDashes >= 3 then
			climber.winterDashes = 0
			Spells.fx(run, { t = "ring", p = root.Position - Vector3.new(0, 2.5, 0), r = 2.5 * S, c = Color3.fromHex("cfefff") })
			for _, foe in nearbyFoes(run, root.Position, 2.5) do
				Spells.freeze(run, foe, if foe.boss then 0.5 else 1.2)
			end
		end
	end
end

-- Fights and rooms ------------------------------------------------------------------

-- A fight begins: the Hourglass turns, the Die is cast.
function RelicPowers.onFightBegan(run, climber)
	local stats = climber.stats
	local now = os.clock()
	if (stats.hourglass or 0) > 0 then
		climber.killHasteUntil = math.max(climber.killHasteUntil, now + stats.hourglass)
	end
	if (stats.gamble or 0) > 0 then
		climber.gambleScale = 0.8 + run.rng:next() * 0.9
		notify:FireClient(climber.player, {
			title = "Gambler's Die",
			line = `This fight your spells strike at {math.floor(climber.gambleScale * 100 + 0.5)}%.`,
			color = Color3.fromHex("f1cc8a"),
			kind = "small",
		})
	end
end

-- A room is cleared: Dawn Chorus sings.
function RelicPowers.onRoomCleared(run, climber)
	if not has(climber, "dawn_chorus") or climber.downed then
		return
	end
	Party.heal(climber, 1)
	for _, ally in alliesNear(run, climber, 6) do
		Party.heal(ally, 1)
	end
end

-- A blow the guard took: the Glass Heart bursts, the Wax Seal shares.
function RelicPowers.onBlocked(run, climber)
	local root = Party.root(climber)
	if not root then
		return
	end
	if has(climber, "glass_heart") then
		run.Spells.nova(run, climber, root.Position + Vector3.new(0, 1.4, 0), 8, 6 * climber.stats.damage, {})
	end
	if has(climber, "wax_seal") then
		local best, bestGap = nil, math.huge
		for _, ally in alliesNear(run, climber, 12) do
			local r = Party.root(ally)
			local gap = if r then flatDistance(r.Position, root.Position) else math.huge
			if gap < bestGap and ally.wards < 3 then
				best, bestGap = ally, gap
			end
		end
		if best then
			best.wards += 1
			Party.publish(best)
			notify:FireClient(best.player, {
				title = "Wax Seal",
				line = `{climber.player.DisplayName} shares a ward.`,
				color = Color3.fromHex("f4d9a3"),
				kind = "small",
			})
		end
	end
end

-- An ally fell: every Lifebuoy carrier gains two wards.
function RelicPowers.onAllyDowned(run, downed)
	for _, other in run.climbersList do
		if other ~= downed and not other.downed and has(other, "lifebuoy") then
			other.wards = math.min(other.wards + 2, 5)
			Party.publish(other)
		end
	end
end

-- Phoenix Ash: once a climb, a fall is caught at one heart. Returns true
-- when it caught it.
function RelicPowers.catchFall(run, climber): boolean
	if not has(climber, "last_breath") or climber.ashSpent then
		return false
	end
	climber.ashSpent = true
	climber.hp = 2
	climber.graceUntil = os.clock() + 2
	local root = Party.root(climber)
	if root then
		run.Spells.fx(run, { t = "ring", p = root.Position - Vector3.new(0, 2.5, 0), r = 3 * S, c = Color3.fromHex("ffb070") })
	end
	notify:FireClient(climber.player, {
		title = "Phoenix Ash",
		line = "Your light flares back. Once a climb.",
		color = Color3.fromHex("ffb070"),
		kind = "banner",
	})
	return true
end

-- Storm in a Bottle: every five seconds in a fight, three strikes.
function RelicPowers.step(run, dt: number)
	if not run.activeRoom then
		return
	end
	for _, climber in run.climbersList do
		if climber.downed or not has(climber, "storm_bottle") then
			continue
		end
		climber.bottleWait = (climber.bottleWait or 5) - dt
		if climber.bottleWait > 0 then
			continue
		end
		climber.bottleWait = 5 / climber.stats.storm_bottle
		local root = Party.root(climber)
		if not root then
			continue
		end
		local skip = {}
		for _ = 1, 3 do
			local foe = run.Spells.nearestFoe(run, root.Position, 12 * S, skip)
			if not foe then
				break
			end
			skip[foe.id] = true
			local centre = run.Foes.center(foe)
			run.Spells.fx(run, { t = "beam", a = centre + Vector3.new(0, 12 * S, 0), b = centre, c = Color3.fromHex("c4b8ff") })
			run.Foes.damage(run, foe, run.Spells.baseDamage(climber) * 1.2, { owner = climber, cause = "chain" })
		end
	end
end

return RelicPowers

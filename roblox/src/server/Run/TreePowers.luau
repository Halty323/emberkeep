--!nonstrict
-- The Ember Tree's named powers in a climb: notables and keystones that do
-- more than add numbers. Powers calls in here at the same moments relic
-- powers answer (a hit, a kill, a dash, a cleared room).
--
-- climber.tree is Tree.effects(...): its `flags` name the powers learned.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Config = require(Shared.Config)

local Party = require(script.Parent.Party)

local TreePowers = {}

local S = Config.STUDS_PER_METRE

local function has(climber, flag: string): boolean
	local tree = climber.tree
	return tree ~= nil and tree.flags[flag] == true
end

local function nearbyFoes(run, at: Vector3, metres: number, skip)
	local out = {}
	for _, foe in run.foes do
		if foe.alive and foe.targetable and not foe.inert and foe ~= skip then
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

-- Before a hit lands: returns a damage scale, whether it must crit, and a
-- change to the crit chance.
function TreePowers.beforeHit(_run, climber, foe): (number, boolean, number)
	if not climber.tree then
		return 1, false, 0
	end
	local now = os.clock()
	local scale = 1
	local forced = false
	local critDelta = 0
	if has(climber, "fan_flames") and foe.burnUntil > now then
		scale *= 1.10
	end
	if has(climber, "brittle") and foe.chillUntil > now then
		scale *= 1.12
	end
	if has(climber, "festering") and foe.poisonUntil > now then
		scale *= 1.10
	end
	if has(climber, "thaw") and foe.chillUntil > now then
		forced = true
	end
	if has(climber, "dusk") then
		scale *= if climber.hp <= climber.stats.max_hp / 2 then 1.25 else 0.9
	end
	if has(climber, "tempered") then
		critDelta = -10
		forced = false
	end
	return scale, forced, critDelta
end

-- After a spell strikes.
function TreePowers.afterHit(run, climber, foe, damage: number, crit: boolean, byShard: boolean?)
	if not climber.tree then
		return
	end
	local Spells, Foes = run.Spells, run.Foes
	-- Overcharge: every eighth hit calls lightning down.
	if has(climber, "overcharge") then
		climber.overcharge = (climber.overcharge or 0) + (climber.hitWeight or 1)
		if climber.overcharge >= 8 and foe.alive then
			climber.overcharge = 0
			local top = Foes.center(foe) + Vector3.new(0, 12 * S, 0)
			Spells.fx(run, { t = "beam", a = top, b = Foes.center(foe), c = Color3.fromHex("c4b8ff") })
			Foes.damage(run, foe, damage * 0.6, { owner = climber, cause = "chain" })
		end
	end
	if not crit then
		return
	end
	-- Dawnbreak: a critical hit flashes, striking foes beside it.
	if has(climber, "dawnbreak") then
		local at = Foes.center(foe)
		Spells.fx(run, { t = "ring", p = at, r = 1.5 * S, c = Color3.fromHex("fff0a8") })
		for _, other in nearbyFoes(run, at, 1.5, foe) do
			Foes.damage(run, other, damage * 0.3, { owner = climber, cause = "blast" })
		end
	end
	-- Splinters: a critical hit splits into two glass shards.
	if has(climber, "splinters") and foe.alive and not byShard then
		Spells.shards(run, foe, climber, 2, "glass", damage * 0.35, math.pi, 0, Color3.fromHex("e0f8ff"))
	end
end

-- When a foe falls to this climber.
function TreePowers.onKill(run, climber, foe)
	if not climber.tree then
		return
	end
	local Spells, Foes = run.Spells, run.Foes
	local now = os.clock()
	local at = foe.position
	local burning = foe.burnUntil > now
	local chilled = foe.chillUntil > now
	local poisoned = foe.poisonUntil > now
	local power = Spells.baseDamage(climber)
	-- Banked Coals: a burning foe's fall mends half a heart, once a room.
	if has(climber, "banked_coals") and burning and not climber.bankedThisRoom then
		climber.bankedThisRoom = true
		Party.heal(climber, 1)
		word(run, at, "Banked Coals", Color3.fromHex("ff9a4a"))
	end
	-- Flashover: a burning foe bursts, setting its neighbours burning.
	if has(climber, "flashover") and burning then
		Spells.fx(run, { t = "ring", p = at, r = 2 * S, c = Color3.fromHex("ff9a4a") })
		for _, other in nearbyFoes(run, at, 2, foe) do
			Foes.applyStatus(run, other, { burn = 1 }, climber)
		end
	end
	-- Shatterpoint: a chilled foe shatters into frost shards.
	if has(climber, "shatterpoint") and chilled then
		Spells.shards(run, foe, climber, 4, "frost", power * 0.4, math.pi / 2, 0, Color3.fromHex("cfefff"))
	end
	-- Plague Bloom: poison spreads from the fallen.
	if has(climber, "plague_bloom") and poisoned then
		Spells.fx(run, { t = "ring", p = at, r = 2 * S, c = Color3.fromHex("b5e05a") })
		for _, other in nearbyFoes(run, at, 2, foe) do
			Foes.applyStatus(run, other, { poison = 1 }, climber)
		end
	end
	-- Oath of the Antidote: a poisoned fall mends a quarter heart.
	if has(climber, "antidote") and poisoned and now - (climber.antidoteAt or 0) >= 4 then
		climber.antidoteAt = now
		Party.heal(climber, 0.5)
	end
	-- Mirrorshard: the fallen burst into glass, once a second.
	if has(climber, "mirrorshard") and now - (climber.mirrorAt or 0) >= 1 then
		climber.mirrorAt = now
		Spells.shards(run, foe, climber, 3, "glass", power * 0.35, math.pi * 2 / 3, 0, Color3.fromHex("e0f8ff"))
	end
end

-- When this climber dashes.
function TreePowers.onDash(run, climber, root: BasePart)
	if not climber.tree then
		return
	end
	local Foes = run.Foes
	if has(climber, "firewalker") then
		for _, foe in nearbyFoes(run, root.Position, 1.5) do
			Foes.applyStatus(run, foe, { burn = 1 }, climber)
		end
	end
	if has(climber, "cold_snap") then
		run.Spells.fx(run, { t = "ring", p = root.Position - Vector3.new(0, 2.5, 0), r = 2 * S, c = Color3.fromHex("cfefff") })
		for _, foe in nearbyFoes(run, root.Position, 2) do
			Foes.applyStatus(run, foe, { chill = 1 }, climber)
		end
	end
end

-- When a room is cleared.
function TreePowers.onRoomCleared(_run, climber)
	climber.bankedThisRoom = false
	if has(climber, "halo") and climber.shieldLeft <= 0 then
		climber.shieldLeft = 1
		Party.publish(climber)
	end
end

-- Shared Hearth: a climber resting at a fire mends allies nearby.
function TreePowers.rested(run, climber)
	if not has(climber, "shared_hearth") then
		return
	end
	local root = Party.root(climber)
	if not root then
		return
	end
	for _, other in run.climbersList do
		local r = Party.root(other)
		if other ~= climber and not other.downed and r and (r.Position - root.Position).Magnitude <= 6 * S then
			Party.heal(other, 0.5)
		end
	end
end

-- Rally: rekindling an ally gives you both a ward.
function TreePowers.rekindled(run, downed, helpers)
	for _, helper in helpers do
		if has(helper, "rally") then
			helper.shieldLeft += 1
			downed.shieldLeft += 1
			Party.publish(helper)
			Party.publish(downed)
			word(run, (Party.root(downed) and Party.root(downed).Position) or Vector3.zero, "Rally", Color3.fromHex("ffb7a0"))
			return
		end
	end
end

-- How much faster helpers rekindle a downed ally (the best helper counts).
function TreePowers.rekindleSpeed(helpers): number
	local best = 0
	for _, helper in helpers do
		best = math.max(best, helper.stats.rekindle or 0)
	end
	return 1 + best
end

return TreePowers

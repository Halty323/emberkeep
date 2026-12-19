--!strict
-- Kindling: ten heat levels for climbers who have reached the top. Each
-- level keeps every rule below it and adds one more, and each pays more XP
-- and Embers. Heat never makes you stronger, only the tower harder (design
-- doc: unlocks only, no stat upgrades).
--
-- Winning a climb unlocks the next level. A party climbs at the lowest
-- level any of its members chose, so nobody is pulled above their own.

export type Rules = {
	health: number, -- foe health
	bossHealth: number, -- boss health, on top of `health`
	tempo: number, -- how fast foes act
	elites: number, -- added to the elite chance
	prices: number, -- merchant prices
	startHearts: number, -- half-hearts lost at the start
	restHeal: number, -- half-hearts a rest fire mends
	encounter: number, -- foes per fight
	shotSpeed: number, -- hostile embers
}

local Heat = {}

Heat.MAX = 10
Heat.LEVEL = 5 -- the account level that opens heat
Heat.COLOR = Color3.fromHex("ff9a4a")

Heat.LEVELS = {
	{ name = "Warm", line = "Foes have 15% more health." },
	{ name = "Smouldering", line = "Elites turn up more often." },
	{ name = "Restless", line = "Foes act 10% faster." },
	{ name = "Dear", line = "The merchant charges a quarter more." },
	{ name = "Thin", line = "You start the climb a half-heart short." },
	{ name = "Hardened", line = "Foes have another 15% more health." },
	{ name = "Cold Comfort", line = "Rest fires mend only a half-heart." },
	{ name = "Crowded", line = "Fights bring a fifth more foes." },
	{ name = "Wardens Wake", line = "Bosses have 25% more health." },
	{ name = "Inferno", line = "Hostile embers fly a fifth faster." },
}

function Heat.rules(level: number): Rules
	local l = math.clamp(math.floor(level), 0, Heat.MAX)
	return {
		health = 1 + (if l >= 1 then 0.15 else 0) + (if l >= 6 then 0.15 else 0),
		bossHealth = if l >= 9 then 1.25 else 1,
		tempo = if l >= 3 then 1.1 else 1,
		elites = if l >= 2 then 0.1 else 0,
		prices = if l >= 4 then 1.25 else 1,
		startHearts = if l >= 5 then 1 else 0,
		restHeal = if l >= 7 then 1 else 2,
		encounter = if l >= 8 then 1.2 else 1,
		shotSpeed = if l >= 10 then 1.2 else 1,
	}
end

-- What a climb at this heat pays, as a multiple of the usual reward.
function Heat.rewardScale(level: number): number
	return 1 + 0.12 * math.clamp(math.floor(level), 0, Heat.MAX)
end

-- Every rule in force at a level, lowest first.
function Heat.lines(level: number): { string }
	local out = {}
	for i = 1, math.clamp(math.floor(level), 0, Heat.MAX) do
		table.insert(out, Heat.LEVELS[i].line)
	end
	return out
end

-- The heat a party climbs at: the lowest any member chose and has unlocked.
function Heat.forParty(choices: { number }): number
	local level = Heat.MAX
	for _, c in choices do
		level = math.min(level, math.clamp(math.floor(c), 0, Heat.MAX))
	end
	return if #choices == 0 then 0 else level
end

return Heat

--!strict
-- Kindling: fifteen heat levels for climbers who have reached the top. Each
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
	dead: number, -- added to the share of lanterns that start dead
	kindleFade: number, -- how fast kindle cools
	-- Heat leaves the rest alone; the week's twists change them (Twists).
	burnTime: number, -- how long foes burn
	reaction: number, -- reaction damage
	coins: number, -- added to the coin bonus
	exposed: number, -- damage to foes standing in lantern light
	speed: number, -- how fast climbers walk
	layers: { { patch: string, floors: { string }? } }, -- pools laid in every room (Hazards), perhaps on some floors only
}

local Heat = {}

Heat.MAX = 15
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
	{ name = "Guttering", line = "Many more lanterns start dead." },
	{ name = "Iron", line = "Foes have another 20% more health." },
	{ name = "Fever", line = "Foes act another 10% faster." },
	{ name = "Cold Wind", line = "Your kindle cools twice as fast." },
	{ name = "Last Light", line = "You start a whole heart short, and bosses have another 25% more health." },
}

function Heat.rules(level: number): Rules
	local l = math.clamp(math.floor(level), 0, Heat.MAX)
	return {
		health = 1 + (if l >= 1 then 0.15 else 0) + (if l >= 6 then 0.15 else 0) + (if l >= 12 then 0.2 else 0),
		bossHealth = 1 + (if l >= 9 then 0.25 else 0) + (if l >= 15 then 0.25 else 0),
		tempo = 1 + (if l >= 3 then 0.1 else 0) + (if l >= 13 then 0.1 else 0),
		elites = if l >= 2 then 0.1 else 0,
		prices = if l >= 4 then 1.25 else 1,
		startHearts = if l >= 15 then 2 elseif l >= 5 then 1 else 0,
		restHeal = if l >= 7 then 1 else 2,
		encounter = if l >= 8 then 1.2 else 1,
		shotSpeed = if l >= 10 then 1.2 else 1,
		dead = if l >= 11 then 0.2 else 0,
		kindleFade = if l >= 14 then 2 else 1,
		burnTime = 1,
		reaction = 1,
		coins = 0,
		exposed = 1,
		speed = 1,
		layers = {},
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

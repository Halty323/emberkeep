--!strict
-- Foe numbers from scripts/enemy.gd and scripts/foes/*.gd: health, speed
-- (metres a second), radius (metres) and colour. The server converts metres
-- to studs with Config.STUDS_PER_METRE.

export type FoeKind = {
	health: number,
	speed: number,
	radius: number,
	color: Color3,
	contact: boolean,
	coins: number, -- average coins it drops
	boss: boolean?,
	flying: boolean?,
}

local function hex(v: string): Color3
	return Color3.fromHex(v)
end

local Foes = {
	mote = { health = 15, speed = 2.0, radius = 0.37, color = hex("bf8173"), contact = true, coins = 0.3 },
	spitter = { health = 19, speed = 1.25, radius = 0.4, color = hex("9caaa1"), contact = true, coins = 0.4 },
	charger = { health = 25, speed = 1.5, radius = 0.44, color = hex("c68e65"), contact = true, coins = 0.4 },
	snuffer = { health = 10, speed = 3.0, radius = 0.3, color = hex("cfc7b0"), contact = true, coins = 0.3, flying = true },
	drip = { health = 14, speed = 2.2, radius = 0.38, color = hex("d9c9a0"), contact = true, coins = 0.3 },
	shackled = { health = 70, speed = 1.0, radius = 0.7, color = hex("8a8172"), contact = true, coins = 1.5 },
	shackle_post = { health = 30, speed = 0, radius = 0.35, color = hex("6b5a46"), contact = false, coins = 0 },
	warden = { health = 260, speed = 1.0, radius = 1.0, color = hex("c4a27a"), contact = true, coins = 0, boss = true },
} :: { [string]: FoeKind }

return Foes

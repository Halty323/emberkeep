--!strict
-- How relics bend a cast: the rules that change a spell's shape rather
-- than add to a number. The server casts by them (server/Run/Weaving) and
-- the arena measures by them (Shared/Proving), so a card can say what a
-- relic would do to the very book you hold (Shared/Gauge).
--
-- Every rule is a stat on the relic, like any other power (Shared/Relics).

local Flight = require(script.Parent.Flight)
local Woven = require(script.Parent.Woven)

local Bends = {}

type Stats = { [string]: number }

local function has(stats: Stats, key: string): boolean
	return (stats[key] or 0) > 0
end

Bends.MELT_KEEPS = 0.8 -- Burning Glass: what is left of a cast melted together
Bends.MELT_GROWS = 0.3 -- and how much each spell in it adds to its size
Bends.MELT_MOST = 2.4
-- A ring throws many spells because most of them miss. Brought together on
-- one foe they count for no more than this many.
Bends.RING_MOST = 3
Bends.CIRCLE = 0.8 -- Orbit Heart: seconds spells circle, on top of what a halo does
Bends.SEAR = 0.4 -- a circling spell's touch, of its damage
Bends.SEAR_HEART = 0.9 -- with Orbit Heart
Bends.SWELL = 1 -- Wide Wick: twice as large where the flight ends
Bends.GROW = 0.6
Bends.RAIN = 0.05 -- seconds between the spells of a cast made in the air

-- A book's lines as a climber casts them. `airborne`: in the air with a
-- Storm Kite. The same table comes back when nothing changes.
function Bends.lines(lines: Woven.Lines, stats: Stats, airborne: boolean?): Woven.Lines
	local hand: any = lines.hand
	local ring = hand.id == "ring" or nil
	if airborne and hand.id ~= "sky" then
		hand = table.clone(hand)
		hand.id = "sky"
		hand.stagger = Bends.RAIN
	elseif has(stats, "orbit_heart") and hand.id ~= "sky" then
		hand = table.clone(hand)
		hand.wait = Bends.CIRCLE + (if hand.id == "halo" then hand.wait else 0)
		hand.id = "halo"
		hand.stagger = 0
	end
	if hand == lines.hand then
		return lines
	end
	hand.gathered = ring
	local out = table.clone(lines)
	out.hand = hand
	return out
end

-- How many spells a cast throws, which hand throws them, and what melting
-- them together does to their damage and size.
function Bends.count(lines: Woven.Lines, stats: Stats): (number, string, number, number)
	local n = lines.hand.n + math.floor(stats.shots or 0)
	local id = lines.hand.id
	local hand: any = lines.hand
	if not has(stats, "melt") then
		return n, id, if hand.gathered then math.min(1, Bends.RING_MOST / n) else 1, 1
	end
	local most = if id == "ring" or hand.gathered then Bends.RING_MOST else n
	-- Around you or around a foe there is only one place left to come from.
	if id ~= "sky" and id ~= "halo" then
		id = "palm"
	end
	return 1, id, math.min(n, most) * Bends.MELT_KEEPS, math.min(Bends.MELT_MOST, 1 + Bends.MELT_GROWS * (n - 1))
end

-- How large a flying spell is at `u` of its flight, times what it began as.
function Bends.swell(stats: Stats, u: number): number
	local by = (if has(stats, "grow") then Bends.GROW else 0) + (if has(stats, "swell") then Bends.SWELL else 0)
	return 1 + by * math.clamp(u, 0, 1)
end

-- The same for what does not fly: eruptions, falling spells and beams.
function Bends.burst(stats: Stats): number
	return 1 + (if has(stats, "grow") then 0.35 else 0) + (if has(stats, "swell") then 0.5 else 0)
end

-- Backwards Ink: how far off a spell starts, in metres.
function Bends.far(path: Flight.Path, stats: Stats): number
	return path.reach * (stats.range or 1) * (if Flight.goesHome(path) then 0.5 else 1)
end

-- What a climber's purse and wounds add just now: Miser's Scale and the
-- Weeping Candle. `hp` and the most they can have are in half hearts.
function Bends.passing(stats: Stats, coins: number, hp: number): number
	local scale = 1
	if has(stats, "miser") then
		scale += 0.01 * math.min(200, coins)
	end
	if has(stats, "weeping") then
		scale += 0.15 * math.max(0, stats.max_hp - hp) / 2
	end
	return scale
end

return Bends

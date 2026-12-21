--!strict
-- Leaderboards. The daily climb's and the Gauntlet's boards are split into
-- three leagues by level, so a new climber is not measured against someone
-- with a full Ember Tree. When a board closes, the top tenth of each league
-- earns a nameplate (and the Gauntlet's top hundredth a rarer one).

export type League = { id: string, name: string, from: number, line: string }
export type Cutoffs = { top1: number, top10: number }

local Leagues = {}

Leagues.list = {
	{ id = "wick", name = "Wick League", from = 1, line = "levels 1 to 29" },
	{ id = "lantern", name = "Lantern League", from = 30, line = "levels 30 to 79" },
	{ id = "beacon", name = "Beacon League", from = 80, line = "level 80 and up" },
} :: { League }

export type Prize = { cosmetic: string, embers: number }

-- What a place pays when the board closes: a nameplate the first time, and
-- Embers each time after. The top hundredth has the top tenth's as well.
Leagues.PRIZES = {
	daily = {
		top10 = { cosmetic = "nameplate_daybreak", embers = 60 },
	},
	gauntlet = {
		top10 = { cosmetic = "nameplate_gauntlet", embers = 150 },
		top1 = { cosmetic = "nameplate_crown", embers = 250 },
	},
	raid = {
		top10 = { cosmetic = "nameplate_throne", embers = 250 },
	},
} :: { [string]: { [string]: Prize } }

Leagues.byId = {} :: { [string]: League }
for _, l in Leagues.list do
	Leagues.byId[l.id] = l
end

function Leagues.of(level: number): League
	local best = Leagues.list[1]
	for _, l in Leagues.list do
		if level >= l.from then
			best = l
		end
	end
	return best
end

-- How many places the top `share` of a board holds: at least one, as
-- soon as anyone is on it.
function Leagues.placesFor(entrants: number, share: number): number
	return math.ceil(entrants * share - 1e-9)
end

-- The scores that earn a place, from a board's best scores (best first)
-- and how many climbers it holds. A tie with the last place counts.
function Leagues.cutoffs(scores: { number }, entrants: number): Cutoffs
	local function at(share: number): number
		local place = math.min(Leagues.placesFor(entrants, share), #scores)
		return scores[place] or 0
	end
	return { top1 = at(0.01), top10 = at(0.1) }
end

function Leagues.earned(score: number, cut: Cutoffs): string?
	if score <= 0 then
		return nil
	elseif cut.top1 > 0 and score >= cut.top1 then
		return "top1"
	elseif cut.top10 > 0 and score >= cut.top10 then
		return "top10"
	end
	return nil
end

-- The season's board: the highest heat won, the faster win first.
function Leagues.heatScore(heat: number, seconds: number): number
	if heat <= 0 then
		return 0
	end
	return heat * 100000 + math.max(0, 99999 - math.floor(seconds))
end

function Leagues.heatText(score: number): string
	local heat = score // 100000
	local seconds = 99999 - score % 100000
	return string.format("Heat %d in %d:%02d", heat, seconds // 60, seconds % 60)
end

return Leagues

--!strict
-- The clock every server agrees on: UTC days and Monday-to-Sunday weeks,
-- the daily climb's seed (its date, as the Godot game's Run.daily_seed),
-- and the daily climb's leaderboard score.

local Daily = {}

-- Today's UTC day number (days since 1970).
function Daily.dayOf(time: number): number
	return time // 86400
end

-- The week a day falls in. Weeks start on Monday 00:00 UTC; day 0, the
-- first of January 1970, was a Thursday.
function Daily.weekOf(day: number): number
	return (day + 3) // 7
end

-- The first day (a Monday) of a week.
function Daily.weekStart(week: number): number
	return week * 7 - 3
end

-- Seconds until the next daily and weekly reset.
function Daily.untilTomorrow(time: number): number
	return (Daily.dayOf(time) + 1) * 86400 - time
end

function Daily.untilNextWeek(time: number): number
	return Daily.weekStart(Daily.weekOf(Daily.dayOf(time)) + 1) * 86400 - time
end

-- "5h 12m", "3d 4h", "12m".
function Daily.countdown(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	if s >= 86400 then
		return `{s // 86400}d {(s % 86400) // 3600}h`
	elseif s >= 3600 then
		return `{s // 3600}h {(s % 3600) // 60}m`
	end
	return `{math.max(1, s // 60)}m`
end

-- The seed of a day's climb: its date as yyyymmdd, as in the Godot game.
function Daily.seedOf(day: number): number
	local t = os.date("!*t", day * 86400) :: any
	return t.year * 10000 + t.month * 100 + t.day
end

-- The date of a day, for headings: "18 Dec".
function Daily.label(day: number): string
	return os.date("!%d %b", day * 86400) :: string
end

-- A daily climb's leaderboard score: a win beats any loss, and a faster
-- win beats a slower one; a loss counts floors, rooms and foes.
function Daily.score(won: boolean, floors: number, rooms: number, kills: number, seconds: number): number
	if won then
		return 1000000 + math.max(0, 7200 - math.floor(seconds))
	end
	return floors * 10000 + math.min(rooms, 99) * 100 + math.min(kills, 99)
end

function Daily.scoreText(score: number): string
	if score >= 1000000 then
		local seconds = 7200 - (score - 1000000)
		return string.format("Won in %d:%02d", seconds // 60, seconds % 60)
	end
	local floors = score // 10000
	return `Floor {floors + 1}, {(score % 10000) // 100} rooms`
end

return Daily

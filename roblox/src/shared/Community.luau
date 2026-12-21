--!strict
-- The community goal: every climb on every server adds to one counter for
-- the week. When it fills, everyone who helped is paid once, even if they
-- only come back the week after.
--
-- The goal follows the players: a tenth more than last week managed, so it
-- is close every week whether ten people play or ten thousand.

export type Goal = { stat: string, base: number, text: string, verb: string }

local Community = {}

Community.EMBERS = 150
Community.LIGHT = 100
Community.COLOR = Color3.fromHex("ffd27a")

-- `stat` is one of the numbers a climb counts (RunDirector.climbNumbers).
-- `base` is the least the goal can be: a week's play for a handful of people.
Community.GOALS = {
	{ stat = "relights", base = 400, text = "Relight %s lanterns together", verb = "lanterns relit" },
	{ stat = "kills", base = 3000, text = "Defeat %s foes together", verb = "foes defeated" },
	{ stat = "reactions", base = 1000, text = "Set off %s reactions together", verb = "reactions" },
	{ stat = "roomsCleared", base = 800, text = "Clear %s rooms together", verb = "rooms cleared" },
	{ stat = "bossKills", base = 80, text = "Defeat %s bosses together", verb = "bosses defeated" },
} :: { Goal }

function Community.goalOf(week: number): Goal
	return Community.GOALS[week % #Community.GOALS + 1]
end

-- How much a goal asks for at this scale, as a round number.
function Community.need(goal: Goal, scale: number): number
	local step = if goal.base >= 400 then 50 else 10
	return math.max(goal.base, math.ceil(goal.base * scale / step - 1e-6) * step)
end

-- Next week's scale, from this week's and how much of the goal was met.
function Community.nextScale(scale: number, met: number): number
	return math.max(1, scale * math.clamp(met * 1.1, 0, 10))
end

function Community.number(n: number): string
	local text = tostring(math.floor(n))
	local changed
	repeat
		text, changed = string.gsub(text, "^(%d+)(%d%d%d)", "%1,%2")
	until changed == 0
	return text
end

function Community.text(goal: Goal, need: number): string
	return string.format(goal.text, Community.number(need))
end

-- A player's part in the week's goal, and in the last one they helped with
-- that was not settled when the week ended.
export type Share = { week: number, amount: number, paid: boolean, last: { week: number, amount: number }? }

function Community.add(share: Share, week: number, amount: number)
	if amount <= 0 then
		return
	end
	if share.week ~= week then
		if share.amount > 0 and not share.paid then
			share.last = { week = share.week, amount = share.amount }
		end
		share.week, share.amount, share.paid = week, 0, false
	end
	share.amount += amount
end

function Community.clean(raw: any): Share
	if type(raw) == "table" and type(raw.week) == "number" and type(raw.amount) == "number" and raw.amount == raw.amount then
		local last = raw.last
		return {
			week = raw.week,
			amount = math.max(0, raw.amount),
			paid = raw.paid == true,
			last = if type(last) == "table"
					and type(last.week) == "number"
					and type(last.amount) == "number"
				then { week = last.week, amount = last.amount }
				else nil,
		}
	end
	return { week = 0, amount = 0, paid = false }
end

return Community

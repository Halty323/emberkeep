--!strict
-- The Next goal card at the end of every results screen: one thing, the
-- nearest, so a player always leaves a climb knowing what comes next
-- ("2 more rooms for a daily quest", "A tree point is waiting").
--
-- The server gathers the facts after paying the climb out; this module
-- only chooses, so the choice can be tested.

local Progression = require(script.Parent.Progression)
local Raids = require(script.Parent.Raids)

export type QuestFact = { text: string, progress: number, need: number, weekly: boolean }

export type Facts = {
	boxReady: boolean,
	freePoints: number,
	level: number,
	xpInto: number,
	xpNeed: number,
	quests: { QuestFact },
	journey: { text: string, hint: string }?,
	tiers: number?, -- Lantern Pass tiers waiting to be collected
	raid: { wings: number, marks: number }?, -- raid wings left this week, once raids are open
}

export type Goal = { kind: string, title: string, line: string }

local Goals = {}

Goals.COLORS = {
	calendar = Color3.fromHex("ffb14e"),
	tree = Color3.fromHex("ffb14e"),
	quest = Color3.fromHex("b7ddc0"),
	level = Color3.fromHex("f1cc8a"),
	journey = Color3.fromHex("9fd3ff"),
	season = Color3.fromHex("9fc8ff"),
	raid = Raids.COLOR,
}

-- How close a quest is to done, 0 to 1, with dailies a little ahead of
-- weeklies at the same fraction.
local function closeness(q: QuestFact): number
	return q.progress / math.max(1, q.need) + (if q.weekly then 0 else 0.05)
end

-- The next gate a level opens, within `reach` levels.
local function nextGate(level: number, reach: number): (number?, string?)
	for _, gate in Progression.GATES do
		if gate.level > level and gate.level <= level + reach then
			return gate.level, gate.text
		end
	end
	return nil, nil
end

function Goals.next(f: Facts): Goal
	if f.boxReady then
		return {
			kind = "calendar",
			title = "Today's calendar box is waiting",
			line = "Open it from Quests in the Hearth.",
		}
	end
	if f.freePoints > 0 and f.level >= 2 then
		return {
			kind = "tree",
			title = if f.freePoints == 1 then "A tree point is waiting" else `{f.freePoints} tree points are waiting`,
			line = "Spend them on the Ember Tree in the Hearth.",
		}
	end
	local tiers = f.tiers or 0
	if tiers > 0 then
		return {
			kind = "season",
			title = if tiers == 1 then "A Lantern Pass reward is waiting" else `{tiers} Lantern Pass rewards are waiting`,
			line = "Collect from Events in the Hearth.",
		}
	end
	local left = f.xpNeed - f.xpInto
	local gateLevel, gateText = nextGate(f.level, 1)
	if gateLevel and gateText and left <= f.xpNeed * 0.5 then
		return {
			kind = "level",
			title = `{left} XP to level {gateLevel}`,
			line = `Level {gateLevel} opens {gateText}.`,
		}
	end
	local best: QuestFact? = nil
	for _, q in f.quests do
		if q.progress < q.need and (not best or closeness(q) > closeness(best)) then
			best = q
		end
	end
	if best and best.progress > 0 then
		local togo = best.need - best.progress
		return {
			kind = "quest",
			title = `{togo} more for a {if best.weekly then "weekly" else "daily"} quest`,
			line = `{best.text} · {best.progress}/{best.need}`,
		}
	end
	if f.journey then
		return { kind = "journey", title = `Journey: {f.journey.text}`, line = f.journey.hint }
	end
	if f.raid and f.raid.wings > 0 and f.raid.marks > 0 then
		return {
			kind = "raid",
			title = `{f.raid.wings} raid wing{if f.raid.wings == 1 then "" else "s"} left this week`,
			line = `{Raids.NAME} still holds {f.raid.marks} Marks for you. The Raid Portal is in the Hearth.`,
		}
	end
	if best then
		return {
			kind = "quest",
			title = `{best.need} for a {if best.weekly then "weekly" else "daily"} quest`,
			line = best.text,
		}
	end
	return {
		kind = "level",
		title = `{left} XP to {Progression.levelText(f.level + 1)}`,
		line = "Every climb pays XP, win or lose.",
	}
end

return Goals

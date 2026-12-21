--!strict
-- Which Roblox notification, if any, a player gets tomorrow. Roblox lets a
-- game send one a day to those who asked for them, and wants each to be
-- personal and useful, so there are two: your streak ends tonight, or your
-- daily climb is ready. server/Reminders sends them.

local Quests = require(script.Parent.Quests)

export type Plan = { kind: string, at: number, streak: number }

local Reminders = {}

Reminders.STREAK = 3 -- a streak worth a reminder
Reminders.LAST_HOUR = 21 -- UTC: a streak reminder comes with 3 hours to spare

-- The reminder for a player here at `now`, sent tomorrow at the hour they
-- played today. If they come back before then it is cancelled.
function Reminders.plan(p: { level: number, streak: number }, now: number): Plan?
	if p.level < Quests.DAILY_LEVEL then
		return nil
	end
	local at = now + 86400
	if p.streak >= Reminders.STREAK then
		local latest = (now // 86400 + 1) * 86400 + Reminders.LAST_HOUR * 3600
		return { kind = "streak", at = math.min(at, latest), streak = p.streak }
	end
	return { kind = "daily", at = at, streak = p.streak }
end

return Reminders

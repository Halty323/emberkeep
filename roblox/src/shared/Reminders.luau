--!strict
-- Which Roblox notification, if any, a player gets tomorrow. Roblox lets a
-- game send one a day to those who asked for them, and wants each to be
-- personal and useful, so there are three: your guild's raid begins in an
-- hour, your streak ends tonight, or your daily climb is ready.
-- server/Reminders sends them.

local Quests = require(script.Parent.Quests)
local Raids = require(script.Parent.Raids)

export type Plan = { kind: string, at: number, streak: number }

local Reminders = {}

Reminders.STREAK = 3 -- a streak worth a reminder
Reminders.RAID_AHEAD = 3600 -- a raid night's reminder comes this long before it
Reminders.LAST_HOUR = 21 -- UTC: a streak reminder comes with 3 hours to spare

-- The reminder for a player here at `now`, sent tomorrow at the hour they
-- played today. A raid night (`raidAt`) within the next two days comes
-- first, unless it is so near that they are told in the game. If they come
-- back before a reminder is sent it is cancelled.
function Reminders.plan(p: { level: number, streak: number, raidAt: number? }, now: number): Plan?
	if p.level < Quests.DAILY_LEVEL then
		return nil
	end
	if p.raidAt and p.level >= Raids.LEVEL then
		local at = p.raidAt - Reminders.RAID_AHEAD
		if at > now + 1800 and at < now + 2 * 86400 then
			return { kind = "raid", at = at, streak = p.streak }
		end
	end
	local at = now + 86400
	if p.streak >= Reminders.STREAK then
		local latest = (now // 86400 + 1) * 86400 + Reminders.LAST_HOUR * 3600
		return { kind = "streak", at = math.min(at, latest), streak = p.streak }
	end
	return { kind = "daily", at = at, streak = p.streak }
end

return Reminders

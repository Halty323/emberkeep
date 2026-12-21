--!nonstrict
-- What the Roblox app itself offers around the game: reminders the player
-- may ask for, and events on the experience's page they can say they are
-- coming to. Both answers take a moment, so they are read ahead and kept.

local ExperienceNotificationService = game:GetService("ExperienceNotificationService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService = game:GetService("SocialService")

local Outside = {}

export type Upcoming = { id: string, title: string, line: string, starts: number, started: boolean, going: boolean }

local READ_SECONDS = 300
local SHOWN = 3

local changed = Instance.new("BindableEvent")
Outside.changed = changed.Event

local mayRemind = false
local upcoming: { Upcoming } = {}
local readAt = -math.huge

-- The event service gives times as dictionaries, in UTC.
local function seconds(t: any): number
	if type(t) ~= "table" then
		return 0
	end
	return os.time({
		year = t.Year or 1970,
		month = t.Month or 1,
		day = t.Day or 1,
		hour = t.Hour or 0,
		min = t.Minute or 0,
		sec = t.Second or 0,
	})
end

-- Whether to offer the reminders: only where they really go out, and only
-- to players Roblox lets us ask.
function Outside.canRemind(): boolean
	return mayRemind
end

function Outside.events(): { Upcoming }
	return upcoming
end

-- Reads both again if it has been a while. Returns at once; `changed` fires
-- when there is something new.
function Outside.read()
	if os.clock() - readAt < READ_SECONDS then
		return
	end
	readAt = os.clock()
	task.spawn(function()
		if ReplicatedStorage:GetAttribute("Reminders") == true then
			local ok, can = pcall(function()
				return ExperienceNotificationService:CanPromptOptInAsync()
			end)
			mayRemind = ok and can == true
		end
		local ok, list = pcall(function()
			return SocialService:GetUpcomingExperienceEventsAsync()
		end)
		if ok and type(list) == "table" then
			local found = {}
			for i, e in list do
				if i > SHOWN then
					break
				end
				table.insert(found, {
					id = e.Id,
					title = e.DisplayTitle or e.Title or "An event",
					line = e.DisplaySubtitle or e.Subtitle or "",
					starts = seconds(e.StartTime),
					started = e.HasStarted == true,
					going = e.UserRsvpStatus == Enum.RsvpStatus.Going,
				})
			end
			upcoming = found
		end
		changed:Fire()
	end)
end

function Outside.remind()
	mayRemind = false -- Roblox shows its question once in thirty days
	pcall(function()
		ExperienceNotificationService:PromptOptIn()
	end)
	changed:Fire()
end

-- Roblox asks the player, and says what they chose. Yields.
function Outside.rsvp(id: string)
	local ok, status = pcall(function()
		return SocialService:PromptRsvpToEventAsync(id)
	end)
	if not ok then
		return
	end
	for _, e in upcoming do
		if e.id == id then
			e.going = status == Enum.RsvpStatus.Going
		end
	end
	changed:Fire()
end

return Outside

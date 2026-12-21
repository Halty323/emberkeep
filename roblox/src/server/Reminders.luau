--!strict
-- Roblox notifications for players who asked for them: tomorrow's daily
-- climb, a streak about to end, or their guild's raid night
-- (Shared/Reminders chooses). One is
-- scheduled the first time a player is seen each day, for the next day, and
-- called off if they come back before it is sent.
--
-- It does nothing until the owner has set it up (README, "Reminders"):
-- the notification strings' ids in Shared/Config, a secret named
-- NOTIFICATIONS_KEY, and Allow HTTP Requests. The API is Open Cloud's:
-- https://create.roblox.com/docs/production/promotion/experience-notifications

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Daily = require(Shared.Daily)
local Plans = require(Shared.Reminders)

local Reminders = {}

Reminders.MESSAGES = Config.NOTIFICATIONS :: { [string]: string }

local SECRET = "NOTIFICATIONS_KEY"
local API = "https://apis.roblox.com/cloud/v2"

export type Access = {
	get: (Player) -> any,
	update: (Player, (any) -> (), boolean?) -> (),
}

local access: Access
local raidNight: ((Player) -> number?)? = nil
local warned = false

local function request(method: string, path: string, body: any?): any
	local key = HttpService:GetSecret(SECRET)
	local response = HttpService:RequestAsync({
		Url = API .. path,
		Method = method,
		Headers = { ["x-api-key"] = key, ["Content-Type"] = "application/json" } :: any,
		Body = if body then HttpService:JSONEncode(body) else nil,
	})
	if not response.Success then
		error(`HTTP {response.StatusCode}`)
	end
	return HttpService:JSONDecode(response.Body)
end

local function ready(): boolean
	if Reminders.MESSAGES.daily == "" or Reminders.MESSAGES.streak == "" then
		return false
	end
	return (pcall(function()
		return HttpService:GetSecret(SECRET)
	end))
end

local function schedule(player: Player, plan: Plans.Plan): string
	local asked = request(
		"GET",
		`/notification-opt-in?user={HttpService:UrlEncode(`users/{player.UserId}`)}&universe={HttpService:UrlEncode(
			`universes/{game.GameId}`
		)}`
	)
	if asked.isOptedIn ~= true then
		return ""
	end
	local sent = request("POST", `/users/{player.UserId}/notifications`, {
		source = { universe = `universes/{game.GameId}` },
		payload = {
			messageId = Reminders.MESSAGES[plan.kind],
			type = "MOMENT",
			scheduleTime = os.date("!%Y-%m-%dT%H:%M:%SZ", plan.at),
			parameters = if plan.kind == "streak" then { days = { stringValue = tostring(plan.streak) } } else nil,
			analyticsData = { category = plan.kind },
		},
	})
	return if type(sent.id) == "string" then sent.id else ""
end

-- A player is here. Yields; safe to call each time they join.
function Reminders.arrived(player: Player)
	local data = access.get(player)
	local today = Daily.dayOf(os.time())
	if not data or data.reminder.day == today or not ready() then
		return
	end
	local old = data.reminder.id
	-- Marked first, so two servers in a row do not both ask.
	access.update(player, function(profile)
		profile.reminder = { id = "", day = today }
	end)
	if old ~= "" then
		-- One that was already sent cannot be called off, and need not be.
		pcall(request, "POST", `/notifications/{old}:cancel`)
	end
	local raids = raidNight ~= nil and (Reminders.MESSAGES.raid or "") ~= ""
	local plan = Plans.plan({
		level = (player:GetAttribute("Level") :: number?) or 1,
		streak = data.streak,
		raidAt = if raids and raidNight then raidNight(player) else nil,
	}, os.time())
	if not plan then
		return
	end
	local ok, id = pcall(schedule, player, plan)
	if not ok then
		if not warned then
			warned = true
			warn("[Emberkeep] Scheduling a notification failed:", id)
		end
		return
	end
	access.update(player, function(profile)
		profile.reminder.id = id
	end)
end

-- `nightOf` says when a player's guild raids next; it may yield.
function Reminders.start(profiles: Access, nightOf: ((Player) -> number?)?)
	access = profiles
	raidNight = nightOf
	-- Clients offer the opt-in only when reminders really go out.
	ReplicatedStorage:SetAttribute("Reminders", ready())
end

return Reminders

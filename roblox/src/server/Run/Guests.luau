--!nonstrict
-- Friends joining a climb in progress. A friend in a Hearth asks; everyone
-- climbing gets a prompt; if the party agrees the friend keeps their place
-- in the Hearth until the climbers take the next stair, then is brought to
-- the new floor with relics for the ones they missed.
--
-- Also keeps the climbers' places known, so friends can see "Floor 2 of 5".

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local Parties = require(Shared.Parties)

local Friends = require(script.Parent.Parent.Friends)
local Links = require(script.Parent.Parent.Links)
local Prompts = require(script.Parent.Parent.Prompts)
local Teleport = require(script.Parent.Parent.Teleport)

local Guests = {}

local ASK_SECONDS = 25
local ARRIVE_SECONDS = 90 -- how long a place is kept for a guest on the way

local notify = Net.event("Notify")
local WARM = Color3.fromHex("f1cc8a")

-- run.guests[userId] = { name, job, friend, state = "asking" | "waiting" | "coming", untilTime }
local function guestsOf(run)
	run.guests = run.guests or {}
	return run.guests
end

local function tell(run, title: string, line: string)
	for _, climber in run.climbersList do
		notify:FireClient(climber.player, { title = title, line = line, color = WARM, kind = "small" })
	end
end

-- Climbers, and the places already promised to guests.
function Guests.count(run): number
	local n = #run.climbersList
	for id, guest in guestsOf(run) do
		if guest.state == "coming" and os.clock() > guest.untilTime then
			run.guests[id] = nil
		elseif guest.state ~= "asking" then
			n += 1
		end
	end
	return n
end

local function info(run): Parties.ClimbInfo
	return { mode = run.mode.id, floor = run.floorNumber, last = run.lastFloor, count = Guests.count(run) }
end

function Guests.publish(run)
	local where = info(run)
	if run.phase == "results" then
		where.floor = where.last -- nothing left to join
	end
	for _, climber in run.climbersList do
		Links.setPresence(climber.player.UserId, {
			job = game.JobId,
			vip = "",
			where = "climb",
			mode = where.mode,
			floor = where.floor,
			last = where.last,
			count = where.count,
		})
	end
end

local function reply(guest, id: number, ok: boolean, line: string)
	Links.send(guest.job, "answer", { to = id, ok = ok, line = line })
end

local function decide(run, id: number, guest, current: () -> any)
	local voters = {}
	local yes, no = 0, 0
	local settled = false
	local function finish(agreed: boolean)
		if settled then
			return
		end
		settled = true
		for _, player in voters do
			Prompts.clear(player, `guest:{id}`)
		end
		if current() ~= run or run.guests[id] ~= guest then
			return
		end
		-- The climb may have moved on while they thought it over.
		local open, why = Parties.canAsk(info(run))
		if agreed and open and run.phase ~= "results" then
			guest.state = "waiting"
			tell(run, `{guest.name} joins on the next floor`, "")
			reply(guest, id, true, `You join them on floor {run.floorNumber + 1}, as soon as they get there.`)
			Guests.publish(run)
		else
			run.guests[id] = nil
			reply(guest, id, false, if agreed then why or "Their climb is over." else "They want to finish this one on their own.")
		end
	end
	local function count(timeUp: boolean)
		local result = Parties.vote(yes, no, #run.climbersList, timeUp)
		if result ~= nil then
			finish(result)
		end
	end
	for _, climber in run.climbersList do
		table.insert(voters, climber.player)
	end
	for _, player in table.clone(voters) do
		Prompts.ask(player, {
			key = `guest:{id}`,
			title = `{guest.name} wants to join`,
			line = "They would arrive on the next floor.",
			yes = "Let them in",
			no = "Not now",
			seconds = ASK_SECONDS,
		}, function(answer)
			if answer == true then
				yes += 1
			elseif answer == false then
				no += 1
			end
			if not settled then
				count(false)
			end
		end)
	end
	task.delay(ASK_SECONDS + 0.5, function()
		if not settled then
			count(true)
			finish(false)
		end
	end)
end

function Guests.start(current: () -> any)
	-- A friend asks from a Hearth.
	Links.on("ask", function(message)
		local run = current()
		local id, name, job = message.from, message.name, message.job
		if type(id) ~= "number" or type(name) ~= "string" or type(job) ~= "string" then
			return
		end
		local guest = { name = name, job = job, friend = message.friend, state = "asking", untilTime = 0 }
		if not run or run.phase == "results" then
			reply(guest, id, false, "Their climb is over.")
			return
		end
		local host = nil
		for _, climber in run.climbersList do
			if climber.player.UserId == message.friend then
				host = climber.player
			elseif climber.player.UserId == id then
				return -- already here
			end
		end
		if not host or not Friends.are(host, id) then
			reply(guest, id, false, "Your friend is no longer in that climb.")
			return
		end
		if guestsOf(run)[id] then
			return -- asked already
		end
		local ok, why = Parties.canAsk(info(run))
		if not ok then
			reply(guest, id, false, why or "")
			return
		end
		run.guests[id] = guest
		decide(run, id, guest, current)
	end)
	-- The friend changed their mind, or left.
	Links.on("unask", function(message)
		local run = current()
		local guest = run and message.from and guestsOf(run)[message.from]
		if guest and guest.job == message.job then
			run.guests[message.from] = nil
			for _, climber in run.climbersList do
				Prompts.clear(climber.player, `guest:{message.from}`)
			end
			Guests.publish(run)
		end
	end)
	task.spawn(function()
		while true do
			task.wait(Links.REFRESH_SECONDS)
			local run = current()
			if run then
				Guests.publish(run)
			end
		end
	end)
end

-- The party reached a new floor: bring in everyone it agreed to.
function Guests.floorBegan(run)
	for id, guest in guestsOf(run) do
		if guest.state == "waiting" then
			guest.state = "coming"
			guest.untilTime = os.clock() + ARRIVE_SECONDS
			-- They join the friend who vouched for them, and the party that
			-- friend goes home to.
			local code = nil
			for _, climber in run.climbersList do
				if climber.player.UserId == guest.friend then
					code = Teleport.codeOf(climber.player)
					if not code then
						code = Parties.newCode(function(low, high)
							return math.random(low, high)
						end)
						Teleport.setCode(climber.player, code)
					end
				end
			end
			Links.send(guest.job, "come", { to = id, server = run.server, code = code })
		end
	end
	Guests.publish(run)
end

-- Whether this arrival was agreed to; its place becomes a real one.
function Guests.arrived(run, player: Player): boolean
	local guest = guestsOf(run)[player.UserId]
	if not guest or guest.state == "asking" then
		return false
	end
	run.guests[player.UserId] = nil
	return true
end

-- The climb ended: nobody waits for it any more.
function Guests.over(run)
	for id, guest in guestsOf(run) do
		if guest.state ~= "coming" then
			reply(guest, id, false, "Their climb is over.")
		end
	end
	run.guests = {}
	Guests.publish(run)
end

return Guests

--!nonstrict
-- Parties and friends in the Hearth (rules in Shared/Parties).
--
--   A party forms from an invite (to anyone in this Hearth, or to a Roblox
--   friend in another one), a Roblox invite that carries the party's code,
--   the Quick Join board, or a Roblox party arriving together.
--   The leader picks the climb and starts it from anywhere in the Hearth;
--   with company, a ready check runs first.
--   A friend's climb can be joined on its next floor if its party agrees
--   (the climb's side is Run/Guests).
--   A party too small for a raid, or a player alone, can look for a group
--   (RaidFinder).
--
-- Every ask is checked here; a client only says what it wants.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SocialService = game:GetService("SocialService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Climbs = require(Shared.Climbs)
local Config = require(Shared.Config)
local Heat = require(Shared.Heat)
local Net = require(Shared.Net)
local Parties = require(Shared.Parties)
local Raids = require(Shared.Raids)

local Friends = require(script.Parent.Friends)
local Links = require(script.Parent.Links)
local Prompts = require(script.Parent.Prompts)
local RaidFinder = require(script.Parent.RaidFinder)
local Teleport = require(script.Parent.Teleport)

local Social = {}

local event = Net.event("Social")
local notify = Net.event("Notify")

local WARM = Color3.fromHex("f1cc8a")
local GOOD = Color3.fromHex("b7ddc0")
local BAD = Color3.fromHex("e0a18b")

local book = Parties.book()
local launching: { [string]: boolean } = {} -- parties on their way into a climb
local listed: { [string]: boolean } = {} -- parties on the Quick Join board
local quiet: { [string]: number } = {} -- "from>to": no more invites until then
local waiting = {} -- [player] = { friend, job, state = "asking" | "waiting" }

type Launch = (players: { Player }, mode: string, heat: number, found: RaidFinder.Found?) -> boolean
local launcher: Launch? = nil
local raidWing: ((players: { Player }, difficulty: string) -> number)? = nil
local studioGuest: ((Player) -> ())? = nil

local function tell(player: Player, title: string, line: string?, color: Color3?)
	notify:FireClient(player, { title = title, line = line or "", color = color or WARM, kind = "small" })
end

local function levelOf(player: Player): number
	return player:GetAttribute("Level") or 1
end

local function playersOf(party: Parties.Party): { Player }
	local out = {}
	for _, id in party.members do
		local player = Players:GetPlayerByUserId(id)
		if player then
			table.insert(out, player)
		end
	end
	return out
end

local function newCode(): string
	local code
	repeat
		code = Parties.newCode(function(low, high)
			return math.random(low, high)
		end)
	until not book.parties[code]
	return code
end

-- The heat a party would climb at, and the highest its members allow.
local function heatOf(party: Parties.Party): (number, number)
	local unlocked = {}
	for _, player in playersOf(party) do
		table.insert(unlocked, if levelOf(player) >= Heat.LEVEL then player:GetAttribute("HeatUnlocked") or 0 else 0)
	end
	local leader = Players:GetPlayerByUserId(party.leader)
	local choice = leader and leader:GetAttribute("HeatChoice") or 0
	return Parties.heat(party.mode, choice, unlocked), Parties.heat("climb", Heat.MAX, unlocked)
end

local function blockedFor(party: Parties.Party): string?
	local levels = {}
	for _, player in playersOf(party) do
		if player:GetAttribute("InRun") then
			return `{player.DisplayName} is still climbing.`
		end
		table.insert(levels, levelOf(player))
	end
	return Parties.blocked(party.mode, levels, Config.STUDIO_SOLO_RAID and RunService:IsStudio())
end

local function climbLine(mode: string, heat: number): string
	return Climbs.mode(mode).name .. (if heat > 0 then ` · heat {heat}` else "")
end

-- Telling the players -----------------------------------------------------------

local function sendParty(player: Player, party: Parties.Party)
	-- Friendships may need asking; the party is read after, so a slow answer
	-- never sends an old picture.
	local friends = Friends.count(player, playersOf(party))
	if not player.Parent or Parties.of(book, player.UserId) ~= party then
		return
	end
	local members, levels = {}, {}
	for _, member in playersOf(party) do
		table.insert(members, {
			id = member.UserId,
			name = member.DisplayName,
			level = levelOf(member),
			ready = party.ready[member.UserId] == true,
		})
		if member ~= player then
			table.insert(levels, levelOf(member))
		end
	end
	local heat, heatMax = heatOf(party)
	event:FireClient(player, {
		op = "party",
		party = {
			code = party.code,
			leader = party.leader,
			members = members,
			mode = party.mode,
			open = party.open,
			checking = party.deadline ~= nil,
			heat = heat,
			heatMax = heatMax,
			blocked = blockedFor(party),
			friends = friends,
			mentor = Parties.mentor(levelOf(player), levels),
		},
	})
end

local function sync(player: Player)
	if player:GetAttribute("InRun") then
		return -- the climb keeps it
	end
	local party = Parties.of(book, player.UserId)
	Links.setPresence(player.UserId, {
		job = game.JobId,
		vip = Teleport.here().vip,
		where = "hearth",
		mode = if party then party.mode else "climb",
		floor = 0,
		last = 0,
		count = if party then #party.members else 1,
	})
end

local function unlist(code: string)
	if listed[code] then
		listed[code] = nil
		Links.setOpen(code, nil)
	end
end

local function list(party: Parties.Party)
	if launching[party.code] or not party.open or Teleport.isPrivateHearth() or #party.members >= Config.MAX_PARTY then
		unlist(party.code)
		return
	end
	local leader = Players:GetPlayerByUserId(party.leader)
	if not leader then
		return
	end
	listed[party.code] = true
	Links.setOpen(party.code, {
		code = party.code,
		job = game.JobId,
		leader = leader.DisplayName,
		level = levelOf(leader),
		mode = party.mode,
		heat = (heatOf(party)),
		count = #party.members,
	})
end

-- Looking for a raid group -------------------------------------------------------

-- Shows a party whether the Raid Finder looks for it.
local function sendFinder(player: Player, looking: RaidFinder.Looking?)
	event:FireClient(player, {
		op = "finder",
		difficulty = looking and looking.difficulty,
		since = looking and looking.since,
		waiting = looking and looking.waiting,
	})
end

local function showFinder(code: string)
	local party = book.parties[code]
	for _, player in if party then playersOf(party) else {} do
		sendFinder(player, RaidFinder.of(code))
	end
end

local function stopLooking(party: Parties.Party)
	if RaidFinder.of(party.code) then
		RaidFinder.stop(party.code)
		showFinder(party.code)
	end
end

-- Why the Raid Finder can't take this party to a difficulty, or nil.
local function cantSeek(party: Parties.Party, difficulty: Raids.Difficulty): string?
	local levels = {}
	for _, player in playersOf(party) do
		if player:GetAttribute("InRun") or player:GetAttribute("Launching") then
			return `{player.DisplayName} is on the way into a climb.`
		end
		table.insert(levels, levelOf(player))
	end
	return Parties.blocked(difficulty.mode, levels, true)
end

local function seek(party: Parties.Party, difficulty: Raids.Difficulty)
	local players = playersOf(party)
	-- Records may still be loading; whoever is here afterwards counts.
	local need = if raidWing then raidWing(players, difficulty.id) else 1
	if book.parties[party.code] ~= party or #party.members == 0 or #party.members >= Config.MAX_PARTY or launching[party.code] then
		return
	end
	RaidFinder.seek(party.code, difficulty.id, table.clone(party.members), need)
	showFinder(party.code)
end

-- The party changed while it was looking: it looks on as it now is, or
-- stops.
local function lookAgain(party: Parties.Party)
	local looking = RaidFinder.of(party.code)
	if not looking then
		return
	end
	local difficulty = Raids.byId[looking.difficulty]
	if #party.members == 0 or #party.members >= Config.MAX_PARTY or cantSeek(party, difficulty) then
		stopLooking(party)
	else
		task.spawn(seek, party, difficulty)
	end
end

local function readyKey(party: Parties.Party): string
	return `ready:{party.code}`
end

-- After any change to a party: everyone in it sees it, and the board and
-- the climb tickets follow.
local function changed(party: Parties.Party)
	lookAgain(party)
	if #party.members == 0 then
		unlist(party.code)
		if not launching[party.code] then
			Links.setHome(party.code, nil)
		end
		return
	end
	if launching[party.code] then
		return
	end
	for _, player in playersOf(party) do
		player:SetAttribute("PartySize", #party.members)
		-- Alone is not a party worth keeping through a climb.
		Teleport.setCode(player, if #party.members > 1 then party.code else nil)
		if not party.deadline then
			Prompts.clear(player, readyKey(party))
		end
		task.spawn(sendParty, player, party)
	end
	list(party)
end

local function toAll(party: Parties.Party, title: string, line: string?, color: Color3?, except: Player?)
	for _, player in playersOf(party) do
		if player ~= except then
			tell(player, title, line, color)
		end
	end
end

-- Joining and leaving ------------------------------------------------------------------

local function leave(player: Player)
	local party = Parties.leave(book, player.UserId)
	Teleport.setCode(player, nil)
	player:SetAttribute("PartySize", nil)
	if player.Parent then
		event:FireClient(player, { op = "party" })
		sendFinder(player, nil)
	end
	if party then
		Prompts.clear(player, readyKey(party))
		if not launching[party.code] then
			toAll(party, `{player.DisplayName} left the party`, "")
		end
		changed(party)
	end
end

local function partyFor(player: Player): Parties.Party
	local party = Parties.of(book, player.UserId)
	if not party then
		party = Parties.create(book, player.UserId, newCode())
		Links.setHome(party.code, { job = game.JobId, vip = Teleport.here().vip })
		changed(party)
		sync(player)
	end
	return party
end

-- Into a party that is in this Hearth. `enter` is Parties.join or, for
-- climbers coming home, Parties.arrive.
local function enter(player: Player, code: string, how): boolean
	local before = Parties.of(book, player.UserId)
	if before and before.code == code then
		return true
	end
	if launching[code] then
		tell(player, "They just left to climb", "Ask to join them from the Friends screen.")
		return false
	end
	local party, why = how(book, player.UserId, code)
	if not party then
		tell(player, "Could not join", why, BAD)
		return false
	end
	if before then
		changed(before)
	end
	if #party.members == 1 then
		Links.setHome(code, { job = game.JobId, vip = Teleport.here().vip })
	else
		toAll(party, `{player.DisplayName} joined the party`, "", GOOD, player)
	end
	changed(party)
	for _, member in playersOf(party) do
		sync(member)
	end
	return true
end

-- Invites -----------------------------------------------------------------------------

local function inviteKey(from: number, to: number): string
	return `{from}>{to}`
end

local function invite(player: Player, id: number)
	if id == player.UserId then
		return
	end
	local key = inviteKey(player.UserId, id)
	if (quiet[key] or 0) > os.clock() then
		tell(player, "Give them a moment", "You invited them just now.")
		return
	end
	local party = partyFor(player)
	if #party.members >= Config.MAX_PARTY then
		tell(player, "Your party is full", "Four climb together at most.", BAD)
		return
	end
	if table.find(party.members, id) then
		return
	end
	quiet[key] = os.clock() + 10
	if party.leader == player.UserId then
		Parties.invited(party, id)
	end
	local code = party.code
	local target = Players:GetPlayerByUserId(id)
	if target then
		if target:GetAttribute("InRun") then
			tell(player, `{target.DisplayName} is climbing`, "Ask to join them, or wait until they are back.")
			return
		end
		Prompts.ask(target, {
			key = `invite:{code}`,
			title = `{player.DisplayName} invites you to climb`,
			line = `{climbLine(party.mode, (heatOf(party)))} · {#party.members} of {Config.MAX_PARTY}`,
			yes = "Join",
			no = "Not now",
			seconds = Parties.INVITE_SECONDS,
		}, function(answer)
			if answer then
				enter(target, code, Parties.join)
			elseif answer == false then
				quiet[key] = os.clock() + 60
				tell(player, `{target.DisplayName} can't join right now`, "")
			end
		end)
		tell(player, `Invited {target.DisplayName}`, "", GOOD)
		return
	end
	-- Beyond this Hearth only friends can be reached.
	if not Friends.are(player, id) then
		return
	end
	local where = Links.presenceOf(id)
	if not where then
		tell(player, "They are not in Emberkeep", "Send them a Roblox invite instead.")
	elseif where.where == "climb" then
		tell(player, "They are climbing", "Ask to join them on their next floor.")
	else
		Links.send(where.job, "invite", {
			to = id,
			from = player.UserId,
			name = player.DisplayName,
			code = code,
			vip = Teleport.here().vip,
			line = `{climbLine(party.mode, (heatOf(party)))} · {#party.members} of {Config.MAX_PARTY}`,
		})
		tell(player, "Invite sent", "They will come here if they accept.", GOOD)
	end
end

-- An invite from another Hearth: saying yes travels there.
Links.on("invite", function(message)
	local player = Players:GetPlayerByUserId(message.to)
	local code = Parties.cleanCode(message.code)
	if not player or not code or player:GetAttribute("InRun") then
		return
	end
	Prompts.ask(player, {
		key = `invite:{code}`,
		title = `{message.name} invites you to climb`,
		line = `{message.line} · in another Hearth`,
		yes = "Go",
		no = "Not now",
		seconds = Parties.INVITE_SECONDS,
	}, function(answer)
		if answer then
			Teleport.toHearth(player, message.job, message.vip or "", { kind = "party", code = code, open = false })
		elseif answer == false then
			Links.send(message.job, "declined", { to = message.from, by = message.to, name = player.DisplayName })
		end
	end)
end)

Links.on("declined", function(message)
	local player = Players:GetPlayerByUserId(message.to)
	if player and type(message.by) == "number" then
		quiet[inviteKey(player.UserId, message.by)] = os.clock() + 60
		tell(player, `{message.name} can't join right now`, "")
	end
end)

-- Starting a climb -----------------------------------------------------------------------

-- `found`: the raid group the party goes with.
local function launch(party: Parties.Party, found: RaidFinder.Found?)
	local why = if found then nil else blockedFor(party)
	Parties.endCheck(party)
	if why or launching[party.code] or not launcher then
		changed(party)
		if why then
			toAll(party, "The climb can't start", why, BAD)
		end
		return
	end
	local heat = heatOf(party)
	local players = playersOf(party)
	for _, player in players do
		Prompts.clear(player, readyKey(party))
	end
	changed(party) -- every ticket carries the code before the party leaves
	launching[party.code] = true
	stopLooking(party)
	unlist(party.code)
	-- Whoever comes back first opens the party again and says where.
	Links.setHome(party.code, nil)
	local ok = launcher(players, party.mode, heat, found)
	-- Still here a while later: the teleport failed, or this is Studio.
	task.delay(if ok then 15 else 0, function()
		launching[party.code] = nil
		if #party.members > 0 and book.parties[party.code] == party then
			Links.setHome(party.code, { job = game.JobId, vip = Teleport.here().vip })
			changed(party)
		end
	end)
end

local function start(player: Player)
	local party = Parties.of(book, player.UserId)
	if not party or party.leader ~= player.UserId or party.deadline or launching[party.code] then
		return
	end
	local why = blockedFor(party)
	if why then
		tell(player, "The climb can't start", why, BAD)
		return
	end
	if #party.members == 1 then
		launch(party)
		return
	end
	Parties.startCheck(party, os.clock())
	local deadline = party.deadline
	for _, member in playersOf(party) do
		if member ~= player then
			Prompts.ask(member, {
				key = readyKey(party),
				title = `{player.DisplayName} is ready to climb`,
				line = climbLine(party.mode, (heatOf(party))),
				yes = "Ready",
				no = "Wait",
				seconds = Parties.READY_SECONDS,
			}, function(answer)
				if answer == nil or party.deadline ~= deadline then
					return
				end
				if answer then
					Parties.setReady(party, member.UserId, true)
					if Parties.allReady(party) then
						launch(party)
						return
					end
				else
					Parties.endCheck(party)
					toAll(party, `{member.DisplayName} needs a moment`, "", nil, member)
				end
				changed(party)
			end)
		end
	end
	changed(party)
	task.delay(Parties.READY_SECONDS, function()
		if party.deadline ~= deadline then
			return
		end
		local late = {}
		for _, member in playersOf(party) do
			if not party.ready[member.UserId] then
				table.insert(late, member.DisplayName)
			end
		end
		Parties.endCheck(party)
		toAll(party, "Not everyone was ready", `Still waiting for {table.concat(late, " and ")}.`)
		changed(party)
	end)
end

-- Friends' places ----------------------------------------------------------------------------

local MOST_FRIENDS = 40

local function sendFriends(player: Player, ids: { any })
	local rows = {}
	local pending = 0
	local seen = {}
	for i, id in ids do
		if i > MOST_FRIENDS then
			break
		end
		if type(id) ~= "number" or id ~= id or seen[id] then
			continue
		end
		seen[id] = true
		pending += 1
		task.spawn(function()
			local where = if Friends.are(player, id) then Links.presenceOf(id) else nil
			if where then
				local ok, why = true, nil
				if where.where == "climb" then
					ok, why =
						Parties.canAsk({ mode = where.mode, floor = where.floor, last = where.last, count = where.count }, levelOf(player))
				end
				table.insert(rows, {
					id = id,
					where = where.where,
					here = where.job == game.JobId,
					private = where.vip ~= "",
					mode = where.mode,
					floor = where.floor,
					last = where.last,
					count = where.count,
					ok = ok,
					why = why,
				})
			end
			pending -= 1
		end)
	end
	local deadline = os.clock() + 6
	while pending > 0 and os.clock() < deadline do
		task.wait(0.1)
	end
	if player.Parent then
		event:FireClient(player, { op = "friends", rows = rows })
	end
end

-- To a friend's Hearth.
local function visit(player: Player, id: number)
	if not Friends.are(player, id) then
		return
	end
	local where = Links.presenceOf(id)
	if not where or where.where ~= "hearth" then
		tell(player, "They have moved on", "Refresh the list to see where they are.")
	elseif where.job == game.JobId then
		tell(player, "They are right here", "Look around the bonfire.")
	else
		Teleport.toHearth(player, where.job, where.vip, { kind = "visit", friend = id, open = false })
	end
end

local function sendWaiting(player: Player)
	local w = waiting[player]
	event:FireClient(player, { op = "waiting", friend = w and w.friend, state = w and w.state })
end

local function stopWaiting(player: Player, say: boolean)
	local w = waiting[player]
	waiting[player] = nil
	if w then
		if say then
			Links.send(w.job, "unask", { from = player.UserId })
		end
		if player.Parent then
			sendWaiting(player)
		end
	end
end

-- Into a friend's climb, on its next floor.
local function askToJoin(player: Player, id: number)
	if waiting[player] or player:GetAttribute("InRun") then
		return
	end
	if not Friends.are(player, id) then
		return
	end
	local where = Links.presenceOf(id)
	if not where or where.where ~= "climb" then
		tell(player, "They are not climbing any more", "Refresh the list to see where they are.")
		return
	end
	local ok, why = Parties.canAsk({ mode = where.mode, floor = where.floor, last = where.last, count = where.count }, levelOf(player))
	if not ok then
		tell(player, "You can't join this climb", why, BAD)
		return
	end
	local w = { friend = id, job = where.job, state = "asking" }
	waiting[player] = w
	Links.send(where.job, "ask", { from = player.UserId, name = player.DisplayName, friend = id })
	tell(player, "Asked to join", "They have a moment to answer.", GOOD)
	sendWaiting(player)
	task.delay(40, function()
		if waiting[player] == w and w.state == "asking" then
			stopWaiting(player, true)
			tell(player, "No answer", "They may be in the middle of a fight. Try again later.")
		end
	end)
end

Links.on("answer", function(message)
	local player = Players:GetPlayerByUserId(message.to)
	local w = player and waiting[player]
	if not player or not w or w.job ~= message.job then
		return
	end
	notify:FireClient(player, {
		title = if message.ok then "They said yes" else "Not this time",
		line = message.line or "",
		color = if message.ok then GOOD else WARM,
		kind = "banner",
	})
	if message.ok then
		w.state = "waiting"
		sendWaiting(player)
	else
		stopWaiting(player, false)
	end
end)

Links.on("come", function(message)
	local player = Players:GetPlayerByUserId(message.to)
	local w = player and waiting[player]
	if not player or not w or w.job ~= message.job or player:GetAttribute("InRun") or player:GetAttribute("Launching") then
		Links.send(message.job, "unask", { from = message.to })
		return
	end
	stopWaiting(player, false)
	tell(player, "They reached the next floor", "Joining them now.", GOOD)
	if studioGuest then
		studioGuest(player)
	else
		Teleport.toClimb(player, message.server, Parties.cleanCode(message.code))
	end
end)

-- Quick Join -------------------------------------------------------------------------------------

local function quickJoin(player: Player, code: string)
	local party = book.parties[code]
	if party then
		if party.open then
			enter(player, code, Parties.join)
		else
			tell(player, "That party has closed", "Pick another from the board.")
		end
		return
	end
	for _, row in Links.openParties() do
		if row.code == code and row.job ~= game.JobId then
			Teleport.toHearth(player, row.job, "", { kind = "party", code = code, open = true })
			return
		end
	end
	tell(player, "That party has gone", "Pick another from the board.")
end

-- Arriving -------------------------------------------------------------------------------------------

-- "Your party is in another Hearth": offered, never forced.
local function offerMove(player: Player, title: string, job: string, vip: string, data: Teleport.Arrival)
	Prompts.ask(player, {
		key = "move",
		title = title,
		line = "Go to their Hearth?",
		yes = "Go",
		no = "Stay here",
		seconds = 30,
	}, function(answer)
		if answer then
			Teleport.toHearth(player, job, vip, data)
		end
	end)
end

-- Players in one Roblox party become one Emberkeep party.
local function gatherRobloxParty(player: Player)
	local ok, id = pcall(function()
		return (player :: any).PartyId
	end)
	if not ok or type(id) ~= "string" or id == "" then
		return
	end
	local found, mates = pcall(function()
		return (SocialService :: any):GetPlayersByPartyId(id)
	end)
	if found and type(mates) == "table" then
		for _, mate in mates do
			if mate ~= player and not mate:GetAttribute("InRun") then
				if Parties.of(book, player.UserId) == nil then
					enter(player, partyFor(mate).code, Parties.join)
				end
				return
			end
		end
	end
	-- None of them here: perhaps in another Hearth. Only one side is asked
	-- (the greater JobId), so two friends never swap places.
	local asked, everyone = pcall(function()
		return (SocialService :: any):GetPartyAsync(id)
	end)
	if asked and type(everyone) == "table" then
		for _, mate in everyone do
			if
				mate.UserId ~= player.UserId
				and mate.PlaceId == game.PlaceId
				and type(mate.JobId) == "string"
				and mate.JobId ~= ""
				and mate.JobId < game.JobId
				and (mate.PrivateServerId or "") == ""
			then
				offerMove(
					player,
					"Your Roblox party is in another Hearth",
					mate.JobId,
					"",
					{ kind = "visit", friend = mate.UserId, open = false }
				)
				return
			end
		end
	end
end

-- A Roblox invite's code. It can arrive a few seconds after the player.
local function launchCode(player: Player): string?
	for _ = 1, 8 do
		local ok, data = pcall(function()
			return player:GetJoinData()
		end)
		local sent = if ok and type(data) == "table" then (data :: any).LaunchData else nil
		if type(sent) == "string" and sent ~= "" then
			return Parties.fromLaunchData(sent)
		end
		task.wait(0.6)
		if not player.Parent then
			return nil
		end
	end
	return nil
end

local function goToParty(player: Player, code: string)
	if book.parties[code] then
		enter(player, code, Parties.join)
		return
	end
	local home = Links.homeOf(code)
	if home and home.job ~= game.JobId then
		Teleport.toHearth(player, home.job, home.vip, { kind = "party", code = code, open = false })
	else
		tell(player, "That party has gone", "They may be climbing. Look for them under Friends.")
	end
end

local function arrive(player: Player)
	sync(player)
	local arrival = Teleport.arrivalOf(player)
	if arrival and arrival.kind == "home" and arrival.code then
		local code = arrival.code
		local home = Links.homeOf(code)
		if home and home.job ~= game.JobId and not book.parties[code] then
			offerMove(player, "Your party is in another Hearth", home.job, home.vip, { kind = "party", code = code, open = false })
		elseif player.Parent then
			enter(player, code, Parties.arrive)
		end
	elseif arrival and arrival.kind == "party" and arrival.code then
		if arrival.open then
			quickJoin(player, arrival.code)
		elseif book.parties[arrival.code] then
			enter(player, arrival.code, Parties.join)
		else
			tell(player, "That party has gone", "They may have started climbing.")
		end
	elseif not arrival and Teleport.ticketOf(player) == nil then
		task.spawn(function()
			local code = launchCode(player)
			if code then
				goToParty(player, code)
			end
		end)
	end
	gatherRobloxParty(player)
	pcall(function()
		player:GetPropertyChangedSignal("PartyId"):Connect(function()
			gatherRobloxParty(player)
		end)
	end)
	-- Someone came to see a friend: the friend can take them in with a tap.
	local friend = arrival and arrival.kind == "visit" and arrival.friend and Players:GetPlayerByUserId(arrival.friend)
	if friend and not friend:GetAttribute("InRun") and player.Parent then
		local party = Parties.of(book, friend.UserId)
		if party and table.find(party.members, player.UserId) then
			return
		end
		Prompts.ask(friend, {
			key = `visit:{player.UserId}`,
			title = `{player.DisplayName} came to find you`,
			line = "Climb together?",
			yes = "Party up",
			no = "Later",
			seconds = Parties.INVITE_SECONDS,
		}, function(answer)
			if answer and player.Parent and friend.Parent then
				enter(player, partyFor(friend).code, Parties.join)
			end
		end)
	end
end

-- The remote ---------------------------------------------------------------------------------------------

local lastAsk: { [Player]: { [string]: number } } = {}
local lastList: { [Player]: number } = {}

local function idOf(message): number?
	local id = message.id
	return if type(id) == "number" and id == id then id else nil
end

local ops: { [string]: (Player, any) -> () } = {
	make = function(player)
		partyFor(player)
	end,
	leave = leave,
	invite = function(player, message)
		local id = idOf(message)
		if id then
			invite(player, id)
		end
	end,
	remove = function(player, message)
		local id = idOf(message)
		local party = Parties.of(book, player.UserId)
		if id and party and Parties.remove(book, player.UserId, id) then
			local gone = Players:GetPlayerByUserId(id)
			if gone then
				Teleport.setCode(gone, nil)
				gone:SetAttribute("PartySize", nil)
				Prompts.clear(gone, readyKey(party))
				event:FireClient(gone, { op = "party" })
				sendFinder(gone, nil)
				tell(gone, "You left the party", "Its leader wanted a different party this time.")
			end
			changed(party)
		end
	end,
	lead = function(player, message)
		local id = idOf(message)
		local party = Parties.of(book, player.UserId)
		if id and party and Parties.promote(book, player.UserId, id) then
			local leader = Players:GetPlayerByUserId(id)
			if leader then
				toAll(party, `{leader.DisplayName} leads the party now`, "")
			end
			changed(party)
		end
	end,
	mode = function(player, message)
		local party = Parties.of(book, player.UserId)
		if party and type(message.mode) == "string" and Parties.setMode(book, player.UserId, message.mode) then
			changed(party)
		end
	end,
	open = function(player, message)
		local party = partyFor(player)
		if Teleport.isPrivateHearth() then
			tell(player, "This is a Private Hearth", "Its parties stay off the Quick Join board.")
		elseif Parties.setOpen(book, player.UserId, message.open == true) then
			changed(party)
		end
	end,
	start = start,
	cancel = function(player)
		local party = Parties.of(book, player.UserId)
		if party and party.leader == player.UserId and party.deadline then
			Parties.endCheck(party)
			changed(party)
		end
	end,
	seek = function(player, message)
		local difficulty = Raids.byId[tostring(message.difficulty)]
		if not difficulty then
			return
		end
		local party = partyFor(player)
		if party.leader ~= player.UserId then
			tell(player, "Only the party's leader looks for a group", "")
		elseif #party.members >= Config.MAX_PARTY then
			tell(player, "Your party is full", "Four is a whole raid. Start it from the party.")
		else
			local why = cantSeek(party, difficulty)
			if why then
				tell(player, "Not yet", why, BAD)
			else
				Parties.endCheck(party)
				seek(party, difficulty)
			end
		end
	end,
	unseek = function(player)
		local party = Parties.of(book, player.UserId)
		if party and party.leader == player.UserId then
			stopLooking(party)
		end
	end,
	friends = function(player, message)
		if type(message.ids) ~= "table" or os.clock() - (lastList[player] or 0) < 5 then
			return
		end
		lastList[player] = os.clock()
		sendFriends(player, message.ids)
	end,
	visit = function(player, message)
		local id = idOf(message)
		if id then
			visit(player, id)
		end
	end,
	ask = function(player, message)
		local id = idOf(message)
		if id then
			askToJoin(player, id)
		end
	end,
	unask = function(player)
		stopWaiting(player, true)
	end,
	board = function(player)
		event:FireClient(player, { op = "board", rows = Links.openParties() })
	end,
	quick = function(player, message)
		local code = Parties.cleanCode(message.code)
		if code then
			quickJoin(player, code)
		end
	end,
}

-- `addGuest` brings a friend into a climb in this same server (Studio);
-- `wingFor` says which wing of a raid these players still need.
function Social.start(launchClimb: Launch, addGuest: ((Player) -> ())?, wingFor: ((players: { Player }, difficulty: string) -> number)?)
	launcher = launchClimb
	studioGuest = addGuest
	raidWing = wingFor
	RaidFinder.start(function(code, difficulty, group)
		local party = book.parties[code]
		if not party or launching[code] then
			return
		end
		party.mode = Raids.byId[difficulty].mode
		for _, player in playersOf(party) do
			sendFinder(player, nil)
			notify:FireClient(player, {
				title = "Your raid group is ready",
				line = `{#group.members} climbers, on the way to {Raids.NAME}.`,
				color = Raids.byId[difficulty].color,
				kind = "banner",
			})
		end
		launch(party, group)
	end, showFinder)
	ReplicatedStorage:WaitForChild("RunState"):SetAttribute("PrivateHearth", Teleport.isPrivateHearth())
	event.OnServerEvent:Connect(function(player, message)
		if type(message) ~= "table" then
			return
		end
		local op = ops[message.op]
		if not op or player:GetAttribute("InRun") then
			return
		end
		local now = os.clock()
		local asked = lastAsk[player] or {}
		lastAsk[player] = asked
		if now - (asked[message.op] or 0) < 0.2 then
			return
		end
		asked[message.op] = now
		op(player, message)
	end)
	local function added(player: Player)
		-- A party shows levels and heat, so it follows them.
		for _, name in { "Level", "HeatChoice", "HeatUnlocked", "InRun", "Launching" } do
			player:GetAttributeChangedSignal(name):Connect(function()
				local party = Parties.of(book, player.UserId)
				if party then
					changed(party)
				end
				if name == "InRun" then
					sync(player)
				end
			end)
		end
		arrive(player)
	end
	Players.PlayerAdded:Connect(added)
	for _, player in Players:GetPlayers() do
		task.spawn(added, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		stopWaiting(player, true)
		leave(player)
		lastAsk[player] = nil
		lastList[player] = nil
		for key, untilTime in quiet do
			if untilTime < os.clock() then
				quiet[key] = nil
			end
		end
	end)
	task.spawn(function()
		while true do
			task.wait(Links.REFRESH_SECONDS)
			for _, player in Players:GetPlayers() do
				sync(player)
			end
			for code, party in book.parties do
				if not launching[code] then
					Links.setHome(code, { job = game.JobId, vip = Teleport.here().vip })
					list(party)
				end
			end
		end
	end)
end

return Social

-- Several game servers at once, run outside Roblox with Lune:
--
--     lune run tests/servers.luau     (from the roblox/ folder)
--
-- Parties, invites between servers and joining a climb in progress only
-- happen across published servers, so Studio cannot show them. This loads
-- the real server modules (Social, Links, Teleport, Prompts, Friends,
-- GuildHall, Run/Guests) once per pretend server. Only Roblox's own services are
-- stand-ins: teleports really move a player from one server to another,
-- and DataStores, MemoryStore and MessagingService are shared between them.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local task = require("@lune/task")

local PLACE = 1

-- What every server shares ---------------------------------------------------------

local servers: { [string]: any } = {} -- by JobId
local reserved: { [string]: any } = {} -- by reserved id
local stores: { [string]: { [string]: any } } = {}
local topics: { [string]: { (any) -> () } } = {}
local friendships: { [string]: boolean } = {}
local guids = 0
local saved: { [string]: { [string]: any } } = {} -- DataStores by name
local readDelay = 0 -- seconds between a read and its answer
local storesDown: string? = nil -- "all", or the start of the keys that fail to write

local function befriend(a: number, b: number)
	friendships[`{a}:{b}`] = true
	friendships[`{b}:{a}`] = true
end

local function signal()
	local listeners = {}
	return {
		Connect = function(_, fn)
			table.insert(listeners, fn)
			return { Disconnect = function() end }
		end,
		fire = function(...)
			for _, fn in listeners do
				task.spawn(fn, ...)
			end
		end,
	}
end

local function store(name: string)
	stores[name] = stores[name] or {}
	local data = stores[name]
	return {
		SetAsync = function(_, key, value)
			data[key] = value
		end,
		GetAsync = function(_, key)
			return data[key]
		end,
		RemoveAsync = function(_, key)
			data[key] = nil
		end,
		GetRangeAsync = function()
			local out = {}
			for key, value in data do
				table.insert(out, { key = key, value = value })
			end
			return out
		end,
	}
end

-- What a DataStore gives back is always a copy.
local function copy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in value do
		assert(type(k) == "string" or #value > 0, `a DataStore keeps string keys, not {tostring(k)}`)
		out[k] = copy(v)
	end
	return out
end

local function dataStore(name: string)
	saved[name] = saved[name] or {}
	local data = saved[name]
	local function reach(key, writing)
		assert(#key <= 50, "a DataStore key is 50 bytes at most")
		if storesDown == "all" or (writing and storesDown and string.sub(key, 1, #storesDown) == storesDown) then
			error("502: the service is down")
		end
	end
	return {
		GetAsync = function(_, key)
			reach(key)
			local value = copy(data[key])
			task.wait(readDelay)
			return value
		end,
		UpdateAsync = function(_, key, fn)
			reach(key, true)
			task.wait()
			local value = fn(copy(data[key]))
			if value ~= nil then
				data[key] = copy(value)
			end
			return copy(value)
		end,
		RemoveAsync = function(_, key)
			reach(key)
			data[key] = nil
		end,
		GetSortedAsync = function(_, ascending, limit)
			reach("")
			local rows = {}
			for key, value in data do
				table.insert(rows, { key = key, value = value })
			end
			table.sort(rows, function(a, b)
				return if ascending then a.value < b.value else a.value > b.value
			end)
			return {
				GetCurrentPage = function()
					return table.move(rows, 1, math.min(limit, #rows), 1, {})
				end,
			}
		end,
	}
end

-- One player on one server.
local function newPlayer(id: number, name: string, joinData: any, attributes: any)
	local changedSignals = {}
	local player = {
		UserId = id,
		Name = name,
		DisplayName = name,
		Parent = true :: any,
		PartyId = "",
		attributes = attributes or { Level = 1, HeatUnlocked = 0 },
		got = {}, -- every message sent to this client
	}
	function player.GetAttribute(_, key)
		return player.attributes[key]
	end
	function player.SetAttribute(_, key, value)
		if player.attributes[key] ~= value then
			player.attributes[key] = value
			if changedSignals[key] then
				changedSignals[key].fire()
			end
		end
	end
	function player.GetAttributeChangedSignal(_, key)
		changedSignals[key] = changedSignals[key] or signal()
		return changedSignals[key]
	end
	function player.GetPropertyChangedSignal()
		return signal()
	end
	function player.GetJoinData()
		return joinData
	end
	function player.IsFriendsWithAsync(_, other)
		return friendships[`{id}:{other}`] == true
	end
	function player.Kick(_, why)
		player.kicked = why
	end
	return player
end

-- One server ---------------------------------------------------------------------------

local function newServer(job: string, privateId: string?, ownerId: number?)
	local server = { job = job, players = {}, events = {}, full = false }
	local added, removing, failed = signal(), signal(), signal()

	local players = { PlayerAdded = added, PlayerRemoving = removing }
	function players.GetPlayers()
		return table.clone(server.players)
	end
	function players.GetPlayerByUserId(_, id)
		for _, p in server.players do
			if p.UserId == id then
				return p
			end
		end
		return nil
	end

	local function event(name)
		if not server.events[name] then
			server.events[name] = {
				OnServerEvent = signal(),
				FireClient = function(_, player, message)
					assert(player.UserId, "FireClient needs a player")
					table.insert(player.got, { event = name, message = message })
				end,
			}
		end
		return server.events[name]
	end

	local runState = { attributes = {}, SetAttribute = function() end }
	local shared = {}
	local services = {
		Players = players,
		RunService = {
			IsStudio = function()
				return false
			end,
			IsServer = function()
				return true
			end,
		},
		HttpService = {
			GenerateGUID = function()
				guids += 1
				return `guid-{guids}`
			end,
		},
		MemoryStoreService = {
			GetHashMap = function(_, name)
				return store(name)
			end,
			GetSortedMap = function(_, name)
				return store(name)
			end,
		},
		MessagingService = {
			PublishAsync = function(_, topic, message)
				for _, fn in topics[topic] or {} do
					task.spawn(fn, { Data = table.clone(message) })
				end
			end,
			SubscribeAsync = function(_, topic, fn)
				topics[topic] = topics[topic] or {}
				table.insert(topics[topic], fn)
			end,
		},
		DataStoreService = {
			GetDataStore = function(_, name)
				return dataStore(name)
			end,
			GetOrderedDataStore = function(_, name)
				return dataStore(name)
			end,
		},
		TextService = {
			FilterStringAsync = function(_, text, from)
				assert(players:GetPlayerByUserId(from), "the author must be on this server")
				return {
					GetNonChatStringForBroadcastAsync = function()
						return (string.gsub(text, "[Dd]arn", "####"))
					end,
				}
			end,
		},
		SocialService = {
			GetPlayersByPartyId = function(_, id)
				local out = {}
				for _, p in server.players do
					if p.PartyId == id then
						table.insert(out, p)
					end
				end
				return out
			end,
			GetPartyAsync = function(_, id)
				local out = {}
				for _, other in servers do
					for _, p in other.players do
						if p.PartyId == id then
							table.insert(out, { UserId = p.UserId, PlaceId = PLACE, JobId = other.job, PrivateServerId = "" })
						end
					end
				end
				return out
			end,
		},
		ReplicatedStorage = {
			WaitForChild = function(_, name)
				return if name == "Shared" then shared else runState
			end,
		},
	}
	local routes = { "ReservedServerId", "VipServerId", "ServerInstanceId", "ForcePublicServer" }
	services.TeleportService = {
		TeleportInitFailed = failed,
		TeleportAsync = function(_, place, group, options)
			assert(place == PLACE, "a teleport stays in this place")
			local set = 0
			for _, name in routes do
				set += if options[name] then 1 else 0
			end
			assert(set <= 1, "Incompatible Parameters: one route per teleport")
			local target
			if options.ReservedServerId then
				target = reserved[options.ReservedServerId]
				if not target then
					target = server.world.climb(options.ReservedServerId)
				end
			elseif options.VipServerId then
				target = reserved[options.VipServerId]
			elseif options.ServerInstanceId then
				target = servers[options.ServerInstanceId]
			else
				target = server.world.public
			end
			group = table.clone(group)
			task.delay(0.01, function()
				for _, player in group do
					if not target or target.full or target.closed then
						failed.fire(player, "GameFull", "full", place, options)
					else
						server.leave(player)
						target.join(newPlayer(player.UserId, player.Name, { TeleportData = options.data }, {
							Level = player.attributes.Level,
							HeatUnlocked = player.attributes.HeatUnlocked,
							HeatChoice = player.attributes.HeatChoice,
						}))
					end
				end
			end)
		end,
	}

	-- Modules, loaded once per server.
	local loaded = {}
	local serverFolder = {}
	local runFolder = { Parent = serverFolder }
	for _, name in { "Social", "Links", "Teleport", "Prompts", "Friends", "GuildHall" } do
		serverFolder[name] = { path = `src/server/{name}.luau`, Parent = serverFolder }
	end
	runFolder.Guests = { path = "src/server/Run/Guests.luau", Parent = runFolder }
	for _, entry in fs.readDir("src/shared") do
		local name = string.match(entry, "^(.+)%.luau$")
		if name then
			shared[name] = { path = `src/shared/{name}.luau`, Parent = shared }
		end
	end
	loaded[shared.Net] = {
		event = function(name)
			return event(name)
		end,
	}
	local function load(module)
		if loaded[module] == nil then
			local chunk = luau.load(fs.readFile(module.path), {
				debugName = `{job}/{module.path}`,
				environment = {
					script = module,
					require = load,
					task = task,
					game = {
						JobId = job,
						PlaceId = PLACE,
						PrivateServerId = privateId or "",
						PrivateServerOwnerId = ownerId or 0,
						BindToClose = function(_, fn)
							server.close = fn
						end,
						GetService = function(_, name)
							return assert(services[name], name)
						end,
					},
					warn = function(...)
						if server.loud ~= false then
							print("warn", job, ...)
						end
					end,
					Instance = {
						new = function()
							return {
								SetTeleportData = function(self, data)
									self.data = data
								end,
							}
						end,
					},
					Color3 = roblox.Color3,
					Vector3 = roblox.Vector3,
					Enum = {
						SortDirection = { Descending = 1 },
						TeleportResult = { GameFull = "GameFull", Unauthorized = "Unauthorized" },
					},
				},
			})
			loaded[module] = chunk()
		end
		return loaded[module]
	end
	server.module = function(name)
		return load(serverFolder[name] or runFolder[name])
	end
	server.shared = function(name)
		return load(shared[name])
	end

	function server.join(player)
		table.insert(server.players, player)
		added.fire(player)
		return player
	end
	function server.leave(player)
		local at = table.find(server.players, player)
		if at then
			table.remove(server.players, at)
		end
		player.Parent = nil
		removing.fire(player)
	end
	-- What a client would send.
	function server.says(player, message, remote)
		event(remote or "Social").OnServerEvent.fire(player, message)
		task.wait(0.03)
	end
	function server.find(id: number)
		return players:GetPlayerByUserId(id)
	end
	servers[job] = server
	if privateId then
		reserved[privateId] = server
	end
	return server
end

-- A world of Hearths, and the climbs they start --------------------------------------------

local function newWorld()
	servers, reserved, stores, topics, friendships, saved, storesDown, readDelay = {}, {}, {}, {}, {}, {}, nil, 0
	local world = { climbs = {}, profiles = {} }
	-- The guild halls of a server, over profiles every server shares.
	local function halls(server)
		local hall = server.module("GuildHall")
		hall.FLUSH_SECONDS, hall.RETRY_SECONDS, hall.ASK_GAP = 0.01, 0.001, 0
		hall.start({
			get = function(player)
				return player.Parent and world.profiles[player.UserId]
			end,
			update = function(player, change)
				if player.Parent then
					change(world.profiles[player.UserId])
				end
			end,
			journey = function(_, data, id)
				data.journey[id] = true
			end,
		})
		server.hall = hall
	end
	-- Someone who can found a guild, joining a server.
	function world.member(server, id: number, name: string)
		world.profiles[id] = world.profiles[id] or { guild = "", guildAsk = "", marks = 0, contractWeek = 0, embers = 3000, journey = {} }
		local player = server.join(newPlayer(id, name, {}, { Level = 12, HeatUnlocked = 0 }))
		task.wait(0.03)
		return player
	end
	function world.hearth(job: string, privateId: string?, ownerId: number?)
		local server = newServer(job, privateId, ownerId)
		server.world = world
		server.module("Links").start()
		server.module("Social").start(function(group, mode, heat)
			return server.module("Teleport").toNewRun(group, 7, { heat = heat, daily = mode == "daily", mode = mode })
		end, nil)
		halls(server)
		if not world.public then
			world.public = server
		end
		return server
	end
	-- A climb server: the real Guests and Teleport around a bare run.
	function world.climb(id: string)
		local server = newServer(`climb-{id}`, id, 0)
		server.world = world
		table.insert(world.climbs, server)
		local Guests, Teleport, Climbs = server.module("Guests"), server.module("Teleport"), server.shared("Climbs")
		server.module("Links").start()
		local run
		Guests.start(function()
			return run
		end)
		server.turnedAway = {}
		local connect = server.join
		function server.join(player)
			connect(player)
			local arrival = Teleport.arrivalOf(player)
			if arrival then
				if Guests.arrived(run, player) then
					Teleport.setCode(player, arrival.code)
					table.insert(run.climbersList, { player = player })
				else
					table.insert(server.turnedAway, player)
				end
			else
				local ticket = Teleport.ticketOf(player)
				Teleport.setCode(player, ticket.codes[tostring(player.UserId)])
				if not run then
					run = {
						mode = Climbs.mode(ticket.mode),
						floorNumber = 1,
						lastFloor = Climbs.mode(ticket.mode).floors,
						climbersList = {},
						phase = "play",
						server = ticket.server,
						home = ticket.home,
						ticket = ticket,
					}
					server.run = run
				end
				table.insert(run.climbersList, { player = player })
			end
			Guests.publish(run)
			return player
		end
		function server.nextFloor()
			run.floorNumber += 1
			Guests.floorBegan(run)
			task.wait(0.06)
		end
		reserved[id] = server
		return server
	end
	return world
end

-- Test helpers --------------------------------------------------------------------------------

local passed, failedTests = 0, 0
local current = ""
local function test(name: string, fn: () -> ())
	current = name
	local ok, err = pcall(fn)
	if ok then
		passed += 1
	else
		failedTests += 1
		print(`FAIL {name}\n     {err}`)
	end
end

local function check(value: any, what: string)
	if not value then
		error(`{current}: {what}`, 2)
	end
end

local function equal(got: any, want: any, what: string)
	if got ~= want then
		error(`{current}: {what}: got {tostring(got)}, want {tostring(want)}`, 2)
	end
end

local function settle()
	task.wait(0.08)
end

-- The last party a client was shown, or nil.
local function partyOf(player): any
	for i = #player.got, 1, -1 do
		local m = player.got[i].message
		if player.got[i].event == "Social" and m.op == "party" then
			return m.party
		end
	end
	return nil
end

-- The key of the last question a client was asked, matching `start`.
local function promptOf(player, start: string): any
	for i = #player.got, 1, -1 do
		local m = player.got[i].message
		if m.op == "prompt" and string.sub(m.prompt.key, 1, #start) == start then
			return m.prompt
		end
	end
	return nil
end

local function answer(server, player, start: string, yes: boolean)
	local prompt = promptOf(player, start)
	check(prompt, `{player.Name} was asked ({start})`)
	server.says(player, { op = "answer", key = prompt.key, yes = yes })
	settle()
end

local function told(player, title: string): boolean
	for _, sent in player.got do
		if sent.event == "Notify" and sent.message.title == title then
			return true
		end
	end
	return false
end

local function sizeOf(player): number
	local party = partyOf(player)
	return if party then #party.members else 0
end

-- A party of two in one Hearth.
local function pair(hearth)
	local a = hearth.join(newPlayer(1, "Ash", {}))
	local b = hearth.join(newPlayer(2, "Bryn", {}))
	settle()
	hearth.says(a, { op = "invite", id = 2 })
	answer(hearth, b, "invite:", true)
	return a, b
end

-- Tests -------------------------------------------------------------------------------------------

test("An invite in the same Hearth makes a party both can see", function()
	local world = newWorld()
	local hearth = world.hearth("h1")
	local a, b = pair(hearth)
	equal(sizeOf(a), 2, "Ash sees two")
	equal(sizeOf(b), 2, "Bryn sees two")
	equal(partyOf(b).leader, 1, "Ash leads")
	hearth.says(b, { op = "leave" })
	settle()
	equal(partyOf(b), nil, "Bryn sees no party after leaving")
	equal(sizeOf(a), 1, "and Ash is alone in it")
end)

test("Saying no is not joining, and is not asked again at once", function()
	local world = newWorld()
	local hearth = world.hearth("h1")
	local a = hearth.join(newPlayer(1, "Ash", {}))
	local b = hearth.join(newPlayer(2, "Bryn", {}))
	settle()
	hearth.says(a, { op = "invite", id = 2 })
	answer(hearth, b, "invite:", false)
	equal(partyOf(b), nil, "no party")
	local before = #b.got
	task.wait(0.2)
	hearth.says(a, { op = "invite", id = 2 })
	equal(#b.got, before, "left alone for a while")
end)

test("The ready check launches everyone in one climb, and only then", function()
	local world = newWorld()
	local hearth = world.hearth("h1")
	local a, b = pair(hearth)
	hearth.says(b, { op = "start" })
	settle()
	equal(#world.climbs, 0, "a member cannot start it")
	hearth.says(a, { op = "start" })
	settle()
	equal(#world.climbs, 0, "waits for Bryn")
	answer(hearth, b, "ready:", true)
	equal(#world.climbs, 1, "one climb")
	equal(#world.climbs[1].players, 2, "with both in it")
	equal(#hearth.players, 0, "and nobody left behind")
end)

test("A member who needs a moment calls the check off", function()
	local world = newWorld()
	local hearth = world.hearth("h1")
	local a, b = pair(hearth)
	hearth.says(a, { op = "start" })
	answer(hearth, b, "ready:", false)
	check(not partyOf(a).checking, "no check runs")
	check(told(a, "Bryn needs a moment"), "and Ash knows why")
	equal(#world.climbs, 0, "nobody climbs")
end)

test("After a climb the party finds itself again, even in another Hearth", function()
	local world = newWorld()
	local hearth = world.hearth("h1")
	local a, b = pair(hearth)
	hearth.says(a, { op = "start" })
	answer(hearth, b, "ready:", true)
	local climb = world.climbs[1]
	-- The empty Hearth shut down while they climbed.
	hearth.closed = true
	hearth.loud = false
	climb.loud = false
	world.public = world.hearth("h2")
	local home = climb.run.home
	climb.module("Teleport").toLobby({ climb.find(1) }, home)
	settle()
	settle()
	local second = world.public
	check(second.find(1), "Ash falls back to a public Hearth")
	world.public = world.hearth("h3") -- Bryn would land somewhere else
	climb.module("Teleport").toLobby({ climb.find(2) }, home)
	settle()
	settle()
	check(second.find(2), "Bryn is sent to the Hearth Ash is in")
	equal(sizeOf(second.find(1)), 2, "one party again")
	equal(sizeOf(second.find(2)), 2, "for both")
end)

test("A friend in another Hearth accepts an invite and lands in the party", function()
	local world = newWorld()
	local one, two = world.hearth("h1"), world.hearth("h2")
	local a = one.join(newPlayer(1, "Ash", {}))
	local c = two.join(newPlayer(3, "Cole", {}))
	settle()
	one.says(a, { op = "invite", id = 3 })
	settle()
	equal(promptOf(c, "invite:"), nil, "a stranger elsewhere is never reached")
	befriend(1, 3)
	local d = one.join(newPlayer(4, "Dara", {}))
	befriend(4, 3)
	settle()
	one.says(d, { op = "invite", id = 3 })
	settle()
	answer(two, c, "invite:", true)
	settle()
	local moved = one.find(3)
	check(moved, "Cole came over")
	equal(sizeOf(moved), 2, "into the party")
	equal(sizeOf(d), 2, "that Dara leads")
end)

test("Joining a friend's climb: asked, agreed, and brought in on the next floor", function()
	local world = newWorld()
	local hearth = world.hearth("h1")
	befriend(1, 3)
	local a, b = pair(hearth)
	local c = hearth.join(newPlayer(3, "Cole", {}))
	local e = hearth.join(newPlayer(5, "Eve", {}))
	hearth.says(a, { op = "start" })
	answer(hearth, b, "ready:", true)
	local climb = world.climbs[1]
	hearth.says(c, { op = "friends", ids = { 1, 2 } })
	settle()
	task.wait(0.1)
	local rows
	for _, sent in c.got do
		if sent.message.op == "friends" then
			rows = sent.message.rows
		end
	end
	equal(#rows, 1, "Cole sees the friend, not the stranger")
	check(rows[1].where == "climb" and rows[1].ok and rows[1].floor == 1, "on floor 1, with room")
	hearth.says(e, { op = "ask", id = 1 })
	settle()
	equal(promptOf(climb.find(1), "guest:"), nil, "a stranger cannot ask")
	hearth.says(c, { op = "ask", id = 1 })
	settle()
	answer(climb, climb.find(1), "guest:", true)
	check(hearth.find(3), "one yes of two waits")
	check(not told(c, "They said yes"), "and Cole is not told yet")
	answer(climb, climb.find(2), "guest:", true)
	check(told(c, "They said yes"), "both said yes")
	check(hearth.find(3), "Cole waits in the Hearth")
	climb.nextFloor()
	settle()
	check(climb.find(3), "and arrives with the next floor")
	equal(#climb.run.climbersList, 3, "as a climber")
	equal(#climb.turnedAway, 0, "expected")
	equal(climb.module("Teleport").codeOf(climb.find(3)), climb.module("Teleport").codeOf(climb.find(1)), "in the same party after")
end)

test("A climb that says no, fills up or ends lets nobody in", function()
	local world = newWorld()
	local hearth = world.hearth("h1")
	befriend(1, 3)
	local a = hearth.join(newPlayer(1, "Ash", {}))
	local c = hearth.join(newPlayer(3, "Cole", {}))
	settle()
	hearth.says(a, { op = "make" })
	hearth.says(a, { op = "start" })
	settle()
	local climb = world.climbs[1]
	check(climb and climb.find(1), "alone, it starts at once")
	hearth.says(c, { op = "ask", id = 1 })
	settle()
	answer(climb, climb.find(1), "guest:", false)
	check(told(c, "Not this time"), "a no is a no")
	climb.nextFloor()
	check(hearth.find(3), "Cole stays")
	task.wait(0.2)
	hearth.says(c, { op = "ask", id = 1 })
	settle()
	answer(climb, climb.find(1), "guest:", true)
	climb.module("Guests").over(climb.run)
	settle()
	climb.nextFloor()
	check(hearth.find(3), "a climb that ended calls nobody")
end)

test("Quick Join: an open party is found from another Hearth, a closed one is not", function()
	local world = newWorld()
	local one, two = world.hearth("h1"), world.hearth("h2")
	local a = one.join(newPlayer(1, "Ash", {}))
	local c = two.join(newPlayer(3, "Cole", {}))
	settle()
	one.says(a, { op = "open", open = true })
	settle()
	two.says(c, { op = "board" })
	local rows = c.got[#c.got].message.rows
	equal(#rows, 1, "it is on the board")
	local code = rows[1].code
	two.says(c, { op = "quick", code = code })
	settle()
	check(one.find(3), "Cole goes there")
	equal(sizeOf(a), 2, "and is in the party")
	task.wait(0.2)
	one.says(a, { op = "open", open = false })
	local d = one.join(newPlayer(4, "Dara", {}))
	settle()
	one.says(d, { op = "quick", code = code })
	equal(sizeOf(d), 0, "closed again, the code alone is not enough")
	equal(next(stores.EmberkeepOpenParties), nil, "and it is off the board")
end)

test("A party that closes while someone is on the way keeps them out", function()
	local world = newWorld()
	local one = world.hearth("h1")
	local a = one.join(newPlayer(1, "Ash", {}))
	settle()
	one.says(a, { op = "make" })
	settle()
	local code = partyOf(a).code
	local c = one.join(newPlayer(3, "Cole", { TeleportData = { kind = "party", code = code, open = true } }))
	settle()
	equal(sizeOf(c), 0, "not in the party")
	check(told(c, "That party has closed"), "and told why")
end)

test("A Roblox invite's code leads to the party, wherever it is", function()
	local world = newWorld()
	local one, two = world.hearth("h1"), world.hearth("h2")
	local a = one.join(newPlayer(1, "Ash", {}))
	settle()
	one.says(a, { op = "make" })
	settle()
	local data = one.shared("Parties").launchData(partyOf(a).code)
	two.join(newPlayer(3, "Cole", { LaunchData = data }))
	settle()
	settle()
	check(one.find(3), "from another Hearth")
	one.join(newPlayer(4, "Dara", { LaunchData = data }))
	settle()
	equal(sizeOf(a), 3, "or straight in")
end)

test("A Private Hearth: parties stay off the board, and climbs return to it", function()
	local world = newWorld()
	world.hearth("h1")
	local private = world.hearth("p1", "vip-1", 99)
	local a = private.join(newPlayer(1, "Ash", {}))
	settle()
	private.says(a, { op = "open", open = true })
	settle()
	equal(next(stores.EmberkeepOpenParties or {}), nil, "not on the board")
	private.says(a, { op = "start" })
	settle()
	local climb = world.climbs[1]
	climb.module("Teleport").toLobby({ climb.find(1) }, climb.run.home)
	settle()
	check(private.find(1), "home again")
end)

test("A Roblox party that arrives together is one party", function()
	local world = newWorld()
	local hearth = world.hearth("h1")
	local a = newPlayer(1, "Ash", {})
	local b = newPlayer(2, "Bryn", {})
	a.PartyId, b.PartyId = "rp", "rp"
	hearth.join(a)
	settle()
	hearth.join(b)
	settle()
	equal(sizeOf(a), 2, "Ash")
	equal(sizeOf(b), 2, "Bryn")
end)

test("Heat and level gates hold for the whole party", function()
	local world = newWorld()
	local hearth = world.hearth("h1")
	local a, b = pair(hearth)
	a.attributes.Level, a.attributes.HeatUnlocked = 20, 6
	b.attributes.Level, b.attributes.HeatUnlocked = 20, 2
	a:SetAttribute("HeatChoice", 6)
	settle()
	equal(partyOf(a).heat, 2, "capped by Bryn's heat")
	b:SetAttribute("Level", 2)
	hearth.says(a, { op = "mode", mode = "daily" })
	settle()
	check(partyOf(a).blocked, "the daily climb is closed to a level 2")
	hearth.says(a, { op = "start" })
	settle()
	equal(#world.climbs, 0, "and does not start")
end)

-- Guilds -------------------------------------------------------------------------------------------

local function guildAsk(server, player, message)
	server.says(player, message, "Guild")
	settle()
end

-- The last answer a client got for a Guild ask.
local function guildGot(player, op: string): any
	for i = #player.got, 1, -1 do
		if player.got[i].event == "Guild" and player.got[i].message.op == op then
			return player.got[i].message
		end
	end
	return nil
end

local function guildSeen(player): any
	local m = guildGot(player, "state")
	return m and m.guild
end

-- The one guild record saved, straight from the store.
local function record(): any
	for key, value in saved.EmberkeepGuilds_v1 or {} do
		if string.sub(key, 1, 2) == "g_" then
			return value
		end
	end
	return nil
end

local function founded(server, player, name: string?, tag: string?)
	guildAsk(server, player, { op = "found", name = name or "Night Lamps", tag = tag or "LAMP" })
	return player.attributes.GuildId
end

test("Founding a guild: paid for once, and its name and tag are taken everywhere", function()
	local world = newWorld()
	local h1, h2 = world.hearth("h1"), world.hearth("h2")
	local ash = world.member(h1, 1, "Ash")
	h1.says(ash, { op = "found", name = "Night Lamps", tag = "lamp" }, "Guild")
	h1.says(ash, { op = "found", name = "Night Lamps", tag = "lamp" }, "Guild")
	settle()
	equal(world.profiles[1].embers, 500, "2,500 Embers, once")
	check(world.profiles[1].guild ~= "" and world.profiles[1].guild == ash.attributes.GuildId, "Ash is in it")
	equal(ash.attributes.GuildTag, "LAMP", "with its tag")
	equal(guildSeen(ash).name, "Night Lamps", "and sees it")
	check(world.profiles[1].journey.guild, "the Journey counts it")
	local bryn = world.member(h2, 2, "Bryn")
	founded(h2, bryn, "NIGHT LAMPS", "NEWS")
	equal(world.profiles[2].guild, "", "the name is taken on another server, whatever its case")
	founded(h2, bryn, "Other Lamps", "LAMP")
	equal(world.profiles[2].guild, "", "so is the tag")
	equal(world.profiles[2].embers, 3000, "and nothing was paid")
	founded(h2, bryn, "Other Lamps", "NEWS")
	check(world.profiles[2].guild ~= "", "a name turned down for its tag is free again")
end)

test("Founding needs the level, the Embers and a fit name", function()
	local world = newWorld()
	local h1 = world.hearth("h1")
	local ash = world.member(h1, 1, "Ash")
	ash.attributes.Level = 9
	founded(h1, ash)
	equal(world.profiles[1].guild, "", "level 9 is too low")
	ash.attributes.Level = 10
	world.profiles[1].embers = 2499
	founded(h1, ash)
	equal(world.profiles[1].guild, "", "one Ember short")
	world.profiles[1].embers = 2500
	founded(h1, ash, "Darn Lamps")
	equal(world.profiles[1].guild, "", "a name the filter changes")
	founded(h1, ash, "<b>")
	equal(world.profiles[1].guild, "", "or no name at all")
	equal(world.profiles[1].embers, 2500, "all of them free")
	equal(next(saved.EmberkeepGuilds_v1 or {}), nil, "and nothing left behind")
	founded(h1, ash)
	equal(world.profiles[1].embers, 0, "then it works")
end)

test("A founding that cannot be saved costs nothing and frees the name", function()
	local world = newWorld()
	local h1 = world.hearth("h1")
	h1.loud = false
	local ash = world.member(h1, 1, "Ash")
	storesDown = "g_"
	founded(h1, ash)
	equal(world.profiles[1].embers, 3000, "nothing paid")
	equal(world.profiles[1].guild, "", "no guild")
	storesDown = nil
	founded(h1, ash)
	check(world.profiles[1].guild ~= "", "the name is still free")
end)

test("Finding a guild by its tag and joining it from another Hearth", function()
	local world = newWorld()
	local h1, h2 = world.hearth("h1"), world.hearth("h2")
	local ash = world.member(h1, 1, "Ash")
	local id = founded(h1, ash)
	guildAsk(h1, ash, { op = "mode", join = "open" })
	local bryn = world.member(h2, 2, "Bryn")
	guildAsk(h2, bryn, { op = "find", tag = "lamp" })
	local row = guildGot(bryn, "search").row
	equal(row.id, id, "found by tag")
	equal(row.count, 1, "with its size")
	guildAsk(h2, bryn, { op = "list" })
	equal(#guildGot(bryn, "list").rows, 1, "it is on the list of guilds looking for members")
	guildAsk(h2, bryn, { op = "join", id = id })
	equal(world.profiles[2].guild, id, "in")
	equal(bryn.attributes.GuildTag, "LAMP", "with the tag")
	h1.hall.refresh()
	settle()
	equal(#guildSeen(ash).members, 2, "and Ash sees them after a refresh")
	guildAsk(h2, bryn, { op = "find", tag = "ZZZ" })
	equal(guildGot(bryn, "search").row, nil, "a tag nobody has")
end)

test("A request answered while the asker is in another Hearth", function()
	local world = newWorld()
	local h1, h2 = world.hearth("h1"), world.hearth("h2")
	local ash = world.member(h1, 1, "Ash")
	local id = founded(h1, ash)
	local bryn = world.member(h2, 2, "Bryn")
	guildAsk(h2, bryn, { op = "join", id = id })
	equal(world.profiles[2].guild, "", "not in yet")
	equal(guildGot(bryn, "state").ask.id, id, "Bryn sees the request waiting")
	h1.hall.refresh()
	settle()
	equal(#guildSeen(ash).requests, 1, "Ash sees it too")
	guildAsk(h2, bryn, { op = "decide", id = 2, yes = true })
	equal(world.profiles[2].guild, "", "Bryn cannot answer it")
	guildAsk(h1, ash, { op = "decide", id = 2, yes = true })
	equal(world.profiles[2].guild, id, "Ash can, and Bryn is in at once")
	equal(guildGot(bryn, "state").ask, nil, "with nothing left waiting")
end)

test("A request answered while the asker is away waits for them", function()
	local world = newWorld()
	local h1 = world.hearth("h1")
	local ash = world.member(h1, 1, "Ash")
	local id = founded(h1, ash)
	local bryn = world.member(h1, 2, "Bryn")
	guildAsk(h1, bryn, { op = "join", id = id })
	h1.leave(bryn)
	guildAsk(h1, ash, { op = "decide", id = 2, yes = true })
	equal(world.profiles[2].guild, "", "their profile is not touched from here")
	bryn = world.member(h1, 2, "Bryn")
	settle()
	equal(world.profiles[2].guild, id, "they are in when they come back")
	-- And someone who joined another guild meanwhile stays in that one.
	local cole = world.member(h1, 3, "Cole")
	guildAsk(h1, cole, { op = "join", id = id })
	local other = founded(h1, cole, "Lone Wick", "WICK")
	equal(world.profiles[3].guild, other, "Cole founded their own")
	equal(record() and saved.EmberkeepGuilds_v1[`g_{id}`].requests["3"], nil, "which takes the request back")
end)

test("Invites: to someone in this Hearth, and to a friend in another", function()
	local world = newWorld()
	local h1, h2 = world.hearth("h1"), world.hearth("h2")
	local ash = world.member(h1, 1, "Ash")
	local id = founded(h1, ash)
	local bryn = world.member(h1, 2, "Bryn")
	guildAsk(h1, ash, { op = "invite", id = 2 })
	answer(h1, bryn, "guild:", true)
	equal(world.profiles[2].guild, id, "Bryn said yes")
	befriend(1, 3)
	local cole = world.member(h2, 3, "Cole")
	guildAsk(h1, ash, { op = "invite", id = 3 })
	answer(h2, cole, "guild:", true)
	equal(world.profiles[3].guild, id, "Cole too, from another Hearth")
	local dara = world.member(h1, 4, "Dara")
	guildAsk(h1, bryn, { op = "invite", id = 4 })
	equal(promptOf(dara, "guild:"), nil, "a member's invite goes nowhere")
end)

test("Someone removed is out, wherever they are", function()
	local world = newWorld()
	local h1, h2 = world.hearth("h1"), world.hearth("h2")
	local ash = world.member(h1, 1, "Ash")
	local id = founded(h1, ash)
	guildAsk(h1, ash, { op = "mode", join = "open" })
	local bryn = world.member(h2, 2, "Bryn")
	guildAsk(h2, bryn, { op = "join", id = id })
	guildAsk(h2, bryn, { op = "remove", id = 1 })
	equal(world.profiles[1].guild, id, "a member cannot remove the leader")
	guildAsk(h1, ash, { op = "remove", id = 2 })
	equal(world.profiles[2].guild, "", "Bryn is out")
	equal(bryn.attributes.GuildTag, nil, "and wears no tag")
	equal(guildSeen(bryn), nil, "nor sees the hall")
end)

test("A store that does not answer never costs anyone their guild", function()
	local world = newWorld()
	local h1 = world.hearth("h1")
	h1.loud = false
	local ash = world.member(h1, 1, "Ash")
	local id = founded(h1, ash)
	storesDown = "all"
	h1.hall.refresh()
	settle()
	h1.leave(ash)
	ash = world.member(h1, 1, "Ash")
	settle()
	equal(world.profiles[1].guild, id, "still in it")
	guildAsk(h1, ash, { op = "leave" })
	equal(world.profiles[1].guild, id, "a leave that was not saved did not happen")
	storesDown = nil
	h1.hall.refresh()
	settle()
	equal(ash.attributes.GuildTag, "LAMP", "and it shows again once the store answers")
end)

test("A slow read never undoes what happened meanwhile", function()
	local world = newWorld()
	local h1 = world.hearth("h1")
	local ash = world.member(h1, 1, "Ash")
	local id = founded(h1, ash)
	guildAsk(h1, ash, { op = "mode", join = "open" })
	local bryn = world.member(h1, 2, "Bryn")
	readDelay = 0.15
	h1.hall.refresh()
	guildAsk(h1, bryn, { op = "join", id = id })
	equal(#guildSeen(ash).members, 2, "Bryn joined while it was being read")
	task.wait(0.2)
	equal(world.profiles[2].guild, id, "and is still in")
	guildAsk(h1, ash, { op = "state" })
	equal(#guildSeen(ash).members, 2, "for everyone")
end)

test("The last one out closes the guild and frees its name", function()
	local world = newWorld()
	local h1 = world.hearth("h1")
	local ash = world.member(h1, 1, "Ash")
	founded(h1, ash)
	guildAsk(h1, ash, { op = "leave" })
	equal(world.profiles[1].guild, "", "out")
	equal(next(saved.EmberkeepGuilds_v1), nil, "nothing left of it")
	local bryn = world.member(h1, 2, "Bryn")
	founded(h1, bryn)
	check(world.profiles[2].guild ~= "", "someone else may take the name")
end)

test("Climbs on two servers both count, and the contract pays each helper once", function()
	local world = newWorld()
	local h1, h2 = world.hearth("h1"), world.hearth("h2")
	local ash = world.member(h1, 1, "Ash")
	local id = founded(h1, ash)
	guildAsk(h1, ash, { op = "mode", join = "open" })
	local bryn = world.member(h2, 2, "Bryn")
	guildAsk(h2, bryn, { op = "join", id = id })
	local cole = world.member(h2, 3, "Cole")
	guildAsk(h2, cole, { op = "join", id = id })
	local contract = record().contract
	local function work(xp: number, share: number)
		return { xp = xp, [contract.kind] = math.ceil(contract.goal * share) }
	end
	h1.hall.contribute(ash, work(300, 0.5))
	h2.hall.contribute(bryn, work(200, 0.3))
	h2.hall.contribute(bryn, work(100, 0.1))
	settle()
	equal(record().weekXp, 600, "every climb counted")
	equal(record().members["2"].w, 300, "Bryn's two together")
	equal(world.profiles[1].marks, 0, "the contract is not done")
	h2.hall.contribute(bryn, work(50, 0.2))
	settle()
	equal(world.profiles[2].marks, 60, "Bryn is paid at once")
	equal(world.profiles[3].marks, 0, "Cole did not help")
	h1.hall.refresh()
	settle()
	equal(world.profiles[1].marks, 60, "Ash at the next refresh")
	h1.hall.refresh()
	h1.leave(ash)
	ash = world.member(h2, 1, "Ash")
	settle()
	equal(world.profiles[1].marks, 60, "and never twice")
	guildAsk(h2, ash, { op = "board" })
	local board = guildGot(ash, "board").rows
	equal(board[1].id, id, "the week's board has the guild")
	equal(board[1].weekXp, 650, "with its week")
end)

test("A climb's share waits for the store, and is saved when the server closes", function()
	local world = newWorld()
	local h1 = world.hearth("h1")
	h1.loud = false
	local ash = world.member(h1, 1, "Ash")
	founded(h1, ash)
	storesDown = "g_"
	h1.hall.contribute(ash, { xp = 120 })
	settle()
	equal(record().weekXp, 0, "not saved yet")
	storesDown = nil
	h1.leave(ash)
	h1.close()
	settle()
	equal(record().weekXp, 120, "saved on the way out")
end)

test("The message of the day: officers write it, the filter has its say", function()
	local world = newWorld()
	local h1 = world.hearth("h1")
	local ash = world.member(h1, 1, "Ash")
	founded(h1, ash)
	guildAsk(h1, ash, { op = "motd", text = " Climb  at eight " })
	equal(guildSeen(ash).motd, "Climb at eight", "tidied and shown")
	guildAsk(h1, ash, { op = "motd", text = "darn it" })
	equal(guildSeen(ash).motd, "Climb at eight", "one the filter changes is refused")
	guildAsk(h1, ash, { op = "emblem", emblem = { shape = "star", cloth = "moss", metal = "bone" } })
	equal(guildSeen(ash).emblem.cloth, "ember", "a banner past the guild's level is refused")
	guildAsk(h1, ash, { op = "emblem", emblem = { shape = "lamp", cloth = "moss", metal = "bone" } })
	equal(ash.attributes.GuildEmblem, "lamp:moss:bone", "one within it hangs")
end)

print(`{passed} passed, {failedTests} failed`)
process.exit(if failedTests > 0 then 1 else 0)

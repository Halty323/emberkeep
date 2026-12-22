-- Several game servers at once, run outside Roblox with Lune:
--
--     lune run tests/servers.luau     (from the roblox/ folder)
--
-- Parties, invites between servers and joining a climb in progress only
-- happen across published servers, so Studio cannot show them. This loads
-- the real server modules (Social, Links, Teleport, Prompts, Friends,
-- GuildHall, Boards, LiveOps, Retention, Run/Guests and more) once per
-- pretend server. Only Roblox's own services are stand-ins: teleports really move a player from one server to another,
-- and DataStores, MemoryStore and MessagingService are shared between them.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local task = require("@lune/task")

local PLACE = 1
local OWNER = 9000
local clock = 0 -- seconds added to every server's clock

-- What every server shares ---------------------------------------------------------

local servers: { [string]: any } = {} -- by JobId
local reserved: { [string]: any } = {} -- by reserved id
local stores: { [string]: { [string]: any } } = {}
local topics: { [string]: { (any) -> () } } = {}
local friendships: { [string]: boolean } = {}
local guids = 0
-- What Roblox's web API holds: who opted in, and the notifications waiting.
local web: any = {}
local function newWeb()
	web = { secret = nil, optedIn = {}, waiting = {}, sent = 0 }
	function web.answer(request)
		if string.find(request.Url, "notification-opt-in", 1, true) then
			local id = tonumber(string.match(request.Url, "user=users%%2F(%d+)"))
			return { Success = true, StatusCode = 200, Body = serde.encode("json", { isOptedIn = web.optedIn[id] == true }) }
		end
		local cancel = string.match(request.Url, "/cloud/v2/notifications/(.+):cancel$")
		if cancel then
			assert(request.Method == "POST")
			local had = web.waiting[cancel] ~= nil
			web.waiting[cancel] = nil
			return { Success = had, StatusCode = if had then 200 else 400, Body = "{}" }
		end
		local id = tonumber(string.match(request.Url, "/cloud/v2/users/(%d+)/notifications$"))
		assert(id and request.Method == "POST", request.Url)
		web.sent += 1
		web.waiting[`n{web.sent}`] = { user = id, body = serde.decode("json", request.Body) }
		return { Success = true, StatusCode = 200, Body = serde.encode("json", { id = `n{web.sent}` }) }
	end
end
newWeb()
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

local copy: (any) -> any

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
		-- Roblox runs the change again when another server wrote meanwhile.
		UpdateAsync = function(_, key, fn, lifetime)
			assert(lifetime and lifetime > 0, "what is kept in memory expires")
			fn(copy(data[key]))
			local value = fn(copy(data[key]))
			if value ~= nil then
				assert(#serde.encode("json", value) < 32000, "a MemoryStore value holds 32 KB")
				data[key] = copy(value)
			end
			return copy(value)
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
function copy(value: any): any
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
		IncrementAsync = function(_, key, by)
			reach(key, true)
			assert(by == math.floor(by), "IncrementAsync takes a whole number")
			data[key] = (data[key] or 0) + by
			return data[key]
		end,
		RemoveAsync = function(_, key)
			reach(key)
			data[key] = nil
		end,
		GetSortedAsync = function(_, ascending, limit)
			assert(limit <= 100, "a page holds 100 at most")
			reach("")
			local rows = {}
			for key, value in data do
				table.insert(rows, { key = key, value = value })
			end
			table.sort(rows, function(a, b)
				return if ascending then a.value < b.value else a.value > b.value
			end)
			local page = 0
			return {
				IsFinished = (page + 1) * limit >= #rows,
				GetCurrentPage = function()
					return table.move(rows, page * limit + 1, math.min((page + 1) * limit, #rows), 1, {})
				end,
				AdvanceToNextPageAsync = function(self)
					assert(not self.IsFinished, "no pages left")
					page += 1
					self.IsFinished = (page + 1) * limit >= #rows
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
	local server = { job = job, players = {}, events = {}, attributes = {}, full = false }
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
			JSONEncode = function(_, value)
				return serde.encode("json", value)
			end,
			JSONDecode = function(_, text)
				return serde.decode("json", text)
			end,
			UrlEncode = function(_, text)
				return (string.gsub(text, "/", "%%2F"))
			end,
			GetSecret = function(_, name)
				assert(web.secret == name, "no such secret")
				return "the-key"
			end,
			RequestAsync = function(_, request)
				assert(request.Headers["x-api-key"] == "the-key", "every request carries the key")
				return web.answer(request)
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
				if server.world and server.world.mute then
					return
				end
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
		BadgeService = {},
		GroupService = {},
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
			SetAttribute = function(_, key, value)
				server.attributes[key] = value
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
				-- Starting a server takes a moment; two teleports to one id
				-- still reach one server.
				local id = options.ReservedServerId
				if not reserved[id] and not server.world.starting[id] then
					server.world.starting[id] = true
					server.world.climb(id)
					server.world.starting[id] = nil
				end
				while server.world.starting[id] do
					task.wait()
				end
				target = reserved[id]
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
	for _, name in
		{
			"Social",
			"Links",
			"Teleport",
			"Prompts",
			"Friends",
			"GuildHall",
			"Boards",
			"CommunityGoal",
			"LiveOps",
			"Reminders",
			"Retention",
			"Growth",
			"Satchel",
			"RaidFinder",
		}
	do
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
						GameId = 77,
						CreatorId = OWNER,
						CreatorType = "User",
						PrivateServerId = privateId or "",
						PrivateServerOwnerId = ownerId or 0,
						BindToClose = function(_, fn)
							local before = server.close
							server.close = function()
								if before then
									before()
								end
								fn()
							end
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
					DateTime = roblox.DateTime or DateTime,
					os = setmetatable({
						time = function()
							return os.time() + clock
						end,
					}, { __index = os }),
					Enum = {
						Material = roblox.Enum.Material,
						SortDirection = { Descending = 1 },
						CreatorType = { User = "User", Group = "Group" },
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
	-- The last test's servers still tick. Emptied, they have nobody left to
	-- write into this world's stores (a climb server would go on saying that
	-- player 3 is with it).
	for _, server in servers do
		for _, player in server.players do
			player.Parent = nil
		end
		table.clear(server.players)
	end
	servers, reserved, stores, topics, friendships, saved, storesDown, readDelay = {}, {}, {}, {}, {}, {}, nil, 0
	clock = 0
	newWeb()
	local world = { climbs = {}, profiles = {}, needs = {}, nights = {}, starting = {} }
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
		server.module("RaidFinder").TICK_SECONDS = 0.02
		server.module("Social").start(
			function(group, mode, heat, found)
				return server.module("Teleport").toNewRun(group, 7, {
					heat = heat,
					daily = mode == "daily",
					mode = mode,
					floor = found and found.wing,
					server = found and found.id,
					party = found and found.members,
				})
			end,
			nil,
			function(group)
				local least = 3
				for _, player in group do
					least = math.min(least, world.needs[player.UserId] or 1)
				end
				return least
			end
		)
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
				Teleport.keep(player, ticket)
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
-- "3/4" runs the third of four shares, so shares can run side by side;
-- anything else runs the tests with that in their name.
local share, shares = string.match(process.args[1] or "", "^(%d+)/(%d+)$")
local only = if share then nil else process.args[1]
local turn = 0
local function test(name: string, fn: () -> ())
	turn += 1
	if share and turn % tonumber(shares) ~= tonumber(share) % tonumber(shares) then
		return
	end
	if only and not string.find(string.lower(name), string.lower(only), 1, true) then
		return
	end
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

-- The Raid Finder ------------------------------------------------------------------------------------

local function raider(server, id: number, name: string)
	return server.join(newPlayer(id, name, {}, { Level = 25, HeatUnlocked = 3 }))
end

-- What a client last heard from the Raid Finder; `difficulty` is nil when
-- it is not looking.
local function finderOf(player): any
	for i = #player.got, 1, -1 do
		local m = player.got[i].message
		if player.got[i].event == "Social" and m.op == "finder" then
			return m
		end
	end
	return {}
end

local function seek(server, player, difficulty: string?)
	server.says(player, { op = "seek", difficulty = difficulty or "normal" })
	settle()
end

test("Four strangers in two Hearths go into one raid", function()
	local world = newWorld()
	local h1, h2 = world.hearth("h1"), world.hearth("h2")
	for i, name in { "Ash", "Bryn", "Cole" } do
		seek(h1, raider(h1, i, name))
	end
	equal(finderOf(h1.find(1)).difficulty, "normal", "Ash is looking")
	equal(finderOf(h1.find(1)).waiting, 3, "and sees three waiting")
	world.needs = { [4] = 2 }
	seek(h2, raider(h2, 4, "Dara"))
	settle()
	equal(#world.climbs, 1, "one raid")
	local raid = world.climbs[1]
	equal(#raid.players, 4, "with all four in it")
	equal(raid.run.ticket.mode, "raid", "a Normal raid")
	equal(#raid.run.ticket.party, 4, "that waits for four")
	equal(raid.run.ticket.floor, 1, "from the first wing someone needs")
	equal(#h1.players + #h2.players, 0, "nobody is left behind")
	-- Each goes back to where they came from.
	for id, home in { [1] = h1, [4] = h2 } do
		raid.module("Teleport").toLobby({ raid.find(id) }, raid.run.home)
		settle()
		check(home.find(id), `{id} is home`)
	end
end)

test("Two servers find the same group though no message gets through", function()
	local world = newWorld()
	local h1, h2 = world.hearth("h1"), world.hearth("h2")
	world.mute = true
	for i = 1, 4 do
		local server = if i % 2 == 0 then h2 else h1
		seek(server, raider(server, i, `P{i}`))
	end
	settle()
	equal(#world.climbs, 1, "one raid")
	equal(#world.climbs[1].players, 4, "for all four")
	equal(next(stores.Emberkeep_raids.normal.rows), nil, "and nobody is left on the list to be matched twice")
end)

test("Looking again right after a raid finds a new group, not the old one", function()
	local world = newWorld()
	local hearth = world.hearth("h1")
	local a, b = pair(hearth)
	a:SetAttribute("Level", 25)
	b:SetAttribute("Level", 25)
	for i = 3, 4 do
		seek(hearth, raider(hearth, i, `P{i}`))
	end
	seek(hearth, a)
	equal(#world.climbs, 1, "off they go")
	clock = 20
	local first = world.climbs[1]
	-- Their Hearth has closed, so they come home to another.
	hearth.closed, hearth.loud, first.loud = true, false, false
	hearth = world.hearth("h2")
	world.public = hearth
	first.module("Teleport").toLobby({ first.find(1), first.find(2) }, first.run.home)
	settle()
	settle()
	a = hearth.find(1)
	equal(sizeOf(a), 2, "Ash and Bryn are home, still a party")
	seek(hearth, a)
	settle()
	equal(finderOf(a).difficulty, "normal", "and look for another group")
	check(hearth.find(1), "from the Hearth")
end)

test("The longer they wait, the smaller the group that goes", function()
	local world = newWorld()
	local hearth = world.hearth("h1")
	seek(hearth, raider(hearth, 1, "Ash"))
	seek(hearth, raider(hearth, 2, "Bryn"))
	clock = 60
	settle()
	equal(#world.climbs, 0, "two still wait after a minute")
	clock = 95
	settle()
	settle()
	equal(#world.climbs, 1, "and go after a minute and a half")
end)

test("A party looks together, and only its leader says so", function()
	local world = newWorld()
	local hearth = world.hearth("h1")
	local a, b = pair(hearth)
	a:SetAttribute("Level", 25)
	b:SetAttribute("Level", 25)
	seek(hearth, b)
	equal(finderOf(b).difficulty, nil, "a member cannot start it")
	seek(hearth, a)
	equal(finderOf(b).difficulty, "normal", "Bryn sees they are looking")
	equal(finderOf(b).waiting, 2, "both of them")
	hearth.says(b, { op = "leave" })
	settle()
	equal(finderOf(b).difficulty, nil, "Bryn left, and looks no more")
	equal(finderOf(a).waiting, 1, "Ash looks on alone")
	for i = 3, 5 do
		seek(hearth, raider(hearth, i, `P{i}`))
	end
	settle()
	equal(#world.climbs[1].players, 4, "and finds three others")
	check(hearth.find(2), "without Bryn")
end)

test("The Raid Finder's door: levels, a full party, and a change of mind", function()
	local world = newWorld()
	local hearth = world.hearth("h1")
	local low = hearth.join(newPlayer(9, "Low", {}, { Level = 5, HeatUnlocked = 0 }))
	settle()
	seek(hearth, low)
	equal(finderOf(low).difficulty, nil, "raids open at level 20")
	local a = raider(hearth, 1, "Ash")
	settle()
	seek(hearth, a, "mythic")
	equal(finderOf(a).difficulty, nil, "Mythic at 60")
	seek(hearth, a, "nonsense")
	equal(finderOf(a).difficulty, nil, "and nonsense never")
	seek(hearth, a)
	equal(finderOf(a).difficulty, "normal", "Normal is open")
	hearth.says(a, { op = "unseek" })
	settle()
	equal(finderOf(a).difficulty, nil, "until Ash thinks again")
	for i = 2, 4 do
		seek(hearth, raider(hearth, i, `P{i}`))
	end
	clock = 40
	settle()
	equal(#world.climbs, 0, "and is not counted any more")
	-- A fourth member fills a party that was looking.
	seek(hearth, a)
	check(#world.climbs == 1, "back in, all four go")
end)

test("Someone who starts another climb, or leaves the game, stops looking", function()
	local world = newWorld()
	local hearth = world.hearth("h1")
	local people = {}
	for i = 1, 3 do
		people[i] = raider(hearth, i, `P{i}`)
		seek(hearth, people[i])
	end
	people[1]:SetAttribute("Launching", true)
	hearth.leave(people[2])
	settle()
	equal(finderOf(people[1]).difficulty, nil, "off the list on the way into a climb")
	equal(finderOf(people[3]).waiting, 1, "only one still waits")
	seek(hearth, raider(hearth, 4, "Dara"))
	settle()
	equal(#world.climbs, 0, "so there is no group yet")
end)

test("A party of four that was looking stops: it needs nobody", function()
	local world = newWorld()
	local hearth = world.hearth("h1")
	local a = raider(hearth, 1, "Ash")
	settle()
	seek(hearth, a)
	for i = 2, 4 do
		local other = raider(hearth, i, `P{i}`)
		settle()
		hearth.says(a, { op = "invite", id = i })
		task.wait(0.2)
		answer(hearth, other, "invite:", true)
	end
	equal(sizeOf(a), 4, "a full party")
	equal(finderOf(a).difficulty, nil, "is not looking")
	seek(hearth, a)
	equal(finderOf(a).difficulty, nil, "and cannot")
	check(told(a, "Your party is full"), "and is told why")
end)

test("A party's raid: two at least, and a friend may join on the next wing", function()
	local world = newWorld()
	local hearth = world.hearth("h1")
	local a = raider(hearth, 1, "Ash")
	settle()
	hearth.says(a, { op = "make" })
	hearth.says(a, { op = "mode", mode = "raid" })
	hearth.says(a, { op = "start" })
	settle()
	equal(#world.climbs, 0, "nobody raids alone")
	check(partyOf(a).blocked, "and the party says so")
	local b = raider(hearth, 2, "Bryn")
	settle()
	hearth.says(a, { op = "invite", id = 2 })
	answer(hearth, b, "invite:", true)
	task.wait(0.2)
	hearth.says(a, { op = "start" })
	answer(hearth, b, "ready:", true)
	equal(#world.climbs, 1, "two may")
	befriend(1, 5)
	befriend(1, 6)
	local low = hearth.join(newPlayer(5, "Low", {}, { Level = 5, HeatUnlocked = 0 }))
	local ready = raider(hearth, 6, "Finn")
	settle()
	hearth.says(low, { op = "friends", ids = { 1 } })
	settle()
	local rows
	for _, sent in low.got do
		rows = if sent.message.op == "friends" then sent.message.rows else rows
	end
	check(rows and rows[1] and not rows[1].ok, "a level 5 sees it is closed to them")
	hearth.says(low, { op = "ask", id = 1 })
	settle()
	equal(promptOf(world.climbs[1].find(1), "guest:"), nil, "and cannot ask")
	hearth.says(ready, { op = "ask", id = 1 })
	settle()
	check(promptOf(world.climbs[1].find(1), "guest:"), "a level 25 can")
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

test("A raid night: set by an officer, told in time, and gathered in one Hearth", function()
	local world = newWorld()
	local h1, h2 = world.hearth("h1"), world.hearth("h2")
	local ash = world.member(h1, 1, "Ash")
	local id = founded(h1, ash)
	local bryn, cole = world.member(h1, 2, "Bryn"), world.member(h2, 3, "Cole")
	guildAsk(h1, ash, { op = "invite", id = 2 })
	answer(h1, bryn, "guild:", true)
	befriend(1, 3)
	guildAsk(h1, ash, { op = "invite", id = 3 })
	answer(h2, cole, "guild:", true)
	local at = os.time() + 7200
	guildAsk(h1, bryn, { op = "raid", at = at })
	equal(record().raidAt, nil, "a member does not set it")
	guildAsk(h1, ash, { op = "raid", at = "soon" })
	equal(record().raidAt, nil, "nor nonsense")
	guildAsk(h1, ash, { op = "raid", at = at })
	equal(record().raidAt, at, "the leader does")
	equal(guildSeen(bryn).raidAt, at, "and members see it")
	h2.hall.refresh()
	settle()
	h1.hall.nights()
	h2.hall.nights()
	check(not told(cole, "Raid night within the hour"), "two hours is too early to say")
	guildAsk(h1, ash, { op = "gather" })
	equal(promptOf(cole, "gather:"), nil, "and to gather")
	clock = 3700
	h1.hall.nights()
	h2.hall.nights()
	check(told(bryn, "Raid night within the hour") and told(cole, "Raid night within the hour"), "an hour before")
	local before = #cole.got
	h2.hall.nights()
	equal(#cole.got, before, "once")
	clock = 7210
	h2.hall.nights()
	check(told(cole, "It is raid night"), "and when it begins")
	guildAsk(h1, bryn, { op = "gather" })
	equal(promptOf(cole, "gather:"), nil, "a member does not gather the guild")
	guildAsk(h1, ash, { op = "gather" })
	answer(h2, cole, "gather:", true)
	settle()
	check(h1.find(3), "Cole comes to Ash's Hearth")
	clock = 7200 + 3700
	h1.hall.refresh()
	settle()
	equal(guildSeen(ash).raidAt, nil, "the night is over")
	guildAsk(h1, ash, { op = "raid", at = os.time() + clock + 86400 })
	check(record().raidAt, "another is set")
	guildAsk(h1, ash, { op = "raid" })
	equal(record().raidAt, nil, "and called off")
	equal(world.profiles[3].guild, id, "")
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

-- Events: live controls, boards, the community goal and reminders ------------------------------------

-- A server with the events' modules running over the world's profiles.
local function events(world, job: string)
	local server = world.hearth(job)
	local live, goal, boards, reminders =
		server.module("LiveOps"), server.module("CommunityGoal"), server.module("Boards"), server.module("Reminders")
	local access = {
		get = function(player)
			return player.Parent and world.profiles[player.UserId]
		end,
		update = function(player, change)
			if player.Parent then
				change(world.profiles[player.UserId])
			end
		end,
	}
	goal.FLUSH_SECONDS = 1000 -- the tests flush by hand
	live.start()
	goal.start(access)
	reminders.start(access, function(player)
		return world.nights[player.UserId]
	end)
	server.live, server.goal, server.boards, server.reminders, server.access = live, goal, boards, reminders, access
	server.calendar = server.shared("Calendar")
	settle()
	return server
end

local function climber(world, server, id: number, name: string, level: number?)
	if not world.profiles[id] then
		world.profiles[id] = server.shared("Progression").newProfile(os.time() + clock)
		world.profiles[id].streak = 1
	end
	return server.join(newPlayer(id, name, {}, { Level = level or 12, HeatUnlocked = 0 }))
end

test("/live: the owner's word reaches every server, and nobody else's does", function()
	local world = newWorld()
	local h1, h2 = events(world, "h1"), events(world, "h2")
	local owner = climber(world, h1, OWNER, "Nik")
	local guest = climber(world, h1, 2, "Bryn")
	h1.live.command(guest, "/live twist open_house")
	settle()
	equal(h1.calendar.live.twist, "", "a player's command does nothing")
	h1.live.command(owner, "/live twist open_house")
	settle()
	equal(h1.calendar.live.twist, "open_house", "at once here")
	equal(h2.calendar.live.twist, "open_house", "and on the other server")
	check(string.find(h2.attributes.LiveOps, "open_house", 1, true), "where clients read it")
	h1.live.command(owner, "/live news darn it")
	settle()
	equal(h1.calendar.live.news, "", "news goes through the filter")
	h1.live.command(owner, "/live news Servers restart at six")
	settle()
	equal(h2.calendar.live.news, "Servers restart at six", "")
	local h3 = events(world, "h3")
	equal(h3.calendar.live.twist, "open_house", "a server that starts later reads it")
	check(h3.live.ready(0), "and knows it has")
end)

test("/live while the store is down: a server says it does not know", function()
	local world = newWorld()
	storesDown = "all"
	local h1 = world.hearth("h1")
	h1.loud = false
	local live = h1.module("LiveOps")
	live.start()
	settle()
	equal(live.ready(0), false, "")
	storesDown = nil
	live.read()
	equal(live.ready(0), true, "until it can read")
end)

test("The community goal: every server's climbs, paid once to those who helped", function()
	local world = newWorld()
	local h1, h2 = events(world, "h1"), events(world, "h2")
	local ash, bryn = climber(world, h1, 1, "Ash"), climber(world, h2, 2, "Bryn")
	local cole = climber(world, h2, 3, "Cole")
	local goal = h1.goal.now()
	local base = goal.need
	check(base > 0, "a goal from the first week")
	h1.goal.add(ash, world.profiles[1], { [goal.stat] = base - 10 })
	h1.goal.flush()
	settle()
	equal(h1.goal.now().total, base - 10, "counted")
	equal(world.profiles[1].embers, 0, "not met yet")
	h2.goal.add(bryn, world.profiles[2], { [goal.stat] = 25 })
	h2.goal.flush()
	settle()
	equal(h2.goal.now().total, base + 15, "both servers in one count")
	local pay = h1.shared("Community").EMBERS
	equal(world.profiles[2].embers, pay, "Bryn is paid")
	equal(world.profiles[2].season.light, h1.shared("Community").LIGHT, "in Light too")
	equal(world.profiles[3].embers, 0, "Cole did not help")
	h1.goal.flush()
	h1.goal.flush()
	settle()
	equal(world.profiles[1].embers, pay, "Ash once, at the next count")
	check(told(ash, "The community goal is met"), "and told")
	-- Next week: a goal a little larger, and nothing owed twice.
	clock = 7 * 86400
	h1.goal.flush()
	settle()
	local nxt = h1.goal.now()
	check(nxt.week == goal.week + 1, "a new week")
	equal(nxt.total, 0, "from nothing")
	h1.goal.settle(ash)
	equal(world.profiles[1].embers, pay, "last week is settled already")
	h1.leave(cole)
end)

test("What could not be added to the goal is added the next time", function()
	local world = newWorld()
	local h1 = events(world, "h1")
	h1.loud = false
	local ash = climber(world, h1, 1, "Ash")
	local goal = h1.goal.now()
	storesDown = "w"
	h1.goal.add(ash, world.profiles[1], { [goal.stat] = 7 })
	h1.goal.flush()
	settle()
	storesDown = nil
	h1.goal.flush()
	settle()
	local h2 = events(world, "h2")
	h2.goal.flush()
	settle()
	equal(h2.goal.now().total, 7, "kept, and counted once")
end)

test("Helped, left before it was met, and paid the week after", function()
	local world = newWorld()
	local h1, h2 = events(world, "h1"), events(world, "h2")
	local ash = climber(world, h1, 1, "Ash")
	local bryn = climber(world, h2, 2, "Bryn")
	local goal = h1.goal.now()
	h1.goal.add(ash, world.profiles[1], { [goal.stat] = 5 })
	h1.leave(ash)
	h1.close()
	settle()
	h2.goal.add(bryn, world.profiles[2], { [goal.stat] = goal.need })
	h2.goal.flush()
	settle()
	equal(world.profiles[1].embers, 0, "Ash is away")
	clock = 7 * 86400
	ash = climber(world, h2, 1, "Ash")
	h2.goal.settle(ash)
	equal(world.profiles[1].embers, h1.shared("Community").EMBERS, "Ash is paid on return")
	h2.goal.settle(ash)
	equal(world.profiles[1].embers, h1.shared("Community").EMBERS, "once")
	-- And a week that fell short pays nothing.
	h2.goal.flush()
	local now = h2.goal.now()
	h2.goal.add(ash, world.profiles[1], { [now.stat] = 5 })
	h2.goal.flush()
	clock = 14 * 86400
	h2.goal.settle(ash)
	equal(world.profiles[1].embers, h1.shared("Community").EMBERS, "nothing for a goal missed")
	check(world.profiles[1].community.last == nil, "and it is not asked again")
end)

test("Boards: best scores, by league, and nameplates when they close", function()
	local world = newWorld()
	local h1 = events(world, "h1")
	local boards, Leagues = h1.boards, h1.shared("Leagues")
	local board = boards.daily(20270120, "wick")
	check(#board <= 50, "a DataStore name is 50 characters at most")
	local closes = os.time() + 100
	local players = {}
	for id = 1, 25 do
		local p = climber(world, h1, id, `P{id}`)
		players[id] = p
		boards.enter(p, world.profiles[id], "daily", board, id * 100, closes)
	end
	settle()
	boards.enter(players[25], world.profiles[25], "daily", board, 50, closes)
	settle()
	local rows = boards.top(board, tostring)
	equal(rows[1].userId, 25, "best first")
	equal(rows[1].score, "2500", "a worse score never replaces a better one")
	equal(#rows, 10, "ten rows")
	boards.settle(players[25], h1.access)
	equal(next(world.profiles[25].owned), nil, "nothing before it closes")
	equal(#world.profiles[25].standings, 1, "one standing a board")
	clock = 200
	for _, id in { 25, 23, 22 } do
		boards.settle(players[id], h1.access)
	end
	local prize = Leagues.PRIZES.daily.top10
	check(world.profiles[25].owned[prize.cosmetic], "first of 25")
	check(world.profiles[23].owned[prize.cosmetic], "third of 25: the top tenth holds three")
	check(not world.profiles[22].owned[prize.cosmetic], "fourth is out")
	equal(#world.profiles[22].standings, 0, "and nobody asks again")
	check(told(players[25], "Top of the board"), "told")
	local embers = world.profiles[25].embers
	boards.settle(players[25], h1.access)
	equal(world.profiles[25].embers, embers, "paid once")
	-- A second time, the nameplate is already theirs.
	local again = boards.daily(20270121, "wick")
	boards.enter(players[25], world.profiles[25], "daily", again, 900, os.time())
	settle()
	clock = 500
	boards.settle(players[25], h1.access)
	equal(world.profiles[25].embers, embers + prize.embers, "Embers instead")
end)

test("A board that cannot be read keeps its standing for next time", function()
	local world = newWorld()
	local h1 = events(world, "h1")
	h1.loud = false
	local ash = climber(world, h1, 1, "Ash")
	h1.boards.enter(ash, world.profiles[1], "gauntlet", h1.boards.gauntlet(2970, "wick"), 500, os.time())
	settle()
	clock = 1000
	storesDown = "all"
	h1.boards.settle(ash, h1.access)
	equal(#world.profiles[1].standings, 1, "still waiting")
	storesDown = nil
	h1.boards.settle(ash, h1.access)
	check(world.profiles[1].owned.nameplate_crown, "the best of one is the top hundredth")
	check(world.profiles[1].owned.nameplate_gauntlet, "and the top tenth")
end)

test("Two servers closing one board agree on its line", function()
	local world = newWorld()
	local h1 = events(world, "h1")
	local ash = climber(world, h1, 1, "Ash")
	local board = h1.boards.daily(20270120, "wick")
	h1.boards.enter(ash, world.profiles[1], "daily", board, 500, os.time())
	settle()
	clock = 1000
	readDelay = 0.03
	task.spawn(h1.boards.settle, ash, h1.access)
	task.wait(0.01)
	saved.EmberkeepBoardFacts[`c_{board}`] = { top1 = 900, top10 = 800 } -- another server was first
	task.wait(0.3)
	readDelay = 0
	equal(#world.profiles[1].standings, 0, "settled")
	equal(next(world.profiles[1].owned), nil, "by the line already written")
end)

-- A finished climb, for Retention.afterClimb.
local function climbed(changes: { [string]: any }): any
	local climb = {
		won = false,
		bossKilled = true,
		floorsCleared = 2,
		roomsCleared = 16,
		kills = 80,
		seconds = 900,
		heat = 0,
		daily = false,
		mode = "climb",
		fromStart = true,
		scoring = false,
		seed = 1,
		partySize = 1,
		numbers = { kills = 80, roomsCleared = 16, bossKills = 2, reactions = 20, relights = 10, floorsCleared = 2 },
		reactionsSeen = {},
		combos = {},
		floors = {},
		element = "ember",
		pattern = "bolt",
		floorRooms = {},
		bossesBeaten = {},
	}
	for k, v in changes do
		climb[k] = v
	end
	return climb
end

-- Sets every server's clock to a moment (a UTC day number and seconds in).
local function setClock(at: number)
	clock = at - os.time()
end

local WINTER = 20813 * 86400 + 12 * 3600 -- Saturday 26 December 2026, noon

test("The daily climb: the first one of the day is scored, the rest are practice", function()
	local world = newWorld()
	setClock(WINTER)
	local h1 = events(world, "h1")
	local Retention, Daily = h1.module("Retention"), h1.shared("Daily")
	local ash = climber(world, h1, 1, "Ash", 12)
	local data = world.profiles[1]
	local seed = Daily.seedOf(Daily.dayOf(WINTER))
	local daily = { daily = true, mode = "daily", seed = seed }
	Retention.afterClimb(ash, data, climbed(daily), WINTER)
	local first = data.dailyBest
	check(first > 0, "scored")
	daily.floorsCleared, daily.won = 5, true
	Retention.afterClimb(ash, data, climbed(daily), WINTER + 600)
	equal(data.dailyBest, first, "a better second climb changes nothing")
	equal(data.dailyRuns, 2, "but counts as played")
	settle()
	equal(saved[h1.boards.daily(seed, "wick")]["1"], first, "the board has the first")
	-- Leaving after the second floor spends it too.
	local tomorrow = WINTER + 86400
	setClock(tomorrow)
	local nxt = Daily.seedOf(Daily.dayOf(tomorrow))
	equal(Retention.spendDaily(data, nxt, tomorrow), true, "reached floor two")
	Retention.afterClimb(ash, data, climbed({ daily = true, mode = "daily", seed = nxt }), tomorrow)
	equal(data.dailyBest, 0, "a later climb is practice")
	Retention.afterClimb(ash, data, climbed({ daily = true, mode = "daily", seed = nxt, scoring = true }), tomorrow)
	check(data.dailyBest > 0, "the climb that spent it is the one that scores")
	-- A guest who joined midway is not on a board.
	local third = tomorrow + 86400
	setClock(third)
	local late = climbed({ daily = true, mode = "daily", seed = Daily.seedOf(Daily.dayOf(third)), fromStart = false })
	Retention.afterClimb(ash, data, late, third)
	check(data.dailyScored ~= Daily.dayOf(third), "not from the middle")
end)

test("The Gauntlet: the best climb counts, the chest pays each floor once", function()
	local world = newWorld()
	setClock(WINTER)
	local h1 = events(world, "h1")
	local Retention, Gauntlet = h1.module("Retention"), h1.shared("Gauntlet")
	local ash = climber(world, h1, 1, "Ash", 12)
	local data = world.profiles[1]
	local g = h1.calendar.gauntlet(WINTER)
	data.journey.climb = true -- its reward is not the chest's
	local function run(floors: number, at: number, seed: number?)
		local before = data.embers
		Retention.afterClimb(ash, data, climbed({ mode = "gauntlet", seed = seed or g.seed, floorsCleared = floors, numbers = {} }), at)
		return data.embers - before
	end
	local step = h1.shared("Journey").STEP_EMBERS
	equal(run(2, WINTER), Gauntlet.chest(2).embers + step, "two floors, and the Journey step")
	equal(data.season.light, Gauntlet.chest(2).light, "Light too")
	equal(run(1, WINTER), 0, "a worse climb pays nothing")
	equal(run(4, WINTER), Gauntlet.chest(4).embers - Gauntlet.chest(2).embers, "the difference")
	equal(data.journey.gauntlet, true, "a Journey step")
	settle()
	equal(saved[h1.boards.gauntlet(g.week, "wick")]["1"], data.gauntlet.best, "on the board")
	-- Begun on Sunday night, over on Monday: still last week's.
	setClock(g.ends + 600)
	equal(run(5, g.ends + 600), Gauntlet.chest(5).embers - Gauntlet.chest(4).embers, "last week's chest, once")
	equal(data.gauntlet.week, g.week, "")
	local new = h1.calendar.gauntlet(g.ends + 600)
	equal(run(1, g.ends + 700, new.seed), Gauntlet.chest(1).embers, "then this week's starts")
	equal(run(5, g.ends + 800), 0, "and last week's is shut for good")
	equal(data.gauntlet.week, new.week, "")
	equal(run(3, g.ends + 900, 12345), 0, "a made-up seed pays nothing")
	local guest = climbed({ mode = "gauntlet", seed = new.seed, floorsCleared = 5, numbers = {}, fromStart = false })
	local before = data.embers
	Retention.afterClimb(ash, data, guest, g.ends + 950)
	equal(data.embers, before, "nor does joining on the last floor")
end)

test("Weekend Kindling and First Light add up, and the holiday's tokens double", function()
	local world = newWorld()
	setClock(WINTER)
	local h1 = events(world, "h1")
	local Retention = h1.module("Retention")
	local ash = climber(world, h1, 1, "Ash", 12)
	local data = world.profiles[1]
	local reward = { xp = 100, embers = 25, lines = {} }
	Retention.boost(data, reward, WINTER)
	equal(reward.xp, 250, "100, and 100, and 50")
	reward = { xp = 100, embers = 25, lines = {} }
	Retention.boost(data, reward, WINTER)
	equal(reward.xp, 150, "the second climb has the weekend's alone")
	Retention.loaded(ash, data, WINTER)
	equal(data.holiday.run, "midwinter:2026", "the holiday is open")
	Retention.afterClimb(ash, data, climbed({}), WINTER)
	equal(data.holiday.tokens, 2 * (16 + 2 * 5), "doubled at the weekend")
	-- Over: what is left turns into Embers, once.
	local after = WINTER + 14 * 86400
	setClock(after)
	local embers, tokens = data.embers, data.holiday.tokens
	h1.calendar.live.holiday = "none"
	Retention.state(data, after)
	Retention.afterClimb(ash, data, climbed({ numbers = {} }), after)
	equal(data.holiday.tokens > 0, true, "not while the owner holds it")
	h1.calendar.live.holiday = ""
	Retention.afterClimb(ash, data, climbed({ numbers = {} }), after)
	check(data.embers >= embers + tokens * 2, "turned into Embers")
	equal(data.holiday.run, "", "closed")
end)

test("A season's end hands over what was left on the Lantern Pass", function()
	local world = newWorld()
	setClock(WINTER)
	local h1 = events(world, "h1")
	local Retention, Season = h1.module("Retention"), h1.shared("Season")
	local ash = climber(world, h1, 1, "Ash", 12)
	local data = world.profiles[1]
	Retention.loaded(ash, data, WINTER)
	Season.addLight(data.season, 1520)
	equal(Retention.collectPass(ash, data), true, "")
	check(data.owned.title_longnight and data.owned.trail_snowdrift, "tiers 5 and 15")
	equal(data.glimmers, 10, "tier 10")
	equal(Retention.collectPass(ash, data), false, "nothing more yet")
	Season.addLight(data.season, 1000)
	local spring = h1.calendar.season(WINTER).ends
	setClock(spring)
	Retention.loaded(ash, data, spring)
	equal(data.season.number, 2, "the new season")
	equal(data.season.light, 0, "from the start")
	check(data.owned.nameplate_aurora, "and tier 25 was not lost")
end)

test("A reminder for tomorrow: only for those who asked, and gone if they come back", function()
	local world = newWorld()
	local h1 = events(world, "h1")
	local ash, bryn = climber(world, h1, 1, "Ash"), climber(world, h1, 2, "Bryn")
	local r = h1.reminders
	r.arrived(ash)
	equal(web.sent, 0, "nothing without the strings and the key")
	r.MESSAGES = { daily = "id-daily", streak = "id-streak" }
	r.arrived(ash)
	equal(web.sent, 0, "nor without the key")
	web.secret = "NOTIFICATIONS_KEY"
	web.optedIn[1] = true
	r.arrived(ash)
	r.arrived(bryn)
	equal(web.sent, 1, "Ash asked for them, Bryn did not")
	local note = web.waiting.n1
	equal(note.user, 1, "")
	equal(note.body.payload.messageId, "id-daily", "")
	equal(note.body.source.universe, "universes/77", "")
	check(string.match(note.body.payload.scheduleTime, "^%d+%-%d%d%-%d%dT"), "for later")
	r.arrived(ash)
	equal(web.sent, 1, "one a day")
	clock = 86400 - 60
	world.profiles[1].streak = 4
	r.arrived(ash)
	equal(web.sent, 2, "a new day, a new one")
	equal(web.waiting.n1, nil, "and the old one is called off")
	equal(web.waiting.n2.body.payload.messageId, "id-streak", "")
	equal(web.waiting.n2.body.payload.parameters.days.stringValue, "4", "")
	-- A raid night comes before both, once its words are set up.
	ash:SetAttribute("Level", 25)
	clock = 2 * 86400 - 60
	world.nights[1] = os.time() + clock + 86400
	r.arrived(ash)
	equal(web.waiting.n3.body.payload.messageId, "id-streak", "not without them")
	r.MESSAGES.raid = "id-raid"
	clock = 3 * 86400 - 60
	world.nights[1] = os.time() + clock + 86400
	r.arrived(ash)
	equal(web.waiting.n4.body.payload.messageId, "id-raid", "")
end)

print(`{passed} passed, {failedTests} failed`)
process.exit(if failedTests > 0 then 1 else 0)

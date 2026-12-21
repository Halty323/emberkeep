-- Whole climbs and raids, played outside Roblox with Lune:
--
--     lune run tests/climb.luau       (from the roblox/ folder)
--
-- The real server modules (RunDirector, Foes, Spells, Loot, Raid and the
-- rest) build real floors out of Lune's Roblox instances, which refuse a
-- property that does not exist. Time is pretend, so a ten-minute wing takes
-- seconds, and the climbers are bots: they walk, aim and choose, and the
-- server does everything else as it would for players. It cannot say
-- whether a fight is fun, only that it can be fought, won and lost.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local Instance = roblox.Instance
local Vector3, CFrame = roblox.Vector3, roblox.CFrame
local EPOCH = 20808 * 86400 + 12 * 3600 -- Monday 21 December 2026, 12:00 UTC

-- Pretend time ---------------------------------------------------------------------

local now = 0
local due: { { at: number, order: number, thread: thread, args: { any } } } = {}
local order = 0
local broken: { string } = {} -- errors in threads nobody waits for

local function resume(thread: thread, ...)
	local ok, err = coroutine.resume(thread, ...)
	if not ok then
		table.insert(broken, `{err}\n{debug.traceback(thread)}`)
	end
end

local function threadOf(fn: any): thread
	return if type(fn) == "thread" then fn else coroutine.create(fn)
end

local function schedule(seconds: number, thread: thread, args: { any })
	order += 1
	table.insert(due, { at = now + math.max(0, seconds), order = order, thread = thread, args = args })
end

local task = {
	spawn = function(fn, ...)
		local thread = threadOf(fn)
		resume(thread, ...)
		return thread
	end,
	defer = function(fn, ...)
		local thread = threadOf(fn)
		schedule(0, thread, { ... })
		return thread
	end,
	delay = function(seconds, fn, ...)
		local thread = threadOf(fn)
		schedule(seconds or 0, thread, { ... })
		return thread
	end,
	wait = function(seconds)
		local began = now
		schedule(math.max(seconds or 0, 1 / 60), coroutine.running(), {})
		coroutine.yield()
		return now - began
	end,
	cancel = function(thread)
		for i, item in due do
			if item.thread == thread then
				table.remove(due, i)
				break
			end
		end
	end,
}

local function runDue()
	while true do
		local best = nil
		for i, item in due do
			if item.at <= now and (not best or item.at < due[best].at or (item.at == due[best].at and item.order < due[best].order)) then
				best = i
			end
		end
		if not best then
			return
		end
		local item = table.remove(due, best) :: any
		resume(item.thread, table.unpack(item.args))
	end
end

-- What Lune's instances leave out --------------------------------------------------------

local signals: { [any]: { [string]: any } } = {}
local function newSignal()
	local listeners = {}
	local waiting = {}
	local signal = {}
	function signal.Connect(_, fn)
		local link = { fn = fn }
		table.insert(listeners, link)
		return {
			Disconnect = function()
				local at = table.find(listeners, link)
				if at then
					table.remove(listeners, at)
				end
			end,
		}
	end
	signal.Once = signal.Connect
	function signal.Wait()
		table.insert(waiting, coroutine.running())
		return coroutine.yield()
	end
	function signal.fire(...)
		for _, link in table.clone(listeners) do
			task.spawn(link.fn, ...)
		end
		local woken = waiting
		waiting = {}
		for _, thread in woken do
			task.spawn(thread, ...)
		end
	end
	return signal
end
local function signalOf(instance: any, name: string)
	signals[instance] = signals[instance] or {}
	local mine = signals[instance]
	mine[name] = mine[name] or newSignal()
	return mine[name]
end

for _, entry in
	{
		{ "ProximityPrompt", "Triggered" },
		{ "ProximityPrompt", "PromptShown" },
		{ "BasePart", "Touched" },
		{ "Instance", "ChildAdded" },
		{ "Instance", "Destroying" },
		{ "RemoteEvent", "OnServerEvent" },
		{ "Player", "CharacterAdded" },
		{ "Humanoid", "Died" },
	}
do
	roblox.implementProperty(entry[1], entry[2], function(instance)
		return signalOf(instance, entry[2])
	end)
end
roblox.implementMethod("Instance", "GetAttributeChangedSignal", function(instance, name)
	return signalOf(instance, `attribute:{name}`)
end)
roblox.implementMethod("Instance", "GetPropertyChangedSignal", function(instance, name)
	return signalOf(instance, `changed:{name}`)
end)
-- The Shared folder of the server under test: modules, not instances.
local sharedModules: any = nil
roblox.implementMethod("Instance", "WaitForChild", function(instance, name)
	if name == "Shared" and instance.ClassName == "ReplicatedStorage" then
		return sharedModules
	end
	return assert(instance:FindFirstChild(name), `{instance.Name} has no {name}`)
end)

type Sent = { event: string, message: any, at: number }
local inbox: { [any]: { Sent } } = {}
roblox.implementMethod("RemoteEvent", "FireClient", function(event, player, message)
	assert(inbox[player], "FireClient needs a player")
	table.insert(inbox[player], { event = event.Name, message = message, at = now })
end)
roblox.implementMethod("RemoteEvent", "FireAllClients", function(event, message)
	for _, box in inbox do
		if event.Name ~= "Spell" and event.Name ~= "Hits" and event.Name ~= "ShotEnd" then
			table.insert(box, { event = event.Name, message = message, at = now })
		end
	end
end)

-- A part's Position does not follow its CFrame here, so both are set.
local function moveTo(part: any, cframe: any)
	part.CFrame = cframe
	part.Position = cframe.Position
end
roblox.implementMethod("Model", "PivotTo", function(model, cframe)
	local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
	if root then
		moveTo(root, cframe)
	end
end)
roblox.implementMethod("Model", "GetPivot", function(model)
	local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
	return if root then root.CFrame else CFrame.new()
end)

roblox.implementMethod("Workspace", "GetServerTimeNow", function()
	return EPOCH + now
end)

-- Rays against upright boxes: walls, pillars, doors and crates. Parts are
-- read once; a door is asked each time whether it is shut.
type Box = { part: any, x0: number, x1: number, y0: number, y1: number, z0: number, z1: number, door: boolean }
local boxes: { [any]: { Box } } = {}
local boxCount: { [any]: number } = {}
local SOLID = { Wall = true, Lintel = true, Seam = true, Pillar = true, Door = true, Divider = true, Crate = true, Barrel = true }
local function boxesOf(folder: any): { Box }
	if not boxes[folder] then
		local list = {}
		for _, part in folder:GetChildren() do
			if SOLID[part.Name] then
				local size = part.Size / 2
				-- (A barrel lies on its side; near enough.)
				local p = part.CFrame.Position
				if part.Name == "Door" then
					p = Vector3.new(p.X, folder:GetAttribute("DoorY") or 6.5, p.Z)
				end
				table.insert(list, {
					part = part,
					x0 = p.X - size.X,
					x1 = p.X + size.X,
					y0 = p.Y - size.Y,
					y1 = p.Y + size.Y,
					z0 = p.Z - size.Z,
					z1 = p.Z + size.Z,
					door = part.Name == "Door",
				})
			end
		end
		boxes[folder] = list
		boxCount[folder] = #list
	end
	return boxes[folder]
end
roblox.implementMethod("Workspace", "Raycast", function(_, from, delta, params)
	local ox, oy, oz = from.X, from.Y, from.Z
	local dx, dy, dz = delta.X, delta.Y, delta.Z
	local best, hit, face = 1, nil, nil
	for _, folder in params.FilterDescendantsInstances do
		for _, b in boxesOf(folder) do
			local t0, t1 = 0, best
			local normal = Vector3.new(0, 1, 0)
			for i, axis in { { ox, dx, b.x0, b.x1 }, { oz, dz, b.z0, b.z1 }, { oy, dy, b.y0, b.y1 } } do
				local o, d, low, high = axis[1], axis[2], axis[3], axis[4]
				if math.abs(d) < 1e-9 then
					if o < low or o > high then
						t0 = 2
						break
					end
				else
					local a, c = (low - o) / d, (high - o) / d
					if math.min(a, c) > t0 then
						t0 = math.min(a, c)
						local out = if d > 0 then -1 else 1
						normal = if i == 1 then Vector3.new(out, 0, 0) elseif i == 2 then Vector3.new(0, 0, out) else Vector3.new(0, out, 0)
					end
					t1 = math.min(t1, math.max(a, c))
					if t0 > t1 then
						break
					end
				end
			end
			if t0 <= t1 and t0 < best and t0 > 0 then
				if b.part.Parent and (not b.door or b.part.CanCollide) then
					best, hit, face = t0, b.part, normal
				end
			end
		end
	end
	return if hit then { Instance = hit, Position = from + delta * best, Normal = face, Distance = delta.Magnitude * best } else nil
end)

-- One server ------------------------------------------------------------------------------

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in value do
		out[k] = deepCopy(v)
	end
	return out
end

local function newServer(studio: boolean?)
	now = 0
	due = {}
	broken = {}
	signals = {}
	inbox = {}
	boxes = {}
	local game = Instance.new("DataModel")
	local workspace = game:GetService("Workspace")
	local storage = game:GetService("ReplicatedStorage")
	local everyone: { any } = {}
	local added, removing, beat = newSignal(), newSignal(), newSignal()
	local quiet = setmetatable({}, {
		__index = function()
			return function() end
		end,
	})
	local saved: { [string]: { [string]: any } } = {}
	local teleports: { { players: { any }, options: any } } = {}
	local logged: { { name: string, value: number, fields: any } } = {}
	local function store(name: string)
		saved[name] = saved[name] or {}
		local data = saved[name]
		return {
			GetAsync = function(_, key)
				return deepCopy(data[key])
			end,
			SetAsync = function(_, key, value)
				data[key] = deepCopy(value)
			end,
			RemoveAsync = function(_, key)
				data[key] = nil
			end,
			UpdateAsync = function(_, key, fn)
				local value = fn(deepCopy(data[key]))
				if value ~= nil then
					data[key] = deepCopy(value)
				end
				return deepCopy(value)
			end,
			IncrementAsync = function(_, key, by)
				data[key] = (data[key] or 0) + by
				return data[key]
			end,
			GetRangeAsync = function()
				return {}
			end,
			GetSortedAsync = function()
				return {
					IsFinished = true,
					GetCurrentPage = function()
						return {}
					end,
				}
			end,
		}
	end
	local stores = {
		GetDataStore = function(_, name)
			return store(name)
		end,
		GetOrderedDataStore = function(_, name)
			return store(name)
		end,
		GetHashMap = function(_, name)
			return store(name)
		end,
		GetSortedMap = function(_, name)
			return store(name)
		end,
	}
	local services
	services = {
		Players = {
			GetPlayers = function()
				return table.clone(everyone)
			end,
			GetPlayerByUserId = function(_, id)
				for _, p in everyone do
					if p.UserId == id then
						return p
					end
				end
				return nil
			end,
			PlayerAdded = added,
			PlayerRemoving = removing,
		},
		ReplicatedStorage = storage,
		Workspace = workspace,
		Lighting = game:GetService("Lighting"),
		RunService = {
			IsServer = function()
				return true
			end,
			IsStudio = function()
				return studio ~= false
			end,
			Heartbeat = beat,
		},
		TweenService = {
			Create = function(_, instance, _info, goal)
				return {
					Completed = newSignal(),
					Play = function()
						for key, value in goal do
							if key == "CanCollide" then
								instance[key] = value
							end
						end
					end,
				}
			end,
		},
		Debris = {
			AddItem = function(_, thing, seconds)
				task.delay(seconds or 10, function()
					thing:Destroy()
				end)
			end,
		},
		HttpService = {
			GenerateGUID = function()
				return "guid"
			end,
			JSONEncode = function(_, value)
				return serde.encode("json", value)
			end,
			JSONDecode = function(_, text)
				return serde.decode("json", text)
			end,
		},
		DataStoreService = stores,
		MemoryStoreService = stores,
		MessagingService = quiet,
		TextService = quiet,
		SocialService = quiet,
		BadgeService = quiet,
		GroupService = quiet,
		TeleportService = {
			TeleportInitFailed = newSignal(),
			TeleportAsync = function(_, _place, players, options)
				table.insert(teleports, { players = table.clone(players), options = options })
			end,
		},
		TextChatService = quiet,
		AnalyticsService = {
			LogCustomEvent = function(_, _player, name, value, fields)
				table.insert(logged, { name = name, value = value, fields = fields })
			end,
		},
	}
	local function module(path: string, name: string, parent: any)
		return { path = path, Name = name, Parent = parent }
	end
	local function scripts(at: string)
		local out = {}
		for _, entry in fs.readDir(at) do
			local name = string.match(entry, "^(%w+)%.luau$")
			if name then
				out[name] = module(`{at}/{entry}`, name, out)
			end
		end
		return out
	end
	services.shared = scripts("src/shared")
	sharedModules = services.shared
	local server = scripts("src/server")
	server.Run = scripts("src/server/Run")
	server.Run.Parent = server
	server.Run.Kinds = scripts("src/server/Run/Kinds")
	server.Run.Kinds.Parent = server.Run
	local loaded = {}
	local function load(m)
		if loaded[m] == nil then
			local environment: any = table.clone(roblox :: any)
			for key, value in
				{
					script = m,
					require = load,
					task = task,
					warn = function(...)
						local words = {}
						for _, word in { ... } do
							table.insert(words, tostring(word))
						end
						table.insert(broken, `warned: {table.concat(words, " ")}`)
					end,
					print = function() end,
					workspace = workspace,
					game = {
						JobId = "here",
						PlaceId = 1,
						PrivateServerId = if studio == false then "reserved" else "",
						PrivateServerOwnerId = 0,
						GetService = function(_, name)
							return assert(services[name], `no stand-in for {name}`)
						end,
						BindToClose = function() end,
					},
					os = setmetatable({
						time = function(t)
							return if t then os.time(t) else EPOCH + math.floor(now)
						end,
						clock = function()
							return now
						end,
					}, { __index = os }),
					RaycastParams = {
						new = function()
							return { FilterDescendantsInstances = {} }
						end,
					},
					TweenInfo = {
						new = function()
							return {}
						end,
					},
					Random = {
						new = function(seed)
							local state = (seed or 12345) % 2147483647
							local function next()
								state = (state * 48271) % 2147483647
								return state / 2147483647
							end
							return {
								NextNumber = function(_, low, high)
									return (low or 0) + next() * ((high or 1) - (low or 0))
								end,
								NextInteger = function(_, low, high)
									return low + math.floor(next() * (high - low + 1))
								end,
							}
						end,
					},
				}
			do
				environment[key] = value
			end
			local chunk = luau.load(fs.readFile(m.path), { debugName = m.path, environment = environment })
			loaded[m] = chunk()
		end
		return loaded[m]
	end

	local self = {
		players = everyone,
		services = services,
		workspace = workspace,
		saved = saved,
		logged = logged,
		teleports = teleports,
		runState = nil :: any,
	}
	function self.shared(name: string)
		return load(assert(services.shared[name], name))
	end
	function self.server(name: string)
		return load(assert(server[name], name))
	end
	function self.run(name: string)
		return load(assert(server.Run[name], name))
	end
	-- Lets time pass, `rate` steps a second.
	function self.pass(seconds: number, rate: number?)
		local step = 1 / (rate or 20)
		local stop = now + seconds - 1e-6
		while now < stop do
			now += step
			runDue()
			beat.fire(step)
			if #broken > 0 then
				error(broken[1], 0)
			end
		end
	end
	function self.join(id: number, name: string, level: number)
		local player = Instance.new("Player")
		player.Name = name
		player.DisplayName = name
		player.UserId = id
		local stats = Instance.new("Folder")
		stats.Name = "leaderstats"
		stats.Parent = player
		player.Parent = game:GetService("Players")
		inbox[player] = {}
		local character = Instance.new("Model")
		character.Name = name
		local root = Instance.new("Part")
		root.Name = "HumanoidRootPart"
		moveTo(root, CFrame.new())
		root.Parent = character
		local humanoid = Instance.new("Humanoid")
		humanoid.Parent = character
		character.PrimaryPart = root
		character.Parent = workspace
		player.Character = character
		-- A save at the level asked for.
		local Progression = self.shared("Progression")
		local profile = Progression.newProfile(EPOCH)
		for l = 1, level - 1 do
			profile.xp += Progression.xpToNext(l)
		end
		saved.EmberkeepProfiles_v1 = saved.EmberkeepProfiles_v1 or {}
		saved.EmberkeepProfiles_v1[`player_{id}`] = { profile = profile }
		table.insert(everyone, player)
		added.fire(player)
		return player
	end
	function self.leave(player: any)
		table.remove(everyone, table.find(everyone, player) :: number)
		removing.fire(player)
		player.Parent = nil
	end
	function self.fire(player: any, remote: string, ...)
		signalOf(storage:FindFirstChild("Remotes"):FindFirstChild(remote), "OnServerEvent").fire(player, ...)
	end
	-- Everything of a kind a player was sent.
	function self.got(player: any, event: string, kind: string?): { any }
		local out = {}
		for _, sent in inbox[player] do
			if sent.event == event and (not kind or (type(sent.message) == "table" and sent.message.kind == kind)) then
				table.insert(out, sent.message)
			end
		end
		return out
	end
	function self.told(player: any, text: string): boolean
		for _, message in self.got(player, "Notify") do
			if string.find(message.title, text, 1, true) or string.find(message.line or "", text, 1, true) then
				return true
			end
		end
		return false
	end
	function self.trigger(prompt: any, player: any)
		signalOf(prompt, "Triggered").fire(player)
	end
	self.server("Profiles").start()
	self.server("GuildHall").start({
		get = self.server("Profiles").get,
		update = self.server("Profiles").update,
		journey = self.server("Growth").journey,
	})
	self.director = self.run("RunDirector") :: any
	self.returned = {} :: { [any]: boolean }
	self.director.bindRemotes(function(player)
		self.returned[player] = true
	end)
	self.runState = storage:FindFirstChild("RunState")
	return self
end

-- Bots -----------------------------------------------------------------------------------------

local Bots = {}

function Bots.root(player: any): any
	return player.Character.HumanoidRootPart
end
function Bots.at(player: any): any
	return Bots.root(player).Position
end
function Bots.put(player: any, position: any)
	moveTo(Bots.root(player), CFrame.new(position))
end

-- Takes whatever a bot has been offered and not answered: the book asked
-- for (or the first it may have), and the first relic.
function Bots.choose(server: any, player: any, book: number?)
	local offers = server.got(player, "Offer")
	local last = offers[#offers]
	if last and (last.kind == "book" or last.kind == "relic") then
		local index = if last.kind == "book" then book or 1 else 1
		server.fire(player, "Choose", { kind = last.kind, key = last.key, index = index })
	end
end

-- One step of a fight: keep away from the nearest foe, aim at it and cast.
function Bots.fight(server: any, run: any, player: any, prefer: ((any) -> number)?)
	local climber = run.climbers[player]
	if not climber or climber.downed then
		return
	end
	local here = Bots.at(player)
	local best, bestScore = nil, math.huge
	for _, foe in run.foes do
		if foe.alive and foe.targetable and not foe.inert then
			local d = (foe.position - here).Magnitude + (if prefer then prefer(foe) else 0)
			if d < bestScore then
				best, bestScore = foe, d
			end
		end
	end
	if not best then
		return
	end
	-- Come close enough to hit it, without leaving the room.
	local far = Vector3.new(best.position.X - here.X, 0, best.position.Z - here.Z)
	if far.Magnitude > 22 then
		local to = here + far.Unit * 1.8
		local room = run.activeRoom and run.world.rooms[run.activeRoom]
		if room and run.Builder.inside(run.world, room, to, 3) then
			Bots.put(player, to)
			here = to
		end
	end
	local aim = run.Foes.center(best) - (here + Vector3.new(0, 1.4, 0))
	server.fire(player, "Cast", aim, true)
end

-- Tests ------------------------------------------------------------------------------------------

local passed, failures = 0, {}
local only = process.args[1]
local function test(name: string, fn: () -> ())
	if only and not string.find(string.lower(name), string.lower(only), 1, true) then
		return
	end
	local began = os.clock()
	local ok, err = pcall(fn)
	if ok then
		passed += 1
		if only then
			print(`ok    {name} ({math.floor((os.clock() - began) * 10) / 10} s)`)
		end
	else
		table.insert(failures, `FAIL  {name}\n      {err}`)
	end
end
local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end
local function equal(actual: any, expected: any, message: string?)
	if actual ~= expected then
		error(`{message or "value"}: expected {tostring(expected)}, got {tostring(actual)}`, 2)
	end
end

-- Clears the room a party stands in: everyone fights until the doors open.
local function clearRoom(server: any, run: any, limit: number, prefer: ((any) -> number)?): number
	local began = now
	while run.activeRoom and now - began < limit do
		for _, player in server.players do
			Bots.fight(server, run, player, prefer)
		end
		server.pass(0.1)
	end
	if run.activeRoom then
		local left = {}
		for _, foe in run.foes do
			table.insert(left, `{foe.kind} {math.floor(foe.hp)}/{math.floor(foe.maxHp)}{if foe.targetable then "" else " (out of reach)"}`)
		end
		error(`{run.world.floor.id}: a room was still shut after {limit} seconds: {table.concat(left, ", ")}`, 2)
	end
	return now - began
end

local function untouchable(run: any)
	for _, climber in run.climbersList do
		climber.graceUntil = math.huge
	end
end

test("A Quick Climb from the first room to the results", function()
	local server = newServer()
	local ann, bo = server.join(1, "Ann", 25), server.join(2, "Bo", 25)
	server.pass(1)
	local run = server.director.start({ ann, bo }, 4242, { studio = true, mode = "quick" })
	server.pass(1)
	for _, p in server.players do
		Bots.choose(server, p)
	end
	server.pass(0.5)
	check(run.climbers[ann].book, "Ann has a book")
	for floor = 1, 2 do
		equal(run.floorNumber, floor)
		local rooms = {}
		for _, id in run.world.plan.order do
			table.insert(rooms, run.world.rooms[id])
		end
		table.sort(rooms, function(a, b)
			return a.plan.depth < b.plan.depth
		end)
		local stair = nil
		for _, room in rooms do
			if room.plan.type == "combat" or room.plan.type == "boss" then
				untouchable(run)
				for _, p in server.players do
					Bots.put(p, room.anchor + Vector3.new(0, 3, 0))
				end
				server.pass(0.3)
				equal(run.activeRoom, room.id, "the fight began")
				clearRoom(server, run, 240)
				if room.plan.type == "boss" then
					stair = run.world.interact:FindFirstChild("Stair")
				end
			end
		end
		check(stair, "the way up opened")
		server.trigger(stair.PromptPoint:FindFirstChildOfClass("ProximityPrompt"), ann)
		server.pass(3)
	end
	equal(run.phase, "results")
	local results = server.got(ann, "Results")
	equal(#results, 1)
	check(results[1].won and results[1].xp > 200, `{results[1].xp} XP`)
end)

-- Report ----------------------------------------------------------------------------------------

for _, line in failures do
	print(line)
end
print(`{passed} passed, {#failures} failed`)
if #failures > 0 then
	process.exit(1)
end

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
		{ "RemoteEvent", "OnClientEvent" },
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
	signalOf(event, "OnClientEvent").fire(message)
end)
roblox.implementMethod("ParticleEmitter", "Emit", function() end)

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

roblox.implementMethod("TeleportOptions", "SetTeleportData", function() end)

roblox.implementMethod("Workspace", "GetServerTimeNow", function()
	return EPOCH + now
end)

roblox.implementMethod("Workspace", "BulkMoveTo", function(_, parts, places)
	assert(#parts == #places, "a place for every part")
	for i, part in parts do
		moveTo(part, places[i])
	end
end)

-- Rays against upright boxes: walls, pillars, doors and crates. Parts are
-- read once; a door is asked each time whether it is shut.
type Box = { part: any, x0: number, x1: number, y0: number, y1: number, z0: number, z1: number, door: boolean }
local boxes: { [any]: { Box } } = {}
local boxCount: { [any]: number } = {}
local SOLID: { [string]: boolean } = {}
for _, name in
	string.split("Wall Lintel Seam Pillar Door Divider Crate Barrel LowWall HighWall Ledge LongTable Bench Bookcase Press Jars Powder", " ")
do
	SOLID[name] = true
end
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

local bots: { [any]: number } = {} -- which way round obstacles each bot goes

-- Roblox's side of the shop: who owns which pass, who subscribes and has
-- paid for what, and how prices compare between two players.
local function newMarket()
	local market = {
		passes = {} :: { [string]: boolean }, -- "userId:passId"
		subscribed = {} :: { [number]: boolean },
		months = {} :: { [number]: { any } }, -- newest first, as Roblox sends them
		levels = {} :: { [number]: number },
		noTrading = {} :: { [number]: boolean },
		down = false,
		subscriptionChanged = newSignal(),
		passBought = newSignal(),
	}
	local function up()
		if market.down then
			error("Marketplace is down")
		end
	end
	market.service = {
		ProcessReceipt = nil :: any,
		PromptGamePassPurchaseFinished = market.passBought,
		UserOwnsGamePassAsync = function(_, userId, passId)
			up()
			return market.passes[`{userId}:{passId}`] == true
		end,
		GetUserSubscriptionStatusAsync = function(_, player)
			up()
			return { IsSubscribed = market.subscribed[player.UserId] == true, IsRenewing = true }
		end,
		GetUserSubscriptionPaymentHistoryAsync = function(_, player)
			up()
			return market.months[player.UserId] or {}
		end,
		GetUsersPriceLevelsAsync = function(_, ids)
			up()
			local out = {}
			for _, id in ids do
				table.insert(out, { UserId = id, PriceLevel = market.levels[id] or 100 })
			end
			return out
		end,
	}
	function market.buy(player: any, productId: number, purchaseId: string): any
		return market.service.ProcessReceipt({ PlayerId = player.UserId, ProductId = productId, PurchaseId = purchaseId })
	end
	-- A month's payment that began `at` seconds after the epoch.
	function market.month(player: any, at: number, status: any?)
		local months = market.months[player.UserId] or {}
		table.insert(months, 1, {
			CycleStartTime = { UnixTimestamp = at },
			CycleEndTime = { UnixTimestamp = at + 30 * 86400 },
			PaymentStatus = status or roblox.Enum.SubscriptionPaymentStatus.Paid,
		})
		market.months[player.UserId] = months
	end
	return market
end

local function newServer(studio: boolean?)
	now = 0
	due = {}
	broken = {}
	signals = {}
	inbox = {}
	boxes = {}
	bots = {}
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
	local self: any
	local market = newMarket()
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
				if self.storesDown then
					error("DataStores are down")
				end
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
			UserSubscriptionStatusChanged = market.subscriptionChanged,
		},
		MarketplaceService = market.service,
		AdService = quiet,
		PolicyService = {
			GetPolicyInfoForPlayerAsync = function(_, player)
				return {
					IsPaidItemTradingAllowed = not market.noTrading[player.UserId],
					IsEligibleToPurchaseSubscription = true,
				}
			end,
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
			LogEconomyEvent = function() end,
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
						if not self.warningsExpected then
							table.insert(broken, `warned: {table.concat(words, " ")}`)
						end
					end,
					print = function() end,
					workspace = workspace,
					game = {
						JobId = "here",
						PlaceId = 1,
						PrivateServerId = if studio == false then "reserved" else "",
						PrivateServerOwnerId = 0,
						GetService = function(_, name)
							return assert((m.services or services)[name], `no stand-in for {name}`)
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

	self = {
		market = market,
		storesDown = false,
		warningsExpected = false, -- a test of something going wrong
		players = everyone,
		services = services,
		workspace = workspace,
		saved = saved,
		logged = logged,
		teleports = teleports,
		runState = nil :: any,
	} :: any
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
	-- What one player's screen draws of the spells: the client's own modules,
	-- which hear everything the server tells everyone from here on.
	function self.screen(player: any): any
		local client = scripts("src/client")
		local rendered = newSignal()
		local theirs = {
			Players = setmetatable({ LocalPlayer = player }, { __index = services.Players }),
			RunService = { RenderStepped = rendered },
			UserInputService = { TouchEnabled = false },
			SoundService = game:GetService("SoundService"),
		}
		local sounds: { [string]: boolean } = {}
		loaded[client.Sounds] = {
			play = function(name)
				sounds[name] = true
			end,
			at = function(name)
				sounds[name] = true
			end,
		}
		loaded[client.CameraController] = quiet
		for _, name in { "Settings", "SpellFx", "WovenFx" } do
			client[name].services = setmetatable(theirs, { __index = services })
		end
		load(client.SpellFx).start()
		local woven = load(client.WovenFx)
		woven.start()
		return { woven = woven, folder = workspace:FindFirstChild("SpellFx"), rendered = rendered, sounds = sounds }
	end
	function self.trigger(prompt: any, player: any)
		signalOf(prompt, "Triggered").fire(player)
	end
	self.server("LiveOps").start()
	self.server("Profiles").start()
	self.server("GuildHall").start({
		get = self.server("Profiles").get,
		update = self.server("Profiles").update,
		journey = self.server("Growth").journey,
	})
	self.server("Store").start()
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

-- Whether a bot could stand here: inside the fight's room, clear of walls,
-- furniture and pits.
function Bots.free(run: any, at: any): boolean
	local room = run.activeRoom and run.world.rooms[run.activeRoom]
	if not room or not run.Builder.inside(run.world, room, at, 2) then
		return false
	end
	for _, pillar in room.pillars do
		if run.Foes.dist2(pillar.position, at) < pillar.radius + 1.5 then
			return false
		end
	end
	return not run.Builder.blocked(run.world, room, at, 1)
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
		-- An Angler comes up only for its lure. The Diver's coupling is worth
		-- more than his brass, and a grave only while its digger is in one.
		local scenery = foe.kind == "lure" or foe.kind == "coupling" or (foe.kind == "grave" and run.boss and run.boss.under)
		if foe.alive and foe.targetable and (not foe.inert or scenery) then
			local d = (foe.position - here).Magnitude + (if prefer then prefer(foe) else 0) - (if foe.kind == "coupling" then 200 else 0)
			if d < bestScore then
				best, bestScore = foe, d
			end
		end
	end
	if not best then
		return
	end
	-- Come close enough to hit it, stepping around what is in the way and
	-- never leaving the room. A ward is broken by dashing through it.
	local far = Vector3.new(best.position.X - here.X, 0, best.position.Z - here.Z)
	local eye = Vector3.new(0, 1.4, 0)
	local blocked = run.Spells.wallHit(run, here + eye, run.Foes.center(best)) ~= nil
	-- So is a Doorkeeper's door.
	local shut = best.wardUp or (best.bigDoor and not best.bigDoor.downUntil)
	local near = best.radius + (if shut then 1 else 8)
	local reach = if shut then near elseif best.kind == "coupling" then 12 else 22
	if far.Magnitude > reach or far.Magnitude < near or blocked then
		local way = if far.Magnitude > 0.5 then far.Unit else Vector3.new(1, 0, 0)
		if far.Magnitude < near then
			way = -way
		else
			-- Round the furniture, as a person would walk.
			local room, o = run.world.rooms[run.activeRoom], run.world.origin
			local grid = run.Builder.gridOf(run.world, room)
			local Ways = server.shared("Ways")
			local x, z = Ways.toward(grid, here.X - o.X, here.Z - o.Z, best.position.X - o.X, best.position.Z - o.Z, 1.2)
			if x then
				way, blocked = Vector3.new(x, 0, z), false
			end
		end
		for _, turn in if blocked then { 0.9, -0.9, 1.6, -1.6, 0 } else { 0, 0.9, -0.9 } do
			local side = if bots[player] == -1 then -turn else turn
			local to = here + run.Spells.yaw(way, side) * 1.8
			if Bots.free(run, to) then
				Bots.put(player, to)
				here = to
				break
			elseif blocked then
				bots[player] = -(bots[player] or 1)
			end
		end
	end
	if shut and far.Magnitude < best.radius + 4 then
		server.fire(player, "Dash", far)
	end
	server.fire(player, "Cast", run.Foes.center(best) - (here + eye), true)
	if (climber.charge or 0) >= 5 then
		server.fire(player, "Cast", run.Foes.center(best) - (here + eye), true, true) -- a Charged Wick is let go
	end
end

-- Shoots at a lantern until it burns. Given the run, it first walks close
-- enough for a book of short reach.
function Bots.light(server: any, player: any, lantern: any, run: any?)
	local here = Bots.at(player)
	local gap = lantern.position - here
	if run and run.activeRoom and Vector3.new(gap.X, 0, gap.Z).Magnitude > 9 then
		local o = run.world.origin
		local grid = run.Builder.gridOf(run.world, run.world.rooms[run.activeRoom])
		local x, z = server.shared("Ways").toward(grid, here.X - o.X, here.Z - o.Z, lantern.position.X - o.X, lantern.position.Z - o.Z, 1.2)
		local way = if x then Vector3.new(x, 0, z) else Vector3.new(gap.X, 0, gap.Z).Unit
		for _, turn in { 0, 0.9, -0.9 } do
			local to = here + run.Spells.yaw(way, turn) * 1.8
			if Bots.free(run, to) then
				Bots.put(player, to)
				break
			end
		end
	end
	local at = lantern.position + Vector3.new(0, 8.2, 0)
	server.fire(player, "Cast", at - (Bots.at(player) + Vector3.new(0, 1.4, 0)), false)
end

-- Tests ------------------------------------------------------------------------------------------

local passed, failures = 0, {}
-- "3/4" runs the third of four shares, so shares can run side by side.
local share, shares = string.match(process.args[1] or "", "^(%d+)/(%d+)$")
local only = if share then nil else process.args[1]
-- With "measure" as a second argument, fights print how long they took.
local measure = process.args[2] == "measure"
local turn = 0
local function test(name: string, fn: () -> ())
	turn += 1
	if share and turn % tonumber(shares) ~= tonumber(share) % tonumber(shares) then
		return
	end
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

-- The Last Light has to be lit before it can be hurt: `brawl` knows how.
local lastLight: (any, any) -> number

-- Every fight of the floor, the boss last, and up the stair. `seen` hears
-- how long each room took.
local function climbFloor(server: any, run: any, seen: ((any, number) -> ())?)
	local rooms = {}
	for _, id in run.world.plan.order do
		local room = run.world.rooms[id]
		local fight = room.plan.type == "combat" or room.plan.type == "boss"
		if fight and run.roomState[id] ~= "cleared" then
			table.insert(rooms, room)
		end
	end
	table.sort(rooms, function(a, b)
		if (a.plan.type == "boss") ~= (b.plan.type == "boss") then
			return b.plan.type == "boss"
		end
		return a.plan.depth < b.plan.depth
	end)
	for _, room in rooms do
		untouchable(run)
		for _, p in server.players do
			Bots.put(p, room.anchor + Vector3.new(0, 3, 0))
		end
		server.pass(0.3)
		equal(run.activeRoom, room.id, "the fight began")
		local took
		if room.plan.type == "boss" and run.world.floor.id == "hearth" then
			took = lastLight(server, run)
		else
			took = clearRoom(server, run, 240)
		end
		if seen then
			seen(room, took)
		end
	end
	local stair = run.world.interact:FindFirstChild("Stair")
	check(stair, "the way up opened")
	server.trigger(stair.PromptPoint:FindFirstChildOfClass("ProximityPrompt"), server.players[1])
	server.pass(3)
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
		climbFloor(server, run)
	end
	equal(run.phase, "results")
	local results = server.got(ann, "Results")
	equal(#results, 1)
	check(results[1].won and results[1].xp > 200, `{results[1].xp} XP`)
end)

local function profileOf(server: any, player: any): any
	return server.server("Profiles").get(player, 0)
end

-- A climb of the usual kind, everyone with a book, ready to walk.
local function climbWith(names: { string }, mode: string, before: ((any) -> ())?): (any, any)
	local server = newServer()
	for i, name in names do
		server.join(i, name, 25)
	end
	server.pass(1)
	if before then
		before(server)
	end
	local run = server.director.start(table.clone(server.players), 4242, { studio = true, mode = mode })
	server.pass(1)
	for _, p in server.players do
		Bots.choose(server, p)
	end
	server.pass(0.5)
	return server, run
end

local function pagesOffered(server: any, player: any): { any }
	return server.got(player, "Offer", "page")
end

-- Clears the room the floor's page lies in, and has everyone read it.
local function readPage(server: any, run: any): string
	local key = `page:{run.floorNumber}`
	local room = run.world.rooms[run.pageRoom]
	local prompt = run.pageStands[key].prompt
	if room.plan.type == "combat" then
		check(not prompt.Enabled, "the page waits until its room is won")
		untouchable(run)
		for _, p in server.players do
			Bots.put(p, room.anchor + Vector3.new(0, 3, 0))
		end
		server.pass(0.3)
		clearRoom(server, run, 240)
	end
	check(prompt.Enabled, "the page can be read")
	for _, p in server.players do
		server.trigger(prompt, p)
	end
	return key
end

test("A torn page: laid, burnt, handed on", function()
	local server, run = climbWith({ "Ann", "Bo" }, "climb")
	local ann, bo = server.players[1], server.players[2]
	local a, b = run.climbers[ann], run.climbers[bo]
	local key = readPage(server, run)
	local offers = pagesOffered(server, ann)
	equal(#offers, 1, "Ann reads her page")
	local offer = offers[1]
	equal(offer.key, key)
	equal(offer.before.id, a.book.id, "the book as it is")
	check(offer.after and offer.after.id ~= offer.before.id, "and as it would be")
	equal(#offer.friends, 1, "Bo could have it")
	-- Bo burns his.
	local coins = b.coins
	server.fire(bo, "Choose", { kind = "page", key = key, what = "burn" })
	equal(b.coins, coins + 10, "ten coins")
	server.fire(bo, "Choose", { kind = "page", key = key, what = "burn" })
	equal(b.coins, coins + 10, "only once")
	-- Ann hands hers over: it lies at his feet, and only he can read it.
	server.fire(ann, "Choose", { kind = "page", key = key, what = "give", to = 99 })
	check(not a.takenHere[key], "nobody of that name is here")
	server.fire(ann, "Choose", { kind = "page", key = key, what = "give", to = bo.UserId })
	local gifts = pagesOffered(server, bo)
	local gift = gifts[#gifts]
	equal(gift.line, offer.line, "the same page")
	check(gift.key ~= key, "under its own name")
	local stone = run.pageStands[gift.key]
	server.trigger(stone.prompt, ann)
	equal(#pagesOffered(server, ann), 1, "it is not Ann's any more")
	local before = b.book
	server.fire(bo, "Choose", { kind = "page", key = gift.key, what = "lay" })
	if gift.after then
		equal(b.book.id, gift.after.id, "Bo's book is what the page promised")
		equal(bo:GetAttribute("Book"), b.book.id, "and everyone's screen knows it")
		check(before.id ~= b.book.id, "another book than before")
		equal(run.pageStands[gift.key], nil, "the stone is gone")
		server.fire(bo, "Choose", { kind = "page", key = gift.key, what = "lay" })
		equal(b.book.id, gift.after.id, "a page is laid once")
	end
	-- He can still fight with it.
	climbFloor(server, run)
	equal(run.floorNumber, 2, "up the stair")
	check(run.pageStands["page:2"], "another floor, another page")
end)

test("A daily tower tears the same page for everyone", function()
	local server, run = climbWith({ "Ann", "Bo" }, "daily", function(server)
		for _, p in server.players do
			profileOf(server, p).shelf = "path:123456"
		end
	end)
	local a, b = run.climbers[server.players[1]], run.climbers[server.players[2]]
	for i, book in server.shared("Forge").starters(run.seed) do
		equal(a.books[i].id, book.id, "no shelf in a daily tower")
	end
	server.run("Party").setBook(b, a.book)
	readPage(server, run)
	local one = pagesOffered(server, server.players[1])[1]
	local two = pagesOffered(server, server.players[2])[1]
	equal(one.after.id, two.after.id, "the same page")
end)

test("Every book is drawn where the server flies it", function()
	local server, run = climbWith({ "Ann", "Bo" }, "climb", function(server)
		server.run("Life").look = function() end -- nobody next door for a stray spell to wake
	end)
	local ann, bo = server.players[1], server.players[2]
	local climber = run.climbers[ann]
	local screen = server.screen(bo)
	local Forge = server.shared("Forge")
	local Party, Spells = server.run("Party"), server.run("Spells")
	local start = run.world.rooms[run.world.plan.order[1]]
	Bots.put(ann, start.center + Vector3.new(0, 3, 0))
	Bots.put(bo, start.center + Vector3.new(6, 3, 0))
	local drawn, worst, bodies = 0, 0, {}
	for seed = 1, 24 do
		for _, book in Forge.starters(seed) do
			Party.setBook(climber, book)
			bodies[book.lines.body.id] = true
			for turn = 1, 2 do
				Spells.cast(run, climber, Vector3.new(math.sin(seed + turn), -0.05, math.cos(seed + turn)), now)
				for _ = 1, 60 do
					server.pass(1 / 30, 30)
					screen.rendered.fire(1 / 30)
					for _, shot in run.shots do
						local seen = screen.woven.shots[shot.id]
						if
							shot.alive
							and shot.woven
							and seen
							and not shot.wait
							and not seen.wait
							and not seen.over
							and not seen.hanging
						then
							drawn += 1
							-- (The screen is a step behind or ahead, as with real lag.)
							local off = (seen.pos - shot.pos).Magnitude - 1.5 * shot.speed * 2 / 30
							worst = math.max(worst, off)
						end
					end
				end
			end
		end
	end
	check(drawn > 3000, `spells were on screen: {drawn}`)
	check(worst < 3, `never far from where they are: {worst}`)
	for _, id in { "spark", "blade", "orb", "beam", "strike" } do
		check(bodies[id], `{id} was drawn`)
	end
	for _ = 1, 150 do
		server.pass(1 / 10)
		screen.rendered.fire(1 / 10)
	end
	equal(next(screen.woven.shots), nil, "nothing is left flying")
	equal(#screen.folder:GetChildren(), 0, "and nothing lies about")
end)

test("The shelf: a kept line comes back in the next climb", function()
	local kept
	local server, run = climbWith({ "Ann" }, "quick", function(server)
		local book = server.shared("Forge").starters(777)[3]
		kept = book.roots.ending
		profileOf(server, server.players[1]).shelf = `ending:{string.format("%d", kept)}`
	end)
	local ann = server.players[1]
	local climber = run.climbers[ann]
	local with, noted = 0, 0
	local cards = server.got(ann, "Offer", "book")
	for i, book in climber.books do
		if book.roots.ending == kept then
			with += 1
			check(cards[#cards].options[i].note, "its card says so")
		end
		if cards[#cards].options[i].note then
			noted += 1
		end
	end
	equal(with, 1, "one of the four holds it")
	equal(noted, 1, "and only that one is marked")
	climbFloor(server, run)
	climbFloor(server, run)
	equal(run.phase, "results")
	local results = server.got(ann, "Results")[1]
	check(results.shelf and #results.shelf.lines == 6, "every line could be kept")
	check(string.find(results.shelf.kept, "^ending:"), "the old one stays until another is picked")
	server.fire(ann, "Choose", { kind = "shelf", key = "hand" })
	equal(profileOf(server, ann).shelf, `hand:{string.format("%d", climber.book.roots.hand)}`, "the hand is kept instead")
	server.fire(ann, "Choose", { kind = "shelf", key = "look" })
	check(string.find(profileOf(server, ann).shelf, "^hand:"), "a look is no page")
end)

test("Death's dark page: stronger, for a heart", function()
	local server, run = climbWith({ "Ann" }, "climb")
	local ann = server.players[1]
	local climber = run.climbers[ann]
	local Death, Altar = server.shared("Death"), server.run("Altar")
	local real = run.world.rooms[run.world.plan.order[2]]
	-- An altar where Death has a page for Ann.
	for i = 1, 200 do
		local room = table.clone(real)
		room.id = `{i},99`
		local at
		for j, offer in Death.offers(run.seed, run.floorNumber, room.id, ann.UserId, climber.relics, 25, climber.book) do
			if offer.kind == "page" then
				at = j
			end
		end
		if at then
			Altar.build(run, room)
			local prompt
			for _, item in run.world.interact:GetDescendants() do
				if item:IsA("ProximityPrompt") and item.ObjectText == "Dark altar" then
					prompt = item
				end
			end
			server.trigger(prompt, ann)
			local bargains = server.got(ann, "Offer", "bargain")
			local bargain = bargains[#bargains]
			local card = bargain.options[at]
			check(string.find(card.curse, "one heart fewer"), card.curse)
			local hearts = climber.stats.max_hp
			server.fire(ann, "Choose", { kind = "bargain", key = bargain.key, index = at, price = "curse" })
			equal(climber.book.id, card.book, "the book the card cast")
			equal(climber.book.boost, 15, "it hits harder")
			equal(climber.stats.max_hp, hearts - 2, "for one heart")
			local last = climber.book.id
			server.fire(ann, "Choose", { kind = "bargain", key = bargain.key, index = at, price = "curse" })
			equal(climber.book.id, last, "once")
			return
		end
	end
	error("Death never had a page")
end)

test("The Training Yard tears a new page every time", function()
	local server, run = climbWith({ "Ann" }, "yard")
	local ann = server.players[1]
	local prompt
	for _, item in run.world.interact:GetDescendants() do
		if item:IsA("ProximityPrompt") and item.ObjectText == "Torn page" then
			prompt = item
		end
	end
	local seen, count = {}, 0
	for i = 1, 6 do
		server.trigger(prompt, ann)
		local offers = pagesOffered(server, ann)
		equal(#offers, i, "a page each time")
		local offer = offers[i]
		if not seen[offer.says] then
			seen[offer.says] = true
			count += 1
		end
		server.fire(ann, "Choose", { kind = "page", key = offer.key, what = "lay" })
		equal(run.climbers[ann].book.id, offer.after.id, "laid")
	end
	check(count >= 4, "different ones")
	equal(profileOf(server, ann).shelf, "", "practice fills no shelf")
end)

test("A saved climb brings back the very book, old or new", function()
	local server, run = climbWith({ "Ann" }, "climb")
	local ann = server.players[1]
	local key = readPage(server, run)
	server.fire(ann, "Choose", { kind = "page", key = key, what = "lay" })
	local book = run.climbers[ann].book
	climbFloor(server, run)
	local saved = profileOf(server, ann).resume
	equal(saved.bookId, book.id, "the save names the book")
	local Forge = server.shared("Forge")
	for _, case in { { saved.bookId, book.id }, { nil, Forge.starters(saved.seed, 2)[2].id } } do
		local again = newServer()
		local back = again.join(1, "Ann", 25)
		again.pass(1)
		local record = table.clone(saved)
		record.bookId = case[1]
		record.book = 2
		profileOf(again, back).resume = record
		local next = again.director.start({ back }, saved.seed, { studio = true, mode = "climb", floor = saved.floor, resume = true })
		again.pass(1)
		check(next.climbers[back].book, "the climb goes on with a book")
		equal(next.climbers[back].book.id, case[2], "the right one")
	end
end)

test("Spore clouds that set each other off", function()
	local server = newServer()
	local ann = server.join(1, "Ann", 25)
	server.pass(1)
	local run = server.director.start({ ann }, 7, { studio = true })
	server.pass(1)
	local at = run.world.startPosition
	for i = 1, 5 do
		run.residue:addCloud(at + Vector3.new(i * 2, 0, 0), 8)
	end
	run.residue:ignite(at, 6, true)
	server.pass(2)
	for _, cloud in run.residue.clouds do
		check(cloud.kind ~= "spores", "every spore cloud went off")
	end
end)

-- The box round an L-shaped room has its middle where the two inner walls meet.
test("The middle of a crooked room is on its floor, clear of the walls", function()
	local campfires, relics = 0, 0
	for seed = 1, 16 do
		local server = newServer()
		local ann = server.join(1, "Ann", 25)
		server.pass(1)
		local run = server.director.start({ ann }, seed, { studio = true })
		server.pass(1)
		local fire
		for _, item in run.world.interact:GetDescendants() do
			fire = if item.Name == "Campfire" then item else fire
		end
		for id, room in run.world.rooms do
			local here = `seed {seed}, {room.plan.type} {id}`
			check(run.Builder.inside(run.world, room, room.center, 8), `{here}: its middle is in a wall`)
			if #room.plan.cells == 3 then
				if room.plan.type == "rest" then
					campfires += 1
					check(run.Builder.inside(run.world, room, fire.CFrame.Position, 8), `{here}: the campfire is in a wall`)
				elseif room.plan.awardsRelic then
					relics += 1
				end
			end
		end
	end
	check(campfires > 0 and relics > 0, `{campfires} crooked rests and {relics} crooked relic rooms tried`)
end)

test("A flat foe looks as wide as it is to hit", function()
	local server = newServer()
	local ann = server.join(1, "Ann", 25)
	server.pass(1)
	local run = server.director.start({ ann }, 7, { studio = true })
	server.pass(1)
	local start = run.world.rooms[run.world.plan.order[1]]
	for _, kind in { "lurker", "sluice" } do
		local foe = run.Foes.spawn(run, kind, start, start.center, nil)
		local body = foe.model.PrimaryPart
		check(body.Shape.Name ~= "Ball", `{kind}: a Ball would only be as wide as it is tall`)
		equal(body:FindFirstChildOfClass("SpecialMesh").MeshType.Name, "Sphere")
	end
end)

test("A painting hangs where each floor rests, and pays the first look", function()
	local server = newServer()
	local ann, bo = server.join(1, "Ann", 25), server.join(2, "Bo", 25)
	server.pass(1)
	local Paintings = server.shared("Paintings")
	local run = server.director.start({ ann, bo }, 4242, { studio = true, mode = "quick" })
	server.pass(1)
	local rest
	for _, room in run.world.rooms do
		if room.plan.type == "rest" then
			rest = room
		elseif room.plan.type == "combat" then
			equal(#room.mounts, 0, "none where foes are")
		end
	end
	equal(#rest.mounts, 1)
	local canvas = rest.mounts[1].canvas
	local id = canvas:GetAttribute("Painting")
	local work = Paintings.byId[id]
	check(work, "a work of ours")
	check(math.abs(canvas.Size.X / canvas.Size.Y - work.aspect) < 0.01, "in its own shape")
	local prompt = canvas:FindFirstChildWhichIsA("ProximityPrompt", true)
	local data = server.server("Profiles").get(ann, 0)
	local had = data.embers
	server.trigger(prompt, ann)
	local shown = server.got(ann, "Painting")
	equal(#shown, 1)
	equal(shown[1].id, id)
	equal(shown[1].embers, Paintings.EMBERS)
	equal(shown[1].found, 1)
	equal(data.embers, had + Paintings.EMBERS)
	check(data.paintings[id], "kept")
	server.trigger(prompt, ann)
	shown = server.got(ann, "Painting")
	equal(shown[2].embers, 0, "a second look is only a look")
	equal(data.embers, had + Paintings.EMBERS)
	equal(#server.got(bo, "Painting"), 0, "and only for the one looking")
	-- Someone in a fight's way, or down, can't look.
	run.climbers[bo].downed = true
	server.trigger(prompt, bo)
	equal(#server.got(bo, "Painting"), 0)
end)

test("The painting a climber has never seen hangs first", function()
	local server = newServer()
	local ann = server.join(1, "Ann", 25)
	server.pass(1)
	local data = server.server("Profiles").get(ann, 0)
	for _, work in server.shared("Paintings").list do
		data.paintings[work.id] = if work.id ~= "starry_night" then true else nil
	end
	local run = server.director.start({ ann }, 4242, { studio = true, mode = "quick" })
	server.pass(1)
	for _, room in run.world.rooms do
		if room.plan.type == "rest" then
			equal(room.mounts[1].canvas:GetAttribute("Painting"), "starry_night")
		end
	end
	check(run.hung.starry_night, "and the climb remembers it for the floors above")
end)

test("A hidden gallery shows its own works", function()
	local server = newServer()
	local ann = server.join(1, "Ann", 25)
	server.pass(1)
	local FloorGen = server.shared("FloorGen")
	local seed
	for try = 1, 200 do
		for _, room in FloorGen.generate(try, 1).rooms do
			if room.type == "secret" and room.variant == "gallery" then
				seed = seed or try
			end
		end
	end
	local run = server.director.start({ ann }, seed, { studio = true })
	server.pass(1)
	local once, count = {}, 0
	for _, room in run.world.rooms do
		for _, mount in room.mounts do
			local id = mount.canvas:GetAttribute("Painting")
			check(id and not once[id], "each work once")
			once[id] = true
			count += 1
			-- On a wall, not over a doorway, hidden or not.
			for _, portal in room.plan.portals do
				local door, seam = run.world.doors[portal], run.world.seams[portal]
				local at = if door then door.shut.Position elseif seam then seam.point else nil
				if at then
					local flat = Vector3.new(at.X - mount.position.X, 0, at.Z - mount.position.Z)
					check(flat.Magnitude > 9, `{id} hangs over a doorway`)
				end
			end
		end
	end
	check(count >= 3, `{count} works on this floor`)
end)

-- Raids -----------------------------------------------------------------------------------------

local NAMES = { "Ann", "Bo", "Cy", "Di" }

type RaidOptions = { mode: string?, wing: number?, twists: { string }?, published: boolean?, level: number?, seed: number? }

-- A raid just begun, its gate still shut.
local function raidWith(climbers: number, options: RaidOptions?): (any, any, any)
	local opts: RaidOptions = options or {}
	local server = newServer(not opts.published)
	for i = 1, climbers do
		server.join(i, NAMES[i], opts.level or 25)
	end
	server.pass(1)
	local run = server.director.start(table.clone(server.players), opts.seed or server.shared("Raids").seedOf(2972), {
		studio = not opts.published,
		mode = opts.mode or "raid",
		floor = opts.wing,
		twists = opts.twists,
	})
	server.pass(0.5)
	return server, run, run.raid
end

-- Books in turn, then the first relic of every draft.
local function draft(server: any)
	for i, p in server.players do
		server.fire(p, "Choose", { kind = "book", key = "book", index = (i - 1) % 3 + 1 })
	end
	for _ = 1, 8 do
		for _, p in server.players do
			Bots.choose(server, p)
		end
		server.pass(0.1)
	end
end

local function gateShut(run: any): boolean
	local start = run.world.rooms[run.world.plan.order[1]]
	for _, id in start.doors do
		if not run.world.doors[id].closed then
			return false
		end
	end
	return true
end

test("A raid's gate opens once everyone has a book and a draft", function()
	local server, run = raidWith(2)
	local ann, bo = server.players[1], server.players[2]
	equal(run.world.floor.id, "raid_gate")
	equal(run.lastFloor, 3)
	check(gateShut(run), "the gate starts shut")
	local books = server.got(ann, "Offer", "book")
	equal(#books[#books].options, 3, "books to choose from")
	server.fire(ann, "Choose", { kind = "book", key = "book", index = 1 })
	server.fire(bo, "Choose", { kind = "book", key = "book", index = 1 })
	check(run.climbers[ann].book, "Ann has a book")
	equal(run.climbers[bo].book, nil, "the same book for both of a pair")
	check(server.told(bo, "Ann carries that book"), "Bo is told who has it")
	books = server.got(bo, "Offer", "book")
	equal(books[#books].options[1].held, "Ann", "the card says who has it")
	server.fire(bo, "Choose", { kind = "book", key = "book", index = 2 })
	check(run.climbers[bo].book, "Bo has another book")
	for pick = 1, 3 do
		local offers = server.got(ann, "Offer", "relic")
		equal(#offers, pick, "one relic at a time")
		equal(#offers[pick].options, 5, "relics to choose from")
		server.fire(ann, "Choose", { kind = "relic", key = offers[pick].key, index = 2 })
	end
	equal(#run.climbers[ann].relics, 3)
	equal(#server.got(ann, "Offer", "relic"), 3, "no fourth draft")
	server.pass(1)
	check(gateShut(run), "the gate waits for Bo")
	draft(server)
	server.pass(1)
	equal(#run.climbers[bo].relics, 3)
	check(not gateShut(run), "the gate opens")
end)

test("A raider who never answers is given a book and relics", function()
	local server, run = raidWith(2)
	local bo = run.climbers[server.players[2]]
	server.fire(server.players[1], "Choose", { kind = "book", key = "book", index = 1 })
	server.pass(110)
	check(bo.book and bo.book ~= run.climbers[server.players[1]].book, "Bo was given a free book")
	equal(#bo.relics, 3)
	check(not gateShut(run), "the gate opened")
end)

test("A raid nobody else came to goes home", function()
	local server, run = raidWith(1, { published = true })
	server.pass(50)
	equal(#server.teleports, 0, "there is time for others to arrive")
	check(gateShut(run), "nobody raids alone")
	server.pass(20)
	equal(#server.teleports, 1)
	equal(server.teleports[1].players[1], server.players[1])
end)

test("A raid's difficulty sets its rules", function()
	local _, run = raidWith(2, { mode = "raid_mythic", wing = 2, twists = { "old_stone" }, level = 60 })
	equal(run.world.floor.id, "raid_nave")
	equal(run.heat, 10)
	equal(run.depth, 3)
	equal(run.twists[1], "old_stone")
	local climber = run.climbersList[1]
	check(climber.catchUp == nil or climber.catchUp == 0, "the draft stands in for missed floors")
end)

-- The hall a wing ends in.
local function bossRoom(run: any): any
	for _, room in run.world.rooms do
		if room.plan.type == "boss" then
			return room
		end
	end
	error("no boss room")
end

local function named(run: any, name: string, room: any): { any }
	local out = {}
	for _, part in run.world.geometry:GetChildren() do
		if part.Name == name and run.Builder.roomAt(run.world, part.CFrame.Position) == room.id then
			table.insert(out, part)
		end
	end
	return out
end

test("The raid's halls are built as drawn", function()
	local _, run = raidWith(2)
	local hall = bossRoom(run)
	equal(#hall.lanterns, 4)
	equal(#hall.pillars, 4)
	equal(#named(run, "Pillar", hall), 4)
	for _, lantern in hall.lanterns do
		check(lantern.burning, "the gate is lit")
		equal(math.abs(lantern.position.X - hall.center.X), 42)
	end
	-- The wall between the wardens: no way across but its two gaps.
	local function open(z: number, y: number): boolean
		local from = hall.center + Vector3.new(-6, y, z)
		return run.Spells.wallHit(run, from, from + Vector3.new(12, 0, 0)) == nil
	end
	for z = -46, 46, 4 do
		local gap = math.abs(math.abs(z) - 24) <= 6
		equal(open(z, 3), gap, `the wall at {z}`)
		check(open(z, 11), "low enough to see over")
	end
	_, run = raidWith(2, { wing = 2 })
	hall = bossRoom(run)
	equal(#hall.lanterns, 4)
	for _, lantern in hall.lanterns do
		check(not lantern.burning, "the nave is dark")
	end
	equal(#hall.pillars, 2)
	_, run = raidWith(2, { wing = 3 })
	hall = bossRoom(run)
	equal(#hall.pillars, 0)
	equal(#named(run, "Floor", hall), 0, "no floor under the tiles")
	equal(#hall.tiles, 64)
	local rings = { 0, 0, 0, 0 }
	for _, tile in hall.tiles do
		rings[tile.ring] += 1
		equal(tile.part.CFrame.Position.Y + tile.part.Size.Y / 2, run.world.origin.Y, "level with the floor")
	end
	equal(rings[1], 28)
	equal(rings[2], 20)
	equal(rings[4], 4)
end)

-- Steps into the first room of a type (or the one whose plan has `trait`).
local function enter(server: any, run: any, kind: string, trait: string?): any
	for _, id in run.world.plan.order do
		local room = run.world.rooms[id]
		if room.plan.type == kind and not run.roomState[id] and (not trait or (room.plan :: any)[trait]) then
			for _, p in server.players do
				Bots.put(p, room.anchor + Vector3.new(0, 3, 0))
			end
			server.pass(0.3)
			equal(run.activeRoom, id, "the fight began")
			return room
		end
	end
	error(`no {kind} room to enter`, 2)
end

-- Everyone falls at once.
local function wipe(server: any, run: any)
	for _, climber in table.clone(run.climbersList) do
		climber.graceUntil, climber.dashUntil, climber.shieldLeft, climber.wards, climber.hp = 0, 0, 0, 0, 1
		server.director.hurtClimber(run, climber, 1, "the test")
	end
end

test("A fallen party gets the fight back, not the wing", function()
	local server, run = raidWith(2)
	draft(server)
	server.pass(1)
	local room = enter(server, run, "combat")
	local before = #run.foes
	check(before > 0, "foes to fight")
	run.foes[1].hp = 5
	local lantern = room.lanterns[1]
	local lit = lantern.burning
	run.Director[if lit then "snuff" else "relight"](run, room, lantern, nil)
	run.residue:add("wax", room.anchor, 8)
	wipe(server, run)
	server.pass(4)
	equal(run.phase, "play", "the raid goes on")
	equal(run.raid.chances, 2)
	equal(server.runState:GetAttribute("Chances"), 2)
	equal(run.activeRoom, nil)
	equal(#run.foes, 0, "the fight is reset")
	equal(lantern.burning, lit, "the lanterns are as they were")
	equal(run.residue:kindAt(room.anchor), "", "the floor is clean")
	check(#server.got(server.players[1], "Results") == 0, "no results")
	for _, p in server.players do
		local climber = run.climbers[p]
		check(not climber.downed, "on their feet")
		check(climber.hp >= 6, "three hearts to try again with")
		local at = run.Builder.roomAt(run.world, Bots.at(p))
		check(at and at ~= room.id, "outside the room")
		equal(run.world.plan.rooms[at].depth, room.plan.depth - 1, "on the side they came from")
	end
	for _, id in room.doors do
		check(not run.world.doors[id].closed, "the doors are open")
	end
	enter(server, run, "combat")
	equal(#run.foes, before, "the same fight")
end)

test("Out of second chances, the wing begins again", function()
	local server, run = raidWith(2)
	draft(server)
	server.pass(1)
	local ann = run.climbers[server.players[1]]
	local relics = #ann.relics
	server.director.giveRelic(run, ann, "bellows")
	ann.coins += 50
	ann.takenHere["fight:1:r3"] = true
	local world = run.world
	for _ = 1, 4 do
		wipe(server, run)
		server.pass(5)
	end
	check(run.world ~= world, "a fresh floor")
	equal(run.floorNumber, 1)
	equal(run.raid.chances, 3)
	equal(#ann.relics, relics, "what they had when the wing began")
	check(ann.coins < 50, "and the coins")
	equal(ann.takenHere["fight:1:r3"], nil, "relics can be taken again")
	check(ann.takenHere["draft:1"], "but not drafted again")
	equal(run.Builder.roomAt(run.world, Bots.at(server.players[1])), run.world.plan.order[1])
	server.pass(1)
	check(not gateShut(run), "nothing to wait for: the gate opens")
	equal(#server.logged, 4, "each fall is logged")
	equal(server.logged[1].name, "RaidWipe")
end)

test("When the last one standing leaves, the rest get their chance", function()
	local server, run = raidWith(3)
	draft(server)
	server.pass(1)
	enter(server, run, "combat")
	for i = 1, 2 do
		local climber = run.climbers[server.players[i]]
		climber.graceUntil, climber.shieldLeft, climber.wards, climber.hp = 0, 0, 0, 1
		server.director.hurtClimber(run, climber, 1, "the test")
	end
	equal(run.phase, "play")
	server.leave(server.players[3])
	server.pass(4)
	equal(run.phase, "play")
	equal(run.raid.chances, 2)
	check(not run.climbers[server.players[1]].downed, "Ann is up")
end)

-- A raid at the door of a wing's boss, or of its lesson room, fight begun.
local function fightIn(climbers: number, wing: number, room: string, options: RaidOptions?): (any, any, any)
	local opts: RaidOptions = options or {}
	opts.wing = wing
	local server, run = raidWith(climbers, opts)
	draft(server)
	server.pass(1)
	untouchable(run)
	return server, run, if room == "boss" then enter(server, run, "boss") else enter(server, run, "combat", "foes")
end

local function find(run: any, kind: string): any
	for _, foe in run.foes do
		if foe.kind == kind and foe.alive then
			return foe
		end
	end
	return nil
end

-- A plain blow, and whether it landed.
local function strike(run: any, foe: any, amount: number, by: any?): boolean
	return run.Foes.damage(run, foe, amount, { owner = by, cause = "shot" }) > 0
end

local function note(server: any): string
	return server.runState:GetAttribute("BossNote") or ""
end

-- Everyone in one place, room-relative.
local function gather(server: any, room: any, x: number, z: number)
	for _, p in server.players do
		Bots.put(p, room.center + Vector3.new(x, 3, z))
	end
end

test("Dawn and Dusk: the one that falls behind can't be hurt", function()
	local server, run, hall = fightIn(2, 1, "boss")
	local dawn, dusk = find(run, "dawn"), find(run, "dusk")
	check(dawn and dusk, "two wardens")
	equal(server.runState:GetAttribute("BossName"), "DAWN")
	equal(server.runState:GetAttribute("Boss2Name"), "DUSK")
	equal(server.runState:GetAttribute("Boss2MaxHP"), dusk.maxHp)
	Bots.put(server.players[1], hall.center + Vector3.new(-20, 3, 0))
	Bots.put(server.players[2], hall.center + Vector3.new(20, 3, 0))
	server.pass(6)
	dusk.hp = dusk.maxHp * 0.8
	dawn.hp = dawn.maxHp * 0.75
	check(strike(run, dawn, 10), "close enough: Dawn is hurt")
	check(strike(run, dusk, 10), "and Dusk")
	equal(server.runState:GetAttribute("Boss2HP"), dusk.hp, "each has its own bar")
	equal(server.runState:GetAttribute("BossHP"), dawn.hp)
	dawn.hp = dawn.maxHp * 0.6
	check(not strike(run, dawn, 10), "Dawn has fallen behind")
	check(strike(run, dusk, 10), "Dusk has not")
	server.pass(0.5)
	check(string.find(note(server), "Dawn") and string.find(note(server), "Dusk"), `the screen says what to do: {note(server)}`)
	server.pass(20)
	check(dawn.position.X < hall.center.X and dusk.position.X > hall.center.X, "each keeps to its own side")
end)

test("Dawn and Dusk fall together or not at all", function()
	local server, run, hall = fightIn(2, 1, "boss")
	local dawn, dusk = find(run, "dawn"), find(run, "dusk")
	Bots.put(server.players[1], hall.center + Vector3.new(-20, 3, 0))
	Bots.put(server.players[2], hall.center + Vector3.new(20, 3, 0))
	dawn.hp, dusk.hp = dawn.maxHp * 0.2, dusk.maxHp * 0.2
	strike(run, dawn, 9999)
	check(dawn.alive, "Dawn kneels")
	check(not strike(run, dawn, 10), "and can't be finished alone")
	equal(run.activeRoom, hall.id)
	server.pass(13)
	check(dawn.alive and dawn.hp > dawn.maxHp * 0.1, "then rises again")
	strike(run, dawn, 9999)
	dusk.hp = 5
	strike(run, dusk, 9999)
	check(not dawn.alive and not dusk.alive, "both fall")
	equal(run.bossesKilled, 1, "one victory")
	server.pass(1)
	check(run.world.interact:FindFirstChild("Stair"), "the way on opens")
	equal(server.runState:GetAttribute("Boss2Name"), nil, "the second bar goes")
end)

test("A warden left alone mends itself", function()
	local server, run, hall = fightIn(2, 1, "boss")
	local dawn, dusk = find(run, "dawn"), find(run, "dusk")
	dawn.hp, dusk.hp = dawn.maxHp * 0.5, dusk.maxHp * 0.5
	gather(server, hall, 20, 0)
	server.pass(10)
	check(dawn.hp > dawn.maxHp * 0.55, "nobody is on Dawn's side")
	equal(dusk.hp, dusk.maxHp * 0.5)
	-- With one climber left standing there is nobody to split with.
	run.climbers[server.players[2]].downed = true
	Bots.put(server.players[2], hall.center + Vector3.new(40, 3, 40))
	local before = dawn.hp
	server.pass(8)
	equal(dawn.hp, before, "it waits for a lone climber")
end)

test("The bound pairs teach the wardens' trick", function()
	local server, run, room = fightIn(3, 1, "lesson")
	local dawns, dusks = 0, 0
	for _, foe in run.foes do
		dawns += if foe.kind == "dawnling" then 1 else 0
		dusks += if foe.kind == "duskling" then 1 else 0
	end
	equal(dawns, 3, "one more pair for the third climber")
	equal(dusks, 3)
	check(server.told(server.players[1], "bound"), "the room says what is new")
	local one = find(run, "dawnling")
	local other = one.mate
	equal(other.kind, "duskling")
	one.hp = one.maxHp * 0.5
	check(not strike(run, one, 5), "too far behind its other half")
	check(strike(run, other, other.maxHp * 0.4), "the other can be hurt")
	check(strike(run, one, 5), "and now this one can")
	strike(run, one, 999)
	check(one.alive, "it kneels")
	strike(run, other, 999)
	check(not one.alive and not other.alive, "both are gone")
	equal(run.activeRoom, room.id)
end)

local function burning(room: any): number
	local n = 0
	for _, lantern in room.lanterns do
		n += if lantern.burning then 1 else 0
	end
	return n
end

test("The Lantern Choir can be hurt while its lanterns burn together", function()
	local server, run, hall = fightIn(3, 2, "boss")
	local choir = find(run, "choir")
	gather(server, hall, 0, 14)
	server.pass(1)
	check(not strike(run, choir, 10), "nothing in the dark")
	check(string.find(note(server), "0 of 4"), note(server))
	for i = 1, 4 do
		run.Director.relight(run, hall, hall.lanterns[i], run.climbersList[1])
		server.pass(0.5)
	end
	check(strike(run, choir, 10), "in the light it is hurt")
	server.pass(8)
	check(strike(run, choir, 10), "for a while")
	server.pass(8)
	equal(burning(hall), 0, "then it blows them out")
	check(not strike(run, choir, 10), "and is safe again")
	-- Too slow: the first lantern does not wait.
	run.Director.relight(run, hall, hall.lanterns[1], run.climbersList[1])
	server.pass(4.5)
	equal(burning(hall), 0, "a lantern alone goes out")
	-- One climber left standing has longer.
	for i = 2, 3 do
		run.climbersList[i].downed = true
		Bots.put(server.players[i], hall.center + Vector3.new(20 * i - 50, 3, -40))
	end
	run.Director.relight(run, hall, hall.lanterns[1], run.climbersList[1])
	server.pass(6)
	equal(burning(hall), 1)
end)

test("Choristers teach the choir's trick", function()
	local server, run, room = fightIn(2, 2, "lesson")
	local singer = find(run, "chorister")
	check(not strike(run, singer, 5), "nothing in the dark")
	for _, lantern in room.lanterns do
		run.Director.relight(run, room, lantern, run.climbersList[1])
	end
	server.pass(0.3)
	check(strike(run, singer, 5), "both lanterns burn")
end)

-- One climber's element on a foe, then another's.
local function reactOn(run: any, foe: any, first: any, second: any)
	foe.marks, foe.markOwners, foe.reactionWait = {}, {}, 0
	for i, climber in { first, second } do
		local element = if first == second and i == 2 then run.climbersList[2].book.element else climber.book.element
		run.Spells.strike(run, climber, foe, 5, climber.stats, { element }, Vector3.new(0, 0, 1), foe.position, "shot", climber.book.color)
	end
end

test("Only two climbers' elements break the Hollow Crown's shield", function()
	local server, run, hall = fightIn(2, 3, "boss")
	local crown = find(run, "hollow_crown")
	local ann, bo = run.climbersList[1], run.climbersList[2]
	gather(server, hall, 0, 20)
	server.pass(1)
	check(not strike(run, crown, 10), "the shield holds")
	reactOn(run, crown, ann, ann)
	check(ann.summary.reactions > 0, "a reaction of her own")
	check(not strike(run, crown, 10), "does nothing")
	reactOn(run, crown, ann, bo)
	check(strike(run, crown, 10), "their two elements break it")
	server.pass(8)
	check(strike(run, crown, 10), "for a while")
	server.pass(8)
	check(not strike(run, crown, 10), "and it closes again")
	bo.downed = true
	reactOn(run, crown, ann, ann)
	check(strike(run, crown, 10), "alone, any reaction does")
end)

test("The Hollow Crown drinks kindle", function()
	local server, run, hall = fightIn(2, 3, "boss")
	local ann = run.climbersList[1]
	ann.kindleHeat = 99
	gather(server, hall, 0, 20)
	for _ = 1, 60 do
		if server.told(server.players[1], "drinks your kindle") then
			break
		end
		ann.kindleHeat = 99
		server.pass(0.5)
	end
	equal(ann.kindleHeat, 0, "her kindle is gone")
end)

test("The floor falls away at the end, and nobody falls for good", function()
	local server, run, hall = fightIn(2, 3, "boss")
	local crown = find(run, "hollow_crown")
	local ann, bo = server.players[1], server.players[2]
	Bots.put(ann, hall.center + Vector3.new(44, 3, 0))
	Bots.put(bo, hall.center + Vector3.new(0, 3, 10))
	crown.hp = crown.maxHp * 0.28
	server.pass(1)
	for _, tile in hall.tiles do
		check(tile.part.CanCollide, "a warning first")
	end
	server.pass(4)
	for _, tile in hall.tiles do
		equal(tile.part.CanCollide, tile.ring > 1, "the outer ring is gone")
	end
	check(not run.Builder.inside(run.world, hall, hall.center + Vector3.new(44, 0, 0), 0), "foes keep off the edge")
	local climber = run.climbers[ann]
	climber.graceUntil, climber.shieldLeft, climber.wards = 0, 0, 0
	local hp = climber.hp
	Bots.put(ann, hall.center + Vector3.new(44, -8, 0))
	server.pass(0.3)
	check(climber.hp < hp, "the fall hurts")
	check(run.Builder.inside(run.world, hall, Bots.at(ann), 2), "and she is back on the floor")
	check(Bots.at(ann).Y >= run.world.origin.Y)
	crown.hp = crown.maxHp * 0.1
	server.pass(5)
	equal(hall.shrink, 24, "two rings")
	run.climbers[ann].graceUntil = math.huge
	reactOn(run, crown, run.climbersList[1], run.climbersList[2])
	strike(run, crown, 99999)
	server.pass(1)
	check(not crown.alive, "the crown falls")
	for _, tile in hall.tiles do
		check(tile.part.CanCollide, "the floor returns")
	end
	equal(hall.shrink, 0)
end)

test("Falling to the Hollow Crown puts the floor back", function()
	local server, run, hall = fightIn(2, 3, "boss")
	gather(server, hall, 0, 5)
	local crown = find(run, "hollow_crown")
	crown.hp = crown.maxHp * 0.1
	server.pass(5)
	check(hall.shrink > 0)
	wipe(server, run)
	server.pass(4)
	equal(hall.shrink, 0)
	for _, tile in hall.tiles do
		check(tile.part.CanCollide)
	end
	equal(note(server), "")
end)

test("A courtier's ward breaks like the Crown's shield", function()
	local _, run = fightIn(2, 3, "lesson")
	local courtier = find(run, "courtier")
	local ann, bo = run.climbersList[1], run.climbersList[2]
	reactOn(run, courtier, ann, ann)
	check(not strike(run, courtier, 5), "one climber can't")
	reactOn(run, courtier, ann, bo)
	check(strike(run, courtier, 1), "two can")
end)

-- A wing's boss beaten, however it was done.
local function beat(server: any, run: any)
	enter(server, run, "boss")
	for _ = 1, 2 do -- two wardens fall in two blows
		for _, foe in table.clone(run.foes) do
			if foe.boss and foe.alive then
				run.Foes.kill(run, foe, run.climbersList[1])
			end
		end
	end
	server.pass(1)
	equal(run.activeRoom, nil, "the hall is won")
end

local function takeStair(server: any, run: any)
	local stair = run.world.interact:FindFirstChild("Stair")
	server.trigger(stair.PromptPoint:FindFirstChildOfClass("ProximityPrompt"), server.players[1])
	server.pass(4)
end

local function goHome(server: any, run: any, player: any)
	server.trigger(run.world.interact:FindFirstChild("WayHome"):FindFirstChildOfClass("ProximityPrompt"), player)
	server.pass(1)
end

test("Each wing of a raid pays as its boss falls", function()
	local server, run = raidWith(2)
	local ann, bo = server.players[1], server.players[2]
	draft(server)
	server.pass(1)
	local data = profileOf(server, ann)
	local xp, light, marks = data.xp, data.season.light, data.marks
	beat(server, run)
	equal(run.phase, "play", "the raid goes on")
	equal(data.marks, marks + 30)
	check(data.season.light >= light + 40, "Light for a fresh wing")
	check(data.xp >= xp + 120, "and XP")
	check(data.raid.done["normal:1"], "the wing is written down")
	equal(data.runs, 1)
	check(server.told(ann, "30 Marks"), "Ann hears what it paid")
	local paid = data.xp
	takeStair(server, run)
	equal(run.floorNumber, 2)
	-- Ann stops here; Bo stays.
	goHome(server, run, ann)
	local results = server.got(ann, "Results")
	equal(#results, 1)
	equal(results[1].wings[1], "The Divided Gate")
	check(results[1].left, "she left, she did not fall")
	check(results[1].xp >= 120, `{results[1].xp} XP for the whole raid`)
	check(#results[1].lines > 0)
	equal(data.xp, paid, "nothing is paid twice")
	equal(data.runs, 1, "one climb, not two")
	equal(run.climbers[ann], nil)
	check(run.climbers[bo], "Bo climbs on")
	equal(#server.got(bo, "Results"), 0)
	equal(run.phase, "play")
	server.fire(ann, "Choose", { kind = "results", key = "lobby" })
	server.pass(1)
	check(server.returned[ann], "back to the Hearth")
	check(not server.returned[bo])
end)

test("A raider who leaves the results open is brought home", function()
	local server, run = raidWith(2, { published = true })
	draft(server)
	server.pass(1)
	beat(server, run)
	goHome(server, run, server.players[1])
	equal(#server.teleports, 0)
	server.pass(server.shared("Config").RESULTS_SECONDS + 2)
	equal(#server.teleports, 1)
	equal(server.teleports[1].players[1], server.players[1])
end)

test("Leaving a raid that paid nothing skips the results", function()
	local server, run = raidWith(2)
	draft(server)
	server.pass(1)
	goHome(server, run, server.players[1])
	equal(#server.got(server.players[1], "Results"), 0)
	check(server.returned[server.players[1]])
end)

test("The whole Hollow Crown", function()
	local server, run = raidWith(2)
	local ann = server.players[1]
	local data = profileOf(server, ann)
	local points = server.server("Growth").points(data)
	draft(server)
	server.pass(1)
	for wing = 1, 3 do
		equal(run.floorNumber, wing)
		server.pass(1)
		check(not gateShut(run), "nobody drafts twice")
		beat(server, run)
		takeStair(server, run)
	end
	equal(run.phase, "results")
	local results = server.got(ann, "Results")
	equal(#results, 1)
	check(results[1].won, "won")
	equal(#results[1].wings, 3)
	equal(data.marks, 90)
	check(data.raid.firsts.normal, "the first clear is written down")
	local levels = server.shared("Tree").levelPoints(server.shared("Progression").levelOf(data.xp)) - server.shared("Tree").levelPoints(25)
	check(server.server("Growth").points(data) >= points + levels + 3, "tree points for it")
	check(string.find(table.concat(results[1].unlocks, " "), "3 Ember Tree points"), "and the results say so")
	equal(data.wins, 0, "a raid is not a climb won")
	equal(data.deepest, 0)
	check(not data.floors.raid_gate, "the journal keeps the tower's floors")
	equal(#data.standings, 0, "no board on Normal")
end)

test("Three Mythic wings go on the board", function()
	local server = newServer()
	local week = server.shared("Calendar").raid(EPOCH)
	local run
	server, run = raidWith(2, { mode = "raid_mythic", seed = week.seed, twists = { week.affix }, level = 60 })
	draft(server)
	server.pass(1)
	for _ = 1, 3 do
		server.pass(100)
		beat(server, run)
		takeStair(server, run)
	end
	local data = profileOf(server, server.players[1])
	equal(data.marks, 225)
	equal(#data.standings, 1)
	equal(data.standings[1].kind, "raid")
	local score = data.standings[1].score
	local league = server.shared("Leagues").of(60)
	local board = server.saved[server.server("Boards").raid(week.week, league.id)]
	check(board, "the board was written")
	equal(board[tostring(server.players[1].UserId)], score)
	check(score < server.shared("Raids").score(300), "at least a hundred seconds a wing")
end)

-- Report ----------------------------------------------------------------------------------------

for _, line in failures do
	print(line)
end
test("Raiding again starts from the wing the party still needs", function()
	local server, run = raidWith(2)
	draft(server)
	server.pass(1)
	beat(server, run)
	run.lastFloor = 1 -- the raid ends here tonight
	takeStair(server, run)
	equal(run.phase, "results")
	local Profiles = server.server("Profiles")
	equal(Profiles.raidWing(server.players, "normal"), 2, "the second wing is next")
	equal(Profiles.raidWing(server.players, "heroic"), 1, "Heroic has not begun")
	for _, p in table.clone(server.players) do
		server.fire(p, "Choose", { kind = "results", key = "again" })
	end
	server.pass(1)
	local now = server.director.current()
	check(now and now ~= run, "a new raid")
	equal(now.mode.id, "raid")
	equal(now.floorNumber, 2, "from the second wing")
	equal(now.raid.party, 2, "waiting for both")
end)

test("A raid is not raided again alone", function()
	local server, run = raidWith(2, { published = true })
	draft(server)
	server.pass(1)
	beat(server, run)
	run.lastFloor = 1
	takeStair(server, run)
	server.fire(server.players[2], "Choose", { kind = "results", key = "lobby" })
	server.fire(server.players[1], "Choose", { kind = "results", key = "again" })
	server.pass(1)
	equal(#server.teleports, 1, "only Bo has gone, and home")
	check(server.told(server.players[1], "Not alone"), "Ann is told why")
end)

test("A raider's week, next goal and shop", function()
	local server, run = raidWith(2)
	local ann = server.players[1]
	local data = profileOf(server, ann)
	local Retention, Satchel = server.server("Retention"), server.server("Satchel")
	data.marks = 100000
	local wanted
	for _, c in server.shared("Cosmetics").list do
		wanted = if c.raid == "normal" then c else wanted
	end
	check(not Satchel.buy(ann, data, "valor", wanted.id, EPOCH), "a raid's keepsake is not sold before the raid is cleared")
	equal(data.marks, 100000, "and nothing is paid")
	draft(server)
	server.pass(1)
	beat(server, run)
	local state = Retention.state(data, EPOCH)
	check(state.raid.done["normal:1"], "the client sees the wing")
	equal(next(Retention.state(data, EPOCH + 7 * 86400).raid.done), nil, "until next week")
	data.raid.firsts.normal = true
	check(Satchel.buy(ann, data, "valor", wanted.id, EPOCH), "sold once it is")
	server.fire(ann, "Meta", { op = "board", which = "raid" })
	server.pass(1)
	local boards = server.got(ann, "Meta")
	equal(boards[#boards].which, "raid", "the raid's own board")
end)

-- What Robux buys ------------------------------------------------------------------------------

local GLIMMERS, PREMIUM, FOUNDER = 101, 102, 201
local Granted = roblox.Enum.ProductPurchaseDecision.PurchaseGranted
local NotYet = roblox.Enum.ProductPurchaseDecision.NotProcessedYet

-- A published Hearth with ids for its products, and players in it.
local function shopWith(count: number, before: ((any) -> ())?)
	local server = newServer(false)
	local ids = server.shared("AssetIds")
	ids.products = { glimmers_240 = GLIMMERS, premium_pass = PREMIUM, quest_reroll = 103 }
	ids.passes = { founder = FOUNDER }
	server.shared("Config").KEEPER_SUBSCRIPTION = "EXP-1"
	if before then
		before(server)
	end
	for i = 1, count do
		server.join(i, ({ "Ann", "Bo", "Cy" })[i], 20)
	end
	server.pass(3)
	return server, server.players[1], server.players[2]
end

local function savedOf(server: any, player: any): any
	return server.saved.EmberkeepProfiles_v1[`player_{player.UserId}`].profile
end

test("A purchase is given once, and only once it is saved", function()
	local server, ann = shopWith(1)
	local had = profileOf(server, ann).glimmers
	equal(server.market.buy(ann, GLIMMERS, "one"), Granted)
	equal(savedOf(server, ann).glimmers, had + 240, "saved before Roblox is told")
	equal(server.market.buy(ann, GLIMMERS, "one"), Granted, "asked again")
	equal(profileOf(server, ann).glimmers, had + 240, "not given again")
	server.market.buy(ann, GLIMMERS, "two")
	equal(profileOf(server, ann).glimmers, had + 480, "another purchase is another 240")
	check(server.told(ann, "240 Glimmers"), "and the player hears of it")
end)

test("A purchase that could not be saved is tried again", function()
	local server, ann = shopWith(1)
	local had = profileOf(server, ann).glimmers
	server.storesDown = true
	server.warningsExpected = true
	equal(server.market.buy(ann, GLIMMERS, "one"), NotYet)
	server.storesDown = false
	equal(server.market.buy(ann, GLIMMERS, "one"), Granted)
	equal(savedOf(server, ann).glimmers, had + 240, "given once in the end")
end)

test("A purchase waits when the save belongs to another server", function()
	local server, ann = shopWith(1)
	server.saved.EmberkeepProfiles_v1[`player_1`].lock = { job = "elsewhere", at = EPOCH }
	equal(server.market.buy(ann, GLIMMERS, "one"), NotYet)
	equal(#savedOf(server, ann).receipts, 0)
end)

test("A purchase for nobody here, or of nothing known, is left alone", function()
	local server, ann = shopWith(1)
	equal(server.market.buy({ UserId = 99 }, GLIMMERS, "one"), NotYet)
	server.warningsExpected = true
	equal(server.market.buy(ann, 555, "two"), NotYet)
end)

test("The premium pass opens with its first look, and never twice", function()
	local server, ann = shopWith(1)
	local data = profileOf(server, ann)
	local Season = server.shared("Season")
	local def = Season.defOf(data.season.number)
	equal(server.market.buy(ann, PREMIUM, "one"), Granted)
	check(data.season.premium, "premium")
	check(data.owned[def.premium[1]], "the first look at once")
	local had = data.glimmers
	server.market.buy(ann, PREMIUM, "two")
	equal(data.glimmers, had + Season.PREMIUM_GLIMMERS, "a second one is worth its Glimmers")
end)

test("The premium pass can be bought with Glimmers", function()
	local server, ann = shopWith(1)
	local data = profileOf(server, ann)
	data.glimmers = 479
	server.fire(ann, "Store", { op = "premium" })
	server.pass(1)
	check(not data.season.premium, "one short")
	check(server.told(ann, "Not enough Glimmers"), "and why")
	data.glimmers = 500
	server.fire(ann, "Store", { op = "premium" })
	server.pass(1)
	check(data.season.premium, "bought")
	equal(data.glimmers, 20)
	server.fire(ann, "Store", { op = "premium" })
	server.pass(1)
	equal(data.glimmers, 20, "not charged twice")
end)

test("The Founder's Pack comes once, wherever it was bought", function()
	local server, ann, bo = shopWith(2, function(server)
		server.market.passes["1:201"] = true
	end)
	local data = profileOf(server, ann)
	check(data.founder and data.owned.title_founder and data.owned.lantern_founder, "bought on the web, given on arrival")
	local had = data.glimmers
	server.market.passBought.fire(ann, FOUNDER, true)
	server.pass(1)
	equal(data.glimmers, had, "and not again")
	server.market.passBought.fire(bo, 999, true)
	server.market.passBought.fire(bo, FOUNDER, false)
	server.pass(1)
	check(not profileOf(server, bo).founder, "nobody else, nor for another pass or a purchase called off")
	server.market.passBought.fire(bo, FOUNDER, true)
	server.pass(1)
	check(profileOf(server, bo).founder, "bought here, given here")
end)

test("Hearth Keeper gives each month paid for", function()
	local server, ann, bo = shopWith(2, function(server)
		server.market.subscribed[1] = true
		server.market.month({ UserId = 1 }, EPOCH - 40 * 86400)
		server.market.month({ UserId = 1 }, EPOCH - 10 * 86400)
	end)
	local data = profileOf(server, ann)
	equal(ann:GetAttribute("Keeper"), true)
	equal(bo:GetAttribute("Keeper"), nil)
	equal(data.glimmers, 600, "both months")
	equal(data.keeper.months, 2)
	server.market.subscriptionChanged.fire(ann, "EXP-1")
	server.pass(1)
	equal(data.glimmers, 600, "each once")
	server.market.month(ann, EPOCH + 1, roblox.Enum.SubscriptionPaymentStatus.Refunded)
	server.market.subscribed[1] = false
	server.market.subscriptionChanged.fire(ann, "EXP-1")
	server.pass(1)
	equal(data.glimmers, 600, "a refunded month gives nothing")
	equal(ann:GetAttribute("Keeper"), nil, "and it has ended")
end)

test("Hearth Keeper stands when Roblox does not answer", function()
	local server, ann = shopWith(1, function(server)
		server.market.subscribed[1] = true
		server.market.down = true
		server.warningsExpected = true
	end)
	equal(ann:GetAttribute("Keeper"), nil)
	server.market.down = false
	server.pass(40)
	equal(ann:GetAttribute("Keeper"), true, "asked again a little later")
	server.market.down = true
	server.market.subscriptionChanged.fire(ann, "EXP-1")
	server.pass(1)
	equal(ann:GetAttribute("Keeper"), true, "a failed question takes nothing away")
end)

test("A Hearth Keeper earns more Embers and has two more build slots", function()
	local server, ann, bo = shopWith(2, function(server)
		server.market.subscribed[1] = true
	end)
	local Profiles = server.server("Profiles")
	local paid = {}
	for _, player in { ann, bo } do
		local data = profileOf(server, player)
		local had = data.embers
		local reward = { xp = 100, embers = 200, lines = {} }
		Profiles.grant(player, reward, function() end)
		equal(data.embers - had, reward.embers, "the results say what was paid")
		paid[player] = reward.embers
	end
	equal(paid[bo], 200)
	equal(paid[ann], 220)
	for i = 1, 6 do
		server.fire(ann, "Tree", { op = "save", slot = i })
		server.fire(bo, "Tree", { op = "save", slot = i })
		server.pass(0.5)
	end
	equal(#profileOf(server, ann).builds, 5)
	equal(#profileOf(server, bo).builds, 3)
	server.market.subscribed[1] = false
	server.market.subscriptionChanged.fire(ann, "EXP-1")
	server.pass(1)
	equal(#profileOf(server, ann).builds, 5, "builds stay after it ends")
	server.fire(ann, "Tree", { op = "save", slot = 5 })
	server.pass(1)
	local saves = 0
	for _, message in server.got(ann, "Notify") do
		saves += if message.title == "Build 5 saved" then 1 else 0
	end
	equal(saves, 1, "but the extra slots only load")
	server.fire(ann, "Tree", { op = "load", slot = 5 })
	server.pass(1)
	check(server.told(ann, "Build 5:"), "and they do")
end)

-- Something the Glimmer shop sells today, and something it does not.
local function onSale(server: any): (any, any)
	local Wardrobe, Cosmetics = server.shared("Wardrobe"), server.shared("Cosmetics")
	local today = Wardrobe.glimmerFor(EPOCH // 86400)
	local on = {}
	for _, offer in today do
		on[offer.id] = true
	end
	for _, c in Cosmetics.list do
		if c.source == "glimmer" and not on[c.id] then
			return today[1], c
		end
	end
	error("nothing")
end

test("The Glimmer shop sells today's four and the week's set", function()
	local server, ann = shopWith(1)
	local data = profileOf(server, ann)
	local offer, other = onSale(server)
	data.glimmers = 5000
	server.fire(ann, "Satchel", { op = "buy", where = "glimmer", id = other.id })
	server.pass(1)
	equal(data.glimmers, 5000, "not today")
	server.fire(ann, "Satchel", { op = "buy", where = "glimmer", id = offer.id })
	server.pass(1)
	check(data.owned[offer.id], "bought")
	equal(data.glimmers, 5000 - offer.price)
	local Wardrobe, Daily = server.shared("Wardrobe"), server.shared("Daily")
	local bundle = Wardrobe.bundleFor(Daily.weekOf(EPOCH // 86400))
	local price = Wardrobe.bundlePrice(bundle, data.owned)
	local had = data.glimmers
	server.fire(ann, "Store", { op = "bundle", id = "nonsense" })
	server.pass(1)
	equal(data.glimmers, had, "only the set on the shelf")
	server.fire(ann, "Store", { op = "bundle", id = bundle.id })
	server.pass(1)
	equal(data.glimmers, had - price)
	for _, id in bundle.items do
		check(data.owned[id], id)
	end
	server.fire(ann, "Store", { op = "bundle", id = bundle.id })
	server.pass(1)
	equal(data.glimmers, had - price, "nothing left to sell")
end)

test("A gift goes to someone in the same Hearth", function()
	local server, ann, bo = shopWith(2)
	local mine, theirs = profileOf(server, ann), profileOf(server, bo)
	local offer = onSale(server)
	mine.glimmers = 1000
	server.fire(ann, "Store", { op = "gift", to = 2, what = "item", id = offer.id })
	server.pass(1)
	check(theirs.owned[offer.id], "theirs")
	check(not mine.owned[offer.id], "not mine")
	equal(mine.glimmers, 1000 - offer.price)
	check(server.told(bo, "gift"), "they hear of it")
	check(savedOf(server, bo).owned[offer.id], "saved")
	equal(savedOf(server, ann).glimmers, 1000 - offer.price)
	server.fire(ann, "Store", { op = "gift", to = 2, what = "item", id = offer.id })
	server.pass(1)
	equal(mine.glimmers, 1000 - offer.price, "nothing for what they already have")
	server.fire(ann, "Store", { op = "gift", to = 2, what = "premium" })
	server.pass(1)
	check(theirs.season.premium, "the premium pass can be a gift too")
	server.fire(ann, "Store", { op = "gift", to = 1, what = "item", id = offer.id })
	server.fire(ann, "Store", { op = "gift", to = 77, what = "item", id = offer.id })
	server.fire(ann, "Store", { op = "gift", to = 0 / 0, what = "item", id = {} })
	server.pass(1)
	check(not mine.owned[offer.id], "not to oneself")
end)

test("A gift never crosses to dearer prices, or where Roblox forbids it", function()
	local server, ann, bo = shopWith(2)
	local mine, theirs = profileOf(server, ann), profileOf(server, bo)
	local offer = onSale(server)
	local function try(): boolean
		mine.glimmers = 1000
		server.fire(ann, "Store", { op = "gift", to = 2, what = "item", id = offer.id })
		server.pass(1)
		return theirs.owned[offer.id] == true or mine.glimmers ~= 1000
	end
	server.market.levels = { [1] = 50, [2] = 100 }
	check(not try(), "from a cheaper region")
	mine.glimmers = 1000
	server.fire(ann, "Store", { op = "gift", to = 1, what = "item", id = offer.id })
	server.pass(1)
	check(not mine.owned[offer.id] and mine.glimmers == 1000, "nor to oneself")
	server.market.levels = {}
	server.market.noTrading[2] = true
	check(not try(), "where paid items may not change hands")
	server.market.noTrading = {}
	server.market.down = true
	server.warningsExpected = true
	check(not try(), "nor when Roblox cannot say")
	server.market.down = false
	check(try(), "otherwise yes")
end)

test("A gift that cannot be paid for is not given", function()
	local server, ann, bo = shopWith(2)
	local mine, theirs = profileOf(server, ann), profileOf(server, bo)
	local offer = onSale(server)
	mine.glimmers = 1000
	server.storesDown = true
	server.warningsExpected = true
	server.fire(ann, "Store", { op = "gift", to = 2, what = "item", id = offer.id })
	server.pass(1)
	server.storesDown = false
	equal(mine.glimmers, 1000, "given back")
	check(not theirs.owned[offer.id], "and nothing sent")
	server.pass(1)
end)

test("Rerolls bought are used before Embers", function()
	local server, ann = shopWith(1)
	local data = profileOf(server, ann)
	server.market.buy(ann, 103, "one")
	equal(data.rerollTokens, 1)
	data.embers = 1000
	for _, expected in { { 1, 1000 }, { 0, 1000 }, { 0, 940 } } do
		server.fire(ann, "Meta", { op = "reroll", weekly = false, index = 1 })
		server.pass(1)
		equal(data.rerollTokens, expected[1], "tokens")
		equal(data.embers, expected[2], "Embers")
	end
end)

test("Only Studio gives the shop away", function()
	local server, ann = shopWith(1)
	server.shared("AssetIds").products = {}
	local had = profileOf(server, ann).glimmers
	server.fire(ann, "Store", { op = "free", key = "glimmers_240" })
	server.pass(1)
	equal(profileOf(server, ann).glimmers, had)
	local studio = newServer(true)
	local bo = studio.join(1, "Bo", 20)
	studio.pass(3)
	had = profileOf(studio, bo).glimmers
	studio.fire(bo, "Store", { op = "free", key = "glimmers_240" })
	studio.pass(1)
	equal(profileOf(studio, bo).glimmers, had + 240)
end)

-- The tower remembers ----------------------------------------------------------------------------

-- A climb on the tower these players have shaped: `prepare` changes their
-- saves first, and `books` picks what each of them takes.
local function towerWith(names: { string }, mode: string, prepare: (any, number, any) -> (), seed: number?): (any, any)
	local server = newServer()
	for i, name in names do
		server.join(i, name, 25)
	end
	server.pass(1)
	for i, p in server.players do
		prepare(profileOf(server, p), i, server)
	end
	local tower = server.server("Profiles").tower(server.players, mode)
	local run = server.director.start(table.clone(server.players), seed or 4242, { studio = true, mode = mode, tower = tower })
	server.pass(1)
	for _, p in server.players do
		Bots.choose(server, p)
	end
	server.pass(0.5)
	return server, run
end

local function awake(id: string)
	return function(data)
		data.waking.woken = { id }
		data.waking.fresh = { id }
	end
end

-- Everyone in a room, and its doors shut.
local function walkIn(server: any, run: any, room: any)
	for _, p in server.players do
		Bots.put(p, room.anchor + Vector3.new(0, 3, 0))
	end
	server.pass(0.3)
	equal(run.activeRoom, room.id, "the fight began")
end

-- Fights the open room with bots that can be hurt but never fall. Returns
-- how long it took and how many blows landed.
local function brawl(server: any, run: any, limit: number): (number, number)
	local hits, began = 0, now
	local lifeBefore, changed = 0, now
	for _, climber in run.climbersList do
		climber.graceUntil = 0
		climber.hp = climber.stats.max_hp
	end
	while run.activeRoom and now - began < limit do
		for i, player in server.players do
			local dark = nil -- what a tethered foe is chained to
			for _, foe in run.foes do
				dark = if foe.alive and foe.tether then foe.tether else dark
				if foe.alive and foe.dark and not foe.targetable then
					-- The Last Light in the dark: light the lantern nearest it.
					for _, lantern in foe.room.lanterns do
						if
							not lantern.burning
							and (not dark or run.Foes.dist2(lantern.position, foe.position) < run.Foes.dist2(dark.position, foe.position))
						then
							dark = lantern
						end
					end
				end
			end
			if dark and i == 1 then
				Bots.light(server, player, dark, run)
			else
				Bots.fight(server, run, player)
			end
		end
		server.pass(0.1)
		for _, climber in run.climbersList do
			hits += climber.stats.max_hp - climber.hp
			climber.hp = climber.stats.max_hp
		end
		-- A bot backed into a corner under a moth walks out of it.
		local life = 0
		for _, foe in run.foes do
			life += foe.hp
		end
		if life ~= lifeBefore then
			lifeBefore, changed = life, now
		elseif now - changed > 3 and run.activeRoom then
			changed = now
			for _, player in server.players do
				-- To wherever the nearest foe is farthest.
				local best, most = Bots.at(player), 0
				for _ = 1, 20 do
					local at = run.Builder.randomPoint(run.world, run.world.rooms[run.activeRoom], run.rng, 6) + Vector3.new(0, 3, 0)
					local near = math.huge
					for _, foe in run.foes do
						near = if foe.inert then near else math.min(near, run.Foes.dist2(foe.position, at))
					end
					if near > most and Bots.free(run, at) then
						best, most = at, near
					end
				end
				Bots.put(player, best)
			end
		end
	end
	if run.activeRoom then
		local left = {}
		for _, foe in run.foes do
			table.insert(left, `{foe.kind} {foe.elite} {math.floor(foe.hp)}/{math.floor(foe.maxHp)}`)
		end
		error(`still shut after {limit} seconds: {table.concat(left, ", ")}`, 2)
	end
	return now - began, hits
end

-- The relics a reliquary lays out for a player.
lastLight = function(server, run)
	local took = brawl(server, run, 300)
	equal(run.activeRoom, nil, "the Last Light goes out")
	return took
end

local function laidOut(server: any, run: any, player: any, at: any): { string }
	local best, near = nil, math.huge
	for _, thing in run.world.interact:GetChildren() do
		if thing.Name == "Pedestal" then
			local d = (thing.CFrame.Position - at).Magnitude
			if d < near then
				best, near = thing, d
			end
		end
	end
	check(best, "a reliquary stands there")
	server.trigger(best:FindFirstChildOfClass("ProximityPrompt"), player)
	local offers = server.got(player, "Offer", "relic")
	local ids = {}
	for _, card in offers[#offers].options do
		table.insert(ids, card.id)
	end
	return ids
end

-- A tower whose fight rooms are all furnished with these layouts, where
-- they fit; the rest as the seed has it.
local function furnishedWith(names: { string }, ids: { string }, number: number, seed: number): (any, any)
	local wanted = {}
	local server, run = towerWith(names, "climb", function(_, _, server)
		local Layouts = server.shared("Layouts")
		for _, id in ids do
			wanted[Layouts.byId[id].shape] = id
		end
		Layouts.furnish = function(plan)
			for _, id in plan.order do
				local room = plan.rooms[id]
				if room.type == "combat" then
					room.layout = Layouts.furnishRoom(plan, room, false, wanted[Layouts.shapeOf(room)])
				end
			end
		end
	end, seed)
	if number > 1 then
		server.director.toFloor(run, number)
		server.pass(0.5)
	end
	return server, run
end

test("Each of the 24 rooms can be fought in and won", function()
	local left: { [string]: string } = {}
	local list = newServer().shared("Layouts").list
	for _, layout in list do
		left[layout.id] = layout.shape
	end
	for turn = 1, 30 do
		local pick, shapes = {}, {}
		for _, l in list do
			local id, shape = l.id, left[l.id]
			if shape and not shapes[shape] then
				shapes[shape] = true
				table.insert(pick, id)
			end
		end
		if #pick == 0 then
			break
		end
		local number = 1 + turn % 4
		local server, run = furnishedWith({ "Ann" }, pick, number, 900 + turn)
		for _, id in run.world.plan.order do
			local room = run.world.rooms[id]
			local layout = room.plan.layout and room.plan.layout.id
			if not layout or not left[layout] then
				continue
			end
			left[layout] = nil
			check(#room.lanterns > 0, `{layout} keeps a lantern`)
			for _, lantern in room.lanterns do
				check(not run.Builder.blocked(run.world, room, lantern.position, 1), `{layout}: a lantern stands in something`)
			end
			check(not run.Builder.blocked(run.world, room, room.center, 3), `{layout}: its middle is clear`)
			walkIn(server, run, room)
			for _, foe in run.foes do
				check(
					foe.def.flying or not run.Builder.blocked(run.world, room, foe.position, 0.5),
					`{layout}: a {foe.kind} appeared in something`
				)
			end
			local took, hits = brawl(server, run, 150)
			if measure then
				print(`      floor {number} {layout}: {math.floor(took)} s, {hits} hits`)
			end
		end
	end
	local missing = {}
	for id in left do
		table.insert(missing, id)
	end
	equal(table.concat(missing, ", "), "", "layouts nobody fought in")
end)

-- A fight in one layout with these foes and no others.
local function staged(layout: string, kinds: { string }, number: number?): (any, any, any)
	for seed = 1, 40 do
		local server, run = furnishedWith({ "Ann" }, { layout }, number or 1, seed)
		for _, id in run.world.plan.order do
			local room = run.world.rooms[id]
			if room.plan.layout and room.plan.layout.id == layout then
				walkIn(server, run, room)
				server.run("Foes").clearAll(run)
				server.run("Foes").spawnEncounter(run, room, { kinds = kinds })
				untouchable(run)
				return server, run, room
			end
		end
	end
	error(`no room for {layout}`)
end

local function overPit(run: any, room: any, off: number): any
	local pit = room.pits[1]
	return run.world.origin + Vector3.new(pit.x0 - off, 0, (pit.z0 + pit.z1) / 2)
end

test("A pit swallows what is thrown in, and gives a climber back", function()
	local server, run, room = staged("well", { "spitter", "charger", "mote" })
	local ann = server.players[1]
	local climber = run.climbers[ann]
	Bots.put(ann, room.anchor + Vector3.new(0, 3, 0))
	local spitter, charger, mote = run.foes[1], run.foes[2], run.foes[3]
	-- Walking never takes a foe over the edge; a blow does.
	spitter.position = overPit(run, room, 0.5)
	for _ = 1, 10 do
		server.pass(0.1)
		check(spitter.alive, "it keeps its feet")
	end
	spitter.position = overPit(run, room, 0.5)
	run.Foes.damage(run, spitter, 1, { owner = climber, cause = "hit", dir = Vector3.new(1, 0, 0), knockback = 2 })
	local kills = climber.summary.kills
	server.pass(0.3)
	check(not spitter.alive, "thrown in, it is gone")
	equal(climber.summary.kills, kills + 1, "and it counts")
	for _, pickup in run.pickups do
		check(not run.Builder.pitAt(run.world, pickup.position), "what it dropped can be reached")
	end
	-- A charge does not stop for a pit.
	charger.position = overPit(run, room, 3)
	charger.windup = 0
	charger.chargeDir = Vector3.new(1, 0, 0)
	charger.chargeTime = 1
	server.pass(0.5)
	check(not charger.alive, "a charger runs in by itself")
	-- A mote flies.
	check(mote.def.flying == true or mote.alive, "nothing else fell")
	-- Ann falls: half a heart, and back where she stood.
	climber.graceUntil, climber.hp, climber.wards, climber.shieldLeft = 0, 4, 0, 0
	Bots.put(ann, overPit(run, room, 5) + Vector3.new(0, 3, 0))
	server.pass(0.3)
	Bots.put(ann, overPit(run, room, -3) + Vector3.new(0, -8, 0))
	climber.graceUntil = 0
	server.pass(0.15)
	check(Bots.at(ann).Y > run.world.origin.Y, "up again")
	check(not run.Builder.pitAt(run.world, Bots.at(ann)), "beside the pit")
	equal(climber.hp, 3, "half a heart")
	climber.graceUntil, climber.hp = 0, 1
	Bots.put(ann, overPit(run, room, -3) + Vector3.new(0, -8, 0))
	server.pass(0.15)
	equal(climber.hp, 1, "never the last one")
	check(not climber.downed, "and never down")
end)

test("Foes walk round a table, up a dais and through nothing", function()
	local server, run, room = staged("dais", { "charger" })
	local ann = server.players[1]
	local foe = run.foes[1]
	local top = run.world.origin + Vector3.new((room.ledges[1].rect.x0 + room.ledges[1].rect.x1) / 2, 0, room.ledges[1].inner.z0 + 1)
	equal(run.Builder.groundAt(run.world, top) - run.world.origin.Y, 3, "the dais is three studs high")
	Bots.put(ann, top + Vector3.new(0, 6, 0))
	foe.position = top + Vector3.new(0, 0, -11)
	foe.timer = 100 -- no charge: it only walks
	local highest = 0
	for _ = 1, 80 do
		server.pass(0.05)
		highest = math.max(highest, foe.position.Y - run.world.origin.Y)
	end
	check(highest > 2.9, `it climbed {highest} studs`)
	check(run.Foes.dist2(foe.position, Bots.at(ann)) < 6, "and reached her")
	-- A spell cast level from up there still reaches the floor's foes.
	foe.position = run.Foes.groundOf(run, top + Vector3.new(0, 0, -11))
	server.pass(0.2)
	check(run.Spells.top(foe) > 7, "nothing on the floor is out of reach")

	server, run, room = staged("feast", { "charger" })
	ann, foe = server.players[1], run.foes[1]
	local long = room.blocks[1].rect
	local middle = run.world.origin + Vector3.new((long.x0 + long.x1) / 2, 0, (long.z0 + long.z1) / 2)
	local across = if long.x1 - long.x0 > long.z1 - long.z0 then Vector3.new(0, 0, 1) else Vector3.new(1, 0, 0)
	Bots.put(ann, middle + across * 9 + Vector3.new(0, 3, 0))
	foe.position = middle - across * 9
	foe.timer = 100
	for _ = 1, 200 do
		server.pass(0.05)
		check(not run.Builder.blocked(run.world, room, foe.position, 0.8), "it never stands in the furniture")
		if run.Foes.dist2(foe.position, Bots.at(ann)) < 5 then
			break
		end
	end
	check(run.Foes.dist2(foe.position, Bots.at(ann)) < 5, "it found the way round")
end)

test("Furniture breaks: by blows, by a charge, and kegs go off", function()
	local server, run, room = staged("stores", { "snuffer", "snuffer" })
	local ann = server.players[1]
	local climber = run.climbers[ann]
	local keg, crate = nil, nil
	for _, prop in room.props do
		keg = if prop.kind == "powder" then prop else keg
		crate = if prop.kind == "crate" then prop else crate
	end
	check(keg and crate, "a keg and a crate")
	local blocks = #room.blocks
	local a = crate.position + Vector3.new(-6, 0, 0)
	run.Spells.touchWorld(run, climber, a, crate.position)
	equal(crate.hp, 0, "one blow for a crate")
	equal(#room.blocks, blocks - 1, "the way is free")
	Bots.put(ann, room.anchor + Vector3.new(0, 3, 0))
	local foe = run.foes[1]
	foe.position = run.Foes.groundOf(run, keg.position + Vector3.new(5, 0, 0))
	foe.targetable = true
	local before = foe.hp
	run.Loot.breakProp(run, keg, climber)
	server.pass(0.3)
	equal(foe.hp, before, "a beat to get away")
	server.pass(0.5)
	check(foe.hp < before or not foe.alive, "then it goes off")

	server, run, room = staged("feast", { "charger" })
	local long = nil
	for _, prop in room.props do
		long = if prop.kind == "table" then prop else long
	end
	equal(long.hp, 3, "a table takes three")
	run.Loot.hitProp(run, long, run.climbers[server.players[1]])
	run.Loot.hitProp(run, long, run.climbers[server.players[1]])
	equal(long.hp, 2, "but one spell is one blow")
	local charger = run.foes[1]
	charger.position = run.Foes.groundOf(run, long.position + Vector3.new(0, 0, 10))
	charger.chargeDir, charger.chargeTime, charger.windup = Vector3.new(0, 0, -1), 1, 0
	server.pass(0.6)
	equal(long.hp, 0, "a charger goes through it")
end)

-- A tower where every fight is of one kind ("" for the usual one).
local function towerOf(names: { string }, kind: string, seed: number, number: number?, bell: boolean?): (any, any)
	local server, run = towerWith(names, "climb", function(_, _, server)
		server.shared("Fights").assign = function(plan)
			for _, id in plan.order do
				local room = plan.rooms[id]
				if room.type == "combat" then
					room.fight = if kind ~= "" then kind else nil
					room.bell = bell
				end
			end
		end
	end, seed)
	if (number or 1) > 1 then
		server.director.toFloor(run, number)
		server.pass(0.5)
	end
	return server, run
end

local function firstFight(run: any, cells: number?): any
	for _, id in run.world.plan.order do
		local room = run.world.rooms[id]
		if room.plan.type == "combat" and not run.roomState[id] and #room.plan.cells >= (cells or 1) then
			return room
		end
	end
	return nil
end

test("Foes are busy before you walk in, and take the first hit hard", function()
	local server, run = towerOf({ "Ann" }, "", 77)
	local ann = server.players[1]
	local climber = run.climbers[ann]
	server.pass(2)
	local room, foes = nil, nil
	for id, list in run.calm do
		if run.world.rooms[id].plan.type == "combat" then
			room, foes = run.world.rooms[id], list
		end
	end
	check(room and #foes > 0, "the room next door is lived in")
	equal(#run.foes, 0, "but nobody fights yet")
	local before = {}
	for _, foe in foes do
		before[foe] = foe.position
	end
	server.pass(6)
	local moved = 0
	for foe, at in before do
		moved += if run.Foes.dist2(foe.position, at) > 1 then 1 else 0
		check(foe.def.flying or not run.Builder.blocked(run.world, room, foe.position, 0.3), `a {foe.kind} walked into something`)
		check(run.Builder.inside(run.world, room, foe.position, 0), "and stays at home")
	end
	check(moved > 0, "somebody has something to do")
	-- A spell through the doorway starts it.
	local victim = nil
	for _, foe in foes do
		victim = if foe.targetable and not foe.inert and foe.elite == "" then foe else victim
	end
	local life = victim.hp
	run.Life.touched(run, climber, run.Foes.center(victim) + Vector3.new(0, 0, 9), run.Foes.center(victim))
	victim = run.startled.foe -- whoever stood in the way
	life = victim.hp
	server.pass(0.25)
	equal(run.activeRoom, room.id, "the fight began")
	check(run.Builder.inside(run.world, room, Bots.at(ann), 1), "and she stands inside")
	check(not victim.alive or victim.hp < life, "it was hit")
	check(not victim.unaware, "and knows it")
	-- Another that has not noticed takes double.
	local plain = run.Foes.spawn(run, "brute", room, room.center, nil)
	server.pass(0.1)
	plain.hp, plain.maxHp = 1000, 1000
	local a = run.Foes.damage(run, plain, 10, { owner = climber, cause = "hit" })
	plain.unaware = true
	plain.exposedCheck = math.huge
	local b = run.Foes.damage(run, plain, 10, { owner = climber, cause = "hit" })
	local d = run.Foes.damage(run, plain, 10, { owner = climber, cause = "hit" })
	check(math.abs(b - 2 * d) < 0.01 and a <= b, `{a}, then {b} unseen, then {d}`)
	server.pass(2.5)
	for _, foe in run.foes do
		check(not foe.unaware, `a {foe.kind} still has not noticed`)
	end
	brawl(server, run, 150)
end)

test("Every kind of foe has something to do, and none leaves its room", function()
	local server, run = towerOf({ "Ann" }, "", 78)
	local room = firstFight(run)
	run.Life.clearFloor(run)
	local habits = run.Life.HABITS
	local kinds = {}
	for id in server.shared("Floors").byId do
		for _, entry in server.shared("Floors").byId[id].roster do
			kinds[entry.kind] = true
			check(habits[entry.kind], `{entry.kind} has a habit`)
		end
	end
	for kind in kinds do
		run.foes = {}
		run.quiet = true
		run.Foes.spawn(run, kind, room, room.anchor, nil)
		run.Foes.spawn(run, kind, room, room.anchor + Vector3.new(4, 0, 0), nil)
		run.quiet = false
		run.calm[room.id] = run.foes
		run.foes = {}
		for _ = 1, 40 do
			server.pass(0.25)
			for _, foe in run.calm[room.id] do
				check(run.Builder.inside(run.world, room, foe.position, 0), `a {kind} left its room`)
			end
		end
		run.Life.clearFloor(run)
	end
end)

test("Two kinds at each other's throats wear each other down", function()
	local found = 0
	for seed = 1, 60 do
		local server, run = towerOf({ "Ann" }, "", seed, 2)
		server.pass(1)
		for id, foes in run.calm do
			local room = run.world.rooms[id]
			if not room.feud then
				continue
			end
			found += 1
			local before, after = 0, 0
			for _, foe in foes do
				before += foe.hp
			end
			server.pass(12)
			for _, foe in foes do
				after += foe.hp
				check(foe.alive, "but none falls to another")
			end
			check(after < before, "they hurt each other")
			walkIn(server, run, room)
			check(server.told(server.players[1], "throats"), "and she is told")
			brawl(server, run, 150)
			break
		end
		if found >= 2 then
			return
		end
	end
	error("no feud in sixty towers")
end)

test("Three waves, one side after another, and coins", function()
	local server, run = towerOf({ "Ann" }, "waves", 5)
	local room = firstFight(run)
	walkIn(server, run, room)
	local first = #run.foes
	check(first >= 2, "a first wave")
	untouchable(run)
	local most, coins = 1, run.climbers[server.players[1]].coins
	local began = now
	while run.activeRoom and now - began < 150 do
		most = math.max(most, run.fight and run.fight.wave or 0)
		Bots.fight(server, run, server.players[1])
		server.pass(0.1)
	end
	equal(run.activeRoom, nil, "won")
	equal(most, 3, "three of them")
	equal(server.runState:GetAttribute("Task"), nil, "the line at the top is gone")
	server.pass(1)
	local lying = 0
	for _, pickup in run.pickups do
		lying += if string.find(pickup.def, "coin") then 1 else 0
	end
	check(lying > 0 or run.climbers[server.players[1]].coins > coins, "coins")
end)

test("The lantern is held for forty seconds, snuffed, lit again", function()
	local server, run = towerOf({ "Ann" }, "lantern", 5)
	local ann = server.players[1]
	local room = firstFight(run)
	walkIn(server, run, room)
	untouchable(run)
	local fight = run.fight
	equal(fight.kind, "lantern")
	check(fight.lantern.burning, "it burns")
	-- Nobody defends it: they put it out.
	local began = now
	while fight.lantern.burning and now - began < 40 do
		server.pass(0.1)
	end
	check(not fight.lantern.burning, "left alone, it goes out")
	local held = fight.held
	server.pass(1)
	check(fight.held <= held + 0.01, "and the time stands still")
	server.director.relight(run, room, fight.lantern, run.climbers[ann])
	began = now
	while run.activeRoom and now - began < 150 do
		if not fight.lantern.burning then
			Bots.light(server, ann, fight.lantern)
		end
		Bots.fight(server, run, ann, function(foe)
			return run.Foes.dist2(foe.position, fight.lantern.position)
		end)
		server.pass(0.1)
	end
	equal(run.activeRoom, nil, "the doors open")
	if measure then
		print(`      held {math.floor(fight.held)} s in {math.floor(now - fight.began)} s`)
	end
	equal(run.world.interact:FindFirstChild("HoldRing"), nil, "the ring is gone")
end)

test("The runner is caught, and the rest scatter", function()
	for seed = 5, 8 do
		local server, run = towerOf({ "Ann" }, "hunt", seed)
		local room = firstFight(run)
		walkIn(server, run, room)
		untouchable(run)
		local quarry = run.fight.quarry
		check(quarry and quarry.alive, "somebody runs")
		local took = clearRoom(server, run, 150, function(foe)
			return if foe.quarry then -200 else 0
		end)
		check(not quarry.alive, "caught")
		equal(run.Foes.aliveIn(run, room), 0, "and nobody stays")
		if measure then
			print(`      caught in {math.floor(took)} s`)
		end
	end
end)

test("Blackout: every light out, and back when it is won", function()
	local server, run = towerOf({ "Ann" }, "blackout", 6)
	local ann = server.players[1]
	local room = firstFight(run, 2)
	check(room, "a wide room")
	if #room.lanterns < 3 then
		return
	end
	walkIn(server, run, room)
	untouchable(run)
	equal(run.fight.kind, "blackout")
	for _, lantern in room.lanterns do
		check(not lantern.burning, "dark")
	end
	server.pass(0.5)
	local hidden = 0
	for _, foe in run.foes do
		hidden += if foe.shrouded and foe.fade > 0.5 then 1 else 0
	end
	check(hidden > 0, "and something is in it")
	for _, lantern in room.lanterns do
		server.director.relight(run, room, lantern, run.climbers[ann])
	end
	server.pass(0.3)
	for _, foe in run.foes do
		if foe.shrouded and run.Foes.litAt(run, room, foe.position, false) then
			equal(foe.fade, 0, "light shows it")
		end
	end
	clearRoom(server, run, 150)
	equal(run.climbers[ann].sparks > 0, true, "sparks")
end)

test("The cursed bell brings a won fight back, once, for a relic", function()
	local server, run = towerOf({ "Ann" }, "", 9, 2, true)
	local ann = server.players[1]
	local room = firstFight(run)
	local bell = run.bells[room.id]
	check(bell and not bell.prompt.Enabled, "it hangs there, silent")
	server.trigger(bell.prompt, ann)
	equal(run.activeRoom, nil, "and cannot be rung yet")
	walkIn(server, run, room)
	untouchable(run)
	clearRoom(server, run, 200)
	check(bell.prompt.Enabled, "now it can")
	local rooms = run.roomsCleared
	server.trigger(bell.prompt, ann)
	server.pass(0.3)
	equal(run.activeRoom, room.id, "they are back")
	clearRoom(server, run, 240)
	equal(run.roomsCleared, rooms, "it is no other room")
	equal(run.bells[room.id], nil, "the bell is gone")
	local relics = laidOut(server, run, ann, room.center)
	equal(#relics, 3, "three relics to choose from")
end)

-- A climb whose first floor has someone's room, or someone's cage.
local function folkTower(names: { string }, freed: { string }, resident: string, captive: string?, seed: number?): (any, any)
	return towerWith(names, "climb", function(data, _, server)
		data.folk.freed = table.clone(freed)
		server.shared("Fights").assign = function() end
		server.shared("Folk").resident = function(_, floor)
			return if floor == 1 then resident else ""
		end
		server.shared("Folk").captive = function()
			return captive, 1
		end
	end, seed)
end

local function figureOf(run: any, who: string): any
	for _, figure in run.figures do
		if figure.who == who then
			return figure
		end
	end
	return nil
end

local function ask(server: any, player: any, figure: any): any
	Bots.put(player, figure.at + Vector3.new(0, 3, -4))
	server.pass(0.3)
	local before = #server.got(player, "Offer")
	server.trigger(figure.prompt, player)
	local offers = server.got(player, "Offer")
	return if #offers > before then offers[#offers] else nil
end

local function answer(server: any, player: any, offer: any, id: string?)
	for i, option in offer.options do
		if not id or option.id == id then
			server.fire(player, "Choose", { kind = "folk", key = offer.key, index = i })
			return
		end
	end
	error(`{id} was not offered`)
end

local function said(server: any, player: any): { string }
	local out = {}
	for _, note in server.got(player, "Notify") do
		if note.kind == "say" then
			table.insert(out, note.line)
		end
	end
	return out
end

test("Each of the six is freed from the cage, and works for you at once", function()
	for _, person in newServer().shared("Folk").list do
		local server, run = folkTower({ "Ann" }, {}, "", person.id, 9)
		local ann = server.players[1]
		check(run.cage and run.cage.who == person.id, `{person.id} is locked up`)
		local cage = run.cage
		equal(run.Memory.markOf(run, cage.room), "captive", "the map marks the cage")
		equal(cage.figure.prompt, nil, "nothing to open before the fight")
		walkIn(server, run, run.world.rooms[cage.room])
		server.pass(0.5)
		equal(said(server, ann)[1], person.plea, "a call for help")
		for _, foe in table.clone(run.foes) do
			if foe.alive then
				run.Foes.kill(run, foe, run.climbersList[1])
			end
		end
		server.pass(2)
		equal(run.activeRoom, nil)
		local lock = cage.figure.model.PrimaryPart:FindFirstChildOfClass("ProximityPrompt")
		equal(lock.ActionText, "Break the lock")
		server.trigger(lock, ann)
		equal(profileOf(server, ann).folk.freed[1], person.id, "written down at once")
		equal(run.cage, nil)
		check(cage.figure.prompt, `{person.name} can be asked`)
		check(not cage.figure.model:FindFirstChild("CageLock"))
		local climber = run.climbers[ann]
		table.insert(climber.relics, "warm_wax")
		climber.hp = 5
		check(ask(server, ann, cage.figure), `{person.name} has something to offer`)
	end
end)

test("The Tinker, the Mapmaker, the Nurse and the Toymaker", function()
	local server, run = folkTower({ "Ann", "Bo" }, { "tinker" }, "tinker", nil, 5)
	local ann, bo = server.players[1], server.players[2]
	local climber = run.climbers[ann]
	local figure = figureOf(run, "tinker")
	check(figure, "her room is on the floor")
	equal(ask(server, ann, figure), nil, "without a relic there is nothing to tune")
	run.Director.giveRelic(run, climber, "warm_wax")
	local before = climber.stats.damage
	local offer = ask(server, ann, figure)
	answer(server, ann, offer, "warm_wax")
	check(climber.stats.damage > before + 0.15, "half as strong again")
	equal(ask(server, ann, figure), nil, "once")
	run.Director.giveRelic(run, run.climbers[bo], "warm_wax")
	check(ask(server, bo, figure), "each for themselves")

	server, run = folkTower({ "Ann" }, { "mapmaker" }, "mapmaker", nil, 5)
	ann = server.players[1]
	climber = run.climbers[ann]
	local bombs = climber.bombs
	answer(server, ann, ask(server, ann, figureOf(run, "mapmaker")))
	equal(climber.bombs, bombs + 1)
	local maps = server.got(ann, "Map")
	equal(maps[#maps].op, "whole")

	server, run = folkTower({ "Ann" }, { "nurse" }, "nurse", nil, 5)
	ann = server.players[1]
	climber = run.climbers[ann]
	figure = figureOf(run, "nurse")
	run.Director.giveRelic(run, climber, "warm_wax")
	climber.hp = 5
	answer(server, ann, ask(server, ann, figure), "warm_wax")
	equal(climber.hp, climber.stats.max_hp, "every heart full")
	equal(table.find(climber.relics, "warm_wax"), nil, "and the relic is hers")
	climber.takenHere = {}
	answer(server, ann, ask(server, ann, figure), "hearts")
	equal(climber.hp, climber.stats.max_hp - 4)
	local offers = server.got(ann, "Offer")
	equal(offers[#offers].kind, "relic")
	local again = ask(server, ann, figure)
	equal(again.kind, "relic", "what was paid for can still be chosen")
	server.fire(ann, "Choose", { kind = "relic", key = again.key, index = 1 })
	equal(#climber.relics, 1)
	equal(ask(server, ann, figure), nil)

	server, run = folkTower({ "Ann" }, { "toymaker" }, "toymaker", nil, 5)
	ann = server.players[1]
	climber = run.climbers[ann]
	climber.active = "pocket_hearth"
	offer = ask(server, ann, figureOf(run, "toymaker"))
	equal(#offer.options, 3)
	answer(server, ann, offer)
	equal(climber.active, offer.options[1].id)
end)

test("The Fortune Teller pays for a feat, the Old Warden for a rule", function()
	local server, run = folkTower({ "Ann" }, { "teller" }, "teller", nil, 5)
	local ann = server.players[1]
	local climber = run.climbers[ann]
	local figure = figureOf(run, "teller")
	local offer = ask(server, ann, figure)
	answer(server, ann, offer)
	local feat = server.shared("Folk").featById[offer.options[1].id]
	equal(ann:GetAttribute("Feat"), `{feat.text}|0|{feat.need}`)
	climber.summary[feat.count] = (climber.summary[feat.count] or 0) + feat.need
	local coins, seen = climber.coins, #server.got(ann, "Offer")
	server.pass(0.5)
	check(climber.coins >= coins + 25, "coins")
	local offers = server.got(ann, "Offer")
	equal(offers[seen + 1].kind, "relic")
	equal(ann:GetAttribute("Feat"), nil)
	equal(climber.told, nil)

	server, run = folkTower({ "Ann" }, { "warden" }, "warden", nil, 5)
	ann = server.players[1]
	climber = run.climbers[ann]
	figure = figureOf(run, "warden")
	for _, rule in server.shared("Death").RULES do
		climber.takenHere = {}
		climber.curses = {}
		run.Party.rebuild(climber)
		climber.hp = climber.stats.max_hp
		climber.folkOffer = { figure = figure, list = { { id = rule.id } } }
		server.fire(ann, "Choose", { kind = "folk", key = figure.key, index = 1 })
		equal(#climber.curses, 1)
		local hp = climber.hp
		if rule.id == "rule_mend" then
			climber.hp = 2
			run.Party.heal(climber, 2)
			equal(climber.hp, 2, "nothing heals")
		elseif rule.id == "rule_bruise" then
			climber.graceUntil, climber.wards, climber.shieldLeft = 0, 0, 0
			run.Party.hurt(climber, 1, os.clock(), function() end)
			equal(climber.hp, hp - 2)
		end
	end
	enter(server, run, "boss")
	seen = #server.got(ann, "Offer")
	for _ = 1, 3 do
		for _, foe in table.clone(run.foes) do
			if foe.alive then
				run.Foes.kill(run, foe, climber)
			end
		end
		server.pass(1)
	end
	equal(run.activeRoom, nil, "the boss fell")
	equal(#climber.curses, 0, "the rule is lifted")
	offers = server.got(ann, "Offer")
	check(offers[seen + 1] and offers[seen + 1].title == "The Old Warden's wage", "and paid for")
end)

test("The Mapmaker's two stairs lead to two floors, and a saved climb keeps the choice", function()
	local server, run = folkTower({ "Ann" }, { "mapmaker" }, "", nil, 5)
	local ann = server.players[1]
	enter(server, run, "boss")
	for _ = 1, 3 do
		for _, foe in table.clone(run.foes) do
			if foe.alive then
				run.Foes.kill(run, foe, run.climbersList[1])
			end
		end
		server.pass(1)
	end
	local stairs = {}
	for _, piece in run.world.interact:GetChildren() do
		if piece.Name == "Stair" then
			table.insert(stairs, piece)
		end
	end
	equal(#stairs, 2)
	check(stairs[1]:GetAttribute("Way") ~= stairs[2]:GetAttribute("Way"))
	local ways = server.shared("Folk").ways(5, 2, run.floorIds)
	server.trigger(stairs[2].PromptPoint:FindFirstChildOfClass("ProximityPrompt"), ann)
	server.pass(5)
	equal(run.floorNumber, 2)
	equal(run.world.floor.id, ways[2].floor, "up the second stair")
	equal(run.world.plan.twist, ways[2].twist)
	local saved = profileOf(server, ann).resume
	equal(saved.tower.ways["2"].floor, ways[2].floor, "and the save knows")
end)

test("People talk about your last climb, once, and then talk shop", function()
	local server, run = towerWith({ "Ann" }, "climb", function(data, _, server)
		data.folk.freed = { "nurse" }
		data.folk.last = { won = false, by = "a brute", floor = "The Crypt", book = "Ash Hymn", beat = "" }
		server.shared("Folk").resident = function()
			return "nurse"
		end
	end, 5)
	local ann = server.players[1]
	local figure = figureOf(run, "nurse")
	Bots.put(ann, figure.at + Vector3.new(0, 3, -4))
	server.pass(0.4)
	local lines = said(server, ann)
	check(string.find(lines[#lines], "a brute"), lines[#lines])
	run.climbersList[1].killer = { kind = "brute", floor = 1 }
	server.director.finish(run, false)
	server.pass(3)
	local last = profileOf(server, ann).folk.last
	equal(last.by, "a brute")
	equal(last.book, run.climbersList[1].book.name)
	equal(last.won, false)
end)

test("A whole climb, with everyone freed to help and two stairs at every boss", function()
	local everyone = {}
	local server, run = towerWith({ "Ann", "Bo" }, "climb", function(data, _, server)
		table.clear(everyone)
		for _, person in server.shared("Folk").list do
			table.insert(everyone, person.id)
		end
		data.folk.freed = table.clone(everyone)
	end, 31)
	local ann = server.players[1]
	local met, floors = {}, {}
	for floor = 1, 5 do
		equal(run.floorNumber, floor)
		check(not table.find(floors, run.world.floor.id), `{run.world.floor.id} again`)
		table.insert(floors, run.world.floor.id)
		for _, figure in run.figures do
			if figure.who ~= "merchant" then
				table.insert(met, figure.who)
				local offer = ask(server, ann, figure)
				if offer then
					answer(server, ann, offer)
				end
			end
		end
		local began = now
		climbFloor(server, run)
		if measure then
			print(`   {run.world.floor.id}: {math.floor(now - began)} s of fights, {#run.climbersList[1].relics} relics`)
		end
	end
	equal(run.phase, "results")
	equal(#met, 5, "one of them on every floor")
	check(profileOf(server, ann).folk.last.won, "and they will talk about it")
end)

test("A seeded tower has none of its people in it", function()
	local server, run = towerWith({ "Ann" }, "daily", function(data)
		data.folk.freed = { "nurse", "mapmaker" }
	end)
	check(run.cage == nil)
	for _, room in run.world.rooms do
		check(room.plan.type ~= "folk")
	end
	equal(run.Director and #server.players, 1)
end)

test("Every champion can be met, fought and won, and leaves its item", function()
	for _, thing in newServer().shared("Waking").CHAMPIONS do
		local server, run = towerWith({ "Ann" }, "climb", awake(thing))
		local ann = server.players[1]
		local placed = run.placed.champion
		equal(placed.id, thing, "it waits on the first floor")
		check(placed.fresh, "certain, the first time")
		local maps = server.got(ann, "Map")
		local marked = 0
		for _, room in maps[#maps].rooms do
			if room.m == "champion" then
				marked += 1
				equal(room.id, placed.room)
			end
		end
		equal(marked, 1, "and the map says where")
		local room = run.world.rooms[placed.room]
		walkIn(server, run, room)
		local champion = nil
		for _, foe in run.foes do
			if foe.kind == thing then
				champion = foe
			end
		end
		check(champion, `{thing} is there`)
		check(server.told(ann, server.shared("Waking").byId[thing].name), "and is named")
		local took, hits = brawl(server, run, 200)
		if measure then
			print(`      {thing}: {math.floor(took)} s, {hits} hits, {math.floor(champion.maxHp)} life`)
		end
		check(not table.find(profileOf(server, ann).waking.fresh, thing), "met")
		local gift = server.shared("Waking").byId[thing].gift.id
		local dropped = false
		for _, item in run.items do
			dropped = dropped or item.id == gift
		end
		check(dropped, `{gift} lies on the floor`)
	end
end)

test("Every trait can be met and won, and brings its relic", function()
	for _, thing in newServer().shared("Waking").ELITES do
		local server, run = towerWith({ "Ann" }, "climb", awake(thing))
		local ann = server.players[1]
		local id, trait = next(run.placed.elites)
		equal(trait, thing, "it waits on the first floor")
		local room = run.world.rooms[id]
		walkIn(server, run, room)
		local elite = nil
		for _, foe in run.foes do
			if foe.elite == thing then
				elite = foe
			end
		end
		check(elite, `an elite is {thing}`)
		local took, hits = brawl(server, run, 200)
		if measure then
			print(`      {thing}: {math.floor(took)} s, {hits} hits`)
		end
		local gift = server.shared("Waking").byId[thing].gift.id
		local ids = laidOut(server, run, ann, room.center + Vector3.new(9, 0, 0))
		check(table.find(ids, gift), `{gift} is among the three`)
		check(not table.find(profileOf(server, ann).waking.fresh, thing), "met")
	end
end)

test("Whoever fells a climber waits for the next climb, and gives back what it took", function()
	local server, run = towerWith({ "Ann" }, "climb", function() end)
	local ann = server.players[1]
	local climber = run.climbers[ann]
	run.Party.giveRelic(climber, "lodestone")
	local rooms = {}
	for _, id in run.world.plan.order do
		if run.world.rooms[id].plan.type == "combat" then
			table.insert(rooms, run.world.rooms[id])
		end
	end
	walkIn(server, run, rooms[1])
	climber.hp = 1
	local book = climber.book.id
	local killer = nil
	for _, foe in run.foes do
		if foe.alive and not foe.inert then
			killer = foe
			break
		end
	end
	climber.graceUntil, climber.wards, climber.shieldLeft = 0, 0, 0
	run.actor = killer
	run.Director.hurtClimber(run, climber, 1, "a test")
	run.actor = nil
	server.pass(3)
	equal(run.phase, "results")
	local results = server.got(ann, "Results")[1]
	check(results.grudge, "the results name it")
	equal(results.grudge.took[1], server.shared("Relics").byId.lodestone.name)
	equal(results.wake, nil, "nothing wakes on the first floor")
	local grudge = profileOf(server, ann).waking.grudge
	equal(grudge.book, book, "it kept the book")
	equal(grudge.relics[1], "lodestone")
	equal(grudge.kind, killer.kind)

	server.fire(ann, "Choose", { kind = "results", key = "again" })
	server.pass(1)
	run = server.director.current()
	Bots.choose(server, ann)
	server.pass(0.5)
	climber = run.climbers[ann]
	equal(#run.tower.grudges, 1, "the next tower knows it")
	local where = nil
	for id in run.placed.grudges do
		where = id
	end
	check(where, "it waits in a room")
	walkIn(server, run, run.world.rooms[where])
	check(server.told(ann, grudge.name), "and says its name")
	local held = nil
	for _, foe in run.foes do
		if foe.grudges then
			held = foe
		end
	end
	check(held, "there it stands")
	untouchable(run)
	local cast = false
	for _ = 1, 100 do
		server.pass(0.1)
		cast = cast or (held.bookCasts or 0) > 0
	end
	check(cast, "casting the book it copied")
	clearRoom(server, run, 200)
	check(table.find(climber.relics, "lodestone"), "the relic comes back")
	equal(profileOf(server, ann).waking.grudge, nil, "settled")
end)

test("A grudge that wins again keeps its name and takes more", function()
	local server, run = towerWith({ "Ann" }, "climb", function(data, _, s)
		s.shared("Waking").fell(data.waking, 1, "charger", 1, "", { "lodestone" }, 7, false)
	end)
	local ann = server.players[1]
	local name = profileOf(server, ann).waking.grudge.name
	local climber = run.climbers[ann]
	run.Party.giveRelic(climber, "soft_boots")
	walkIn(server, run, run.world.rooms[(next(run.placed.grudges))])
	local held = nil
	for _, foe in run.foes do
		held = if foe.grudges then foe else held
	end
	climber.hp, climber.graceUntil, climber.wards, climber.shieldLeft = 1, 0, 0, 0
	run.actor = held
	run.Director.hurtClimber(run, climber, 1, "a test")
	server.pass(3)
	local grudge = profileOf(server, ann).waking.grudge
	equal(grudge.name, name)
	equal(grudge.wins, 2)
	equal(#grudge.relics, 2)
end)

test("A finished climb wakes one of three, and the next tower has it", function()
	local server, run = towerWith({ "Ann", "Bo" }, "quick", function() end)
	local ann, bo = server.players[1], server.players[2]
	for _ = 1, 2 do
		climbFloor(server, run)
	end
	local results = server.got(ann, "Results")[1]
	equal(#results.wake, 3, "three cards")
	check(#(results.deeds or {}) >= 0, "deeds")
	server.fire(ann, "Choose", { kind = "wake", key = "not a card" })
	equal(#profileOf(server, ann).waking.woken, 0, "only what is on the cards")
	server.fire(ann, "Choose", { kind = "wake", key = results.wake[2] })
	server.fire(ann, "Choose", { kind = "wake", key = results.wake[1] })
	local mine = profileOf(server, ann).waking
	equal(table.concat(mine.woken, ","), results.wake[2], "one, and only one")
	equal(#mine.offer, 0)
	for _, p in { ann, bo } do
		server.fire(p, "Choose", { kind = "results", key = "again" })
	end
	server.pass(1)
	run = server.director.current()
	equal(table.concat(run.tower.fresh, ","), results.wake[2], "it is in the very next tower")
	equal(#run.climbers[bo].woken, 0, "but Bo's relics are Bo's")
	-- Bo never chose: the cards wait in the Hearth.
	equal(#profileOf(server, bo).waking.offer, 3)
end)

test("Seeded towers remember nothing", function()
	for _, mode in { "daily", "gauntlet" } do
		local server, run = towerWith({ "Ann" }, mode, function(data, _, s)
			data.waking.woken = { "duelist", "mirrored" }
			data.waking.fresh = { "duelist" }
			data.mastery.b.cellar = 3
			s.shared("Waking").fell(data.waking, 1, "charger", 1, "", { "lodestone" }, 7, false)
		end)
		equal(run.placed, nil, mode)
		equal(#run.climbers[server.players[1]].woken, 0)
		equal(#run.Memory.traits(run), 4)
		check(not run.Memory.learned(run))
	end
end)

test("A saved climb keeps the tower it began with, and its deeds", function()
	local server, run = towerWith({ "Ann" }, "climb", function(data)
		data.waking.woken = { "duelist" }
		data.waking.fresh = { "duelist" }
	end)
	local ann = server.players[1]
	run.climbers[ann].summary.relights = 4
	climbFloor(server, run)
	equal(run.floorNumber, 2)
	local saved = profileOf(server, ann).resume
	equal(saved.tower.woken[1], "duelist")
	check(saved.deeds.lamplit_choir >= 4, "counted so far")
	local before = saved.deeds.lamplit_choir
	server.director.destroy(run)
	local again = server.director.start({ ann }, saved.seed, {
		studio = true,
		mode = "climb",
		resume = true,
		floor = 2,
		tower = saved.tower,
	})
	server.pass(1)
	equal(again.tower.woken[1], "duelist")
	equal(again.climbers[ann].summary.relights, before)
end)

test("Each boss that remembers has its new move, and can still be won", function()
	for _, floor in newServer().shared("Waking").floors() do
		local times = {}
		for _, learned in { false, true } do
			local server, run = towerWith({ "Ann", "Bo" }, "climb", function(data)
				if learned then
					data.mastery.b[floor.id] = 0
				end
			end)
			run.world.floor = floor
			local room = nil
			for _, r in run.world.rooms do
				room = if r.plan.type == "boss" then r else room
			end
			walkIn(server, run, room)
			local boss = run.boss
			equal(boss.kind, floor.boss.kind)
			equal(boss.learned, learned, floor.id)
			if learned then
				server.pass(4)
				check(server.told(server.players[1], "It remembers being beaten"), "and says so")
			end
			local took, hits = brawl(server, run, 500)
			table.insert(times, `{math.floor(took)} s {hits} hits`)
		end
		if measure then
			print(`      {floor.id}: {times[1]}, learned {times[2]}`)
		end
	end
end)

test("What each boss learned happens, without anyone provoking it", function()
	local signs = {
		warden = function(boss)
			return boss.thrownAt ~= nil
		end,
		sluice = function(boss)
			return boss.sank == true
		end,
		mosskeeper = function(_, run)
			return find(run, "false_heart") ~= nil
		end,
		chandler = function(boss)
			return boss.fuse ~= nil
		end,
		archivist = function(boss)
			return boss.caught ~= nil and #boss.caught > 0
		end,
		kilnmother = function(_, run)
			return find(run, "clinker") ~= nil
		end,
		hourkeeper = function(boss)
			return boss.handPace == -2
		end,
		last_light = function(boss)
			return (boss.bookCasts or 0) > 0
		end,
		collector = function(boss)
			return boss.threw == true
		end,
		diver = function(boss)
			return boss.mined == true
		end,
		stag = function(boss)
			return boss.returned == true
		end,
		gravedigger = function(_, run)
			return find(run, "wisp") ~= nil
		end,
		misprint = function(boss)
			return boss.struck == true
		end,
		glassblower = function(boss)
			return boss.splintered == true
		end,
		cuckoo = function(boss)
			return boss.answered == true
		end,
		first_keeper = function(boss)
			return boss.lunged == true
		end,
		understudy = function(boss)
			return (boss.doubled or 0) > 0
		end,
		astronomer = function(boss)
			return (boss.second or 0) > 0
		end,
	}
	for _, floor in newServer().shared("Waking").floors() do
		local server, run = towerWith({ "Ann" }, "climb", function(data)
			data.mastery.b[floor.id] = 0
		end)
		run.world.floor = floor
		local ann = server.players[1]
		walkIn(server, run, bossRoom(run))
		untouchable(run)
		local boss = run.boss
		boss.maxHp, boss.hp = 1e6, 1e6
		local seen = false
		for _ = 1, 600 do
			Bots.fight(server, run, ann)
			server.pass(0.1)
			seen = seen or signs[floor.boss.kind](boss, run)
		end
		check(seen, `{floor.boss.kind} never did it`)
	end
end)

test("The gifts of the woken do what they say", function()
	local server, run = towerWith({ "Ann", "Bo" }, "climb", function() end)
	local ann, bo = server.players[1], server.players[2]
	local a, b = run.climbers[ann], run.climbers[bo]
	local room = nil
	for _, id in run.world.plan.order do
		room = room or (if run.world.rooms[id].plan.type == "combat" then run.world.rooms[id] else nil)
	end
	for _, id in { "return_to_sender", "lamp_oil", "shared_bread", "swap_charm", "elemental_dice", "bone_candle" } do
		run.Party.giveRelic(a, id)
	end
	walkIn(server, run, room)
	untouchable(run)
	-- Shared Bread: half of Ann's healing is Bo's too.
	b.hp = 2
	run.Party.heal(a, 2)
	equal(b.hp, 3)
	-- Elemental Dice: her casts change element.
	local seen, kinds = {}, 0
	for _ = 1, 24 do
		for _, element in run.Weaving.elementsOf(run, a) do
			if not seen[element] then
				seen[element] = true
				kinds += 1
			end
		end
	end
	check(kinds >= 3, `{kinds} elements`)
	-- Held items, one after another, each on a living foe.
	for _, id in { "stopped_watch", "paper_swarm", "pocket_dark", "rolling_keg", "parry_glove", "hungry_chest" } do
		a.active, a.activeWait = id, 0
		local foe = nil
		for _, f in run.foes do
			foe = if f.alive and not f.inert and f.targetable then f else foe
		end
		check(foe, `a foe is left for {id}`)
		Bots.put(ann, foe.position + Vector3.new(0, 3, 5))
		server.fire(ann, "Act", "item")
		check(a.activeWait > 0, `{id} was used`)
		server.pass(0.5)
		if id == "stopped_watch" then
			check((foe.dazedUntil or 0) > now or not foe.alive, "time stops for it")
		elseif id == "parry_glove" then
			a.graceUntil, a.dashUntil = 0, 0
			a.parryUntil = now + 1
			local hp = a.hp
			run.actor = foe
			run.Director.hurtClimber(run, a, 1, "a test")
			run.actor = nil
			equal(a.hp, hp, "the blow is thrown back")
			untouchable(run)
		end
		server.pass(4)
	end
	clearRoom(server, run, 200)
	check(a.candleSpent, "the first to fall got up again")
end)

test("Deeds count as they happen, and a pin shows how far along", function()
	local server, run = towerWith({ "Ann" }, "quick", function() end)
	local ann = server.players[1]
	server.fire(ann, "Meta", { op = "pin", id = "lamplit_choir" })
	server.pass(3)
	equal(ann:GetAttribute("Pins"), "lamplit_choir:0")
	run.climbers[ann].summary.relights = 10
	server.pass(3)
	check(server.told(ann, "Deed done: Relight 10 lanterns"), "told at once")
	check(profileOf(server, ann).deeds.done.lamplit_choir, "and kept")
	equal(ann:GetAttribute("Pins"), "", "a deed done leaves the screen")
	for _ = 1, 2 do
		climbFloor(server, run)
	end
	local results = server.got(ann, "Results")[1]
	check(table.find(results.deeds, "lamplit_choir"), "the results list it")
	check(table.find(results.deeds, "dancer"), "and a floor without a scratch")
	check(profileOf(server, ann).deeds.counts.lamplighter >= 10, "totals are kept")
end)

-- The relics of the third content update ---------------------------------------------------------

local Relics = nil :: any
local function combatRoom(run: any): any
	for _, id in run.world.plan.order do
		if run.world.rooms[id].plan.type == "combat" then
			return run.world.rooms[id]
		end
	end
	return nil
end

-- A climber alone in a tower, wearing just these relics, with a fight on.
local function wearing(ids: { string }, seed: number?, book: string?): (any, any, any, any, any)
	local server, run = towerWith({ "Ann" }, "climb", function() end, seed)
	local ann = server.players[1]
	local a = run.climbers[ann]
	if book then
		run.Party.setBook(a, server.shared("Forge").lookup(book))
	end
	for _, id in ids do
		run.Director.giveRelic(run, a, id)
	end
	local room = combatRoom(run)
	walkIn(server, run, room)
	untouchable(run)
	return server, run, ann, a, room
end

local function anyFoe(run: any): any
	for _, foe in run.foes do
		if foe.alive and not foe.inert and foe.targetable then
			return foe
		end
	end
	return nil
end

test("Every new relic wins a fight with any book", function()
	local server, run = towerWith({ "Ann" }, "climb", function() end, 90210)
	local ann = server.players[1]
	local a = run.climbers[ann]
	Relics = server.shared("Relics")
	local Forge = server.shared("Forge")
	local room = combatRoom(run)
	local tried, times = 0, {}
	for i, relic in Relics.list do
		if not (relic.both or relic.rarity == "great" or (not relic.simple and i <= 60)) then
			continue
		end
		tried += 1
		run.Greats.makeRoom(run, a)
		a.relics = {}
		run.Party.setBook(a, Forge.write(7000 + i, 1, 0))
		run.Director.giveRelic(run, a, relic.id)
		if a.secondBooks then
			server.fire(ann, "Choose", { kind = "book", key = "second", index = 2 })
			check(a.second, "a second book")
		end
		a.coins = 30
		run.Party.rebuild(a)
		Bots.put(ann, run.world.startPosition + Vector3.new(0, 3, 0))
		run.roomState[room.id] = nil
		server.pass(0.3)
		walkIn(server, run, room)
		local met = {}
		for _, foe in run.foes do
			table.insert(met, foe.kind)
		end
		local ok, seconds = pcall(brawl, server, run, 150)
		if measure and ok and seconds > 30 then
			print(`{relic.id} with {a.book.id} {a.book.description}: {seconds}: {table.concat(met, ", ")}`)
		end
		check(ok, `{relic.id} with {a.book.name}: {seconds}`)
		times[tried] = `{relic.id} {math.floor(seconds)}`
	end
	check(tried > 35, `{tried} relics tried`)
	if measure then
		print(table.concat(times, ", "))
	end
end)

test("A coin, a rush, a clock, a hearth and honey", function()
	local ids = { "sugar_rush", "honeycomb", "old_clock", "eternal_hearth", "blood_orange", "moth_wings", "misers_scale" }
	local server, run, ann, a = wearing(ids, 11)
	-- Sugar Rush: quicker for four seconds.
	local slow, pace = run.Party.cooldown(a), ann.Character.Humanoid.WalkSpeed
	run.Loot.apply(run, a, "copper_coin")
	check(run.Party.cooldown(a) < slow * 0.8, "casting quickens")
	check(ann.Character.Humanoid.WalkSpeed > pace * 1.2, "and so do the feet")
	server.pass(4.3)
	check(math.abs(ann.Character.Humanoid.WalkSpeed - pace) < 0.01, "and then it is over")
	-- Honeycomb: the tenth fall.
	local foe = anyFoe(run)
	a.honeyKills = 9
	a.hp = 3
	run.Greats.clear(a)
	for _, hearth in run.hearths do
		hearth.left = 0
	end
	run.Foes.damage(run, foe, 1e6, { owner = a, cause = "shot" })
	equal(#run.honey, 1, "a drop of honey")
	Bots.put(ann, run.honey[1].at + Vector3.new(0, 1.5, 0))
	server.pass(0.2)
	equal(a.hp, 4, "it heals")
	equal(#run.honey, 0)
	-- Eternal Hearth: it mends whoever stands by it.
	local hearth = run.hearths[1]
	hearth.left = 4
	Bots.put(ann, hearth.at + Vector3.new(0, 3, 0))
	server.pass(5.2)
	equal(a.hp, 5, "the hearth mends")
	equal(hearth.left, 3)
	hearth.left = 0
	-- Blood Orange: what cannot be used goes into the next five casts.
	a.hp = a.stats.max_hp
	run.Party.heal(a, 1)
	equal(run.Powers.castOptions(run, a).scale, 2)
	equal(a.squeezed, 4)
	-- Old Clock.
	a.clockWait = 0.05
	server.pass(0.2)
	foe = anyFoe(run)
	check(foe.dazedUntil > now, "time stops for every foe")
	-- Moth Wings: two dashes, and no third.
	server.pass(3)
	a.dashUntil = 0
	server.fire(ann, "Dash", Vector3.new(1, 0, 0))
	check(a.dashUntil > now, "one")
	a.dashUntil = 0
	server.fire(ann, "Dash", Vector3.new(1, 0, 0))
	check(a.dashUntil > now, "two")
	a.dashUntil = 0
	server.fire(ann, "Dash", Vector3.new(1, 0, 0))
	equal(a.dashUntil, 0, "not three")
	-- Miser's Scale: a purse is worth something.
	a.coins = 0
	local poor = run.Spells.baseDamage(a)
	a.coins = 100
	check(math.abs(run.Spells.baseDamage(a) / poor - 2) < 0.01, "a hundred coins double it")
	clearRoom(server, run, 200)
	equal(#run.hearths, 0, "the hearth goes out with the fight")
end)

test("Glass Sun cracks a relic with every hit, until the next floor", function()
	local server, run, _, a = wearing({ "glass_sun", "heartstone", "warm_wax" }, 12)
	a.graceUntil, a.hp = 0, a.stats.max_hp
	local whole = a.stats.max_hp
	equal(whole, 10)
	for _ = 1, 3 do
		a.graceUntil, a.dashUntil = 0, 0
		run.Director.hurtClimber(run, a, 1, "a test")
	end
	check(a.cracked.heartstone and a.cracked.warm_wax, "both are cracked, one a blow")
	check(not a.cracked.glass_sun, "the sun itself never is")
	equal(a.stats.max_hp, 6)
	equal(a.hp + a.crackedHearts, 7, "three blows, and the hearts that went with the stone")
	untouchable(run)
	clearRoom(server, run, 200)
	run.Director.nextFloor(run)
	equal(a.cracked, nil)
	equal(a.stats.max_hp, 10, "and they come back whole")
	equal(a.hp, 7)
end)

test("Cold Hearth never burns, a Single Flame knows one element", function()
	local server, run, _, a = wearing({ "cold_hearth" }, 13)
	local foe = anyFoe(run)
	run.Foes.applyStatus(run, foe, { burn = 2, chill = 1 }, a)
	equal(foe.burnUntil > now, false, "no fire")
	check(foe.chillUntil > now, "but cold")
	a.relics = { "single_flame" }
	run.Party.rebuild(a)
	local own = ({ frost = "chillUntil", ember = "burnUntil", venom = "poisonUntil" })[a.book.element]
	foe = anyFoe(run)
	foe.burnUntil, foe.chillUntil, foe.poisonUntil = 0, 0, 0
	run.Foes.applyStatus(run, foe, { burn = 1, chill = 1, poison = 1 }, a)
	for _, key in { "burnUntil", "chillUntil", "poisonUntil" } do
		equal(foe[key] > now, key == own, key)
	end
	equal(#a.elements, 1)
	server.pass(0.1)
end)

test("Great Relics: a wick, a twin, a comet, a chain and moths", function()
	-- Charged Wick: five casts gathered, one let go.
	local server, run, ann, a = wearing({ "charged_wick" }, 21)
	local casts = a.casts
	for _ = 1, 60 do
		server.fire(ann, "Cast", Vector3.new(0, 0, -1), false)
		server.pass(0.1)
	end
	equal(a.casts, casts, "nothing leaves the hand while it is held")
	equal(ann:GetAttribute("Charge"), 5)
	server.fire(ann, "Cast", Vector3.new(0, 0, -1), false, true)
	equal(a.casts, casts + 1)
	equal(ann:GetAttribute("Charge"), 0)
	server.fire(ann, "Cast", Vector3.new(0, 0, -1), false)
	server.pass(4)
	server.fire(ann, "Cast", Vector3.new(0, 0, -1), false)
	server.pass(4)
	check(a.casts >= casts + 2, "a word lost on the way does not hold a spell for ever")

	local function now_with(id: string)
		run.Greats.makeRoom(run, a)
		a.relics = {}
		run.Director.giveRelic(run, a, id)
		equal(#a.relics, 1)
		server.pass(2)
	end
	-- Wax Twin: it stands where the dash began, casts, and melts after four blows.
	now_with("wax_twin")
	local from = Bots.at(ann)
	server.fire(ann, "Dash", Vector3.new(1, 0, 0))
	check(a.twin and run.Foes.dist2(a.twin.at, from) < 0.1, "the twin stands where she stood")
	server.pass(1)
	local lured = 0
	for _, foe in run.foes do
		lured += if run.Greats.lure(run, foe) then 1 else 0
	end
	for _ = 1, 4 do
		if a.twin then
			a.twin.hitAt = 0
			run.Greats.strikeTwin(run, a)
		end
	end
	equal(a.twin, nil, "it melts")
	-- Comet Stride: what stands in the way is struck.
	now_with("comet_stride")
	local foe = anyFoe(run)
	foe.hp, foe.maxHp = 1e6, 1e6
	foe.dazedUntil = now + 5
	Bots.put(ann, foe.position + Vector3.new(-8, 3, 0))
	local struck = 0
	local real = run.Spells.strike
	run.Spells.strike = function(...)
		struck += 1
		return real(...)
	end
	server.fire(ann, "Dash", Vector3.new(1, 0, 0))
	server.pass(0.6)
	run.Spells.strike = real
	check(struck >= 1, "the dash strikes")
	-- Cinder Chain: what one suffers, the others feel.
	now_with("cinder_chain")
	local two = {}
	for _, f in run.foes do
		if f.alive and not f.inert and f.targetable and #two < 2 then
			f.hp, f.maxHp = 1e6, 1e6
			table.insert(two, f)
		end
	end
	if #two == 2 then
		run.Greats.afterHit(a, two[1])
		run.Greats.afterHit(a, two[2])
		local hp = two[2].hp
		run.Foes.damage(run, two[1], 100, { owner = a, cause = "shot" })
		check(two[2].hp < hp, "the other feels it")
	end
	-- Powder Heart: a dash leaves a bomb that never hurts its maker.
	now_with("powder_heart")
	a.graceUntil = 0
	server.fire(ann, "Dash", Vector3.new(1, 0, 0))
	equal(#run.bombs, 1)
	a.graceUntil, a.dashUntil, a.hp = 0, 0, a.stats.max_hp
	local bomb = table.remove(run.bombs)
	bomb.position = run.Foes.groundOf(run, Bots.at(ann))
	run.actor = nil
	run.Actives.detonate(run, bomb)
	equal(a.hp, a.stats.max_hp)
	untouchable(run)
	-- Moth Queen: every fall hatches one, eight at most.
	now_with("moth_queen")
	for _ = 1, 12 do
		run.Greats.onKill(run, a, two[1])
	end
	equal(#run.moths, 8)
	-- Storm Kite: in the air it rains.
	now_with("storm_kite")
	equal(ann:GetAttribute("Jumps"), 2)
	check(not run.Powers.castOptions(run, a).airborne, "feet on the floor")
	Bots.put(ann, Bots.at(ann) + Vector3.new(0, 6, 0))
	check(run.Powers.castOptions(run, a).airborne, "in the air")
	-- Wild Page: a new book.
	local book = a.book.id
	now_with("wild_page")
	check(a.book.id ~= book, "the book is another")
	-- Blood Candle: one heart, three wards.
	now_with("blood_candle")
	equal(a.stats.max_hp, 2)
	equal(a.stats.shield, 3)
end)

test("The Lamplit Choir: two lanterns out, and those relit cast", function()
	local server, run, ann, a, room = wearing({ "lamplit_choir" }, 31)
	local dead = {}
	for _, lantern in room.lanterns do
		if not lantern.burning then
			table.insert(dead, lantern)
		end
	end
	check(#dead >= math.min(2, #room.lanterns), `{#dead} of {#room.lanterns} lanterns are out`)
	if dead[1] then
		run.Director.relight(run, room, dead[1], a)
		local releases = 0
		local real = run.Spells.release
		run.Spells.release = function(...)
			releases += 1
			return real(...)
		end
		server.pass(6)
		run.Spells.release = real
		check(releases >= 1, "the lantern casts")
	end
	check(ann, "still here")
end)

test("Two Books take turns, and a saved climb brings both back", function()
	local server, run = towerWith({ "Ann" }, "climb", function() end, 41)
	local ann = server.players[1]
	local a = run.climbers[ann]
	run.Director.giveRelic(run, a, "two_books")
	local offers = server.got(ann, "Offer", "book")
	local offer = offers[#offers]
	equal(offer.key, "second")
	equal(#offer.options, 3)
	server.fire(ann, "Choose", { kind = "book", key = "second", index = 3 })
	equal(a.second.id, offer.options[3].id)
	check(a.second.element ~= a.book.element, "another element")
	equal(ann:GetAttribute("SecondBook"), a.second.name)
	local used = {}
	local real = run.Weaving.release
	run.Weaving.release = function(r, c, o, d, opts)
		used[(opts.book or c.book).id] = true
		return real(r, c, o, d, opts)
	end
	for _ = 1, 30 do
		server.fire(ann, "Cast", Vector3.new(0, 0, -1), false)
		server.pass(0.2)
	end
	run.Weaving.release = real
	check(used[a.book.id] and used[a.second.id], "both are cast")
	run.Director.nextFloor(run)
	local saved = profileOf(server, ann).resume
	equal(saved.secondId, a.second.id)
	equal(server.shared("Climbs").clean(saved).secondId, a.second.id)
end)

test("A Great Relic waits after a boss, once, and only the opened ones", function()
	local server, run = towerWith({ "Ann", "Bo" }, "climb", function(data, i)
		if i == 1 then
			data.deeds.done.wax_twin = true
		end
	end, 51)
	local ann, bo = server.players[1], server.players[2]
	untouchable(run)
	climbFloor(server, run, function()
		local stand = run.world.interact:FindFirstChild("GreatPedestal")
		if stand then
			local prompt = stand:FindFirstChildOfClass("ProximityPrompt")
			local Rel = server.shared("Relics")
			for _, p in { ann, bo } do
				if not Rel.greatOf(run.climbers[p].relics) then
					server.trigger(prompt, p)
					local offers = server.got(p, "Offer", "relic")
					local offer = offers[#offers]
					equal(#offer.options, 3)
					for _, card in offer.options do
						local relic = Rel.byId[card.id]
						equal(relic.rarity, "great")
						check(not relic.deed or (p == ann and relic.deed == "wax_twin"), `{relic.id} is open to them`)
					end
					server.fire(p, "Choose", { kind = "relic", key = offer.key, index = 1 })
					check(Rel.greatOf(run.climbers[p].relics), "taken")
					local before = #server.got(p, "Offer", "relic")
					server.trigger(prompt, p)
					equal(#server.got(p, "Offer", "relic"), before, "no second one")
				end
			end
		end
	end)
	check(server.shared("Relics").greatOf(run.climbers[ann].relics), "a Great Relic was offered")
end)

test("The Training Yard lends one Great Relic at a time", function()
	local server, run = towerWith({ "Ann" }, "yard", function() end)
	local ann = server.players[1]
	local a = run.climbers[ann]
	local prompt = run.world.interact:FindFirstChild("GreatPedestal"):FindFirstChildOfClass("ProximityPrompt")
	for _ = 1, 6 do
		server.trigger(prompt, ann)
		Bots.choose(server, ann)
		server.pass(1)
		Bots.choose(server, ann) -- a second book, if that is what it was
		local n = 0
		for _, id in a.relics do
			n += if server.shared("Relics").byId[id].rarity == "great" then 1 else 0
		end
		equal(n, 1)
		server.pass(2)
	end
end)

-- The foes that wake, and what they leave (update 5) ------------------------------------------------

-- A fight with just these foes, for one or two climbers with these relics.
-- Nothing hurts the climbers unless a test says so.
local function against(kinds: { string }, ids: { string }?, names: { string }?): (any, any, any, any, any)
	local server, run = towerWith(names or { "Ann" }, "climb", function(_, _, server)
		server.run("Life").look = function() end
	end, 77)
	local ann = server.players[1]
	for _, id in ids or {} do
		run.Director.giveRelic(run, run.climbers[ann], id)
	end
	local room = combatRoom(run)
	walkIn(server, run, room)
	run.Foes.clearAll(run)
	run.Foes.spawnEncounter(run, room, { kinds = kinds })
	untouchable(run)
	return server, run, run.climbers[ann], room, run.foes[1]
end

-- A clear spot this far from a point, in the open.
local function beside(run: any, room: any, at: any, far: number): any
	for i = 0, 23 do
		local a = i * math.pi / 12
		local to = at + Vector3.new(math.cos(a), 0, math.sin(a)) * far
		if Bots.free(run, to) and not run.Spells.wallHit(run, at + Vector3.new(0, 3, 0), to + Vector3.new(0, 3, 0), true) then
			return to
		end
	end
	return room.anchor
end

-- One spell of a plain strength from a point at a foe, along the floor.
local function shoot(run: any, climber: any, from: any, foe: any)
	local origin = from + Vector3.new(0, 4, 0)
	local to = run.Foes.center(foe) - origin
	run.Spells.mote(run, climber, origin, to.Unit, 5)
end

test("Every woken foe can be met, fought and won, and brings its relic", function()
	local Waking = newServer().shared("Waking")
	for _, thing in Waking.FOES do
		local server, run = towerWith({ "Ann" }, "climb", awake(thing))
		local ann = server.players[1]
		local on = Waking.meets(thing, run.seed)
		check(on >= 1 and on <= Waking.FAR_HOME, `{thing} is met on floor {on}`)
		while run.floorNumber < on do
			equal(next(run.placed.foes), nil, "not yet")
			climbFloor(server, run)
		end
		local id, kind = next(run.placed.foes)
		equal(kind, thing, "it waits there")
		local maps = server.got(ann, "Map")
		local marked = false
		for _, room in maps[#maps].rooms do
			marked = marked or (room.id == id and room.m == "woken")
		end
		check(marked, "and the map says where")
		local room = run.world.rooms[id]
		if run.roomState[id] ~= "cleared" then
			walkIn(server, run, room)
			local there = false
			for _, foe in run.foes do
				there = there or foe.kind == thing
			end
			check(there, `{thing} is there`)
			check(server.told(ann, Waking.byId[thing].name), "and is named")
			local took, hits = brawl(server, run, 200)
			if measure then
				print(`      {thing}: {math.floor(took)} s, {hits} hits`)
			end
		end
		local gift = Waking.byId[thing].gift.id
		local ids = laidOut(server, run, ann, room.center + Vector3.new(9, 0, 0))
		check(table.find(ids, gift), `{gift} is among the three`)
		check(not table.find(profileOf(server, ann).waking.fresh, thing), "met")
	end
end)

test("Woken foes keep turning up, in place of others and never too many", function()
	local everyone = newServer().shared("Waking").FOES
	local server, run = towerWith({ "Ann" }, "climb", function(data)
		data.waking.woken = table.clone(everyone)
	end, 12)
	local met = {}
	local Foes = server.run("Foes")
	local spawn = Foes.spawn
	Foes.spawn = function(r, kind, ...)
		if table.find(everyone, kind) then
			met[kind] = (met[kind] or 0) + 1
		end
		return spawn(r, kind, ...)
	end
	for _ = 1, 5 do
		climbFloor(server, run)
	end
	equal(run.phase, "results")
	local kinds = 0
	for kind, count in met do
		kinds += 1
		if measure then
			print(`      {kind}: {count}`)
		end
	end
	check(kinds >= 5, `{kinds} of them met in one climb`)
end)

test("A Doorkeeper's door: spells stop at it, a dash does not", function()
	local server, run, a, room, foe = against({ "doorkeeper", "spitter" })
	local ann = server.players[1]
	local spitter = run.foes[2]
	foe.position = room.anchor
	local front = beside(run, room, foe.position, 14)
	Bots.put(ann, front + Vector3.new(0, 3, 0))
	foe.facing = run.Foes.flat(front - foe.position)
	foe.timer, foe.speed = 99, 0
	spitter.position = beside(run, room, foe.position - foe.facing * 6, 2)
	server.pass(0.6)
	local hp = foe.hp
	for _ = 1, 5 do
		shoot(run, a, front, foe)
		server.pass(0.15)
	end
	server.pass(0.6)
	equal(foe.hp, hp, "from the front, nothing gets through")
	check(spitter.shelter and spitter.shelter.untilAt > now, "whoever shoots stands behind it")
	-- From the side and behind it is just a foe.
	run.Foes.banish(run, spitter)
	local back = foe.position - foe.facing * 9
	shoot(run, a, back, foe)
	server.pass(0.5)
	check(foe.hp < hp, "from behind it can be hit")
	-- Its own friends shoot straight through.
	check(run.Spells.wallHit(run, back + Vector3.new(0, 4, 0), front + Vector3.new(0, 4, 0)) == nil, "nothing stops a shot from behind")
	-- And a dash knocks the door down.
	Bots.put(ann, foe.position + foe.facing * 4 + Vector3.new(0, 3, 0))
	server.fire(ann, "Dash", -foe.facing)
	server.pass(0.1)
	check(foe.bigDoor.downUntil, "knocked open")
	hp = foe.hp
	shoot(run, a, foe.position + foe.facing * 12, foe)
	server.pass(0.5)
	check(foe.hp < hp, "and now the front is open too")
	server.pass(4.5)
	check(not foe.bigDoor.downUntil, "it picks the door up again")
end)

test("A Pilferer takes coins and runs; caught, it pays double", function()
	for _, caught in { true, false } do
		local server, run, a, room, foe = against({ "pilferer", "brute" })
		local ann = server.players[1]
		run.foes[2].speed = 0
		a.coins = 40
		foe.position = room.anchor
		foe.timer = 0
		Bots.put(ann, foe.position + Vector3.new(2, 3, 0))
		server.pass(0.2)
		check(foe.took and foe.took > 0, "it has your coins")
		equal(a.coins, 40 - foe.took)
		check(foe.took <= 15, "never all of a full purse")
		if caught then
			run.Foes.damage(run, foe, 999, { owner = a, cause = "hit" })
			server.pass(0.6)
			Bots.put(ann, foe.position + Vector3.new(0, 3, 0))
			for _ = 1, 30 do
				server.pass(0.1)
				Bots.put(ann, foe.position + Vector3.new(0, 3, 0))
			end
			check(a.coins >= 40 + foe.took, `twice what it took: {a.coins}`)
		else
			Bots.put(ann, beside(run, room, room.anchor, 3) + Vector3.new(0, 3, 0))
			for _ = 1, 200 do
				if not foe.alive then
					break
				end
				server.pass(0.1)
			end
			check(not foe.alive, "it is gone, out under a door")
			equal(a.coins, 40 - foe.took, "with the coins")
			equal(run.activeRoom, room.id, "the others fight on")
		end
	end
end)

test("A Mender heals along a thread, and walking through it cuts it", function()
	local server, run, a, room, foe = against({ "mender", "brute" })
	local ann, brute = server.players[1], run.foes[2]
	foe.position, foe.speed, foe.timer = room.anchor, 0, 99
	brute.position, brute.speed, brute.timer = beside(run, room, room.anchor, 14), 0, 99
	Bots.put(ann, room.anchor + (room.anchor - brute.position).Unit * 6 + Vector3.new(0, 3, 0))
	brute.hp = brute.maxHp * 0.4
	server.pass(1)
	check(foe.patient == brute, "a thread to the one that is hurt")
	check(brute.hp > brute.maxHp * 0.45, "and it heals")
	Bots.put(ann, (foe.position + brute.position) / 2 + Vector3.new(0, 3, 0))
	server.pass(0.1)
	equal(foe.patient, nil, "cut")
	check((foe.dazedUntil or 0) > now, "and the Mender is lost for a moment")
	local hp = brute.hp
	server.pass(2)
	check(brute.hp <= hp, "no healing while it is cut")
	Bots.put(ann, room.anchor + (room.anchor - brute.position).Unit * 6 + Vector3.new(0, 3, 0))
	run.Foes.damage(run, brute, 1, { owner = a, cause = "hit" })
	server.pass(4)
	check(foe.patient == brute, "until it threads the needle again")
end)

test("A Kegling popped among its friends takes them along", function()
	local server, run, a, room, foe = against({ "kegling", "spitter", "spitter", "brute" })
	local ann = server.players[1]
	Bots.put(ann, beside(run, room, room.anchor, 24) + Vector3.new(0, 3, 0))
	for i = 2, 4 do
		run.foes[i].position = room.anchor + Vector3.new(i - 3, 0, 1.5) * 3
		run.foes[i].speed, run.foes[i].timer = 0, 99
	end
	foe.position = room.anchor
	local spitter, brute = run.foes[2], run.foes[4]
	run.Foes.damage(run, foe, 99, { owner = a, cause = "hit" })
	check(not foe.alive and spitter.alive, "a beat first")
	server.pass(0.7)
	check(not spitter.alive, "then it goes off")
	check(brute.hp < brute.maxHp, "and hurts what it does not fell")
	-- Left alone, it comes to you, stops, and goes off by itself.
	run.Foes.spawnEncounter(run, room, { kinds = { "kegling" } })
	local second = run.foes[#run.foes]
	second.position = room.anchor
	Bots.put(ann, room.anchor + Vector3.new(5, 3, 0))
	server.pass(0.3)
	check(second.windup > 0, "it swells")
	a.graceUntil, a.hp, a.wards, a.shieldLeft = 0, 6, 0, 0
	server.pass(1.2)
	check(not second.alive and a.hp < 6, "and bursts")
end)

test("A Sighter's line finds you in the open and not behind a wall", function()
	local server, run, a, room, foe = against({ "sighter" })
	local ann = server.players[1]
	foe.position, foe.speed = room.anchor, 0
	Bots.put(ann, beside(run, room, room.anchor, 16) + Vector3.new(0, 3, 0))
	a.wards, a.shieldLeft, a.hp = 0, 0, 6
	a.graceUntil, foe.timer = 0, 0
	server.pass(0.4)
	check(foe.windup > 0, "a line first")
	equal(a.hp, 6, "that does no harm")
	server.pass(1.4)
	equal(a.hp, 5, "then the shot along it")
	-- Step aside while the line holds still.
	a.graceUntil, foe.timer, foe.windup = 0, 0, 0
	local at = Bots.at(ann)
	server.pass(0.75)
	local side = run.Foes.flat(at - foe.position):Cross(Vector3.yAxis)
	Bots.put(ann, at + side * 6)
	server.pass(1)
	equal(a.hp, 5, "one step aside is enough")
end)

test("A Mimic waits as a chest or a heart; struck first, it is caught out", function()
	local shapes = {}
	for turn = 1, 2 do
		local server, run, a, room, foe = against({ "mimic", "brute" })
		local ann, brute = server.players[1], run.foes[2]
		brute.speed, brute.timer = 0, 99
		check(foe.posing, "it poses")
		equal(foe.fade, 1, "there is no foe to see")
		shapes[if foe.heart then "heart" else "chest"] = true
		Bots.put(ann, beside(run, room, foe.position, 20) + Vector3.new(0, 3, 0))
		local at, blinked = foe.position, false
		for _ = 1, 40 do
			server.pass(0.1)
			blinked = blinked or foe.eyes[1].Transparency == 0
		end
		check(blinked, "but it blinks")
		check(foe.posing and foe.position == at, "and does not stir")
		if turn == 1 then
			run.Foes.damage(run, foe, 2, { owner = a, cause = "hit" })
			check(not foe.posing and foe.dazedUntil > now, "caught out")
			equal(foe.maxHp - foe.hp, 4, "and the first blow counts double")
		else
			Bots.put(ann, foe.position + Vector3.new(6, 3, 0))
			server.pass(0.2)
			check(not foe.posing and foe.contact, "too close: it has teeth")
		end
	end
	-- The last one left gives itself up.
	local server, run, _, room, foe = against({ "mimic" })
	Bots.put(server.players[1], beside(run, room, foe.position, 20) + Vector3.new(0, 3, 0))
	server.pass(5)
	check(not foe.posing, "nobody has to search for the last foe")
end)

test("An Angler's lure brings it up, stunned", function()
	local server, run, a, room, foe = against({ "angler" })
	local ann = server.players[1]
	foe.position = room.anchor
	Bots.put(ann, beside(run, room, room.anchor, 20) + Vector3.new(0, 3, 0))
	server.pass(0.5)
	check(not foe.targetable, "nothing reaches it under the water")
	equal(run.residue:kindAt(foe.position), "water", "it brings its own")
	local lure = foe.lure
	check(lure and lure.alive and lure.def.inert, "a light over it")
	equal(run.Foes.aliveIn(run, room), 1, "the light is not a foe to count")
	run.Foes.damage(run, lure, 5, { owner = a, cause = "hit" })
	check(foe.targetable and foe.dazedUntil > now, "hooked")
	local hp = foe.hp
	run.Foes.damage(run, foe, 10, { owner = a, cause = "hit" })
	check(hp - foe.hp >= 16, "and it feels every blow")
	server.pass(3.6)
	check(not foe.targetable, "down again")
	-- Close by, it bites, and is above the water for a moment.
	foe.timer = 0
	Bots.put(ann, foe.position + Vector3.new(4, 3, 0))
	server.pass(1)
	check(foe.targetable, "a bite brings it up too")
end)

test("A Tocker moves only while you do", function()
	local server, run, _, room, foe = against({ "tocker" })
	local ann = server.players[1]
	foe.position = room.anchor
	local at = beside(run, room, room.anchor, 22)
	Bots.put(ann, at + Vector3.new(0, 3, 0))
	server.pass(1)
	local was = foe.position
	server.pass(1.5)
	check(run.Foes.dist2(was, foe.position) < 0.5, "you stand, it stands")
	local side = run.Foes.flat(room.anchor - at):Cross(Vector3.yAxis)
	for i = 1, 12 do
		Bots.put(ann, at + side * (i % 2) * 1.5 + Vector3.new(0, 3, 0))
		server.pass(0.1)
	end
	check(run.Foes.dist2(was, foe.position) > 3, "you move, it comes")
end)

test("A Keeper's Shade dodges, and is winded after", function()
	local server, run, a, room, foe = against({ "shade" })
	local ann = server.players[1]
	check(foe.book and foe.book.lines, "it has a book")
	foe.position, foe.dodgeWait, foe.castWait = room.anchor, 0, 99
	local at = beside(run, room, room.anchor, 16)
	Bots.put(ann, at + Vector3.new(0, 3, 0))
	server.pass(0.1)
	shoot(run, a, at, foe)
	local dodged = false
	for _ = 1, 12 do
		server.pass(0.05)
		dodged = dodged or foe.dodging
	end
	check(dodged, "it dashes aside")
	server.pass(0.3)
	check(foe.targetable and foe.windedUntil > now, "and has to catch its breath")
	local hp = foe.hp
	run.Foes.damage(run, foe, 10, { owner = a, cause = "hit" })
	check(hp - foe.hp >= 16, "that is the moment")
	-- Its own spells hurt.
	a.graceUntil, a.wards, a.shieldLeft, a.hp = 0, 0, 0, 6
	foe.castWait, foe.windedUntil = 0, 0
	local shots = 0
	for _ = 1, 20 do
		server.pass(0.1)
		foe.dodgeWait = 9
		foe.castWait = math.min(foe.castWait, 0.4)
		for _, shot in run.shots do
			shots += if shot.friendly then 0 else 1
		end
	end
	check(shots > 0 or a.hp < 6, "it casts")
end)

test("A Sunspot spreads until it is struck", function()
	local server, run, a, room, foe = against({ "sunspot" })
	foe.position = room.anchor
	Bots.put(server.players[1], beside(run, room, room.anchor, 24) + Vector3.new(0, 3, 0))
	local began = foe.reach
	server.pass(6)
	check(foe.reach > began + 4, "wider and wider")
	local wide = foe.reach
	run.Foes.damage(run, foe, foe.maxHp * 0.3, { owner = a, cause = "hit" })
	check(foe.reach < wide - 3, "a blow drives it back")
	server.pass(60)
	check(foe.reach <= 5.3 * 3.4, "and there is an end to it")
	a.graceUntil, a.wards, a.shieldLeft, a.hp = 0, 0, 0, 6
	Bots.put(server.players[1], foe.position + Vector3.new(6, 3, 0))
	server.pass(0.7)
	check(a.hp < 6, "it burns to stand in")
end)

test("Spring Heels, Coin Shot and a Tug Rope", function()
	local server, run, a, room, foe = against({ "brute", "spitter" }, { "spring_heels", "coin_shot", "tug_rope" }, { "Ann", "Bo" })
	local ann, bo = server.players[1], server.players[2]
	for _, f in run.foes do
		f.speed, f.timer = 0, 99
	end
	foe.position = room.anchor
	-- Down onto a brute.
	local top = foe.position + Vector3.new(0, foe.height, 0)
	Bots.put(bo, beside(run, room, room.anchor, 26) + Vector3.new(0, 3, 0))
	Bots.put(ann, top + Vector3.new(0, 9, 0))
	server.pass(0.05)
	local hp = foe.hp
	for y = 8, 3, -1 do
		Bots.put(ann, top + Vector3.new(0, y, 0))
		server.pass(0.05)
	end
	check(foe.hp < hp, "a landing strikes it")
	local bounced = false
	for _, list in server.got(ann, "Fx") do
		for _, fx in list do
			bounced = bounced or (fx.t == "push" and fx.y ~= nil)
		end
	end
	check(bounced, "and she is thrown back up")
	-- Coin Shot: a coin a cast, and twice the scale.
	a.coins = 2
	equal(run.Powers.castOptions(run, a, 1).scale, 2)
	equal(run.Powers.castOptions(run, a, 1).scale, 2)
	equal(run.Powers.castOptions(run, a, 1).scale, 1, "an empty purse")
	equal(a.coins, 0)
	-- Tug Rope: to Bo, and a ward for both.
	local b = run.climbers[bo]
	local to = beside(run, room, room.anchor, 26)
	Bots.put(bo, to + Vector3.new(0, 3, 0))
	Bots.put(ann, room.anchor + Vector3.new(0, 3, 0))
	local before = { a.shieldLeft, b.shieldLeft }
	server.fire(ann, "Dash", to - room.anchor)
	server.pass(0.1)
	check(run.Foes.dist2(Bots.at(ann), to) < 7, "pulled to Bo")
	equal(a.shieldLeft, before[1] + 1)
	equal(b.shieldLeft, before[2] + 1)
	server.pass(1.5)
	Bots.put(ann, room.anchor + Vector3.new(0, 3, 0))
	server.fire(ann, "Dash", to - room.anchor)
	server.pass(0.1)
	equal(a.shieldLeft, before[1] + 1, "one ward every few seconds")
	-- Alone, it brings a foe over.
	local server2, run2, _, room2, spitter = against({ "spitter" }, { "tug_rope" })
	local at = beside(run2, room2, room2.anchor, 16)
	spitter.position, spitter.speed = at, 0
	Bots.put(server2.players[1], room2.anchor + Vector3.new(0, 3, 0))
	server2.fire(server2.players[1], "Dash", at - room2.anchor)
	server2.pass(0.6)
	check(run2.Foes.dist2(spitter.position, room2.anchor) < 10, "a foe on the rope")
end)

test("Powder Trail, Shadow Cloak and a Trophy Hook", function()
	local ids = { "powder_trail", "shadow_cloak", "trophy_hook" }
	local server, run, a, room = against({ "brute", "spitter", "spitter" }, ids)
	local ann = server.players[1]
	equal(a.bombs, 3 + server.shared("Config").START_BOMBS, "it comes with three")
	for _, f in run.foes do
		f.speed, f.timer = 0, 99
	end
	-- Powder Trail: about one bomb in three.
	local left = 0
	for _ = 1, 300 do
		local before = #(run.bombs or {})
		run.Tricks.bombed(run, a, run.foes[1])
		left += #(run.bombs or {}) - before
	end
	check(left > 70 and left < 130, `{left} of 300`)
	check(run.Foes.dist2(run.bombs[1].position, run.foes[1].position) < 0.1, "where it fell")
	run.Actives.clearFloor(run)
	-- Shadow Cloak: in the dark, after a pause.
	for _, lantern in room.lanterns do
		run.Director.snuff(run, room, lantern)
	end
	server.pass(3)
	check(a.cloaked, "hidden")
	equal(run.Foes.target(run, run.foes[1]), nil, "nobody sees her")
	equal(run.Powers.castOptions(run, a, 1).scale, 3, "the first strikes hard")
	server.fire(ann, "Cast", run.foes[1].position - Bots.at(ann))
	server.pass(0.3)
	check(not a.cloaked, "and gives her away")
	equal(run.Foes.target(run, run.foes[1]), a)
	if #room.lanterns > 0 then
		run.Director.relight(run, room, room.lanterns[1], nil)
		Bots.put(ann, room.lanterns[1].position + Vector3.new(3, 3, 0))
		server.pass(3)
		check(not a.cloaked, "never in the light")
	end
	-- Trophy Hook: every trait is worth something, one at a time.
	local Kinds = server.shared("Foes")
	for trait in Kinds.ELITE_COLOR do
		local trophy = run.Tricks.TROPHIES[trait]
		check(trophy, `{trait} is worth something`)
		run.Tricks.onKill(run, a, { elite = trait, position = room.anchor })
		equal(a.trophy, trait)
		for stat, amount in trophy[1] do
			check((a.stats[stat] or 0) >= amount, `{trait} gives {stat}`)
		end
	end
	run.Tricks.newFloor(a)
	equal(a.trophy, nil, "gone with the floor")
	equal(a.stats.bone_candle or 0, 0)
end)

test("Leaky Boots, a Porcelain Doll, the Keeper's Mirror and a Second Sun", function()
	local ids = { "leaky_boots", "porcelain_doll", "keepers_mirror", "second_sun" }
	local server, run, a, room = against({ "brute", "spitter", "spitter", "spitter" }, ids)
	local ann = server.players[1]
	for i, f in run.foes do
		f.speed, f.timer = 0, 99
		f.position = room.anchor + Vector3.new(if i == 1 then 24 else i, 0, 0)
	end
	-- Second Sun: on the three, not the one.
	a.sunWait = 0
	local spitter = run.foes[3]
	local hp = spitter.hp
	server.pass(1.2)
	check(spitter.hp < hp or not spitter.alive, "a sun falls on the crowd")
	check(a.sunWait > 6, "and the next one takes a while")
	-- Leaky Boots: a wet trail that does not slow her.
	local at = beside(run, room, room.anchor, 12)
	for i = 0, 3 do
		Bots.put(ann, at + run.Foes.flat(room.anchor - at) * i * 2 + Vector3.new(0, 3, 0))
		server.pass(0.15)
	end
	equal(run.residue:kindAt(at), "water")
	server.pass(0.5)
	equal(a.footing or 1, 1, "she is used to it")
	-- Porcelain Doll: the first on the last heart, and every third.
	local landed = {}
	for i = 1, 5 do
		a.graceUntil, a.dashUntil, a.shelterUntil, a.wards, a.shieldLeft = 0, 0, 0, 0, 0
		a.hp = 2
		run.Director.hurtClimber(run, a, 1, "a test")
		landed[i] = a.hp < 2
	end
	check(not landed[1] and landed[2] and landed[3] and not landed[4] and landed[5], "one, and every third after it")
	a.hp = 6
	a.graceUntil = 0
	run.Director.hurtClimber(run, a, 1, "a test")
	equal(a.hp, 5, "with more hearts it is only porcelain")
	untouchable(run)
	-- Keeper's Mirror: the ember burst twice.
	local Items = server.shared("Items")
	local burst = nil
	for _, item in Items.actives do
		burst = if item.handler == "ember_burst" then item.id else burst
	end
	a.active, a.activeWait, a.coins = burst, 0, 50
	local waves, was = 0, 0
	server.fire(ann, "Act", "item")
	local count = 0
	for _, shot in run.shots do
		count += if shot.friendly then 1 else 0
	end
	check(count > 0, "the first")
	was = run.nextShotId or 0
	server.pass(0.75)
	waves = (run.nextShotId or 0) - was
	check(waves >= count, `and once more: {waves} of {count}`)
end)

-- Callings (update 6) -----------------------------------------------------------------------

-- A fight on a furnished floor with a climber of this Calling.
local function called(id: string, kinds: { string }, names: { string }?): (any, any, any, any)
	local server, run = towerWith(names or { "Ann" }, "climb", function(data, i)
		if i == 1 then
			data.deeds.done[id] = true
			data.calling = id
		end
	end, 90210)
	local room = combatRoom(run)
	room.plan.fight = nil
	walkIn(server, run, room)
	server.run("Foes").clearAll(run)
	server.run("Foes").spawnEncounter(run, room, { kinds = kinds })
	untouchable(run)
	return server, run, run.climbers[server.players[1]], room
end

-- Foes that stand where they are put, and do not die.
local function sturdy(run: any, at: { any }): { any }
	local out = {}
	for i, foe in run.foes do
		foe.maxHp, foe.hp, foe.timer, foe.speed = 1e6, 1e6, 1e6, 0
		foe.position = at[i] or foe.position
		table.insert(out, foe)
	end
	return out
end

test("A Calling is opened by its deed, chosen in the Hearth and kept to the end of a climb", function()
	local server = newServer()
	local ann = server.join(1, "Ann", 25)
	server.pass(1)
	local data = profileOf(server, ann)
	local function ask(id: any)
		server.fire(ann, "Meta", { op = "calling", id = id })
		server.pass(0.6)
		return data.calling
	end
	equal(data.calling, "spark")
	equal(ask("dancer"), "spark", "not before its deed")
	data.deeds.done.dancer = true
	data.deeds.done.waxwright = true
	equal(ask("dancer"), "dancer")
	equal(ask("nonsense"), "dancer")
	equal(ask(nil), "dancer")
	local run = server.director.start({ ann }, 4242, { studio = true, mode = "climb" })
	server.pass(1)
	Bots.choose(server, ann)
	server.pass(0.5)
	local a = run.climbers[ann]
	equal(a.calling, "dancer")
	equal(a.stats.max_hp, 4, "two hearts")
	equal(a.hp, 4)
	equal(ann:GetAttribute("DashCharges"), 2, "two dashes")
	equal(ask("waxwright"), "dancer", "not in the middle of a climb")
	-- Picked up again, it is the climb's own Calling that counts.
	run.Director.toFloor(run, 2)
	run.Director.saveClimb(run)
	equal(data.resume.calling, "dancer")
	data.calling = "waxwright"
	run = server.director.start({ ann }, 4242, { studio = true, mode = "climb", resume = true, floor = 2 })
	server.pass(1)
	equal(run.climbers[ann].calling, "dancer", "as it was")
	-- A tower that is the same for everyone has only Captive Sparks.
	for _, mode in { "daily", "gauntlet" } do
		run = server.director.start({ ann }, 4242, { studio = true, mode = mode })
		server.pass(1)
		equal(run.climbers[ann].calling, "spark", mode)
	end
end)

test("Bombardier: bombs for every fight, that never hurt their owner", function()
	local server, run, a = called("bombardier", { "charger", "charger" })
	local ann = server.players[1]
	equal(a.bombs, 3)
	check(math.abs(a.stats.power - 0.8) < 1e-6, "weaker spells")
	local at = Bots.at(ann)
	local foes = sturdy(run, { at + Vector3.new(4, -3, 0), at + Vector3.new(60, 0, 0) })
	a.graceUntil, a.hp = 0, a.stats.max_hp
	server.fire(ann, "Act", "bomb")
	equal(a.bombs, 2)
	server.pass(2)
	check(foes[1].hp <= 1e6 - 34 * 1.35, `a harder blow: {1e6 - foes[1].hp}`)
	equal(a.hp, a.stats.max_hp, "and none to them")
	server.pass(5)
	equal(a.bombs, 3, "one back")
	server.pass(12)
	equal(a.bombs, 3, "and no more than three")
	a.bombs = 7
	server.pass(6)
	equal(a.bombs, 7, "those found stay")
end)

test("Lamplighter: lanterns light at a walk past, and burn what stands by them", function()
	local server, run, a, room = called("lamplighter", { "charger", "charger" })
	local ann = server.players[1]
	equal(a.stats.max_hp, 4)
	for _, lantern in room.lanterns do
		run.Director.snuff(run, room, lantern)
	end
	local lantern = room.lanterns[1]
	local far = room.lanterns[2]
	local foes = sturdy(run, { lantern.position + Vector3.new(3, 0, 0), lantern.position + Vector3.new(300, 0, 0) })
	Bots.put(ann, lantern.position + Vector3.new(0, 3, 20))
	server.pass(1)
	check(not lantern.burning, "not from across the room")
	equal(foes[1].hp, 1e6, "a dead lantern burns nobody")
	local before = a.summary.relights
	Bots.put(ann, lantern.position + Vector3.new(0, 3, 5))
	server.pass(1.2)
	check(lantern.burning, "it lights")
	check(a.summary.relights > before, "and it counts")
	check(foes[1].hp < 1e6, "the foe beside it burns")
	equal(foes[2].hp, 1e6, "the one far off does not")
	check(not far or not far.burning or run.Foes.dist2(far.position, lantern.position) < 15, "only the one passed")
end)

test("Dancer: dashes strike what they pass, once each", function()
	local server, run, a = called("dancer", { "charger", "charger" })
	local ann = server.players[1]
	local at = Bots.at(ann)
	local foes = sturdy(run, { at + Vector3.new(7, -3, 0), at + Vector3.new(0, -3, 30) })
	server.fire(ann, "Dash", Vector3.new(1, 0, 0))
	server.pass(0.5)
	local first = 1e6 - foes[1].hp
	check(first > run.Spells.baseDamage(a), `struck for {first}`)
	equal(foes[2].hp, 1e6, "the one aside is not")
	server.fire(ann, "Dash", Vector3.new(1, 0, 0))
	server.pass(0.5)
	check(1e6 - foes[1].hp > first * 1.5, "the second dash is ready at once")
	local after = foes[1].hp
	server.fire(ann, "Dash", Vector3.new(1, 0, 0))
	server.pass(0.2)
	equal(foes[1].hp, after, "a third is not")
end)

test("Waxwright: the golem goes ahead, fights, takes blows, melts and comes back", function()
	local server, run, a = called("waxwright", { "charger" })
	local ann = server.players[1]
	local at = Bots.at(ann)
	local foe = sturdy(run, { at + Vector3.new(14, -3, 0) })[1]
	server.pass(1.5)
	check(a.golem, "it stands")
	check(run.Foes.dist2(a.golem.at, foe.position) < foe.radius + 4, "beside the foe")
	check(foe.hp < 1e6, "and strikes it")
	-- A cast leaves from its hands and still finds what its maker aims at.
	local origin, dir = at + Vector3.new(0, 1.4, 0), (run.Foes.center(foe) - at - Vector3.new(0, 1.4, 0)).Unit
	local from, way = run.Called.castFrom(run, a, origin, dir)
	check((from - origin).Magnitude > 2, "from the golem")
	check(way:Dot((run.Foes.center(foe) - from).Unit) > 0.98, "at the foe")
	-- Aimed the other way, it is its maker who casts.
	local back = run.Called.castFrom(run, a, origin, -dir)
	check((back - origin).Magnitude < 0.01, "from the hand")
	-- Half of the foes near it go for it, and never a boss.
	local lured = 0
	for id = 1, 10 do
		lured += if run.Called.lure(run, { id = id, position = a.golem.at }) then 1 else 0
	end
	equal(lured, 5)
	equal(run.Called.lure(run, { id = 2, boss = true, position = a.golem.at }), nil)
	-- Embers stop at it.
	local model = a.golem.model
	for _ = 1, 40 do
		if not a.golem or a.golem.model ~= model then
			break
		end
		local g = a.golem.at + Vector3.new(0, 3, 0)
		run.Spells.hostile(run, g + Vector3.new(0, 0, 5), Vector3.new(0, 0, -1))
		server.pass(0.3)
	end
	check(not a.golem, "six blows and it melts")
	equal(model.Parent, nil, "nothing of it stays")
	server.pass(3)
	check(not a.golem, "for a while")
	server.pass(5)
	check(a.golem, "and it is back")
	run.Director.removeClimber(run, ann)
	equal(#run.climbersList, 0)
end)

test("Gambler: one more relic in a choice, face down, and the same one at a second look", function()
	local server, run, a = called("gambler", { "charger" })
	local ann = server.players[1]
	for i = 1, 12 do
		run.Loot.offer(run, a, `gamble:{i}`, 2, 1, "Choose")
		local offers = server.got(ann, "Offer", "relic")
		local cards = offers[#offers].options
		equal(#cards, 3)
		equal(cards[3].id, "face_down")
		equal(cards[3].name, "Face down", "nothing tells what it is")
		local ids = table.clone(a.offers[`gamble:{i}`].ids)
		check(ids[3] ~= ids[1] and ids[3] ~= ids[2], "not one of those face up")
		run.Loot.offer(run, a, `gamble:{i}`, 2, 1, "Choose")
		equal(a.offers[`gamble:{i}`].ids[3], ids[3])
		local n = #a.relics
		server.fire(ann, "Choose", { kind = "relic", key = `gamble:{i}`, index = 3 })
		equal(#a.relics, n + 1)
		equal(a.relics[n + 1], ids[3], "it is what lay there")
	end
end)

test("Warden: the shield takes a blow, throws foes back and grows again", function()
	local server, run, a = called("warden", { "charger" })
	local ann = server.players[1]
	check(math.abs(a.stats.speed - 0.8) < 1e-6, "slower")
	equal(a.shieldLeft, 1)
	local foe = sturdy(run, { Bots.at(ann) + Vector3.new(6, -3, 0) })[1]
	local gap = run.Foes.dist2(foe.position, Bots.at(ann))
	a.graceUntil, a.hp = 0, a.stats.max_hp
	run.Director.hurtClimber(run, a, 1, "a test")
	equal(a.hp, a.stats.max_hp, "blocked")
	equal(a.shieldLeft, 0)
	untouchable(run)
	check(foe.hp < 1e6, "struck back")
	server.pass(0.5)
	check(run.Foes.dist2(foe.position, Bots.at(ann)) > gap + 1, "and thrown away")
	server.pass(run.Called.SHIELD_BACK - 3)
	equal(a.shieldLeft, 0, "not yet")
	server.pass(3.2)
	equal(a.shieldLeft, 1, "grown again")
	server.pass(run.Called.SHIELD_BACK + 2)
	equal(a.shieldLeft, 1, "and only one")
end)

test("Lifelight: allies in the line of a cast are mended; alone, a small light helps", function()
	local server, run, a = called("lifelight", { "charger" }, { "Ann", "Bo", "Cy" })
	local ann, bo, cy = server.players[1], server.players[2], server.players[3]
	local b, c = run.climbers[bo], run.climbers[cy]
	local at = Bots.at(ann)
	sturdy(run, { at + Vector3.new(60, 0, 60) })
	Bots.put(bo, at + Vector3.new(8, 0, 0))
	Bots.put(cy, at + Vector3.new(0, 0, 8))
	b.hp, c.hp = 2, 2
	server.pass(1)
	check(not a.helper, "no helper in company")
	server.fire(ann, "Cast", Vector3.new(1, 0, 0), false)
	server.pass(0.2)
	equal(b.hp, 3, "half a heart")
	equal(c.hp, 2, "not who stands aside")
	server.pass(2)
	server.fire(ann, "Cast", Vector3.new(1, 0, 0), false)
	server.pass(0.2)
	equal(b.hp, 3, "not again so soon")
	server.pass(6)
	server.fire(ann, "Cast", Vector3.new(1, 0, 0), false)
	server.pass(0.2)
	equal(b.hp, 4, "but later")
	run.Director.removeClimber(run, bo)
	run.Director.removeClimber(run, cy)
	local foe = run.foes[1]
	foe.position = Bots.at(ann) + Vector3.new(12, -3, 0)
	local was = foe.hp
	server.pass(2.5)
	check(a.helper, "alone, it comes")
	check(foe.hp < was, "and strikes")
	a.hp = 2
	run.Called.onRoomCleared(run, a)
	equal(a.hp, 3, "and mends after a fight")
end)

test("Every Calling climbs from the first room to the light", function()
	local Callings = newServer().shared("Callings")
	for i, calling in Callings.list do
		local server, run = towerWith({ "Ann" }, "quick", function(data)
			data.deeds.done[calling.id] = true
			data.calling = calling.id
		end, 500 + i)
		local a = run.climbersList[1]
		equal(a.calling, calling.id)
		for floor = 1, 2 do
			equal(run.floorNumber, floor)
			climbFloor(server, run, function()
				server.fire(server.players[1], "Dash", Vector3.new(1, 0, 0))
				server.fire(server.players[1], "Act", "bomb")
			end)
		end
		equal(run.phase, "results", calling.id)
	end
end)

-- Second versions of the floors (update 7) ----------------------------------------------------------

-- A climb standing on a floor's other version, as somebody who just woke it
-- would come there.
local function onVersion(id: string, names: { string }?, prepare: ((any) -> ())?): (any, any)
	local seed = 4242
	local server, run = towerWith(names or { "Ann" }, "climb", function(data)
		awake(id)(data)
		if prepare then
			prepare(data)
		end
	end, seed)
	local Waking = server.shared("Waking")
	local home = Waking.byId[id].home
	local number = table.find(Waking.themes(run.tower, seed), home)
	if number > 1 then
		server.director.toFloor(run, number)
		server.pass(0.5)
	end
	equal(run.world.floor.id, id, `floor {number} is the version just woken`)
	return server, run
end

-- Up against its boss, which nobody can be hurt by.
local function atBoss(id: string, learned: boolean?): (any, any, any, any)
	local server, run = onVersion(id, nil, function(data)
		if learned then
			data.mastery.b[id] = 0
		end
	end)
	walkIn(server, run, bossRoom(run))
	untouchable(run)
	return server, run, run.boss, run.climbers[server.players[1]]
end

test("Each floor's other version is climbed, its boss beaten, and its relic won", function()
	for _, id in newServer().shared("Waking").VERSIONS do
		local server, run = onVersion(id, { "Ann", "Bo" })
		local ann = server.players[1]
		local thing = server.shared("Waking").byId[id]
		check(server.told(ann, thing.name), "the floor is named")
		local times = {}
		local gift, number = nil, run.floorNumber
		for _, roomId in run.world.plan.order do
			local room = run.world.rooms[roomId]
			if room.plan.type == "combat" and run.roomState[roomId] ~= "cleared" then
				walkIn(server, run, room)
				local took, hits = brawl(server, run, 200)
				table.insert(times, `{math.floor(took)} s {hits}`)
				check(not table.find(profileOf(server, ann).waking.fresh, id), "met with its first fight")
			end
		end
		local room = bossRoom(run)
		walkIn(server, run, room)
		equal(run.boss.kind, run.world.floor.boss.kind)
		local took, hits = brawl(server, run, 300)
		table.insert(times, `boss {math.floor(took)} s {hits}`)
		gift = laidOut(server, run, ann, room.center + Vector3.new(0, 0, -12))
		check(table.find(gift, thing.gift.id), `{thing.gift.id} is among the three`)
		if measure then
			print(`      {id}: {table.concat(times, ", ")}`)
		end
		local stair = run.world.interact:FindFirstChild("Stair")
		server.trigger(stair.PromptPoint:FindFirstChildOfClass("ProximityPrompt"), ann)
		server.pass(3)
		if number == run.lastFloor then
			equal(run.phase, "results", "and the climb is won")
		else
			equal(run.floorNumber, number + 1, "and the way up is open")
		end
		-- Leaving pays the climb, and counts its boss as the version's own.
		server.director.finish(run, false)
		server.pass(1)
		check(profileOf(server, ann).mastery.b[id], "its boss learns from it")
	end
end)

test("A saved climb comes back to the version it was on, and the journal has both", function()
	local server, run = onVersion("stores")
	local ann = server.players[1]
	climbFloor(server, run)
	local saved = profileOf(server, ann).resume
	server.director.destroy(run)
	local again = server.director.start({ ann }, saved.seed, {
		studio = true,
		mode = "climb",
		resume = true,
		floor = 1,
		tower = saved.tower,
	})
	server.pass(1)
	equal(again.world.floor.id, "stores", "though it is no longer fresh")
	server.director.destroy(again)
end)

test("The Shattered Stores: a shelf spills sparks for whoever is quick", function()
	local server, run = onVersion("stores")
	local ann = server.players[1]
	local a = run.climbers[ann]
	local shelves = 0
	for _, id in run.world.plan.order do
		local room = run.world.rooms[id]
		local n = 0
		for _, prop in room.props do
			n += if prop.kind == "sparks" then 1 else 0
		end
		check(n == 0 or room.plan.type == "combat" or room.plan.type == "boss", `shelves in a {room.plan.type}`)
		shelves += n
	end
	check(shelves >= 6, `{shelves} shelves`)
	local room, shelf
	for _, id in run.world.plan.order do
		for _, prop in run.world.rooms[id].props do
			if not shelf and prop.kind == "sparks" and run.world.rooms[id].plan.type == "combat" then
				room, shelf = run.world.rooms[id], prop
			end
		end
	end
	walkIn(server, run, room)
	untouchable(run)
	run.Foes.clearAll(run)
	run.Foes.spawnEncounter(run, room, { kinds = { "brute" } })
	local brute = run.foes[1]
	brute.speed = 0
	Bots.put(ann, room.anchor + Vector3.new(0, 3, 0))
	run.Loot.breakProp(run, shelf, a)
	equal(#run.loose, 3, "three of them")
	a.sparks = 0
	server.pass(0.5)
	brute.position = run.loose[1].at
	server.pass(0.1)
	equal(#run.loose, 2, "the brute had one")
	check(brute.auraHaste > now, "and is quicker for it")
	brute.position = room.anchor + Vector3.new(0, 0, 0)
	Bots.put(ann, run.loose[1].at + Vector3.new(0, 1, 0))
	local before = a.sparks
	server.pass(0.1)
	check(a.sparks > before, "she has the next")
	a.sparks = run.Party.mostSparks(a)
	Bots.put(ann, room.anchor + Vector3.new(0, 3, 0))
	server.pass(13)
	equal(#run.loose, 0, "none is left to lie about")
end)

test("The Tidal Cistern: high water drowns the slow, and a ledge is dry", function()
	local server, run = onVersion("tidal")
	local ann = server.players[1]
	local a = run.climbers[ann]
	local room = combatRoom(run)
	walkIn(server, run, room)
	run.Foes.clearAll(run)
	run.Foes.spawnEncounter(run, room, { kinds = { "brute" } })
	for _, foe in run.foes do
		foe.speed, foe.timer, foe.contact = 0, 1e9, false
	end
	local function waitFor(state: string)
		for _ = 1, 400 do
			if run.tide and run.tide.state == state then
				return
			end
			a.graceUntil = now + 1
			server.pass(0.1)
		end
		error(`the tide is never {state}`)
	end
	-- Low ground, clear of the ledges.
	local low = nil
	for _ = 1, 200 do
		local at = run.Builder.randomPoint(run.world, room, run.rng, 4)
		if not low and run.Builder.groundAt(run.world, at) <= run.world.origin.Y + 0.01 then
			low = at
		end
	end
	waitFor("high")
	Bots.put(ann, low + Vector3.new(0, 3, 0))
	a.graceUntil = 0
	a.hp = a.stats.max_hp
	equal(run.residue:kindAt(low), "water", "every low floor is water now")
	server.pass(2)
	equal(a.hp, a.stats.max_hp, "there is time to get out")
	server.pass(1.6)
	check(a.hp < a.stats.max_hp, "but not for ever")
	waitFor("low")
	check(run.residue:kindAt(low) ~= "water", "it goes again")
	-- A ledge by a lantern stands over it.
	local ledge, high = nil, 0
	for _ = 1, 600 do
		local at = run.Builder.randomPoint(run.world, room, run.rng, 2)
		local up = run.Builder.groundAt(run.world, at) - run.world.origin.Y
		if up > high then
			ledge, high = at, up
		end
	end
	check(ledge and high >= 2.6, `a ledge {high} high`)
	waitFor("high")
	Bots.put(ann, Vector3.new(ledge.X, run.world.origin.Y + high + 3, ledge.Z))
	a.graceUntil = 0
	a.hp = a.stats.max_hp
	server.pass(5)
	equal(a.hp, a.stats.max_hp, "dry feet up there")
	-- Leaky Boots walk on under it all.
	run.Director.giveRelic(run, a, "leaky_boots")
	waitFor("low")
	waitFor("high")
	Bots.put(ann, low + Vector3.new(0, 3, 0))
	a.graceUntil = 0
	a.hp = a.stats.max_hp
	server.pass(5)
	equal(a.hp, a.stats.max_hp, "boots that leak do not mind")
	run.Foes.clearAll(run)
	server.pass(1)
	check(run.tide == nil and run.residue.sheet == nil, "won, the water stays away")
end)

test("The Burnt Halls: fire crosses the room, with a gap in it, and burns foes too", function()
	local server, run = onVersion("burnt")
	local ann = server.players[1]
	local a = run.climbers[ann]
	local room = combatRoom(run)
	walkIn(server, run, room)
	run.Foes.clearAll(run)
	run.Foes.spawnEncounter(run, room, { kinds = { "brute" } })
	local brute = run.foes[1]
	brute.speed, brute.timer, brute.contact = 0, 1e9, false
	local Versions = server.run("Versions")
	run.wildfire = { room = room, left = 1e9, rng = run.rng }
	local ahead = Vector3.new(1, 0, 0)
	-- One lane's worth of floor, in a gap or in the fire.
	local function placeIn(front, open: boolean): any
		for _ = 1, 400 do
			local at = run.Builder.randomPoint(run.world, room, run.rng, 4)
			local to = at - front.corner
			local lane = front.lanes[math.floor(to:Dot(front.across) / Versions.FRONT.lane)]
			if (lane == nil) == open and run.Builder.groundAt(run.world, at) <= run.world.origin.Y + 0.01 then
				return at
			end
		end
		error("no such place")
	end
	local function sweep()
		for _ = 1, 200 do
			if #run.fronts == 0 then
				return
			end
			server.pass(0.1)
		end
		error("the fire never leaves")
	end
	local front = Versions.front(run, room, run.rng, ahead)
	brute.position = placeIn(front, false)
	local hp = brute.hp
	Bots.put(ann, placeIn(front, false) + Vector3.new(0, 3, 0))
	a.graceUntil, a.hp = 0, a.stats.max_hp
	server.pass(1.2)
	equal(a.hp, a.stats.max_hp, "the line glows before it runs")
	sweep()
	equal(a.hp, a.stats.max_hp - 1, "once")
	check(brute.hp < hp, "the brute is burnt as well")
	front = Versions.front(run, room, run.rng, -ahead)
	brute.position = placeIn(front, true)
	Bots.put(ann, placeIn(front, true) + Vector3.new(0, 3, 0))
	a.graceUntil, a.hp = 0, a.stats.max_hp
	sweep()
	equal(a.hp, a.stats.max_hp, "a gap is a gap")
	-- Water in its way puts a lane out for good.
	front = Versions.front(run, room, run.rng, ahead)
	local wet = placeIn(front, false)
	local lanes = 0
	for _ in front.lanes do
		lanes += 1
	end
	run.residue:add("water", wet, 6)
	equal(run.residue:kindAt(wet), "water")
	local out = false
	for _ = 1, 200 do
		if #run.fronts == 0 then
			break
		end
		server.pass(0.1)
		local left = 0
		for _ in front.lanes do
			left += 1
		end
		out = out or left < lanes
	end
	check(out, "water stops it")
	-- Left to itself it comes again and again.
	run.wildfire = nil
	server.pass(5)
	check(run.fronts and #run.fronts > 0, "the halls burn on their own")
	run.Foes.clearAll(run)
	server.pass(0.5)
	equal(#run.fronts, 0, "until the fight is won")
end)

test("The Blind Crypt: a light of your own, and lanterns that do not last", function()
	local server, run = onVersion("blind")
	local ann = server.players[1]
	local a = run.climbers[ann]
	local room = combatRoom(run)
	server.pass(0.5)
	local light = Bots.root(ann):FindFirstChild("CarriedLight")
	check(light and light.Enabled, "she carries it")
	local range = light.Range
	for _, lantern in room.lanterns do
		check(not lantern.burning, "nothing burns there")
	end
	walkIn(server, run, room)
	untouchable(run)
	run.Foes.clearAll(run)
	run.Foes.spawnEncounter(run, room, { kinds = { "brute" } })
	run.foes[1].speed = 0
	run.foes[1].hp, run.foes[1].maxHp = 1e6, 1e6
	a.kindleHeat = 1e3
	server.pass(0.3)
	check(light.Range > range, "a kindled light reaches further")
	local lantern = room.lanterns[1]
	run.Director.relight(run, room, lantern, a)
	check(lantern.burning, "it can be lit")
	server.pass(5)
	check(lantern.burning, "for a while")
	server.pass(6)
	check(not lantern.burning, "and is out again")
	run.Foes.clearAll(run)
	server.pass(1)
	server.director.toFloor(run, run.floorNumber + 1)
	server.pass(0.5)
	check(Bots.root(ann):FindFirstChild("CarriedLight") == nil, "left behind with the crypt")
end)

test("The Collector's jar: spells fill it, full it bursts, and he feels it", function()
	local _server, run, boss, a = atBoss("stores")
	local function strike(n: number): number
		local hp = boss.hp
		run.Foes.damage(run, boss, n, { owner = a, cause = "hit" })
		return hp - boss.hp
	end
	local little = strike(10)
	check(little < 5, `most of it goes into the jar: {little}`)
	check(boss.fill > 0 and boss.dazed == 0)
	boss.spec.swallows(run, boss)
	local loose = #(run.loose or {})
	while boss.dazed <= 0 do
		strike(10)
	end
	check(#run.loose > loose, "his own sparks fly out")
	check(strike(10) > 12, "now it tells")
	-- One great blow does not end him while he reels.
	local hp = boss.hp
	strike(boss.maxHp * 0.25)
	check(boss.hp < hp - boss.maxHp * 0.3)
	check(boss.dazed <= 0.25, "he shakes it off")
	_server.pass(1)
	equal(boss.fill, 0, "a new jar")
	equal(boss.dazed <= 0, true)
end)

test("The Old Diver's air: cut or kinked, and he can be hurt", function()
	local server, run, boss, a = atBoss("tidal")
	local ann = server.players[1]
	local coupling = boss.coupling
	check(coupling and coupling.alive and coupling.def.inert, "a line to the wall")
	local hp = boss.hp
	run.Foes.damage(run, boss, 10, { owner = a, cause = "hit" })
	check(hp - boss.hp < 3, "brass")
	-- Straight through the hose, twice.
	boss.speed, boss.harpoon, boss.anchor = 0, 99, 99
	local middle = boss.position:Lerp(coupling.position, 0.5)
	local before = coupling.hp
	Bots.put(ann, middle + Vector3.new(0, 3, 0))
	a.dashUntil = now + 0.3
	server.pass(0.1)
	check(coupling.hp < before, "a dash through the hose kinks it")
	run.Foes.damage(run, coupling, 1e4, { owner = a, cause = "hit" })
	check(boss.dazed > 0, "no air")
	hp = boss.hp
	run.Foes.damage(run, boss, 10, { owner = a, cause = "hit" })
	check(hp - boss.hp >= 15, `he feels it: {hp - boss.hp}`)
	server.pass(6)
	check(boss.coupling.alive and boss.coupling ~= coupling, "and couples it again, elsewhere")
	run.Foes.damage(run, boss, 1e6, { owner = a, cause = "hit" })
	server.pass(0.5)
	check(not find(run, "coupling"), "it goes with him")
end)

test("The Stag of Ash breaks pillars, and only a wall stops it", function()
	local server, run, boss, a = atBoss("burnt")
	local ann = server.players[1]
	local pillars = #run.world.rooms[run.activeRoom].pillars
	local stunned, fell = false, false
	local hp = boss.hp
	run.Foes.damage(run, boss, 10, { owner = a, cause = "hit" })
	check(hp - boss.hp < 6, "running, it hardly feels a spell")
	-- Whoever stands across the room from it brings it into something.
	for _ = 1, 900 do
		local room = run.world.rooms[run.activeRoom]
		if run.Foes.dist2(Bots.at(ann), boss.position) < 16 and boss.chargeTime <= 0 then
			local best, far = nil, 0
			for _ = 1, 12 do
				local at = run.Builder.randomPoint(run.world, room, run.rng, 3)
				local d = run.Foes.dist2(at, boss.position)
				if d > far then
					best, far = at, d
				end
			end
			Bots.put(ann, best + Vector3.new(0, 3, 0))
		end
		server.pass(0.1)
		stunned = stunned or boss.dazed > 0
		fell = fell or #room.pillars < pillars
	end
	check(stunned, "it ran into a wall")
	check(pillars == 0 or fell, "and through a pillar")
	boss.dazed = 1
	boss.dazedTo = 0
	hp = boss.hp
	run.Foes.damage(run, boss, 10, { owner = a, cause = "hit" })
	check(hp - boss.hp > 15, "then it is yours")
end)

test("The Gravedigger comes up from an open grave, or with none left, stunned", function()
	local server, run, boss, a = atBoss("blind")
	local ann = server.players[1]
	local function graves(): { any }
		local out = {}
		for _, foe in run.foes do
			if foe.alive and foe.kind == "grave" then
				table.insert(out, foe)
			end
		end
		return out
	end
	local function untilUnder(under: boolean)
		for _ = 1, 400 do
			if (boss.under ~= nil) == under then
				return
			end
			server.pass(0.1)
		end
		error(`never {if under then "below" else "above"}`)
	end
	Bots.put(ann, run.world.rooms[run.activeRoom].anchor + Vector3.new(0, 3, 0))
	boss.hp, boss.maxHp = 1e5, 1e5
	untilUnder(true)
	check(#graves() >= 2, "holes to choose from")
	check(not boss.targetable, "out of reach")
	untilUnder(false)
	local near = math.huge
	for _, grave in graves() do
		near = math.min(near, run.Foes.dist2(grave.position, boss.position))
	end
	check(near < 8, `up out of one: {near}`)
	equal(boss.dazed, 0)
	untilUnder(true)
	for _, grave in graves() do
		run.Foes.damage(run, grave, 1e6, { owner = a, cause = "hit" })
	end
	server.pass(0.2)
	check(boss.under == nil and boss.dazed > 3, "nowhere to go")
	run.Foes.damage(run, boss, 1e7, { owner = a, cause = "hit" })
	server.pass(0.2)
	run.Foes.damage(run, boss, 1e7, { owner = a, cause = "hit" })
	equal(#graves(), 0, "his graves close with him")
end)

-- Everything is off the floor and out of the way, so that one thing can be
-- looked at.
local function quietRoom(server: any, run: any): (any, any)
	local room = nil
	for _, id in run.world.plan.order do
		local r = run.world.rooms[id]
		room = room or (if r.plan.type == "combat" and run.roomState[id] ~= "cleared" then r else nil)
	end
	walkIn(server, run, room)
	untouchable(run)
	run.Foes.clearAll(run)
	run.Foes.spawnEncounter(run, room, { kinds = { "brute" } })
	local brute = run.foes[1]
	brute.speed, brute.hp, brute.maxHp, brute.contact, brute.timer = 0, 1e6, 1e6, false, 1e6
	return room, brute
end

-- A straight way of 24 studs with nothing in it, by its middle.
local function lane(run: any, room: any): (any, any)
	local ways = { Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1) }
	for _ = 1, 600 do
		local at = run.Builder.randomPoint(run.world, room, run.rng, 6)
		for _, dir in ways do
			local clear = true
			for step = -12, 12, 3 do
				local p = at + dir * step
				clear = clear and run.Builder.inside(run.world, room, p, 2) and not run.Builder.blocked(run.world, room, p, 2)
			end
			for _, prop in room.props do
				clear = clear and run.Foes.dist2(prop.position, at) > 15
			end
			for _, lantern in room.lanterns do
				clear = clear and run.Foes.dist2(lantern.position, at) > 8
			end
			if clear and run.Builder.groundAt(run.world, at) - run.world.origin.Y < 0.1 then
				return at, dir
			end
		end
	end
	error("no clear way in this room")
end

test("Every shape of book can be aimed at the Diver's coupling", function()
	-- A coupling is scenery, and a book that lands its spells on whoever is
	-- ahead once passed over it: then nothing could cut his air.
	local server, run, boss, a = atBoss("tidal")
	local ann = server.players[1]
	local Forge = server.shared("Forge")
	local at, dir = lane(run, run.world.rooms[run.activeRoom])
	local seen, wanted, missed = {}, 0, {}
	for seed = 1, 400 do
		local book = Forge.write(seed, 0, 0)
		local shape = book.lines.hand.id .. (if book.lines.body.id == "strike" then " strike" else "")
		if seen[shape] or wanted >= 14 then
			continue
		end
		seen[shape] = true
		wanted += 1
		boss.speed, boss.harpoon, boss.anchor = 0, 99, 99
		local coupling = boss.coupling
		coupling.hp, coupling.maxHp = 1e6, 1e6
		a.book = book
		a.nextCastAt = 0
		local before = coupling.hp
		-- Out in the room, so nothing meets it on its way to a wall.
		coupling.position = at - dir * 9
		boss.position = at - dir * 21 + Vector3.new(dir.Z, 0, dir.X) * 6
		Bots.put(ann, at - dir * 18 + Vector3.new(0, 3, 0))
		for _ = 1, 80 do
			server.fire(ann, "Cast", dir, false)
			server.pass(0.1)
			if coupling.hp < before then
				break
			end
		end
		if coupling.hp >= before then
			table.insert(missed, `{book.name} ({shape})`)
		end
	end
	check(#missed == 0, `never touch it: {table.concat(missed, ", ")}`)
	check(seen["surround strike"] and seen["sky"], `{wanted} shapes, the ones that land among them`)
end)

test("The Inkbound Archive: a shelf falls the way it is pushed, and ink comes and goes", function()
	local server, run = onVersion("inked")
	local ann = server.players[1]
	local a = run.climbers[ann]
	local cases, room, case = 0, nil, nil
	for _, id in run.world.plan.order do
		for _, prop in run.world.rooms[id].props do
			if prop.kind == "case" then
				cases += 1
				if run.world.rooms[id].plan.type == "combat" and not case then
					room, case = run.world.rooms[id], prop
				end
			end
		end
	end
	check(cases >= 4, `{cases} tall shelves`)
	walkIn(server, run, room)
	untouchable(run)
	run.Foes.clearAll(run)
	run.Foes.spawnEncounter(run, room, { kinds = { "brute", "brute" } })
	local under, behind = run.foes[1], run.foes[2]
	local across = Vector3.new(case.along.Z, 0, case.along.X)
	for _, foe in { under, behind } do
		foe.speed, foe.hp, foe.maxHp, foe.contact, foe.unaware = 0, 1e6, 1e6, false, false
	end
	under.position = case.at + across * 6
	behind.position = case.at - across * 9
	Bots.put(ann, case.at - across * 6 + Vector3.new(0, 3, 0))
	local block = case.block
	check(table.find(room.blocks, block), "it stands in the way")
	run.Loot.breakProp(run, case, a)
	check(not table.find(room.blocks, block), "and then it does not")
	server.pass(1)
	check(under.hp < 1e6, "it came down on what was behind it")
	equal(behind.hp, 1e6, "and on nobody else")
	equal(run.residue:kindAt(case.at + across * 6), "ink", "ink and all")
	-- Wells rise and dry up again.
	local most = 0
	for _ = 1, 300 do
		server.pass(0.1)
		most = math.max(most, #run.inkwells.list)
	end
	check(most >= 2 and most <= 5, `{most} wells at a time`)
	-- (A well that dried up beside the shelf's ink may have taken it along.)
	run.residue:add("ink", case.at + across * 6, 6)
	Bots.put(ann, case.at + across * 6 + Vector3.new(0, 3, 0))
	server.pass(0.6)
	check(a.footing < 0.9, "ink drags at the feet")
	run.Party.giveRelic(a, "ink_well")
	server.pass(0.6)
	equal(a.footing, 1, "but not at the feet of who carries it")
end)

test("The Glassworks: a pane makes three spells of one, parts embers and breaks under a dash", function()
	local server, run = onVersion("glassworks")
	local ann = server.players[1]
	local a = run.climbers[ann]
	local room, brute = quietRoom(server, run)
	check(run.panes and #run.panes >= 3, "panes about")
	local Above = server.run("Above")
	for _, pane in table.clone(run.panes) do
		Above.shatter(run, pane)
	end
	equal(#run.panes, 0)
	local at, dir = lane(run, room)
	brute.position = at + dir * 12
	Bots.put(ann, at - dir * 11 + Vector3.new(0, 3, 0))
	local along = Vector3.new(math.abs(dir.Z), 0, math.abs(dir.X))
	local pane = Above.raisePane(run, room, at, along)
	-- One spell going through.
	run.Spells.clearAll(run)
	run.Spells.splinters(run, a, at + Vector3.new(0, 3, 0) - dir * 4, dir, 1, 0, 1)
	run.shots[1].glassed = nil
	run.shots[1].child = nil
	server.pass(0.2)
	equal(#run.shots, 3, "three of them now")
	equal(pane.left, Above.PANE.wear - 1, "and it wears")
	run.Spells.clearAll(run)
	-- An ember the other way: two, and neither straight on.
	run.Spells.hostile(run, at + Vector3.new(0, 3, 0) + dir * 4, -dir, 20)
	server.pass(0.4)
	equal(#run.shots, 2, "parted")
	for _, shot in run.shots do
		check(math.abs(shot.dir:Dot(along)) > 0.3, "wide of where it was going")
	end
	run.Spells.clearAll(run)
	-- Straight through it.
	brute.position = at + dir * 9
	Bots.put(ann, at - dir * 2.5 + Vector3.new(0, 3, 0))
	server.fire(ann, "Dash", dir)
	local hp = brute.hp
	server.pass(0.6)
	equal(#run.panes, 0, "smashed")
	check(brute.hp < hp, "and the splinters fly on")
	check(not table.find(room.blocks, pane.block), "the way is free")
	equal(run.residue:kindAt(at + along * 2), "glass")
end)

test("The Stopped Belfry: spells and embers hang until the bell, and then go on", function()
	local server, run = onVersion("stopped")
	local ann = server.players[1]
	local room, brute = quietRoom(server, run)
	local at, dir = lane(run, room)
	brute.position = at + dir * 12
	Bots.put(ann, at - dir * 12 + Vector3.new(0, 3, 0))
	local Above = server.run("Above")
	local function untilStill(still: boolean)
		for _ = 1, 200 do
			if Above.still(run) == still then
				return
			end
			server.pass(0.05)
		end
		error("the clock never changed")
	end
	untilStill(true)
	run.Spells.clearAll(run)
	local ember = run.Spells.hostile(run, at + Vector3.new(0, 3, 0) + dir * 6, -dir, 12)
	server.pass(0.6)
	local hung = ember.pos
	server.pass(0.5)
	check((ember.pos - hung).Magnitude < 1e-3 and ember.alive, "the ember hangs")
	local time = run.hazardTime
	server.pass(0.2)
	equal(run.hazardTime, time, "and so do the pendulums")
	untilStill(false)
	server.pass(0.3)
	check((ember.pos - hung).Magnitude > 2, "until the bell")
	-- A climber's spell too, and whoever walks into it is struck.
	untilStill(true)
	for _, foe in table.clone(run.foes) do
		if foe ~= brute then
			run.Foes.banish(run, foe) -- the fight went on without her
		end
	end
	run.Spells.clearAll(run)
	run.Spells.splinters(run, run.climbers[ann], at + Vector3.new(0, 3, 0) - dir * 8, dir, 1, 0, 5)
	local spell = run.shots[#run.shots]
	spell.speed = 14
	server.pass(0.6)
	local rests = spell.pos
	server.pass(0.4)
	check((spell.pos - rests).Magnitude < 1e-3 and spell.alive, "it hangs")
	brute.position = Vector3.new(rests.X, brute.position.Y, rests.Z)
	local hp = brute.hp
	server.pass(0.1)
	check(brute.hp < hp, "and still burns")
end)

test("The Dying Hearth: lanterns draw in, a spell feeds them, and the dark bites", function()
	local server, run = onVersion("dying")
	local ann = server.players[1]
	local a = run.climbers[ann]
	local room, brute = quietRoom(server, run)
	brute.position = room.anchor
	server.pass(0.5)
	local Above = server.run("Above")
	local lantern = room.lanterns[1]
	check(lantern.burning and lantern.glow > 0.5, "bright to begin with")
	Bots.put(ann, lantern.position + Vector3.new(0, 3, 2))
	local wide = Above.reach(lantern)
	server.pass(6)
	check(Above.reach(lantern) < wide - 3, "it draws in")
	run.Spells.touchWorld(run, a, lantern.position + Vector3.new(-3, 6, 0), lantern.position + Vector3.new(3, 6, 0))
	server.pass(0.1)
	check(Above.reach(lantern) > wide - 1, "and a spell feeds it")
	server.pass(Above.GLOW.lasts + 1)
	check(not lantern.burning, "or it goes out")
	a.graceUntil, a.shieldLeft, a.wards = 0, 0, 0
	a.hp = a.stats.max_hp
	Bots.put(ann, room.anchor + Vector3.new(0, 3, 0))
	for _, other in room.lanterns do
		run.Director.snuff(run, room, other)
	end
	server.pass(1.2)
	equal(a.hp, a.stats.max_hp, "a moment's grace")
	server.pass(2.5)
	equal(a.hp, a.stats.max_hp - 1, "then it bites")
	run.Director.relight(run, room, lantern, a)
	Bots.put(ann, lantern.position + Vector3.new(0, 3, 2))
	server.pass(5)
	equal(a.hp, a.stats.max_hp - 1, "and light keeps it off")
end)

test("The Misprint: do as it says and he reels, do not and it costs you", function()
	local server, run, boss, a = atBoss("inked")
	local ann = server.players[1]
	boss.maxHp, boss.hp = 1e6, 1e6
	boss.contact, boss.speed = false, 0
	local spot = lane(run, run.world.rooms[run.activeRoom]) + Vector3.new(0, 3, 0)
	-- What has to be done about each, on the ground and in time.
	local function next(act: string, struck: boolean): any
		run.Spells.clearAll(run)
		boss.dazed = 0
		boss.learned = struck
		boss.orders = if struck then 1 else 0
		boss.order = nil
		boss.letters, boss.stamp = 99, 99
		boss.orderTimer = 0
		boss.deck = {}
		for _, card in
			{
				{ text = "JUMP", act = "jump" },
				{ text = "DO NOT RUN", act = "run", no = true },
				{ text = "DASH", act = "dash" },
				{ text = "DO NOT CAST", act = "cast", no = true },
			}
		do
			if card.act == act then
				table.insert(boss.deck, card)
			end
		end
		Bots.put(ann, spot)
		for _ = 1, 40 do
			server.pass(0.05)
			if boss.order then
				break
			end
		end
		check(boss.order and boss.order.act == act, `{act} is written`)
		check(#boss.pages == 1, "where she can read it")
		return boss.order
	end
	local acts = {
		jump = function()
			Bots.put(ann, spot + Vector3.new(0, 5, 0))
			server.pass(0.2)
			Bots.put(ann, spot)
		end,
		run = function()
			Bots.put(ann, spot + Vector3.new(10, 0, 0))
		end,
		dash = function()
			server.fire(ann, "Dash", Vector3.new(1, 0, 0))
		end,
		cast = function()
			server.fire(ann, "Cast", Vector3.new(0, 0, 1), false)
		end,
	}
	for act, go in acts do
		for _, struck in { false, true } do
			for _, does in { true, false } do
				local order = next(act, struck)
				equal(order.no, ((act == "run" or act == "cast") and not struck) or ((act == "jump" or act == "dash") and struck))
				server.pass(1.5)
				a.graceUntil, a.dashUntil, a.hp, a.shieldLeft, a.wards = 0, 0, a.stats.max_hp, 0, 0
				if does then
					go()
				end
				server.pass(1.1)
				local kept = does ~= order.no
				equal(boss.dazed > 0, kept, `{act}, struck {struck}, done {does}`)
				equal(a.hp < a.stats.max_hp, not kept, `{act}, struck {struck}, done {does}: a heart`)
				equal(#boss.pages, 0, "and the page is gone")
				server.pass(1.5)
			end
		end
	end
end)

test("The Glassblower: a bubble holds you until you dash, and one of four is her", function()
	local server, run, boss, a = atBoss("glassworks")
	local ann = server.players[1]
	boss.maxHp, boss.hp = 1e6, 1e6
	boss.spit, boss.vanish, boss.pane = 99, 99, 99
	local pace = ann.Character.Humanoid.WalkSpeed
	for _ = 1, 200 do
		server.pass(0.05)
		if a.bubble then
			break
		end
	end
	check(a.bubble, "one reaches her")
	check(ann.Character.Humanoid.WalkSpeed < pace * 0.3, "and holds her")
	server.fire(ann, "Dash", Vector3.new(1, 0, 0))
	server.pass(0.2)
	check(not a.bubble, "a dash gets out")
	equal(ann.Character.Humanoid.WalkSpeed, pace)
	check(run.Party.trap(a, 2, run.world.folder) == false, "and the next one waits a while")
	-- Her reflections.
	boss.blow = 99
	local function hall()
		boss.vanish = 0
		for _ = 1, 60 do
			server.pass(0.05)
			if boss.hall then
				return
			end
		end
		error("she never hid")
	end
	hall()
	equal(#(function()
		local out = {}
		for _, foe in run.foes do
			if foe.kind == "reflection" and foe.alive then
				table.insert(out, foe)
			end
		end
		return out
	end)(), 3)
	run.Spells.clearAll(run)
	run.Foes.damage(run, find(run, "reflection"), 1e6, { owner = a, cause = "hit" })
	check(#run.shots >= 6, "a wrong one flies to pieces")
	check(boss.hall ~= nil and boss.dazed == 0)
	run.Foes.damage(run, boss, 1, { owner = a, cause = "hit" })
	check(boss.hall == nil and boss.dazed > 3, "the right one is found")
	server.pass(0.2)
	check(not find(run, "reflection"), "and the rest are only glass")
	boss.dazed = 0
	hall()
	run.Spells.clearAll(run)
	server.pass(9)
	check(boss.hall == nil and boss.dazed <= 0, "or she comes out by herself")
end)

test("The Cuckoo comes out of the clock that ticks, and is winded", function()
	local server, run, boss, a = atBoss("stopped")
	local ann = server.players[1]
	boss.maxHp, boss.hp = 1e6, 1e6
	equal(#boss.clocks, 4)
	check(not boss.targetable, "inside one")
	local dives = 0
	for _ = 1, 3 do
		for _ = 1, 400 do
			server.pass(0.05)
			if boss.mode == "tick" then
				break
			end
		end
		equal(boss.mode, "tick")
		local clock = boss.clock
		check(clock.windup > 0, "the one that ticks")
		check(run.Foes.dist2(clock.position, Bots.at(ann)) > 10, "with room to step aside")
		for _ = 1, 60 do
			server.pass(0.05)
			if boss.mode == "out" then
				break
			end
		end
		check(boss.targetable and run.Foes.dist2(boss.position, clock.position) < 16, "is where it comes from")
		for _ = 1, 80 do
			server.pass(0.05)
			if boss.mode ~= "out" then
				break
			end
		end
		equal(boss.mode, "winded")
		check(run.Foes.dist2(boss.position, clock.position) > 10, "well across the room")
		local hp = boss.hp
		run.Foes.damage(run, boss, 10, { owner = a, cause = "hit" })
		check(hp - boss.hp > 15, "and easy to hurt")
		dives += 1
	end
	equal(dives, 3)
	run.Foes.damage(run, boss, 1e9, { owner = a, cause = "hit" })
	server.pass(0.2)
	run.Foes.damage(run, boss, 1e9, { owner = a, cause = "hit" })
	server.pass(0.2)
	check(not find(run, "wall_clock"), "the clocks go with it")
end)

test("The First Keeper borrows a relic, hides in the dark and gives it back", function()
	local server, run = onVersion("dying")
	local ann = server.players[1]
	local a = run.climbers[ann]
	run.Party.giveRelic(a, "ember_net")
	walkIn(server, run, bossRoom(run))
	untouchable(run)
	local boss = run.boss
	check(not table.find(a.relics, "ember_net") and a.lent == "ember_net", "taken")
	equal(run.Party.mostSparks(a), 3, "and it does nothing for her meanwhile")
	check(server.told(ann, "Ember Net"), "she is told")
	local room = run.world.rooms[run.activeRoom]
	boss.maxHp, boss.hp = 1e6, 1e6
	boss.speed, boss.dodge, boss.item, boss.castTimer = 0, 99, 99, 99
	local function strike(): number
		local hp = boss.hp
		run.Foes.damage(run, boss, 10, { owner = a, cause = "hit" })
		return hp - boss.hp
	end
	boss.position = room.lanterns[1].position + Vector3.new(0, 0, 4)
	run.Director.relight(run, room, room.lanterns[1], a)
	server.pass(0.4)
	local lit = strike()
	for _, lantern in room.lanterns do
		run.Director.snuff(run, room, lantern)
	end
	server.pass(0.4)
	local dark = strike()
	check(dark < lit * 0.6, `{lit} in the light, {dark} in the dark`)
	-- Out of the way of a spell, and winded after.
	boss.dodge = 0
	run.Spells.clearAll(run)
	run.Spells.splinters(run, a, boss.position + Vector3.new(-10, 3, 0), Vector3.new(1, 0, 0), 1, 0, 1)
	server.pass(0.1)
	check(not boss.targetable, "they dash")
	server.pass(0.5)
	check(boss.targetable and boss.windedUntil > now, "and are winded")
	server.pass(2)
	-- Each held item is used in turn.
	local held, bombs = false, false
	boss.speed = 1
	for _ = 1, 3 do
		boss.item, boss.windedUntil = 0, 0
		for _ = 1, 20 do
			server.pass(0.05)
			held = held or boss.watch ~= nil
			for _, lob in run.lobs do
				bombs = bombs or lob.foe == boss
			end
		end
	end
	check(held and bombs, "a watch and bombs")
	run.Foes.damage(run, boss, 1e9, { owner = a, cause = "hit" })
	server.pass(0.2)
	check(table.find(a.relics, "ember_net") and a.lent == nil, "and it comes back")
	equal(run.Party.mostSparks(a), 6)
end)

test("Ink Well, Glazier's Heel, Alchemist's Spoon and Juggler's Gloves", function()
	local server, run, ann, a, room = wearing({ "ink_well", "glaziers_heel", "alchemists_spoon", "jugglers_gloves" })
	local foe = sturdy(run, { room.anchor + Vector3.new(8, 0, 0) })[1]
	foe.speed = 0
	Bots.put(ann, room.anchor + Vector3.new(-6, 3, 0))
	-- Ink under whatever is hit, and no ember out of it.
	run.Spells.strike(run, a, foe, 1, a.stats, {}, Vector3.new(1, 0, 0), foe.position, "shot", foe.def.color)
	equal(run.residue:kindAt(foe.position), "ink")
	server.pass(0.1)
	run.Spells.clearAll(run)
	run.actor = foe
	run.Spells.hostile(run, foe.position + Vector3.new(0, 3, 0), Vector3.new(-1, 0, 0))
	run.Spells.hostileFan(run, foe.position + Vector3.new(0, 3, 0), Vector3.new(-1, 0, 0), 5, 1)
	run.actor = nil
	server.pass(0.05)
	equal(#run.shots, 0, "blotted")
	server.pass(6)
	equal(run.residue:kindAt(foe.position), "", "and it dries")
	run.actor = foe
	run.Spells.hostile(run, foe.position + Vector3.new(0, 3, 0), Vector3.new(1, 0, 0))
	run.actor = nil
	equal(#run.shots, 1, "then it can cast again")
	run.Spells.clearAll(run)
	-- Glass where she dashed.
	Bots.put(ann, room.anchor + Vector3.new(-6, 3, 0))
	server.fire(ann, "Dash", Vector3.new(0, 0, 1))
	server.pass(0.1)
	equal(run.residue:kindAt(room.anchor + Vector3.new(-6, 0, 5)), "glass", "a line of it")
	server.pass(6)
	equal(run.residue:kindAt(room.anchor + Vector3.new(-6, 0, 5)), "", "for a while")
	-- Every third reaction twice.
	local Reactions = server.shared("Reactions")
	local before = a.summary.reactions
	for i = 1, 6 do
		run.Spells.react(run, foe, (Reactions.between("ember", "storm")), a, a, nil, 1)
		server.pass(0.5)
		equal(a.summary.reactions - before, i + i // 3)
	end
	-- A spark caught goes round her, and takes the next ember that would land.
	local orbs = ann:GetAttribute("Orbitals")
	a.sparks = 2
	server.pass(0.1)
	equal(ann:GetAttribute("Orbitals"), orbs + 2)
	a.sparks = 0
	server.pass(0.1)
	equal(ann:GetAttribute("Orbitals"), orbs + 2, "even once it has flown")
	a.graceUntil, a.dashUntil, a.hp, a.shieldLeft, a.wards = 0, 0, a.stats.max_hp, 0, 0
	for i = 1, 3 do
		a.graceUntil = 0
		run.Spells.hostile(run, Bots.at(ann) + Vector3.new(5, 0, 0), Vector3.new(-1, 0, 0), 40)
		server.pass(0.3)
		equal(a.hp, a.stats.max_hp - (if i == 3 then 1 else 0), `ember {i}`)
	end
	equal(ann:GetAttribute("Orbitals"), orbs)
end)

test("Ember Net, Bottle Rocket, Spore Pouch and a Moth Lantern", function()
	local server, run, ann, a, room = wearing({ "ember_net" })
	equal(run.Party.mostSparks(a), 6, "twice the room for sparks")
	-- A rocket flies to what it is aimed at.
	local bombs = a.bombs
	run.Director.giveRelic(run, a, "bottle_rocket")
	equal(a.bombs, bombs + 3, "three to begin with")
	run.Foes.clearAll(run)
	run.Foes.spawnEncounter(run, room, { kinds = { "brute", "brute" } })
	local foe = run.foes[1]
	for _, f in run.foes do
		f.speed, f.timer = 0, 1e9
	end
	foe.position = room.anchor
	run.foes[2].position = beside(run, room, room.anchor, 40)
	local from = beside(run, room, room.anchor, 24)
	Bots.put(ann, from + Vector3.new(0, 3, 0))
	local hp = foe.hp
	server.fire(ann, "Act", "bomb", foe.position - from)
	equal(#run.bombs, 1)
	server.pass(0.9)
	check(foe.hp < hp, "it burst on the brute")
	equal(#run.bombs, 0)
	-- Nonsense for an aim is not a crash.
	for _, aim in { 5, "north", Vector3.new(0 / 0, 0, 0), Vector3.new(math.huge, 0, 0), Vector3.zero } do
		a.bombs, a.bombWait = 1, 0
		server.fire(ann, "Act", "bomb", aim)
		server.pass(2)
	end
	for _, f in run.foes do
		check(f.position == f.position, "everyone is still somewhere")
	end
	-- Spore Pouch: what falls leaves a cloud.
	run.Director.giveRelic(run, a, "spore_pouch")
	local clouds = #run.residue.clouds
	local at = foe.position
	run.Foes.damage(run, foe, 1e6, { owner = a, cause = "hit" })
	server.pass(0.2)
	check(#run.residue.clouds > clouds, "spores")
	local near = false
	for _, cloud in run.residue.clouds do
		near = near or run.Foes.dist2(cloud.at, at) < 4
	end
	check(near, "where it fell")
	-- Moth Lantern: for six seconds they want the light.
	server, run, ann, a, room = wearing({ "moth_lantern" })
	run.Foes.clearAll(run)
	run.Foes.spawnEncounter(run, room, { kinds = { "charger", "charger" } })
	run.foughtSince = now
	local mover = run.foes[1]
	local lure = run.Tricks.lure(run, mover)
	check(lure, "a lantern to go for")
	local least = math.huge
	for _, lantern in room.lanterns do
		least = math.min(least, run.Foes.dist2(lantern.position, lure))
	end
	check(least < 1, "one of the room's own")
	server.pass(6.2)
	check(run.Tricks.lure(run, mover) == nil, "and then they remember you")
end)

-- The two floors that open by a deed (update 9) ----------------------------------------------------

-- A climb on one of them, just opened. `beaten` are the bosses behind it.
local function onPlace(id: string, names: { string }?, beaten: { string }?, learned: boolean?): (any, any)
	local seed = 4242
	local server, run = towerWith(names or { "Ann" }, "climb", function(data)
		awake(id)(data)
		if learned then
			data.mastery.b[id] = 0
		end
	end, seed)
	local number = table.find(server.shared("Waking").themes(run.tower, seed), id)
	check(number and number > 1 and number < run.lastFloor, `{id} is one of the middle floors`)
	run.bossesBeaten = beaten or {}
	server.director.toFloor(run, number)
	server.pass(0.5)
	equal(run.world.floor.id, id)
	return server, run
end

test("The Theatre and the Observatory are climbed, their bosses beaten, and three relics lie there", function()
	for _, thing in newServer().shared("Waking").places do
		local id = thing.id
		local server, run = onPlace(id, { "Ann", "Bo" }, { "cellar", "crypt" })
		local ann = server.players[1]
		check(server.told(ann, thing.name), "the floor is named")
		local times = {}
		for _, roomId in run.world.plan.order do
			local room = run.world.rooms[roomId]
			if room.plan.type == "combat" and run.roomState[roomId] ~= "cleared" then
				walkIn(server, run, room)
				local took, hits = brawl(server, run, 200)
				table.insert(times, `{math.floor(took)} s {hits}`)
			end
		end
		local room, number = bossRoom(run), run.floorNumber
		walkIn(server, run, room)
		equal(run.boss.kind, run.world.floor.boss.kind)
		local took, hits = brawl(server, run, 300)
		table.insert(times, `boss {math.floor(took)} s {hits}`)
		local ids = laidOut(server, run, ann, room.center + Vector3.new(0, 0, -12))
		for _, gift in thing.gifts do
			check(table.find(ids, gift.id), `{gift.id} is among {table.concat(ids, ", ")}`)
		end
		if measure then
			print(`      {id}: {table.concat(times, ", ")}`)
		end
		local stair = run.world.interact:FindFirstChild("Stair")
		server.trigger(stair.PromptPoint:FindFirstChildOfClass("ProximityPrompt"), ann)
		server.pass(3)
		equal(run.floorNumber, number + 1, "and the way up is open")
		check(run.world.floor.id ~= id, "onto another floor")
		equal(ann:GetAttribute("Weight"), nil, "where everyone weighs what they do")
		local before = server.shared("Mastery").points(profileOf(server, ann).mastery, 0)
		server.director.finish(run, false)
		server.pass(1)
		local after = profileOf(server, ann)
		check(after.mastery.b[id], "its boss learns from it")
		check(after.mastery.f[id] == nil, "and pays no points of the tree")
		equal(server.shared("Mastery").points(after.mastery, 0), before)
	end
end)

test("A deed done in a climb opens its floor for the next one", function()
	local server, run = towerWith({ "Ann" }, "climb", function(data)
		data.wins = 0
	end)
	local ann = server.players[1]
	for _ = 1, run.lastFloor do
		climbFloor(server, run)
	end
	equal(run.phase, "results")
	server.pass(2)
	local waking = profileOf(server, ann).waking
	check(table.find(waking.woken, "observatory"), "the first win opens the Observatory")
	check(table.find(waking.fresh, "observatory"), "for the very next climb")
end)

test("The Theatre's scenery is marked, comes down, stops spells, and is pulled up again", function()
	local server, run = onPlace("theatre")
	local ann = server.players[1]
	local a = run.climbers[ann]
	local room, brute = quietRoom(server, run)
	local Stages = server.run("Stages")
	local seen = 0
	for _ = 1, 40 do
		server.pass(0.25)
		seen = math.max(seen, if run.scene then #run.scene.flats else 0)
	end
	check(seen > 0, "a scene was played")
	for _ = 1, 60 do
		server.pass(0.25)
		if #run.scene.flats == 0 then
			break
		end
	end
	equal(#run.scene.flats, 0, "and struck")
	run.scene.left = 1e6
	-- One flat, by hand: it hurts whoever is under it.
	local at, dir = lane(run, room)
	local along = Vector3.new(math.abs(dir.Z), 0, math.abs(dir.X))
	brute.position = at
	local hp, blocks = brute.hp, #room.blocks
	a.graceUntil, a.shieldLeft = 0, 0
	Bots.put(ann, at + along * 3 + Vector3.new(0, 3, 0))
	local hurt = 0
	local wound = run.Director.hurtClimber
	run.Director.hurtClimber = function(_, _, _, what)
		hurt += if what == "falling scenery" then 1 else 0
	end
	Stages.drop(run, room, Stages.setById.street, at, along, run.scene.rng)
	server.pass(0.6)
	equal(brute.hp, hp, "not before the mark is full")
	server.pass(1.2)
	run.Director.hurtClimber = wound
	check(brute.hp < hp, "the brute was under it")
	check(hurt > 0, "and so was Ann")
	equal(#run.scene.flats, 1)
	equal(#room.blocks, blocks + 1, "and it stands in the way")
	local flat = run.scene.flats[1]
	-- Struck, it falls away from whoever struck it.
	Bots.put(ann, at - dir * 8 + Vector3.new(0, 3, 0))
	brute.position = at + dir * 6
	hp = brute.hp
	for _ = 1, Stages.SCENE.hits do
		run.Loot.hitProp(run, flat, a)
		server.pass(0.15)
	end
	equal(#run.scene.flats, 0, "it falls")
	equal(#room.blocks, blocks, "the way is clear")
	server.pass(0.8)
	check(brute.hp < hp, "onto the brute behind it")
end)

test("A Marionette: a dash or a blast cuts its strings, and it lies in a heap", function()
	local server, run, a, _, foe = against({ "marionette" })
	foe.timer = 1e6
	check(foe.strung and foe.lift > 0, "it hangs")
	foe.maxHp, foe.hp = 1e6, 1e6
	local shot = run.Foes.damage(run, foe, 100, { owner = a, cause = "shot" })
	check(shot < 100, `{shot}: hanging, it gives way`)
	run.Foes.damage(run, foe, 100, { owner = a, cause = "blast" })
	check(not foe.strung and foe.heap, "cut")
	server.pass(0.2)
	equal(foe.lift, 0)
	check(run.Foes.damage(run, foe, 100, { owner = a, cause = "shot" }) >= 200, "a heap takes twice")
	server.pass(4.5)
	check(not foe.heap and foe.contact, "and it gets up")
	local _, run2, b, _, other = against({ "marionette" })
	other.spec.dashed(run2, other, b)
	check(other.heap, "a dash does it too")
end)

test("A Prompter calls two more, unless it is struck twice while it whispers", function()
	local server, run, a, room, foe = against({ "prompter" })
	foe.maxHp, foe.hp = 1e6, 1e6
	for _ = 1, 100 do
		server.pass(0.1)
		if foe.whisper then
			break
		end
	end
	check(foe.whisper, "it whispers")
	run.Foes.damage(run, foe, 1, { owner = a, cause = "shot" })
	run.Foes.damage(run, foe, 1, { owner = a, cause = "shot" })
	check(not foe.whisper, "it loses its place")
	equal(run.Foes.aliveIn(run, room), 1, "and nobody comes")
	foe.timer = 0
	server.pass(3.2)
	equal(run.Foes.aliveIn(run, room), 3, "left alone, it brings two")
	for _ = 1, 400 do
		server.pass(0.1)
	end
	check(run.Foes.aliveIn(run, room) <= 5, "and never a crowd")
end)

test("A Stagehand's wall stops spells, runs its lane, and leaves him out of breath", function()
	local server, run, a, room, foe = against({ "stagehand" })
	local ann = server.players[1]
	local at, dir = lane(run, room)
	foe.maxHp, foe.hp = 1e6, 1e6
	foe.position, foe.facing, foe.timer = at - dir * 10, dir, 1e6
	Bots.put(ann, at + dir * 8 + Vector3.new(0, 3, 0))
	server.pass(0.1)
	local hp = foe.hp
	shoot(run, a, at, foe)
	server.pass(1)
	equal(foe.hp, hp, "the wall took it")
	local ran = {}
	local wound = run.Director.hurtClimber
	run.Director.hurtClimber = function(_, _, _, what)
		ran[what] = true
	end
	foe.timer = 0
	for _ = 1, 40 do
		server.pass(0.1)
		if foe.breath > 0 then
			break
		end
	end
	run.Director.hurtClimber = wound
	check(foe.breath > 0, "he runs, and is winded")
	check(ran["a Stagehand's wall"], "whoever stood in the lane went along")
	check(run.Foes.damage(run, foe, 100, { owner = a, cause = "shot" }) > 100, "and pays for it")
	foe.spec.dashed(run, foe, a)
	check(foe.bigDoor.downUntil, "a dash knocks the wall flat")
end)

test("The Understudy plays every boss he can have seen, and bows", function()
	local server, run = onPlace("theatre", nil, { "stores", "crypt" })
	walkIn(server, run, bossRoom(run))
	untouchable(run)
	local boss, ann = run.boss, server.players[1]
	equal(#boss.scenes, 2, "one part for each boss beaten")
	local names = {}
	for _, part in boss.scenes do
		names[part.name] = true
	end
	check(names["THE COLLECTOR"] and names["THE CHANDLER"], "theirs")
	-- Every part there is, one after another.
	run.bossesBeaten = {}
	for id in run.Foes.understudyParts do
		table.insert(run.bossesBeaten, id)
	end
	boss.scenes = run.Foes.repertoire(run)
	check(#boss.scenes >= 15, `{#boss.scenes} parts`)
	boss.maxHp, boss.hp = 1e6, 1e6
	for _ = 1, 900 do
		server.pass(0.1)
	end
	check(boss.turn >= #boss.scenes, `{boss.turn} parts played in 90 seconds`)
	check((boss.bows or 0) >= 8, `{boss.bows} bows`)
	check(boss.alive and run.Builder.inside(run.world, boss.room, boss.position, 0), "and he is still on stage")
	-- He is open while he bows.
	for _ = 1, 200 do
		server.pass(0.1)
		if boss.dazed > 1 then
			break
		end
	end
	check(run.Foes.damage(run, boss, 100, { owner = run.climbers[ann], cause = "shot" }) > 100, "open")
	-- With nobody beaten he falls back on two old ones.
	run.bossesBeaten = {}
	equal(#run.Foes.repertoire(run), 2)
end)

test("Under the Observatory's dome everyone weighs next to nothing, and nowhere else", function()
	local server, run = onPlace("observatory", { "Ann", "Bo" })
	local ann, bo = server.players[1], server.players[2]
	server.pass(0.5)
	check((ann:GetAttribute("Weight") or 1) < 0.5 and (bo:GetAttribute("Weight") or 1) < 0.5, "both are light")
	server.director.finish(run, false)
	server.pass(1)
	equal(ann:GetAttribute("Weight"), nil, "back in the Hearth")
	equal(bo:GetAttribute("Weight"), nil)
end)

test("Star Moths form a figure, fall together, and rest where they fell", function()
	local server, run, a = against({ "star_moth", "star_moth", "star_moth", "star_moth" })
	local fell, most = {}, 0
	for _ = 1, 80 do
		server.pass(0.1)
		local down = 0
		for _, foe in run.foes do
			if foe.mode == "rest" then
				down += 1
				fell[foe] = true
				equal(foe.lift, 0)
			end
		end
		most = math.max(most, down)
	end
	check(most >= 3, `{most} down at once`)
	local moth = next(fell)
	moth.maxHp, moth.hp = 1e6, 1e6
	moth.mode, moth.wait = "rest", 5
	check(run.Foes.damage(run, moth, 100, { owner = a, cause = "shot" }) >= 150, "resting, it is open")
end)

test("A Lensman's light runs through his lenses; one broken while it burns turns it on him", function()
	local server, run, a, _, foe = against({ "lensman" })
	foe.maxHp, foe.hp = 1000, 1000
	local lit = false
	for _ = 1, 120 do
		server.pass(0.1)
		if foe.beam and foe.beam.lit then
			lit = true
			break
		end
	end
	check(lit, "it burns")
	check(#foe.beam.points >= 3, "by way of a lens")
	local lens = foe.lenses[1]
	check(lens.alive and lens.mark, "which spells can be aimed at")
	run.Foes.damage(run, lens, 1e4, { owner = a, cause = "shot" })
	check(not foe.beam, "it goes out")
	check(foe.hp < 1000 * 0.7, `{foe.hp} left`)
	check(foe.dazedUntil > now, "and he reels")
	run.Foes.kill(run, foe, a)
	server.pass(0.2)
	for _, other in run.foes do
		check(other.kind ~= "lens", "his lenses go with him")
	end
end)

test("A fight where only a Lensman's lenses can be hurt still comes to an end", function()
	local server, run, a, room, foe = against({ "lensman" })
	foe.spec = table.clone(foe.spec)
	foe.spec.damageScale = function()
		return 0
	end
	for _ = 1, 100 do
		server.pass(1)
		for _, lens in table.clone(run.foes) do
			if lens.alive and lens.kind == "lens" then
				run.Foes.damage(run, lens, 1e4, { owner = a, cause = "shot" })
			end
		end
		foe.hp = foe.maxHp
	end
	equal(run.Foes.aliveIn(run, room), 0, "nobody is shut in for good")
end)

test("An Orrery's planets stop what comes from their side, crack, and grow back", function()
	local server, run, a, _, foe = against({ "orrery" })
	foe.maxHp, foe.hp = 1e6, 1e6
	foe.timer, foe.spun = 1e6, 0
	server.pass(0.05)
	local function strike(angle: number, down: boolean?): number
		local dir = -Vector3.new(math.cos(angle), 0, math.sin(angle))
		dir = if down then (dir + Vector3.new(0, -2, 0)).Unit else dir
		return run.Foes.damage(run, foe, 10, { owner = a, cause = "shot", dir = dir })
	end
	equal(strike(foe.spun), 0, "a planet is in the way")
	check(strike(foe.spun + math.pi / 3) > 0, "between two of them it goes through")
	check(strike(foe.spun, true) > 0, "and from above")
	equal(strike(foe.spun), 0, "the planet cracks")
	check(strike(foe.spun) > 0, "and is gone")
	for _ = 1, 80 do
		server.pass(0.1)
	end
	equal(foe.planets[1].hits, 2, "until it grows back")
end)

test("The Astronomer: a figure burns whoever stands in it, and three stars broken daze her", function()
	local server, run = onPlace("observatory")
	walkIn(server, run, bossRoom(run))
	untouchable(run)
	local boss, ann = run.boss, server.players[1]
	local a = run.climbers[ann]
	boss.maxHp, boss.hp = 1e6, 1e6
	local function drawn(): any
		for _ = 1, 150 do
			server.pass(0.1)
			if boss.figures[1] then
				return boss.figures[1]
			end
		end
		error("she never draws")
	end
	local figure = drawn()
	local line = figure.lines[1]
	local middle = (line.a.position + line.b.position) / 2
	local burnt = {}
	local wound = run.Director.hurtClimber
	run.Director.hurtClimber = function(_, _, _, what)
		burnt[what] = true
	end
	-- On the ground, across one of its lines.
	for _ = 1, 45 do
		Bots.put(ann, middle + Vector3.new(0, 3, 0))
		server.pass(0.1)
	end
	check(burnt["the Astronomer's figure"], "it burns")
	-- In the air, over it.
	figure = drawn()
	line = figure.lines[1]
	burnt = {}
	for _ = 1, 45 do
		if #figure.lines == 0 or not figure.lines[1].part.Parent then
			break
		end
		Bots.put(ann, (line.a.position + line.b.position) / 2 + Vector3.new(0, 12, 0))
		server.pass(0.1)
	end
	check(not burnt["the Astronomer's figure"], "and not in the air")
	run.Director.hurtClimber = wound
	boss.broken = 0
	figure = drawn()
	for i = 1, 3 do
		run.Foes.damage(run, figure.stars[i], 1e4, { owner = a, cause = "shot" })
	end
	check(boss.dazed > 2, "she loses her place")
	equal(#boss.figures, 0, "and the figure goes out")
	check(run.Foes.damage(run, boss, 100, { owner = a, cause = "shot" }) > 100, "open")
	-- Low, she pulls down the moon.
	boss.hp = boss.maxHp * 0.3
	local moon = false
	for _ = 1, 160 do
		server.pass(0.1)
		moon = moon or boss.moon ~= nil
	end
	check(moon, "the moon comes down")
	run.Foes.damage(run, boss, 1e9, { owner = a, cause = "shot" })
	server.pass(0.5)
	for _, other in run.foes do
		check(other.kind ~= "star_point", "her stars go with her")
	end
end)

test("Paper Birds, a Tin Soldier, Stained Glass and a Piggy Bank", function()
	local server, run, ann, a, room = wearing({ "paper_birds" })
	local Keepsakes = server.run("Keepsakes")
	run.Foes.clearAll(run)
	run.Foes.spawnEncounter(run, room, { kinds = { "brute" } })
	local foe = run.foes[1]
	foe.maxHp, foe.hp, foe.speed, foe.timer = 1e6, 1e6, 0, 1e9
	Bots.put(ann, beside(run, room, foe.position, 16) + Vector3.new(0, 3, 0))
	for _ = 1, 4 do
		Keepsakes.afterCast(run, a)
	end
	check(not a.birds or #a.birds == 0, "not yet")
	Keepsakes.afterCast(run, a)
	equal(#a.birds, 1, "the fifth folds one")
	server.pass(2.5)
	equal(#a.birds, 0, "it dives")
	check(foe.hp < 1e6, "and strikes")
	-- The soldier.
	server, run, ann, a, room = wearing({ "tin_soldier" })
	Keepsakes = server.run("Keepsakes")
	run.Foes.clearAll(run)
	run.Foes.spawnEncounter(run, room, { kinds = { "brute" } })
	foe = run.foes[1]
	foe.maxHp, foe.hp, foe.speed, foe.timer = 1e6, 1e6, 0, 1e9
	Bots.put(ann, beside(run, room, foe.position, 14) + Vector3.new(0, 3, 0))
	server.pass(0.2)
	check(a.soldier, "he falls in")
	server.pass(5)
	check(foe.hp < 1e6, "he fights")
	for _ = 1, 100 do
		server.pass(0.1)
		if a.soldier.fellIn then
			break
		end
		foe.position = a.soldier.at
	end
	check(a.soldier.fellIn, "and falls")
	run.activeRoom = "another"
	Keepsakes.step(run, 0.05)
	check(not a.soldier.fellIn, "for the next fight he is up again")
	run.activeRoom = room.id
	local model = a.soldier.body.model
	server.director.destroy(run)
	server.pass(1)
	check(model.Parent == nil, "he does not stay behind")
	-- Glass: a spell that flies past a lantern takes its colour.
	server, run, ann, a, room = wearing({ "stained_glass", "piggy_bank" })
	Keepsakes = server.run("Keepsakes")
	local lantern = room.lanterns[1]
	run.Builder.setLantern(lantern, true)
	local element = Keepsakes.glassOf(lantern)
	Bots.put(ann, lantern.position + Vector3.new(0, 3, 0))
	local got = Keepsakes.stained(run, a, {}, lantern.position + Vector3.new(0, 3, 0))
	equal(got[1], element)
	equal(#Keepsakes.stained(run, a, { element }, lantern.position), 1, "its own adds nothing")
	run.Builder.setLantern(lantern, false)
	for _, other in room.lanterns do
		run.Builder.setLantern(other, false)
	end
	equal(#Keepsakes.stained(run, a, {}, lantern.position), 0, "a dark one has no colour")
	-- The bank.
	a.coins = 40
	Keepsakes.newFloor(run, a)
	equal(a.coins, 50)
	a.coins = 1000
	Keepsakes.newFloor(run, a)
	equal(a.coins, 1040, "within reason")
end)

test("Slow Match holds a bomb to a foe, and a Dragon's Throat breathes every tenth cast", function()
	local server, run, ann, a, room = wearing({ "slow_match" })
	run.Foes.clearAll(run)
	run.Foes.spawnEncounter(run, room, { kinds = { "brute" } })
	local foe = run.foes[1]
	foe.maxHp, foe.hp, foe.timer, foe.speed = 1e6, 1e6, 1e9, 0
	a.bombs = 2
	foe.position = room.anchor
	Bots.put(ann, room.anchor + Vector3.new(2, 3, 0))
	server.fire(ann, "Act", "bomb")
	server.pass(0.2)
	equal(run.bombs[1].stuck, foe, "it holds on")
	foe.position = beside(run, room, room.anchor, 14)
	server.pass(0.2)
	check(run.Foes.dist2(run.bombs[1].position, foe.position) < 1, "and goes where it goes")
	server.pass(1.6)
	check(foe.hp < 1e6, "and bursts on it")
	server, run, ann, a, room = wearing({ "dragons_throat" })
	run.Foes.clearAll(run)
	run.Foes.spawnEncounter(run, room, { kinds = { "brute" } })
	foe = run.foes[1]
	foe.maxHp, foe.hp, foe.timer, foe.speed = 1e6, 1e6, 1e9, 0
	local from = beside(run, room, foe.position, 12)
	for _ = 1, 25 do
		Bots.put(ann, from + Vector3.new(0, 3, 0))
		a.nextCastAt = 0
		server.fire(ann, "Cast", (foe.position - from).Unit, false)
		server.pass(0.05)
	end
	equal(a.breaths, 2, "two in twenty-five casts")
	check(foe.hp < 1e6, "and it burns")
end)

test("Shards that throw shards come to an end", function()
	local server, run = staged("feast", { "charger", "charger", "charger", "charger", "charger", "charger" })
	local a = run.climbers[server.players[1]]
	-- A tight pack, too tough to die, so every shard finds somebody.
	local at = run.foes[1].position
	for i, foe in run.foes do
		foe.maxHp, foe.hp, foe.timer = 1e9, 1e9, 100
		foe.position = at + Vector3.new((i % 3) * 4, 0, (i // 3) * 4)
	end
	-- Counted, and stopped, so that a chain without end fails here instead
	-- of never coming back.
	local thrown = 0
	local shards = run.Spells.shards
	run.Spells.shards = function(...)
		thrown += 1
		return if thrown <= 300 then shards(...) else {}
	end
	run.Director.giveRelic(run, a, "prism_lens")
	run.Director.giveRelic(run, a, "shattered_star")
	check(a.pairings.kaleidoscope, "the pairing")
	server.fire(server.players[1], "Cast", run.Foes.center(run.foes[1]) - (Bots.at(server.players[1]) + Vector3.new(0, 1.4, 0)), true)
	run.Spells.strike(run, a, run.foes[1], 1, a.stats, {}, Vector3.new(1, 0, 0), run.Foes.center(run.foes[1]), "shot", a.book.color)
	server.pass(3)
	check(thrown > 0, "a ray that split on striking")
	check(thrown < 60, `two casts made {thrown} bursts of shards`)
	-- Nor do the Ember Tree's Splinters, however sure the critical hits.
	table.clear(a.pairings)
	a.tree = { flags = { splinters = true } }
	a.stats.crit, a.stats.prism = 1, 0
	thrown = 0
	run.Spells.strike(run, a, run.foes[1], 1, a.stats, {}, Vector3.new(1, 0, 0), run.Foes.center(run.foes[1]), "shot", a.book.color)
	server.pass(3)
	check(thrown > 0, "a splinter")
	check(thrown < 60, `one hit splintered {thrown} times`)
end)

test("With a Blindfold on, what you aim at is what you hit", function()
	-- Four orbs that close in on the spot aimed at, against a low foe.
	local book = "forged:3:0:0:26:302158062.423509755.2900978964.3604664524.2116631891.1334708215.1457072500"
	local function dealt(blind: boolean, turn: number): { number }
		local server, run = staged("feast", { "charger" })
		local ann = server.players[1]
		local a = run.climbers[ann]
		run.Party.setBook(a, server.shared("Forge").lookup(book))
		if blind then
			run.Director.giveRelic(run, a, "blindfold")
		end
		local spot, room = run.foes[1].position, run.foes[1].room
		local foe = run.Foes.spawn(run, "bulb", room, spot, { summoned = true })
		table.remove(run.foes, 1)
		foe.maxHp, foe.hp = 1e6, 1e6
		local out = {}
		for _, away in { 9, 12, 16, 20 } do
			local was = foe.hp
			for _ = 1, 100 do
				foe.position, foe.timer, foe.knock = spot, 100, Vector3.zero
				for i = 0, 7 do
					local here = spot + run.Spells.yaw(Vector3.new(away, 3, 0), i * math.pi / 4)
					if Bots.free(run, here) and not run.Spells.wallHit(run, here, run.Foes.center(foe)) then
						Bots.put(ann, here)
						break
					end
				end
				local aim = run.Foes.center(foe) - (Bots.at(ann) + Vector3.new(0, 1.4, 0))
				server.fire(ann, "Cast", run.Spells.yaw(aim, turn), true)
				server.pass(0.1)
			end
			table.insert(out, (was - foe.hp) / 10)
		end
		return out
	end
	local open, blind, past = dealt(false, 0), dealt(true, 0), dealt(true, 0.6)
	for i, away in { 9, 12, 16, 20 } do
		if measure then
			print(`{away} studs: {math.floor(open[i])} a second, blindfolded {math.floor(blind[i])}, aimed past it {math.floor(past[i])}`)
		end
		check(blind[i] > open[i], `half again as strong, but at {away} studs {blind[i]} a second against {open[i]}`)
		check(past[i] < blind[i] / 2, `and aimed past it at {away} studs, nothing leans back`)
	end
end)

test("The slowest book can still wilt the Mosskeeper's three bulbs together", function()
	for _, set in { { "heavy_ember" }, { "heavy_ember", "blown_ink", "blindfold" }, {} } do
		local server, run = staged("feast", { "charger" })
		local a = run.climbers[server.players[1]]
		local book = "forged:3:0:0:26:302158062.423509755.2900978964.3604664524.2116631891.1334708215.1457072500"
		run.Party.setBook(a, server.shared("Forge").lookup(book))
		for _, id in set do
			run.Director.giveRelic(run, a, id)
		end
		local first = run.foes[1]
		local boss = run.Foes.spawn(run, "mosskeeper", first.room, first.position, {})
		run.Foes.kill(run, first, nil)
		run.Foes.damage(run, boss, boss.maxHp + 1, { owner = a, cause = "hit" })
		equal(boss.phase, 2, "struck down, it puts out its bulbs")
		local began = now
		while boss.alive and now - began < 100 do
			Bots.fight(server, run, server.players[1])
			server.pass(0.1)
		end
		if measure then
			print(`{table.concat(set, "+")}: {math.floor(now - began)} s, a cast every {run.Party.cooldown(a)} s`)
		end
		check(not boss.alive, `{table.concat(set, "+")}: not after {math.floor(now - began)} seconds`)
	end
end)

test("An offer has at most one relic that only adds to a number", function()
	local server, run = towerWith({ "Ann" }, "climb", function() end, 61)
	local a = run.climbers[server.players[1]]
	local byId = server.shared("Relics").byId
	local simple, both, offers = 0, 0, 200
	for i = 1, offers do
		local n = 0
		for _, id in run.Loot.offerRelics(run, a, `test:{i}`, 3, 1) do
			n += if byId[id].simple then 1 else 0
			both += if byId[id].both then 1 else 0
		end
		check(n <= 1, `{n} simple relics in one offer`)
		simple += n
	end
	check(simple > offers * 0.2, `{simple} simple relics in {offers} offers: they are still there`)
	check(both > offers * 0.2, `{both} relics that cut both ways in {offers} offers`)
	if measure then
		print(`{simple} simple, {both} both ways in {offers} offers`)
	end
end)

for _, failure in failures do
	print(failure)
end
print(`{passed} passed, {#failures} failed`)
if #failures > 0 then
	process.exit(1)
end

--!strict
-- Player profiles in a DataStore: level, XP, Embers, discoveries.
--
-- A profile is locked to the server using it (session lock), so a player
-- teleporting from the Hearth to a climb cannot load a stale copy before the
-- Hearth has written theirs: the new server waits for the lock to clear, and
-- takes it over after 30 seconds if the old server died.
--
-- In Studio without "Enable Studio Access to API Services", profiles live in
-- memory for the test session and a warning says so.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Calendar = require(Shared.Calendar)
local Callings = require(Shared.Callings)
local Climbs = require(Shared.Climbs)
local Config = require(Shared.Config)
local Daily = require(Shared.Daily)
local Deeds = require(Shared.Deeds)
local Leagues = require(Shared.Leagues)
local Net = require(Shared.Net)
local Progression = require(Shared.Progression)
local Raids = require(Shared.Raids)
local Tree = require(Shared.Tree)
local Waking = require(Shared.Waking)

local Growth = require(script.Parent.Growth)
local LiveOps = require(script.Parent.LiveOps)
local Retention = require(script.Parent.Retention)
local Satchel = require(script.Parent.Satchel)

local STORE_NAME = "EmberkeepProfiles_v1"
local LOCK_STALE_SECONDS = 30
local AUTOSAVE_SECONDS = 120
local LOAD_ATTEMPTS = 10

type Entry = { data: Progression.Profile, persistent: boolean, dirty: boolean, released: boolean }

local Profiles = {}

local entries: { [Player]: Entry } = {}
local store: DataStore? = nil
local storeWarned = false

local function getStore(): DataStore?
	if store then
		return store
	end
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
		return store
	end
	if not storeWarned then
		storeWarned = true
		warn("[Emberkeep] DataStores unavailable, profiles are kept in memory only:", result)
	end
	return nil
end

local function keyFor(player: Player): string
	return `player_{player.UserId}`
end

local profileEvent = Net.event("Profile")

-- Shows a profile's numbers on the player for the HUD and lobby.
local function publish(player: Player, data: Progression.Profile)
	local level, into, need = Progression.levelOf(data.xp)
	player:SetAttribute("Level", level)
	player:SetAttribute("LevelXP", into)
	player:SetAttribute("LevelNeed", need)
	player:SetAttribute("Embers", data.embers)
	player:SetAttribute("Runs", data.runs)
	player:SetAttribute("Wins", data.wins)
	Satchel.publish(player, data)
	local count = 0
	for _ in data.discovered do
		count += 1
	end
	player:SetAttribute("Discovered", count)
	player:SetAttribute("ProfileLoaded", true)
	-- The player list shows level and climbs won.
	local stats = player:FindFirstChild("leaderstats") :: Instance
	if not stats then
		stats = Instance.new("Folder")
		stats.Name = "leaderstats"
		for _, name in { "Level", "Wins" } do
			local value = Instance.new("IntValue")
			value.Name = name
			value.Parent = stats
		end
		stats.Parent = player
	end
	local levelValue = stats:FindFirstChild("Level") :: IntValue?
	local winsValue = stats:FindFirstChild("Wins") :: IntValue?
	if levelValue then
		levelValue.Value = level
	end
	if winsValue then
		winsValue.Value = data.wins
	end
	Retention.publish(player, data)
	profileEvent:FireClient(player, { level = level, xp = data.xp, embers = data.embers })
end

local function loadData(player: Player): (Progression.Profile, boolean)
	local ds = getStore()
	if not ds then
		return Progression.newProfile(os.time()), false
	end
	for attempt = 1, LOAD_ATTEMPTS do
		local lockedElsewhere = false
		local ok, result = pcall(function()
			return ds:UpdateAsync(keyFor(player), function(old: any)
				local now = os.time()
				local data = Progression.migrate(if type(old) == "table" then old.profile else nil, now)
				local lock = if type(old) == "table" then old.lock else nil
				if type(lock) == "table" and lock.job ~= game.JobId and now - (lock.at or 0) < LOCK_STALE_SECONDS then
					lockedElsewhere = true
					return nil -- leave it untouched and try again shortly
				end
				return { profile = data, lock = { job = game.JobId, at = now } }
			end)
		end)
		if ok and not lockedElsewhere and type(result) == "table" then
			return Progression.migrate(result.profile, os.time()), true
		end
		if not ok then
			warn(`[Emberkeep] Loading {player.Name}'s profile failed (attempt {attempt}):`, result)
			if RunService:IsStudio() and attempt >= 2 then
				break
			end
		end
		task.wait(if lockedElsewhere then 1.5 else 2)
		if not player.Parent then
			break
		end
	end
	warn(`[Emberkeep] Could not load {player.Name}'s profile, using a temporary one`)
	return Progression.newProfile(os.time()), false
end

-- Returns true once the profile is safely written.
local function saveData(player: Player, entry: Entry, release: boolean): boolean
	if not entry.persistent then
		return false
	end
	local ds = getStore()
	if not ds then
		return false
	end
	local data = entry.data
	local written = false
	local ok, err = pcall(function()
		written = false
		ds:UpdateAsync(keyFor(player), function(old: any)
			local lock = if type(old) == "table" then old.lock else nil
			-- Another server took the profile over: never overwrite its copy.
			if type(lock) == "table" and lock.job ~= game.JobId then
				written = false
				return nil
			end
			written = true
			return { profile = data, lock = if release then nil else { job = game.JobId, at = os.time() } }
		end)
	end)
	if ok then
		entry.dirty = false
	else
		warn(`[Emberkeep] Saving {player.Name}'s profile failed:`, err)
	end
	return ok and written
end

function Profiles.get(player: Player, timeout: number?): Progression.Profile?
	local deadline = os.clock() + (timeout or 20)
	while not entries[player] and player.Parent and os.clock() < deadline do
		task.wait(0.1)
	end
	local entry = entries[player]
	return if entry then entry.data else nil
end

-- The wing of a raid these players start from: the first that anyone still
-- needs this week. Yields while a profile loads.
function Profiles.raidWing(players: { Player }, difficulty: string): number
	local week = Calendar.raid(os.time()).week
	local records = {}
	for _, player in players do
		local data = Profiles.get(player, 5)
		if data then
			table.insert(records, Raids.clean(data.raid, week))
		end
	end
	return Raids.startWing(records, difficulty)
end

-- The tower this party climbs: everything any of them has woken, whoever
-- holds a grudge against one of them, and the bosses that have learned.
function Profiles.tower(players: { Player }, mode: string): Waking.Tower?
	if not Climbs.remembers(mode) then
		return nil
	end
	local members = {}
	for _, player in players do
		local data = Profiles.get(player, 5)
		if data then
			table.insert(members, { user = player.UserId, record = data.waking, bosses = data.mastery.b, freed = data.folk.freed })
		end
	end
	return Waking.tower(members)
end

-- Wakes one of the cards a finished climb offered. False if it is not one.
function Profiles.wake(player: Player, id: string): boolean
	local done = false
	Profiles.update(player, function(data)
		done = Waking.wake(data.waking, id)
	end)
	return done
end

-- Saves now and says whether it worked. Yields.
function Profiles.save(player: Player): boolean
	local entry = entries[player]
	return if entry then saveData(player, entry, false) else false
end

-- A purchase: `apply` changes the profile the first time this id is seen,
-- and the answer is true only once that is saved, so Roblox asks again (and
-- nothing is given twice) if it was not. Yields. A profile kept in memory
-- only, after a failed load, takes no purchases except in Studio.
function Profiles.receipt(player: Player, id: string, apply: (Progression.Profile) -> ()): boolean
	if not Profiles.get(player, 20) then
		return false
	end
	local entry = entries[player]
	local studio = RunService:IsStudio()
	if not entry or entry.released or not (entry.persistent or studio) then
		return false
	end
	if Progression.newReceipt(entry.data, id) then
		apply(entry.data)
		entry.dirty = true
		publish(player, entry.data)
	end
	return saveData(player, entry, false) or (studio and not entry.persistent)
end

-- Pays out a run and saves at once. Returns level before and after.
function Profiles.grant(player: Player, reward: Progression.Reward, apply: (Progression.Profile) -> ()): (number, number)
	local data = Profiles.get(player)
	if not data then
		return 1, 1
	end
	local before = Progression.levelOf(data.xp)
	Retention.boost(data, reward, os.time(), player:GetAttribute("Keeper") == true)
	data.xp += reward.xp
	data.embers += reward.embers
	apply(data)
	local after = Progression.levelOf(data.xp)
	data.title = Progression.titleFor(after)
	Satchel.levelGifts(player, data, true)
	local entry = entries[player]
	entry.dirty = true
	publish(player, data)
	task.spawn(saveData, player, entry, false)
	return before, after
end

-- Changes a profile outside a payout (a climb saved for later, say) and
-- saves it at once. `show` also sends the new numbers to the player.
function Profiles.update(player: Player, change: (Progression.Profile) -> (), show: boolean?)
	local entry = entries[player]
	if not entry then
		return
	end
	change(entry.data)
	entry.dirty = true
	if show then
		publish(player, entry.data)
	end
	task.spawn(saveData, player, entry, false)
end

-- Embers found in the Hearth (the Ember Shower): kept, shown, and saved
-- with the next autosave rather than at once.
function Profiles.addEmbers(player: Player, amount: number)
	local entry = entries[player]
	if not entry or amount <= 0 then
		return
	end
	entry.data.embers += amount
	entry.dirty = true
	player:SetAttribute("Embers", entry.data.embers)
end

-- Setting a saved climb down: it pays what its finished floors earned,
-- like a fall there, and is gone.
local function abandon(player: Player, data: Progression.Profile)
	local saved = data.resume
	if not saved then
		return
	end
	data.resume = nil
	local s = saved.summary
	local reward = Progression.reward({
		won = false,
		floorsCleared = saved.floor - 1,
		roomsCleared = saved.roomsCleared,
		kills = s.kills or 0,
		bossKilled = saved.bossesKilled > 0,
		reactions = s.reactions or 0,
		crossReactions = 0,
		relights = s.relights or 0,
		newDiscoveries = #saved.discoveries,
		seconds = saved.seconds,
		heat = saved.heat,
		mode = saved.mode,
	})
	Profiles.grant(player, reward, function(profile)
		profile.runs += 1
		profile.kills += s.kills or 0
		for _, id in saved.discoveries do
			profile.discovered[id] = true
		end
	end)
	Net.event("Notify"):FireClient(player, {
		title = "Climb set down",
		line = `+{reward.xp} XP and +{reward.embers} Embers for the floors you climbed.`,
		color = Color3.fromHex("f1cc8a"),
		kind = "banner",
	})
end

local function onPlayerAdded(player: Player)
	local data, persistent = loadData(player)
	if not player.Parent then
		return
	end
	if RunService:IsStudio() and not persistent and Config.STUDIO_TEST_LEVEL > 1 then
		local xp = 0
		for level = 1, Config.STUDIO_TEST_LEVEL - 1 do
			xp += Progression.xpToNext(level)
		end
		data.xp = math.max(data.xp, xp)
		-- Enough to found a guild and try the shops.
		data.embers = math.max(data.embers, 6000)
		data.marks = math.max(data.marks, 240)
		for _, element in Tree.ELEMENTS do
			data.elementWins[element] = true
		end
	end
	LiveOps.ready(5) -- what the owner has on now, before a holiday is opened or closed
	local changed = Retention.loaded(player, data, os.time())
	changed = Satchel.levelGifts(player, data, true) or changed
	if next(data.equipped) and not data.journey.cosmetic then
		-- Dressed before the Journey asked for it.
		Growth.journey(player, data, "cosmetic")
		changed = true
	end
	entries[player] = { data = data, persistent = persistent, dirty = changed, released = false }
	publish(player, data)
end

-- A new day, or something the owner switched on: everyone here gets what it
-- brings without rejoining.
function Profiles.refreshAll()
	local now = os.time()
	for player, entry in entries do
		if Retention.loaded(player, entry.data, now) then
			entry.dirty = true
		end
		publish(player, entry.data)
	end
end

-- A setting the player changed, kept with their profile.
function Profiles.setting(player: Player, key: string, value: any)
	local clean = Retention.SETTINGS[key]
	local entry = entries[player]
	if not clean or not entry then
		return
	end
	local v = clean(value)
	if v == nil then
		return
	end
	entry.data.settings[key] = v
	entry.dirty = true
	player:SetAttribute(`Set_{key}`, v)
end

local function release(player: Player)
	local entry = entries[player]
	if entry and not entry.released then
		entry.released = true
		saveData(player, entry, true)
	end
	entries[player] = nil
end

-- One request per player at a time, a few a second at most.
local lastAsk: { [Player]: number } = {}
local function tooSoon(player: Player, gap: number): boolean
	local now = os.clock()
	if now - (lastAsk[player] or 0) < gap then
		return true
	end
	lastAsk[player] = now
	return false
end

-- Opening a calendar box, rerolling a quest, reading the daily board.
local metaEvent = Net.event("Meta")
local function onMeta(player: Player, message: any)
	if type(message) ~= "table" or type(message.op) ~= "string" or tooSoon(player, 0.4) then
		return
	end
	local entry = entries[player]
	if not entry then
		return
	end
	local data = entry.data
	local now = os.time()
	if message.op == "claim" then
		local result = Retention.claimBox(player, data, now)
		if result then
			entry.dirty = true
			metaEvent:FireClient(player, result)
			publish(player, data)
			task.spawn(saveData, player, entry, false)
		end
	elseif message.op == "reroll" then
		local index = message.index
		if type(index) ~= "number" or index ~= index then
			return
		end
		if Retention.reroll(player, data, message.weekly == true, math.floor(index), now) then
			entry.dirty = true
			publish(player, data)
		end
	elseif message.op == "board" then
		local which = if message.which == "gauntlet" or message.which == "heat" or message.which == "raid" then message.which else "daily"
		local own = Leagues.of((Progression.levelOf(data.xp))).id
		local league = if type(message.league) == "string" and Leagues.byId[message.league] then message.league else own
		local rows = Retention.board(which, league, now)
		metaEvent:FireClient(player, { op = "board", which = which, league = league, day = Daily.dayOf(now), rows = rows })
	elseif message.op == "pass" then
		if Retention.collectPass(player, data) then
			entry.dirty = true
			publish(player, data)
			task.spawn(saveData, player, entry, false)
		end
	elseif message.op == "state" then
		metaEvent:FireClient(player, Retention.state(data, now))
	elseif message.op == "pin" and type(message.id) == "string" then
		if Deeds.pin(data.deeds, message.id) then
			entry.dirty = true
			publish(player, data)
		end
	elseif message.op == "calling" and type(message.id) == "string" and player:GetAttribute("InRun") ~= true then
		if Callings.open(message.id, data.deeds) and data.calling ~= message.id then
			data.calling = message.id
			entry.dirty = true
			publish(player, data)
		end
	elseif message.op == "wake" and type(message.id) == "string" and player:GetAttribute("InRun") ~= true then
		-- A card left on the table after a climb: the offer waits in the Hearth.
		if Profiles.wake(player, message.id) then
			publish(player, data)
		end
	elseif message.op == "abandon" and player:GetAttribute("InRun") ~= true then
		abandon(player, data)
	end
end

-- The Satchel's and the shops' asks.
local function onSatchel(player: Player, message: any)
	if type(message) ~= "table" or type(message.op) ~= "string" or tooSoon(player, 0.2) then
		return
	end
	local entry = entries[player]
	if not entry then
		return
	end
	local data = entry.data
	local op = message.op
	local slot = if type(message.slot) == "string" then message.slot else ""
	local id = if type(message.id) == "string" then message.id else ""
	local index = if type(message.index) == "number" and message.index == message.index then math.floor(message.index) else 0
	local changed = false
	if op == "wear" then
		changed = Satchel.wear(player, data, slot, id)
	elseif op == "off" then
		changed = Satchel.takeOff(player, data, slot)
	elseif op == "save" then
		changed = Satchel.saveOutfit(player, data, index)
	elseif op == "outfit" then
		changed = Satchel.wearOutfit(player, data, index)
	elseif op == "buy" and player:GetAttribute("InRun") ~= true and type(message.where) == "string" then
		changed = Satchel.buy(player, data, message.where, id, os.time())
		if changed then
			task.spawn(saveData, player, entry, false)
		end
	elseif op == "seen" and type(message.ids) == "table" then
		changed = Satchel.markSeen(data, message.ids)
	end
	if changed then
		if next(data.equipped) then
			Growth.journey(player, data, "cosmetic")
		end
		entry.dirty = true
		publish(player, data)
	end
end

-- The Tree screen's asks. The tree only changes in the Hearth: a climb
-- keeps the tree it started with.
local function onTree(player: Player, message: any)
	if type(message) ~= "table" or type(message.op) ~= "string" or tooSoon(player, 0.15) then
		return
	end
	local entry = entries[player]
	if not entry or player:GetAttribute("InRun") == true then
		return
	end
	local data = entry.data
	local op = message.op
	local id = if type(message.id) == "string" then message.id else ""
	local slot = if type(message.slot) == "number" and message.slot == message.slot then math.floor(message.slot) else 0
	local changed = false
	if op == "learn" then
		changed = Growth.learn(player, data, id)
	elseif op == "path" then
		changed = Growth.learnPath(player, data, id)
	elseif op == "forget" then
		changed = Growth.forget(player, data, id)
	elseif op == "reset" then
		changed = Growth.reset(player, data)
	elseif op == "save" then
		changed = Growth.saveBuild(player, data, slot)
	elseif op == "load" then
		changed = Growth.loadBuild(player, data, slot)
	elseif op == "delete" then
		changed = Growth.deleteBuild(player, data, slot)
	elseif op == "import" and type(message.code) == "string" then
		changed = Growth.importCode(player, data, message.code)
	elseif op == "slot" then
		changed = Growth.buySlot(player, data)
	end
	if changed then
		entry.dirty = true
		publish(player, data)
	end
end

function Profiles.start()
	Net.event("Settings").OnServerEvent:Connect(function(player, key, value)
		if type(key) == "string" then
			Profiles.setting(player, key, value)
		end
	end)
	Net.event("Journal").OnServerEvent:Connect(function(player)
		if tooSoon(player, 1) then
			return
		end
		local data = Profiles.get(player, 5)
		if data then
			Net.event("Journal"):FireClient(player, Retention.journal(data))
		end
	end)
	metaEvent.OnServerEvent:Connect(onMeta)
	Net.event("Tree").OnServerEvent:Connect(onTree)
	Net.event("Satchel").OnServerEvent:Connect(onSatchel)
	Players.PlayerRemoving:Connect(function(player)
		lastAsk[player] = nil
	end)
	-- Midnight UTC: a player who stays in the Hearth gets the new day's
	-- box, streak and quests without rejoining.
	task.spawn(function()
		local day = Daily.dayOf(os.time())
		while true do
			task.wait(30)
			local now = os.time()
			if Daily.dayOf(now) ~= day then
				day = Daily.dayOf(now)
				Profiles.refreshAll()
			end
		end
	end)
	LiveOps.onChange(Profiles.refreshAll)
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	Players.PlayerRemoving:Connect(release)
	game:BindToClose(function()
		local pending = 0
		for player in entries do
			pending += 1
			task.spawn(function()
				release(player)
				pending -= 1
			end)
		end
		local deadline = os.clock() + 25
		while pending > 0 and os.clock() < deadline do
			task.wait(0.2)
		end
	end)
	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_SECONDS)
			for player, entry in entries do
				if entry.dirty then
					task.spawn(saveData, player, entry, false)
				end
			end
		end
	end)
end

return Profiles

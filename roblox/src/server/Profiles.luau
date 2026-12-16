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
local Net = require(Shared.Net)
local Progression = require(Shared.Progression)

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
	player:SetAttribute("Title", data.title or Progression.titleFor(level))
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

local function saveData(player: Player, entry: Entry, release: boolean)
	if not entry.persistent then
		return
	end
	local ds = getStore()
	if not ds then
		return
	end
	local data = entry.data
	local ok, err = pcall(function()
		ds:UpdateAsync(keyFor(player), function(old: any)
			local lock = if type(old) == "table" then old.lock else nil
			-- Another server took the profile over: never overwrite its copy.
			if type(lock) == "table" and lock.job ~= game.JobId then
				return nil
			end
			return { profile = data, lock = if release then nil else { job = game.JobId, at = os.time() } }
		end)
	end)
	if ok then
		entry.dirty = false
	else
		warn(`[Emberkeep] Saving {player.Name}'s profile failed:`, err)
	end
end

function Profiles.get(player: Player, timeout: number?): Progression.Profile?
	local deadline = os.clock() + (timeout or 20)
	while not entries[player] and player.Parent and os.clock() < deadline do
		task.wait(0.1)
	end
	local entry = entries[player]
	return if entry then entry.data else nil
end

function Profiles.save(player: Player)
	local entry = entries[player]
	if entry then
		saveData(player, entry, false)
	end
end

-- Pays out a run and saves at once. Returns level before and after.
function Profiles.grant(player: Player, reward: Progression.Reward, apply: (Progression.Profile) -> ()): (number, number)
	local data = Profiles.get(player)
	if not data then
		return 1, 1
	end
	local before = Progression.levelOf(data.xp)
	data.xp += reward.xp
	data.embers += reward.embers
	apply(data)
	local after = Progression.levelOf(data.xp)
	data.title = Progression.titleFor(after)
	local entry = entries[player]
	entry.dirty = true
	publish(player, data)
	task.spawn(saveData, player, entry, false)
	return before, after
end

local function onPlayerAdded(player: Player)
	local data, persistent = loadData(player)
	if not player.Parent then
		return
	end
	entries[player] = { data = data, persistent = persistent, dirty = false, released = false }
	publish(player, data)
end

local function release(player: Player)
	local entry = entries[player]
	if entry and not entry.released then
		entry.released = true
		saveData(player, entry, true)
	end
	entries[player] = nil
end

function Profiles.start()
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

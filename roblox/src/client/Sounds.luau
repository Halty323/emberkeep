--!strict
-- The game's sound effects. They all live in one uploaded file, the sheet
-- (tools/sounds.py makes it, SoundSheet says where each one is), because
-- Roblox limits how many audio files an account may upload. Until it has
-- been uploaded (AssetIds.audio), the nearest of Roblox's built-in sounds
-- stands in, or nothing.
--
-- `play` is heard by this player alone; `at` comes from a place in the
-- world. Both take how loud, against the sound's own level (1), and pitch.

local Debris = game:GetService("Debris")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local AssetIds = require(Shared.AssetIds)
local SoundSheet = require(Shared.SoundSheet)

local Settings = require(script.Parent.Settings)

local Sounds = {}

-- How loud each sits in the mix. Spells come often and close, so they sit
-- well under the rest.
local LEVELS: { [string]: number } = {
	ray = 0.2,
	crack = 0.24,
	conjure = 0.2,
	blast = 0.4,
	hit = 0.22,
	crit = 0.3,
	kill = 0.3,
	hurt = 0.5,
	dash = 0.3,
	reaction = 0.4,
	boss = 0.65,
	fallen = 0.7,
	down = 0.55,
	relight = 0.5,
	coin = 0.28,
	lantern = 0.35,
	door = 0.35,
	gate = 0.5,
	relic = 0.42,
	stair = 0.45,
	curse = 0.5,
	click = 0.25,
	tab = 0.2,
	open = 0.2,
	close = 0.18,
	ember = 0.35,
	call = 0.35,
	notice = 0.3,
	quest = 0.42,
	levelup = 0.55,
	bought = 0.42,
	gift = 0.5,
	victory = 0.65,
	defeat = 0.55,
	break_wood = 0.4,
	door_slam = 0.5,
	door_lock = 0.22,
	mouse = 0.16,
	purr = 0.5,
}
for _, element in { "ember", "frost", "storm", "venom", "radiance", "glass", "wax", "tide" } do
	LEVELS[`cast_{element}`] = 0.2
	LEVELS[`rise_{element}`] = 0.32
end

-- Roblox's own sounds, until the sheet is there: the file and its pitch.
local BUILT_IN = "rbxasset://sounds/"
local SPARE: { [string]: { any } } = {
	cast = { "paintball.wav", 1 },
	rise = { "impact_explosion_03.mp3", 1.4 },
	ray = { "swordslash.wav", 1 },
	crack = { "swordslash.wav", 0.7 },
	blast = { "impact_explosion_03.mp3", 0.9 },
	hit = { "hit.wav", 1 },
	crit = { "hit.wav", 1.25 },
	hurt = { "uuhhh.mp3", 1 },
	dash = { "swoosh.wav", 1.1 },
	reaction = { "impact_explosion_03.mp3", 1 },
	fallen = { "impact_explosion_03.mp3", 0.55 },
	coin = { "electronicpingshort.wav", 1.2 },
	ember = { "electronicpingshort.wav", 1.4 },
	call = { "electronicpingshort.wav", 0.9 },
	bought = { "electronicpingshort.wav", 1 },
	relic = { "unsheath.wav", 1 },
	quest = { "unsheath.wav", 1.2 },
	gift = { "unsheath.wav", 1.3 },
	victory = { "victory.wav", 1 },
	levelup = { "victory.wav", 1.2 },
	click = { "clickfast.wav", 1 },
	tab = { "clickfast.wav", 1.1 },
	close = { "clickfast.wav", 0.9 },
}

local VOICES = 6 -- of one sound at a time
local PLACES = 10 -- sounds in the world at a time
local GAP = 0.05 -- the same sound again this soon is skipped, so chains never roar

-- The takes of each sound: "break_wood_1", "break_wood_2" and so on.
local takes: { [string]: { { number } } } = {}
for name, region in SoundSheet.REGIONS do
	local whole = string.match(name, "^(.-)_%d+$") or name
	takes[whole] = takes[whole] or {}
	table.insert(takes[whole], region)
end

local pool: { [string]: { Sound } } = {}
local last: { [string]: number } = {}
local placed = 0

function Sounds.has(name: string): boolean
	return LEVELS[name] ~= nil and takes[name] ~= nil
end

-- Sets a Sound up to play one take. False if there is nothing to play.
local function load(sound: Sound, name: string, volume: number?, pitch: number?): boolean
	local level, list = LEVELS[name], takes[name]
	if not level or not list then
		return false
	end
	sound.Volume = level * (volume or 1) * Settings.get("volume")
	local speed = pitch or 1
	local sheet = AssetIds.audio.effects
	if sheet then
		local take = list[math.random(#list)]
		sound.SoundId = `rbxassetid://{sheet}`
		sound.PlaybackRegionsEnabled = true
		sound.PlaybackRegion = NumberRange.new(take[1], take[1] + take[2])
		sound.PlaybackSpeed = speed
		return true
	end
	local spare = SPARE[name] or SPARE[string.match(name, "^(%a+)_") or ""]
	if not spare then
		return false
	end
	sound.SoundId = BUILT_IN .. spare[1]
	sound.PlaybackSpeed = speed * spare[2]
	return true
end

local function tooSoon(name: string): boolean
	local now = os.clock()
	if now - (last[name] or -1) < GAP then
		return true
	end
	last[name] = now
	return false
end

function Sounds.play(name: string, volume: number?, pitch: number?)
	if Settings.get("volume") <= 0 or tooSoon(name) then
		return
	end
	local list = pool[name]
	if not list then
		list = {}
		pool[name] = list
	end
	local sound: Sound? = nil
	for _, s in list do
		if not s.Playing then
			sound = s
			break
		end
	end
	if not sound then
		if #list >= VOICES then
			return
		end
		local s = Instance.new("Sound")
		s.Name = name
		s.Parent = SoundService
		table.insert(list, s)
		sound = s
	end
	local s = sound :: Sound
	if load(s, name, volume, pitch) then
		s:Play()
	end
end

function Sounds.at(name: string, position: Vector3, volume: number?, pitch: number?)
	if Settings.get("volume") <= 0 or placed >= PLACES or tooSoon(name) then
		return
	end
	local spot = Instance.new("Attachment")
	spot.WorldPosition = position
	local sound = Instance.new("Sound")
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = 14
	sound.RollOffMaxDistance = 110
	if not load(sound, name, volume, pitch) then
		return
	end
	sound.Parent = spot
	spot.Parent = Workspace.Terrain
	placed += 1
	sound:Play()
	local take = takes[name][1]
	local length = math.max(1, take[2] / sound.PlaybackSpeed + 0.5)
	Debris:AddItem(spot, length)
	task.delay(length, function()
		placed -= 1
	end)
end

return Sounds

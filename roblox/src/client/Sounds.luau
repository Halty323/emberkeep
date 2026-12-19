--!strict
-- Placeholder sounds from Roblox's built-in library (rbxasset://sounds).
-- Swap the ids for uploaded audio when the real sound set is made; a
-- missing file only logs a warning in Studio.

local SoundService = game:GetService("SoundService")

local Settings = require(script.Parent.Settings)

local Sounds = {}

local IDS: { [string]: string } = {
	cast = "rbxasset://sounds/paintball.wav",
	ray = "rbxasset://sounds/swordslash.wav",
	hit = "rbxasset://sounds/hit.wav",
	hurt = "rbxasset://sounds/uuhhh.mp3",
	reaction = "rbxasset://sounds/impact_explosion_03.mp3",
	coin = "rbxasset://sounds/electronicpingshort.wav",
	dash = "rbxasset://sounds/swoosh.wav",
	relic = "rbxasset://sounds/unsheath.wav",
	victory = "rbxasset://sounds/victory.wav",
	click = "rbxasset://sounds/clickfast.wav",
}

local pool: { [string]: { Sound } } = {}

function Sounds.play(name: string, volume: number?, pitch: number?)
	local id = IDS[name]
	if not id then
		return
	end
	local list = pool[name]
	if not list then
		list = {}
		pool[name] = list
	end
	local sound: Sound? = nil
	for _, s in list do
		if not s.IsPlaying then
			sound = s
			break
		end
	end
	if not sound then
		if #list >= 6 then
			return
		end
		local s = Instance.new("Sound")
		s.SoundId = id
		s.Parent = SoundService
		table.insert(list, s)
		sound = s
	end
	local s = sound :: Sound
	s.Volume = (volume or 0.5) * Settings.get("volume")
	s.PlaybackSpeed = pitch or 1
	s:Play()
end

return Sounds

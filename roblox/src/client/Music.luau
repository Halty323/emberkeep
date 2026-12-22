--!strict
-- The music: one loop at a time, chosen by where the player is, fading from
-- one to the next. The loops are original (tools/sounds.py). A loop that
-- has not been uploaded yet is simply silent.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local AssetIds = require(ReplicatedStorage:WaitForChild("Shared").AssetIds)

local Settings = require(script.Parent.Settings)

local Music = {}

local LEVEL = 0.32
local FADE = 2.5
local HIGH_FLOOR = 5 -- the upper tower begins here

export type Place = {
	inRun: boolean,
	mode: string?,
	raid: boolean,
	boss: boolean,
	floor: number,
	over: boolean, -- the results are up
}

-- Which loop suits a place, or nil for quiet.
function Music.pick(place: Place): string?
	if not place.inRun or place.mode == "yard" then
		return "hearth"
	elseif place.over then
		return nil
	elseif place.boss then
		return "boss"
	elseif place.raid then
		return "raid"
	end
	return if place.floor >= HIGH_FLOOR then "summit" else "climb"
end

local player = Players.LocalPlayer
local loops: { [string]: Sound } = {}
local now: string? = nil

local function level(): number
	return LEVEL * Settings.get("music")
end

local function loopOf(name: string): Sound?
	local id = AssetIds.audio[name]
	if not id then
		return nil
	end
	if not loops[name] then
		local sound = Instance.new("Sound")
		sound.Name = `Music_{name}`
		sound.SoundId = `rbxassetid://{id}`
		sound.Looped = true
		sound.Volume = 0
		sound.Parent = SoundService
		loops[name] = sound
	end
	return loops[name]
end

local function fade(sound: Sound, to: number)
	TweenService:Create(sound, TweenInfo.new(FADE, Enum.EasingStyle.Sine), { Volume = to }):Play()
end

local function change(name: string?)
	if name == now then
		return
	end
	local old = now and loops[now]
	now = name
	if old then
		fade(old, 0)
		task.delay(FADE + 0.1, function()
			if now ~= string.sub(old.Name, 7) then
				old:Stop()
			end
		end)
	end
	local sound = name and loopOf(name)
	if sound then
		if not sound.Playing then
			sound:Play()
		end
		fade(sound, level())
	end
end

function Music.start()
	local runState = ReplicatedStorage:WaitForChild("RunState")
	local function refresh()
		change(Music.pick({
			inRun = player:GetAttribute("InRun") == true,
			mode = runState:GetAttribute("Mode"),
			raid = runState:GetAttribute("Raid") ~= nil,
			boss = runState:GetAttribute("BossName") ~= nil,
			floor = runState:GetAttribute("FloorNumber") or 1,
			over = runState:GetAttribute("Phase") == "results",
		}))
	end
	for _, name in { "Mode", "Raid", "BossName", "FloorNumber", "Phase" } do
		runState:GetAttributeChangedSignal(name):Connect(refresh)
	end
	player:GetAttributeChangedSignal("InRun"):Connect(refresh)
	refresh()
	Settings.watch("music", function()
		local sound = now and loops[now]
		if sound then
			sound.Volume = level()
		end
	end)
end

return Music

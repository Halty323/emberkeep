--!strict
-- The player's saved settings, read from the attributes the server sets
-- from their profile (Set_shake, Set_volume...), and changed through the
-- Settings remote. A change shows at once; the server keeps it.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)

local Settings = {}

local player = Players.LocalPlayer

Settings.DEFAULTS = {
	shake = true,
	numbers = true,
	volume = 1,
	music = 0.7,
	sensitivity = 1,
} :: { [string]: any }

function Settings.get(key: string): any
	local value = player:GetAttribute(`Set_{key}`)
	if value == nil then
		return Settings.DEFAULTS[key]
	end
	return value
end

function Settings.set(key: string, value: any)
	player:SetAttribute(`Set_{key}`, value)
	Net.event("Settings"):FireServer(key, value)
end

-- Calls `fn` now and whenever the setting changes.
function Settings.watch(key: string, fn: (any) -> ())
	fn(Settings.get(key))
	player:GetAttributeChangedSignal(`Set_{key}`):Connect(function()
		fn(Settings.get(key))
	end)
end

return Settings

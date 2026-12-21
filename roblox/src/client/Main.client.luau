--!strict
-- Emberkeep's client entry point.

local Players = game:GetService("Players")

local Callouts = require(script.Parent.Callouts)
local CameraController = require(script.Parent.CameraController)
local Controls = require(script.Parent.Controls)
local Hud = require(script.Parent.Hud)
local MapView = require(script.Parent.MapView)
local Markers = require(script.Parent.Markers)
local MenuBar = require(script.Parent.MenuBar)
local Menus = require(script.Parent.Menus)
local MetaState = require(script.Parent.MetaState)
local Pickups = require(script.Parent.Pickups)
local SpellFx = require(script.Parent.SpellFx)
local Panel = require(script.Parent.Panels.Panel)
local ClimbPanel = require(script.Parent.Panels.ClimbPanel)
local EventsPanel = require(script.Parent.Panels.EventsPanel)
local MorePanel = require(script.Parent.Panels.MorePanel)
local QuestsPanel = require(script.Parent.Panels.QuestsPanel)
local TreePanel = require(script.Parent.Panels.TreePanel)

local player = Players.LocalPlayer

-- Anything on screen that wants the cursor and the player's hands.
local function busy(): boolean
	return Menus.isOpen() or Panel.isOpen() or MapView.isOpen() or Callouts.isChatOpen()
end

Menus.start()
Panel.start()
CameraController.setCursorCheck(busy)
Controls.setBlockedCheck(busy)
CameraController.start()
SpellFx.setHurtHandler(Hud.flashHurt)
SpellFx.start()
Controls.start()
Pickups.start()
Hud.start()
Markers.start()
MapView.start()
MetaState.start()
Callouts.start()
MorePanel.start()

-- The menu bar, in the order the plan gives (later updates add the Tree,
-- the Satchel, the Shop and Guilds between these).
MenuBar.add({ key = "climb", label = "Climb", order = 10, open = ClimbPanel.open })
MenuBar.add({
	key = "tree",
	label = "Tree",
	order = 20,
	color = Color3.fromHex("ffb14e"),
	open = function()
		TreePanel.open()
	end,
	dot = function()
		return (player:GetAttribute("Level") or 1) >= 2 and TreePanel.freePoints() > 0
	end,
})
MenuBar.add({
	key = "quests",
	label = "Quests",
	order = 40,
	color = Color3.fromHex("b7ddc0"),
	open = function()
		QuestsPanel.open()
	end,
	dot = function()
		return MetaState.waiting().quests == true
	end,
})
MenuBar.add({ key = "events", label = "Events", order = 50, color = Color3.fromHex("9fd3ff"), open = EventsPanel.open })
MenuBar.add({
	key = "more",
	label = "More",
	order = 90,
	color = Color3.fromHex("c4bda7"),
	open = function()
		MorePanel.open()
	end,
})
MenuBar.setBlockedCheck(Menus.isOpen)
MenuBar.start(function()
	MorePanel.open(2)
end)

-- Open screens redraw when what they show changes.
MetaState.changed:Connect(function()
	local key = Panel.current()
	if key == "quests" or key == "events" or key == "climb" or key == "tree" then
		Panel.refresh()
	end
	MenuBar.refresh()
end)
for _, name in { "HeatChoice", "HeatUnlocked", "Level" } do
	player:GetAttributeChangedSignal(name):Connect(function()
		local key = Panel.current()
		if key == "climb" or key == "tree" then
			Panel.refresh()
		end
	end)
end

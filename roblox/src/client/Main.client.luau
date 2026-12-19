--!strict
-- Emberkeep's client entry point.

local CameraController = require(script.Parent.CameraController)
local Controls = require(script.Parent.Controls)
local Hud = require(script.Parent.Hud)
local Markers = require(script.Parent.Markers)
local Menus = require(script.Parent.Menus)
local Pickups = require(script.Parent.Pickups)
local SpellFx = require(script.Parent.SpellFx)

Menus.start()
CameraController.setCursorCheck(Menus.isOpen)
Controls.setBlockedCheck(Menus.isOpen)
CameraController.start()
SpellFx.setHurtHandler(Hud.flashHurt)
SpellFx.start()
Controls.start()
Pickups.start()
Hud.start()
Markers.start()

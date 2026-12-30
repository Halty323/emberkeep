--!strict
-- Emberkeep's server entry point. One place plays two parts:
--   * a public server is the Hearth (the lobby with queue pads), and so is
--     a private server a player owns: their Private Hearth;
--   * a reserved server, made by a queue pad, is one party's climb.
-- In Studio there is no teleporting, so the Hearth starts the climb in the
-- same server, built away from the lobby, and sends players back after.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Events = require(script.Parent.Events)
local Growth = require(script.Parent.Growth)
local GuildChat = require(script.Parent.GuildChat)
local GuildHall = require(script.Parent.GuildHall)
local Links = require(script.Parent.Links)
local Lobby = require(script.Parent.Lobby)
local Looks = require(script.Parent.Looks)
local Profiles = require(script.Parent.Profiles)
local RunDirector = require(script.Parent.Run.RunDirector) :: any
local Social = require(script.Parent.Social)
local Store = require(script.Parent.Store)
local Teleport = require(script.Parent.Teleport)

Players.CharacterAutoLoads = true
Events.start()
Profiles.start()
Looks.start()
Store.start()
Links.start()
GuildHall.start({ get = Profiles.get, update = Profiles.update, journey = Growth.journey })
GuildChat.start()
Events.follow({ get = Profiles.get, update = Profiles.update }, not Teleport.isRunServer(), GuildHall.nightOf)

if Teleport.isRunServer() then
	RunDirector.bindRemotes(nil)
	RunDirector.serveReserved()
	print("[Emberkeep] Climb server ready")
elseif RunService:IsStudio() then
	RunDirector.bindRemotes(Lobby.returnPlayer)
	Lobby.start(function(players, seed, opts)
		if RunDirector.current() then
			return false -- one test climb at a time in Studio
		end
		RunDirector.start(players, seed, {
			studio = true,
			heat = opts.heat,
			daily = opts.daily,
			mode = opts.mode,
			gentle = opts.gentle,
			twists = opts.twists,
			resume = opts.resume,
			floor = opts.floor,
			tower = opts.tower,
			party = #players,
		})
		return true
	end)
	Social.start(Lobby.launch, RunDirector.addGuest, Profiles.raidWing)
	print("[Emberkeep] Studio: the Hearth starts climbs in this server")
else
	RunDirector.bindRemotes(nil)
	Lobby.start(Lobby.teleportLauncher)
	Social.start(Lobby.launch, nil, Profiles.raidWing)
	print("[Emberkeep] Hearth server ready")
end

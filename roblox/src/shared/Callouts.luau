--!strict
-- Pings and quick chat in a climb: a way to talk to a party without
-- typing. Every line is one of ours, so nothing needs filtering, and a
-- player on a phone can say "Rekindle me!" with one tap.
--
-- Ping: G (gamepad d-pad up, touch PING) marks what the crosshair is on:
-- a foe, a pickup or treasure, or just a spot. Quick chat: T (gamepad
-- d-pad left, touch CHAT) opens the lines; 1 to 8 or a tap says one.

local Callouts = {}

export type Phrase = { id: string, text: string, color: Color3 }
export type PingKind = { id: string, label: string, color: Color3 }

local WARM = Color3.fromHex("f1cc8a")
local HELP = Color3.fromHex("e07a5f")
local KIND = Color3.fromHex("b7ddc0")

Callouts.PHRASES = {
	{ id = "help", text = "Help!", color = HELP },
	{ id = "rekindle", text = "Rekindle me!", color = HELP },
	{ id = "wait", text = "Wait for me", color = WARM },
	{ id = "ahead", text = "Go on ahead", color = WARM },
	{ id = "coming", text = "On my way", color = WARM },
	{ id = "ready", text = "Ready", color = KIND },
	{ id = "nice", text = "Nice one!", color = KIND },
	{ id = "thanks", text = "Thanks!", color = KIND },
} :: { Phrase }

Callouts.PINGS = {
	spot = { id = "spot", label = "Here", color = WARM },
	foe = { id = "foe", label = "Foe", color = HELP },
	loot = { id = "loot", label = "Loot", color = Color3.fromHex("ffe27a") },
	way = { id = "way", label = "This way", color = Color3.fromHex("9fd3ff") },
} :: { [string]: PingKind }

Callouts.PING_SECONDS = 5
Callouts.SAY_SECONDS = 3.5
Callouts.BURST = 3 -- callouts allowed...
Callouts.BURST_SECONDS = 4 -- ...in this many seconds

-- A player's recent callout times, trimmed; true if one more is allowed.
function Callouts.allow(times: { number }, now: number): boolean
	for i = #times, 1, -1 do
		if now - times[i] > Callouts.BURST_SECONDS then
			table.remove(times, i)
		end
	end
	if #times >= Callouts.BURST then
		return false
	end
	table.insert(times, now)
	return true
end

return Callouts

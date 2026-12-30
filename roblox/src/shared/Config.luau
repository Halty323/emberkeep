--!strict
-- Tunables in one place. Distances are studs; the Godot game used metres,
-- and STUDS_PER_METRE converts its numbers (a Roblox avatar is about 5 studs).

local Config = {}

Config.STUDS_PER_METRE = 3.4

-- The tower
Config.CELL = 48 -- a room cell is CELL x CELL studs
Config.WALL_HEIGHT = 18
Config.WALL_THICKNESS = 2
Config.DOOR_WIDTH = 12
Config.DOOR_HEIGHT = 13
Config.FLOOR_ORIGIN = Vector3.new(0, 0, 3000) -- where a run's floor is built
Config.ROOMS_PER_FLOOR = 7 -- plus one on floors 3 and up (design doc: 7 to 8)

-- Party
Config.MAX_PARTY = 4
Config.QUEUE_SECONDS = 15
Config.PARTY_FOE_COUNT = 0.35 -- +35% foes per extra player
Config.PARTY_FOE_HEALTH = 0.3 -- +30% foe health per extra player
Config.RAID_BOSS_HEALTH = 2 -- a raid boss's health for each climber
Config.RAID_FOE_HEALTH = 1.5 -- and how much sturdier its other foes are
Config.REKINDLE_SECONDS = 3
Config.REKINDLE_RANGE = 9

-- The player
Config.WALK_SPEED = 18
Config.START_HALF_HEARTS = 6
Config.START_COINS = 4
Config.START_BOMBS = 1 -- one bomb to find the first floor's secret with
Config.HURT_GRACE = 1.0 -- seconds of invulnerability after a hit
Config.DASH_SPEED = 85
Config.DASH_TIME = 0.17
Config.DASH_COOLDOWN = 1.1
Config.DASH_GRACE = 0.3
Config.SPARK_CATCH_RANGE = 6
Config.MAX_SPARKS = 3

-- Kindle: quick kills stoke your flame, one hit gutters it (scripts/main.gd)
Config.KINDLE_STEPS = { 3, 6, 10 }
Config.KINDLE_DAMAGE = { 1.0, 1.15, 1.3, 1.5 }
Config.KINDLE_FADE_AFTER = 3.5
Config.KINDLE_MAX = 12

-- Light
Config.LANTERN_REACH = 17 -- foes inside a burning lantern's pool are exposed
Config.EXPOSED_DAMAGE = 1.25

-- Spells
Config.SHOT_LIFETIME = 1.15 -- seconds, times the range stat
Config.RAY_REACH = 95
Config.HOSTILE_SHOT_SPEED = 5.0 * 3.4
Config.MAX_FRIENDLY_SHOTS = 260
Config.AIM_ASSIST_DEGREES = 6

-- Foes
Config.FOE_SPAWN_GRACE = 0.8
Config.FOE_FLOOR_HEALTH = 0.3 -- +30% health a floor
Config.FOE_FLOOR_SPEED = 0.08
Config.REACTION_MEMORY = 4
Config.REACTION_COOLDOWN = 1
Config.BOSS_REACTION_COOLDOWN = 2

-- Results
Config.RESULTS_SECONDS = 90 -- time to choose what wakes, a line for the shelf, and to read the rest

-- Studio testing: a profile kept only in memory (API access off) starts at
-- this level, with a win in every element, 6,000 Embers and 240 Marks, so
-- the Ember Tree's later rings, Oaths, guilds and the shops can be tried at
-- once. 0 or 1 plays as a new player.
Config.STUDIO_TEST_LEVEL = 0

-- Studio testing: the Hearth's hourly happenings without waiting for the
-- hour. "shower" moves the clock so the Ember Shower starts 15 seconds in;
-- "pedlar" brings the Wandering Pedlar 15 seconds in; "real" keeps UTC.
-- Published servers always keep UTC.
Config.STUDIO_CLOCK = "shower"

-- Studio testing: treat every test player as a Roblox friend, so a local
-- server with two players can try invites, joining a climb and the friend
-- bonus. Published servers always ask Roblox.
Config.STUDIO_FRIENDS = true

-- Studio testing: lets one player start a raid, whose doors otherwise take
-- two. What needs a second pair of hands is easier with nobody there.
-- Published servers always ask for two.
Config.STUDIO_SOLO_RAID = true

-- Studio testing: what the calendar is told, as if the owner had typed it
-- after /live. "" follows the real date. "holiday thaw" or "kindling on"
-- lets either be tried on any day.
Config.STUDIO_LIVE = ""

-- Roblox notifications (README, "Reminders"): the ids of the
-- notification strings made in Creator Hub. Empty sends nothing.
Config.NOTIFICATIONS = {
	daily = "", -- "Your daily climb is ready. A new tower waits."
	streak = "", -- "Your {days}-day streak ends tonight. Come and keep it lit."
	raid = "", -- "Your guild's raid begins in an hour." May stay empty on its own.
}

-- Hearth Keeper (README, "Shop"): the subscription's id from Creator Hub,
-- which starts with EXP-. Empty leaves it out of the shop.
Config.KEEPER_SUBSCRIPTION = ""

-- The last moment the Founder's Pack is offered: 1 April 2027, 00:00 UTC.
-- Take the pass off sale in Creator Hub around then too.
Config.FOUNDER_ENDS = 1806537600

-- Offers in the Shop's Support tab that need a setting in Creator Hub
-- first: private servers switched on, and rewarded video ads allowed.
Config.PRIVATE_HEARTHS = false
Config.REWARDED_ADS = false
Config.ROBLOX_PLUS = true -- the offer of Roblox's own membership

-- Studio testing: Robux purchases that have no id yet are given for free,
-- so the shop can be tried. Published servers never do this.
Config.STUDIO_FREE_SHOP = true

return Config

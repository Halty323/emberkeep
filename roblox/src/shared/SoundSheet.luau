--!strict
-- Made by tools/sounds.py: where each effect is in the sheet
-- (assets/audio/effects.ogg), as its start and length in seconds, and how
-- long each piece of music is. Names ending in a number are takes of one
-- sound. Do not edit by hand.

local SoundSheet = {}

SoundSheet.REGIONS = {
	cast_ember = { 0.1200, 0.2400 },
	cast_frost = { 0.4800, 0.2800 },
	cast_storm = { 0.8800, 0.2000 },
	cast_venom = { 1.2000, 0.2400 },
	cast_radiance = { 1.5600, 0.3400 },
	cast_glass = { 2.0200, 0.2400 },
	cast_wax = { 2.3800, 0.2200 },
	cast_tide = { 2.7200, 0.2600 },
	ray = { 3.1000, 0.3400 },
	crack = { 3.5600, 0.4200 },
	conjure = { 4.1000, 0.2000 },
	rise_ember = { 4.4200, 0.5500 },
	rise_frost = { 5.0900, 0.5000 },
	rise_storm = { 5.7100, 0.8000 },
	rise_venom = { 6.6300, 0.6500 },
	rise_radiance = { 7.4000, 0.9000 },
	rise_glass = { 8.4200, 0.5500 },
	rise_wax = { 9.0900, 0.6000 },
	rise_tide = { 9.8100, 0.6000 },
	blast = { 10.5300, 0.9000 },
	hit = { 11.5500, 0.1000 },
	crit = { 11.7700, 0.2200 },
	kill = { 12.1100, 0.2400 },
	hurt = { 12.4700, 0.3000 },
	dash = { 12.8900, 0.2400 },
	reaction = { 13.2500, 0.9000 },
	boss = { 14.2700, 3.4000 },
	fallen = { 17.7900, 2.6000 },
	down = { 20.5100, 1.3000 },
	relight = { 21.9300, 1.4800 },
	coin = { 23.5300, 0.2400 },
	lantern = { 23.8900, 0.8600 },
	door = { 24.8700, 0.3000 },
	gate = { 25.2900, 1.2000 },
	relic = { 26.6100, 1.3000 },
	stair = { 28.0300, 2.0000 },
	curse = { 30.1500, 1.1000 },
	click = { 31.3700, 0.0600 },
	tab = { 31.5500, 0.0700 },
	open = { 31.7400, 0.1300 },
	close = { 31.9900, 0.1100 },
	ember = { 32.2200, 0.3000 },
	call = { 32.6400, 0.3500 },
	notice = { 33.1100, 0.9000 },
	quest = { 34.1300, 1.4000 },
	levelup = { 35.6500, 2.4000 },
	bought = { 38.1700, 0.5000 },
	gift = { 38.7900, 1.6000 },
	victory = { 40.5100, 4.0000 },
	defeat = { 44.6300, 3.6000 },
	break_wood_1 = { 48.3500, 0.3101 },
	break_wood_2 = { 48.7801, 0.3101 },
	break_wood_3 = { 49.2102, 0.3101 },
	door_slam_1 = { 49.6404, 0.3101 },
	door_slam_2 = { 50.0705, 0.3101 },
	door_lock_1 = { 50.5007, 0.3564 },
	door_lock_2 = { 50.9770, 0.2040 },
	mouse = { 51.3010, 0.2000 },
	purr = { 51.6210, 1.8000 },
} :: { [string]: { number } }

SoundSheet.MUSIC = {
	hearth = 93.913,
	climb = 87.273,
	summit = 76.800,
	boss = 69.565,
	raid = 87.273,
} :: { [string]: number }

return SoundSheet

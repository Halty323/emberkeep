-- Unit tests for the pure shared modules, run outside Roblox with Lune:
--
--     lune run tests/run.luau        (from the roblox/ folder)
--
-- The shared modules use require(script.Parent.X) like any Roblox module,
-- so this file gives each one a stand-in `script` whose Parent finds its
-- siblings, and Roblox datatypes (Color3, Vector3, Enum) from @lune/roblox.
-- It also compiles every .luau file in src/ to catch syntax errors.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local SHARED = "src/shared"

-- Module loading -------------------------------------------------------------

local loaded: { [string]: any } = {}
local folder = {}
local load: (name: string) -> any

local function fakeScript(name: string)
	return { Name = name, Parent = folder, __module = name }
end

-- Lune's file calls cannot run inside a metamethod, so list the folder now.
for _, entry in fs.readDir(SHARED) do
	local name = string.match(entry, "^(.+)%.luau$")
	if name then
		folder[name] = fakeScript(name)
	end
end

local function fakeRequire(target: any)
	if type(target) == "table" and target.__module then
		return load(target.__module)
	end
	return require(target)
end

function load(name: string): any
	if loaded[name] == nil then
		local source = fs.readFile(`{SHARED}/{name}.luau`)
		local env = {
			script = fakeScript(name),
			require = fakeRequire,
			Color3 = roblox.Color3,
			Vector3 = roblox.Vector3,
			Enum = roblox.Enum,
		}
		local chunk = luau.load(source, { debugName = name, environment = env })
		loaded[name] = chunk()
	end
	return loaded[name]
end

-- A tiny test harness ---------------------------------------------------------

local passed, failed = 0, 0

-- "3/4" runs the third of four shares, so shares can run side by side; any
-- other word runs the tests with it in their name.
local asked = require("@lune/process").args[1]
local share, shares = string.match(asked or "", "^(%d+)/(%d+)$")
local turn = 0
local function test(name: string, body: () -> ())
	turn += 1
	if share then
		if turn % tonumber(shares) ~= tonumber(share) % tonumber(shares) then
			return
		end
	elseif asked and not string.find(name, asked, 1, true) then
		return
	end
	local ok, problem = pcall(body)
	if ok then
		passed += 1
	else
		failed += 1
		print(`FAIL  {name}\n      {problem}`)
	end
end

local function check(condition: any, message: string)
	if not condition then
		error(message, 2)
	end
end

local function equal(actual: any, expected: any, message: string)
	if actual ~= expected then
		error(`{message}: expected {tostring(expected)}, got {tostring(actual)}`, 2)
	end
end

-- Compile every source file ----------------------------------------------------

local function walk(dir: string, into: { string })
	for _, entry in fs.readDir(dir) do
		local path = `{dir}/{entry}`
		if fs.isDir(path) then
			walk(path, into)
		elseif string.match(entry, "%.luau$") then
			table.insert(into, path)
		end
	end
	return into
end

test("every source file compiles", function()
	local files = walk("src", {})
	check(#files > 20, `expected the whole project, found {#files} files`)
	for _, path in files do
		local ok, problem = pcall(luau.compile, fs.readFile(path))
		check(ok, `{path}: {problem}`)
	end
end)

-- Rng --------------------------------------------------------------------------

local Rng = load("Rng")

test("Rng.hash matches the Godot game's FNV-1a", function()
	-- Reference values from Content.stable_hash's algorithm.
	equal(Rng.hash(""), 2166136261, "empty string")
	equal(Rng.hash("a"), 3826002220, "'a'")
	equal(Rng.hash("forge:2:12345:0:1"), 2067544782, "forge id")
	equal(Rng.hash("floor:777:1"), 1190218953, "floor id")
end)

test("Rng is deterministic and stays in range", function()
	local a, b = Rng.derive("test", 42), Rng.derive("test", 42)
	for _ = 1, 1000 do
		local x = a:next()
		equal(x, b:next(), "same seed, same numbers")
		check(x >= 0 and x < 1, `float out of range: {x}`)
		local n = a:int(3, 7)
		b:int(3, 7)
		check(n >= 3 and n <= 7 and n == math.floor(n), `int out of range: {n}`)
	end
	check(Rng.derive("test", 43):next() ~= Rng.derive("test", 42):next(), "different seeds should differ")
end)

test("Rng.shuffle keeps every item", function()
	local list = { 1, 2, 3, 4, 5, 6, 7, 8 }
	local shuffled = Rng.new(9):shuffle(table.clone(list))
	table.sort(shuffled)
	for i, v in list do
		equal(shuffled[i], v, "item kept")
	end
end)

-- FloorGen ---------------------------------------------------------------------

local FloorGen = load("FloorGen")
local Items = load("Items")

test("FloorGen builds valid floors for 500 seeds", function()
	local fallbacks = 0
	for seed = 1, 500 do
		local plan = FloorGen.generate(seed * 7919, 1)
		local problems = FloorGen.validate(plan)
		check(#problems == 0, `seed {seed * 7919}: {table.concat(problems, "; ")}`)
		if plan.fallback then
			fallbacks += 1
		end
		local relicRooms = 0
		for _, room in plan.rooms do
			if room.awardsRelic then
				relicRooms += 1
				equal(room.type, "combat", "the relic room is a fight")
			end
		end
		equal(relicRooms, 1, `seed {seed}: one fight awards a relic`)
	end
	check(fallbacks < 25, `too many fallback layouts: {fallbacks} of 500`)
end)

test("FloorGen doorways have one id from either side (no sealed doorways)", function()
	local dirs = { { x = 1, z = 0 }, { x = -1, z = 0 }, { x = 0, z = 1 }, { x = 0, z = -1 } }
	for seed = 1, 300 do
		local plan = FloorGen.generate(seed * 104729, 1)
		-- Walk every room edge the way the world builder does.
		for id, room in plan.rooms do
			for _, c in room.cells do
				for _, d in dirs do
					local neighbour = plan.owners[FloorGen.key(c.x + d.x, c.z + d.z)]
					if neighbour and neighbour ~= id then
						local here = FloorGen.portalId(c, d)
						-- The opposite direction as written in the table, as the
						-- world builder sees it from the neighbouring room.
						local back
						for _, o in dirs do
							if o.x == -d.x and o.z == -d.z then
								back = o
							end
						end
						local there = FloorGen.portalId({ x = c.x + d.x, z = c.z + d.z }, back)
						equal(here, there, `seed {seed}: doorway id differs by side`)
					end
				end
			end
			for _, pid in room.portals do
				check(plan.portals[pid], `seed {seed}: room {id} lists unknown doorway {pid}`)
			end
		end
		-- Every doorway, looked up from the room on its far side, is found.
		for pid, portal in plan.portals do
			local far = { x = portal.cell.x + portal.dir.x, z = portal.cell.z + portal.dir.z }
			local back
			for _, o in dirs do
				if o.x == -portal.dir.x and o.z == -portal.dir.z then
					back = o
				end
			end
			equal(FloorGen.portalId(far, back), pid, `seed {seed}: doorway seen from its far side`)
		end
		local start = plan.rooms[FloorGen.key(0, 0)]
		check(#start.portals >= 1, `seed {seed}: the start room has no way out`)
	end
	check(not string.find(FloorGen.portalId({ x = 0, z = 0 }, { x = 0, z = -1 }), "-0", 1, true), "doorway ids never contain -0")
end)

test("FloorGen is deterministic", function()
	local a, b = FloorGen.generate(123456, 1), FloorGen.generate(123456, 1)
	equal(#a.order, #b.order, "room count")
	for i, id in a.order do
		equal(b.order[i], id, "room order")
		equal(a.rooms[id].type, b.rooms[id].type, "room type")
		equal(a.rooms[id].template, b.rooms[id].template, "room template")
	end
	equal(a.twist, b.twist, "twist")
end)

test("FloorGen puts the boss deepest among dead ends", function()
	for seed = 1, 100 do
		local plan = FloorGen.generate(seed, 1)
		local depth = FloorGen.distances(plan)
		local bossDepth
		for id, room in plan.rooms do
			if room.type == "boss" then
				bossDepth = depth[id]
			end
		end
		check(bossDepth and bossDepth >= 2, `seed {seed}: boss too close to the start ({bossDepth})`)
	end
end)

test("Some first floors get a twist, not all", function()
	local twisted = 0
	for seed = 1, 400 do
		if FloorGen.generate(seed, 1).twist then
			twisted += 1
		end
	end
	check(twisted > 60 and twisted < 220, `about 35% expected, got {twisted} of 400`)
end)

test("FloorGen builds valid floors on every floor of the climb", function()
	for seed = 1, 200 do
		for number = 1, 5 do
			local plan = FloorGen.generate(seed * 6151, number)
			local problems = FloorGen.validate(plan)
			check(#problems == 0, `seed {seed * 6151} floor {number}: {table.concat(problems, "; ")}`)
			local rests, bosses = 0, 0
			for _, room in plan.rooms do
				if room.type == "rest" then
					rests += 1
				elseif room.type == "boss" then
					bosses += 1
				end
			end
			equal(rests, 1, `seed {seed} floor {number}: one rest room`)
			equal(bosses, 1, `seed {seed} floor {number}: one boss`)
		end
	end
end)

-- Floors -------------------------------------------------------------------------

local Floors = load("Floors")
local SharedFoes = load("Foes")

test("Floors.climb: five floors, no theme twice, bands in order", function()
	local seen = {}
	for seed = 1, 400 do
		local climb = Floors.climb(seed)
		equal(#climb.themes, Floors.FLOORS, "five themes")
		local used = {}
		for depth, id in climb.themes do
			local floor = Floors.byId[id]
			check(floor, `unknown theme {id}`)
			equal(floor.band, Floors.BANDS[depth], `seed {seed} floor {depth}: band`)
			check(not used[id], `seed {seed}: theme {id} twice`)
			used[id] = true
			seen[id] = true
		end
		local twists = {}
		for depth, id in climb.twists do
			if id ~= "" then
				local twist = Floors.twistById[id]
				check(twist, `unknown twist {id}`)
				check(depth >= twist.minDepth, `twist {id} too shallow`)
				check(not twists[id], `seed {seed}: twist {id} twice`)
				check(not table.find(Floors.byId[climb.themes[depth]].excludeTwists, id), `twist {id} on a theme that excludes it`)
				twists[id] = true
			else
				check(depth == 1, `seed {seed}: floor {depth} has no twist`)
			end
		end
	end
	for _, floor in Floors.list do
		check(seen[floor.id], `theme {floor.id} never appears in 400 climbs`)
	end
end)

test("Every foe a floor names exists, and has server behaviour", function()
	local specs = ""
	for _, name in { "Classic", "Theme", "Bosses", "Yard", "Raid", "Champions", "Woken", "Others", "Upper", "Stage", "Sky" } do
		specs ..= fs.readFile(`src/server/Run/Kinds/{name}.luau`)
	end
	for _, floor in Floors.byId do
		check(SharedFoes[floor.boss.kind] and SharedFoes[floor.boss.kind].boss, `{floor.id}: boss {floor.boss.kind}`)
		check(string.find(specs, `kinds.{floor.boss.kind} =`, 1, true), `no behaviour for boss {floor.boss.kind}`)
		for _, entry in floor.roster do
			check(SharedFoes[entry.kind], `{floor.id}: unknown foe {entry.kind}`)
		end
	end
	for kind, def in SharedFoes do
		if typeof(def) == "table" and def.health then
			check(string.find(specs, `kinds.{kind} =`, 1, true), `no behaviour for foe {kind}`)
		end
	end
end)

-- Forge ------------------------------------------------------------------------

local Forge = load("Forge")
local Proving = load("Proving")

test("Forge version 2 starters: four books, no shared element or pattern, one flies", function()
	for seed = 1, 300 do
		local books = Forge.starters(seed, 2)
		equal(#books, 4, "four starters")
		local elements, patterns, flying, rays = {}, {}, 0, 0
		for _, book in books do
			check(not elements[book.element], `seed {seed}: element {book.element} repeats`)
			elements[book.element] = true
			if book.kind ~= "projectile" then
				rays += 1
			else
				check(not patterns[book.pattern], `seed {seed}: pattern {book.pattern} repeats`)
				patterns[book.pattern] = true
				flying += 1
			end
			check(book.damage > 0 and book.cooldown > 0, `seed {seed}: {book.name} has bad numbers`)
			check(type(book.name) == "string" and #book.name > 0, "book has a name")
		end
		check(flying >= 1, `seed {seed}: no flying book`)
		check(rays <= 2, `seed {seed}: too many rays`)
	end
end)

test("Forge rebuilds the same book from its id", function()
	local id = Forge.idFor(98765, 2, 0)
	local a = Forge.make(98765, 2, 0)
	local b = Forge.lookup(id)
	check(b ~= nil, "lookup finds a forged id")
	equal(b.name, a.name, "name")
	equal(b.damage, a.damage, "damage")
	equal(b.element, a.element, "element")
	equal(Forge.lookup("forged:999:1:1:0"), nil, "unknown version")
	equal(Forge.lookup("not a book"), nil, "junk id")
end)

test("Forge version 2: every archetype, element and trait turns up, and suits", function()
	local kinds, elements, traits = {}, {}, {}
	for seed = 1, 400 do
		for slot = 1, 8 do
			local book = Forge.make(seed, slot, if slot > 4 then 1 else 0)
			kinds[book.kind] = true
			equal(book.id, Forge.idFor(seed, slot, if slot > 4 then 1 else 0), "a book's id names it")
			elements[book.element] = true
			for _, t in book.traits do
				traits[t] = true
			end
			if book.kind ~= "projectile" then
				local arch = Forge.ARCHETYPES[book.kind]
				check(table.find(arch.elements, book.element), `{book.kind} with unsuited element {book.element}`)
				for _, t in book.traits do
					check(table.find(arch.traits, t), `{book.kind} with unsuited trait {t}`)
				end
			end
		end
	end
	for _, k in { "projectile", "ray", "lightning", "eruption" } do
		check(kinds[k], `no {k} books`)
	end
	equal(#Forge.ELEMENT_ORDER, 8, "eight elements")
	for _, e in Forge.ELEMENT_ORDER do
		check(elements[e], `element {e} never forged`)
	end
	equal(#Forge.TRAIT_ORDER, 14, "fourteen traits")
	for _, t in Forge.TRAIT_ORDER do
		check(traits[t], `trait {t} never forged`)
	end
	local old = Forge.lookup(Forge.idFor(4242, 1, 0, 1))
	check(old and table.find({ "ember", "frost", "storm", "venom" }, old.element), "version 1 ids still rebuild with version 1 elements")
end)

test("Living books: four of a set are unlike each other, and each proves itself", function()
	local Woven = load("Woven")
	local masteries = {}
	local boss, pack = {}, {}
	for seed = 1, 40 do
		local books = Forge.starters(seed)
		equal(#books, 4, "book count")
		local inks, hands, names = {}, {}, {}
		for _, book in books do
			check(book.lines and book.roots, "a living book has its six lines")
			for _, line in Woven.ORDER do
				check(book.lines[line] ~= nil, `seed {seed}: no {line}`)
			end
			check(not inks[book.element], `seed {seed}: element {book.element} repeats`)
			inks[book.element] = true
			local hand = Woven.idOf("hand", book.lines.hand)
			check(not hands[hand], `seed {seed}: two books are cast by {hand}`)
			hands[hand] = true
			check(not names[book.name], `seed {seed}: two books called {book.name}`)
			names[book.name] = true
			masteries[book.pattern] = true
			check(book.damage >= 1 and book.damage <= Forge.MOST_DAMAGE, `seed {seed}: {book.name} hits for {book.damage}`)
			check(book.cooldown > 0, "it can be cast")
			local again = Forge.lookup(book.id)
			equal(again.id, book.id, "an id rebuilds its book")
			equal(again.name, book.name, "with its name")
			equal(again.damage, book.damage, "its damage")
			equal(again.cooldown, book.cooldown, "its cooldown")
			equal(again.description, book.description, "and its words")
			if #boss < 60 then
				table.insert(boss, Proving.measure(book, "boss", nil, 5).damage)
				table.insert(pack, Proving.measure(book, "pack", nil, 5).damage)
			end
		end
		for i, book in Forge.starters(seed) do
			equal(book.id, books[i].id, "one seed, one set of books")
		end
	end
	for i, alone in boss do
		check(alone > 5 or pack[i] > 5, `book {i} hits nothing: {alone}, {pack[i]}`)
	end
	local count = 0
	for _ in masteries do
		count += 1
	end
	check(count >= 9, `most masteries can be practised: {count}`)
end)

test("Living books: junk ids are refused", function()
	local id = Forge.starters(7)[1].id
	for _, junk in
		{
			"forged:3",
			"forged:3:0:0:0",
			id .. ".5",
			string.gsub(id, "^forged:3", "forged:4"),
			string.gsub(id, "%.%d+$", ""),
			string.gsub(id, "%.%d+$", ".99999999999999"),
		}
	do
		equal(Forge.lookup(junk), nil, `{junk} is no book`)
	end
end)

test("Torn pages: written, read, laid", function()
	local Pages = load("Pages")
	local Woven = load("Woven")
	equal(Pages.write(Pages.read("path:123456")), "path:123456", "a page reads back")
	equal(Pages.write(Pages.read("ink:7*")), "ink:7*", "and a dark one")
	for _, junk in { "", "path", "look:5", "path:-4", "path:1.5", "path:99999999999", "nose:5", 5, {}, "path:5**" } do
		equal(Pages.read(junk), nil, "junk is no page")
	end
	equal(Pages.read(nil), nil, "nothing is no page")
	equal(Pages.find("k", Forge.make(1, 1, 0)), nil, "a book from before lines takes no page")
	local turned = {}
	for seed = 1, 60 do
		local book = Forge.starters(seed)[seed % 4 + 1]
		local page, after = Pages.find(`t:{seed}`, book)
		check(page and after, `seed {seed}: a page is found`)
		turned[page.line] = true
		equal(Pages.write(Pages.find(`t:{seed}`, book)), Pages.write(page), "the same key finds the same page")
		check(#Pages.say(page) > 0, "it says what it does")
		check(Woven.idOf(page.line, after.lines[page.line]) ~= Woven.idOf(page.line, book.lines[page.line]), "it changes its line")
		for _, line in Woven.ORDER do
			equal(after.roots[line], if line == page.line then page.root else book.roots[line], `{line} is as it should be`)
		end
		equal(after.boost, (book.boost or 0) + Forge.PAGE_BOOST, "a page makes a book a little stronger")
		equal(Forge.lookup(after.id).name, after.name, "the new book rebuilds")
		local dark = Forge.lay(book, page.line, page.root, true)
		equal(dark.boost, (book.boost or 0) + Forge.DARK_PAGE_BOOST, "a dark page more so")
	end
	for _, line in Woven.PAGES do
		check(turned[line], `a page of {line} turns up`)
	end
end)

test("The shelf: one of the four is written with the kept line", function()
	local Pages = load("Pages")
	for seed = 1, 30 do
		local kept = Pages.find(`shelf:{seed}`, Forge.starters(seed + 500)[1])
		local books = Forge.shelved(seed, kept.line, kept.root)
		equal(#books, 4, "still four")
		local with = 0
		for _, book in books do
			if book.roots[kept.line] == kept.root then
				with += 1
			end
		end
		equal(with, 1, `seed {seed}: one holds the kept line`)
	end
end)

test("Forge numbers print cleanly (no 11.600000000000001)", function()
	for seed = 1, 300 do
		local set = Forge.starters(seed, 2)
		if seed <= 40 then
			table.move(Forge.starters(seed), 1, 4, 5, set)
		end
		for _, book in set do
			check(#tostring(book.damage) <= 6, `seed {seed}: damage prints as {tostring(book.damage)}`)
			check(#tostring(book.cooldown) <= 5, `seed {seed}: cooldown prints as {tostring(book.cooldown)}`)
		end
	end
end)

local Format = load("Format")

test("Format.number trims and rounds", function()
	equal(Format.number(11.600000000000001, 1), "11.6", "float noise")
	equal(Format.number(12, 1), "12", "whole number")
	equal(Format.number(0.43, 2), "0.43", "two places")
	equal(Format.number(0.4, 2), "0.4", "trailing zero")
	equal(Format.number(-0.01, 1), "0", "negative zero")
	equal(Format.number(7.25, 0), "7", "no places")
end)

-- Relics, Stats, Reactions -------------------------------------------------------

local Relics = load("Relics")
local Stats = load("Stats")
local Reactions = load("Reactions")

test("Relics: unique ids, pools grow with level", function()
	local seen = {}
	for _, relic in Relics.list do
		check(not seen[relic.id], `duplicate relic {relic.id}`)
		seen[relic.id] = true
		check(Relics.RARITY_WEIGHT[relic.rarity], `{relic.id} has unknown rarity {relic.rarity}`)
	end
	check(#Relics.list >= 25, "about 25 relics or more")
	check(#Relics.poolFor(1) >= 12, "a new player has a real pool")
	check(#Relics.poolFor(1) < #Relics.poolFor(10), "levels unlock more relics")
	equal(Relics.journalCount(), 110, "every relic of the Godot game, and thirty new")
	equal(#Relics.list, 164, "and the thirty gifts of what wakes, twelve that cut both ways and twelve great ones")
	equal(#Relics.greats, 12, "twelve Great Relics")
	local everyRoot = {}
	for element in Relics.resonance do
		everyRoot[element] = true
	end
	local awake = {}
	for _, thing in load("Waking").list do
		table.insert(awake, thing.id)
	end
	for _, place in load("Waking").places do
		table.insert(awake, place.id)
	end
	equal(
		#Relics.poolFor(100, everyRoot, awake) + #Relics.darkPool() + #Relics.greats,
		#Relics.list,
		"everything but dark and great relics unlocks eventually"
	)
	equal(#Relics.darkPool(), 9, "nine dark relics for Death's altar")
	for _, relic in Relics.darkPool() do
		check((relic.cost or 0) > 0, `dark relic {relic.id} has a price`)
	end
	equal(#Relics.pairings, 33, "33 pairings")
	for element, entry in Relics.resonance do
		for _, id in entry.relics do
			check(seen[id], `resonance {element} names missing relic {id}`)
		end
	end
	for _, pairing in Relics.pairings do
		for _, id in pairing.relics do
			check(seen[id], `pairing {pairing.id} names missing relic {id}`)
		end
		local found = Relics.pairingsOf(pairing.relics)
		check(found[pairing.id], `pairing {pairing.id} is detected`)
	end
end)

test("Stats from relics stay within sane bounds", function()
	local all = {}
	for _, relic in Relics.list do
		table.insert(all, relic.id)
		table.insert(all, relic.id)
		table.insert(all, relic.id)
	end
	local stats = Stats.fromRelics(all)
	for key, value in stats do
		check(value == value and value < math.huge, `{key} is not a number: {value}`)
	end
	check(stats.cooldown_mult == nil or stats.cooldown_mult > 0, "cooldowns never reach zero")
	local elements = Stats.elementsOf("ember", { "winter_mint" })
	check(table.find(elements, "ember") and table.find(elements, "frost"), "winter mint adds frost")
end)

test("Reactions pair the right elements, in either order", function()
	equal(Reactions.between("ember", "frost").id, "shatter", "ember + frost")
	equal(Reactions.between("storm", "ember").id, "overload", "storm + ember")
	equal(Reactions.between("venom", "ember").id, "blight", "venom + ember")
	equal(Reactions.between("venom", "frost").id, "brittle", "venom + frost")
	equal(Reactions.between("storm", "frost"), nil, "storm + frost has none")
	local reaction, used = Reactions.find({ frost = 10, storm = 2 }, 5, { "ember" })
	equal(reaction and reaction.id, "shatter", "live mark reacts")
	equal(used, "frost", "the carried mark is used up")
	equal((Reactions.find({ frost = 4 }, 5, { "ember" })), nil, "expired marks do not react")
	equal((Reactions.find({ ember = 10 }, 5, { "ember", "frost" })), nil, "the same blow never reacts with itself")
end)

test("All twelve reactions, wildcards last", function()
	local count = 0
	for _ in Reactions.list do
		count += 1
	end
	equal(count, 12, "twelve reactions")
	equal(#Reactions.ORDER, 12, "twelve in the journal order")
	equal(Reactions.between("tide", "ember").id, "steam", "tide + ember")
	equal(Reactions.between("wax", "ember").id, "wildfire", "wax + ember")
	equal(Reactions.between("tide", "frost").id, "freeze", "tide + frost")
	equal(Reactions.between("wax", "frost").id, "set", "wax + frost")
	equal(Reactions.between("tide", "storm").id, "surge", "tide + storm")
	equal(Reactions.between("radiance", "glass").id, "prism", "radiance + glass, not flare or refract")
	equal(Reactions.between("radiance", "venom").id, "flare", "radiance + anything")
	equal(Reactions.between("ember", "glass").id, "refract", "glass + anything")
	equal(Reactions.between("glass", "glass"), nil, "an element never reacts with itself")
	local _, _, arriving = Reactions.find({ glass = 10 }, 5, { "frost" })
	equal(arriving, "frost", "the arriving element is reported")
end)

-- Progression --------------------------------------------------------------------

local Progression = load("Progression")

test("Progression levels and XP curve", function()
	local level, into, need = Progression.levelOf(0)
	equal(level, 1, "start at level 1")
	equal(into, 0, "no progress")
	equal(need, 100, "100 XP to level 2")
	level = Progression.levelOf(100)
	equal(level, 2, "100 XP is level 2")
	level, into = Progression.levelOf(100 + 160 + 5)
	equal(level, 3, "level 3")
	equal(into, 5, "5 into level 3")
	equal(Progression.titleFor(1), "Captive Spark", "first title")
	equal(Progression.titleFor(9), "Cellar Breaker", "level 9 title")
end)

test("Progression rewards: a win pays well, a quick fall still pays", function()
	local zero = {
		won = false,
		floorsCleared = 0,
		roomsCleared = 0,
		kills = 0,
		bossKilled = false,
		reactions = 0,
		crossReactions = 0,
		relights = 0,
		newDiscoveries = 0,
		seconds = 30,
	}
	equal(Progression.reward(zero).xp, 15, "minimum XP")
	local win = table.clone(zero)
	win.won, win.bossKilled, win.roomsCleared, win.kills = true, true, 7, 40
	local reward = Progression.reward(win)
	equal(reward.xp, 7 * 12 + 40 * 2 + 80 + 120, "win XP")
	equal(reward.embers, math.floor(reward.xp / 4 + 0.5), "Embers are a quarter of XP")
	check(reward.xp >= Progression.xpToNext(1), "one win levels up a new player")
end)

test("Progression.migrate repairs broken saves", function()
	local fresh = Progression.migrate(nil, 100)
	equal(fresh.xp, 0, "nil save")
	local repaired = Progression.migrate({ xp = 250, embers = "lots", discovered = 5 }, 100)
	equal(repaired.xp, 250, "keeps good fields")
	equal(repaired.embers, 0, "fixes bad fields")
	equal(type(repaired.discovered), "table", "fixes tables")
	local lines = Progression.unlocksAt(3)
	check(#lines > 0, "level 3 unlocks something")
end)

test("Secret rooms: most floors hide one, behind one hidden doorway", function()
	local secrets, caches = 0, 0
	for seed = 1, 300 do
		for floor = 1, 5 do
			local plan = FloorGen.generate(seed * 104729, floor)
			local problems = FloorGen.validate(plan)
			check(#problems == 0, `seed {seed} floor {floor}: {table.concat(problems, "; ")}`)
			for _, room in plan.rooms do
				if room.type == "secret" then
					secrets += 1
					check(room.variant == "cache" or room.variant == "gallery", "a secret is a cache or a gallery")
					equal(#room.cells, 1, "a secret room is one cell")
					if room.variant == "cache" then
						caches += 1
						check(room.chest and room.chest.table == "secret_cache" and not room.chest.locked, "a cache holds an open chest")
					end
				end
			end
		end
	end
	check(secrets > 1400, `secret rooms on most floors: {secrets} of 1500`)
	check(caches > secrets * 0.4 and caches < secrets * 0.6, `about half are caches: {caches} of {secrets}`)
end)

test("Locked chests turn up in some fights and most reliquaries", function()
	local counts = { combat = { 0, 0 }, treasure = { 0, 0 } }
	for seed = 1, 300 do
		local plan = FloorGen.generate(seed * 31, 2)
		for _, room in plan.rooms do
			local c = counts[room.type]
			if c then
				c[2] += 1
				if room.chest then
					c[1] += 1
					check(room.chest.locked and room.chest.table == "locked_chest", "fights and reliquaries get locked chests")
				end
			end
		end
	end
	local fight, treasure = counts.combat[1] / counts.combat[2], counts.treasure[1] / counts.treasure[2]
	check(fight > 0.15 and fight < 0.3, `about 22% of fights: {fight}`)
	check(treasure > 0.5 and treasure < 0.7, `about 60% of reliquaries: {treasure}`)
end)

test("Drop tables: deterministic, coins split, held items only from chests", function()
	equal(#Items.coins(13), 2 + 3, "13 coins are two silver and three copper")
	local a = Items.roll("locked_chest", Rng.new(42), 0, 0, nil, "chest")
	local b = Items.roll("locked_chest", Rng.new(42), 0, 0, nil, "chest")
	equal(#a, #b, "same stream, same drops")
	for i = 1, #a do
		equal(a[i].def, b[i].def, "same drop")
	end
	local heldFromChest, heldFromFoe = 0, 0
	for seed = 1, 2000 do
		for _, d in Items.roll("secret_cache", Rng.new(seed), 0, 0, nil, "chest") do
			if d.active then
				heldFromChest += 1
				check(Items.activeById[d.active], "a real held item")
			end
		end
		for _, d in Items.roll("secret_cache", Rng.new(seed), 0, 0, nil, "foe") do
			if d.active then
				heldFromFoe += 1
			end
		end
		for _, d in Items.roll("enemy_common", Rng.new(seed), 3, 0.5) do
			check(d.def and Items.pickups[d.def], `a real pickup: {tostring(d.def)}`)
		end
		local boss = Items.roll("boss", Rng.new(seed), 0, 0)
		local coins = 0
		for _, d in boss do
			if d.def == "silver_coin" then
				coins += 5
			elseif d.def == "copper_coin" then
				coins += 1
			end
		end
		check(coins >= 3, "a boss pays at least three coins")
	end
	equal(heldFromFoe, 0, "a table alone never grants a held item")
	check(heldFromChest > 300 and heldFromChest < 600, `about 22% of caches hold an item: {heldFromChest}`)
	for _, item in Items.actives do
		local skip = 0
		for seed = 1, 200 do
			for _, d in Items.roll("secret_cache", Rng.new(seed), 0, 0, item.id, "chest") do
				if d.active == item.id then
					skip += 1
				end
			end
		end
		equal(skip, 0, `never the item already in hand ({item.id})`)
	end
	equal(#Items.actives, 18, "eighteen held items: the Godot game's eight, four new and six champions' gifts")
	local champions = load("Waking").CHAMPIONS
	local gifts, asleep = {}, 0
	for seed = 1, 1500 do
		for _, d in Items.roll("secret_cache", Rng.new(seed), 0, 0, nil, "chest", champions) do
			if d.active and Items.activeById[d.active].wakes then
				gifts[d.active] = true
			end
		end
		for _, d in Items.roll("secret_cache", Rng.new(seed), 0, 0, nil, "chest", { champions[1] }) do
			local wakes = d.active and Items.activeById[d.active].wakes
			if wakes and wakes ~= champions[1] then
				asleep += 1
			end
		end
	end
	local found = 0
	for _ in gifts do
		found += 1
	end
	equal(found, 6, "every woken champion's item turns up in chests")
	equal(asleep, 0, "a sleeping champion's item never does")
	for id, pickup in Items.pickups do
		check(pickup.visual and pickup.kind, `pickup {id} is complete`)
	end
end)

test("Death's altar: from the second floor, about a third of floors", function()
	local altars, floors = 0, 0
	for seed = 1, 400 do
		for _, room in FloorGen.generate(seed * 13, 1).rooms do
			check(room.type ~= "dark", "never on the first floor")
		end
		for floor = 2, 5 do
			floors += 1
			for _, room in FloorGen.generate(seed * 13, floor).rooms do
				if room.type == "dark" then
					altars += 1
				end
			end
		end
	end
	local share = altars / floors
	check(share > 0.25 and share < 0.4, `about 35% of floors: {share}`)
end)

test("Death's offers: three, priced by power, each with a curse and a trial", function()
	local Death = load("Death")
	local a = Death.offers(77, 2, "1,0", 123, {}, 10)
	local b = Death.offers(77, 2, "1,0", 123, {}, 10)
	equal(#a, 3, "three offers")
	for i = 1, 3 do
		equal(a[i].id, b[i].id, "the same climber gets the same offers")
		equal(a[i].curse.id, b[i].curse.id, "and the same terms")
	end
	local books, curses, trials = 0, {}, {}
	for user = 1, 600 do
		local offers = Death.offers(5, 3, "2,1", user, {}, 20)
		check(Relics.byId[offers[1].id].rarity == "dark", "the first is a dark relic")
		check(Relics.byId[offers[3].id].rarity == "dark", "the third is a dark relic")
		check(offers[1].id ~= offers[3].id, "two different dark relics")
		if offers[2].kind == "book" then
			books += 1
			check(Forge.lookup(offers[2].id) ~= nil, "a dark-forged book that rebuilds")
		end
		for _, offer in offers do
			check(offer.price >= 2 and offer.price <= 5, "power 2 to 5")
			local weight = Death.CURSES[offer.curse.id].weight
			local expected = Death.STEP * offer.price * weight
			check(math.abs(offer.curse.amount - expected) < 0.001, "the curse weighs as much as the offer")
			check(offer.curse.amount < 0, "a curse takes away")
			curses[offer.curse.id] = true
			trials[offer.trial] = true
			check(Death.trialText(offer.trial) ~= "", "every trial has its words")
		end
	end
	check(books > 260 and books < 400, `about 55% offer a book: {books}`)
	local Pages = load("Pages")
	local mine, pages = Forge.starters(11)[2], 0
	for user = 1, 120 do
		local offers = Death.offers(5, 3, "2,1", user, {}, 20, mine)
		for _, offer in offers do
			if offer.kind == "page" then
				pages += 1
				local page = Pages.read(offer.id)
				check(page and page.dark, "Death's pages are dark")
				check(Forge.lay(mine, page.line, page.root, true) ~= nil, "and fit the climber's book")
				equal(offer.curse.id, "hollow_heart", "they cost a heart")
				check(offer.curse.amount < 0, "a curse takes away")
			end
		end
	end
	check(pages > 15 and pages < 60, `a dark page now and then: {pages}`)
	for _, id in Death.CURSE_ORDER do
		check(curses[id], `curse {id} turns up`)
	end
	for _, id in Death.TRIAL_ORDER do
		check(trials[id], `trial {id} turns up`)
	end
	local cursed = Stats.fromRelics({}, Death.statChanges({ { id = "withering", amount = -0.3 }, { id = "heavy_chains", amount = -0.45 } }))
	check(math.abs(cursed.damage - 0.7) < 1e-9, "Withering weakens spells")
	check(cursed.dash_cd < 0, "Heavy Chains slows the dash")
	equal(Death.curseText({ id = "slow_hand", amount = -0.18 }), "You cast 18% slower.", "curse words")
end)

-- Coming back: calendar, streak, quests, heat, badges ---------------------------

test("Daily: weeks start on Monday, seeds are dates", function()
	local Daily = load("Daily")
	-- 2026-12-21 is a Monday; 2026-12-20 a Sunday.
	local monday = os.time({ year = 2026, month = 12, day = 21, hour = 12 }) // 86400
	equal(Daily.weekOf(monday), Daily.weekOf(monday + 6), "Monday to Sunday is one week")
	equal(Daily.weekOf(monday - 1) + 1, Daily.weekOf(monday), "Sunday ends the week before")
	equal(Daily.weekStart(Daily.weekOf(monday + 3)), monday, "a week starts on its Monday")
	equal(Daily.seedOf(monday), 20261221, "the daily seed is the date")
	local t = monday * 86400 + 3600
	equal(Daily.untilTomorrow(t), 86400 - 3600, "time to the daily reset")
	equal(Daily.untilNextWeek(t), 7 * 86400 - 3600, "time to the weekly reset")
	check(Daily.score(true, 5, 30, 90, 900) > Daily.score(true, 5, 30, 90, 1200), "a faster win scores more")
	check(Daily.score(true, 5, 30, 90, 7000) > Daily.score(false, 4, 99, 99, 100), "any win beats any fall")
	equal(Daily.scoreText(Daily.score(true, 5, 30, 90, 754)), "Won in 12:34", "score words")
end)

test("Ember Calendar: 28 boxes, cosmetics on 7, 14, 21, 28, new ones each month", function()
	local Login = load("Login")
	local Cosmetics = load("Cosmetics")
	local seen = {}
	for n = 1, 28 * 3 do
		local box = Login.box(n)
		equal(box.day, (n - 1) % 28 + 1, "day in the cycle")
		if box.day % 7 == 0 then
			check(box.cosmetic and Cosmetics.byId[box.cosmetic], `box {n} holds a known cosmetic`)
			check(not seen[box.cosmetic], `box {n} brings a new cosmetic`)
			seen[box.cosmetic] = true
		else
			check(box.cosmetic == nil and box.embers >= 40, `box {n} holds Embers`)
		end
		equal(box.glimmers, if box.day == 28 then 50 else 0, "Glimmers only on day 28")
	end
	equal(Login.box(28).cosmetic, "lantern_first", "the first month ends on the Legendary lantern")
	equal(Cosmetics.byId.lantern_first.rarity, "legendary", "it is Legendary")
	-- A duplicate turns into Embers.
	local embers, _, cosmetic = Login.payout(Login.box(7), { trail_cinder = true })
	check(cosmetic == nil and embers > 0, "a duplicate pays Embers instead")
end)

test("Login streak: a missed day resets, the weekly candle saves one", function()
	local Login = load("Login")
	local Daily = load("Daily")
	local monday = os.time({ year = 2026, month = 12, day = 21, hour = 12 }) // 86400
	local state = { loginDay = 0, streak = 0, candleWeek = -1 }
	local first = Login.onLogin(state, monday)
	check(first and first.streak == 1 and not first.welcomeBack, "the first login starts a streak")
	check(Login.onLogin(state, monday) == nil, "a second login the same day pays nothing")
	equal(Login.onLogin(state, monday + 1).streak, 2, "the next day adds one")
	local saved = Login.onLogin(state, monday + 3)
	check(saved.candleUsed and saved.streak == 3, "one missed day: the candle keeps the streak")
	equal(state.candleWeek, Daily.weekOf(monday + 3), "the candle is spent for the week")
	equal(Login.onLogin(state, monday + 5).streak, 1, "a second miss in the same week resets")
	-- Next week the candle is back.
	state = { loginDay = monday + 6, streak = 4, candleWeek = Daily.weekOf(monday) }
	local again = Login.onLogin(state, monday + 8)
	check(again.candleUsed and again.streak == 5, "a new week brings a new candle")
	-- Two missed days are too many even with a candle.
	state = { loginDay = monday, streak = 4, candleWeek = -1 }
	equal(Login.onLogin(state, monday + 3).streak, 1, "two missed days reset")
	-- Away two weeks: welcome back.
	state = { loginDay = monday, streak = 9, candleWeek = -1 }
	check(Login.onLogin(state, monday + 14).welcomeBack, "two weeks away earns the welcome-back gift")
	equal(Login.streakEmbers(7), 100, "day 7 of the streak pays 100")
	equal(Login.streakEmbers(8), 20, "then the cycle starts again")
	equal(Login.xpScale(true, true), 2, "First Light and the welcome boost do not stack")
end)

test("Quests: three dailies, five weeklies, no repeats, fair rolls", function()
	local Quests = load("Quests")
	local social, heatQuest = 0, 0
	for user = 1, 200 do
		local daily = Quests.dailyFor(user, 20000, { heatUnlocked = 0 })
		local weekly = Quests.weeklyFor(user, 2900, { heatUnlocked = 0 })
		equal(#daily, 3, "three daily quests")
		equal(#weekly, 5, "five weekly quests")
		for _, list in { daily, weekly } do
			local ids = {}
			local socials = 0
			for _, q in list do
				check(not ids[q.id], `no quest twice ({q.id})`)
				ids[q.id] = true
				check(table.find(Quests.byId[q.id].need, q.need), "the amount is one of the quest's own")
				check(Quests.text(q) ~= "" and not string.find(Quests.text(q), "%%"), "quest words are filled in")
				if Quests.byId[q.id].social then
					socials += 1
				end
				if Quests.byId[q.id].minHeat then
					heatQuest += 1
				end
			end
			check(socials <= 1, "at most one quest needs another player")
			social += socials
		end
	end
	equal(heatQuest, 0, "no heat quest for a climber without heat")
	check(social > 0, "the friend quest does turn up")
	-- Same climber, same day: same quests.
	local a = Quests.dailyFor(42, 20000, { heatUnlocked = 0 })
	local b = Quests.dailyFor(42, 20000, { heatUnlocked = 0 })
	for i = 1, 3 do
		equal(a[i].id, b[i].id, "quests stay the same all day")
	end
	local found = false
	for user = 1, 300 do
		for _, q in Quests.weeklyFor(user, 2900, { heatUnlocked = 3 }) do
			found = found or q.id == "w_heat"
		end
	end
	check(found, "climbers with heat 2 can get the heat quest")
end)

test("Quests: progress, preview and rerolls", function()
	local Quests = load("Quests")
	local list = { { id = "foes", need = 40, progress = 30, done = false }, { id = "rooms", need = 8, progress = 0, done = false } }
	local preview = Quests.preview(list, { kills = 15 })
	check(preview[1].finishes and preview[1].progress == 40, "preview sees a finish")
	equal(list[1].progress, 30, "preview changes nothing")
	local finished = Quests.advance(list, { kills = 15, roomsCleared = 3 })
	equal(#finished, 1, "one quest finished")
	check(list[1].done and list[1].progress == 40, "progress stops at the goal")
	equal(#Quests.advance(list, { kills = 99 }), 0, "a done quest pays once")
	equal(list[2].progress, 3, "the other quest moved")
	check(not Quests.reroll(list, 1, false, 7, 1, { heatUnlocked = 0 }), "a done quest cannot be rerolled")
	check(Quests.reroll(list, 2, false, 7, 1, { heatUnlocked = 0 }), "an open quest can")
	check(list[2].id ~= "rooms" and list[2].id ~= "foes", "the reroll lands on a quest not in the list")
	equal(list[2].progress, 0, "a rerolled quest starts fresh")
	check(Quests.valid(list, 2) and not Quests.valid({ { id = "nope", need = 1, progress = 0 } }, 1), "saved lists are checked")
end)

test("Heat: each level keeps the ones below, and pays more", function()
	local Heat = load("Heat")
	equal(#Heat.LEVELS, Heat.MAX, "a name for each heat level")
	local last = Heat.rules(0)
	equal(last.health, 1, "no heat changes nothing")
	for level = 1, Heat.MAX do
		local r = Heat.rules(level)
		check(r.health >= last.health and r.tempo >= last.tempo and r.prices >= last.prices, `heat {level} is no easier`)
		check(r.restHeal <= last.restHeal and r.encounter >= last.encounter, `heat {level} keeps every rule below`)
		check(Heat.rewardScale(level) > Heat.rewardScale(level - 1), "more heat pays more")
		equal(#Heat.lines(level), level, "one rule per level")
		last = r
	end
	equal(Heat.forParty({ 4, 2, 7 }), 2, "a party climbs at its lowest choice")
	equal(Heat.forParty({}), 0, "nobody, no heat")
end)

test("Badges: a first climb always earns one, and the rest follow the climb", function()
	local Badges = load("Badges")
	local climb = {
		won = false,
		bossKilled = false,
		floorsCleared = 0,
		heat = 0,
		daily = false,
		partySize = 1,
		secrets = 0,
		bargains = 0,
		trialsWon = 0,
		reactionsKnown = 0,
		relicsKnown = 0,
		reactionsTotal = 12,
		relicsTotal = 80,
	}
	local earned = Badges.earned(climb)
	equal(#earned, 1, "a quick fall earns only First Steps")
	equal(earned[1], "first_climb", "First Steps")
	climb.won, climb.bossKilled, climb.floorsCleared, climb.heat, climb.partySize = true, true, 5, 10, 3
	local keys = {}
	for _, key in Badges.earned(climb) do
		check(Badges.byKey[key], `badge {key} exists`)
		keys[key] = true
	end
	check(keys.first_win and keys.heat_5 and keys.heat_10 and keys.together and keys.top_floor, "a big win earns the big badges")
end)

-- The Ember Tree, masteries and levels ------------------------------------------

test("Ember Tree: about 360 nodes, every link two-way, all joined to the centre", function()
	local Tree = load("Tree")
	check(#Tree.nodes >= 350 and #Tree.nodes <= 400, `node count {#Tree.nodes}`)
	local kinds = {}
	for i, node in Tree.nodes do
		equal(node.index, i, "indices follow order")
		equal(Tree.byId[node.id], node, "ids are unique")
		kinds[node.kind] = (kinds[node.kind] or 0) + 1
		check(node.text ~= "" and not string.find(node.text, "nil"), `{node.id} has words`)
		for _, l in node.links do
			check(Tree.byId[l], `{node.id} links to a real node`)
			check(table.find(Tree.byId[l].links, node.id), `{node.id} - {l} goes both ways`)
		end
	end
	equal(kinds.keystone, 16, "eight Oath pairs")
	equal(kinds.attune, 8, "an attunement per Root")
	equal(kinds.kinship, 32, "the Kinship band")
	check(kinds.notable >= 56, "named notables")
	-- Every node can be reached from the centre.
	local all = {}
	for _, node in Tree.nodes do
		all[node.id] = true
	end
	local reach = Tree.reachable(all)
	for _, node in Tree.nodes do
		check(node.kind == "start" or reach[node.id], `{node.id} is joined to the centre`)
	end
end)

test("Ember Tree: caps hold for a full tree, alone and in a party", function()
	local Tree = load("Tree")
	local all = {}
	for _, node in Tree.nodes do
		all[node.id] = true
	end
	for _, element in Tree.ELEMENTS do
		for _, party in { 1, 4 } do
			local e = Tree.effects(all, element, party)
			for stat, v in e.stats do
				check(not Tree.CAPS[stat] or v <= Tree.CAPS[stat] + 1e-9, `{stat} capped ({v})`)
			end
			check((e.stats.damage or 0) <= 0.3 + 1e-9, "at most 30% more damage")
			check((e.stats.max_hp or 0) <= 4, "at most two more hearts")
			check((e.stats.dash_cd or 0) <= 0.25 + 1e-9, "at most 20% faster dashes")
		end
	end
	-- Kinship counts in a party, Lone Flame alone.
	local kin = { ["kin.1.2"] = true }
	local solo = { ["kin.1.solo"] = true }
	check(next(Tree.effects(kin, "ember", 1).flags) == nil, "Shared Hearth needs company")
	check(Tree.effects(kin, "ember", 2).flags.shared_hearth, "Shared Hearth works in a party")
	check((Tree.effects(solo, "ember", 1).stats.damage or 0) > 0, "Lone Flame works alone")
	check(Tree.effects(solo, "ember", 3).stats.damage == nil, "Lone Flame sleeps in a party")
	-- Book nodes follow the book.
	local book = { ["ember.entry"] = true }
	check((Tree.effects(book, "ember", 1).stats.damage or 0) > 0, "an Ember node helps an Ember book")
	check(Tree.effects(book, "frost", 1).stats.damage == nil, "and not a Frost book")
end)

test("Ember Tree: learning follows paths, gates and Oaths", function()
	local Tree = load("Tree")
	local ctx = { level = 10, wins = {} }
	local set = {}
	check(not Tree.canLearn(set, "ember.1c1", ctx, 50), "a node far from anything learned is out of reach")
	check(Tree.canLearn(set, "h.in1", ctx, 50), "the Hearthwood's inner ring is open")
	check(not Tree.canLearn(set, "h.in1", { level = 1, wins = {} }, 50), "the tree opens at level 2")
	check(not Tree.canLearn(set, "h.in1", ctx, 0), "learning costs a point")
	local path = Tree.path(set, "ember.1c3", ctx)
	check(path and #path > 1, "a path to an Ember notable")
	for _, id in path do
		check(Tree.canLearn(set, id, ctx, 50), `{id} learnable in order`)
		set[id] = true
	end
	check(set["ember.1c3"], "the path ends on the target")
	check(Tree.byId["ember.1c3"].kind == "notable", "it is a notable")
	-- The second ring needs level 15.
	check(Tree.path(set, "ember.2c4", ctx) == nil, "no path through a closed gate")
	check(Tree.path(set, "ember.2c4", { level = 15, wins = {} }) ~= nil, "it opens at 15")
	-- Forgetting: only what nothing else rests on.
	check(Tree.canForget(set, "ember.1c3"), "the tip can be forgotten")
	check(not Tree.canForget(set, path[1]), "a node others rest on cannot")
	-- Oaths: one of each pair, and only after a win with that element.
	local high = { level = 60, wins = {} }
	local full = {}
	for _, id in Tree.path({}, "ember.4c3", high) do
		full[id] = true
	end
	check(not Tree.canLearn(full, "ember.k1", high, 999), "an Oath needs a win with its element")
	high.wins.ember = true
	check(Tree.canLearn(full, "ember.k1", high, 999), "after the win it opens")
	full["ember.k1"] = true
	check(not Tree.canLearn(full, "ember.k2", high, 999), "its pair is shut")
	equal(Tree.byId["ember.k1"].cost, 2, "keystones cost two points")
end)

test("Ember Tree: old saves are repaired and refunded; build codes round-trip", function()
	local Tree = load("Tree")
	local ctx = { level = 20, wins = {} }
	local good = Tree.path({}, "frost.1c3", ctx)
	local list = table.clone(good)
	table.insert(list, "no.such.node") -- removed in an update
	table.insert(list, "glass.3c4") -- cut off and gated
	table.insert(list, "ember.k1") -- an Oath without the win
	local set, refund = Tree.clean(list, ctx, 99)
	for _, id in good do
		check(set[id], `{id} kept`)
	end
	check(not set["glass.3c4"] and not set["ember.k1"], "unreachable and gated nodes go")
	check(refund >= 3, "their points come back")
	-- Over budget: trimmed from the outside, still joined.
	local trimmed = Tree.clean(good, ctx, 2)
	equal(Tree.spent(trimmed), 2, "trimmed to the points in hand")
	local reach = Tree.reachable(trimmed)
	for id in trimmed do
		check(reach[id], "what is left is still joined")
	end
	-- Codes.
	local code = Tree.encode(set)
	check(string.sub(code, 1, 4) == "ET1." and #code < 80, `a short code ({code})`)
	local back = Tree.decode(code)
	equal(#back, #Tree.list(set), "the code holds every node")
	for _, id in back do
		check(set[id], "and only those")
	end
	check(Tree.decode("hello") == nil and Tree.decode("ET1.!!") == nil, "bad codes are refused")
end)

test("Levels, masteries and the Journey", function()
	local Progression = load("Progression")
	local Mastery = load("Mastery")
	local Journey = load("Journey")
	local xp = 0
	for level = 1, 99 do
		xp += Progression.xpToNext(level)
	end
	equal(xp, 300960, "level 100 takes about 301,000 XP")
	equal((Progression.levelOf(xp)), 100, "and that is level 100")
	equal((Progression.levelOf(xp + 25000)), 101, "each Rekindled level is 25,000 more")
	equal(Progression.levelText(103), "Level 100 · Rekindled 3", "Rekindled levels show beside the 100")
	local titled = 0
	for level = 5, 100, 5 do
		titled += if Progression.TITLES[level] then 1 else 0
	end
	equal(titled, 20, "a title every five levels")
	-- Masteries hold about fifty points.
	equal(#Mastery.PATTERNS, 12, "twelve spellbook patterns")
	equal(#Mastery.FLOORS, 8, "eight floors")
	equal(Mastery.maxPoints(), 50, "fifty mastery points")
	local full = Mastery.new()
	for _, id in Mastery.PATTERNS do
		full.p[id] = Mastery.patternNeed(10)
	end
	for _, id in Mastery.FLOORS do
		full.f[id] = Mastery.FLOOR_NEED[5]
		full.b[id] = 10
	end
	equal(Mastery.points(full, Mastery.journalTotal()), 50, "a full record pays all fifty")
	local m = Mastery.new()
	local lines = Mastery.advance(m, {
		pattern = "bolt",
		kills = 80,
		floorsCleared = 5,
		won = true,
		floorRooms = { cellar = 9 },
		bossesBeaten = { "cellar" },
		heat = 3,
	})
	check(#lines >= 2, "a good climb ranks up")
	equal(Mastery.bossTier(m.b.cellar), 2, "beaten at heat 3: two tiers")
	equal(Mastery.patternRank(m.p.bolt), 2, "480 bolt XP: rank 2")
	-- Journey.
	equal(#Journey.STEPS, 12, "twelve Journey steps")
	equal(Journey.next({}).id, "climb", "it starts with a climb")
	check(not Journey.complete({ climb = true }), "not done after one")
end)

test("The Roots' relics: three each, opened by a notable, resonant, and shared pools leave them out", function()
	local Tree = load("Tree")
	local perRoot = {}
	for _, relic in Relics.list do
		if relic.root then
			perRoot[relic.root] = (perRoot[relic.root] or 0) + 1
			check(table.find(Relics.resonance[relic.root].relics, relic.id), `{relic.id} sings with {relic.root}`)
			check(relic.rarity ~= "dark" and relic.unlockLevel == 1, `{relic.id} is opened by the tree alone`)
		end
	end
	for _, element in Tree.ELEMENTS do
		equal(perRoot[element], 3, `three relics on the {element} Root`)
	end
	local base = #Relics.poolFor(100)
	equal(#Relics.poolFor(100, { ember = true }), base + 3, "an Ember notable adds three relics")
	for _, relic in Relics.poolFor(100) do
		check(relic.root == nil, "a shared pool holds no Root relics")
	end
	-- Learning any Ember notable opens the Ember Root's relics.
	local notable
	for _, node in Tree.nodes do
		if node.kind == "notable" and node.root == "ember" then
			notable = node.id
			break
		end
	end
	check(notable, "the Ember Root has notables")
	local effects = Tree.effects({ [notable] = true }, "", 1)
	check(effects.roots.ember, "a notable opens its Root")
	check(not Tree.effects({}, "", 1).roots.ember, "an empty tree opens nothing")
	-- Six new relics open with level, between 10 and 35.
	local levelled = 0
	for _, relic in Relics.list do
		if not relic.root and relic.unlockLevel >= 10 and relic.unlockLevel < 99 then
			levelled += 1
		end
	end
	equal(levelled, 6, "six relics open with level")
	local stats = Stats.fromRelics({ "tinderbox", "bellows", "candle_stub" })
	equal(stats.max_hp, 8, "Candle Stub adds a heart")
	check(stats.tinder > 0 and stats.stoke > 0, "power stats add up like any other")
end)

test("Climbs: modes, the gentle start and saved climbs", function()
	local Climbs = load("Climbs")
	equal(Climbs.mode("quick").floors, 2, "a Quick Climb is two floors")
	equal(Climbs.mode("nonsense").id, "climb", "unknown modes are a whole climb")
	check(not Climbs.mode("quick").countsAsWin, "a Quick Climb is never a win")
	check(not Climbs.mode("daily").resumable, "the daily tower is never resumed")
	check(Climbs.gentle({ 0, 2 }, "climb", 0), "two new players climb gently")
	check(not Climbs.gentle({ 0, 3 }, "climb", 0), "a veteran in the party: full rooms")
	check(not Climbs.gentle({ 0 }, "climb", 1), "never at heat")
	check(not Climbs.gentle({ 0 }, "daily", 0), "never on the daily tower")
	check(not Climbs.gentle({}, "climb", 0), "nobody, no gentleness")
	local now = 1_800_000_000
	local record = {
		seed = 1234,
		mode = "climb",
		heat = 2,
		floor = 3,
		at = now - 60,
		retried = 0,
		gentle = false,
		seconds = 400.7,
		book = 2,
		relics = { "warm_wax", 5, "quick_wick" },
		hp = 5,
		coins = 12,
		keys = 1,
		bombs = 2,
		wards = 0,
		active = "bell_jar",
		curses = { { id = "frail", amount = -1 }, "junk" },
		summary = { kills = 40, bad = "x" },
		discoveries = {},
		roomsCleared = 11,
		bossesKilled = 2,
		floorIds = { "cellar", "cistern" },
		floorRooms = { cellar = 5 },
		bossesBeaten = { "cellar", "cistern" },
	}
	local clean = Climbs.clean(record)
	check(clean, "a good save survives")
	equal(#clean.relics, 2, "junk relics are dropped")
	equal(#clean.curses, 1, "junk curses are dropped")
	equal(clean.summary.bad, nil, "junk numbers are dropped")
	equal(clean.seconds, 400, "whole seconds")
	check(Climbs.canResume(clean, now), "it can be picked up")
	check(not Climbs.canResume(clean, now + 2 * 86400), "but not two days on")
	clean.retried = 3
	check(not Climbs.canResume(clean, now), "each floor is picked up once")
	equal(Climbs.resumeLine(clean), "Climb · floor 3 of 5 · heat 2", "the Climb screen's line")
	check(Climbs.clean({ seed = "x" }) == nil, "a broken save is no save")
	local daily = table.clone(record)
	daily.mode = "daily"
	daily.relics = {}
	check(Climbs.clean(daily) == nil, "a daily climb is never kept")
	local tooHigh = table.clone(record)
	tooHigh.mode = "quick"
	check(Climbs.clean(tooHigh) == nil, "floor 3 of a two-floor climb is not real")
	-- Saves ride in the profile.
	local profile = Progression.newProfile(now)
	profile.resume = clean
	clean.retried = 0
	local again = Progression.migrate(profile, now)
	check(again.resume and again.resume.floor == 3, "the profile keeps a save")
	profile.resume = "junk" :: any
	equal(Progression.migrate(profile, now).resume, nil, "and drops a broken one")
	-- A Quick Climb pays less.
	local function pay(mode)
		return Progression.reward({
			won = true,
			floorsCleared = 2,
			roomsCleared = 8,
			kills = 30,
			bossKilled = true,
			reactions = 5,
			crossReactions = 0,
			relights = 2,
			newDiscoveries = 0,
			seconds = 500,
			heat = 0,
			mode = mode,
		}).xp
	end
	check(pay("quick") < pay("climb"), "a Quick Climb pays less for the same rooms")
end)

test("Next goal: the nearest thing, one at a time", function()
	local Goals = load("Goals")
	local base = { boxReady = false, freePoints = 0, level = 12, xpInto = 10, xpNeed = 760, quests = {}, journey = nil }
	local function with(changes)
		local f = table.clone(base)
		for k, v in changes do
			f[k] = v
		end
		return Goals.next(f)
	end
	equal(with({ boxReady = true, freePoints = 3 }).kind, "calendar", "an unopened box first")
	equal(with({ freePoints = 1 }).title, "A tree point is waiting", "then a tree point")
	equal(with({ freePoints = 2 }).title, "2 tree points are waiting", "or several")
	local quests = {
		{ text = "Clear 12 rooms", progress = 10, need = 12, weekly = false },
		{ text = "Defeat 300 foes", progress = 30, need = 300, weekly = true },
	}
	local g = with({ quests = quests })
	equal(g.kind, "quest", "then the quest nearest done")
	equal(g.title, "2 more for a daily quest", "it says how many to go")
	local gate = with({ level = 7, xpInto = 400, xpNeed = 460 })
	equal(gate.kind, "level", "a level that opens something, when close")
	check(string.find(gate.line, "saved builds", 1, true), "and what it opens")
	equal(with({ journey = { text = "Open a login box", hint = "Quests, then Calendar." } }).kind, "journey", "then the Journey")
	equal(with({}).kind, "level", "and always something")
end)

test("Callouts: lines and pings, and no spamming", function()
	local Callouts = load("Callouts")
	equal(#Callouts.PHRASES, 8, "eight quick chat lines, one per number key")
	local times = {}
	for _ = 1, Callouts.BURST do
		check(Callouts.allow(times, 10), "a few in a row are fine")
	end
	check(not Callouts.allow(times, 10.5), "then a pause")
	check(Callouts.allow(times, 10 + Callouts.BURST_SECONDS + 0.1), "until the burst passes")
end)

test("Cosmetics: forty-odd, every one buildable and gettable, a gift every 10 levels", function()
	local Cosmetics = load("Cosmetics")
	check(#Cosmetics.list >= 40, `about forty to start, got {#Cosmetics.list}`)
	local ids = {}
	local wearable = {}
	for _, slot in Cosmetics.WEARABLE do
		wearable[slot] = true
	end
	for _, c in Cosmetics.list do
		check(not ids[c.id], `{c.id} twice`)
		ids[c.id] = true
		check(wearable[c.slot], `{c.id}: {c.slot} is not a slot the wardrobe fills`)
		check(Cosmetics.RARITY_COLOR[c.rarity], `{c.id}: rarity {c.rarity}`)
		check(type(c.look) == "table" and next(c.look) ~= nil, `{c.id} has a build recipe`)
		check(Cosmetics.howToGet(c) ~= "Coming soon.", `{c.id} says how to get it`)
		if c.source == "shop" or c.source == "pedlar" then
			check((c.price or 0) > 0, `{c.id} has a price`)
		else
			check(c.price == nil, `{c.id} is free and has no price`)
		end
		for key, value in c.look do
			if
				key == "accent"
				or key == "frame"
				or key == "glass"
				or key == "flame"
				or key == "body"
				or key == "glow"
				or key == "a"
				or key == "b"
				or key == "color"
				or key == "text"
				or key == "edge"
			then
				check(type(value) == "string" and #value == 6, `{c.id}: {key} is a colour`)
			end
		end
	end
	for level = 10, 100, 10 do
		local gift = Cosmetics.atLevel(level)
		check(gift, `a gift at level {level}`)
	end
	equal(#Cosmetics.levelRewards(35), 3, "three gifts by level 35")
	equal(#Cosmetics.levelRewards(9), 0, "none before level 10")
	local gifts = Progression.unlocksAt(20)
	local found = false
	for _, line in gifts do
		found = found or string.find(line, "Cinder Pup", 1, true) ~= nil
	end
	check(found, "level 20's unlocks name its gift")
end)

test("Wardrobe: what can be worn, outfits and titles", function()
	local Wardrobe = load("Wardrobe")
	local titles = Progression.TITLES
	local owned = { trail_cinder = true, familiar_wisp = true }
	check(not Wardrobe.canWear(owned, 4, titles, "trail", "trail_cinder"), "the wardrobe opens at level 5")
	check(Wardrobe.canWear(owned, 5, titles, "trail", "trail_cinder"), "an owned trail at level 5")
	check(not Wardrobe.canWear(owned, 10, titles, "trail", "trail_rime"), "not one you do not own")
	check(not Wardrobe.canWear(owned, 10, titles, "lantern", "trail_cinder"), "not in the wrong slot")
	check(not Wardrobe.canWear(owned, 10, titles, "banner", "trail_cinder"), "not a slot that is not open")
	check(Wardrobe.canWear(owned, 12, titles, "title", "level:10"), "a level title earned")
	check(not Wardrobe.canWear(owned, 12, titles, "title", "level:15"), "not one still to come")
	check(not Wardrobe.canWear(owned, 12, titles, "title", "level:11"), "not a level with no title")
	equal(Wardrobe.titleText({ title = "level:10" }, 12, titles, "x"), titles[10], "a level title shows")
	equal(Wardrobe.titleText({ title = "title_hearthbound" }, 12, titles, "x"), "Hearthbound", "a cosmetic title shows")
	equal(Wardrobe.titleText({}, 12, titles, "best"), "best", "nothing chosen: the best level title")
	local options = Wardrobe.titleOptions({ title_hearthbound = true }, 10, titles)
	equal(options[1].id, "level:10", "the highest level title first")
	equal(options[#options].id, "title_hearthbound", "owned titles after")
	local worn = Wardrobe.wearOutfit({ name = "A", equipped = { trail = "trail_cinder", lantern = "lantern_first" } }, owned, 10, titles)
	equal(worn.trail, "trail_cinder", "an outfit puts back what you still own")
	equal(worn.lantern, nil, "and leaves out what you do not")
	local clean = Wardrobe.cleanEquipped({ trail = "trail_cinder", banner = "x", [3] = "y", lantern = 5 })
	equal(clean.trail, "trail_cinder", "keeps good slots")
	check(clean.banner == nil and clean.lantern == nil, "drops the rest")
	equal(#Wardrobe.cleanOutfits(nil), Wardrobe.OUTFITS, "three outfit slots")
	equal(Wardrobe.unseen({ trail_cinder = true, familiar_wisp = true, gone = true }, { trail_cinder = true }), 1, "one new")
	local migrated = Progression.migrate({ xp = 10, equipped = { trail = 7 }, outfits = "x" }, 100)
	check(next(migrated.equipped) == nil and #migrated.outfits == 3, "old saves get a clean Satchel")
end)

test("Ember shop and Pedlar: the same for everyone, fair and on the clock", function()
	local Wardrobe = load("Wardrobe")
	local Cosmetics = load("Cosmetics")
	for day = 20000, 20060 do
		local shop = Wardrobe.shopFor(day)
		equal(#shop, Wardrobe.SHOP_SIZE, "six a day")
		local seen, perSlot = {}, {}
		for _, offer in shop do
			local c = Cosmetics.byId[offer.id]
			check(c and c.source == "shop", `{offer.id} is a shop item`)
			check(not seen[offer.id], "no repeats")
			seen[offer.id] = true
			perSlot[c.slot] = (perSlot[c.slot] or 0) + 1
			check(perSlot[c.slot] <= 2, "at most two of a slot")
			equal(offer.price, c.price, "the shop's price")
		end
		equal(Wardrobe.shopFor(day)[1].id, shop[1].id, "the same all day")
	end
	local hour = 500000
	local pedlar = Wardrobe.pedlarFor(hour)
	equal(#pedlar, 3, "three offers")
	local own, deals = 0, 0
	for _, offer in pedlar do
		local c = Cosmetics.byId[offer.id]
		if c.source == "pedlar" then
			own += 1
		end
		if offer.deal then
			deals += 1
			check(offer.price < (c.price or 0), "a deal costs less")
		end
	end
	equal(own, 2, "two that only the Pedlar sells")
	equal(deals, 1, "one shop item for less")
	local base = hour * 3600
	check(Wardrobe.clock(base + 30).shower, "the shower on the hour")
	check(not Wardrobe.clock(base + Wardrobe.SHOWER_SECONDS + 1).shower, "for two minutes")
	check(Wardrobe.clock(base + 1800).pedlar, "the Pedlar at half past")
	check(not Wardrobe.clock(base + 1800 + Wardrobe.PEDLAR_SECONDS).pedlar, "for ten minutes")
	equal(Wardrobe.clock(base + 1700).pedlarNext, 100, "counts down to the Pedlar")
	equal(Wardrobe.priceNow("pedlar", pedlar[1].id, base + 1805), pedlar[1].price, "the Pedlar's price while here")
	equal(Wardrobe.priceNow("pedlar", pedlar[1].id, base + 100), nil, "nothing when the cart is gone")
	Wardrobe.shift = 1700
	check(Wardrobe.clock(base + 100).pedlar, "Studio can move the clock")
	Wardrobe.shift = 0
end)

test("The Training Yard: practice only, one hall of dummies", function()
	local Climbs = load("Climbs")
	local yard = Climbs.mode("yard")
	check(yard.practice, "the yard is practice")
	check(not yard.countsAsWin and not yard.resumable and not yard.heat and yard.completeXp == 0, "and pays and counts nothing")
	local plan = FloorGen.yard(1234)
	local types = {}
	local count = 0
	for _, room in plan.rooms do
		types[room.type] = true
		count += 1
	end
	equal(count, 2, "two rooms")
	check(types.start and types.yard, "a start room and the yard")
	local doors = 0
	for _ in plan.portals do
		doors += 1
	end
	equal(doors, 1, "joined by one doorway")
	check(plan.twist == nil, "no twist")
	for _, kind in { "dummy", "dummy_walker", "dummy_marked" } do
		check(SharedFoes[kind] and not SharedFoes[kind].contact and SharedFoes[kind].coins == 0, `{kind} never hurts and drops nothing`)
	end
end)

-- Parties ------------------------------------------------------------------------

local Parties = load("Parties")

test("Party codes: short, unambiguous, and read back from a Roblox invite", function()
	local n = 0
	local code = Parties.newCode(function(lo, hi)
		n += 7
		return lo + n % (hi - lo + 1)
	end)
	equal(#code, Parties.CODE_LENGTH, "the length")
	equal(Parties.cleanCode(string.lower(code)), code, "case does not matter")
	equal(Parties.cleanCode("O0I1LL"), nil, "letters that look alike are never used")
	equal(Parties.cleanCode(nil), nil, "nothing is not a code")
	local data = Parties.launchData(code)
	check(#data <= 200, "fits a Roblox invite")
	equal(Parties.fromLaunchData(data), code, "comes back out")
	equal(Parties.fromLaunchData("something else"), nil, "other launch data is ignored")
end)

test("Parties: join, fill up, pass the lead, and never two at once", function()
	local book = Parties.book()
	local party = Parties.create(book, 1, "AAAAAA")
	equal(party.leader, 1, "who starts it leads it")
	for id = 2, 4 do
		check(Parties.join(book, id, "AAAAAA") ~= nil, "joins")
	end
	local none, why = Parties.join(book, 5, "AAAAAA")
	check(none == nil and why ~= nil, "four at most")
	local gone, whyGone = Parties.join(book, 5, "ZZZZZZ")
	check(gone == nil and whyGone ~= nil, "a party that is gone says so")
	Parties.leave(book, 1)
	equal(party.leader, 2, "the lead passes to who joined next")
	equal(Parties.of(book, 1), nil, "and the leaver is free")
	Parties.create(book, 9, "BBBBBB")
	Parties.join(book, 3, "BBBBBB")
	equal(#party.members, 2, "joining another party leaves the first")
	equal(Parties.of(book, 3).code, "BBBBBB", "and belongs to the new one")
	Parties.leave(book, 2)
	Parties.leave(book, 4)
	equal(book.parties.AAAAAA, nil, "an empty party is forgotten")
end)

test("Parties: returning climbers find the same party again", function()
	local book = Parties.book()
	local party = Parties.arrive(book, 1, "AAAAAA")
	equal(party.leader, 1, "the first one back opens it")
	equal(Parties.arrive(book, 2, "AAAAAA"), party, "the next one joins it")
	equal(#party.members, 2, "together again")
end)

test("Parties: only the leader removes, and a removed player needs a new invite", function()
	local book = Parties.book()
	local party = Parties.create(book, 1, "AAAAAA")
	Parties.join(book, 2, "AAAAAA")
	Parties.join(book, 3, "AAAAAA")
	check(not Parties.remove(book, 2, 3), "a member cannot")
	check(not Parties.remove(book, 1, 1), "nor the leader themselves")
	check(Parties.remove(book, 1, 3), "the leader can")
	equal(Parties.join(book, 3, "AAAAAA"), nil, "the old code no longer lets them in")
	Parties.invited(party, 3)
	check(Parties.join(book, 3, "AAAAAA") ~= nil, "a new invite does")
	check(not Parties.promote(book, 2, 3), "a member cannot hand the lead on")
	check(Parties.promote(book, 1, 3) and party.leader == 3, "the leader can")
end)

test("The ready check: everyone, in time, or not at all", function()
	local book = Parties.book()
	local party = Parties.create(book, 1, "AAAAAA")
	Parties.join(book, 2, "AAAAAA")
	check(not Parties.allReady(party), "no check, not ready")
	Parties.startCheck(party, 100)
	check(party.ready[1], "whoever starts it is ready")
	check(not Parties.allReady(party), "the other is not yet")
	check(not Parties.expired(party, 100 + Parties.READY_SECONDS - 1), "there is time")
	check(Parties.expired(party, 100 + Parties.READY_SECONDS), "but not forever")
	Parties.setReady(party, 2, true)
	check(Parties.allReady(party), "all ready")
	Parties.join(book, 3, "AAAAAA")
	check(party.deadline == nil and not Parties.allReady(party), "a newcomer calls the check off")
	Parties.startCheck(party, 200)
	Parties.setMode(book, 1, "quick")
	check(party.deadline == nil, "so does a change of climb")
	check(not Parties.setMode(book, 2, "climb") and party.mode == "quick", "which only the leader makes")
	check(not Parties.setMode(book, 1, "nonsense"), "and only to a real climb")
end)

test("A party's heat: the leader's choice, never past the least of them", function()
	equal(Parties.heat("climb", 5, { 8, 3, 6 }), 3, "the lowest unlocked caps it")
	equal(Parties.heat("climb", 2, { 8, 3 }), 2, "the leader's own choice")
	equal(Parties.heat("quick", 5, { 8, 8 }), 0, "a Quick Climb has none")
	check(Parties.blocked("daily", { 9, 1 }) ~= nil, "the daily climb opens at level 3 for each")
	equal(Parties.blocked("daily", { 9, 3 }), nil, "and then for all")
	equal(Parties.blocked("climb", { 1, 1 }), nil, "a climb is open to anyone")
end)

test("Friend and Mentor bonuses", function()
	equal(Parties.friendBonus(0), 0, "alone")
	equal(Parties.friendBonus(2), 0.2, "a tenth each")
	equal(Parties.friendBonus(5), 0.3, "three tenths at most")
	check(Parties.mentor(40, { 10 }) and Parties.mentor(10, { 40 }), "thirty levels apart pays both")
	check(not Parties.mentor(40, { 11, 45 }), "closer does not")
	local base = { won = false, floorsCleared = 0, roomsCleared = 10, kills = 40, bossKilled = false, reactions = 0, crossReactions = 0 }
	base.relights, base.newDiscoveries, base.seconds = 0, 0, 60
	local alone = Progression.reward(table.clone(base))
	local with = table.clone(base)
	with.friends = 1
	with.mentor = true
	local both = Progression.reward(with)
	equal(both.xp, math.floor(alone.xp * 1.3 + 0.5), "a tenth and two tenths")
	local sum = 0
	for _, line in both.lines do
		sum += line.xp
	end
	equal(sum, both.xp, "and the lines add up")
end)

test("Asking to join a climb: room, a floor left, and the party's word", function()
	local climb = { mode = "climb", floor = 2, last = 5, count = 2 }
	check(Parties.canAsk(climb), "a climb with room")
	local function with(key, value)
		local c = table.clone(climb)
		c[key] = value
		return Parties.canAsk(c)
	end
	check(not with("count", 4), "a full one is closed")
	check(not with("floor", 5), "so is the last floor")
	check(not with("mode", "daily"), "and the daily climb")
	check(not with("mode", "yard"), "and the Training Yard")
	equal(Parties.vote(1, 0, 1, false), true, "alone, a yes is enough")
	equal(Parties.vote(1, 0, 2, false), nil, "of two, one yes waits for the other")
	equal(Parties.vote(1, 0, 2, true), true, "until the time is up")
	equal(Parties.vote(1, 1, 2, false), false, "a split party says no")
	equal(Parties.vote(2, 0, 3, false), true, "two of three is enough")
	equal(Parties.vote(0, 0, 3, true), false, "silence is a no")
	local Climbs = load("Climbs")
	check(Climbs.countsFrom(3, 5) and not Climbs.countsFrom(4, 5), "a win counts from the middle floor or lower")
	equal(Climbs.catchUp(1), 0, "nothing to catch up on at the start")
	equal(Climbs.catchUp(3), 4, "two relics for each floor missed")
end)

-- Guilds -------------------------------------------------------------------------

local Guilds = load("Guilds")

local function guildOf(members: number)
	local g = Guilds.new("g1", "Night Lamps", "LAMP", 1, "Ash", 1000)
	g.join = "open"
	for id = 2, members do
		Guilds.join(g, id, `P{id}`, 1000)
	end
	return g
end

test("Guild names and tags: tidy, sized, and compared without case", function()
	equal(Guilds.cleanName("  Night   Lamps "), "Night Lamps", "spaces are tidied")
	equal(Guilds.cleanName("ab"), nil, "three characters at least")
	equal(Guilds.cleanName(string.rep("a", 21)), nil, "twenty at most")
	equal(Guilds.cleanName("<b>Loud</b>"), nil, "no markup")
	equal(Guilds.cleanName("Ночь"), "Ночь", "any alphabet")
	equal(Guilds.nameKey("Night Lamps"), Guilds.nameKey("night lamps"), "one name, whatever the case")
	equal(Guilds.cleanTag("lamp"), "LAMP", "tags are capitals")
	equal(Guilds.cleanTag("LA"), nil, "three letters at least")
	equal(Guilds.cleanTag("L4MP"), nil, "letters only")
end)

test("Joining a guild: open, by request, or by invite", function()
	local g = guildOf(1)
	check(Guilds.join(g, 2, "Bryn", 1000), "open to anyone")
	g.join = "request"
	local joined, why = Guilds.join(g, 3, "Cole", 1000)
	check(not joined and why == "requested" and g.requests["3"], "a request waits")
	check(not Guilds.decide(g, 2, 3, true, 1000), "a member cannot answer it")
	check(Guilds.decide(g, 1, 3, true, 1000) and g.members["3"], "the leader can")
	equal(g.requests["3"], nil, "and it is gone")
	g.join = "invite"
	check(not Guilds.join(g, 4, "Dara", 1000), "closed without an invite")
	check(not Guilds.invite(g, 2, 4, 1000), "a member cannot invite")
	check(Guilds.invite(g, 1, 4, 1000), "the leader can")
	check(not Guilds.join(g, 4, "Dara", 1000 + Guilds.INVITE_SECONDS + 1), "an old invite has run out")
	check(Guilds.join(g, 4, "Dara", 1001), "a fresh one lets them in")
end)

test("A guild has room for forty, and more as it grows", function()
	local g = guildOf(40)
	local ok = Guilds.join(g, 41, "Late", 1000)
	check(not ok, "full")
	equal(Guilds.slots(1), 40, "forty at first")
	equal(Guilds.slots(Guilds.MAX_LEVEL), 50, "fifty at the top")
end)

test("Ranks: who may do what to whom", function()
	local g = guildOf(4)
	check(not Guilds.setRank(g, 2, 3, "officer"), "only the leader names officers")
	check(Guilds.setRank(g, 1, 2, "officer"), "Bryn is one")
	check(Guilds.setRank(g, 1, 3, "officer"), "Cole too")
	check(not Guilds.setRank(g, 1, 4, "leader"), "the lead is handed over, not given as a rank")
	check(Guilds.remove(g, 2, 4), "an officer removes a member")
	check(not Guilds.remove(g, 2, 3), "but not another officer")
	check(not Guilds.remove(g, 2, 1), "nor the leader")
	check(Guilds.setMotd(g, 2, "Climb!"), "officers write the message of the day")
	check(not Guilds.setJoin(g, 2, "open"), "but the leader decides who may join")
	check(Guilds.setLead(g, 1, 3), "the lead passes on")
	equal(g.leader, 3, "to Cole")
	equal(g.members["1"].r, "officer", "and the old leader stays an officer")
end)

test("A leaving leader hands over, and the last one out closes the guild", function()
	local g = guildOf(3)
	Guilds.setRank(g, 1, 3, "officer")
	equal(Guilds.leave(g, 1), "left", "the leader goes")
	equal(g.leader, 3, "an officer takes over before a member who joined earlier")
	equal(g.members["3"].r, "leader", "with the rank")
	Guilds.leave(g, 2)
	equal(Guilds.leave(g, 3), "closed", "nobody left")
end)

test("Guild levels: from what members earn, opening looks and places", function()
	equal(Guilds.levelOf(0), 1, "starts at one")
	local last = 0
	for level = 1, Guilds.MAX_LEVEL - 1 do
		local at = Guilds.xpFor(level + 1)
		check(at > last, "each level takes more")
		equal(Guilds.levelOf(at), level + 1, `level {level + 1} at its XP`)
		equal(Guilds.levelOf(at - 1), level, "and not a point before")
		last = at
	end
	equal(Guilds.levelOf(10 ^ 9), Guilds.MAX_LEVEL, "stops at the top")
	local g = guildOf(1)
	local late = Guilds.SHAPES[#Guilds.SHAPES]
	check(not Guilds.setEmblem(g, 1, { shape = late.id, cloth = "ember", metal = "brass" }), "a later shape waits for its level")
	check(Guilds.setEmblem(g, 1, { shape = Guilds.SHAPES[2].id, cloth = "moss", metal = "brass" }), "an early one is open")
	equal(g.emblem.cloth, "moss", "and hangs")
	g.xp = Guilds.xpFor(Guilds.MAX_LEVEL)
	check(Guilds.setEmblem(g, 1, { shape = late.id, cloth = "ember", metal = "brass" }), "everything is open at the top")
end)

test("The weekly contract: shared, counted, paid once to those who helped", function()
	local g = guildOf(3)
	Guilds.startWeek(g, 50, 1000)
	local contract = g.contract
	check(contract.goal > 0 and Guilds.CONTRACTS[contract.kind], "there is one")
	local again = guildOf(3)
	Guilds.startWeek(again, 50, 1000)
	equal(again.contract.kind, contract.kind, "the same for this guild all week")
	local work = { xp = 500 }
	work[contract.kind] = contract.goal - 1
	Guilds.contribute(g, 1, work, 50, 1000)
	equal(Guilds.owed(g, 1, 0), nil, "not done yet")
	equal(g.members["1"].w, 500, "XP counts for the member")
	equal(g.weekXp, 500, "for the week")
	equal(g.xp, 500, "and for the guild")
	local last = { xp = 100 }
	last[contract.kind] = 5
	Guilds.contribute(g, 2, last, 50, 1000)
	equal(Guilds.owed(g, 1, 0), 50, "Ash is owed week 50")
	equal(Guilds.owed(g, 1, 50), nil, "once")
	equal(Guilds.owed(g, 3, 0), nil, "and not someone who did not help")
	Guilds.startWeek(g, 51, 1000)
	equal(g.weekXp, 0, "a new week starts at nothing")
	equal(g.members["1"].w, 0, "for members too")
	equal(g.xp, 600, "the guild keeps its XP")
	equal(Guilds.owed(g, 2, 0), 50, "last week's is still paid to whoever was away")
	Guilds.startWeek(g, 53, 1000)
	equal(Guilds.owed(g, 2, 0), nil, "but not forever")
end)

test("A bigger guild's contract asks for more, a small one's can be done alone", function()
	local small, big = guildOf(1), guildOf(20)
	Guilds.startWeek(small, 50, 1000)
	Guilds.startWeek(big, 50, 1000)
	equal(big.contract.goal, small.contract.goal * 20, "in step with its members")
	local sleepy = guildOf(20)
	Guilds.startWeek(sleepy, 50, 1000 + 30 * 86400)
	equal(sleepy.contract.goal, small.contract.goal, "members long away are not counted")
end)

test("A damaged guild record is repaired, or refused", function()
	equal(Guilds.clean(nil), nil, "nothing")
	equal(Guilds.clean({ id = "x" }), nil, "no members")
	local g = guildOf(2)
	g.requests, g.invites, g.emblem, g.contract = nil, nil, { shape = "nope" }, nil
	local fixed = Guilds.clean(g)
	check(fixed.requests and fixed.invites, "missing lists come back")
	check(Guilds.shapeById[fixed.emblem.shape], "an unknown emblem becomes a plain one")
	g.leader = 99
	equal(Guilds.clean(g).leader, 1, "a guild always has a leader")
end)

test("Climbing with a guildmate pays 5% more Embers and nothing else", function()
	local base = { won = true, floorsCleared = 5, roomsCleared = 30, kills = 150, bossKilled = true, reactions = 40, crossReactions = 0 }
	base.relights, base.newDiscoveries, base.seconds = 0, 0, 60
	local alone = Progression.reward(table.clone(base))
	base.guildmate = true
	local with = Progression.reward(base)
	equal(with.xp, alone.xp, "the same XP")
	equal(with.embers, math.floor(alone.embers * 1.05 + 0.5), "a twentieth more Embers")
	equal(with.lines[#with.lines].embers, with.embers - alone.embers, "shown on its own line")
end)

test("Asking to join, then changing your mind", function()
	local g = guildOf(2)
	g.join = "request"
	Guilds.join(g, 3, "Cole", 1000)
	check(Guilds.withdraw(g, 3) and g.requests["3"] == nil, "the request is taken back")
	check(not Guilds.withdraw(g, 3), "once")
	check(Guilds.withdraw(g, 2) and g.members["2"] == nil, "someone let in after they joined another guild is taken off")
	check(not Guilds.withdraw(g, 1), "but never the leader")
end)

test("A guild's message: one tidy line, cut to length", function()
	equal(Guilds.cleanMotd("  Raid\n tonight  "), "Raid tonight", "one line")
	equal(utf8.len(Guilds.cleanMotd(string.rep("я", 400))), Guilds.MOTD_LENGTH, "cut by letters, not bytes")
	equal(Guilds.cleanMotd(5), nil, "text only")
	equal(Guilds.cleanMotd("\255\254"), nil, "and readable text")
	equal(Guilds.cleanMotd(""), "", "or none")
end)

test("Marks buy cosmetics and nothing else", function()
	local Cosmetics = load("Cosmetics")
	local shelf = Cosmetics.valor()
	check(#shelf >= 6, "a shelf of them")
	for i, c in shelf do
		equal(c.source, "valor", c.id)
		check(c.marks and c.marks >= Guilds.CONTRACT_MARKS, `{c.id} has a price in Marks`)
		equal(c.price, nil, `{c.id} has none in Embers`)
		check(i == 1 or shelf[i - 1].marks <= c.marks, "cheapest first")
	end
	check(shelf[1].marks <= 2 * Guilds.CONTRACT_MARKS, "the first is two contracts away at most")
	local Wardrobe = load("Wardrobe")
	local first = shelf[1]
	equal(Wardrobe.priceNow("valor", first.id, 0), first.marks, "always on the shelf")
	equal(Wardrobe.priceNow("valor", "trail_moss", 0), nil, "Ember goods are not")
	for day = 1, 60 do
		equal(Wardrobe.priceNow("shop", first.id, day * 86400), nil, "and Embers never buy it")
	end
	equal(Wardrobe.CURRENCY.valor.field, "marks", "paid in Marks")
	equal(Wardrobe.CURRENCY.shop.field, "embers", "the shop in Embers")
end)

test("The Journey asks for everything the game has", function()
	local Journey = load("Journey")
	for _, id in { "cosmetic", "guild" } do
		check(Journey.byId[id].ready, `{id} is on it`)
	end
end)

-- Events, seasons and the Lantern Pass ---------------------------------------------

local function utc(year: number, month: number, day: number, hour: number?, min: number?): number
	-- Days since 1970 for a date (the civil calendar), so tests can name dates.
	local y = if month <= 2 then year - 1 else year
	local era = y // 400
	local yoe = y - era * 400
	local doy = (153 * (month + (if month > 2 then -3 else 9)) + 2) // 5 + day - 1
	local doe = yoe * 365 + yoe // 4 - yoe // 100 + doy
	return (era * 146097 + doe - 719468) * 86400 + (hour or 0) * 3600 + (min or 0) * 60
end

test("Heat goes to 15, and the last five bring new rules", function()
	local Heat = load("Heat")
	equal(Heat.MAX, 15)
	equal(#Heat.LEVELS, 15)
	local ten, fifteen = Heat.rules(10), Heat.rules(15)
	equal(ten.dead, 0, "no more dead lanterns at 10")
	check(Heat.rules(11).dead > 0, "11 puts lanterns out")
	check(Heat.rules(12).health > ten.health, "12 hardens foes again")
	check(Heat.rules(13).tempo > ten.tempo, "13 quickens them")
	check(Heat.rules(14).kindleFade > 1, "14 cools your kindle")
	equal(fifteen.startHearts, 2, "15 costs a whole heart")
	check(fifteen.bossHealth > ten.bossHealth, "and hardens bosses")
	for level = 11, 15 do
		check(Heat.rewardScale(level) > Heat.rewardScale(level - 1), `{level} pays more`)
	end
	equal(#Heat.lines(15), 15)
end)

test("Twists change a climb's rules on top of heat", function()
	local Heat, Twists = load("Heat"), load("Twists")
	local plain = Heat.rules(0)
	local rules = Twists.apply(Heat.rules(3), { "slow_fuse" })
	equal(rules.burnTime, 2, "embers burn twice as long")
	equal(rules.tempo, Heat.rules(3).tempo, "heat still holds")
	equal(Heat.rules(0).burnTime, plain.burnTime, "the heat table is not changed")
	local stacked = Twists.apply(Heat.rules(0), { "full_house", "fever", "thin_fires" })
	check(stacked.encounter > 1 and stacked.tempo > 1 and stacked.restHeal == 1, "three stack")
	local damp = Twists.apply(Heat.rules(0), { "rising_damp" })
	equal(damp.layers[1].patch, "flooded", "pools on every floor")
	equal(#Twists.apply(Heat.rules(0), { "nonsense" }).layers, 0, "an unknown id does nothing")
	for _, list in { Twists.WEEKLY, Twists.GAUNTLET } do
		check(#list >= 8, "enough to go round")
		for _, id in list do
			local t = Twists.byId[id]
			check(t and #t.name > 0 and #t.line > 0, id)
			local changed = false
			local r = Twists.apply(Heat.rules(0), { id })
			for key, value in Heat.rules(0) do
				if key == "layers" then
					changed = changed or #r.layers > 0
				elseif r[key] ~= value then
					changed = true
				end
			end
			check(changed, `{id} changes something`)
		end
	end
	equal(#Twists.clean({ "slow_fuse", 5, "nonsense", "slow_fuse" }), 1, "a ticket's list is checked")
	equal(#Twists.clean(nil), 0)
end)

test("Weekend Kindling: Friday 18:00 to Monday 00:00 UTC", function()
	local Calendar = load("Calendar")
	-- 2026-12-25 is a Friday.
	equal(Calendar.kindling(utc(2026, 12, 25, 17, 59)).on, false, "a minute early")
	local open = Calendar.kindling(utc(2026, 12, 25, 18))
	equal(open.on, true, "on the dot")
	equal(open.left, 54 * 3600, "54 hours of it")
	equal(Calendar.kindling(utc(2026, 12, 27, 23, 59)).on, true, "Sunday night")
	local shut = Calendar.kindling(utc(2026, 12, 28))
	equal(shut.on, false, "Monday")
	equal(shut.nextIn, 4 * 86400 + 18 * 3600)
	-- The owner's switch.
	local at = utc(2026, 12, 23)
	equal(Calendar.kindling(at, { kindling = "on", kindlingUntil = at + 3600 }).on, true)
	equal(Calendar.kindling(at, { kindling = "on", kindlingUntil = at + 3600 }).left, 3600)
	equal(Calendar.kindling(at + 3600, { kindling = "on", kindlingUntil = at + 3600 }).on, false, "and it runs out")
	equal(Calendar.kindling(utc(2026, 12, 26), { kindling = "off" }).on, false, "paused")
	equal(
		Calendar.kindling(utc(2026, 12, 26), { kindling = "on", kindlingUntil = utc(2026, 12, 25) }).on,
		true,
		"an old switch leaves the weekend alone"
	)
end)

test("The Weekly Twist changes every Monday and works through them all", function()
	local Calendar, Twists, Daily = load("Calendar"), load("Twists"), load("Daily")
	local monday = utc(2026, 12, 21)
	equal(Calendar.weeklyTwist(monday), Calendar.weeklyTwist(monday + 7 * 86400 - 1), "all week")
	local week = Daily.weekOf(Daily.dayOf(monday))
	local n = #Twists.WEEKLY
	local last = nil
	for block = 0, 11 do
		local first = (week // n + block) * n
		local seen = {}
		for w = first, first + n - 1 do
			local id = Calendar.weeklyTwist(Daily.weekStart(w) * 86400)
			check(Twists.byId[id], `{id} is a twist`)
			check(not seen[id], "no repeats in a round")
			check(id ~= last, "never two weeks running")
			seen[id] = true
			last = id
		end
	end
	equal(Calendar.weeklyTwist(monday, { twist = "open_house" }), "open_house", "the owner can choose")
	equal(Calendar.weeklyTwist(monday, { twist = "none" }), nil, "or turn it off")
	check(Calendar.weeklyTwist(monday, { twist = "nonsense" }) ~= nil, "a bad id is ignored")
end)

test("The Gauntlet: one seed and three different twists a week", function()
	local Calendar, Twists = load("Calendar"), load("Twists")
	local seeds = {}
	for i = 0, 59 do
		local at = utc(2026, 12, 21) + i * 7 * 86400
		local g = Calendar.gauntlet(at)
		equal(g.seed, Calendar.gauntlet(at + 6 * 86400).seed, "the same all week")
		check(g.seed >= 1 and g.seed < 2147483647, "a seed a ticket can carry")
		check(not seeds[g.seed], "new each week")
		seeds[g.seed] = true
		equal(#g.twists, 3)
		local groups = {}
		for _, id in g.twists do
			local t = Twists.byId[id]
			check(table.find(Twists.GAUNTLET, id), id)
			check(not groups[t.group], `{table.concat(g.twists, ", ")} do not double up`)
			groups[t.group] = true
		end
		equal(g.ends - g.starts, 7 * 86400)
	end
end)

test("The Gauntlet's chest grows with the floors reached, and only the gain is paid", function()
	local Gauntlet = load("Gauntlet")
	equal(Gauntlet.chest(0).embers, 0)
	for floors = 1, 5 do
		check(Gauntlet.chest(floors).embers > Gauntlet.chest(floors - 1).embers, `{floors} floors`)
	end
	local first = Gauntlet.gain(0, 2)
	local more = Gauntlet.gain(2, 5)
	equal(first.embers + more.embers, Gauntlet.chest(5).embers, "in two goes or one")
	equal(first.light + more.light, Gauntlet.chest(5).light)
	equal(Gauntlet.gain(4, 2).embers, 0, "a worse climb pays nothing more")
	local record = Gauntlet.clean(nil, 12)
	equal(record.week, 12)
	record.floors, record.best = 3, 30500
	equal(Gauntlet.clean(record, 12).floors, 3, "kept all week")
	equal(Gauntlet.clean(record, 13).floors, 0, "fresh on Monday")
end)

test("The Gauntlet as a climb: seeded, no heat, open at level 10", function()
	local Climbs, Gauntlet, Parties = load("Climbs"), load("Gauntlet"), load("Parties")
	local mode = Climbs.MODES.gauntlet
	equal(mode.floors, 5)
	equal(mode.heat, false)
	equal(mode.resumable, false, "one board for everyone")
	equal(mode.seeded, true)
	equal(Climbs.MODES.daily.seeded, true)
	check(not Climbs.MODES.climb.seeded)
	equal(Climbs.gentle({ 0 }, "gauntlet", 0), false, "never gentle")
	check(Parties.blocked("gauntlet", { Gauntlet.LEVEL - 1, 40 }) ~= nil, "too low")
	equal(Parties.blocked("gauntlet", { Gauntlet.LEVEL }), nil)
	equal(Parties.canAsk({ mode = "gauntlet", floor = 1, last = 5, count = 1 }), false, "nobody joins midway")
	equal(Climbs.requiredLevel("gauntlet"), Gauntlet.LEVEL)
	equal(Climbs.requiredLevel("daily"), 3)
	equal(Climbs.requiredLevel("climb"), 1)
	equal(load("Journey").byId.gauntlet.ready, true, "the Journey's last step is open")
end)

test("Seasons: eight weeks each, one after another", function()
	local Calendar = load("Calendar")
	local s = Calendar.season(utc(2026, 12, 21))
	equal(s.number, 1)
	equal(s.starts, utc(2026, 12, 21))
	equal(s.ends, utc(2027, 2, 15))
	equal(Calendar.season(utc(2027, 2, 14, 23, 59)).number, 1, "the last minute")
	equal(Calendar.season(utc(2027, 2, 15)).number, 2, "the next one starts at once")
	equal(Calendar.season(utc(2026, 12, 1)).number, 1, "never before the first")
	check(Calendar.season(utc(2027, 2, 15)).def.id ~= s.def.id, "a new theme")
	for i = 0, 20 do
		local at = utc(2026, 12, 21) + i * 56 * 86400
		equal(Calendar.season(at).number, i + 1)
		check(#Calendar.season(at).def.name > 0)
	end
end)

test("The Lantern Pass: fifty free tiers, and something to wear along the way", function()
	local Season, Cosmetics = load("Season"), load("Cosmetics")
	for index, def in Season.SEASONS do
		local worn, glimmers = 0, 0
		for tier = 1, Season.TIERS do
			local r = Season.reward(def, tier)
			check(r.embers > 0 or r.glimmers > 0 or r.cosmetic, `season {index} tier {tier} holds something`)
			glimmers += r.glimmers
			if r.cosmetic then
				local c = Cosmetics.byId[r.cosmetic]
				check(c, `{r.cosmetic} exists`)
				equal(c.source, "season", c.id)
				check(string.find(Cosmetics.howToGet(c), def.name, 1, true), `{c.id} says which season`)
				worn += 1
			end
		end
		check(worn >= 6, "six to wear")
		equal(glimmers, 40, "a few Glimmers, free")
		check(Season.reward(def, Season.TIERS).cosmetic, "the last tier is worth reaching")
		check(Cosmetics.byId[def.questReward], "and one for the season's quests")
		check(#def.quests == 10, "ten season quests")
	end
	check(Season.reward(Season.SEASONS[1], 51).embers > 0, "past the end, a little more")
end)

test("The Lantern Pass: Light turns into tiers, collected once", function()
	local Season = load("Season")
	local def = Season.SEASONS[1]
	local r = Season.clean(nil, 1)
	equal(Season.tier(r), 0)
	Season.addLight(r, 250)
	equal(Season.tier(r), 2)
	local waiting = Season.collect(r, def)
	equal(#waiting, 2)
	equal(waiting[1].tier, 1)
	equal(#Season.collect(r, def), 0, "only once")
	Season.addLight(r, 50)
	equal(Season.waiting(r), 1)
	-- A saved record comes back as it was; a damaged one is repaired.
	local again = Season.clean({ number = 1, light = 300, claimed = 2, quests = { [def.quests[1].id] = 5, junk = 3 }, done = {} }, 1)
	equal(again.light, 300)
	equal(again.claimed, 2)
	equal(again.quests.junk, nil)
	equal(Season.clean({ number = 1, light = -5, claimed = 99 }, 1).claimed, 0, "never ahead of its Light")
end)

test("When a season ends, what was left on the pass is handed over", function()
	local Season = load("Season")
	local r = Season.clean(nil, 1)
	Season.addLight(r, 520)
	Season.collect(r, Season.SEASONS[1])
	Season.addLight(r, 200)
	local fresh, left = Season.roll(r, 2)
	equal(fresh.number, 2)
	equal(fresh.light, 0)
	equal(#left, 2, "the two tiers never collected")
	equal(left[1].tier, 6)
	local same, none = Season.roll(fresh, 2)
	equal(same, fresh, "nothing to do in the same season")
	equal(#none, 0)
end)

test("Season quests count all season, pay Light once, and the set pays a cosmetic", function()
	local Season, Quests = load("Season"), load("Quests")
	local def = Season.SEASONS[1]
	local r = Season.clean(nil, 1)
	local before = r.light
	local quest = def.quests[1]
	local done = Season.advance(r, def, { [quest.stat] = quest.need - 1 })
	equal(#done.finished, 0)
	equal(Season.progress(r, quest), quest.need - 1)
	done = Season.advance(r, def, { [quest.stat] = 5 })
	check(#done.finished >= 1, "finished")
	check(r.light >= before + Season.QUEST_LIGHT)
	equal(done.all, false)
	local all = {}
	for _, q in def.quests do
		all[q.stat] = 100000
	end
	done = Season.advance(r, def, all)
	equal(done.all, true, "the set is done")
	equal(Season.advance(r, def, all).all, false, "and pays once")
	-- A few climbs a week finish the free track: two days' dailies and
	-- three weeklies a week, and the season's quests.
	local light = 8 * (2 * Quests.DAILY_COUNT * Season.DAILY_LIGHT + 3 * Season.WEEKLY_LIGHT) + 10 * Season.QUEST_LIGHT
	check(light >= Season.TIERS * Season.TIER_LIGHT * 0.9, `{light} Light from a light season`)
	check(light <= Season.TIERS * Season.TIER_LIGHT * 1.6, "without being over in a week")
end)

test("Holidays: on their dates every year, across New Year too", function()
	local Calendar = load("Calendar")
	local day = Calendar.holiday(utc(2026, 12, 21))
	equal(day.def.id, "midwinter")
	equal(day.run, "midwinter:2026")
	equal(Calendar.holiday(utc(2027, 1, 3)).run, "midwinter:2026", "still last year's")
	equal(Calendar.holiday(day.ends), nil, "over")
	equal(Calendar.holiday(day.ends - 1).run, day.run)
	equal(Calendar.holiday(utc(2027, 12, 30)).run, "midwinter:2027", "a rerun")
	equal(Calendar.holiday(utc(2027, 3, 25)).def.id, "thaw")
	equal(Calendar.holiday(utc(2027, 7, 1)), nil)
	local nxt = Calendar.nextHoliday(utc(2027, 7, 1))
	equal(nxt.run, "midwinter:2027")
	equal(Calendar.nextHoliday(utc(2026, 12, 22)).def.id, "thaw", "not the one that is on")
	equal(Calendar.holiday(utc(2026, 12, 25), { holiday = "none" }), nil, "the owner can end it")
	local called = Calendar.holiday(utc(2027, 7, 1), { holiday = "thaw" })
	equal(called.def.id, "thaw", "or call one early")
	equal(called.run, "thaw:2027")
end)

test("Holidays: quests, tokens and a shop that a few evenings can empty", function()
	local Holidays, Cosmetics, Twists = load("Holidays"), load("Cosmetics"), load("Twists")
	for _, def in Holidays.list do
		equal(#def.quests, 5, `{def.id} quests`)
		check(#def.shop >= 4, `{def.id} shop`)
		local total = 0
		for _, offer in def.shop do
			local c = Cosmetics.byId[offer.id]
			check(c and c.source == "holiday", offer.id)
			check(string.find(Cosmetics.howToGet(c), def.name, 1, true), `{c.id} says when`)
			total += offer.tokens
		end
		check(Twists.byId[def.twist], `{def.id} touches the tower`)
		local fromQuests = #def.quests * Holidays.QUEST_TOKENS
		local win = Holidays.tokens({ rooms = 38, bosses = 5, won = true }, false)
		local climbs = (total - fromQuests) / win
		check(climbs >= 6 and climbs <= 20, `{def.id} takes {climbs} won climbs`)
	end
	equal(
		Holidays.tokens({ rooms = 10, bosses = 1, won = false }, true),
		2 * Holidays.tokens({ rooms = 10, bosses = 1, won = false }, false),
		"double at Weekend Kindling"
	)
	local r = Holidays.clean(nil, "midwinter:2026")
	r.tokens = 30
	local fresh, embers = Holidays.roll(r, "thaw:2027")
	equal(fresh.run, "thaw:2027")
	equal(fresh.tokens, 0)
	equal(embers, 30 * Holidays.TOKEN_EMBERS, "what was left turns into Embers")
	local same, none = Holidays.roll(fresh, "thaw:2027")
	equal(same, fresh)
	equal(none, 0)
	local _, gone = Holidays.roll(r, nil)
	equal(gone, 30 * Holidays.TOKEN_EMBERS, "also when nothing follows")
end)

test("Leagues: by level, and frames for the top of each", function()
	local Leagues = load("Leagues")
	equal(Leagues.of(1).id, "wick")
	equal(Leagues.of(29).id, "wick")
	equal(Leagues.of(30).id, "lantern")
	equal(Leagues.of(79).id, "lantern")
	equal(Leagues.of(80).id, "beacon")
	equal(Leagues.of(240).id, "beacon")
	equal(Leagues.placesFor(0, 0.1), 0)
	equal(Leagues.placesFor(4, 0.1), 1, "somebody always earns it")
	equal(Leagues.placesFor(100, 0.1), 10)
	equal(Leagues.placesFor(101, 0.1), 11)
	-- Ties at the cutoff all make it.
	local cut = Leagues.cutoffs({ 90, 80, 80, 70, 60, 50, 40, 30, 20, 10, 5, 4 }, 12)
	equal(cut.top1, 90)
	equal(cut.top10, 80, "two places in twelve")
	equal(Leagues.earned(80, cut), "top10")
	equal(Leagues.earned(90, cut), "top1")
	equal(Leagues.earned(79, cut), nil)
	equal(Leagues.earned(0, { top1 = 0, top10 = 0 }), nil, "an empty board pays nobody")
end)

test("Highest heat this season: heat first, then the faster win", function()
	local Leagues = load("Leagues")
	check(Leagues.heatScore(6, 3000) > Leagues.heatScore(5, 600))
	check(Leagues.heatScore(6, 900) > Leagues.heatScore(6, 901))
	equal(Leagues.heatText(Leagues.heatScore(6, 905)), "Heat 6 in 15:05")
	equal(Leagues.heatScore(0, 900), 0, "heat 0 is not on the board")
end)

test("The community goal: grows with the players, never out of reach", function()
	local Community = load("Community")
	local seen = {}
	for week = 2970, 2970 + 11 do
		seen[Community.goalOf(week).stat] = true
	end
	local n = 0
	for _ in seen do
		n += 1
	end
	check(n >= 4, "it changes")
	local g = Community.goalOf(2970)
	equal(Community.need(g, 1), g.base)
	equal(Community.nextScale(1, 2), 2.2, "a tenth more than last week")
	equal(Community.nextScale(5, 0.5), 2.75, "easier after a quiet week")
	equal(Community.nextScale(1, 0), 1, "never under the base")
	equal(Community.nextScale(2, 100), 20, "never ten times over at once")
	check(Community.need(g, 2.2) % 50 == 0, "a round number")
	check(#Community.text(g, 12500) > 0)
	check(string.find(Community.text(g, 12500), "12,500", 1, true), "with commas")
end)

test("The owner's /live command", function()
	local Calendar = load("Calendar")
	local now = utc(2027, 1, 20)
	local live, reply = Calendar.command({}, "kindling on 48", now)
	equal(live.kindling, "on")
	equal(live.kindlingUntil, now + 48 * 3600)
	check(#reply > 0)
	live = Calendar.command(live, "twist open_house", now)
	equal(live.twist, "open_house")
	equal(live.kindling, "on", "one thing at a time")
	local same, why = Calendar.command(live, "twist nonsense", now)
	equal(same, nil, "a bad id changes nothing")
	check(string.find(why, "open_house", 1, true), "and lists the good ones")
	live = Calendar.command(live, "twist auto", now)
	equal(live.twist, "")
	live = Calendar.command(live, "holiday thaw", now)
	equal(live.holiday, "thaw")
	live = Calendar.command(live, "news Servers restart at six", now)
	equal(live.news, "Servers restart at six")
	check(live.newsUntil > now, "for a while")
	live = Calendar.command(live, "news off", now)
	equal(live.news, "")
	local none, help = Calendar.command(live, "", now)
	equal(none, nil)
	check(string.find(help, "kindling", 1, true), "says how")
	local cleaned = Calendar.cleanLive({ kindling = 5, twist = "nonsense", holiday = {}, news = string.rep("a", 900) })
	equal(cleaned.kindling, "auto")
	equal(cleaned.twist, "")
	equal(cleaned.holiday, "")
	check(#cleaned.news <= 200)
	equal(Calendar.cleanLive(nil).kindling, "auto")
end)

test("A pair of wardens is only as sturdy as the smaller half of a party", function()
	local Raids = load("Raids")
	equal(Raids.hands(2, false), 2, "one boss takes everyone")
	equal(Raids.hands(3, false), 3)
	equal(Raids.hands(2, true), 2)
	check(Raids.hands(3, true) > 2 and Raids.hands(3, true) < 2.5, "a third climber has only one side to stand on")
	equal(Raids.hands(4, true), 4)
	equal(Raids.hands(1, true), 1, "a tester alone")
end)

test("Reminders: one a day, for tomorrow, and only when they mean something", function()
	local Reminders = load("Reminders")
	local now = utc(2027, 1, 20, 16, 30)
	local r = Reminders.plan({ level = 8, streak = 1 }, now)
	equal(r.kind, "daily")
	equal(r.at, now + 86400, "at the hour they like to play")
	local s = Reminders.plan({ level = 8, streak = 5 }, now)
	equal(s.kind, "streak")
	equal(s.streak, 5)
	local late = Reminders.plan({ level = 8, streak = 5 }, utc(2027, 1, 20, 23, 40))
	equal(late.at, utc(2027, 1, 21, 21), "with time left to come back")
	equal(Reminders.plan({ level = 1, streak = 1 }, now), nil, "not before the daily climb opens")
	local night = Reminders.plan({ level = 25, streak = 5, raidAt = now + 30 * 3600 }, now)
	equal(night.kind, "raid", "the guild's raid night comes first")
	equal(night.at, now + 29 * 3600, "an hour before it")
	equal(Reminders.plan({ level = 25, streak = 5, raidAt = now + 5 * 86400 }, now).kind, "streak", "there is time for others till then")
	equal(Reminders.plan({ level = 25, streak = 5, raidAt = now + 4000 }, now).kind, "streak", "they are here, and hear it in the game")
	equal(Reminders.plan({ level = 9, streak = 5, raidAt = now + 30 * 3600 }, now).kind, "streak", "raids are closed to them")
end)

test("Old saves get this season's record and keep everything else", function()
	local Progression = load("Progression")
	local old = { version = 6, xp = 5000, embers = 77, owned = { trail_moss = true }, heatUnlocked = 10 }
	local p = Progression.migrate(old, utc(2026, 12, 22))
	equal(p.version, Progression.PROFILE_VERSION)
	equal(p.embers, 77)
	equal(p.season.light, 0)
	equal(p.season.claimed, 0)
	equal(p.holiday.tokens, 0)
	equal(p.gauntlet.floors, 0)
	equal(p.heatUnlocked, 10)
	local broken = Progression.migrate({ season = 5, holiday = { tokens = "x" }, gauntlet = { floors = 0 / 0 } }, utc(2026, 12, 22))
	equal(broken.season.light, 0)
	equal(broken.holiday.tokens, 0)
	equal(broken.gauntlet.floors, 0)
end)

test("Starting a climb: the seed and twists each kind carries", function()
	local Calendar, Daily = load("Calendar"), load("Daily")
	local now = utc(2027, 1, 20)
	local g = Calendar.gauntlet(now)
	local run = Calendar.launch("gauntlet", now, false)
	equal(run.seed, g.seed)
	equal(table.concat(run.twists, " "), table.concat(g.twists, " "))
	equal(Calendar.launch("daily", now, false).seed, Daily.seedOf(Daily.dayOf(now)))
	equal(#Calendar.launch("daily", now, false).twists, 0, "the daily tower stays as it is")
	local climb = Calendar.launch("climb", now, false)
	equal(climb.seed, nil, "a new tower every time")
	equal(climb.twists[1], Calendar.weeklyTwist(now))
	equal(#Calendar.launch("quick", now, false).twists, 1)
	equal(#Calendar.launch("climb", now, true).twists, 0, "a new player learns the plain tower")
	equal(#Calendar.launch("yard", now, false).twists, 0)
	local snow = Calendar.launch("climb", utc(2026, 12, 25), false)
	equal(snow.twists[2], "midwinter", "and the holiday's touch")
end)

test("A climb that ends just after a reset still counts for the board it began on", function()
	local Calendar, Daily = load("Calendar"), load("Daily")
	local midnight = utc(2027, 1, 20)
	local day = Daily.dayOf(midnight)
	equal(Calendar.openDay(Daily.seedOf(day), midnight), day)
	equal(Calendar.openDay(Daily.seedOf(day - 1), midnight + 3599), day - 1, "within the hour")
	equal(Calendar.openDay(Daily.seedOf(day - 1), midnight + 3600), nil, "not after")
	equal(Calendar.openDay(12345, midnight), nil)
	local monday = utc(2027, 1, 18)
	local last, this = Calendar.gauntlet(monday - 1), Calendar.gauntlet(monday)
	equal(Calendar.openGauntlet(this.seed, monday).week, this.week)
	equal(Calendar.openGauntlet(last.seed, monday + 3599).week, last.week)
	equal(Calendar.openGauntlet(last.seed, monday + 3600), nil)
end)

test("A saved climb keeps the twists it began with", function()
	local Climbs = load("Climbs")
	local record = {
		seed = 5,
		mode = "climb",
		heat = 0,
		floor = 2,
		at = 0,
		retried = 0,
		seconds = 10,
		book = 1,
		hp = 4,
		coins = 0,
		keys = 0,
		bombs = 0,
		wards = 0,
		roomsCleared = 8,
		bossesKilled = 1,
		twists = { "slow_fuse", "junk" },
	}
	local r = Climbs.clean(record)
	equal(#r.twists, 1)
	equal(r.twists[1], "slow_fuse")
	record.twists = nil
	equal(#Climbs.clean(record).twists, 0, "a save from before twists")
end)

test("The holiday shop takes its tokens, only while it is on", function()
	local Wardrobe = load("Wardrobe")
	local now = utc(2026, 12, 25)
	equal(Wardrobe.priceNow("holiday", "lantern_yule", now), 450)
	equal(Wardrobe.priceNow("holiday", "lantern_bloom", now), nil, "not the other holiday's")
	equal(Wardrobe.priceNow("holiday", "lantern_yule", utc(2027, 2, 1)), nil)
	equal(Wardrobe.priceNow("holiday", "trail_moss", now), nil)
	for day = 0, 60 do
		equal(Wardrobe.priceNow("shop", "lantern_yule", day * 86400), nil, "Embers never buy it")
	end
end)

test("Next goal: a Lantern Pass tier waiting to be collected", function()
	local Goals = load("Goals")
	local base = { boxReady = false, freePoints = 0, level = 12, xpInto = 10, xpNeed = 760, quests = {}, tiers = 2 }
	local g = Goals.next(base)
	equal(g.kind, "season")
	check(string.find(g.title, "2", 1, true), "how many")
	base.freePoints = 1
	equal(Goals.next(base).kind, "tree", "after a tree point")
end)

test("Helping with the community goal is remembered until it is settled", function()
	local Community = load("Community")
	local share = Community.clean(nil)
	Community.add(share, 100, 30)
	Community.add(share, 100, 12)
	equal(share.amount, 42)
	Community.add(share, 101, 5)
	equal(share.amount, 5, "a new week")
	equal(share.last.week, 100, "last week's waits to be settled")
	equal(share.last.amount, 42)
	share.paid = true
	Community.add(share, 102, 1)
	equal(share.last.week, 100, "a paid week does not replace it")
	equal(Community.clean(share).last.amount, 42, "and it is saved")
	Community.add(share, 102, 0)
	equal(share.amount, 1)
	local idle = Community.clean(nil)
	Community.add(idle, 100, 0)
	equal(idle.week, 0, "no help, no share")
end)

test("Board prizes: a nameplate the first time, Embers after", function()
	local Leagues, Cosmetics = load("Leagues"), load("Cosmetics")
	for kind, prizes in Leagues.PRIZES do
		for place, prize in prizes do
			local c = Cosmetics.byId[prize.cosmetic]
			check(c and c.source == kind, `{kind} {place}`)
			check(prize.embers > 0, "and something every time")
		end
	end
	equal(Leagues.PRIZES.gauntlet.top1.cosmetic, "nameplate_crown")
end)

-- Raids ------------------------------------------------------------------------------

test("Raid difficulties: each its own climb, for two to four, each harder", function()
	local Raids, Climbs, Parties = load("Raids"), load("Climbs"), load("Parties")
	equal(#Raids.list, 3)
	local before = { level = 0, heat = -1, marks = 0 }
	for _, d in Raids.list do
		check(d.level > before.level and d.heat > before.heat and d.marks > before.marks, `{d.id} is a step up`)
		before = d
		local mode = Climbs.MODES[d.mode]
		check(mode, `{d.id} is a kind of climb`)
		equal(mode.raid, d.id)
		equal(mode.floors, Raids.WINGS, "a floor for each wing")
		equal(Climbs.requiredLevel(d.mode), d.level)
		equal(mode.resumable, false)
		equal(mode.countsAsWin, false, "wins are the tower's")
		equal(Climbs.gentle({ 0, 0 }, d.mode, 0), false, "never gentle")
		equal(Raids.ofMode(d.mode), d)
		check(Parties.blocked(d.mode, { d.level, d.level - 1 }) ~= nil, "everyone needs the level")
		check(Parties.blocked(d.mode, { d.level }) ~= nil, "not alone")
		equal(Parties.blocked(d.mode, { d.level }, true), nil, "unless testing alone in Studio")
		equal(Parties.blocked(d.mode, { d.level, 90 }), nil)
	end
	equal(Raids.list[1].level, 20)
	equal(Raids.ofMode("climb"), nil)
	equal(Parties.blocked("climb", { 1 }), nil, "a climb may still be done alone")
	local info = { mode = "raid", floor = 1, last = 3, count = 2 }
	equal(Parties.canAsk(info, 20), true, "a friend may join on the next wing")
	equal(Parties.canAsk(info, 19), false, "at the level the raid needs")
	equal(Parties.canAsk({ mode = "climb", floor = 1, last = 5, count = 2 }, 1), true)
end)

test("The week's raid: the same for everyone, and its three books all react together", function()
	local Raids, Calendar, Reactions = load("Raids"), load("Calendar"), load("Reactions")
	local now = utc(2026, 12, 23, 12)
	local week = Calendar.raid(now)
	equal(week.starts, utc(2026, 12, 21))
	equal(week.ends, utc(2026, 12, 28))
	equal(Calendar.raid(now + 3 * 86400).seed, week.seed)
	check(Calendar.raid(now + 7 * 86400).seed ~= week.seed, "a new one each Monday")
	for w = 2900, 3000 do
		local books = Raids.books(Raids.seedOf(w))
		equal(#books, 3, "three to choose from")
		for i = 1, 3 do
			for j = i + 1, 3 do
				check(Reactions.between(books[i].element, books[j].element), `week {w}: {books[i].element} and {books[j].element}`)
			end
		end
	end
end)

test("Mythic's affix changes every week and is never a gift", function()
	local Calendar, Twists, Heat, Raids = load("Calendar"), load("Twists"), load("Heat"), load("Raids")
	local seen, count = {}, 0
	local last = nil
	local start = utc(2026, 12, 21)
	for i = 0, 2 * #Twists.RAID - 1 do
		local id = Calendar.raid(start + i * 7 * 86400).affix
		check(id ~= last, "not twice running")
		last = id
		if not seen[id] then
			seen[id] = true
			count += 1
		end
	end
	equal(count, #Twists.RAID, "it works through them all")
	-- On top of heat 10 each must still change something.
	local base = Heat.rules(Raids.byId.mythic.heat)
	for _, id in Twists.RAID do
		local rules = Twists.apply(base, { id })
		local changed = #rules.layers > 0
		for k, v in base :: any do
			changed = changed or (type(v) == "number" and (rules :: any)[k] ~= v)
		end
		check(changed, `{id} does nothing at heat {Raids.byId.mythic.heat}`)
	end
	-- What a raid starts with.
	local now = start + 3600
	local mythic = Calendar.launch("raid_mythic", now, false)
	equal(mythic.seed, Calendar.raid(now).seed)
	equal(mythic.twists[1], Calendar.raid(now).affix)
	equal(#mythic.twists, 1)
	local normal = Calendar.launch("raid", now, false)
	equal(normal.seed, mythic.seed, "one week, one raid")
	equal(#normal.twists, 0, "no weekly twist on top")
end)

test("Raid wings: three sound floors, each with a lesson before its boss", function()
	local Raids, RaidWings, FloorGen, Floors, Foes = load("Raids"), load("RaidWings"), load("FloorGen"), load("Floors"), load("Foes")
	equal(#Floors.raids, Raids.WINGS)
	for wing = 1, Raids.WINGS do
		local plan = RaidWings.plan(wing, 1234)
		local floor = Floors.byId[plan.floorId]
		equal(floor, Floors.raids[wing])
		check(Foes[floor.boss.kind] and Foes[floor.boss.kind].boss, `wing {wing} has a boss`)
		for _, r in floor.roster do
			check(Foes[r.kind] and not Foes[r.kind].boss, r.kind)
		end
		local depth = FloorGen.distances(plan)
		local counts = {}
		local lesson, boss, start
		for id, room in plan.rooms do
			check(depth[id], `wing {wing}: room {id} cannot be reached`)
			equal(room.depth, depth[id])
			counts[room.type] = (counts[room.type] or 0) + 1
			if room.foes then
				lesson = room
				for _, f in room.foes do
					check(Foes[f.kind], `a lesson of {f.kind}`)
				end
			end
			if room.type == "boss" then
				boss = room
			elseif room.type == "start" then
				start = room
			end
			for _, c in room.cells do
				equal(plan.owners[FloorGen.key(c.x, c.z)], id, "a cell is one room's")
			end
			-- Fixed lanterns and pillars stand inside their room.
			for _, list in { room.lanterns or {}, room.pillars or {} } do
				for _, at in list do
					local minX, minZ, maxX, maxZ = math.huge, math.huge, -math.huge, -math.huge
					for _, c in room.cells do
						minX, maxX = math.min(minX, c.x * 48), math.max(maxX, (c.x + 1) * 48)
						minZ, maxZ = math.min(minZ, c.z * 48), math.max(maxZ, (c.z + 1) * 48)
					end
					check(math.abs(at.x) <= (maxX - minX) / 2 - 3 and math.abs(at.z) <= (maxZ - minZ) / 2 - 3, "inside its walls")
				end
			end
		end
		equal(counts.start, 1)
		equal(counts.boss, 1)
		check(counts.combat >= 4, "four fights and more")
		check(lesson, `wing {wing} teaches its boss's trick first`)
		check(depth[lesson.id] < depth[boss.id], "before the boss")
		equal(#boss.portals, 1, "one way in")
		equal(#boss.cells, 4, "a great hall")
		equal(#start.portals, if wing == 1 then 1 else 4, "between wings: a fire, a merchant and Death")
		equal(counts.rest or 0, if wing == 1 then 0 else 1)
		equal(counts.dark or 0, if wing == 1 then 0 else 1)
		equal(counts.shop or 0, if wing == 1 then 0 else 1)
		for id, portal in plan.portals do
			equal(plan.owners[FloorGen.key(portal.cell.x, portal.cell.z)], portal.a, id)
			equal(plan.owners[FloorGen.key(portal.cell.x + portal.dir.x, portal.cell.z + portal.dir.z)], portal.b, id)
		end
	end
	equal(#Floors.list, 8, "a climb never meets a raid's floors")
	for seed = 1, 40 do
		for _, theme in Floors.climb(seed).themes do
			check(not table.find(Floors.raids, Floors.byId[theme]), "nor by chance")
		end
	end
end)

test("The raid week: a wing pays Marks once, and the difference on a harder one", function()
	local Raids = load("Raids")
	local normal, heroic, mythic = Raids.byId.normal, Raids.byId.heroic, Raids.byId.mythic
	local r = Raids.clean(nil, 100)
	local got = Raids.finishWing(r, "normal", 1, 500)
	equal(got.marks, normal.marks)
	equal(got.fresh, true)
	equal(#got.firsts, 0)
	equal(Raids.finishWing(r, "normal", 1, 400).marks, 0, "once a week")
	got = Raids.finishWing(r, "heroic", 1, 600)
	equal(got.marks, heroic.marks - normal.marks, "a harder clear pays the rest")
	equal(got.fresh, true)
	got = Raids.finishWing(r, "normal", 1, 300)
	equal(got.marks, 0)
	equal(got.fresh, false)
	equal(Raids.finishWing(r, "mythic", 1, 300).marks, mythic.marks - heroic.marks)
	equal(r.wings, 5, "wings cleared, ever")
	-- A new week starts over; what was cleared for good stays.
	r.firsts.normal = true
	local next = Raids.clean(r, 101)
	equal(next.firsts.normal, true)
	equal(next.wings, 5)
	equal(Raids.finishWing(next, "normal", 1, 500).marks, normal.marks)
	-- And the same week is kept.
	local same = Raids.clean(next, 101)
	equal(Raids.finishWing(same, "normal", 1, 500).marks, 0)
	equal(Raids.marksLeft(Raids.clean(nil, 1), "normal"), 3 * normal.marks)
	equal(Raids.marksLeft(same, "normal"), 2 * normal.marks)
end)

test("First clears: every wing in one week, three tree points a difficulty", function()
	local Raids = load("Raids")
	local r = Raids.clean(nil, 100)
	Raids.finishWing(r, "normal", 1, 500)
	Raids.finishWing(r, "heroic", 2, 500)
	equal(Raids.treePoints(r), 0)
	local got = Raids.finishWing(r, "normal", 3, 500)
	equal(table.concat(got.firsts, ","), "normal", "a harder wing counts for an easier raid")
	equal(Raids.treePoints(r), Raids.TREE_POINTS)
	equal(#Raids.finishWing(r, "normal", 3, 500).firsts, 0, "once")
	-- All of mythic at once clears the ones below too.
	local s = Raids.clean(nil, 100)
	Raids.finishWing(s, "mythic", 1, 500)
	Raids.finishWing(s, "mythic", 2, 500)
	equal(table.concat(Raids.finishWing(s, "mythic", 3, 500).firsts, ","), "normal,heroic,mythic")
	equal(Raids.treePoints(s), 3 * Raids.TREE_POINTS)
	-- Two weeks do not add up to one clear.
	local t = Raids.clean(nil, 100)
	Raids.finishWing(t, "normal", 1, 500)
	Raids.finishWing(t, "normal", 2, 500)
	t = Raids.clean(t, 101)
	equal(#Raids.finishWing(t, "normal", 3, 500).firsts, 0)
	-- Whatever a store held comes back safe.
	local odd = Raids.clean({ week = "x", done = { 1 }, paid = 3, firsts = { nonsense = true, heroic = true }, wings = -4 }, 100)
	equal(Raids.treePoints(odd), Raids.TREE_POINTS, "only real difficulties count")
	equal(odd.wings, 0)
end)

test("Where a party's raid begins: the first wing anyone still needs", function()
	local Raids = load("Raids")
	local a, b = Raids.clean(nil, 100), Raids.clean(nil, 100)
	equal(Raids.startWing({ a, b }, "normal"), 1)
	Raids.finishWing(a, "normal", 1, 500)
	equal(Raids.startWing({ a, b }, "normal"), 1, "b has not cleared it")
	Raids.finishWing(b, "heroic", 1, 500)
	equal(Raids.startWing({ a, b }, "normal"), 2, "a heroic clear counts for normal")
	equal(Raids.startWing({ a, b }, "heroic"), 1, "not the other way round")
	Raids.finishWing(a, "normal", 2, 500)
	Raids.finishWing(a, "normal", 3, 500)
	equal(Raids.startWing({ a }, "normal"), 1, "all done: from the start again")
	equal(Raids.startWing({ a, b }, "normal"), 2)
	equal(Raids.startWing({}, "normal"), 1)
end)

test("The raid board: one week's best mythic wings, faster is better", function()
	local Raids = load("Raids")
	local r = Raids.clean(nil, 100)
	equal(Raids.finishWing(r, "mythic", 1, 600).total, nil)
	Raids.finishWing(r, "mythic", 2, 700)
	equal(Raids.finishWing(r, "mythic", 3, 800).total, 2100)
	equal(Raids.finishWing(r, "mythic", 2, 900).total, nil, "a slower wing changes nothing")
	equal(Raids.finishWing(r, "mythic", 2, 650).total, 2050, "a faster one does")
	check(Raids.score(2050) > Raids.score(2100), "faster is better")
	equal(Raids.scoreText(Raids.score(2050)), "Cleared in 34:10")
	check(Raids.score(10 ^ 7) > 0, "however long it took")
	-- Easier wings never count for it.
	local s = Raids.clean(nil, 100)
	for wing = 1, 3 do
		equal(Raids.finishWing(s, "heroic", wing, 500).total, nil)
	end
end)

test("Starting a raid: relics for the wings already behind you", function()
	local Raids = load("Raids")
	equal(Raids.picks(1), 3)
	equal(Raids.picks(2), 5)
	equal(Raids.picks(3), 7)
	equal(Raids.DRAFT_OFFERS, 5)
end)

test("Raid books: at most half a party carries the same one", function()
	local Raids = load("Raids")
	check(Raids.mayTake({}, 1, 2))
	check(not Raids.mayTake({ 1 }, 1, 2), "two climbers, two elements")
	check(Raids.mayTake({ 1 }, 2, 2))
	check(Raids.mayTake({ 1 }, 1, 3))
	check(not Raids.mayTake({ 1, 1 }, 1, 3))
	check(not Raids.mayTake({ 1, 1 }, 1, 4))
	check(Raids.mayTake({ 1, 1, 2 }, 2, 4))
	check(not Raids.mayTake({}, 4, 2), "there are three")
	check(Raids.mayTake({}, 1, 1), "alone in Studio")
	-- Whoever is left can always take something.
	for n = 1, 4 do
		local taken = {}
		for _ = 1, n do
			local free = nil
			for slot = 1, 3 do
				if Raids.mayTake(taken, slot, n) then
					free = slot
					break
				end
			end
			check(free, `party of {n}`)
			table.insert(taken, free)
		end
	end
end)

test("Lanterns that must burn together: more time for fewer hands", function()
	local Raids = load("Raids")
	equal(Raids.window(4), 3)
	check(Raids.window(3) > Raids.window(4) and Raids.window(2) > Raids.window(3) and Raids.window(1) > Raids.window(2))
	-- `lit` holds when each lantern caught.
	equal(Raids.verse({}, 4, 3, 10), "wait")
	equal(Raids.verse({ 9, 9.5, 10 }, 4, 3, 10), "wait", "three of four")
	equal(Raids.verse({ 7.5, 8, 9.5, 10 }, 4, 3, 10), "sung", "all within three seconds")
	equal(Raids.verse({ 6.5, 9, 9.5 }, 4, 3, 10), "lost", "the first burned out alone")
	equal(Raids.verse({ 6.5, 9, 9.5, 10 }, 4, 3, 10), "lost", "too far apart")
end)

test("Twins: neither may fall far behind the other", function()
	local Raids = load("Raids")
	equal(Raids.lagging(0.8, 0.75), nil, "within a tenth")
	equal(Raids.lagging(0.8, 0.6), 2, "the lower one is warded")
	equal(Raids.lagging(0.5, 0.9), 1)
	equal(Raids.lagging(1, 0.9), nil, "exactly a tenth is allowed")
end)

test("The falling floor: ring by ring from the edge, and never the middle", function()
	local Raids = load("Raids")
	local n = 8
	local rings = {}
	for x = 1, n do
		for z = 1, n do
			local ring = Raids.ringOf(x, z, n)
			rings[ring] = (rings[ring] or 0) + 1
		end
	end
	equal(rings[1], 28, "the outer ring")
	equal(rings[2], 20)
	equal(rings[3], 12)
	equal(rings[4], 4, "the middle")
	equal(Raids.ringsDown(0.5), 0, "whole until the last third")
	equal(Raids.ringsDown(0.3), 1)
	check(Raids.ringsDown(0.01) == 2, "two rings always stay")
	local last = 0
	for hp = 100, 0, -1 do
		local down = Raids.ringsDown(hp / 100)
		check(down >= last, "a fallen ring stays fallen")
		last = down
	end
end)

test("The Raid Finder: four at once, fewer after a wait, first come first", function()
	local Raids = load("Raids")
	local function entry(id: number, size: number, at: number, need: number?, seen: number?)
		return { id = tostring(id), size = size, need = need or 1, at = at, seen = seen or 1000, job = "a" }
	end
	local function show(groups: any): string
		local out = {}
		for _, g in groups do
			local ids = {}
			for _, e in g.entries do
				table.insert(ids, e.id)
			end
			table.insert(out, `{table.concat(ids, "+")}@{g.wing}`)
		end
		return table.concat(out, " ")
	end
	equal(show(Raids.match({}, 1000)), "")
	equal(show(Raids.match({ entry(1, 1, 999), entry(2, 1, 998) }, 1000)), "", "two wait for more")
	equal(show(Raids.match({ entry(1, 1, 999), entry(2, 1, 998), entry(3, 2, 997) }, 1000)), "3+2+1@1", "four go at once")
	equal(show(Raids.match({ entry(1, 1, 950), entry(2, 2, 998) }, 1000)), "1+2@1", "three after 45 seconds")
	equal(show(Raids.match({ entry(1, 1, 950), entry(2, 1, 998) }, 1000)), "", "two not yet")
	equal(show(Raids.match({ entry(1, 1, 905), entry(2, 1, 998) }, 1000)), "1+2@1", "two after 90")
	equal(show(Raids.match({ entry(1, 1, 100) }, 1000)), "", "nobody goes alone")
	equal(show(Raids.match({ entry(1, 1, 905), entry(2, 1, 998, 1, 900) }, 1000)), "", "someone who has gone is not counted")
	equal(show(Raids.match({ entry(1, 2, 990), entry(2, 1, 991), entry(3, 2, 992) }, 1000)), "1+3@1", "a full group before the order")
	-- The same wing first, others when nobody else is there.
	local mixed = { entry(1, 2, 990, 2), entry(2, 2, 991, 1), entry(3, 2, 992, 2), entry(4, 2, 993, 1) }
	equal(show(Raids.match(mixed, 1000)), "1+3@2 2+4@1")
	equal(show(Raids.match({ entry(1, 2, 990, 3), entry(2, 2, 991, 1) }, 1000)), "1+2@1", "together from the earlier wing")
	-- However they are listed, every server finds the same groups.
	local a = { entry(5, 1, 990), entry(6, 1, 990), entry(7, 1, 990), entry(8, 1, 990), entry(9, 1, 990) }
	local b = { a[3], a[5], a[1], a[4], a[2] }
	equal(show(Raids.match(a, 1000)), show(Raids.match(b, 1000)))
end)

test("Raid night: a guild's hour, told when it is near", function()
	local Guilds = load("Guilds")
	local g = Guilds.new("g1", "Lamps", "LMP", 1, "Ann", 100)
	g.members["2"] = { n = "Bo", r = "member", j = 0, s = 0, w = 0, t = 0 }
	local now = 1000000
	equal(Guilds.setRaid(g, 2, now + 7200, now), false, "officers and the leader")
	equal(Guilds.setRaid(g, 1, now - 10, now), false, "not in the past")
	equal(Guilds.setRaid(g, 1, now + 30 * 86400, now), false, "within the week")
	equal(Guilds.setRaid(g, 1, now + 7200, now), true)
	equal(g.raidAt, now + 7200)
	equal(Guilds.raidNotice(g.raidAt, now), nil, "two hours is early")
	equal(Guilds.raidNotice(g.raidAt, now + 3600), "hour")
	equal(Guilds.raidNotice(g.raidAt, now + 6700), "soon")
	equal(Guilds.raidNotice(g.raidAt, now + 7210), "now")
	equal(Guilds.raidNotice(g.raidAt, now + 7200 + 3700), nil, "it is over")
	equal(Guilds.clean(g).raidAt, now + 7200, "it is saved")
	equal(Guilds.setRaid(g, 1, nil, now), true, "called off")
	equal(g.raidAt, nil)
	g.raidAt = "soon"
	equal(Guilds.clean(g).raidAt, nil)
end)

test("Raids open at level 20, and the goal card remembers them", function()
	local Progression, Goals, Raids, Badges = load("Progression"), load("Goals"), load("Raids"), load("Badges")
	for _, d in Raids.list do
		local found = false
		for _, gate in Progression.GATES do
			found = found or (gate.level == d.level and string.find(string.lower(gate.text), "raid") ~= nil)
		end
		check(found, `level {d.level} says what it opens`)
		check(Badges.byKey[`raid_{d.id}`], `a badge for {d.id}`)
	end
	local p = Progression.newProfile(utc(2026, 12, 23))
	check(p.raid and p.raid.wings == 0)
	local old = Progression.migrate({ version = 7, xp = 5000 }, utc(2026, 12, 23))
	equal(old.xp, 5000)
	check(old.raid.week > 0, "an older save gets this week's record")
	local facts = {
		boxReady = false,
		freePoints = 0,
		level = 25,
		xpInto = 0,
		xpNeed = 1500,
		quests = {},
		journey = nil,
		raid = { wings = 2, marks = 60 },
	}
	local goal = Goals.next(facts)
	equal(goal.kind, "raid")
	check(string.find(goal.line, "60 Marks", 1, true), goal.line)
	facts.raid = nil
	equal(Goals.next(facts).kind, "level")
end)

test("A wing's pay: the wing by name, and the difficulty instead of heat", function()
	local Progression = load("Progression")
	local base = {
		won = true,
		floorsCleared = 1,
		roomsCleared = 5,
		kills = 40,
		bossKilled = true,
		reactions = 0,
		crossReactions = 0,
		relights = 0,
		newDiscoveries = 0,
		seconds = 600,
		heat = 0,
		mode = "raid",
		wing = "The Divided Gate",
	}
	local normal = Progression.reward(base)
	local labels = {}
	for _, l in normal.lines do
		table.insert(labels, l.label)
	end
	check(table.find(labels, "The Divided Gate cleared"), table.concat(labels, ", "))
	local hard = table.clone(base)
	hard.heat = 5
	hard.mode = "raid_heroic"
	local heroic = Progression.reward(hard)
	check(heroic.xp > normal.xp, "a harder raid pays more")
	local said = false
	for _, l in heroic.lines do
		said = said or l.label == "Heroic"
		check(not string.find(l.label, "Heat"), l.label)
	end
	check(said, "and says why")
end)

test("A weekly quest for raiders, only once raids are open", function()
	local Quests = load("Quests")
	local seen = { [19] = false, [20] = false }
	for level in seen do
		for week = 1, 200 do
			for _, q in Quests.weeklyFor(7, week, { heatUnlocked = 0, level = level }) do
				if Quests.byId[q.id].stat == "raidWings" then
					seen[level] = true
				end
			end
		end
	end
	equal(seen[19], false, "not before level 20")
	equal(seen[20], true)
end)

test("Raid spoils: Marks buy them, some only after a clear, and the board has a frame", function()
	local Cosmetics, Leagues, Wardrobe, Raids = load("Cosmetics"), load("Leagues"), load("Wardrobe"), load("Raids")
	local gated = 0
	local kinds = {}
	for _, c in Cosmetics.valor() do
		if c.raid then
			gated += 1
			kinds[c.slot] = true
			check(Raids.byId[c.raid], `{c.id} asks for a real difficulty`)
			check(string.find(Cosmetics.howToGet(c), Raids.byId[c.raid].name, 1, true), Cosmetics.howToGet(c))
		end
	end
	check(gated >= 5, "a shelf for raiders")
	check(kinds.lantern and kinds.familiar and kinds.title, "raid lanterns, familiars and a title")
	equal(Cosmetics.byId.title_crownbreaker.raid, "normal")
	local r = Raids.clean(nil, 1)
	equal(Raids.mayBuy(r, Cosmetics.byId.title_crownbreaker), false)
	r.firsts.normal = true
	equal(Raids.mayBuy(r, Cosmetics.byId.title_crownbreaker), true)
	equal(Raids.mayBuy(r, Cosmetics.byId.title_guildsworn), true, "the rest are open to all")
	equal(Wardrobe.priceNow("valor", "title_crownbreaker", 0), Cosmetics.byId.title_crownbreaker.marks)
	check(Leagues.PRIZES.raid.top10, "the top tenth")
end)

-- The Glimmer shop and what Robux buys -----------------------------------------------

test("What Robux buys: looks, Glimmers and nothing that wins a climb", function()
	local Products, Cosmetics = load("Products"), load("Cosmetics")
	local keys, last = {}, 0
	for _, p in Products.list do
		check(not keys[p.key], `{p.key} twice`)
		keys[p.key] = true
		check(p.price >= 1 and p.name ~= "" and #p.name <= 50 and p.description ~= "", p.key)
		check(p.kind == "product" or p.kind == "pass", p.key)
		for what in p.gives do
			check(table.find({ "glimmers", "premium", "rerolls", "cosmetics" }, what), `{p.key} gives {what}`)
		end
		for _, id in p.gives.cosmetics or {} do
			check(Cosmetics.byId[id], `{id} exists`)
		end
	end
	local packs = Products.packs()
	check(#packs >= 4, "packs of a few sizes")
	for i, pack in packs do
		local each = pack.product.gives.glimmers / pack.product.price
		check(each >= last, `a bigger pack is never worse value: {pack.product.key}`)
		last = each
		equal(pack.bonus > 0, i > 1, "and says what more it gives than the smallest")
	end
	equal(Products.packFor(1).key, packs[1].product.key, "the smallest that is enough")
	equal(Products.packFor(packs[1].product.gives.glimmers + 1).key, packs[2].product.key)
	equal(Products.packFor(10 ^ 6).key, packs[#packs].product.key, "or the largest there is")
	-- Nothing has an id until it is made on Roblox.
	equal(Products.byRobloxId("product", 0), nil)
	local ids = load("AssetIds")
	ids.products.quest_reroll = 777
	equal(Products.idOf("quest_reroll"), 777)
	equal(Products.byRobloxId("product", 777).key, "quest_reroll")
	equal(Products.byRobloxId("pass", 777), nil, "passes and products are numbered apart")
	ids.products.quest_reroll = nil
	equal(Products.idOf("quest_reroll"), 0)
end)

test("The Glimmer shop: four a day, and everything comes round", function()
	local Wardrobe, Cosmetics = load("Wardrobe"), load("Cosmetics")
	local count = 0
	for _, c in Cosmetics.list do
		if c.source == "glimmer" then
			count += 1
			check(c.glimmers and c.glimmers > 0 and c.price == nil and c.marks == nil, `{c.id} is priced in Glimmers alone`)
			check(string.find(Cosmetics.howToGet(c), "Glimmer", 1, true), c.id)
		else
			equal(c.glimmers, nil, `{c.id} is not sold for Glimmers`)
		end
	end
	check(count >= 20, "a real shelf")
	local seen, days = {}, math.ceil(count / Wardrobe.GLIMMER_SIZE)
	local start = days * 1000
	for day = start, start + days - 1 do
		local today = Wardrobe.glimmerFor(day)
		equal(#today, Wardrobe.GLIMMER_SIZE)
		local twice = {}
		for _, offer in today do
			check(not twice[offer.id], "never the same thing twice in a day")
			twice[offer.id] = true
			seen[offer.id] = true
			equal(offer.price, Cosmetics.byId[offer.id].glimmers)
			equal(Wardrobe.priceNow("glimmer", offer.id, day * 86400 + 5), offer.price)
		end
	end
	local met = 0
	for _ in seen do
		met += 1
	end
	equal(met, count, "nobody waits more than a week or so for a thing they want")
	equal(Wardrobe.priceNow("glimmer", "trail_moss", start * 86400), nil)
	equal(Wardrobe.CURRENCY.glimmer.field, "glimmers")
end)

test("The weekly bundle costs less, and only for what you do not have", function()
	local Wardrobe, Cosmetics = load("Wardrobe"), load("Cosmetics")
	local seen = {}
	for week = 3000, 3000 + #Wardrobe.BUNDLES - 1 do
		local bundle = Wardrobe.bundleFor(week)
		check(not seen[bundle.id], "a different one each week")
		seen[bundle.id] = true
		local full = 0
		for _, id in bundle.items do
			equal(Cosmetics.byId[id].source, "glimmer", id)
			full += Cosmetics.byId[id].glimmers
		end
		check(#bundle.items >= 3)
		local price = Wardrobe.bundlePrice(bundle, {})
		check(price < full * 0.8 and price > full * 0.6, `{bundle.id}: {price} of {full}`)
		local mine = { [bundle.items[1]] = true }
		check(Wardrobe.bundlePrice(bundle, mine) < price, "less if you have some already")
		for _, id in bundle.items do
			mine[id] = true
		end
		equal(Wardrobe.bundlePrice(bundle, mine), nil, "and not for sale when you have it all")
	end
end)

test("The premium track: twenty-five to wear, and most of its price back", function()
	local Season, Cosmetics = load("Season"), load("Cosmetics")
	local used = {}
	for index, def in Season.SEASONS do
		local worn, glimmers = 1, 0
		check(Cosmetics.byId[def.premium[1]], "one at once")
		for tier = 1, Season.TIERS do
			local r = Season.premiumReward(def, tier)
			check(r.glimmers > 0 or r.cosmetic, `season {index} tier {tier} holds something`)
			equal(r.embers, 0, "Embers are never sold")
			glimmers += r.glimmers
			worn += if r.cosmetic then 1 else 0
		end
		equal(worn, 25)
		equal(#def.premium, 25)
		local slots = {}
		for _, id in def.premium do
			local c = Cosmetics.byId[id]
			check(c, `{id} exists`)
			check(not used[id], `{id} twice`)
			used[id] = true
			equal(c.source, "premium", id)
			check(string.find(Cosmetics.howToGet(c), def.name, 1, true), id)
			slots[c.slot] = true
		end
		for _, slot in Cosmetics.WEARABLE do
			check(slots[slot], `season {index} has a {slot}`)
		end
		equal(Cosmetics.byId[Season.premiumReward(def, 50).cosmetic].rarity, "legendary")
		equal(glimmers, Season.PREMIUM_BACK_ALL, "what the shop says comes back")
		check(string.find(load("Products").byKey.premium_pass.description, `{glimmers} Glimmers`, 1, true), "and the product")
		check(glimmers < Season.PREMIUM_GLIMMERS and glimmers >= Season.PREMIUM_GLIMMERS * 0.75, `{glimmers} back`)
		equal(Season.premiumReward(def, 51).embers, 0, "past the end the free track pays")
	end
end)

test("Every cosmetic says where it comes from, briefly", function()
	local Cosmetics = load("Cosmetics")
	for _, c in Cosmetics.list do
		local name = Cosmetics.sourceName(c)
		check(#name >= 3 and #name <= 34, `{c.id}: "{name}"`)
	end
end)

test("The premium track: bought late, it hands over every tier already reached", function()
	local Season = load("Season")
	local def = Season.SEASONS[1]
	local r = Season.clean(nil, 1)
	Season.addLight(r, 620)
	equal(#Season.collect(r, def), 6, "the free track alone")
	equal(Season.waiting(r), 0)
	check(Season.buyPremium(r))
	check(not Season.buyPremium(r), "once a season")
	equal(Season.waiting(r), 6)
	local got = Season.collect(r, def)
	equal(#got, 6)
	equal(got[2].cosmetic, def.premium[2])
	check(got[1].premium, "and says which track it is from")
	equal(#Season.collect(r, def), 0)
	Season.addLight(r, 100)
	equal(Season.waiting(r), 1, "one tier, though both tracks pay it")
	equal(#Season.collect(r, def), 2)
	-- Saved, loaded, and rolled over.
	Season.addLight(r, 100)
	local again = Season.clean(r, 1)
	equal(again.premium, true)
	equal(again.claimedPremium, 7)
	local fresh, left = Season.roll(again, 2)
	equal(#left, 2, "both tracks' last tier")
	equal(fresh.premium, false, "each season's pass is its own")
	equal(Season.clean({ number = 1, light = 200, claimedPremium = 50, premium = true }, 1).claimedPremium, 2)
	equal(Season.clean({ number = 1, light = 200, premium = "yes" }, 1).premium, false)
end)

test("Hearth Keeper: each month paid for is given once, however late", function()
	local Keeper, Cosmetics = load("Keeper"), load("Cosmetics")
	local day = 86400
	local history = { -- Roblox gives the newest first
		{ start = 100 * day, paid = true },
		{ start = 70 * day, paid = false }, -- refunded
		{ start = 40 * day, paid = true },
		{ start = 10 * day, paid = true },
	}
	local r = Keeper.clean(nil)
	local due = Keeper.due(r, history)
	equal(#due, 3, "a refunded month gives nothing")
	equal(due[1], 10 * day, "the oldest first")
	local first = Keeper.give(r, due[1], {})
	equal(first.glimmers, Keeper.GLIMMERS)
	equal(Cosmetics.byId[first.lantern].source, "keeper")
	equal(#Keeper.due(r, history), 2, "given once")
	local second = Keeper.give(r, due[2], { [first.lantern] = true })
	check(second.lantern ~= first.lantern, "another colour")
	Keeper.give(r, due[3], {})
	equal(#Keeper.due(r, history), 0)
	equal(Keeper.clean({ last = 100 * day, months = 3 }).months, 3)
	equal(Keeper.clean({ last = "x" }).last, 0)
	local all = {}
	for _, id in Keeper.LANTERNS do
		check(Cosmetics.byId[id] and Cosmetics.byId[id].slot == "lantern", id)
		all[id] = true
	end
	equal(#Keeper.LANTERNS, 12, "a year of them")
	local after = Keeper.give(Keeper.clean(nil), 1, all)
	equal(after.lantern, nil)
	check(after.glimmers > Keeper.GLIMMERS, "past a year, more Glimmers instead")
	equal(Keeper.embers(200), 20, "a tenth more Embers")
	equal(Keeper.embers(0), 0)
end)

test("A gift: to someone here who does not have it, and never to a dearer region", function()
	local Products = load("Products")
	equal(Products.mayGift(1000, 1000), true)
	equal(Products.mayGift(1000, 400), true, "to where things cost less")
	equal(Products.mayGift(400, 1000), false, "not the other way: that is how prices are gamed")
	equal(Products.mayGift(nil, 1000), false, "not while Roblox does not say")
end)

test("Receipts: each purchase is remembered, and the list does not grow for ever", function()
	local Progression = load("Progression")
	local p = Progression.newProfile(0)
	check(Progression.newReceipt(p, "a"))
	check(not Progression.newReceipt(p, "a"), "not twice")
	for i = 1, 200 do
		check(Progression.newReceipt(p, `r{i}`))
	end
	check(#p.receipts <= 100 and not Progression.newReceipt(p, "r200"))
	local old = Progression.migrate({ version = 8, glimmers = 60, season = { number = 1, light = 300, claimed = 3 } }, 1797000000)
	equal(old.glimmers, 60)
	equal(#old.receipts, 0)
	equal(old.rerollTokens, 0)
	equal(old.keeper.months, 0)
	equal(old.founder, false)
	equal(#Progression.migrate({ receipts = { "x", 5, "y" } }, 0).receipts, 2, "a damaged list is mended")
end)

test("Every look has its own build", function()
	local Cosmetics = load("Cosmetics")
	local source = fs.readFile("src/shared/LookKit.luau") .. fs.readFile("src/client/SpellFx.luau")
	for _, c in Cosmetics.list do
		local shape = c.look.shape or c.look.style
		if shape and shape ~= "round" then
			check(string.find(source, `"{shape}"`, 1, true), `{c.id}: nothing draws a {shape} {c.slot}`)
		end
	end
end)

test("Paintings: ten works, each told in full, kept to its shape", function()
	local Paintings, Cosmetics, Badges = load("Paintings"), load("Cosmetics"), load("Badges")
	equal(#Paintings.list, 10)
	for _, p in Paintings.list do
		check(Paintings.byId[p.id] == p)
		check(p.title ~= "" and p.artist ~= "" and p.date ~= "" and p.holding ~= "", p.id)
		check(#p.caption > 40 and #p.caption <= 200, `{p.id}: {#p.caption} letters`)
		local w, h = Paintings.fit(p.aspect, 10, 8)
		check(w <= 10 and h <= 8 and (w == 10 or h == 8), `{p.id} fills its place on the wall`)
		check(math.abs(w / h - p.aspect) < 1e-6, `{p.id} is not stretched`)
	end
	-- Not on Roblox: its rules on nudity and on romance.
	equal(Paintings.byId.birth_of_venus, nil)
	equal(Paintings.byId.kiss_1907, nil)
	equal(Cosmetics.byId[Paintings.PRIZE].source, "paintings")
	check(Badges.byKey.paintings)
end)

test("Paintings: what nobody has seen hangs first", function()
	local Paintings = load("Paintings")
	local ids = Paintings.hang(99, 1, 4, {}, {})
	equal(#ids, 4)
	local once = {}
	for _, id in ids do
		check(Paintings.byId[id] and not once[id], id)
		once[id] = true
	end
	equal(table.concat(Paintings.hang(99, 1, 4, {}, {}), ","), table.concat(ids, ","), "the same climb, the same walls")
	check(table.concat(Paintings.hang(100, 1, 4, {}, {}), ",") ~= table.concat(ids, ","), "another climb, other walls")
	-- All but one seen by Ann, and that one hangs first.
	local ann = {}
	for _, p in Paintings.list do
		ann[p.id] = p.id ~= "starry_night"
	end
	equal(Paintings.hang(99, 1, 1, { ann }, {})[1], "starry_night")
	-- Bo has seen only that one: it now helps one climber, like the rest.
	local bo = { starry_night = true }
	local first = Paintings.hang(99, 1, 9, { ann, bo }, {})
	equal(#first, 9)
	-- What hung on an earlier floor of the climb comes last.
	local again = Paintings.hang(99, 2, 6, {}, once)
	for _, id in again do
		check(not once[id], `{id} hung on the floor below`)
	end
	equal(#Paintings.hang(99, 1, 14, {}, {}), 10, "never the same work twice on a floor")
end)

test("Paintings: the first look pays, and the whole set gives its prize", function()
	local Progression, Paintings = load("Progression"), load("Paintings")
	local p = Progression.newProfile(0)
	local had = p.embers
	local first, done = Paintings.look(p, "mona_lisa")
	equal(first, true)
	equal(done, false)
	equal(p.embers, had + Paintings.EMBERS)
	equal(Paintings.found(p.paintings), 1)
	first = Paintings.look(p, "mona_lisa")
	equal(first, false, "a second look pays nothing")
	equal(p.embers, had + Paintings.EMBERS)
	equal(Paintings.look(p, "birth_of_venus"), false, "not a work of ours")
	equal(Paintings.found(p.paintings), 1)
	for i, work in Paintings.list do
		first, done = Paintings.look(p, work.id)
		equal(done, i == #Paintings.list, work.id)
	end
	check(p.owned[Paintings.PRIZE])
	-- A prize that went missing is given on the next visit.
	p.owned[Paintings.PRIZE] = nil
	equal(Paintings.settle(p), true)
	check(p.owned[Paintings.PRIZE])
	equal(Paintings.settle(p), false)
end)

test("Every product, pack and badge has its picture, and every loop its file", function()
	local function there(path: string)
		check(fs.isFile(path), `{path} is missing`)
	end
	for _, list in { load("Products").list, load("Badges").list } do
		for _, thing in list :: { any } do
			there(`assets/icons/{thing.key}.png`)
			check(#thing.name <= 50, `{thing.key}: Roblox takes names of up to 50 letters`)
		end
	end
	there("assets/audio/effects.ogg")
	for name in load("SoundSheet").MUSIC do
		there(`assets/audio/{name}.ogg`)
	end
	for _, p in load("Paintings").list do
		there(`../assets/paintings/{p.id}.jpg`)
	end
end)

-- The tower remembers -------------------------------------------------------------

local Waking = load("Waking")
local Deeds = load("Deeds")

test("Waking: every thing has a real gift, and every gift a thing", function()
	equal(#Waking.ELITES, 6)
	equal(#Waking.CHAMPIONS, 6)
	equal(#Waking.FOES, 10)
	equal(#Waking.VERSIONS, #Floors.versions)
	local FoeKinds = load("Foes")
	for _, t in Waking.list do
		if t.kind == "elite" then
			check(FoeKinds.ELITE_COLOR[t.id], `{t.id} has a colour in the fight`)
			equal(Relics.byId[t.gift.id].wakes, t.id, "its relic waits for it")
		elseif t.kind == "foe" then
			check(FoeKinds[t.id] and FoeKinds[t.id].health and not FoeKinds[t.id].champion, `{t.id} is an ordinary foe`)
			equal(Relics.byId[t.gift.id].wakes, t.id, "its relic waits for it")
			check(t.home == nil or load("Floors").byId[t.home], "and its home is a floor")
		elseif t.kind == "floor" then
			local floor = Floors.byId[t.id]
			equal(floor.name, t.name)
			equal(floor.of, t.home, "it is a version of the floor it waits behind")
			equal(Relics.byId[t.gift.id].wakes, t.id, "its relic waits for it")
			check(Waking.LESSONS[t.id], "and its boss can learn")
		else
			check(FoeKinds[t.id] and FoeKinds[t.id].health, `{t.id} is a foe`)
			equal(Items.activeById[t.gift.id].wakes, t.id, "its held item waits for it")
		end
	end
	for _, relic in Relics.list do
		equal(Waking.giftOf(relic.id), relic.wakes, relic.id)
	end
	check(Waking.has(nil, "warm_wax"), "an ordinary relic needs nothing woken")
	check(not Waking.has({}, "lamp_oil") and Waking.has({ "tethered" }, "lamp_oil"))
	equal(#Relics.poolFor(1, nil, { "tethered" }), #Relics.poolFor(1) + 1, "waking one adds its relic, at any level")
end)

test("Waking: cards after a climb, until all are awake", function()
	local record = Waking.newRecord()
	local firsts = {}
	for user = 1, 40 do
		firsts[table.concat(Waking.offer(record, user), ",")] = true
	end
	local orders = 0
	for _ in firsts do
		orders += 1
	end
	check(orders > 20, `players meet the tower in different orders: {orders}`)
	-- With no boss beaten, no floor has another version to offer.
	for climb = 1, 22 do
		record.offer = Waking.offer(record, 7)
		equal(#record.offer, math.min(3, 23 - climb), `cards after climb {climb}`)
		local kinds = {}
		for _, id in record.offer do
			check(not table.find(record.woken, id), "only what still sleeps")
			kinds[Waking.byId[id].kind] = true
		end
		if climb <= 4 then
			check(kinds.elite and kinds.champion and kinds.foe, "a trait, a champion and a foe to choose between")
		end
		check(not Waking.wake(record, "nothing"), "not a card")
		check(Waking.wake(record, record.offer[1]))
		equal(#record.offer, 0, "one choice")
	end
	equal(#Waking.offer(record, 7), 0, "everything is awake")
	equal(#record.woken, 22)
	record.offer = Waking.offer(record, 7, { cellar = 1, halls = 3 })
	table.sort(record.offer)
	equal(table.concat(record.offer, ","), "burnt,stores", "but for the floors whose bosses are beaten")
end)

test("Waking: another version of a floor waits for its boss, and is among the cards from then on", function()
	local bosses = {}
	for _, floor in Floors.list do
		bosses[floor.id] = 1
	end
	for user = 1, 60 do
		local record = Waking.newRecord()
		for climb = 1, #Waking.list do
			for _, id in Waking.offer(record, user, { crypt = 1 }) do
				check(Waking.byId[id].kind ~= "floor" or id == "blind", `{id} before its floor's boss`)
			end
			record.offer = Waking.offer(record, user, bosses)
			equal(#record.offer, math.min(3, #Waking.list + 1 - climb))
			local floors = 0
			for _, id in record.offer do
				floors += if Waking.byId[id].kind == "floor" then 1 else 0
			end
			if climb <= 4 then
				equal(floors, 1, "one floor, and two of the other kinds")
			end
			check(Waking.wake(record, record.offer[(user + climb) % #record.offer + 1]))
		end
		equal(#record.woken, #Waking.list)
	end
end)

test("Waking: a floor just woken is on the way of the next climb, and then on about half", function()
	local met = {}
	for seed = 1, 200 do
		local usual = Floors.climb(seed).themes
		for _, id in Waking.VERSIONS do
			local home = Waking.byId[id].home
			local fresh = Waking.cleanTower({ woken = { id }, fresh = { id } })
			local themes = Waking.themes(fresh, seed)
			check(table.find(themes, home), `{home} is passed`)
			local used = {}
			for depth, theme in themes do
				check(not used[theme], "no floor twice")
				used[theme] = true
				equal(Floors.byId[theme].band, Floors.BANDS[depth])
			end
			equal(Waking.version(fresh, seed, home), id)
			local later = Waking.cleanTower({ woken = { id } })
			equal(table.concat(Waking.themes(later, seed), ","), table.concat(usual, ","), "later climbs go where they would")
			local version = Waking.version(later, seed, home)
			check(version == id or version == home)
			met[id] = (met[id] or 0) + (if version == id then 1 else 0)
			equal(Waking.version(Waking.emptyTower(), seed, home), home, "asleep, it is never met")
		end
	end
	for id, times in met do
		check(times > 70 and times < 130, `{id} on {times} of 200`)
	end
	equal(Waking.version(Waking.emptyTower(), 1, "archive"), "archive", "a floor without another version")
end)

test("The Theatre and the Observatory open by a deed, are certain once, and pay no points", function()
	local Deeds, Mastery = load("Deeds"), load("Mastery")
	equal(#Waking.places, 2)
	for _, place in Waking.places do
		local floor = Floors.byId[place.id]
		check(floor.open == place.id and Deeds.byId[place.id].opens == "floor", `{place.id} is what its deed opens`)
		check(not table.find(Waking.list, place), "no card wakes it")
		equal(#place.gifts, 3)
		check(#floor.arrival == 2 and #floor.lore > 80 and #floor.boss.intro == 2)
		check(Waking.LESSONS[place.id], "its boss learns")
		local record = Waking.newRecord()
		for _, gift in place.gifts do
			equal(Waking.giftOf(gift.id), place.id)
			check(Relics.byId[gift.id].wakes == place.id and Relics.byId[gift.id].later, gift.id)
		end
		equal(#Waking.open(record, {}), 0, "nothing opens by itself")
		equal(#Waking.open(record, { [place.id] = true }), 1)
		equal(#Waking.open(record, { [place.id] = true }), 0, "only once")
		equal(Waking.awake(record), 0, "it is not one of the thirty")
		local met = 0
		for seed = 1, 300 do
			local usual = Floors.climb(seed).themes
			local fresh = Waking.themes(Waking.cleanTower({ woken = { place.id }, fresh = { place.id } }), seed)
			check(table.find(fresh, place.id), "certain in the next climb")
			local used = {}
			for depth, id in fresh do
				check(not used[id], "no floor twice")
				used[id] = true
				equal(Floors.byId[id].band, Floors.BANDS[depth])
				check(id == place.id or id == usual[depth], "and the others stay where they were")
			end
			met += if table.find(Waking.themes(Waking.cleanTower({ woken = { place.id } }), seed), place.id) then 1 else 0
			check(not table.find(Waking.themes(Waking.emptyTower(), seed), place.id), "shut, it is never met")
		end
		check(met > 80 and met < 160, `{place.id} on {met} of 300 climbs`)
		check(not table.find(Mastery.FLOORS, place.id), "no floor mastery")
		local before = Mastery.points(Mastery.new(), 0)
		local record2 = Mastery.new()
		record2.b[place.id] = 20
		record2.f[place.id] = 1e6
		equal(Mastery.points(record2, 0), before)
	end
	-- Both at once: two different floors, a stair apart or more.
	for seed = 1, 100 do
		local both = { "theatre", "observatory" }
		local themes = Waking.themes(Waking.cleanTower({ woken = both, fresh = both }), seed)
		check(table.find(themes, "theatre") and table.find(themes, "observatory"), "both are certain")
	end
end)

test("The floors' other versions: sound rooms, places to stand, and nothing more to spend", function()
	for _, floor in Floors.versions do
		local home = Floors.byId[floor.of]
		equal(Floors.home(floor.id), home.id)
		equal(Floors.home(home.id), home.id)
		equal(Floors.versionOf[home.id], floor)
		equal(floor.band, home.band)
		check(floor.hazard ~= home.hazard and floor.boss.kind ~= home.boss.kind, `{floor.id} plays another way`)
		check(#floor.arrival == 2 and #floor.lore > 80 and #floor.boss.intro == 2)
		check(not table.find(load("Mastery").FLOORS, floor.id), "its boss pays no point of the tree")
		for _, entry in floor.roster do
			check(SharedFoes[entry.kind] and not SharedFoes[entry.kind].boss, entry.kind)
		end
	end
	equal(table.concat(Floors.reached({ "stores", "cellar", "stores" }), ","), "stores,cellar")
end)

test("Waking: fresh things are certain, champions one a floor, and walls never move", function()
	local combat = 0
	for seed = 1, 120 do
		local plan = FloorGen.generate(seed, 1)
		local tower = Waking.cleanTower({ woken = { "mirrored", "kegmaster", "haunted" }, fresh = { "mirrored", "kegmaster" } })
		local before = #plan.order
		local placed = Waking.place(plan, tower)
		equal(#plan.order, before)
		check(placed.champion and placed.champion.id == "kegmaster" and placed.champion.fresh, "the champion is on the first floor")
		equal(plan.rooms[placed.champion.room].type, "combat")
		local found = nil
		for room, id in placed.elites do
			equal(plan.rooms[room].type, "combat")
			found = id
		end
		equal(found, "mirrored", "so is the trait")
		-- Nothing fresh: a quiet first floor, and champions now and then above.
		local calm = Waking.cleanTower({ woken = { "kegmaster", "duelist" } })
		check(Waking.place(plan, calm).champion == nil, "a first floor without a fresh champion")
		local above = Waking.place(FloorGen.generate(seed, 2), calm)
		combat += if above.champion then 1 else 0
	end
	check(combat > 40 and combat < 80, `a champion on about half the floors above: {combat} of 120`)
	local none = Waking.place(FloorGen.generate(5, 3), Waking.emptyTower())
	check(none.champion == nil and next(none.elites) == nil and next(none.grudges) == nil, "nothing woken, nothing changes")
end)

test("Waking: a foe that is fresh is met low in the tower, and then joins the crowd", function()
	local themes = {}
	for seed = 1, 150 do
		local climb = Floors.climb(seed)
		for _, id in Waking.FOES do
			local home = Waking.byId[id].home
			local on = Waking.meets(id, seed)
			check(on >= 1 and on <= Waking.FAR_HOME, `{id} on floor {on}`)
			if home and climb.themes[on] == home then
				themes[id] = true
			elseif not home then
				equal(on, 1)
			end
			local tower = Waking.cleanTower({ woken = { id }, fresh = { id } })
			local found = 0
			for floor = 1, 3 do
				for room, kind in Waking.place(FloorGen.generate(seed, floor), tower).foes do
					found += 1
					equal(kind, id)
					equal(floor, on)
					check(room ~= nil)
				end
			end
			equal(found, 1, "once")
		end
	end
	check(themes.angler and not themes.shade, "an Angler is met at home when the climb passes there, a Shade never waits for the top")
	-- Everything awake: three visitors a floor, and whoever lives there.
	local tower = Waking.cleanTower({ woken = table.clone(Waking.FOES) })
	local few = {}
	for seed = 1, 60 do
		for number, floor in { "cellar", "cistern", "kiln", "belfry", "hearth" } do
			local list = Waking.guests(tower, seed, number, floor)
			local at = { cistern = 1, belfry = 1, hearth = 2 }
			equal(#list, Waking.GUESTS + (at[floor] or 0), floor)
			for _, guest in list do
				local home = Waking.byId[guest.kind].home
				check(home == nil or home == floor, `{guest.kind} in the {floor}`)
				few[guest.kind] = true
			end
		end
	end
	for _, id in Waking.FOES do
		check(few[id], `{id} turns up`)
	end
	equal(#Waking.guests(Waking.emptyTower(), 3, 2, "cistern"), 0, "nothing woken, nobody comes")
end)

test("Grudges: a name, the book, a relic, and more each time it wins", function()
	local record = Waking.newRecord()
	check(Waking.fell(record, 7, "not_a_foe", 1, "b", {}, 3, false) == nil)
	check(Waking.fell(record, 7, "ember", 1, "b", {}, 3, false) == nil, "scenery holds no grudge")
	local g = Waking.fell(record, 7, "charger", 1, "book-1", { "warm_wax" }, 3, false)
	check(g and #g.name > 4 and g.book == "book-1" and g.wins == 1)
	equal(table.concat(g.relics, ","), "warm_wax")
	local name = g.name
	g = Waking.fell(record, 7, "charger", 2, "book-2", { "warm_wax", "quick_wick" }, 4, true)
	equal(g.name, name, "it keeps its name")
	equal(g.wins, 2)
	equal(g.floor, 2)
	equal(table.concat(g.relics, ","), "warm_wax,quick_wick", "and what it took")
	local boss = Waking.fell(record, 7, "warden", 1, "", {}, 5, false)
	check(boss.boss and #boss.relics == 0 and boss.name ~= nil)
	local tower = Waking.cleanTower({ grudges = { { user = 7, grudge = g }, { user = 8, grudge = boss }, { user = 9 } } })
	equal(#tower.grudges, 2, "a broken grudge is dropped")
	local placed = Waking.place(FloorGen.generate(9, 2), tower)
	local waiting = 0
	for _, list in placed.grudges do
		waiting += #list
	end
	equal(waiting, 1, "it waits on the floor where it won")
	equal(#Waking.place(FloorGen.generate(9, 1), tower).boss, 1, "a boss passes its grudge to the floor's boss")
end)

test("A party's tower: everything any of them has woken", function()
	local a, b = Waking.newRecord(), Waking.newRecord()
	a.woken, a.fresh = { "mirrored", "duelist" }, { "duelist" }
	b.woken = { "mirrored", "haunted" }
	Waking.fell(b, 2, "mote", 1, "", {}, 1, false)
	local tower = Waking.tower({
		{ user = 1, record = a, bosses = { cellar = 0 } },
		{ user = 2, record = b, bosses = { cellar = 3, kiln = 0 } },
	})
	equal(table.concat(tower.woken, ","), "mirrored,duelist,haunted")
	equal(table.concat(tower.fresh, ","), "duelist")
	equal(table.concat(tower.learned, ","), "cellar,kiln")
	equal(tower.grudges[1].user, 2)
	local copy = Waking.cleanTower(tower)
	equal(#copy.woken, 3)
	equal(#copy.learned, 2)
	equal(copy.grudges[1].grudge.name, tower.grudges[1].grudge.name, "a teleport brings it whole")
	local Climbs = load("Climbs")
	check(Climbs.remembers("climb") and Climbs.remembers("quick"))
	check(
		not Climbs.remembers("daily") and not Climbs.remembers("gauntlet") and not Climbs.remembers("raid") and not Climbs.remembers("yard")
	)
	check(Climbs.wakes("quick", 1) and Climbs.wakes("daily", 1) and not Climbs.wakes("climb", 0) and not Climbs.wakes("raid", 3))
end)

local Folk = load("Folk")
local Figures = load("Figures")

test("Folk: six people, a cage a climb, and a room on the floors", function()
	equal(#Folk.list, 6)
	local everyone = {}
	for _, person in Folk.list do
		table.insert(everyone, person.id)
	end
	for seed = 1, 200 do
		local who, floor = Folk.captive(seed, {}, everyone, 5)
		equal(floor, 1, "the very first is on the first floor")
		check(table.find(everyone, who))
		local _, later = Folk.captive(seed, { "nurse" }, { "tinker" }, 2)
		check(later >= 1 and later <= 2)
		equal(Folk.captive(seed, everyone, {}, 5), nil, "nobody is left to free")
		-- One friend visits once; six fill every floor, each once.
		local visits, seen = {}, 0
		for n = 1, 5 do
			local id = Folk.resident(seed, n, 5, { "nurse" }, visits)
			table.insert(visits, id)
			seen += if id == "nurse" then 1 else 0
		end
		equal(seen, 1, "one friend, one visit")
		visits = {}
		for n = 1, 5 do
			local id = Folk.resident(seed, n, 5, everyone, visits)
			check(id ~= "" and not table.find(visits, id), "a new face on every floor")
			check(n < 5 or (id ~= "warden" and id ~= "teller"), "nobody useless at the top")
			table.insert(visits, id)
		end
	end
end)

test("Folk: their room joins a floor without moving anything else", function()
	local missing = 0
	for seed = 1, 120 do
		local number = seed % 5 + 1
		local plain = FloorGen.generate(seed * 77, number)
		local plan = FloorGen.generate(seed * 77, number, { folk = "nurse" })
		check(#FloorGen.validate(plan) == 0, table.concat(FloorGen.validate(plan), "; "))
		for id, room in plain.rooms do
			equal(plan.rooms[id].type, room.type)
		end
		local found = nil
		for _, room in plan.rooms do
			found = if room.type == "folk" then room else found
		end
		if found then
			equal(found.folk, "nurse")
			equal(#found.portals, 1)
		else
			missing += 1
		end
	end
	check(missing <= 2, `{missing} floors without space`)
end)

test("Folk: two stairs, never to a floor already climbed", function()
	for seed = 1, 300 do
		local rng = Rng.new(seed)
		local climbed = { Floors.climb(seed).themes[1] }
		for number = 2, 5 do
			local ways = Folk.ways(seed, number, climbed)
			equal(#ways, 2)
			check(ways[1].prize ~= ways[2].prize and ways[1].twist ~= ways[2].twist, "they always differ")
			for _, way in ways do
				check(not table.find(climbed, way.floor), `seed {seed}: {way.floor} twice`)
				equal(Floors.byId[way.floor].band, Floors.BANDS[number])
				check(way.twist ~= "" and not table.find(Floors.byId[way.floor].excludeTwists, way.twist))
				equal(Folk.cleanWay(way).floor, way.floor)
			end
			if number < 5 then
				check(ways[1].floor ~= ways[2].floor, "two different floors")
			end
			local way = rng:pick(ways)
			table.insert(climbed, way.floor)
			local plan = FloorGen.generate(seed, number, { floor = way.floor, twist = way.twist })
			equal(plan.floorId, way.floor)
			equal(plan.twist, way.twist)
		end
	end
	equal(Folk.cleanWay({ floor = "nowhere" }), nil)
end)

test("Folk: tuning, feats and what they say", function()
	check(string.find(Folk.tuning("warm_wax"), "35%%, now %+52%%"), Folk.tuning("warm_wax"))
	local extra = Folk.extra({ "warm_wax", "warm_wax" }, { warm_wax = true })
	check(math.abs(extra.damage - 0.175) < 1e-6, "one of two is tuned")
	local many = 0
	for id, relic in Relics.byId do
		local said = Folk.tuning(id)
		many += if said then 1 else 0
		for stat, amount in relic.effects do
			check(Folk.raised(stat, amount) >= amount, `{id} would lose {stat}`)
		end
	end
	check(many >= 40, `she can work on {many}`)
	local summary = { kills = 12, bestChain = 9 }
	local told = Folk.tell("reaper", summary)
	summary.kills = 40
	equal(Folk.progress(told, summary), 28)
	summary.kills = 400
	equal(Folk.progress(told, summary), 40)
	for seed = 1, 40 do
		local feats = Folk.feats(summary, false, Rng.new(seed))
		equal(#feats, 3)
		for _, feat in feats do
			check(feat.id ~= "chain" and feat.id ~= "wizard", "nothing done already, nothing without the means")
		end
	end
	local last = { won = false, by = "a brute", floor = "The Crypt", book = "Ash Hymn", beat = "" }
	for _, person in Folk.list do
		local line = Folk.line(person.id, last, true, Rng.new(3))
		check(not string.find(line, "{", 1, true), line)
		check(table.find(person.hello, Folk.line(person.id, last, false, Rng.new(3))), "then they talk shop")
		check(#person.plea < 100 and #person.thanks < 100 and #person.work < 100)
	end
	for seed = 1, 20 do
		local line = Folk.line("merchant", last, true, Rng.new(seed))
		check(not string.find(line, "{", 1, true) and not string.find(line, "limps"), line)
	end
	local clean = Folk.clean({ freed = { "nurse", "nurse", "nobody", 4 }, last = { won = 1, by = {}, book = "B" } })
	equal(table.concat(clean.freed, ","), "nurse")
	equal(clean.last.won, false)
	equal(clean.last.by, "")
end)

test("Folk: a party shares whom it has freed, and a tower travels whole", function()
	local tower = Waking.tower({
		{ user = 1, record = Waking.newRecord(), bosses = {}, freed = { "nurse", "tinker" } },
		{ user = 2, record = Waking.newRecord(), bosses = {}, freed = { "warden" } },
	})
	equal(#tower.freed, 3)
	equal(#tower.missing, 3)
	local all = {}
	for _, person in Folk.list do
		table.insert(all, person.id)
	end
	local mixed = Waking.tower({
		{ user = 1, record = Waking.newRecord(), bosses = {}, freed = all },
		{ user = 2, record = Waking.newRecord(), bosses = {}, freed = { "warden" } },
	})
	equal(#mixed.missing, 5, "whoever is new to a friend is locked up again")
	tower.captive, tower.cage = "teller", 2
	tower.visits = { "nurse", "" }
	tower.ways["2"] = { floor = "kiln", twist = "dim", prize = "relic" }
	local copy = Waking.cleanTower(tower)
	equal(copy.captive, "teller")
	equal(copy.cage, 2)
	equal(copy.visits[1], "nurse")
	equal(#copy.visits, 2)
	equal(copy.ways["2"].floor, "kiln")
	equal(#Waking.cleanTower({ freed = 3, visits = "x", ways = 1 }).freed, 0)
end)

test("Deeds: counting, keeping, pins and what a profile already proves", function()
	equal(#Deeds.list, 17)
	local record = Deeds.newRecord()
	local facts = { wins = 0, bosses = {} }
	Deeds.keep(record, { lamplighter = 60, lamplit_choir = 7 })
	Deeds.keep(record, { lamplighter = 30, lamplit_choir = 4 })
	equal(record.counts.lamplighter, 90, "a total adds up")
	equal(record.counts.lamplit_choir, 7, "a climb's best stays")
	equal(#Deeds.settle(record, facts, { lamplighter = 9 }), 0)
	local new = Deeds.settle(record, facts, { lamplighter = 10, lamplit_choir = 3 })
	equal(#new, 1)
	equal(new[1].id, "lamplighter")
	equal(#Deeds.settle(record, facts, { lamplighter = 10 }), 0, "once")
	equal(Deeds.progress(Deeds.byId.lamplighter, record, facts), 100)
	-- An old save's wins and bosses count.
	local old = Deeds.newRecord()
	local names = {}
	for _, d in Deeds.settle(old, { wins = 2, bosses = { crypt = 0, kiln = 0, halls = 3, archive = 0, cellar = 6 } }) do
		names[d.id] = true
	end
	check(names.observatory and names.wax_twin and names.theatre and not names.waxwright)
	for _, id in { "dancer", "warden", "gambler", "lamplighter" } do
		Deeds.pin(old, id)
	end
	equal(table.concat(old.pins, ","), "warden,gambler,lamplighter", "three pins, the oldest makes room")
	Deeds.pin(old, "gambler")
	equal(#Deeds.pinned(old), 2, "pressed again, it comes off")
	check(not Deeds.pin(old, "observatory"), "a deed that is done needs no pin")
	local clean = Deeds.clean({
		counts = { warden = 0 / 0, dancer = 1, nonsense = 4 },
		done = { theatre = true, x = true },
		pins = { "x", "dancer" },
	})
	equal(clean.counts.dancer, 1)
	check(clean.counts.warden == nil and clean.counts.nonsense == nil and clean.done.theatre and not clean.done.x)
	equal(#clean.pins, 1)
end)

-- Relics that change the rules ---------------------------------------------------

local Bends, Dashes, Gauge = load("Bends"), load("Dashes"), load("Gauge")

local function near(a: number, b: number, why: string?)
	check(math.abs(a - b) < 1e-6, `{why or "near"}: {a}, not {b}`)
end

test("Dashes: one, two in a row, and one given back", function()
	local d = Dashes.new()
	check(Dashes.use(d, 0, 1, 1))
	check(not Dashes.use(d, 0.5, 1, 1), "one dash, one rest")
	near(Dashes.left(d, 0.5, 1), 0.5)
	check(not Dashes.use(d, 0.85, 1, 1) and Dashes.use(d, 0.85, 1, 1, 0.2), "the network's share is forgiven")
	d = Dashes.new()
	check(Dashes.use(d, 0, 2, 1) and Dashes.use(d, 0.1, 2, 1), "two in a row")
	check(not Dashes.use(d, 0.5, 2, 1))
	equal(Dashes.ready(d, 1.05, 2), 1, "the first is back")
	equal(Dashes.ready(d, 1.95, 2), 1, "the second rests after it")
	equal(Dashes.ready(d, 2.05, 2), 2)
	Dashes.use(d, 3, 2, 1)
	Dashes.use(d, 3, 2, 1)
	Dashes.give(d)
	equal(Dashes.ready(d, 3, 2), 1)
	Dashes.give(Dashes.new())
end)

test("Bends: melting, a kite's rain, circling hearts and purses", function()
	local fan = { hand = { id = "fan", n = 4 }, path = {}, body = {} }
	local n, hand, power, size = Bends.count(fan, { melt = 1 })
	equal(n, 1)
	equal(hand, "palm")
	near(power, 4 * Bends.MELT_KEEPS)
	check(size > 1 and size <= Bends.MELT_MOST)
	n, hand, power = Bends.count(fan, { shots = 2 })
	equal(n, 6)
	equal(hand, "fan")
	equal(power, 1)
	local _, _, ring = Bends.count({ hand = { id = "ring", n = 12 } }, { melt = 1 })
	near(ring, Bends.RING_MOST * Bends.MELT_KEEPS, "a ring never lands whole")
	check(Bends.lines(fan, {}) == fan, "nothing to change, nothing copied")
	equal(Bends.lines(fan, {}, true).hand.id, "sky")
	equal(Bends.lines(fan, { orbit_heart = 1 }).hand.id, "halo")
	equal(fan.hand.id, "fan", "the book itself stays as written")
	near(Bends.passing({ miser = 1, max_hp = 6 }, 50, 6), 1.5)
	near(Bends.passing({ miser = 1, max_hp = 6 }, 9999, 6), 3, "a purse counts to two hundred")
	near(Bends.passing({ weeping = 1, max_hp = 6 }, 0, 2), 1.3)
end)

test("Gauge: a card says what a relic does to the book you hold", function()
	local who = { relics = {}, coins = 60, hp = 6 }
	for _, id in { "burning_glass", "lead_ink", "short_fuse", "backwards_ink", "blown_ink", "blindfold", "hollow_crown" } do
		check(Gauge.measures(id), id)
	end
	for _, relic in Relics.list do
		if relic.simple then
			check(not Gauge.measures(relic.id), `{relic.id} says it itself`)
		end
	end
	check(not Gauge.measures("toll_shoes") and not Gauge.measures("no such relic"))
	check(Gauge.line({ id = "old" }, "lead_ink", who) == nil, "an old book is not measured")
	check(Gauge.line(nil, "lead_ink", who) == nil)
	equal((Gauge.line(Forge.starters(3)[1], "misers_scale", who)), "+60% with your book")
	-- One relic, many books: good for some and bad for others.
	for _, id in { "burning_glass", "lead_ink", "short_fuse", "blown_ink" } do
		local up, down = 0, 0
		for seed = 1, 6 do
			for _, book in Forge.starters(seed) do
				local boss, pack = Gauge.change(book, id, who)
				local words, good = Gauge.line(book, id, who)
				check(words and good, id)
				local again = Gauge.change(book, id, who)
				equal(again, boss, "the same answer twice")
				up += if boss >= 5 or pack >= 5 then 1 else 0
				down += if boss <= -5 or pack <= -5 then 1 else 0
			end
		end
		check(up >= 3 and down >= 3, `{id}: better for {up} and worse for {down} of 24 books`)
	end
end)

test("Callings: eight, seven behind deeds, and none on a tower for everyone", function()
	local Callings = load("Callings")
	local Deeds = load("Deeds")
	local Stats = load("Stats")
	equal(#Callings.list, 8)
	local record = Deeds.newRecord()
	local base = Stats.base()
	for _, calling in Callings.list do
		check(#calling.gives > 10, calling.id)
		equal(Callings.open(calling.id, record), calling.id == "spark", calling.id)
		equal(Callings.clean(calling.id, record), "spark")
		for k in calling.effects do
			check(base[k] ~= nil, `{calling.id}: {k} is a stat`)
		end
		for k in calling.times do
			check(base[k] ~= nil, `{calling.id}: {k} is a stat`)
		end
		if calling.id ~= "spark" then
			check(#calling.takes > 5, `{calling.id} takes something`)
			local deed = Deeds.byId[calling.id]
			equal(deed.opens, "calling")
			equal(deed.name, calling.name)
			check(Deeds.ARRIVED[calling.id], "arrived")
			record.done[calling.id] = true
			equal(Callings.clean(calling.id, record), calling.id)
		end
	end
	equal(Callings.clean(nil, record), "spark")
	equal(Callings.clean(7, record), "spark")
	check(Callings.allowed("climb") and Callings.allowed("quick") and Callings.allowed("raid") and Callings.allowed("yard"))
	check(not Callings.allowed("daily") and not Callings.allowed("gauntlet"))
end)

test("Great Relics: four for everyone, eight behind deeds, one at a time", function()
	equal(#Relics.greats, 12)
	equal(#Relics.openGreats({}), 4)
	equal(#Relics.openGreats({ wax_twin = true }), 5)
	equal(#Relics.openGreats(nil), 12)
	for _, relic in Relics.greats do
		if relic.deed then
			local deed = Deeds.byId[relic.deed]
			check(deed and deed.opens == "great" and Deeds.ARRIVED[deed.id], `{relic.id} has a deed that opens it`)
		end
	end
	equal(Relics.greatOf({ "warm_wax", "storm_kite" }), "storm_kite")
	check(Relics.greatOf({ "warm_wax" }) == nil)
	local simple, both = 0, 0
	for _, relic in Relics.list do
		simple += if relic.simple then 1 else 0
		both += if relic.both then 1 else 0
		check(not (relic.simple and relic.both), relic.id)
	end
	equal(simple, 16)
	equal(both, 16)
end)

-- Rooms ------------------------------------------------------------------------

local Layouts, Ways = load("Layouts"), load("Ways")

test("Layouts: 24 of them, every one fits real floors and can be walked", function()
	equal(#Layouts.list, 24, "layouts")
	local seen, rooms = {}, 0
	for seed = 1, 60 do
		for number = 1, 5 do
			local plan = FloorGen.generate(seed, number)
			Layouts.furnish(plan)
			for _, id in plan.order do
				local room = plan.rooms[id]
				if room.type ~= "combat" then
					equal(room.layout, nil, `only fights are furnished, not {room.type}`)
					continue
				end
				rooms += 1
				local layout = room.layout
				seen[layout.id] = (seen[layout.id] or 0) + 1
				equal(Layouts.byId[layout.id].shape, Layouts.shapeOf(room), `{layout.id} fits its room`)
				local mx, mz = Layouts.middle(room)
				local grid = Layouts.gridOf(room, layout.pieces)
				for _, door in Layouts.thresholds(plan, room) do
					for _, piece in layout.pieces do
						local r = Layouts.rectOf(piece, mx, mz)
						check(
							r.x0 >= door.x1 or r.x1 <= door.x0 or r.z0 >= door.z1 or r.z1 <= door.z0,
							`{seed}/{number}: {piece.kind} of {layout.id} stands in a doorway`
						)
					end
					check(Ways.nearest(grid, (door.x0 + door.x1) / 2, (door.z0 + door.z1) / 2, 4), `{layout.id}: a doorway is shut`)
				end
			end
		end
	end
	for _, layout in Layouts.list do
		check((seen[layout.id] or 0) >= rooms / 24 / 4, `{layout.id} is seen {seen[layout.id] or 0} times in {rooms} rooms`)
	end
	equal(seen.bare, nil, "no room goes without")
end)

test("Layouts: the same tower furnishes the same rooms, a champion's openly", function()
	for seed = 1, 20 do
		local a, b, c = FloorGen.generate(seed, 3), FloorGen.generate(seed, 3), FloorGen.generate(seed, 3)
		Layouts.furnish(a)
		Layouts.furnish(b)
		for _, id in a.order do
			if a.rooms[id].type == "combat" then
				equal(a.rooms[id].layout.id, b.rooms[id].layout.id, "the same layout")
				equal(#a.rooms[id].layout.pieces, #b.rooms[id].layout.pieces, "the same pieces")
				Layouts.furnish(c, id)
				local layout = Layouts.byId[c.rooms[id].layout.id]
				check(layout.open, `{layout.id} leaves a champion room`)
				for _, piece in layout.pieces do
					check(piece.kind ~= "pit", "and no pits")
				end
			end
		end
	end
end)

test("Ways: straight when nothing is between, round when something is", function()
	local cells = { ["0,0"] = true }
	local wall = { x0 = 14, x1 = 34, z0 = 23, z1 = 25 }
	local grid = Ways.new(cells, { wall }, {})
	equal((Ways.toward(grid, 6, 6, 40, 6, 1)), nil, "nothing between")
	-- Walk it: from one side of the wall to the other.
	local x, z = 24, 14
	for _ = 1, 200 do
		local dx, dz = Ways.toward(grid, x, z, 24, 36, 1)
		if not dx then
			local far = math.sqrt((24 - x) ^ 2 + (36 - z) ^ 2)
			if far < 1 then
				break
			end
			dx, dz = (24 - x) / far, (36 - z) / far
		end
		x, z = x + dx * 0.5, z + dz * 0.5
		check(not Ways.touches(wall, x, z, 0.6), `walked into the wall at {x}, {z}`)
	end
	check(math.abs(x - 24) < 1.5 and math.abs(z - 36) < 1.5, `got to {x}, {z}`)
	-- An L's missing corner is not a way.
	local bend = Ways.new({ ["0,0"] = true, ["1,0"] = true, ["0,1"] = true }, {}, {})
	check(not Ways.straight(bend, 90, 24, 24, 90, 1), "not through the outer corner")
	check(Ways.toward(bend, 90, 24, 24, 90, 1), "but round it")
end)

-- Report -------------------------------------------------------------------------

print(`{passed} passed, {failed} failed`)
if failed > 0 then
	process.exit(1)
end

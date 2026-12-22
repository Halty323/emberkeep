-- Prints what tools/sync_roblox.py makes on Roblox, as JSON: the products
-- and the pass, the badges, the sounds and the paintings, each read from the
-- game's own lists.
--
--     lune run tools/catalog.luau     (from the roblox/ folder)

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local serde = require("@lune/serde")

local SHARED = "src/shared"
local folder, loaded = {}, {}
local load

for _, entry in fs.readDir(SHARED) do
	local name = string.match(entry, "^(.+)%.luau$")
	if name then
		folder[name] = { module = name, Parent = folder }
	end
end

function load(name: string): any
	if not loaded[name] then
		loaded[name] = luau.load(fs.readFile(`{SHARED}/{name}.luau`), {
			debugName = name,
			environment = {
				script = folder[name],
				require = function(target)
					return load(target.module)
				end,
			},
		})()
	end
	return loaded[name]
end

local out = { products = {}, passes = {}, badges = {}, audio = { "effects" }, images = {} }
for _, p in load("Products").list do
	local list = if p.kind == "pass" then out.passes else out.products
	table.insert(list, { key = p.key, name = p.name, description = p.description, price = p.price })
end
for _, b in load("Badges").list do
	table.insert(out.badges, { key = b.key, name = b.name, description = b.description })
end
for name in load("SoundSheet").MUSIC do
	table.insert(out.audio, name)
end
table.sort(out.audio)
for _, p in load("Paintings").list do
	table.insert(out.images, { key = p.id, name = p.title })
end
print(serde.encode("json", out))

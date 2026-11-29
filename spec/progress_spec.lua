local progress = require "game.progress"

local function catalogOf(...)
	local packs = {}
	for i, count in ipairs({ ... }) do
		local keys = {}
		for l = 1, count do
			keys[l] = ("p%d/l%d"):format(i, l)
		end
		packs[i] = { id = "p" .. i, keys = keys, requires = i > 1 and { i - 1 } or {} }
	end
	return { packs = packs }
end

describe("progress", function()
	local catalog = catalogOf(4, 2)

	it("opens the first levels and unlocks by solving recent ones", function()
		local p = progress.new()
		assert.is_true(progress.isOpen(p, catalog, 1, 2))
		assert.is_false(progress.isOpen(p, catalog, 1, 3))
		progress.markSolved(p, "p1/l1")
		assert.is_true(progress.isOpen(p, catalog, 1, 3))
		assert.is_false(progress.isOpen(p, catalog, 1, 4))
	end)

	it("opens a pack once half of the previous one is solved", function()
		local p = progress.new()
		progress.markSolved(p, "p1/l1")
		assert.is_false(progress.isPackOpen(p, catalog, 2))
		progress.markSolved(p, "p1/l2")
		assert.is_true(progress.isPackOpen(p, catalog, 2))
	end)

	it("opens a branching pack once every pack it follows is half solved", function()
		local branched = catalogOf(2, 2, 2)
		branched.packs[3].requires = { 1, 2 }
		local p = progress.new({ solved = { ["p1/l1"] = true } })
		assert.is_true(progress.isPackOpen(p, branched, 2))
		assert.is_false(progress.isPackOpen(p, branched, 3))
		assert.same({ 3 }, progress.opensWith(p, branched, "p2/l2"))
		progress.markSolved(p, "p2/l2")
		assert.is_true(progress.isPackOpen(p, branched, 3))
		assert.same({ 3 }, progress.opensWith(p, branched, "p2/l2"))
		assert.same({}, progress.opensWith(p, branched, "p1/l2"))
	end)

	it("opens everything when the player asks", function()
		local p = progress.new()
		assert.is_true(progress.isOpen(p, catalog, 2, 2, true))
		assert.same({ 1, 3 }, { progress.next(p, catalog, 1, 2, true) })
	end)

	it("finds the next unsolved open level, crossing packs", function()
		local p = progress.new({ solved = { ["p1/l1"] = true, ["p1/l2"] = true, ["p1/l3"] = true, ["p1/l4"] = true } })
		assert.same({ 2, 1 }, { progress.next(p, catalog, 1, 4) })
		assert.is_nil(progress.next(p, catalog, 2, 2))
	end)
end)

describe("catalog", function()
	local catalog_loader = require "main.catalog"

	it("chains packs within a part and opens a part after the packs it names", function()
		local files = {
			["/i.lua"] = [[return { parts = {
				{ title = "A", packs = { "a1", "a2" } },
				{ title = "B", after = { "a1", "gone" }, packs = { "b1", "b2" } },
			} }]],
		}
		for _, id in ipairs({ "a1", "a2", "b1", "b2" }) do
			files[("/levels/%s/pack.lua"):format(id)] = "return { levels = {} }"
		end
		local catalog = assert(catalog_loader.load("/i.lua", function(path) return files[path] end))
		local requires = {}
		for p, pack in ipairs(catalog.packs) do
			requires[p] = pack.requires
		end
		assert.same({ {}, { 1 }, { 1 }, { 3 } }, requires)
		assert.same({ 3, 4 }, catalog.parts[2].packs)
	end)
end)

describe("lessons", function()
	local level = require "core.level"
	local lessons = require "game.lessons"

	it("lists the cards a level relies on, in teaching order", function()
		local lvl = assert(level.parse({
			views = { "front", "side", "top" },
			walls = { side = "count" },
			pieces = { A = { glass = "cyan" }, B = "slate" },
			layers = { { "AB" } },
		}))
		assert.same({ "controls", "shadows", "floor", "glass", "count" }, lessons.uses(lvl))
		assert.same({ "floor", "glass", "count" }, lessons.unseen({ controls = true, shadows = true }, lvl))
	end)
end)

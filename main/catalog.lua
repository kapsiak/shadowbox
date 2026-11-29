local hot = require "core.hot"
local level = require "core.level"
local source_data = require "core.source"
local lessons = require "game.lessons"
local theme = require "view.theme"

local M = {}

M.INDEX = "/levels/index.lua"

local function defaultRead(path)
	return sys.load_resource(path)
end

local function evalResource(read, path)
	local source = read(path)
	if not source then
		return nil, path .. ": not found"
	end
	local value, err = source_data.eval(source, path)
	if err then
		return nil, err
	end
	return value
end

local function painted(lvl, path)
	for _, piece in ipairs(lvl.pieces) do
		for name, palette in pairs(theme.palettes) do
			if piece.color and not palette[piece.color] then
				return nil, ("%s: piece %s: colour '%s' is not in the %s palette"):format(path, piece.key, piece.color, name)
			end
		end
	end
	return lvl
end

local function loadLevel(read, path)
	local source = read(path)
	if not source then
		return nil, path .. ": not found"
	end
	local lvl, err = level.load(source, path)
	if not lvl then
		return nil, err
	end
	return painted(lvl, path)
end

local function loadPack(read, id, limit)
	local manifest_path = ("/levels/%s/pack.lua"):format(id)
	local manifest, err = evalResource(read, manifest_path)
	if not manifest then
		return nil, err
	end
	local pack = { id = id, title = manifest.title or id, intro = manifest.intro, accent = manifest.accent,
		levels = {}, keys = {}, paths = {} }
	for i = 1, math.min(#manifest.levels, limit or math.huge) do
		local name = manifest.levels[i]
		local path = ("/levels/%s/%s.lua"):format(id, name)
		local lvl, level_err = loadLevel(read, path)
		if not lvl then
			return nil, level_err
		end
		pack.levels[i] = lvl
		pack.keys[i] = id .. "/" .. name
		pack.paths[i] = path
	end
	return pack
end

function M.ruleIds(catalog)
	local used = {}
	for _, pack in ipairs(catalog.packs) do
		for _, lvl in ipairs(pack.levels) do
			for _, id in ipairs(lessons.uses(lvl)) do
				used[id] = true
			end
		end
	end
	local ids = {}
	for _, id in ipairs(lessons.order) do
		if used[id] then
			ids[#ids + 1] = id
		end
	end
	return ids
end

function M.rulePath(id)
	return ("/levels/rules/%s.lua"):format(id)
end

function M.loadRules(catalog, read)
	read = read or defaultRead
	local cards = {}
	for _, id in ipairs(M.ruleIds(catalog)) do
		local path = M.rulePath(id)
		local def, err = evalResource(read, path)
		if not def then
			return nil, err
		end
		local lvl, level_err = level.parse(def, path)
		if lvl then
			lvl, level_err = painted(lvl, path)
		end
		if not lvl then
			return nil, level_err
		end
		cards[id] = { id = id, title = def.title or id, text = def.text or "", touch = def.touch, level = lvl }
	end
	return cards
end

M.SHOWCASE = "/levels/showcase.lua"

function M.loadShowcase(read)
	return loadLevel(read or defaultRead, M.SHOWCASE)
end

function M.load(index_path, read)
	read = read or defaultRead
	local index, err = evalResource(read, index_path or M.INDEX)
	if not index then
		return nil, err
	end
	local limits = index.limit or {}
	local catalog = { packs = {}, parts = {} }
	local where = {}
	for p, part in ipairs(index.parts) do
		catalog.parts[p] = { title = part.title, packs = {} }
		for i, id in ipairs(part.packs) do
			local pack, pack_err = loadPack(read, id, limits[id])
			if not pack then
				return nil, pack_err
			end
			local n = #catalog.packs + 1
			catalog.packs[n], where[id], pack.part = pack, n, p
			catalog.parts[p].packs[i] = n
		end
	end
	-- A part's first pack follows the packs in `after` (those not in this catalog are skipped);
	-- the others follow the pack before them.
	for p, part in ipairs(catalog.parts) do
		for i, n in ipairs(part.packs) do
			local requires = {}
			if i > 1 then
				requires[1] = part.packs[i - 1]
			else
				for _, id in ipairs(index.parts[p].after or {}) do
					requires[#requires + 1] = where[id]
				end
			end
			catalog.packs[n].requires = requires
		end
	end
	return catalog
end

return hot(..., M)

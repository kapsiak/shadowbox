-- Pure Lua. `open_all` (a setting) opens every pack for play; what play itself has opened
-- (`isNew`, `opensWith`) ignores it.
local hot = require "core.hot"
local M = {}

local OPEN_AT_START = 2
local LOOKBACK = 2
local PACK_THRESHOLD = 0.5

local function trueSet(t)
	local out = {}
	for key, value in pairs(type(t) == "table" and t or {}) do
		out[key] = value == true or nil
	end
	return out
end

function M.new(data)
	data = data or {}
	return { solved = trueSet(data.solved), seen = trueSet(data.seen), visited = trueSet(data.visited) }
end

function M.data(progress)
	return { solved = progress.solved, seen = progress.seen, visited = progress.visited }
end

-- Replaced rather than changed, like `seen`.
function M.markVisited(progress, pack_id)
	local visited = { [pack_id] = true }
	for id in pairs(progress.visited) do
		visited[id] = true
	end
	progress.visited = visited
end

function M.forgetVisited(progress)
	progress.visited = {}
end

function M.isNew(progress, catalog, pack_index)
	return not progress.visited[catalog.packs[pack_index].id] and M.isPackOpen(progress, catalog, pack_index)
end

-- `seen` is replaced rather than changed, so a change shows as a new table.
function M.markSeen(progress, card)
	local seen = { [card] = true }
	for id in pairs(progress.seen) do
		seen[id] = true
	end
	progress.seen = seen
end

function M.isSolved(progress, key)
	return progress.solved[key] == true
end

function M.markSolved(progress, key)
	progress.solved[key] = true
end

function M.solvedCount(progress, pack)
	local n = 0
	for _, key in ipairs(pack.keys) do
		n = n + (progress.solved[key] and 1 or 0)
	end
	return n
end

function M.totals(progress, catalog)
	local solved, total = 0, 0
	for _, pack in ipairs(catalog.packs) do
		solved, total = solved + M.solvedCount(progress, pack), total + #pack.keys
	end
	return solved, total
end

-- Whether the pack's prerequisites are met, counting `key` as solved or not as `solved` says.
local function ready(progress, catalog, pack_index, key, solved)
	for _, need in ipairs(catalog.packs[pack_index].requires) do
		local before, n = catalog.packs[need], 0
		for _, k in ipairs(before.keys) do
			if k == key and solved or k ~= key and progress.solved[k] then
				n = n + 1
			end
		end
		if n < math.ceil(#before.keys * PACK_THRESHOLD) then
			return false
		end
	end
	return true
end

function M.isPackOpen(progress, catalog, pack_index, open_all)
	return open_all or ready(progress, catalog, pack_index)
end

-- The packs that solving `key` opens; the same before and after the solve is recorded.
function M.opensWith(progress, catalog, key)
	local opens = {}
	for p in ipairs(catalog.packs) do
		if not ready(progress, catalog, p, key, false) and ready(progress, catalog, p, key, true) then
			opens[#opens + 1] = p
		end
	end
	return opens
end

function M.isOpen(progress, catalog, pack_index, level_index, open_all)
	if not M.isPackOpen(progress, catalog, pack_index, open_all) then
		return false
	end
	if open_all or level_index <= OPEN_AT_START then
		return true
	end
	local keys = catalog.packs[pack_index].keys
	for back = 1, LOOKBACK do
		if progress.solved[keys[level_index - back]] then
			return true
		end
	end
	return false
end

function M.next(progress, catalog, pack_index, level_index, open_all)
	local p, l = pack_index, level_index + 1
	while catalog.packs[p] do
		if catalog.packs[p].keys[l] then
			if M.isOpen(progress, catalog, p, l, open_all) and not M.isSolved(progress, catalog.packs[p].keys[l]) then
				return p, l
			end
			l = l + 1
		else
			p, l = p + 1, 1
		end
	end
end

return hot(..., M)

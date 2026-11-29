-- Debug builds only: screens staged through the Automation Bridge for store art and screenshots
-- (tools/store_art.py, tools/screenshots.py). A stage: { pose } (see main/pose_screen), or
-- { to = "menu" | "select" | "play", touch, scale = interface scale in place of the display's,
-- chapter = pack id, level = "pack/level",
-- placed = how many pieces stand at their solution (the lowest first; the next is selected),
-- card = rule card shown on entry }.
local hot = require "core.hot"
local menu_screen = require "main.menu_screen"
local play_screen = require "main.play_screen"
local select_screen = require "main.select_screen"
local pose_screen = require "main.pose_screen"

local M = {}

local function packNamed(catalog, id)
	for n, pack in ipairs(catalog.packs) do
		if pack.id == id then
			return n, pack
		end
	end
	error("no pack " .. tostring(id))
end

-- Piece ids, lowest solution first.
local function bottomUp(lvl)
	local order = {}
	for id in ipairs(lvl.pieces) do
		order[id] = id
	end
	table.sort(order, function(a, b)
		local ya, yb = lvl.solution[a].cell[2], lvl.solution[b].cell[2]
		return ya < yb or ya == yb and a < b
	end)
	return order
end

local function play(app, s)
	local _, pack = packNamed(app.catalog, s.level:match("^[^/]+"))
	local index
	for i, key in ipairs(pack.keys) do
		index = key == s.level and i or index
	end
	local lvl = assert(pack.levels[index], s.level)
	local order, board, seen = bottomUp(lvl), {}, {}
	for i = 1, s.placed or 0 do
		board[order[i]] = lvl.solution[order[i]]
	end
	for id in pairs(app.rules) do
		seen[id] = id ~= s.card or nil
	end
	local screen = play_screen.enter(pack, index, app.pool, app.factories, board, nil, app.rules, seen)
	screen.session.selected = order[(s.placed or 0) + 1]
	return screen
end

function M.enter(app, s)
	if s.pose then
		return pose_screen.enter(s.pose, app.pool)
	elseif s.to == "select" then
		local chapter = s.chapter and packNamed(app.catalog, s.chapter)
		return select_screen.enter(app.catalog, app.saved, app.boards, app.pool, chapter, app.thumb_atlas)
	elseif s.to == "play" then
		return play(app, s)
	end
	return menu_screen.enter(app.showcase, app.pool, app.rules)
end

return hot(..., M)

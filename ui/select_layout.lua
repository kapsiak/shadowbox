local hot = require "core.hot"
local progress = require "game.progress"
local hud_layout = require "ui.hud_layout"

local M = {}

local NODE_DP = 120
local CELL = 1.55
local ROW = 1.6
local MAX_COLUMNS = 6
local DOT_SPACING = 0.15
local GAP = 0.58
local TURN = 0.32
local SAMPLES = 32
local FOCUS_HEIGHT = 0.45
local TILE_DP = 190
local TILE_ASPECT = 0.58
local MAX_TILES = 5

local function frame(screen)
	local short = math.min(screen.w, screen.h)
	local margin = math.max(short * 0.04, 16 * screen.scale) + math.max(screen.safe.left, screen.safe.right)
	return short, margin, math.min(short * 0.06, 34 * screen.scale)
end

local function trailDots(dots, at, node, accent, lit)
	local samples, length = { { at(0) } }, 0
	samples[1][3] = 0
	for i = 1, SAMPLES do
		local x, y = at(i / SAMPLES)
		local last = samples[#samples]
		length = length + math.sqrt((x - last[1]) ^ 2 + (y - last[2]) ^ 2)
		samples[#samples + 1] = { x, y, length }
	end
	local count = math.max(1, math.floor(length / (node * DOT_SPACING)))
	local j = 1
	for i = 0, count do
		local d = length * i / count
		while j < SAMPLES and samples[j + 1][3] < d do
			j = j + 1
		end
		local a, b = samples[j], samples[j + 1]
		local f = (d - a[3]) / math.max(b[3] - a[3], 1e-6)
		dots[#dots + 1] = {
			x = a[1] + (b[1] - a[1]) * f, y = a[2] + (b[2] - a[2]) * f,
			size = node * 0.07, accent = accent, lit = lit,
		}
	end
end

local function trailCurve(from, to, node)
	if from.y == to.y then
		local dir = to.x > from.x and 1 or -1
		local x0, x1 = from.x + dir * node * GAP, to.x - dir * node * GAP
		return function(t)
			return x0 + (x1 - x0) * t, from.y
		end
	end
	local side, drop = from.side, from.y - to.y
	return function(t)
		local a = math.pi * t
		return from.x + side * node * (GAP + TURN * math.sin(a)), from.y - drop * (1 - math.cos(a)) / 2
	end
end

local function levelState(saved, catalog, p, l, open_all)
	local key = catalog.packs[p].keys[l]
	return progress.isSolved(saved, key) and "solved" or progress.isOpen(saved, catalog, p, l, open_all) and "open" or "locked"
end

function M.compute(screen, catalog, saved, chapter)
	local w, h, safe = screen.w, screen.h, screen.safe
	local short, margin, title_size = frame(screen)
	local node = math.min(math.max(NODE_DP * screen.scale, short * 0.17), short * 0.28)
	local pack = catalog.packs[chapter]
	local usable = w - 2 * (margin + node * (TURN + 0.1))
	local columns = math.max(2, math.min(MAX_COLUMNS, #pack.keys, math.floor(usable / (node * CELL))))
	local cell = math.min(usable / columns, node * CELL * 1.3)
	local cx = w / 2
	local left = cx - cell * columns / 2
	local open_all = screen.settings and screen.settings.open_all
	local cur_p, cur_l = progress.next(saved, catalog, 1, 0, open_all)
	local y = h - safe.top - margin - title_size * 0.6
	local back = M.backKey(screen)
	local layout = {
		back = back,
		title = { text = "Levels", x = cx, y = y, size = title_size },
		kind = "chapter", nodes = {}, trail = {}, calm = screen.settings and screen.settings.reduced_motion,
	}
	y = y - title_size * 1.25
	local part = catalog.parts[pack.part]
	local arrow = title_size * 1.3
	local arrow_x = math.min(cx - (back.x + back.size / 2) - arrow * 0.6, title_size * 4.5)
	layout.part = { text = part.title, x = cx, y = y, size = title_size * 0.5 }
	layout.arrows = {
		prev = { x = cx - arrow_x, y = y, size = arrow },
		next = { x = cx + arrow_x, y = y, size = arrow },
	}
	y = y - title_size * 1.8

	local page_w = math.min(w - margin, cell * columns + 2 * node * (GAP + TURN + 0.2))
	local open_pack = progress.isPackOpen(saved, catalog, chapter, open_all)
	local page_top = y + title_size * 1.1
	layout.banner = {
		x = cx, y = y, size = title_size * 0.8, accent = pack.accent,
		text = pack.title, intro = open_pack and pack.intro or "Locked",
		detail = ("%d / %d"):format(progress.solvedCount(saved, pack), #pack.keys),
		enabled = open_pack,
	}
	local top = y - title_size * 1.6 - node * 0.75
	local previous, focus_y
	for l, key in ipairs(pack.keys) do
		local row, column = math.floor((l - 1) / columns), (l - 1) % columns
		local reversed = row % 2 == 1
		local state = levelState(saved, catalog, chapter, l, open_all)
		local spec = {
			id = key, pack = chapter, index = l, name = pack.levels[l].name, state = state,
			current = chapter == cur_p and l == cur_l, accent = pack.accent, enabled = state ~= "locked",
			x = left + cell * ((reversed and columns - 1 - column or column) + 0.5),
			y = top - row * node * ROW, size = node, side = reversed and -1 or 1,
		}
		layout.nodes[#layout.nodes + 1] = spec
		if previous then
			trailDots(layout.trail, trailCurve(previous, spec, node), node, pack.accent, previous.state == "solved")
		end
		if spec.current then
			focus_y = spec.y
		end
		previous = spec
	end
	local page_bottom = previous.y - node * 0.75 - title_size * 0.2
	layout.page = { x = cx, y = (page_top + page_bottom) / 2, w = page_w, h = page_top - page_bottom }
	layout.max_scroll = math.max(0, safe.bottom + margin - page_bottom)
	layout.focus = focus_y and math.max(0, math.min(layout.max_scroll, h * FOCUS_HEIGHT - focus_y)) or 0
	return layout
end

-- A tile's parts, from its box: title (fitted by the GUI within `max_w`), accent rule, count,
-- progress bar, and a corner for the lock, check or "New" tag.
local function tileParts(tile, size)
	local pad = size * 0.5
	local left, top, bottom = tile.x - tile.w / 2, tile.y + tile.h / 2, tile.y - tile.h / 2
	local title_y = top - pad - size * 0.22
	local bar_h = size * 0.22
	local bar_y = bottom + pad * 0.9
	tile.title = { x = left + pad, y = title_y, size = size * 0.75, max_w = tile.w - 3 * pad - (tile.new and size * 1.6 or 0) }
	tile.rule = { x = left + pad + size * 0.8, y = title_y - size * 0.6, w = size * 1.6, h = size * 0.1 }
	tile.count = { x = left + pad, y = bar_y + bar_h + size * 0.35, size = size * 0.5 }
	tile.bar = { left = left + pad, y = bar_y, w = tile.w - 2 * pad, h = bar_h }
	tile.icon = { x = tile.x + tile.w / 2 - pad, y = title_y, size = size * 0.45 }
	tile.tag = { x = tile.x + tile.w / 2 - pad * 0.6 - size * 0.8, y = title_y, w = size * 1.6, h = size * 0.72, size = size * 0.45 }
end

-- `focus_pack` is scrolled into view; without it, the pack holding the next level.
function M.overview(screen, catalog, saved, focus_pack)
	local w, h, safe = screen.w, screen.h, screen.safe
	local _, margin, title_size = frame(screen)
	local open_all = screen.settings and screen.settings.open_all
	local cur_p = progress.next(saved, catalog, 1, 0, open_all)
	focus_pack = focus_pack or cur_p
	local room, gap = w - 2 * margin, title_size * 0.5
	local columns = math.max(2, math.min(MAX_TILES, math.floor((room + gap) / (TILE_DP * screen.scale + gap))))
	local tile_w = math.min((room - gap * (columns - 1)) / columns, TILE_DP * screen.scale * 1.2)
	local usable = tile_w * columns + gap * (columns - 1)
	local tile_h = tile_w * TILE_ASPECT
	local left = w / 2 - usable / 2
	local y = h - safe.top - margin - title_size * 0.6
	local layout = {
		kind = "overview", back = M.backKey(screen),
		title = { text = "Levels", x = w / 2, y = y, size = title_size },
		parts = {}, tiles = {}, calm = screen.settings and screen.settings.reduced_motion,
	}
	y = y - title_size * 1.4
	local focus_y
	for _, part in ipairs(catalog.parts) do
		y = y - title_size * 0.7
		layout.parts[#layout.parts + 1] = { text = part.title, x = left, y = y, w = usable, size = title_size * 0.75 }
		y = y - title_size * 0.75
		for i, p in ipairs(part.packs) do
			local column = (i - 1) % columns
			if column == 0 then
				y = y - tile_h - (i > 1 and gap or 0)
			end
			local pack = catalog.packs[p]
			local open = progress.isPackOpen(saved, catalog, p, open_all)
			local solved = progress.solvedCount(saved, pack)
			local tile = {
				id = p, x = left + column * (tile_w + gap) + tile_w / 2, y = y + tile_h / 2, w = tile_w, h = tile_h,
				text = pack.title, accent = pack.accent, enabled = open, current = p == cur_p,
				detail = ("%d / %d"):format(solved, #pack.keys), share = solved / #pack.keys,
				done = solved == #pack.keys, new = progress.isNew(saved, catalog, p),
			}
			tileParts(tile, title_size)
			layout.tiles[#layout.tiles + 1] = tile
			if p == focus_pack then
				focus_y = tile.y
			end
		end
		y = y - gap
	end
	layout.max_scroll = math.max(0, safe.bottom + margin - y)
	layout.focus = focus_y and math.max(0, math.min(layout.max_scroll, h * FOCUS_HEIGHT - focus_y)) or 0
	return layout
end

function M.backKey(screen)
	local size = hud_layout.keySize(math.min(screen.w, screen.h), screen.scale)
	local margin = size * 0.35
	return { x = screen.safe.left + margin + size / 2, y = screen.h - screen.safe.top - margin - size / 2, size = size }
end

return hot(..., M)

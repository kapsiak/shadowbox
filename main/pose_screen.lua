-- Debug builds only: a board posed for key art, with no interface. Opened by the Automation
-- Bridge command `third_angle.pose` (`tools/store_art.py`); any menu intent returns to the menu.
-- A pose: { source = level file text, yaw, pitch (degrees), zoom, insets = { left, right, top,
-- bottom }, lift = { [piece key] = cells }, tile = { n, i, j } (one part of an n by n grid, so
-- art larger than the window is captured in parts) }.
local hot = require "core.hot"
local core_rules = require "core.rules"
local catalog = require "main.catalog"
local board_view = require "view.board_view"
local board_pool = require "view.board_pool"
local orbit = require "view.orbit"
local cameras = require "view.cameras"

local M = {}

local function setTile(x, y, share)
	go.set(msg.url("/background#mesh"), "tile", vmath.vector4(x, y, share, share))
end

local function lifted(lvl, lift)
	local poses = {}
	for id, pose in pairs(lvl.solution) do
		poses[id] = pose
	end
	for _, piece in ipairs(lvl.pieces) do
		local up = lift[piece.key]
		if up then
			local pose = poses[piece.id]
			local c = pose.cell
			poses[piece.id] = { cell = { c[1], c[2] + up, c[3] }, orient = pose.orient }
		end
	end
	return poses
end

function M.enter(pose, pool)
	local lvl = assert(catalog.loadShowcase(function() return pose.source end))
	local slot = board_pool.acquire(pool, lvl)
	local rig = orbit.new(board_view.bounds(lvl))
	local view = rig.goal
	view.yaw, view.pitch, view.zoom = math.rad(pose.yaw or 35), math.rad(pose.pitch or -28), pose.zoom or 1
	rig.current = { yaw = view.yaw, pitch = view.pitch, zoom = view.zoom, ortho = 0 }
	local poses = lifted(lvl, pose.lift or {})
	local insets = pose.insets or {}
	return {
		module = M, slot = slot, board = slot.board, rig = rig, tile = pose.tile, fresh = true,
		insets = { left = insets.left or 0, right = insets.right or 0, top = insets.top or 0, bottom = insets.bottom or 0 },
		display = { poses = poses, evaluation = core_rules.evaluate(lvl, { poses = poses }) },
	}
end

function M.exit(screen)
	board_pool.release(screen.slot)
	setTile(0, 0, 1)
end

function M.layout() end

function M.hit() end

function M.button() end

function M.gesture(screen, g, intents)
	if g.kind == "key" and g.pressed and g.key == "escape" then
		intents[#intents + 1] = { kind = "menu" }
	end
end

function M.apply(_, intent)
	if intent.kind == "menu" then
		return { to = "menu" }
	end
end

function M.present(screen, dt, info)
	local w, h = info.w, info.h
	local position, rotation, fov, near, far = orbit.lens(screen.rig, w / h, screen.insets)
	cameras.set("board", position, rotation, fov, w / h, near, far, screen.tile)
	local eye = orbit.eyeDirection(screen.rig)
	board_view.configure(screen.board, info.settings)
	board_view.present(screen.board, screen.display, nil, nil)
	if screen.fresh then
		local tile = screen.tile or { n = 1, i = 0, j = 0 }
		setTile(tile.i / tile.n, tile.j / tile.n, 1 / tile.n)
		board_view.finish(screen.board, eye, 0)
		screen.fresh = false
	end
	board_view.step(screen.board, dt, eye, 0)
end

return hot(..., M)

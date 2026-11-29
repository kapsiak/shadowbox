-- The selected piece held large beside the board: turned freely while the player turns it,
-- eased to its snapped orientation otherwise. Drawn by the tray camera.
local hot = require "core.hot"
local memo = require "core.memo"
local motion = require "view.motion"
local piece_look = require "view.piece_look"
local board_view = require "view.board_view"
local tray_view = require "view.tray_view"

local M = {}

local EASE_RATE = 16
local FILL = 0.8

function M.create(level, factories, buffers)
	local view = { level = level, pieces = {}, inputs = {} }
	for _, piece in ipairs(level.pieces) do
		local p = tray_view.spawn(piece, factories, buffers)
		go.set(p.mesh, "fx", p.fx)
		view.pieces[piece.id] = p
	end
	return view
end

function M.configure(view, prefs)
	view.look = piece_look.update(view.look, view.pieces, view.level, prefs)
end

local function quatOf(m)
	return vmath.quat_basis(vmath.vector3(m[1], m[4], m[7]), vmath.vector3(m[2], m[5], m[8]),
		vmath.vector3(m[3], m[6], m[9]))
end

local function show(view, id)
	if view.id then
		msg.post(view.pieces[view.id].mesh, "disable")
	end
	if id then
		msg.post(view.pieces[id].mesh, "enable")
	end
	view.id, view.rotation = id, nil
end

-- `free` is the rotation matrix while the player turns the piece, nil otherwise.
function M.present(view, tray, rect, id, orientation, free)
	local shown = rect and id
	if shown ~= view.id then
		show(view, shown)
	end
	if not shown or not memo.changed(view.inputs, rect, id, orientation, free, tray.rotation, tray.screen_height) then
		return
	end
	view.rect, view.free = rect, free ~= nil
	view.goal = free and quatOf(free) or board_view.poseRotation(orientation)
	view.awake = true
end

function M.step(view, tray, dt)
	if not (view.awake and view.id) then
		return
	end
	local goal = view.goal
	if view.free or not view.rotation or tray_view.sameRotation(view.rotation, goal) then
		view.rotation, view.awake = goal, false
	else
		view.rotation = vmath.slerp(motion.blend(EASE_RATE, dt), view.rotation, goal)
	end
	local p, r = view.pieces[view.id], view.rect
	tray_view.place(tray, p.go, r.x, r.y, r.size * FILL, view.rotation, p.center, p.extent)
end

function M.destroy(view)
	for _, p in pairs(view.pieces) do
		go.delete(p.go)
	end
end

return hot(..., M)

local hot = require "core.hot"
local orient = require "core.orient"
local shape = require "core.shape"
local memo = require "core.memo"
local motion = require "view.motion"
local piece_look = require "view.piece_look"
local palette = require "view.palette"
local cameras = require "view.cameras"
local board_view = require "view.board_view"

local M = {}

local DEPTH = 10
local CAMERA_POSITION = vmath.vector3(0, -1000, 0)
local CAMERA_FOV = 0.5
local SLOT_FILL = 0.85
local EASE_RATE = 14

local function boxOf(cells)
	local lo, hi = shape.bounds(cells)
	local center = vmath.vector3((lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2, (lo[3] + hi[3]) / 2)
	local diagonal = vmath.vector3(hi[1] - lo[1] + 1, hi[2] - lo[2] + 1, hi[3] - lo[3] + 1)
	return center, vmath.length(diagonal)
end

-- A piece drawn by the tray camera, hidden until shown.
function M.spawn(piece, factories, buffers)
	local object = factory.create(palette.isGlass(piece) and factories.glass_tray_piece or factories.tray_piece)
	local mesh = msg.url(nil, object, "mesh")
	go.set(mesh, "vertices", buffers[piece.id])
	piece_look.applyLight(mesh)
	msg.post(mesh, "disable")
	local center, extent = boxOf(piece.shape.forms[orient.identity])
	return { go = msg.url(nil, object, nil), mesh = mesh, center = center, extent = extent, shown = false,
		fx = vmath.vector4(), goal_fx = vmath.vector4(), emphasis = 0 }
end

function M.create(level, factories, buffers)
	local view = { level = level, pieces = {}, slots = {}, height = 0, extent = 1, count = #level.pieces, inputs = {}, lens = {} }
	for _, piece in ipairs(level.pieces) do
		local piece_view = M.spawn(piece, factories, buffers)
		view.pieces[piece.id] = piece_view
		view.extent = math.max(view.extent, piece_view.extent)
	end
	return view
end

local function heldChanged(view, held)
	for id, piece_view in pairs(view.pieces) do
		if (held[id] or orient.identity) ~= piece_view.orient then
			return true
		end
	end
	return false
end

function M.present(view, display, ui, w, h, inset, rotation)
	if not (memo.changed(view.inputs, display, w, h, rotation, ui.selected, ui.hovered, ui.pointer)
		or heldChanged(view, ui.held)) then
		return
	end
	if memo.changed(view.lens, w, h, rotation) then
		cameras.set("tray", CAMERA_POSITION, rotation, CAMERA_FOV, w / h, 0.1, 50)
	end
	view.rotation = rotation
	view.screen_width = w
	view.screen_height = h
	view.height = h * inset
	view.slots = {}
	view.awake = true
	local unplaced = {}
	for id in pairs(view.pieces) do
		if not display.poses[id] then
			unplaced[#unplaced + 1] = id
		end
	end
	table.sort(unplaced)
	local slot = math.min(w * 0.9 / view.count, view.height * 1.3)
	local left = (w - slot * #unplaced) / 2
	for i, id in ipairs(unplaced) do
		view.slots[id] = { x = left + slot * (i - 0.5), y = view.height / 2, size = slot }
	end
	local held = view.slots[display.dragging or -1]
	if held and ui.pointer then
		held.x, held.y, held.size, held.held = ui.pointer.x, ui.pointer.y, slot * 1.2, true
	end
	for id, piece_view in pairs(view.pieces) do
		piece_view.orient = (id == display.dragging and ui.drag_orient) or ui.held[id] or orient.identity
		piece_view.goal_rotation = board_view.poseRotation(piece_view.orient)
		piece_view.goal_fx = vmath.vector4(id == ui.selected and 1 or 0, 0, 0, id == ui.hovered and 1 or 0)
		piece_view.emphasis = (id == ui.selected or id == ui.hovered) and 1 or 0
	end
end

function M.configure(view, prefs)
	view.look = piece_look.update(view.look, view.pieces, view.level, prefs)
end

function M.contains(view, y)
	return y <= view.height
end

function M.pick(view, x, y)
	for id, s in pairs(view.slots) do
		if not s.held and math.abs(x - s.x) <= s.size / 2 and y <= view.height then
			return id
		end
	end
end

local function slotToWorld(view, x, y, tan_half)
	local half_h = view.screen_height / 2
	local local_point = vmath.vector3(
		(x - view.screen_width / 2) / half_h * DEPTH * tan_half,
		(y - half_h) / half_h * DEPTH * tan_half,
		-DEPTH)
	return CAMERA_POSITION + vmath.rotate(view.rotation, local_point)
end

-- Draws a tray-camera object at screen point (x, y), `size` pixels across a box of diagonal `extent`.
function M.place(view, object, x, y, size, rotation, center, extent)
	local tan_half = math.tan(CAMERA_FOV / 2)
	local scale = size * 2 * DEPTH * tan_half / view.screen_height * SLOT_FILL / extent
	go.set_position(slotToWorld(view, x, y, tan_half) - vmath.rotate(rotation, center) * scale, object)
	go.set_rotation(rotation, object)
	go.set_scale(scale, object)
end

function M.sameRotation(a, b)
	return 1 - math.abs(a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w) < 1e-6
end

local function near(a, b, epsilon)
	return vmath.length_sqr(a - b) < epsilon * epsilon
end

function M.step(view, dt)
	if not view.awake then
		return
	end
	local moving = false
	local k = motion.blend(EASE_RATE, dt)
	for id, piece_view in pairs(view.pieces) do
		local slot = view.slots[id]
		local should_show = slot ~= nil
		if should_show ~= piece_view.shown then
			piece_view.shown = should_show
			msg.post(piece_view.mesh, piece_view.shown and "enable" or "disable")
			piece_view.screen = nil
		end
		if slot then
			local goal = vmath.vector3(slot.x, slot.y, math.min(slot.size, view.height) * (1 + 0.1 * piece_view.emphasis))
			local goal_rotation = piece_view.goal_rotation
			if piece_view.screen and near(piece_view.screen, goal, 0.05) and near(piece_view.fx, piece_view.goal_fx, 1e-3)
				and M.sameRotation(piece_view.rotation, goal_rotation) then
				piece_view.screen, piece_view.rotation, piece_view.fx = goal, goal_rotation, piece_view.goal_fx
			else
				moving = true
				piece_view.screen = piece_view.screen and vmath.lerp(k, piece_view.screen, goal) or goal
				piece_view.rotation = piece_view.rotation and vmath.slerp(k, piece_view.rotation, goal_rotation) or goal_rotation
				piece_view.fx = vmath.lerp(k, piece_view.fx, piece_view.goal_fx)
			end
			local at = piece_view.screen
			M.place(view, piece_view.go, at.x, at.y, at.z, piece_view.rotation, piece_view.center, view.extent)
			go.set(piece_view.mesh, "fx", piece_view.fx)
		end
	end
	view.awake = moving
end

function M.destroy(view)
	for _, piece_view in pairs(view.pieces) do
		go.delete(piece_view.go)
	end
end

return hot(..., M)

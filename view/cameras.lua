local hot = require "core.hot"
local M = {}

local passes = {}

-- A tile { n, i, j } narrows the lens to column i, row j (from the bottom left) of an n by n
-- grid over the frame, so a picture larger than the window can be drawn in parts (key art).
local function projection(fov, aspect, near, far, tile)
	if not tile then
		return vmath.matrix4_perspective(fov, aspect, near, far)
	end
	local top = near * math.tan(fov / 2)
	local right = top * aspect
	local w, h = 2 * right / tile.n, 2 * top / tile.n
	local left, bottom = -right + w * tile.i, -top + h * tile.j
	return vmath.matrix4_frustum(left, left + w, bottom, bottom + h, near, far)
end

local function lens(position, rotation, fov, aspect, near, far, tile)
	local view = vmath.inv(vmath.matrix4_compose(position, rotation, vmath.vector3(1, 1, 1)))
	local proj = projection(fov, aspect, near, far, tile)
	local frustum = proj * view
	return { view = view, proj = proj, frustum = frustum, inverse = vmath.inv(frustum), options = { frustum = frustum } }
end

function M.set(name, position, rotation, fov, aspect, near, far, tile)
	passes[name] = lens(position, rotation, fov, aspect, near, far, tile)
end

function M.shot(position, rotation, fov, aspect, near, far, x, y, w, h)
	local shot = lens(position, rotation, fov, aspect, near, far)
	shot.viewport = { x = x, y = y, w = w, h = h }
	return shot
end

function M.setShots(name, target, clear, shots)
	passes[name] = { target = target, clear = clear, shots = shots }
end

function M.setViewport(name, x, y, w, h)
	passes[name].viewport = { x = math.floor(x), y = math.floor(y), w = math.ceil(w), h = math.ceil(h) }
end

function M.clear(name)
	passes[name] = nil
end

function M.get(name)
	return passes[name]
end

function M.ray(name, x, y, w, h)
	local inverse = passes[name].inverse
	local nx, ny = 2 * x / w - 1, 2 * y / h - 1
	local near = inverse * vmath.vector4(nx, ny, -1, 1)
	local far = inverse * vmath.vector4(nx, ny, 1, 1)
	local a = vmath.vector3(near.x / near.w, near.y / near.w, near.z / near.w)
	local b = vmath.vector3(far.x / far.w, far.y / far.w, far.z / far.w)
	local dir = vmath.normalize(b - a)
	return { a.x, a.y, a.z }, { dir.x, dir.y, dir.z }
end

return hot(..., M)

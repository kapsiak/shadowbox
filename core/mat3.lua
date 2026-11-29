-- 3x3 matrices as 9 numbers, row-major.
local hot = require "core.hot"
local M = {}

M.identity = { 1, 0, 0, 0, 1, 0, 0, 0, 1 }

function M.mul(a, b)
	local r = {}
	for i = 0, 2 do
		for j = 1, 3 do
			r[i * 3 + j] = a[i * 3 + 1] * b[j] + a[i * 3 + 2] * b[3 + j] + a[i * 3 + 3] * b[6 + j]
		end
	end
	return r
end

function M.transpose(m)
	return { m[1], m[4], m[7], m[2], m[5], m[8], m[3], m[6], m[9] }
end

function M.rotation(axis, angle)
	local x, y, z = axis[1], axis[2], axis[3]
	local c, s = math.cos(angle), math.sin(angle)
	local t = 1 - c
	return {
		t * x * x + c, t * x * y - s * z, t * x * z + s * y,
		t * x * y + s * z, t * y * y + c, t * y * z - s * x,
		t * x * z - s * y, t * y * z + s * x, t * z * z + c,
	}
end

function M.apply(m, v)
	return { m[1] * v[1] + m[2] * v[2] + m[3] * v[3], m[4] * v[1] + m[5] * v[2] + m[6] * v[3],
		m[7] * v[1] + m[8] * v[2] + m[9] * v[3] }
end

return hot(..., M)

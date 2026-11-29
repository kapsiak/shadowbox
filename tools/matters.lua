package.path = "./?.lua;./tools/?.lua;" .. package.path

local level = require "core.level"
local source_data = require "core.source"
local solver = require "solver"

local M = {}

local function copy(t)
	local out = {}
	for k, v in pairs(t or {}) do
		out[k] = v
	end
	return out
end

function M.variants(def)
	local out, operators = {}, {}
	for _, operator in pairs(def.walls or {}) do
		operators[operator] = operator ~= "light" or nil
	end
	for operator in pairs(operators) do
		local v = copy(def)
		v.walls = copy(def.walls)
		for view, o in pairs(v.walls) do
			v.walls[view] = o == operator and "light" or o
		end
		out[#out + 1] = { name = operator .. " -> light", def = v }
	end
	local pieces, glass = copy(def.pieces), false
	for k, m in pairs(pieces) do
		if type(m) == "table" and m.glass then
			pieces[k], glass = "slate", true
		end
	end
	if glass then
		local v = copy(def)
		v.pieces = pieces
		out[#out + 1] = { name = "glass -> opaque", def = v }
	end
	table.sort(out, function(a, b) return a.name < b.name end)
	return out
end

function M.check(def, solutions, limit)
	local results, ok = {}, true
	for _, variant in ipairs(M.variants(def)) do
		local report = solver.analyse(assert(level.parse(variant.def)), { limit = limit })
		local looser = report.capped or report.solutions > solutions
		ok = ok and looser
		results[#results + 1] = { name = variant.name, solutions = report.solutions, capped = report.capped, looser = looser }
	end
	return ok, results
end

if arg and arg[0] and arg[0]:match("matters%.lua$") then
	local limit, all_ok = 200, true
	for _, path in ipairs(arg) do
		local f = assert(io.open(path, "r"))
		local def = assert(source_data.eval(f:read("*a"), path))
		f:close()
		local lvl = level.parse(def)
		if lvl then
			local report = solver.analyse(lvl, { limit = limit })
			local ok, results = M.check(def, report.solutions, limit)
			all_ok = all_ok and ok
			local parts = {}
			for i, r in ipairs(results) do
				parts[i] = ("%s %d%s"):format(r.name, r.solutions, r.capped and "+" or "")
			end
			print(("%-4s %-18s %3d   %s"):format(ok and "ok" or "FAIL", lvl.name:sub(1, 18), report.solutions,
				table.concat(parts, ", ")))
		end
	end
	os.exit(all_ok and 0 or 1)
end

return M

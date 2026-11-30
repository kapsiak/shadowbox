-- Saves alternate between two files, and the newest that loads wins, so a corrupt file costs at
-- most the latest save. In a browser each save is also written to localStorage, which is the
-- copy to trust there: files go to IndexedDB through an in-memory copy synced in the background,
-- and a failed restore at startup, a second tab or another Defold game on the same origin can
-- sync a stale copy over them. The folder name is fixed here rather than taken from the game's
-- title, so renaming the game keeps saves.
local hot = require "core.hot"
local M = {}

local APP_ID = "projection_game"
local SLOTS = { "save_a", "save_b" }
local WEB_KEY = APP_ID .. "_save"
-- sys.save's limit is 512 KB; warn well before it.
local WARN_BYTES = 256 * 1024

local seq, slot = 0, 1

local function seqOf(data)
	return data and tonumber(data.seq) or -1
end

local function readFile(name)
	local ok, data = pcall(function()
		return sys.load(sys.get_save_file(APP_ID, name))
	end)
	if ok and type(data) == "table" and next(data) then
		return data
	end
end

local function toHex(bytes)
	return (bytes:gsub(".", function(c) return ("%02x"):format(c:byte()) end))
end

local function fromHex(text)
	return (text:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end))
end

local function readWeb()
	local ok, data = pcall(function()
		local text = html5.run(("(function(){try{return localStorage.getItem(%q)||''}catch(e){return ''}})()"):format(WEB_KEY))
		return text ~= "" and sys.deserialize(zlib.inflate(fromHex(text)))
	end)
	if ok and type(data) == "table" and next(data) then
		return data
	end
end

local function writeWeb(data)
	local ok, result = pcall(function()
		local js = "(function(){try{localStorage.setItem(%q,%q);return 'ok'}catch(e){return ''}})()"
		return html5.run(js:format(WEB_KEY, toHex(zlib.deflate(sys.serialize(data)))))
	end)
	return ok and result == "ok"
end

local function writeFile(data)
	local ok, err = pcall(function()
		sys.save(sys.get_save_file(APP_ID, SLOTS[slot]), data)
	end)
	if not ok then
		print("could not save: " .. tostring(err))
	end
	return ok
end

function M.load()
	local newest
	for i, name in ipairs(SLOTS) do
		local data = readFile(name)
		if data and (not newest or seqOf(data) > seqOf(newest)) then
			newest, slot = data, i % #SLOTS + 1
		end
	end
	if html5 then
		html5.run("try{navigator.storage.persist()}catch(e){}")
		local web = readWeb()
		if web and seqOf(web) > seqOf(newest) then
			newest = web
		end
	end
	seq = math.max(seqOf(newest), 0)
	return newest
end

function M.save(data)
	data.seq = seq + 1
	if sys.get_engine_info().is_debug then
		local ok, bytes = pcall(sys.serialize, data)
		if ok and #bytes > WARN_BYTES then
			print(("save data is %d bytes, nearing the 512 KB limit"):format(#bytes))
		end
	end
	local saved_web = html5 and writeWeb(data)
	if not (writeFile(data) or saved_web) then
		return false
	end
	seq, slot = data.seq, slot % #SLOTS + 1
	return true
end

return hot(..., M)

-- Boots Path of Building (PoE2) headless inside Wraeforge.
-- Mirrors engine/pob2/src/HeadlessWrapper.lua, minus its interactive bits.
-- The Rust host sets these globals before running this file:
--   __af_src_dir, __af_runtime_lua_dir, __af_user_path,
--   __af_inflate, __af_deflate, __af_get_time
-- and makes the process working directory engine/pob2/src, because PoB loads
-- its modules and data with paths relative to that folder.

package.path = __af_src_dir .. "/?.lua;"
	.. __af_runtime_lua_dir .. "/?.lua;"
	.. __af_runtime_lua_dir .. "/?/init.lua;"
	.. package.path

-- PoB's launcher scripts start with a "#@ SimpleGraphic" line, which stock Lua
-- skips when loading a file. Our loader does the same (turning it into a comment
-- keeps line numbers in error messages right).
function loadfile(path, mode, env)
	local file, err = io.open(path, "rb")
	if not file then
		return nil, err
	end
	local text = file:read("*a")
	file:close()
	if text:sub(1, 1) == "#" then
		text = "--" .. text
	end
	return load(text, "@" .. path, mode, env)
end

function dofile(path)
	return assert(loadfile(path))()
end

-- SimpleGraphic API stubs that ship with PoB (no window, no drawing).
dofile("_SimpleGraphic.def.lua")

-- Replace the stubs the engine actually depends on with real implementations.
Inflate = __af_inflate
Deflate = __af_deflate
GetTime = __af_get_time
GetUserPath = function() return __af_user_path end

-- PoB lays out the passive tree's textured links from image sizes, and the stub reports every
-- image as 1x1. Read image headers without decoding pixels.
local ddsHeaders = {}
function treeSheetInfo(path)
	if not ddsHeaders[path] then ddsHeaders[path] = { __af_dds_info(path) } end
	return unpack(ddsHeaders[path])
end

local function imageSize(path)
	if path:match("%.dds%.zst$") then return treeSheetInfo(path) end
	local file = io.open(path, "rb")
	if not file then
		return 0, 0
	end
	local head = file:read(32) or ""
	file:close()
	local function byte(i)
		return head:byte(i) or 0
	end
	if head:sub(2, 4) == "PNG" then
		return byte(17) * 16777216 + byte(18) * 65536 + byte(19) * 256 + byte(20),
			byte(21) * 16777216 + byte(22) * 65536 + byte(23) * 256 + byte(24)
	elseif head:sub(1, 4) == "RIFF" and head:sub(9, 12) == "WEBP" then
		local chunk = head:sub(13, 16)
		if chunk == "VP8X" then
			return 1 + byte(25) + byte(26) * 256 + byte(27) * 65536, 1 + byte(28) + byte(29) * 256 + byte(30) * 65536
		elseif chunk == "VP8L" then
			local bits = byte(22) + byte(23) * 256 + byte(24) * 65536 + byte(25) * 16777216
			return bit.band(bits, 0x3FFF) + 1, bit.band(bit.rshift(bits, 14), 0x3FFF) + 1
		elseif chunk == "VP8 " then
			return bit.band(byte(27) + byte(28) * 256, 0x3FFF), bit.band(byte(29) + byte(30) * 256, 0x3FFF)
		end
	end
	return 0, 0
end

local imageHandle = getmetatable(NewImageHandle())
function imageHandle:Load(fileName)
	self.valid = true
	self.width, self.height = imageSize(fileName)
end
function imageHandle:ImageSize()
	return self.width or 1, self.height or 1
end

-- Command-line arguments, as the standalone luajit sets them. PoB reads arg[1]
-- as a build link to download at startup; we never pass one.
arg = { }

function GetVirtualScreenSize()
	return 1920, 1080
end

__callbackTable__ = { }

function runCallback(name, ...)
	if __callbackTable__[name] then
		return __callbackTable__[name](...)
	elseif __mainObject__ and __mainObject__[name] then
		return __mainObject__[name](__mainObject__, ...)
	end
end

-- PoB's HTTP client is a native module; the engine does not need it.
local baseRequire = require
function require(name)
	if name == "lcurl.safe" then
		return
	end
	return baseRequire(name)
end

dofile("Launch.lua")

-- Use the precomputed mod cache (fast startup), as the desktop app does.
__mainObject__.continuousIntegrationMode = nil

runCallback("OnInit")
runCallback("OnFrame") -- at least one frame is needed for everything to initialise

if __mainObject__.promptMsg then
	error("Path of Building failed to start: " .. tostring(__mainObject__.promptMsg))
end

build = __mainObject__.main.modes["BUILD"]

function newBuild(name)
	if GlobalCache and GlobalCache.cachedData then
		wipeGlobalCache()
	end
	__mainObject__.main:SetMode("BUILD", false, name or "New build")
	runCallback("OnFrame")
	build = __mainObject__.main.modes["BUILD"]
end

function loadBuildFromXML(xmlText, name)
	if GlobalCache and GlobalCache.cachedData then
		wipeGlobalCache()
	end
	__mainObject__.main:SetMode("BUILD", false, name or "", xmlText)
	runCallback("OnFrame")
	build = __mainObject__.main.modes["BUILD"]
end

-- Hammerspoon configuration entry point

hs.window.animationDuration = 0
require("hs.ipc")  -- enable `hs` CLI

--------------------------------------------------------------------------------
-- Automatic configuration reload
-- Resolve symlinks so pathwatcher observes the real directory
--------------------------------------------------------------------------------

local configDir = hs.configdir

-- Resolve the real path when configdir is a symlink
local realConfigDir = hs.execute("readlink -f " .. configDir):gsub("\n", "")
if realConfigDir == "" then
	realConfigDir = configDir
end

-- Keep a global reference so Lua GC cannot collect the watcher
configWatcher = hs.pathwatcher.new(realConfigDir, function(files)
	for _, file in pairs(files) do
		if file:sub(-4) == ".lua" then
			hs.reload()
			break
		end
	end
end)
configWatcher:start()

local previousShutdown = hs.shutdownCallback
local function shutdownConfigWatcher()
	if configWatcher then
		pcall(configWatcher.stop, configWatcher)
		configWatcher = nil
	end
	if hs.shutdownCallback == shutdownConfigWatcher then
		hs.shutdownCallback = previousShutdown
	end
	if previousShutdown then previousShutdown() end
end
hs.shutdownCallback = shutdownConfigWatcher

--------------------------------------------------------------------------------
-- Load modules
--------------------------------------------------------------------------------

require("window").init()
require("watchers").init()
require("utils").init()
require("cheatsheet").init()
require("app_shortcuts").init()
require("orca_bots").init()
require("orca_keys").init()
require("lark").init()
require("keyboard_cleaner").init()
require("quota_menubar").init()

--------------------------------------------------------------------------------
-- Spoon management
--------------------------------------------------------------------------------

if hs.loadSpoon then
	pcall(hs.loadSpoon, "SpoonInstall")
end
local spoonInstall = spoon and spoon.SpoonInstall
if spoonInstall then
	spoonInstall.repos.default = {
		url = "https://github.com/Hammerspoon/Spoons",
		desc = "Main Hammerspoon Spoon repository",
	}

	-- Declare Spoons to install and use
	local function setupSpoons()
		spoonInstall:andUse("EmmyLua", { install = true })
		spoonInstall:andUse("MenubarFlag", { install = true })
	end

	-- Install asynchronously to avoid blocking startup
	setupSpoons()
elseif hs.printf then
	hs.printf("SpoonInstall unavailable; skipping Spoon installation")
end

--------------------------------------------------------------------------------

hs.alert.show("Hammerspoon loaded")

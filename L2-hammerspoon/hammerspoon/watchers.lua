-- System event watchers

local M = {}

-- Screen layout events
local function setupScreenWatcher()
	local watcher = hs.screen.watcher.new(function()
		local screens = hs.screen.allScreens()
		local count = #screens

		if count == 1 then
			hs.notify.show("Displays", "", "Single display")
		elseif count >= 2 then
			hs.notify.show("Displays", "", count .. " displays connected")
		end
	end)
	watcher:start()
	return watcher
end

-- Battery monitoring
local function setupBatteryWatcher()
	local watcher = hs.battery.watcher.new(function()
		local percent = hs.battery.percentage()
		local isCharging = hs.battery.isCharging()

		if not isCharging and percent and percent <= 20 then
			hs.notify.show("Low battery", "", percent .. "% remaining")
		end
	end)
	watcher:start()
	return watcher
end

-- Run profile sync scripts asynchronously and notify on completion
local envSyncDir = os.getenv("HAMMERSPOON_SYNC_DIR")
if envSyncDir then
	envSyncDir = envSyncDir:gsub("^%s+", ""):gsub("%s+$", "")
end
local syncConfigDir = (envSyncDir and envSyncDir ~= "") and envSyncDir
	or ((hs.configdir or "") .. "/sync")
syncConfigDir = syncConfigDir:gsub("/+$", "")
if syncConfigDir == "" then syncConfigDir = "/" end
local syncTimeout = 60
local activeTasks = {}

local function clearTaskCallback(task)
	if task and task.setCallback then pcall(task.setCallback, task, nil) end
end

local function releaseFailedTask(task)
	if not task then return end
	clearTaskCallback(task)
	-- hs.task keeps a Lua selfRef until terminationHandler or __gc runs.
	-- A task that failed to launch never gets terminationHandler, so force
	-- its finalizer once instead of leaking it for the lifetime of this state.
	if type(task) == "userdata" and debug and debug.getmetatable and debug.setmetatable then
		local ok, mt = pcall(debug.getmetatable, task)
		local gc = ok and type(mt) == "table" and mt.__gc
		if type(gc) == "function" and pcall(debug.setmetatable, task, nil) then
			pcall(gc, task)
		end
	end
end

local function isExecutableFile(path)
	if type(path) ~= "string" or path == "" then return false end
	if not hs.fs or not hs.fs.attributes then return true end
	local mode = hs.fs.attributes(path, "mode")
	if mode ~= "file" then return false end
	local ok, permissions = pcall(hs.fs.attributes, path, "permissions")
	if ok and type(permissions) == "string" and #permissions == 9 and permissions:match("^[rwx%-]+$") then
		return permissions:find("x", 1, true) ~= nil
	end
	return true
end

local function stopTimer(timer)
	if timer then pcall(timer.stop, timer) end
end

local function releaseTask(scriptName, entry, terminate)
	if not entry then return end
	if entry.timer then
		stopTimer(entry.timer)
		entry.timer = nil
	end
	local task = entry.task
	entry.task = nil
	clearTaskCallback(task)
	if terminate and task then pcall(task.terminate, task) end
	if activeTasks[scriptName] == entry then activeTasks[scriptName] = nil end
end

local function runSyncScript(scriptName, successTitle, successMsg)
	local scriptPath = syncConfigDir == "/" and ("/" .. scriptName) or (syncConfigDir .. "/" .. scriptName)
	local running = activeTasks[scriptName]
	if running then
		-- Coalesce saves while sync is running into exactly one follow-up run
		-- after the current task settles; keep the latest notification text.
		running.pending = { title = successTitle, msg = successMsg }
		hs.printf("%s is still running, queue one follow-up", scriptName)
		return
	end
	if not isExecutableFile(scriptPath) then
		hs.notify.show(successTitle .. " failed", "Cannot start script: " .. scriptPath, "")
		return
	end
	local token = {}
	local entry = { token = token }
	local task = hs.task.new(scriptPath, function(exitCode, stdout, stderr)
		local current = activeTasks[scriptName]
		if not current or current.token ~= token then return end
		local pending = current.pending
		releaseTask(scriptName, current, false)
		if exitCode == 0 then
			hs.notify.show(successTitle, successMsg, "")
		else
			local errMsg = (stderr ~= "" and stderr) or stdout or ""
			hs.printf("%s failed (%d): %s", scriptName, exitCode, errMsg)
			hs.notify.show(successTitle .. " failed", errMsg:sub(1, 200), "")
		end
		if pending then runSyncScript(scriptName, pending.title, pending.msg) end
	end)
	if not task then
		hs.notify.show(successTitle .. " failed", "Cannot start script: " .. scriptPath, "")
		return
	end
	entry.task = task
	activeTasks[scriptName] = entry
	if not task:start() then
		activeTasks[scriptName] = nil
		entry.task = nil
		releaseFailedTask(task)
		hs.notify.show(successTitle .. " failed", "Cannot start script: " .. scriptPath, "")
		return
	end
	if activeTasks[scriptName] ~= entry then return end
	entry.timer = hs.timer.doAfter(syncTimeout, function()
		local current = activeTasks[scriptName]
		if not current or current.token ~= token then return end
		current.timer = nil
		local runningTask = current.task
		local function onTerminated(exitCode)
			local settled = activeTasks[scriptName]
			if not settled or settled.token ~= token then return end
			local pending = settled.pending
			releaseTask(scriptName, settled, false)
			hs.printf("%s timed out after %ds (exit %s)", scriptName, syncTimeout, tostring(exitCode))
			if pending then runSyncScript(scriptName, pending.title, pending.msg) end
		end
		hs.printf("%s timed out after %ds, waiting for process exit", scriptName, syncTimeout)
		if runningTask and runningTask.setCallback
			and pcall(runningTask.setCallback, runningTask, onTerminated) then
			pcall(runningTask.terminate, runningTask)
		else
			-- Without callback replacement we cannot confirm process exit;
			-- terminate and drop the queued run instead of overlapping it.
			releaseTask(scriptName, current, true)
			hs.printf("%s cannot observe exit, dropped queued run", scriptName)
		end
	end)
end

-- Profile configuration sync
local function setupSyncWatcher()
	local watcher = hs.pathwatcher.new(syncConfigDir, function(files)
		local shouldSync = false
		for _, file in ipairs(files) do
			-- Trigger sync only for non-script file changes
			if not file:match("sync%.sh$") and not file:match("%.DS_Store$") then
				shouldSync = true
				break
			end
		end

		if shouldSync then
			hs.printf("Profile configuration changed, syncing...")
			runSyncScript("sync.sh", "Profile Sync", "Configuration synced")
		end
	end)
	watcher:start()
	return watcher
end

-- Bind profile sync URL events
local function setupSyncURLEvents()
	hs.urlevent.bind("profile-sync", function()
		hs.printf("Manual profile sync triggered...")
		runSyncScript("sync.sh", "Profile Sync", "Manual sync complete")
	end)

	hs.urlevent.bind("profile-pull", function()
		hs.printf("Manual profile pull triggered...")
		runSyncScript("pull.sh", "Profile Pull", "Configuration pulled")
	end)
end

-- Keep watcher references alive against GC
M.watchers = {}
M.events = { "profile-sync", "profile-pull" }
local previousShutdown
local shutdown
local initialized = false

function M.stop()
	for _, watcher in pairs(M.watchers) do
		if watcher and watcher.stop then pcall(watcher.stop, watcher) end
	end
	M.watchers = {}
	for scriptName, entry in pairs(activeTasks) do
		releaseTask(scriptName, entry, true)
	end
	if hs.urlevent and hs.urlevent.bind then
		for _, eventName in ipairs(M.events) do hs.urlevent.bind(eventName, nil) end
	end
	if shutdown and hs.shutdownCallback == shutdown then
		hs.shutdownCallback = previousShutdown
	end
	initialized = false
end

function M.init()
	if initialized then return end
	initialized = true
	M.watchers.screen = setupScreenWatcher()
	M.watchers.battery = setupBatteryWatcher()
	M.watchers.sync = setupSyncWatcher()
	setupSyncURLEvents()
	if not shutdown then
		previousShutdown = hs.shutdownCallback
		shutdown = function()
			M.stop()
			if previousShutdown then previousShutdown() end
		end
	end
	if hs.shutdownCallback ~= shutdown then hs.shutdownCallback = shutdown end
end

return M

-- Run from the L2-hammerspoon directory: lua tests/test_task_lifecycle.lua
local passed = 0

local function test(name, fn)
	local ok, err = pcall(fn)
	if not ok then
		io.stderr:write("FAIL: " .. name .. "\n  " .. tostring(err) .. "\n")
		os.exit(1)
	end
	passed = passed + 1
	print("PASS " .. name)
end

local function makeTaskMock(paths, options)
	options = options or {}
	local mock = { handles = {}, created = 0 }
	mock.new = function(path, callback, args)
		assert(not paths or paths[path], "unexpected task path: " .. tostring(path))
		mock.created = mock.created + 1
		local handle
		local function assertNoSelfCapture()
			-- Must run after hs.task.new returned and the caller assigned its
			-- local; checking inside new() cannot see the later assignment.
			local current = handle and handle.callback
			if not current then return end
			for i = 1, math.huge do
				local name, value = debug.getupvalue(current, i)
				if not name then break end
				assert(value ~= handle,
					"task callback captured its own userdata via upvalue " .. tostring(name))
			end
		end
		handle = { path = path, args = args, callback = callback, cleared = false,
			clearCalls = 0, started = false, terminated = false, running = false }
		handle.start = function(self)
			assertNoSelfCapture()
			self.started = true
			if options.startFails and options.startFails(self) then return false end
			self.running = true
			return true
		end
		handle.terminate = function(self)
			assertNoSelfCapture()
			self.terminated = true
			return self
		end
		handle.setCallback = function(self, fn)
			if fn == nil then
				self.clearCalls = self.clearCalls + 1
				self.cleared, self.callback = true, nil
			else
				self.callback = fn
			end
			assertNoSelfCapture()
			return self
		end
		handle.finish = function(self, code)
			self.running = false
			assertNoSelfCapture()
			local callback = self.callback
			assert(callback, "finished task callback was already cleared")
			return callback(code or 0, "", "")
		end
		mock.handles[#mock.handles + 1] = handle
		return handle
	end
	return mock
end

local function makeTimerMock()
	local timers = { all = {} }
	timers.doAfter = function(seconds, callback)
		local timer = { seconds = seconds, callback = callback, stopped = false }
		function timer:stop() self.stopped = true end
		timers.all[#timers.all + 1] = timer
		return timer
	end
	timers.fire = function(timer)
		timer.stopped = true
		timer.callback()
	end
	timers.activeCount = function()
		local count = 0
		for _, timer in ipairs(timers.all) do
			if not timer.stopped then count = count + 1 end
		end
		return count
	end
	return timers
end

local function loadModule(path, env)
	package.loaded[path] = nil
	env._G = env
	return assert(loadfile("hammerspoon/" .. path .. ".lua", "t", env))()
end

local function makeFs(executable)
	return {
		attributes = function(path, attribute)
			if executable == false then return nil end
			if attribute == "permissions" then return "rwxr-xr-x" end
			return "file"
		end,
	}
end

test("watchers queues one follow-up save, notifies each run, and handles timeout/reload/missing path", function()
	local taskMock = makeTaskMock()
	local timerMock = makeTimerMock()
	local watchers, bindings, notifications = {}, {}, {}
	local watcherCount = 0
	local previousShutdownCalls = 0
	local missingScript = false
	local hs = {
		configdir = "/fixture/settings",
		screen = { watcher = { new = function(callback)
			watcherCount = watcherCount + 1
			local watcher = { callback = callback, start = function(self) self.started = true end,
				stop = function(self) self.stopped = true end }
			watchers.screen = watcher
			return watcher
		end } },
		battery = {
			watcher = { new = function(callback)
				watcherCount = watcherCount + 1
				local watcher = { callback = callback, start = function(self) self.started = true end,
					stop = function(self) self.stopped = true end }
				watchers.battery = watcher
				return watcher
			end },
			percentage = function() return 80 end,
			isCharging = function() return true end,
		},
		pathwatcher = { new = function(path, callback)
			watcherCount = watcherCount + 1
			local watcher = { path = path, callback = callback, start = function(self) self.started = true end,
				stop = function(self) self.stopped = true end }
			watchers.sync = watcher
			return watcher
		end },
		fs = { attributes = function(path, attribute)
			if missingScript then return nil end
			if attribute == "permissions" then return "rwxr-xr-x" end
			return "file"
		end },
		task = taskMock,
		timer = timerMock,
		notify = { show = function(title, message) notifications[#notifications + 1] = { title, message } end },
		printf = function() end,
		urlevent = {
			bind = function(name, callback) bindings[name] = callback end,
		},
		shutdownCallback = function() previousShutdownCalls = previousShutdownCalls + 1 end,
	}
	local mockOs = setmetatable({
		getenv = function(name)
			if name == "HAMMERSPOON_SYNC_DIR" then return nil end
			return os.getenv(name)
		end,
	}, { __index = os })
	local module = loadModule("watchers", setmetatable({ hs = hs, os = mockOs }, { __index = _G }))
	module.init()
	module.init()
	assert(watcherCount == 3, "double init must not duplicate watchers")
	assert(watchers.screen.started and watchers.battery.started and watchers.sync.started)
	assert(type(bindings["profile-sync"]) == "function" and type(bindings["profile-pull"]) == "function")

	watchers.sync.callback({ "/tmp/profile.conf" })
	assert(taskMock.created == 1 and #taskMock.handles == 1)
	local first = taskMock.handles[1]
	assert(first.started and first.path == "/fixture/settings/sync/sync.sh")
	assert(first.args == nil)
	assert(timerMock.activeCount() == 1)

	-- Saves while sync is running coalesce into one follow-up, not dropped.
	watchers.sync.callback({ "/tmp/profile.conf" })
	bindings["profile-sync"]()
	watchers.sync.callback({ "/tmp/profile.conf" })
	assert(taskMock.created == 1, "must not stack concurrent sync processes")
	assert(timerMock.activeCount() == 1)

	first:finish(0)
	assert(first.cleared and first.clearCalls == 1 and not first.running)
	assert(timerMock.activeCount() == 1, "queued follow-up owns a fresh timeout timer")
	assert(taskMock.created == 2)
	assert(#notifications == 1 and notifications[1][1] == "Profile Sync")
	local second = taskMock.handles[2]
	assert(second.started and second.path == "/fixture/settings/sync/sync.sh" and second.args == nil)
	second:finish(0)
	assert(second.cleared and second.clearCalls == 1)
	assert(timerMock.activeCount() == 0)
	assert(#notifications == 2 and notifications[2][1] == "Profile Sync", "each run reports success")
	assert(taskMock.created == 2, "coalesced follow-up runs once")

	-- Missing script path is rejected before creating native hs.task.
	missingScript = true
	bindings["profile-pull"]()
	assert(taskMock.created == 2, "missing executable must not create hs.task")
	assert(#notifications == 3 and notifications[3][1] == "Profile Pull failed")
	assert(notifications[3][2]:find("/fixture/settings/sync/pull.sh", 1, true))
	missingScript = false

	-- Timeout sends SIGTERM but a TERM-ignoring process can still be running:
	-- the queued save must wait for confirmed exit before starting.
	bindings["profile-pull"]()
	assert(taskMock.created == 3)
	local third = taskMock.handles[3]
	assert(third.started and third.path == "/fixture/settings/sync/pull.sh" and timerMock.activeCount() == 1)
	bindings["profile-pull"]()
	assert(taskMock.created == 3, "duplicate pull while running is queued")
	local notificationsBeforeTimeout = #notifications
	local timeoutTimer = timerMock.all[#timerMock.all]
	timerMock.fire(timeoutTimer)
	assert(third.terminated and third.running and not third.cleared)
	assert(taskMock.created == 3, "queued save must not start while old process is alive")
	assert(timerMock.activeCount() == 0)
	assert(#notifications == notificationsBeforeTimeout, "timed-out run must not report success")
	third:finish(143)
	assert(third.cleared and third.clearCalls == 1 and not third.running)
	assert(taskMock.created == 4, "queued save starts only after old task exits")
	assert(#notifications == notificationsBeforeTimeout, "no success before follow-up finishes")
	local fourth = taskMock.handles[4]
	assert(fourth.started and fourth.path == "/fixture/settings/sync/pull.sh" and timerMock.activeCount() == 1)
	fourth:finish(0)
	assert(fourth.cleared and timerMock.activeCount() == 0)
	assert(#notifications == notificationsBeforeTimeout + 1
		and notifications[#notifications][1] == "Profile Pull")

	-- Reload cleanup terminates active task and stops/unbinds all watchers.
	watchers.sync.callback({ "/tmp/profile.conf" })
	assert(taskMock.created == 5)
	local fifth = taskMock.handles[5]
	assert(fifth.started and fifth.path == "/fixture/settings/sync/sync.sh")
	hs.shutdownCallback()
	assert(previousShutdownCalls == 1)
	assert(fifth.terminated and fifth.cleared and fifth.clearCalls == 1)
	assert(timerMock.activeCount() == 0)
	assert(watchers.screen.stopped and watchers.battery.stopped and watchers.sync.stopped)
	assert(bindings["profile-sync"] == nil and bindings["profile-pull"] == nil)

	-- Re-init after reload mounts exactly one new watcher set.
	module.init()
	assert(watcherCount == 6)
	watchers.sync.callback({ "/tmp/profile.conf" })
	assert(taskMock.created == 6)
	assert(taskMock.handles[6].path == "/fixture/settings/sync/sync.sh")
	taskMock.handles[6]:finish(0)
	assert(timerMock.activeCount() == 0)
	hs.shutdownCallback()
	assert(previousShutdownCalls == 2)
end)

local function syncPathForEnv(envValue)
	local tasks, bindings = {}, {}
	local function noopWatcher()
		return { start = function() end, stop = function() end }
	end
	local hs = {
		configdir = "/fixture/settings",
		screen = { watcher = { new = noopWatcher } },
		battery = {
			watcher = { new = noopWatcher },
			percentage = function() return 100 end,
			isCharging = function() return true end,
		},
		pathwatcher = { new = function(path, callback)
			return { path = path, callback = callback, start = function() end, stop = function() end }
		end },
		fs = { attributes = function(_, attribute)
			if attribute == "permissions" then return "rwxr-xr-x" end
			return "file"
		end },
		task = { new = function(path, callback, args)
			local handle = {
				path = path,
				args = args,
				started = false,
				terminated = false,
				cleared = false,
				start = function(self) self.started = true; return true end,
				terminate = function(self) self.terminated = true end,
				setCallback = function(self, fn) if fn == nil then self.cleared = true end end,
			}
			tasks[#tasks + 1] = handle
			return handle
		end },
		timer = { doAfter = function() return { stop = function() end } end },
		notify = { show = function() end },
		printf = function() end,
		urlevent = { bind = function(name, callback) bindings[name] = callback end },
		shutdownCallback = function() end,
	}
	local mockOs = setmetatable({
		getenv = function(name)
			if name == "HAMMERSPOON_SYNC_DIR" then return envValue end
			return os.getenv(name)
		end,
	}, { __index = os })
	local sandbox = setmetatable({ hs = hs, os = mockOs }, { __index = _G })
	local module = loadModule("watchers", sandbox)
	module.init()
	bindings["profile-sync"]()
	assert(#tasks == 1 and tasks[1].started, "expected one started sync task")
	local scriptPath = tasks[1].path
	module.stop()
	return scriptPath
end

test("watchers honors custom HAMMERSPOON_SYNC_DIR and empty values fall back to default", function()
	assert(syncPathForEnv("/fixture/custom") == "/fixture/custom/sync.sh")
	assert(syncPathForEnv("/fixture/custom/") == "/fixture/custom/sync.sh")
	assert(syncPathForEnv("  /fixture/trimmed  ") == "/fixture/trimmed/sync.sh")
	assert(syncPathForEnv("") == "/fixture/settings/sync/sync.sh")
	assert(syncPathForEnv("   ") == "/fixture/settings/sync/sync.sh")
end)

local function makeKeyboardFixture()
	local fixture = {
		settings = {},
		mouselessRunning = false,
		opens = 0,
		openAttempts = 0,
		openMode = "ok",
		kills = 0,
		deletedCanvases = 0,
		stoppedTaps = 0,
		baseShutdowns = 0,
		alerts = {},
		bindings = {},
		taps = {},
	}
	local taskMock = makeTaskMock({ ["/Library/Application Support/org.pqrs/Karabiner-Elements/bin/karabiner_cli"] = true })
	fixture.taskMock = taskMock
	fixture.hs = {
		fs = makeFs(true),
		task = taskMock,
		settings = {
			get = function(key) return fixture.settings[key] end,
			set = function(key, value)
				if value == nil then fixture.settings[key] = nil else fixture.settings[key] = value end
			end,
			clear = function(key)
				fixture.settings[key] = nil
				return true
			end,
		},
		alert = { show = function(message) fixture.alerts[#fixture.alerts + 1] = message end },
		application = {
			applicationsForBundleID = function(id)
				assert(id == "net.sonuscape.mouseless")
				if not fixture.mouselessRunning then return {} end
				return { { kill = function()
					fixture.mouselessRunning = false
					fixture.kills = fixture.kills + 1
				end } }
			end,
			open = function(id)
				assert(id == "net.sonuscape.mouseless")
				fixture.openAttempts = fixture.openAttempts + 1
				if fixture.openMode == "error" then error("simulated Mouseless open failure") end
				if fixture.openMode == "nil" then return nil end
				if fixture.openMode == "false" then return false end
				fixture.mouselessRunning = true
				fixture.opens = fixture.opens + 1
				return { bundleID = function() return id end }
			end,
		},
		screen = { mainScreen = function()
			return { frame = function() return { x = 0, y = 0, w = 1200, h = 800 } end }
		end },
		canvas = {
			new = function()
				local canvas = {}
				function canvas:delete() fixture.deletedCanvases = fixture.deletedCanvases + 1 end
				function canvas:level() end
				function canvas:behavior() end
				function canvas:show() end
				return canvas
			end,
			windowLevels = { overlay = 1 },
			windowBehaviors = { canJoinAllSpaces = 1 },
		},
		eventtap = {
			event = { types = { keyDown = 1, keyUp = 2, flagsChanged = 3, systemDefined = 4 } },
			new = function(_, callback)
				local tap = { started = false, stopped = false, callback = callback }
				function tap:start() self.started = true end
				function tap:stop() self.stopped = true; fixture.stoppedTaps = fixture.stoppedTaps + 1 end
				fixture.taps[#fixture.taps + 1] = tap
				fixture.tap = tap
				return tap
			end,
		},
		sound = { getByName = function() return nil end },
		urlevent = { bind = function(name, callback) fixture.bindings[name] = callback end },
		shutdownCallback = function() fixture.baseShutdowns = fixture.baseShutdowns + 1 end,
	}
	function fixture.press(code)
		local tap = fixture.tap
		assert(tap and tap.callback, "no active eventtap")
		tap.callback({
			getType = function() return fixture.hs.eventtap.event.types.keyDown end,
			getKeyCode = function() return code end,
		})
	end
	function fixture.unlockKeys()
		fixture.press(53)
		fixture.press(49)
		fixture.press(36)
	end
	function fixture.reload()
		if fixture.module then fixture.hs.shutdownCallback() end
		package.loaded["keyboard_cleaner"] = nil
		_G.hs = fixture.hs
		fixture.module = assert(dofile("hammerspoon/keyboard_cleaner.lua"))
		fixture.module.init()
		assert(type(fixture.bindings["clean-keyboard"]) == "function")
		return fixture.module
	end
	return fixture
end

test("keyboard cleaner restores Default and Mouseless across reload after Clean", function()
	local f = makeKeyboardFixture()
	f.mouselessRunning = true
	f.reload()
	local base = f.taskMock.created
	f.bindings["clean-keyboard"]()
	assert(f.taskMock.created == base + 1)
	local clean = f.taskMock.handles[base + 1]
	assert(clean.args[1] == "--select-profile" and clean.args[2] == "Clean" and clean.started)
	assert(f.kills == 1 and not f.mouselessRunning and f.tap and f.tap.started)
	assert(f.settings.keyboardCleanerRecovery
		and f.settings.keyboardCleanerRecovery.restoreDefault == true
		and f.settings.keyboardCleanerRecovery.reopenMouseless == true)

	-- Clean finishes, then config reloads while Karabiner is still Clean.
	clean:finish(0)
	assert(clean.cleared and clean.clearCalls == 1)
	f.reload()
	assert(f.tap.stopped, "old eventtap stopped on reload")
	assert(f.taskMock.created == base + 2, "reload must start Default restore")
	local restore = f.taskMock.handles[base + 2]
	assert(restore.started and restore.args[1] == "--select-profile" and restore.args[2] == "Default")
	assert(not f.mouselessRunning and f.opens == 0)
	assert(f.settings.keyboardCleanerRecovery, "recovery marker stays until Default succeeds")
	restore:finish(0)
	assert(restore.cleared and restore.clearCalls == 1)
	assert(f.mouselessRunning and f.opens == 1, "Mouseless reopened after Default completed")
	assert(f.settings.keyboardCleanerRecovery == nil, "successful restore clears marker")
end)

test("keyboard cleaner resumes pending unlock recovery across reload and retries failure", function()
	local f = makeKeyboardFixture()
	f.mouselessRunning = true
	f.reload()
	f.bindings["clean-keyboard"]()
	local clean = f.taskMock.handles[#f.taskMock.handles]
	clean:finish(0)
	f.unlockKeys()
	assert(f.tap.stopped and f.tap == f.taps[#f.taps])
	local pending = f.taskMock.handles[#f.taskMock.handles]
	assert(pending.started and pending.args[2] == "Default")
	assert(f.settings.keyboardCleanerRecovery
		and f.settings.keyboardCleanerRecovery.reopenMouseless == true)

	-- Reload before Default finishes: old restore task is terminated, marker survives.
	f.reload()
	assert(pending.terminated and pending.cleared and pending.clearCalls == 1)
	local retried = f.taskMock.handles[#f.taskMock.handles]
	assert(retried ~= pending and retried.started and retried.args[2] == "Default")
	assert(f.settings.keyboardCleanerRecovery, "pending recovery marker must survive reload")
	assert(not f.mouselessRunning and f.opens == 0)

	-- A failed Default attempt keeps the marker for the next reload.
	retried:finish(1)
	assert(retried.cleared and retried.clearCalls == 1)
	assert(f.settings.keyboardCleanerRecovery, "failed restore must retain marker")
	assert(not f.mouselessRunning and f.opens == 0)

	f.reload()
	local final = f.taskMock.handles[#f.taskMock.handles]
	assert(final ~= retried and final.started and final.args[2] == "Default")
	final:finish(0)
	assert(final.cleared and final.clearCalls == 1)
	assert(f.mouselessRunning and f.opens == 1, "Mouseless reopened after retried Default succeeds")
	assert(f.settings.keyboardCleanerRecovery == nil)
end)

test("keyboard cleaner keeps recovery marker when reopening Mouseless fails", function()
	local f = makeKeyboardFixture()
	f.mouselessRunning = true
	f.reload()
	f.bindings["clean-keyboard"]()
	local clean = f.taskMock.handles[#f.taskMock.handles]
	clean:finish(0)
	f.openMode = "error"
	f.reload()
	local firstRestore = f.taskMock.handles[#f.taskMock.handles]
	assert(firstRestore.started and firstRestore.args[2] == "Default")
	firstRestore:finish(0)
	assert(firstRestore.cleared and firstRestore.clearCalls == 1)
	assert(f.openAttempts == 1 and f.opens == 0 and not f.mouselessRunning)
	assert(f.settings.keyboardCleanerRecovery, "open exception must retain recovery marker")

	-- A nil/false launch result is also a failure, so keep retrying on reload.
	f.openMode = "nil"
	f.reload()
	local secondRestore = f.taskMock.handles[#f.taskMock.handles]
	assert(secondRestore ~= firstRestore and secondRestore.started and secondRestore.args[2] == "Default")
	secondRestore:finish(0)
	assert(f.openAttempts == 2 and f.opens == 0 and not f.mouselessRunning)
	assert(f.settings.keyboardCleanerRecovery, "failed Mouseless launch must retain recovery marker")

	f.openMode = "false"
	f.openAttempts = 0
	-- Cover an explicit false return before allowing a successful launch.
	f.reload()
	local thirdRestore = f.taskMock.handles[#f.taskMock.handles]
	thirdRestore:finish(0)
	assert(f.openAttempts == 1 and f.opens == 0 and not f.mouselessRunning)
	assert(f.settings.keyboardCleanerRecovery)
	f.openMode = "ok"
	f.reload()
	local finalRestore = f.taskMock.handles[#f.taskMock.handles]
	finalRestore:finish(0)
	assert(f.openAttempts == 2 and f.opens == 1 and f.mouselessRunning)
	assert(f.settings.keyboardCleanerRecovery == nil, "successful Mouseless reopen clears marker")
end)

test("keyboard cleaner keeps recovery marker when unlock reopening Mouseless fails", function()
	local f = makeKeyboardFixture()
	f.mouselessRunning = true
	f.reload()
	f.bindings["clean-keyboard"]()
	f.taskMock.handles[#f.taskMock.handles]:finish(0)
	f.openMode = "error"
	f.unlockKeys()
	local pending = f.taskMock.handles[#f.taskMock.handles]
	assert(pending.started and pending.args[2] == "Default")
	pending:finish(0)
	assert(pending.cleared and pending.clearCalls == 1)
	assert(f.openAttempts == 1 and f.opens == 0 and not f.mouselessRunning)
	assert(f.settings.keyboardCleanerRecovery, "unlock open failure must retain marker for reload")

	f.openMode = "ok"
	f.reload()
	local retried = f.taskMock.handles[#f.taskMock.handles]
	assert(retried ~= pending and retried.started and retried.args[2] == "Default")
	retried:finish(0)
	assert(f.opens == 1 and f.mouselessRunning)
	assert(f.settings.keyboardCleanerRecovery == nil)
end)

test("keyboard cleaner rejects missing karabiner_cli before creating hs.task", function()
	local f = makeKeyboardFixture()
	f.hs.fs = makeFs(false)
	f.reload()
	local before = f.taskMock.created
	f.bindings["clean-keyboard"]()
	assert(f.taskMock.created == before, "missing CLI path must not create hs.task")
	assert(#f.alerts > 0 and f.settings.keyboardCleanerRecovery ~= nil,
		"lock keeps recovery intent and reports launch failure")
end)

test("orca_bots init is idempotent and shutdown releases hotkeys, watchers without pending timers", function()
	local watchers, hotkeys, maccyWatchers = {}, {}, {}
	local shutdowns = 0
	local maccy = {}
	function maccy:bundleID() return "org.p0deje.Maccy" end
	function maccy:pid() return 200 end
	function maccy:allWindows() return {} end
	function maccy:newWatcher(callback)
		local watcher = { callback = callback, started = false, stopped = false }
		function watcher:start() self.started = true end
		function watcher:stop() self.stopped = true end
		maccyWatchers[#maccyWatchers + 1] = watcher
		return watcher
	end
	local hs = {
		application = {
			watcher = { new = function(callback)
				local watcher = { callback = callback, started = false, stopped = false }
				function watcher:start() self.started = true end
				function watcher:stop() self.stopped = true end
				watchers[#watchers + 1] = watcher
				return watcher
			end },
			frontmostApplication = function()
				return { bundleID = function() return "com.example.other" end }
			end,
			applicationsForBundleID = function(id)
				if id == "org.p0deje.Maccy" then return { maccy } end
				return {}
			end,
		},
		hotkey = { new = function(_, key, callback)
			local hotkey = { key = key, callback = callback, enabled = false, deleted = false }
			function hotkey:enable() self.enabled = true end
			function hotkey:disable() self.enabled = false end
			function hotkey:delete() self.deleted = true end
			hotkeys[#hotkeys + 1] = hotkey
			return hotkey
		end },
		timer = {
			absoluteTime = function() return 0 end,
			doAfter = function() error("unexpected timer") end,
		},
		shutdownCallback = function() shutdowns = shutdowns + 1 end,
	}
	local module = loadModule("orca_bots", setmetatable({ hs = hs }, { __index = _G }))
	module.init()
	module.init()
	assert(#watchers == 1, "double init must reuse the single app watcher")
	assert(#maccyWatchers == 1 and maccyWatchers[1].started,
		"double init must reuse the single Maccy AX watcher")
	assert(#hotkeys == 10, "double init must not create duplicate hotkeys")
	assert(hotkeys[10].key == "n", "Cmd+Opt+N hotkey must be registered")
	hs.shutdownCallback()
	assert(shutdowns == 1)
	assert(watchers[1].stopped and maccyWatchers[1].stopped and #hotkeys == 10)
	for _, hotkey in ipairs(hotkeys) do assert(hotkey.deleted, "hotkey should be deleted on shutdown") end
	assert(module.watcher == nil and module.cleanup == nil)

	-- Re-init after stop creates one fresh set and cleans it again.
	module.init()
	assert(#watchers == 2 and #maccyWatchers == 2 and #hotkeys == 20)
	assert(maccyWatchers[2].started)
	hs.shutdownCallback()
	assert(shutdowns == 2 and watchers[2].stopped and maccyWatchers[2].stopped)
	for index = 11, 20 do assert(hotkeys[index].deleted) end
end)

print(passed .. " task lifecycle tests passed")

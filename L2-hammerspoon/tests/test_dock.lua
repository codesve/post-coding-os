-- Run from the L2-hammerspoon directory: lua tests/test_dock.lua
local source = "hammerspoon/dock.lua"
local passed = 0
local failed = 0

local function copy(frame)
	return { x = frame.x, y = frame.y, w = frame.w, h = frame.h }
end

local function equal(actual, expected)
	for _, key in ipairs({ "x", "y", "w", "h" }) do
		assert(actual[key] == expected[key], string.format("%s: expected %s, got %s", key, expected[key], actual[key]))
	end
end

local function environment(hidden)
	local env = { hidden = hidden, windows = {}, timers = {}, ticks = 0, calls = 0, errors = {} }
	env.screenIDs = { 1, 2 }
	env.screenRects = {
		{ x = 0, y = 0, w = 1000, h = 800 },
		{ x = 1000, y = 0, w = 1000, h = 800 },
	}
	env.dockScreen = 1
	env.dockInset = 60
	local displayedHidden = hidden
	local transitionAt = nil
	local screens = {}
	env.apps = {}
	env.windowList = {}
	function env.application(windows, options)
		options = options or {}
		local pid = #env.apps + 1
		local app = {
			pid = function() return pid end,
			kind = function() return options.kind or 1 end,
			isHidden = function() return options.hidden or false end,
			visibleWindows = function()
				if options.scanFails then error("application disappeared") end
				return windows
			end,
		}
		table.insert(env.apps, app)
		if not options.offscreen then
			table.insert(env.windowList, { kCGWindowOwnerPID = pid })
		end
		return app
	end
	env.application(env.windows)
	for id = 1, 2 do
		local screenID = id
		screens[id] = {
			id = function() return screenID end,
			fullFrame = function() return copy(env.screenRects[screenID]) end,
			frame = function()
				if transitionAt and env.ticks >= transitionAt and not env.freezeBounds then
					displayedHidden = env.hidden
				end
				local full = env.screenRects[screenID]
				local inset = screenID == env.dockScreen and not displayedHidden and env.dockInset or 0
				return { x = full.x + inset, y = full.y + 24, w = full.w - inset, h = full.h - 24 }
			end,
		}
	end

	function env.window(id, frame, options)
		options = options or {}
		local win = { current = copy(frame), writes = 0, screenID = options.screen or 1 }
		function win:id() return id end
		function win:screen()
			if options.stale then error("window disappeared") end
			return screens[self.screenID]
		end
		function win:frame() return copy(self.current) end
		function win:isStandard() return not options.nonstandard end
		function win:isVisible() return not options.hidden end
		function win:isMinimized() return options.minimized or false end
		function win:isFullScreen() return options.fullscreen or false end
		function win:setFrame(target)
			if options.closed then error("window closed") end
			self.current = copy(target)
			self.writes = self.writes + 1
		end
		table.insert(env.windows, win)
		return win
	end

	hs = {
		application = {
			get = function() return {} end,
			runningApplications = function()
				if env.scanFails then error("window scan failed") end
				return env.apps
			end,
		},
		axuielement = { applicationElement = function()
			return { attributeValue = function(_, attribute)
				if attribute ~= "AXChildren" or not env.dockAXWidth then return {} end
				return { { attributeValue = function(_, name)
					if name == "AXRole" then return "AXList" end
					if name == "AXSize" then return { w = env.dockAXWidth, h = 500 } end
				end } }
			end }
		end },
		screen = {
			allScreens = function()
				local active = {}
				for _, id in ipairs(env.screenIDs) do table.insert(active, screens[id]) end
				return active
			end,
			watcher = { new = function(callback)
				return {
					start = function(self) env.layoutCallback = callback; return self end,
					stop = function() env.layoutCallback = nil end,
				}
			end },
		},
		window = { list = function() return env.windowList end, filter = { new = function()
			if env.watcherFails then error("hs.uielement.lua:134: attempt to index a nil value") end
			return {
				setOverrideFilter = function(self) return self end,
				getWindows = function()
					if env.scanFails then error("window scan failed") end
					return env.windows
				end,
			}
		end } },
		osascript = { applescript = function(script)
			if env.scriptFails then return false, "permission denied" end
			if script:find("get autohide", 1, true) then return true, env.hidden end
			env.calls = env.calls + 1
			assert(script:find("set screen edge to left", 1, true))
			env.hidden = not env.hidden
			transitionAt = env.ticks + 2
			return true, env.hidden
		end },
		timer = { doAfter = function(_, callback)
			table.insert(env.timers, callback)
			return {}
		end },
		alert = { show = function() end },
		printf = function(message) table.insert(env.errors, message) end,
	}
	function env.tick()
		local callback = table.remove(env.timers, 1)
		assert(callback, "no pending timer")
		env.ticks = env.ticks + 1
		callback()
	end
	function env.finish()
		local count = 0
		while #env.timers > 0 do
			env.tick()
			count = count + 1
			assert(count <= 20, "Dock transition never finished")
		end
	end
	return env, dofile(source)
end

local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed = passed + 1
		print("PASS " .. name)
	else
		failed = failed + 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end

test("show Dock reserves the same left margin on every display", function()
	local env, dock = environment(true)
	local full = env.window(1, { x = 0, y = 24, w = 1000, h = 776 })
	local small = env.window(2, { x = 0, y = 100, w = 300, h = 400 })
	local clear = env.window(3, { x = 400, y = 100, w = 300, h = 400 })
	local oversized = env.window(4, { x = -20, y = 100, w = 1100, h = 400 })
	local other = env.window(5, { x = 1000, y = 24, w = 1000, h = 776 }, { screen = 2 })
	dock.toggle()
	env.finish()
	equal(full.current, { x = 60, y = 24, w = 940, h = 776 })
	equal(small.current, { x = 60, y = 100, w = 300, h = 400 })
	equal(oversized.current, { x = 60, y = 100, w = 940, h = 400 })
	assert(clear.writes == 0)
	equal(other.current, { x = 1060, y = 24, w = 940, h = 776 })
end)

test("hide Dock expands maximized windows on the display without the physical Dock", function()
	local env, dock = environment(true)
	local other = env.window(1, { x = 1000, y = 24, w = 1000, h = 776 }, { screen = 2 })
	dock.toggle()
	env.finish()
	equal(other.current, { x = 1060, y = 24, w = 940, h = 776 })
	dock.toggle()
	env.finish()
	equal(other.current, { x = 1000, y = 24, w = 1000, h = 776 })
end)

test("secondary-display small windows keep their size and are not restored on hide", function()
	local env, dock = environment(true)
	local small = env.window(1, { x = 1000, y = 100, w = 300, h = 400 }, { screen = 2 })
	dock.toggle()
	env.finish()
	equal(small.current, { x = 1060, y = 100, w = 300, h = 400 })
	dock.toggle()
	env.finish()
	equal(small.current, { x = 1060, y = 100, w = 300, h = 400 })
end)

test("display origins can be negative without doubling the Dock inset", function()
	local env, dock = environment(true)
	env.screenRects[2] = { x = -1000, y = 100, w = 1000, h = 800 }
	local win = env.window(1, { x = -1000, y = 124, w = 1000, h = 776 }, { screen = 2 })
	dock.toggle()
	env.finish()
	equal(win.current, { x = -940, y = 124, w = 940, h = 776 })
	dock.toggle()
	env.finish()
	equal(win.current, { x = -1000, y = 124, w = 1000, h = 776 })
end)

test("loading while Dock is shown reserves space on every display without toggling Dock", function()
	local env, dock = environment(false)
	local win = env.window(1, { x = 1000, y = 24, w = 1000, h = 776 }, { screen = 2 })
	dock.init()
	env.finish()
	assert(env.layoutCallback and env.calls == 0)
	equal(win.current, { x = 1060, y = 24, w = 940, h = 776 })
	local writes = win.writes
	env.layoutCallback()
	env.finish()
	assert(win.writes == writes, "repeated screen notifications must not accumulate insets")
end)

test("unplugging the Dock display refits migrated windows and later hide fills the surviving display", function()
	local env, dock = environment(true)
	local main = env.window(1, { x = 0, y = 24, w = 1000, h = 776 })
	local other = env.window(2, { x = 1000, y = 24, w = 1000, h = 776 }, { screen = 2 })
	local small = env.window(3, { x = 1500, y = 500, w = 300, h = 200 }, { screen = 2 })
	dock.init()
	dock.toggle()
	env.finish()
	-- Simulate unplugging the external display: smaller origin, stale window coordinates.
	env.screenIDs = { 2 }
	env.screenRects[2] = { x = 0, y = 0, w = 800, h = 650 }
	env.dockScreen = 2
	main.screenID = 2
	env.layoutCallback()
	env.finish()
	equal(main.current, { x = 60, y = 24, w = 740, h = 626 })
	equal(other.current, { x = 60, y = 24, w = 740, h = 626 })
	equal(small.current, { x = 500, y = 450, w = 300, h = 200 })
	dock.toggle()
	env.finish()
	equal(main.current, { x = 0, y = 24, w = 800, h = 626 })
	equal(other.current, { x = 0, y = 24, w = 800, h = 626 })
end)

test("a display removed during a shortcut transition is handled by the same transition", function()
	local env, dock = environment(true)
	local win = env.window(1, { x = 0, y = 24, w = 1000, h = 776 })
	dock.init()
	dock.toggle()
	env.screenIDs = { 2 }
	env.screenRects[2] = { x = 0, y = 0, w = 800, h = 650 }
	env.dockScreen = 2
	win.screenID = 2
	-- During display migration a window is still reachable over AX but not yet listed on screen.
	env.windowList = {}
	env.layoutCallback()
	env.finish()
	equal(win.current, { x = 60, y = 24, w = 740, h = 626 })
end)

test("screen changes with Dock hidden leave ordinary window management to macOS", function()
	local env, dock = environment(true)
	local win = env.window(1, { x = 1000, y = 24, w = 1000, h = 776 }, { screen = 2 })
	dock.init()
	env.screenIDs = { 2 }
	env.screenRects[2] = { x = 0, y = 0, w = 800, h = 650 }
	env.layoutCallback()
	env.finish()
	assert(win.writes == 0 and env.calls == 0)
end)

test("changing Dock width resizes maximized windows on all screens without accumulating margins", function()
	local env, dock = environment(true)
	local win = env.window(1, { x = 1000, y = 24, w = 1000, h = 776 }, { screen = 2 })
	dock.init()
	dock.toggle()
	env.finish()
	for _, width in ipairs({ 90, 40 }) do
		env.dockInset = width
		env.layoutCallback()
		env.finish()
		equal(win.current, { x = 1000 + width, y = 24, w = 1000 - width, h = 776 })
	end
end)

test("Dock bounds provide an inset when fullscreen prevents a native work-area reservation", function()
	local env, dock = environment(true)
	env.freezeBounds = true
	env.dockAXWidth = 54
	local first = env.window(1, { x = 0, y = 24, w = 1000, h = 776 })
	local second = env.window(2, { x = 1000, y = 24, w = 1000, h = 776 }, { screen = 2 })
	dock.init()
	dock.toggle()
	env.finish()
	equal(first.current, { x = 54, y = 24, w = 946, h = 776 })
	equal(second.current, { x = 1054, y = 24, w = 946, h = 776 })
	-- Once normal desktop returns, use the 60-point system reservation without stacking margins.
	env.freezeBounds = false
	env.layoutCallback()
	env.finish()
	equal(first.current, { x = 60, y = 24, w = 940, h = 776 })
	equal(second.current, { x = 1060, y = 24, w = 940, h = 776 })
	dock.toggle()
	env.finish()
	equal(second.current, { x = 1000, y = 24, w = 1000, h = 776 })
end)

test("hide Dock expands current maximized windows, without restoring other window layouts", function()
	local env, dock = environment(true)
	local full = env.window(1, { x = 0, y = 24, w = 1000, h = 776 })
	local small = env.window(2, { x = 0, y = 100, w = 300, h = 400 })
	dock.toggle()
	env.finish()
	-- The user shrank the old maximized window and opened a new maximized one.
	full.current = { x = 100, y = 100, w = 500, h = 400 }
	local fresh = env.window(3, { x = 60, y = 24, w = 940, h = 776 })
	dock.toggle()
	env.finish()
	equal(full.current, { x = 100, y = 100, w = 500, h = 400 })
	equal(small.current, { x = 60, y = 100, w = 300, h = 400 })
	equal(fresh.current, { x = 0, y = 24, w = 1000, h = 776 })
end)

test("maximized detection tolerates window borders but does not expand half-width windows", function()
	local env, dock = environment(false)
	local full = env.window(1, { x = 61, y = 25, w = 938, h = 774 })
	local half = env.window(2, { x = 60, y = 24, w = 470, h = 776 })
	dock.toggle()
	env.finish()
	equal(full.current, { x = 0, y = 24, w = 1000, h = 776 })
	assert(half.writes == 0)
end)

test("fullscreen, minimized, hidden and nonstandard windows remain untouched", function()
	local env, dock = environment(true)
	for id, options in ipairs({ { fullscreen = true }, { minimized = true }, { hidden = true }, { nonstandard = true } }) do
		env.window(id, { x = 0, y = 24, w = 1000, h = 776 }, options)
	end
	dock.toggle()
	env.finish()
	for _, win in ipairs(env.windows) do assert(win.writes == 0) end
end)

test("wait for the work area to settle and ignore repeated presses during the transition", function()
	local env, dock = environment(true)
	local win = env.window(1, { x = 0, y = 24, w = 1000, h = 776 })
	dock.toggle()
	dock.toggle()
	env.tick()
	assert(env.calls == 1 and win.writes == 0)
	env.finish()
	assert(win.writes == 1)
	dock.toggle()
	env.finish()
	assert(env.calls == 2)
	equal(win.current, { x = 0, y = 24, w = 1000, h = 776 })
end)

test("a closed window does not prevent remaining windows from adjusting", function()
	local env, dock = environment(true)
	env.window(1, { x = 0, y = 24, w = 1000, h = 776 }, { closed = true })
	local live = env.window(2, { x = 0, y = 24, w = 1000, h = 776 })
	dock.toggle()
	env.finish()
	equal(live.current, { x = 60, y = 24, w = 940, h = 776 })
	assert(#env.errors == 1)
end)

test("an automation failure leaves windows alone and permits a later retry", function()
	local env, dock = environment(true)
	local win = env.window(1, { x = 0, y = 24, w = 1000, h = 776 })
	env.scriptFails = true
	dock.toggle()
	assert(win.writes == 0 and #env.timers == 0)
	env.scriptFails = false
	dock.toggle()
	env.finish()
	equal(win.current, { x = 60, y = 24, w = 940, h = 776 })
end)

test("a failed initial window scan does not lock future shortcut presses", function()
	local env, dock = environment(true)
	local win = env.window(1, { x = 0, y = 24, w = 1000, h = 776 })
	env.scanFails = true
	assert(not pcall(dock.toggle))
	assert(env.calls == 0)
	env.scanFails = false
	dock.toggle()
	env.finish()
	equal(win.current, { x = 60, y = 24, w = 940, h = 776 })
end)

test("a broken application watcher cannot interrupt Dock show or hide", function()
	local env, dock = environment(true)
	env.watcherFails = true
	local first = env.window(1, { x = 0, y = 24, w = 1000, h = 776 })
	local second = env.window(2, { x = 1000, y = 24, w = 1000, h = 776 }, { screen = 2 })
	dock.init()
	dock.toggle()
	env.finish()
	equal(first.current, { x = 60, y = 24, w = 940, h = 776 })
	equal(second.current, { x = 1060, y = 24, w = 940, h = 776 })
	dock.toggle()
	env.finish()
	equal(first.current, { x = 0, y = 24, w = 1000, h = 776 })
	equal(second.current, { x = 1000, y = 24, w = 1000, h = 776 })
end)

test("loading and display changes with Dock shown do not start application watchers", function()
	local env, dock = environment(false)
	env.watcherFails = true
	local win = env.window(1, { x = 1000, y = 24, w = 1000, h = 776 }, { screen = 2 })
	dock.init()
	env.finish()
	equal(win.current, { x = 1060, y = 24, w = 940, h = 776 })
	env.dockInset = 90
	env.layoutCallback()
	env.finish()
	equal(win.current, { x = 1090, y = 24, w = 910, h = 776 })
end)

test("an unavailable application cannot interrupt scanning other applications", function()
	local env, dock = environment(true)
	local win = env.window(1, { x = 0, y = 24, w = 1000, h = 776 })
	env.apps = {}
	env.application({}, { scanFails = true })
	env.application({ win })
	dock.toggle()
	env.finish()
	equal(win.current, { x = 60, y = 24, w = 940, h = 776 })
	assert(#env.errors > 0)
	dock.toggle()
	env.finish()
	equal(win.current, { x = 0, y = 24, w = 1000, h = 776 })
end)

test("Dock toggles adjust accessory windows without querying windowless processes", function()
	local env, dock = environment(true)
	local win = env.window(1, { x = 0, y = 24, w = 1000, h = 776 })
	env.apps = {}
	env.windowList = {}
	env.application({ win }, { kind = 0 })
	env.application({}, { offscreen = true, scanFails = true })
	dock.toggle()
	env.finish()
	equal(win.current, { x = 60, y = 24, w = 940, h = 776 })
	dock.toggle()
	env.finish()
	equal(win.current, { x = 0, y = 24, w = 1000, h = 776 })
	assert(#env.errors == 0, "a process with no on-screen windows was queried")
end)

test("a stale window during the initial scan does not interrupt other windows", function()
	local env, dock = environment(true)
	env.window(1, { x = 0, y = 24, w = 1000, h = 776 }, { stale = true })
	local live = env.window(2, { x = 0, y = 24, w = 1000, h = 776 })
	dock.toggle()
	env.finish()
	equal(live.current, { x = 60, y = 24, w = 940, h = 776 })
	assert(#env.errors > 0)
end)

test("unchanged work areas time out without resizing windows or blocking the next toggle", function()
	local env, dock = environment(true)
	local win = env.window(1, { x = 0, y = 24, w = 1000, h = 776 })
	env.freezeBounds = true
	dock.toggle()
	env.finish()
	assert(win.writes == 0)
	dock.toggle()
	env.finish()
	assert(env.calls == 2 and win.writes == 0)
end)

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end

-- Adjust layouts on Dock toggles from current window state without saving geometry.
local M = {}

local MAXIMIZED_TOLERANCE = 10
local SETTLE_INTERVAL = 0.1
local SETTLE_ATTEMPTS = 15
local busy = false
local settleTimer = nil
local screenWatcher = nil
local dockWidth = 0
-- Cache only screen work areas to identify maximized windows; no layouts are saved.
local lastFrames = nil

local function sameFrame(a, b, tolerance)
	if not a or not b then
		return false
	end
	for _, key in ipairs({ "x", "y", "w", "h" }) do
		if math.abs(a[key] - b[key]) > tolerance then
			return false
		end
	end
	return true
end

local function dockContentWidth()
	-- In native fullscreen the system may not reserve Dock space; measure the Dock element instead.
	local ok, width = pcall(function()
		local app = hs.application.get("com.apple.dock")
		local root = app and hs.axuielement.applicationElement(app)
		for _, element in ipairs(root and root:attributeValue("AXChildren") or {}) do
			local size = element:attributeValue("AXSize")
			if element:attributeValue("AXRole") == "AXList" and size and size.h > size.w then
				return size.w
			end
		end
		return 0
	end)
	return ok and width or 0
end

local function screenFrames(reserveDock)
	local frames, native, full = {}, {}, {}
	local measuredWidth = 0
	for _, screen in ipairs(hs.screen.allScreens()) do
		local id = screen:id()
		native[id], full[id] = screen:frame(), screen:fullFrame()
		measuredWidth = math.max(measuredWidth, native[id].x - full[id].x)
	end
	if reserveDock and measuredWidth > MAXIMIZED_TOLERANCE then
		dockWidth = measuredWidth
	elseif reserveDock and dockWidth == 0 then
		dockWidth = dockContentWidth()
	end
	for id, frame in pairs(native) do
		local x = reserveDock and math.max(frame.x, full[id].x + dockWidth) or frame.x
		frames[id] = { x = x, y = frame.y, w = math.max(1, frame.x + frame.w - x), h = frame.h }
	end
	return frames, native
end

local function sameScreens(a, b)
	if not a or not b then
		return false
	end
	for id, frame in pairs(a) do
		if not sameFrame(frame, b[id], 0.5) then
			return false
		end
	end
	for id in pairs(b) do
		if not a[id] then
			return false
		end
	end
	return true
end

local function windows(onScreenOnly)
	local result = {}
	-- The window server lists on-screen owners so AX never waits on windowless processes.
	local list = onScreenOnly and hs.window.list(true)
	local owners
	if type(list) == "table" then
		owners = {}
		for _, window in ipairs(list) do
			if window.kCGWindowOwnerPID then
				owners[window.kCGWindowOwnerPID] = true
			end
		end
	end
	-- Read lazily so window.filter never starts app listeners on stale AX objects.
	for _, app in ipairs(hs.application.runningApplications()) do
		local ok, appWindows = pcall(function()
			if (not owners or owners[app:pid()]) and app:kind() >= 0 and not app:isHidden() then
				return app:visibleWindows()
			end
			return {}
		end)
		if ok then
			for _, win in ipairs(appWindows) do
				table.insert(result, win)
			end
		else
			hs.printf("Dock application scan failed: %s", tostring(appWindows))
		end
	end
	return result
end

local function managed(win)
	return win:isStandard() and win:isVisible() and not win:isMinimized() and not win:isFullScreen()
end

local function maximizedWindows(candidates, frames, native, previous)
	local maximized = {}
	for _, win in ipairs(candidates) do
		-- A window may close between or during scans.
		local ok, err = pcall(function()
			local screen = win:screen()
			local id = screen and screen:id()
			if managed(win) then
				local frame = win:frame()
				local matches = sameFrame(frame, frames[id], MAXIMIZED_TOLERANCE)
					or sameFrame(frame, native[id], MAXIMIZED_TOLERANCE)
				for _, bounds in pairs(previous or {}) do
					matches = matches or sameFrame(frame, bounds, MAXIMIZED_TOLERANCE)
				end
				if matches and win:id() then
					maximized[win:id()] = true
				end
			end
		end)
		if not ok then
			hs.printf("Dock window scan failed: %s", tostring(err))
		end
	end
	return maximized
end

local function adjustWindows(candidates, after, maximized, autohide, layoutChanged)
	for _, win in ipairs(candidates) do
		-- A window may close mid-transition; isolate failures per window.
		local ok, err = pcall(function()
			local screen = win:screen()
			local id = screen and screen:id()
			local bounds = after[id]
			if not managed(win) or not bounds then
				return
			end
			local frame = win:frame()
			local target = nil
			if maximized[win:id()] then
				target = bounds
			elseif not autohide then
				-- Reserve the same left inset on every display; keep size when shifting is enough.
				target = { x = frame.x, y = frame.y, w = math.min(frame.w, bounds.w), h = frame.h }
				target.x = math.max(bounds.x, math.min(target.x, bounds.x + bounds.w - target.w))
				if layoutChanged then
					-- After unplugging, clamp stale off-screen coordinates to the current display.
					target.h = math.min(target.h, bounds.h)
					target.y = math.max(bounds.y, math.min(target.y, bounds.y + bounds.h - target.h))
				end
			end
			if target and not sameFrame(frame, target, 0.5) then
				win:setFrame(target, 0)
			end
		end)
		if not ok then
			hs.printf("Dock window adjustment failed: %s", tostring(err))
		end
	end
end

local function settleLayout(before, maximized, autohide, layoutChanged)
	local attempts = 0
	local previous = nil
	local function settle()
		attempts = attempts + 1
		local after = screenFrames(not autohide)
		if ((layoutChanged or not sameScreens(before, after)) and sameScreens(previous, after)) or attempts >= SETTLE_ATTEMPTS then
			settleTimer = nil
			local adjusted, err = pcall(function()
				local onScreenOnly = not layoutChanged
				-- A migrated window may be missing from the on-screen list during unplug transitions.
				for id in pairs(before) do
					if not after[id] then
						onScreenOnly = false
						break
					end
				end
				adjustWindows(windows(onScreenOnly), after, maximized, autohide, layoutChanged)
			end)
			lastFrames = after
			busy = false
			if not adjusted then
				hs.printf("Dock layout adjustment failed: %s", tostring(err))
				hs.alert.show("Dock 已切换，窗口调整失败")
				return
			end
			if not layoutChanged then
				hs.alert.show(autohide and "Dock：左侧自动隐藏" or "Dock：左侧常显", 0.8)
			end
			return
		end
		previous = after
		settleTimer = hs.timer.doAfter(SETTLE_INTERVAL, settle)
	end
	-- Let macOS finish migrating windows before reading the new layout.
	settleTimer = hs.timer.doAfter(layoutChanged and 0.4 or SETTLE_INTERVAL, settle)
end

local function layoutChanged()
	if busy then
		return
	end
	local ok, autohide = hs.osascript.applescript([[tell application "System Events" to get autohide of dock preferences]])
	if not ok then
		hs.printf("Dock state read failed: %s", tostring(autohide))
		return
	end
	local before, native = screenFrames(not autohide)
	if autohide then
		lastFrames = before
		return
	end
	local maximized = maximizedWindows(windows(), before, native, lastFrames)
	busy = true
	settleLayout(before, maximized, false, true)
end

local previousShutdown
local shutdown
local initialized = false

function M.stop()
	if settleTimer then
		pcall(settleTimer.stop, settleTimer)
		settleTimer = nil
	end
	if screenWatcher then
		pcall(screenWatcher.stop, screenWatcher)
		screenWatcher = nil
	end
	busy = false
	if shutdown and hs.shutdownCallback == shutdown then
		hs.shutdownCallback = previousShutdown
	end
	initialized = false
end

function M.init()
	if initialized then return end
	initialized = true
	if screenWatcher then
		screenWatcher:stop()
	end
	if settleTimer then
		pcall(settleTimer.stop, settleTimer)
		settleTimer = nil
		busy = false
	end
	screenWatcher = hs.screen.watcher.new(layoutChanged):start()
	if not shutdown then
		previousShutdown = hs.shutdownCallback
		shutdown = function()
			M.stop()
			if previousShutdown then previousShutdown() end
		end
	end
	if hs.shutdownCallback ~= shutdown then hs.shutdownCallback = shutdown end
	layoutChanged()
end

function M.toggle()
	if busy then
		return
	end
	local readOK, wasHidden = hs.osascript.applescript([[tell application "System Events" to get autohide of dock preferences]])
	if not readOK then
		hs.printf("Dock state read failed: %s", tostring(wasHidden))
		hs.alert.show("无法读取 Dock 状态")
		return
	end
	local before, native = screenFrames(not wasHidden)
	-- Remember only the identities of maximized windows, not their rectangles.
	local maximized = maximizedWindows(windows(true), before, native)
	busy = true
	local ok, autohide = hs.osascript.applescript([[
tell application "System Events"
	tell dock preferences
		set screen edge to left
		set autohide to not autohide
		return autohide
	end tell
end tell
]])
	if not ok then
		busy = false
		hs.printf("Dock toggle failed: %s", tostring(autohide))
		hs.alert.show("Dock 切换失败")
		return
	end
	settleLayout(before, maximized, autohide, false)
end

return M

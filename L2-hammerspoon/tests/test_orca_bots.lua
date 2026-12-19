-- Run from the L2-hammerspoon directory with lua tests/test_orca_bots.lua.
local source = "hammerspoon/orca_bots.lua"
local function contains(values, target)
	for _, value in ipairs(values) do
		if value == target then return true end
	end
	return false
end

local function fixture(startInOrca)
	local s = { keys = {}, timers = {}, presses = {}, events = {}, postCalls = {}, now = 0, restores = 0 }
	local orca, other = {}, {}
	function orca.bundleID() return "com.stablyai.orca" end
	function other.bundleID() return "com.example.other" end
	function orca.pid() return 100 end
	function orca:isFrontmost() return s.front == self end
	function orca.focusedWindow() return s.window end
	s.orca, s.other = orca, other
	s.front = startInOrca and orca or other
	s.pointer = { x = 900, y = 700 }

	local function node(role, attrs)
		local element = { attrs = attrs or {}, valid = true }
		element.attrs.AXRole = role
		function element:attributeValue(key)
			if self.readError == key then error("AX query failed") end
			if self.readFailure == key then return nil, "Messaging failed" end
			return self.attrs[key]
		end
		function element:isValid() return self.valid end
		function element:actionNames() return self.actions or {} end
		function element:performAction(action)
			assert(action == "AXPress" and self.valid)
			s.presses[#s.presses + 1] = self
			if s.pressMode == "fails" then return nil end
			if s.pressMode ~= "no-op" then s:select(self) end
			return self
		end
		return element
	end

	function s:select(row)
		for _, bot in ipairs(self.bots) do
			bot.attrs.AXDOMClassList = bot == row and { "group/bot-row" }
				or { "group/bot-row", "worktree-sidebar-card-hover" }
		end
		self.active = row
	end

	function s:layout(entries)
		local window = self.window
		local x, y = window.rect.x + 40, window.rect.y + 120
		for i, row in ipairs(entries) do
			row.attrs.AXFrame = { x = x + 8, y = y + 48 * (i - 1), w = 250, h = 48 }
		end
		self.list.attrs.AXFrame = { x = x, y = y, w = 276, h = math.max(4, #entries * 48 + 4) }
		self.list.attrs.AXChildren = entries
	end

	function s:setWindow(id)
		local axWindow = node("AXWindow")
		local window = { rect = { x = 0, y = 30, w = 1200, h = 800 }, ax = axWindow }
		function window.frame() return window.rect end
		function window.id() return id end
		function window.isStandard() return true end
		self.window = window
		self.section = node("AXGroup")
		self.list = node("AXGroup", {
			AXDOMClassList = { "bot-sidebar-scrollbar", "relative" },
			AXParent = self.section,
			AXWindow = axWindow,
		})
		local searchResults = node("AXGroup", { AXDOMClassList = { "bot-sidebar-scrollbar" } })
		axWindow.attrs.AXChildren = { searchResults, self.section }
		self.section.attrs.AXChildren = { self.list }
		self.bots = {}
		for i = 1, 9 do
			local row = node("AXGroup", { AXEnabled = true, AXSelected = false, AXWindow = axWindow })
			row.actions = { "AXPress" }
			row.label = node("AXStaticText", { AXWindow = axWindow, AXParent = row })
			self.bots[i] = row
		end
		self:layout(self.bots)
		self:select(nil)
	end

	function s:hitAt(point)
		if self.hitOverride then return self.hitOverride(point) end
		for _, row in ipairs(self.list.attrs.AXChildren) do
			local f = row.attrs.AXFrame
			if point.x >= f.x and point.x < f.x + f.w and point.y >= f.y and point.y < f.y + f.h then
				return row.label
			end
		end
	end

	local watcher = { activated = 1, deactivated = 2 }
	function watcher.new(callback)
		s.watch = callback
		return { start = function() s.watching = true end }
	end
	local mock = {
		application = { watcher = watcher, frontmostApplication = function() return s.front end },
		axuielement = {
			windowElement = function(window) return window.ax end,
			systemElementAtPosition = function(point) return s:hitAt(point) end,
		},
		fnutils = { contains = contains },
		hotkey = { new = function(mods, key, callback)
			assert(#mods == 1 and mods[1] == "cmd" and not s.keys[key])
			local binding = { callback = callback }
			function binding:enable() self.enabled = true end
			function binding:disable() self.enabled = false end
			s.keys[key] = binding
			return binding
		end },
		timer = {
			absoluteTime = function() return s.now end,
			doAfter = function(delay, callback)
				local timer = { callback = callback, due = s.now + delay * 1e9 }
				function timer:stop() self.stopped = true end
				s.timers[#s.timers + 1] = timer
				return timer
			end,
		},
		mouse = { absolutePosition = function(point)
			if point then s.pointer, s.restores = point, s.restores + 1 end
			return s.pointer
		end },
		eventtap = {
			checkMouseButtons = function() return { left = s.dragging == true } end,
			event = {
				types = { leftMouseDown = "down", leftMouseUp = "up" },
				properties = { mouseEventClickState = 1 },
				newMouseEvent = function(kind, point, modifiers)
					assert(#modifiers == 0)
					return {
						setProperty = function(_, property, value) assert(property == 1 and value == 1) end,
						post = function(_, ...)
							s.postCalls[#s.postCalls + 1] = {
								kind = kind,
								point = point,
								argCount = select("#", ...),
								front = s.front,
							}
							s.events[#s.events + 1] = { kind = kind, point = point }
							s.pointer = s.userMovedTo or point
							if kind == "down" and s.downPostError then error("down post failed") end
							if kind == "up" and s.postError then error("post failed") end
							if kind == "up" then
								local hit = s:hitAt(point)
								s:select(hit.attrs.AXParent)
							end
						end,
					}
				end,
			},
		},
	}
	function s:key(index)
		self.keys[tostring(index)].callback()
	end
	function s:fire(timer)
		self.now = timer.due
		-- Simulate callbacks already dequeued when stop() was called.
		timer.callback()
	end
	function s:activate(app)
		self.front = app
		self.watch(nil, watcher.activated, app)
	end
	s.node, s.deactivated = node, watcher.deactivated
	s:setWindow(1)
	assert(loadfile(source, "t", setmetatable({ hs = mock }, { __index = _G })))().init()
	return s
end

local function assertPosts(s, expected)
	assert(#s.postCalls == #expected,
		("expected %d post calls, got %d"):format(#expected, #s.postCalls))
	for i, want in ipairs(expected) do
		local call = s.postCalls[i]
		assert(call.kind == want.kind, "unexpected post kind")
		assert(call.argCount == 0, "clicks must use the system event stream")
		assert(call.front == s.orca, "posts must happen only while Orca is frontmost")
		if want.point then
			assert(call.point.x == want.point.x and call.point.y == want.point.y,
				"unexpected post point")
		end
	end
end

local passed = 0
local function test(name, run)
	run()
	passed = passed + 1
	print("PASS " .. name)
end

test("initial state and watcher only enable Command+1–9 in Orca", function()
	local s = fixture(false)
	assert(s.watching and not s.keys["0"] and not s.keys.k)
	for i = 1, 9 do assert(s.keys[tostring(i)].enabled == false) end
	s:activate(s.orca)
	for i = 1, 9 do assert(s.keys[tostring(i)].enabled == true) end
	-- The workspace can still report Orca during its deactivation callback.
	s.watch(nil, s.deactivated, s.orca)
	assert(s.keys["1"].enabled == false and s.keys["9"].enabled == false)
	s:key(9)
	assert(#s.presses == 0 and #s.events == 0)
	local initial = fixture(true)
	assert(initial.keys["1"].enabled and initial.keys["9"].enabled)
	initial:activate(initial.other)
	assert(not initial.keys["1"].enabled and not initial.keys["9"].enabled)
end)

test("Command+9 follows sidebar reordering and does nothing with only eight rows", function()
	local s = fixture(true)
	s:key(9)
	assert(s.active == s.bots[9])
	local rows = { table.unpack(s.bots) }
	rows[8], rows[9] = rows[9], rows[8]
	s:layout(rows)
	s:key(9)
	assert(s.active == s.bots[8])
	table.remove(rows)
	s:layout(rows)
	s:key(9)
	assert(s.active == s.bots[8] and #s.presses == 2 and #s.events == 0)
	assertPosts(s, {})
end)

test("AXPress selects without pointer activity, and already-selected is a no-op", function()
	local s = fixture(true)
	s:key(8)
	assert(s.presses[1] == s.bots[8] and s.active == s.bots[8] and #s.events == 0 and s.restores == 0)
	s:fire(s.timers[1])
	s:key(8)
	assert(#s.presses == 1 and #s.timers == 1 and #s.events == 0)
	assertPosts(s, {})
end)

test("cached list follows reordering and replacement AX references", function()
	local s = fixture(true)
	s:key(1)
	s:layout({ s.bots[2], s.bots[1], s.bots[3] })
	s:key(1)
	assert(s.presses[2] == s.bots[2])
	s.bots[2].valid = false
	s:setWindow(1)
	s:key(1)
	assert(s.presses[3] == s.bots[1] and s.presses[3]:isValid())
	assertPosts(s, {})
end)

test("move and resize use current row geometry, click once, and restore the pointer", function()
	local s = fixture(true)
	s:key(1)
	local before = s.pointer
	s.window.rect = { x = -200, y = 10, w = 1200, h = 800 }
	s:layout(s.bots)
	s:key(2)
	assert(#s.presses == 1 and #s.events == 2 and s.active == s.bots[2])
	assert(s.events[1].kind == "down" and s.events[2].kind == "up")
	assert(s.events[1].point.x == -27 and s.events[1].point.y == 202)
	assertPosts(s, {
		{ kind = "down", point = { x = -27, y = 202 } },
		{ kind = "up", point = { x = -27, y = 202 } },
	})
	s.window.rect = { x = -200, y = 10, w = 1100, h = 700 }
	s:key(3)
	assert(#s.presses == 1 and #s.events == 4 and s.active == s.bots[3])
	assert(s.pointer == before and s.restores == 2)
	assertPosts(s, {
		{ kind = "down" },
		{ kind = "up" },
		{ kind = "down" },
		{ kind = "up" },
	})
end)

test("a successful AXPress with no selection falls back using the latest frame", function()
	local s = fixture(true)
	s.pressMode = "no-op"
	s:key(2)
	assert(#s.presses == 1 and #s.events == 0 and not s.active)
	s.window.rect = { x = 100, y = 80, w = 1100, h = 760 }
	s:layout(s.bots)
	s:fire(s.timers[1])
	assert(#s.events == 2 and s.active == s.bots[2] and s.restores == 1)
	assert(s.events[1].point.x == 273 and s.events[1].point.y == 272)
	assertPosts(s, {
		{ kind = "down", point = { x = 273, y = 272 } },
		{ kind = "up", point = { x = 273, y = 272 } },
	})
end)

test("late callbacks never act on a superseded key, reordered row, another window or app", function()
	local s = fixture(true)
	s.pressMode = "no-op"
	s:key(1)
	s:key(2)
	assert(s.timers[1].stopped)
	s:fire(s.timers[1])
	assert(#s.events == 0)
	s:layout({ s.bots[2], s.bots[1] })
	s:fire(s.timers[2])
	assert(#s.events == 0)
	s:key(2)
	s:setWindow(2)
	s:fire(s.timers[3])
	assert(#s.events == 0)
	s:key(2)
	s:activate(s.other)
	s:fire(s.timers[4])
	assert(#s.events == 0)
	assertPosts(s, {})
end)

test("a quick return to the still-selected row wins over the previous request", function()
	local s = fixture(true)
	s:select(s.bots[1])
	s.pressMode = "no-op"
	s:key(2)
	s:key(1)
	assert(#s.presses == 1 and #s.events == 0)
	s:select(s.bots[2])
	s:fire(s.timers[1])
	s:fire(s.timers[2])
	assert(s.active == s.bots[1] and #s.events == 2)
	assertPosts(s, { { kind = "down" }, { kind = "up" } })
end)

test("collapsed and hidden lists, missing ordinals and clipped start are safe, and re-expand recovers", function()
	local s = fixture(true)
	s:key(1)
	s.section.attrs.AXChildren = {}
	s:key(2)
	assert(#s.presses == 1)
	s.section.attrs.AXChildren = { s.list }
	s:layout({ s.bots[1], s.bots[2] })
	s:key(8)
	assert(#s.presses == 1)
	s.bots[1].attrs.AXFrame.y = 94
	s:key(2)
	assert(#s.presses == 1)
	s:layout(s.bots)
	s:key(2)
	assert(s.presses[2] == s.bots[2] and #s.events == 0)
	assertPosts(s, {})
end)

test("counts nested Bot rows, excluding unrelated groups and controls", function()
	local s = fixture(true)
	local first = s.bots[1]
	local wrapper = s.node("AXGroup", {
		AXChildren = { s.node("AXButton"), first },
		AXFrame = first.attrs.AXFrame,
	})
	s.list.attrs.AXChildren = { wrapper, s.bots[2] }
	s:key(2)
	assert(s.presses[1] == s.bots[2])
end)

test("hit test rejects an unrelated row, same-window menu, foreign window and focus race", function()
	local s = fixture(true)
	s.pressMode = "fails"
	s.hitOverride = function() return s.bots[2].label end
	s:key(1)
	s.hitOverride = function()
		return s.node("AXMenuItem", { AXWindow = s.window.ax, AXParent = s.bots[1] })
	end
	s:key(1)
	s.hitOverride = function()
		return s.node("AXStaticText", { AXWindow = {}, AXParent = s.bots[1] })
	end
	s:key(1)
	s.hitOverride = function()
		s.front = s.other
		return s.bots[1].label
	end
	s:key(1)
	assert(#s.presses == 4 and #s.events == 0 and s.restores == 0)
	s:key(1)
	assert(#s.presses == 4)
	assertPosts(s, {})
end)

test("AX and event exceptions recover, mouse drag and real pointer movement are preserved", function()
	local s = fixture(true)
	local before = s.pointer
	s.list.readError = "AXChildren"
	s:key(1)
	assert(#s.presses == 0 and #s.events == 0)
	s.list.readError = nil
	s.bots[1].readFailure = "AXDOMClassList"
	s:key(1)
	assert(#s.presses == 0 and #s.events == 0)
	s.bots[1].readFailure = nil
	s.pressMode = "fails"
	s.dragging = true
	s:key(1)
	assert(#s.events == 0)
	assertPosts(s, {})
	s.dragging = false
	s.postError = true
	s:key(1)
	assert(#s.events == 2 and s.pointer == before and s.restores == 1)
	assertPosts(s, { { kind = "down" }, { kind = "up" } })
	s.postError = false
	s.userMovedTo = { x = 321, y = 654 }
	s:key(1)
	assert(s.active == s.bots[1] and s.pointer == s.userMovedTo and s.restores == 1)
	assert(#s.events == 4)
	assertPosts(s, {
		{ kind = "down" },
		{ kind = "up" },
		{ kind = "down" },
		{ kind = "up" },
	})
end)

test("a new inactive overlay at the click point aborts before posting", function()
	local s = fixture(true)
	s.pressMode = "fails"
	local inactiveOverlay = s.node("AXGroup", { AXWindow = s.node("AXWindow") })
	local checks = 0
	s.hitOverride = function()
		checks = checks + 1
		if checks == 1 then return s.bots[1].label end
		return inactiveOverlay
	end
	s:key(1)
	assert(checks >= 2)
	assertPosts(s, {})
	assert(#s.events == 0 and #s.presses == 1 and not s.active and s.restores == 0)
end)

test("losing focus after the first hit aborts before posting", function()
	local s = fixture(true)
	s.pressMode = "fails"
	local checks = 0
	s.hitOverride = function()
		checks = checks + 1
		if checks == 2 then s.front = s.other end
		return s.bots[1].label
	end
	s:key(1)
	assert(checks >= 2)
	assertPosts(s, {})
	assert(#s.events == 0 and #s.presses == 1 and not s.active and s.restores == 0)
end)

test("a failed mouse-down post skips mouse-up and recovers pointer and hotkeys", function()
	local s = fixture(true)
	s.pressMode = "fails"
	s.downPostError = true
	local before = s.pointer
	s:key(1)
	assertPosts(s, { { kind = "down" } })
	assert(#s.events == 1 and s.events[1].kind == "down")
	assert(s.pointer == before and s.restores == 1)
	assert(not s.active and s.keys["1"].enabled)
	s.downPostError = false
	s:key(1)
	assertPosts(s, {
		{ kind = "down" },
		{ kind = "down" },
		{ kind = "up" },
	})
	assert(#s.events == 3 and s.active == s.bots[1])
	assert(s.pointer == before and s.restores == 2 and s.keys["1"].enabled)
end)

print(("%d Orca Bot shortcut tests passed"):format(passed))

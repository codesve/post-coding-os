-- Run from the L2-hammerspoon directory: lua tests/test_window.lua
package.path = "hammerspoon/?.lua;" .. package.path

local passed = 0
local failed = 0

local function makeScreen(id, full, frame)
	local s = {}
	function s:id() return id end
	function s:fullFrame() return { x = full.x, y = full.y, w = full.w, h = full.h } end
	function s:frame()
		local f = frame or full
		return { x = f.x, y = f.y, w = f.w, h = f.h }
	end
	return s
end

local function makeEnv()
	-- Three displays: enumeration order intentionally differs from physical order.
	local builtin = makeScreen(1, { x = 0, y = 0, w = 1728, h = 1117 }, { x = 0, y = 33, w = 1728, h = 1084 })
	local left = makeScreen(2, { x = -2560, y = -1080, w = 2560, h = 1440 }, { x = -2560, y = -1050, w = 2560, h = 1410 })
	local right = makeScreen(5, { x = 420, y = -1440, w = 2560, h = 1440 }, { x = 420, y = -1410, w = 2560, h = 1410 })

	local all = { builtin, left, right }
	for i, s in ipairs(all) do
		local nextScreen = all[(i % #all) + 1]
		function s:next() return nextScreen end
	end

	local env = {
		screens = { builtin = builtin, left = left, right = right },
		allScreens = all,
		mainScreen = left,
		bindings = {},
		canvasFrames = {},
		larkWindows = {},
	}

	local win = {
		currentScreen = builtin,
		currentFrame = { x = 100, y = 100, w = 800, h = 600 },
		moves = 0,
	}
	function win:screen() return self.currentScreen end
	function win:frame()
		local f = self.currentFrame
		return { x = f.x, y = f.y, w = f.w, h = f.h }
	end
	function win:setFrame(f)
		self.currentFrame = { x = f.x, y = f.y, w = f.w, h = f.h }
	end
	function win:moveToScreen(target)
		self.currentScreen = target
		self.moves = self.moves + 1
	end
	env.focusedWin = win

	_G.hs = {
		screen = {
			allScreens = function()
				local copy = {}
				for i, s in ipairs(env.allScreens) do
					copy[i] = s
				end
				return copy
			end,
			mainScreen = function() return env.mainScreen end,
		},
		window = {
			focusedWindow = function() return env.focusedWin end,
		},
		urlevent = {
			bind = function(name, fn) env.bindings[name] = fn end,
		},
		timer = {
			doAfter = function() end,
		},
		geometry = {
			rectMidPoint = function(f) return { x = f.x + f.w / 2, y = f.y + f.h / 2 } end,
		},
		mouse = {
			absolutePosition = function() end,
		},
		alert = {
			show = function() end,
		},
		caffeinate = {
			set = function() end,
			get = function() return false end,
		},
		application = {
			find = function(name)
				if name == "Lark Meetings" then
					return { allWindows = function() return env.larkWindows end }
				end
				return nil
			end,
		},
		canvas = {
			windowBehaviors = { canJoinAllSpaces = 1 },
			new = function(frame)
				table.insert(env.canvasFrames, frame)
				return {
					behavior = function() end,
					show = function() end,
					delete = function() end,
				}
			end,
		},
		eventtap = {
			event = { types = { keyDown = 1, flagsChanged = 2 } },
			new = function()
				return { start = function() end, stop = function() end }
			end,
		},
	}

	package.loaded["input_source"] = { applyForApp = function() end, switchToEnglish = function() end, switchToChinese = function() end }
	package.loaded["dock"] = { init = function() end, toggle = function() end }
	package.loaded["window"] = nil
	package.loaded["lark"] = nil
	package.loaded["utils"] = nil

	require("window").init()
	require("lark").init()
	require("utils").init()

	return env
end

local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed = passed + 1
		print("PASS: " .. name)
	else
		failed = failed + 1
		io.stderr:write("FAIL: " .. name .. "\n  " .. tostring(err) .. "\n")
	end
end

local function assertFrameEquals(actual, expected, label)
	assert(
		actual.x == expected.x and actual.y == expected.y and actual.w == expected.w and actual.h == expected.h,
		string.format(
			"%s: expected (%d,%d,%d,%d), got (%d,%d,%d,%d)",
			label,
			expected.x, expected.y, expected.w, expected.h,
			actual.x, actual.y, actual.w, actual.h
		)
	)
end

test("next-display and previous-display follow left-to-right physical order and maximize on target", function()
	local env = makeEnv()
	local trigger = function(action) env.bindings.window("window", { action = action }) end

	-- Start on builtin (x=0, second physical display).
	trigger("next-display")
	assert(env.focusedWin:screen():id() == 5, "builtin -> right (id=5)")
	assertFrameEquals(env.focusedWin:frame(), env.screens.right:frame(), "next-display should maximize on right")

	trigger("next-display")
	assert(env.focusedWin:screen():id() == 2, "right -> left (id=2)")
	assertFrameEquals(env.focusedWin:frame(), env.screens.left:frame(), "next-display should maximize on left")

	trigger("previous-display")
	assert(env.focusedWin:screen():id() == 5, "left -> right (id=5)")
	assertFrameEquals(env.focusedWin:frame(), env.screens.right:frame(), "previous-display should maximize on right")

	trigger("previous-display")
	assert(env.focusedWin:screen():id() == 1, "right -> builtin (id=1)")
	assertFrameEquals(env.focusedWin:frame(), env.screens.builtin:frame(), "previous-display should maximize on builtin")
end)

test("display-1/2/3 jump directly by physical order, maximize on target, and ignore out-of-range or same screen", function()
	local env = makeEnv()
	local trigger = function(action) env.bindings.window("window", { action = action }) end

	trigger("display-1")
	assert(env.focusedWin:screen():id() == 2, "display-1 -> left (id=2)")
	assertFrameEquals(env.focusedWin:frame(), env.screens.left:frame(), "display-1 should maximize on left")

	local customFrame = { x = -2400, y = -900, w = 800, h = 600 }
	env.focusedWin:setFrame(customFrame)
	local movesBefore = env.focusedWin.moves
	trigger("display-1")
	assert(env.focusedWin.moves == movesBefore, "same screen should not trigger redundant move")
	assertFrameEquals(env.focusedWin:frame(), customFrame, "same screen should preserve current frame")

	trigger("display-3")
	assert(env.focusedWin:screen():id() == 5, "display-3 -> right (id=5)")
	assertFrameEquals(env.focusedWin:frame(), env.screens.right:frame(), "display-3 should maximize on right")

	-- After unplugging display 3, display-3 must be ignored safely.
	env.allScreens = { env.screens.builtin, env.screens.left }
	movesBefore = env.focusedWin.moves
	trigger("display-3")
	assert(env.focusedWin.moves == movesBefore, "out-of-range display index should be ignored")
end)

test("lark floating window cycles across all 3 displays instead of bouncing between first two", function()
	local env = makeEnv()
	local floating = { currentScreen = env.screens.builtin }
	function floating:screen() return self.currentScreen end
	function floating:frame() return { x = 100, y = 100, w = 400, h = 300 } end
	function floating:moveToScreen(target) self.currentScreen = target end
	env.larkWindows = { floating }

	env.bindings["move-lark-windows"]()
	assert(floating:screen():id() == 2, "builtin -> left")
	env.bindings["move-lark-windows"]()
	assert(floating:screen():id() == 5, "left -> right (3rd display)")
	env.bindings["move-lark-windows"]()
	assert(floating:screen():id() == 1, "right -> builtin")
end)

test("toggle-show-keypress places canvas inside non-zero-origin screen frame", function()
	local env = makeEnv()
	env.mainScreen = env.screens.left -- frame: (-2560, -1050, 2560, 1410)
	env.bindings["toggle-show-keypress"]()

	assert(#env.canvasFrames == 1, "expected 1 canvas")
	local f = env.canvasFrames[1]
	assert(f.x == -2560 + 2560 - 300 - 20, "expected x relative to screenFrame.x, got " .. tostring(f.x))
	assert(f.y == -1050 + 1410 - 80 - 20, "expected y relative to screenFrame.y, got " .. tostring(f.y))
end)

test("left-half and right-half cycle between 1/2 and 1/3 width and reset to 1/2 when switching sides", function()
	local env = makeEnv()
	local trigger = function(action) env.bindings.window("window", { action = action }) end
	local sf = env.screens.builtin:frame() -- (0, 33, 1728, 1084)

	trigger("left-half")
	local f = env.focusedWin:frame()
	assert(f.x == sf.x and f.w == sf.w / 2 and f.h == sf.h, "first left-half should be 1/2")

	trigger("left-half")
	f = env.focusedWin:frame()
	assert(f.x == sf.x and math.abs(f.w - sf.w / 3) < 0.01, "second left-half should be 1/3")

	trigger("left-half")
	f = env.focusedWin:frame()
	assert(f.x == sf.x and f.w == sf.w / 2, "third left-half should return to 1/2")

	-- Switching from left to right half starts at 1/2, not 1/3.
	trigger("right-half")
	f = env.focusedWin:frame()
	assert(math.abs(f.x - (sf.x + sf.w / 2)) < 0.01 and f.w == sf.w / 2, "switching to right-half should start at 1/2")

	trigger("right-half")
	f = env.focusedWin:frame()
	assert(math.abs(f.x - (sf.x + sf.w * 2 / 3)) < 0.01 and math.abs(f.w - sf.w / 3) < 0.01, "second right-half should be 1/3")

	trigger("right-half")
	f = env.focusedWin:frame()
	assert(math.abs(f.x - (sf.x + sf.w / 2)) < 0.01 and f.w == sf.w / 2, "third right-half should return to 1/2")
end)

test("top-half and bottom-half cycle between 1/2 and 1/3 height for portrait 3-row layouts", function()
	local env = makeEnv()
	local portrait = makeScreen(9, { x = 2560, y = -336, w = 1440, h = 2560 }, { x = 2560, y = -306, w = 1440, h = 2530 })
	env.focusedWin.currentScreen = portrait
	local sf = portrait:frame()
	local trigger = function(action) env.bindings.window("window", { action = action }) end

	trigger("top-half")
	local f = env.focusedWin:frame()
	assert(f.x == sf.x and f.y == sf.y and f.w == sf.w and f.h == sf.h / 2, "first top-half should be 1/2")

	trigger("top-half")
	f = env.focusedWin:frame()
	assert(f.y == sf.y and math.abs(f.h - sf.h / 3) < 0.01, "second top-half should be 1/3")

	trigger("top-half")
	f = env.focusedWin:frame()
	assert(f.y == sf.y and f.h == sf.h / 2, "third top-half should return to 1/2")

	trigger("bottom-half")
	f = env.focusedWin:frame()
	assert(math.abs(f.y - (sf.y + sf.h / 2)) < 0.01 and f.h == sf.h / 2, "switching to bottom-half should start at 1/2")

	trigger("bottom-half")
	f = env.focusedWin:frame()
	assert(math.abs(f.y - (sf.y + sf.h * 2 / 3)) < 0.01 and math.abs(f.h - sf.h / 3) < 0.01, "second bottom-half should be 1/3")

	trigger("bottom-half")
	f = env.focusedWin:frame()
	assert(math.abs(f.y - (sf.y + sf.h / 2)) < 0.01 and f.h == sf.h / 2, "third bottom-half should return to 1/2")
end)

test("center aligns inside usable screen frame and side-toggle cycles vertically on portrait displays", function()
	local env = makeEnv()
	local portrait = makeScreen(9, { x = 2560, y = -336, w = 1440, h = 2560 }, { x = 2560, y = -306, w = 1440, h = 2530 })
	env.focusedWin.currentScreen = portrait
	local sf = portrait:frame()
	local trigger = function(action) env.bindings.window("window", { action = action }) end

	-- After a top 1/3 layout, center aligns exactly with the usable frame.
	trigger("top-half")
	trigger("top-half")
	local topBottom = env.focusedWin:frame().y + env.focusedWin:frame().h

	trigger("center")
	local mid = env.focusedWin:frame()
	assert(math.abs(mid.y - topBottom) < 1, string.format("center should meet top 1/3 edge (got %.2f vs %.2f)", mid.y, topBottom))

	-- On portrait displays side-toggle cycles top -> middle -> bottom -> top.
	trigger("side-toggle")
	local bot = env.focusedWin:frame()
	assert(math.abs(bot.y - (sf.y + sf.h - bot.h)) < 1, "mid -> bottom on portrait side-toggle")
	assert(math.abs((mid.y + mid.h) - bot.y) < 1, "middle and bottom 1/3 should have no gap")

	trigger("side-toggle")
	local topAgain = env.focusedWin:frame()
	assert(math.abs(topAgain.y - sf.y) < 1, "bottom -> top on portrait side-toggle")

	trigger("side-toggle")
	local midAgain = env.focusedWin:frame()
	assert(math.abs(midAgain.y - (sf.y + (sf.h - midAgain.h) / 2)) < 1, "top -> mid on portrait side-toggle")
end)

print(string.format("\nTotal: %d passed, %d failed", passed, failed))
if failed > 0 then
	os.exit(1)
end

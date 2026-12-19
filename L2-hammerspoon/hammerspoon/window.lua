-- Window management engine
-- Called by Karabiner through hammerspoon://window?action=...

local inputSource = require("input_source")

local M = {}

-- Compare values with a tolerance of 10 pixels by default
local function approxEqual(a, b, tolerance)
	tolerance = tolerance or 10
	return math.abs(a - b) < tolerance
end

local function clamp(value, minValue, maxValue)
	return math.max(minValue, math.min(value, maxValue))
end

local function resizeFromBottomRight(win, widthDelta, heightDelta)
	local f = win:frame()
	local screen = win:screen():frame()
	local maxWidth = math.max(1, screen.x + screen.w - f.x)
	local maxHeight = math.max(1, screen.y + screen.h - f.y)
	local minWidth = math.min(360, maxWidth)
	local minHeight = math.min(240, maxHeight)

	f.w = clamp(f.w + widthDelta, minWidth, maxWidth)
	f.h = clamp(f.h + heightDelta, minHeight, maxHeight)

	win:setFrame(f)
end

-- Left half cycle: 1/2 <-> 1/3
local function cycleLeft(win)
	local f = win:frame()
	local screen = win:screen():frame()
	local isLeftHalf = approxEqual(f.x, screen.x)
		and approxEqual(f.y, screen.y)
		and approxEqual(f.h, screen.h)
		and approxEqual(f.w, screen.w / 2)

	f.x = screen.x
	f.y = screen.y
	f.h = screen.h
	f.w = isLeftHalf and (screen.w / 3) or (screen.w / 2)

	win:setFrame(f)
end

-- Right half cycle: 1/2 <-> 1/3
local function cycleRight(win)
	local f = win:frame()
	local screen = win:screen():frame()
	local isRightHalf = approxEqual(f.x, screen.x + screen.w / 2)
		and approxEqual(f.y, screen.y)
		and approxEqual(f.h, screen.h)
		and approxEqual(f.w, screen.w / 2)

	f.y = screen.y
	f.h = screen.h
	f.w = isRightHalf and (screen.w / 3) or (screen.w / 2)
	f.x = screen.x + screen.w - f.w

	win:setFrame(f)
end

-- Top half cycle: 1/2 <-> 1/3
local function cycleTop(win)
	local f = win:frame()
	local screen = win:screen():frame()
	local isTopHalf = approxEqual(f.x, screen.x)
		and approxEqual(f.y, screen.y)
		and approxEqual(f.w, screen.w)
		and approxEqual(f.h, screen.h / 2)

	f.x = screen.x
	f.y = screen.y
	f.w = screen.w
	f.h = isTopHalf and (screen.h / 3) or (screen.h / 2)

	win:setFrame(f)
end

-- Bottom half cycle: 1/2 <-> 1/3
local function cycleBottom(win)
	local f = win:frame()
	local screen = win:screen():frame()
	local isBottomHalf = approxEqual(f.x, screen.x)
		and approxEqual(f.y, screen.y + screen.h / 2)
		and approxEqual(f.w, screen.w)
		and approxEqual(f.h, screen.h / 2)

	f.x = screen.x
	f.w = screen.w
	f.h = isBottomHalf and (screen.h / 3) or (screen.h / 2)
	f.y = screen.y + screen.h - f.h

	win:setFrame(f)
end

local function sortedScreens()
	local screens = hs.screen.allScreens()
	table.sort(screens, function(a, b)
		local fa, fb = a:fullFrame(), b:fullFrame()
		if fa.x ~= fb.x then
			return fa.x < fb.x
		end
		if fa.y ~= fb.y then
			return fa.y < fb.y
		end
		return (a:id() or 0) < (b:id() or 0)
	end)
	return screens
end

local function moveToScreenAndMaximize(win, target)
	win:moveToScreen(target)
	win:setFrame(target:frame())
end

local function moveToDisplayOffset(win, offset)
	local screens = sortedScreens()
	if #screens < 2 then
		return
	end
	local currentId = win:screen():id()
	local currentIndex = 1
	for i, screen in ipairs(screens) do
		if screen:id() == currentId then
			currentIndex = i
			break
		end
	end
	local targetIndex = ((currentIndex - 1 + offset) % #screens) + 1
	moveToScreenAndMaximize(win, screens[targetIndex])
end

local function moveToDisplayIndex(win, index)
	local screens = sortedScreens()
	local target = screens[index]
	if target and target:id() ~= win:screen():id() then
		moveToScreenAndMaximize(win, target)
	end
end

local actions = {
	["left-half"] = cycleLeft,
	["right-half"] = cycleRight,
	["top-half"] = cycleTop,
	["bottom-half"] = cycleBottom,

	["top-left"] = function(win)
		local f = win:frame()
		local screen = win:screen():frame()
		f.x = screen.x
		f.y = screen.y
		f.w = screen.w / 2
		f.h = screen.h / 2
		win:setFrame(f)
	end,

	["top-right"] = function(win)
		local f = win:frame()
		local screen = win:screen():frame()
		f.x = screen.x + screen.w / 2
		f.y = screen.y
		f.w = screen.w / 2
		f.h = screen.h / 2
		win:setFrame(f)
	end,

	["bottom-left"] = function(win)
		local f = win:frame()
		local screen = win:screen():frame()
		f.x = screen.x
		f.y = screen.y + screen.h / 2
		f.w = screen.w / 2
		f.h = screen.h / 2
		win:setFrame(f)
	end,

	["bottom-right"] = function(win)
		local f = win:frame()
		local screen = win:screen():frame()
		f.x = screen.x + screen.w / 2
		f.y = screen.y + screen.h / 2
		f.w = screen.w / 2
		f.h = screen.h / 2
		win:setFrame(f)
	end,

	["maximize"] = function(win)
		win:setFrame(win:screen():frame())
	end,

	["center"] = function(win)
		-- Center inside the usable screen frame rather than fullFrame
		local f = win:frame()
		local screen = win:screen():frame()
		f.x = screen.x + (screen.w - f.w) / 2
		f.y = screen.y + (screen.h - f.h) / 2
		win:setFrame(f)
	end,

	["restore"] = function(win)
		local screen = win:screen():frame()
		local f = win:frame()
		f.w = screen.w * 0.6
		f.h = screen.h * 0.6
		f.x = screen.x + (screen.w - f.w) / 2
		f.y = screen.y + (screen.h - f.h) / 2
		win:setFrame(f)
	end,

	["wider"] = function(win)
		local screen = win:screen():frame()
		resizeFromBottomRight(win, screen.w * 0.05, 0)
	end,

	["narrower"] = function(win)
		local screen = win:screen():frame()
		resizeFromBottomRight(win, screen.w * -0.05, 0)
	end,

	["taller"] = function(win)
		local screen = win:screen():frame()
		resizeFromBottomRight(win, 0, screen.h * 0.05)
	end,

	["shorter"] = function(win)
		local screen = win:screen():frame()
		resizeFromBottomRight(win, 0, screen.h * -0.05)
	end,

	["side-toggle"] = function(win)
		local f = win:frame()
		local screen = win:screen():frame()

		if screen.h > screen.w then
			local centerY = screen.y + (screen.h - f.h) / 2
			local bottomY = screen.y + screen.h - f.h

			if approxEqual(f.y, screen.y) then
				-- top -> middle
				f.y = centerY
			elseif approxEqual(f.y, centerY) then
				-- middle -> bottom
				f.y = bottomY
			else
				-- bottom or other -> top
				f.y = screen.y
			end
		else
			local centerX = screen.x + (screen.w - f.w) / 2
			local rightX = screen.x + screen.w - f.w

			if approxEqual(f.x, screen.x) then
				-- left -> center
				f.x = centerX
			elseif approxEqual(f.x, centerX) then
				-- center -> right
				f.x = rightX
			else
				-- right or other -> left
				f.x = screen.x
			end
		end
		win:setFrame(f)
	end,

	["next-display"] = function(win)
		moveToDisplayOffset(win, 1)
	end,

	["previous-display"] = function(win)
		moveToDisplayOffset(win, -1)
	end,

	["display-1"] = function(win)
		moveToDisplayIndex(win, 1)
	end,

	["display-2"] = function(win)
		moveToDisplayIndex(win, 2)
	end,

	["display-3"] = function(win)
		moveToDisplayIndex(win, 3)
	end,

	["toggle-fullscreen"] = function(win)
		win:toggleFullScreen()
	end,

	["close"] = function(win)
		win:close()
	end,
}

-- Move the pointer to the center of the focused window
local function centerMouse()
	-- Delay briefly so focus has settled
	hs.timer.doAfter(0.05, function()
		local win = hs.window.focusedWindow()
		if win then
			local frame = win:frame()
			local center = hs.geometry.rectMidPoint(frame)
			hs.mouse.absolutePosition(center)
		end
	end)
end

-- Focus an app, center the pointer on its window, then apply the input-source policy
function M.focusApp(name)
	if not hs.application.launchOrFocus(name) then
		hs.alert.show("✗ 无法打开应用: " .. name, 2)
		return
	end
	-- Delay briefly so focus has settled
	hs.timer.doAfter(0.05, function()
		local win = hs.window.focusedWindow()
		if win then
			hs.mouse.absolutePosition(hs.geometry.rectMidPoint(win:frame()))
		end
		inputSource.applyForApp(hs.application.frontmostApplication())
	end)
end

function M.init()
	-- Window actions: hammerspoon://window?action=...
	hs.urlevent.bind("window", function(eventName, params)
		local action = params.action
		if action and actions[action] then
			local win = hs.window.focusedWindow()
			if win then
				actions[action](win)
				centerMouse()
			end
		end
	end)

	-- App launch: hammerspoon://app?name=<application name>
	hs.urlevent.bind("app", function(eventName, params)
		if params.name and params.name ~= "" then
			M.focusApp(params.name)
		end
	end)

	-- Reload configuration: hammerspoon://reload
	hs.urlevent.bind("reload", function()
		hs.reload()
	end)
end

return M

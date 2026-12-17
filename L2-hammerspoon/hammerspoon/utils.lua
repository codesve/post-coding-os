-- Utility helpers module

local inputSource = require("input_source")
local dock = require("dock")

local M = {}

-- Copy the frontmost application bundle ID
local function copyBundleID()
	local app = hs.application.frontmostApplication()
	if app then
		local bundleID = app:bundleID()
		hs.pasteboard.setContents(bundleID)
		hs.alert.show(bundleID .. " (已复制)")
	end
end

-- Copy the frontmost application name
local function copyAppName()
	local app = hs.application.frontmostApplication()
	if app then
		local path = app:path()
		local name = nil

		if path then
			-- Prefer the .app bundle name from the path
			name = path:match("([^/]+)%.app$")
		end

		-- Fall back to app:name() when path parsing fails
		if not name then
			name = app:name()
		end

		hs.pasteboard.setContents(name)
		hs.alert.show(name .. " (已复制)")
	end
end

-- Live keypress display using a persistent canvas
local keyTap = nil
local keyCanvas = nil
local keyFlagsTap = nil

local function toggleShowKeyPress()
	if keyTap then
		-- Turn the overlay off
		keyTap:stop()
		keyTap = nil
		if keyFlagsTap then
			keyFlagsTap:stop()
			keyFlagsTap = nil
		end
		if keyCanvas then
			keyCanvas:delete()
			keyCanvas = nil
		end
		hs.alert.show("显示按键: 已关闭", 0.5)
	else
		-- Turn the overlay on
		-- Create the canvas anchored to the bottom-right corner
		local mainScreen = hs.screen.mainScreen()
		local screenFrame = mainScreen:frame()
		local canvasW, canvasH = 300, 80
		local margin = 20

		keyCanvas = hs.canvas.new({
			x = screenFrame.x + screenFrame.w - canvasW - margin,
			y = screenFrame.y + screenFrame.h - canvasH - margin,
			w = canvasW,
			h = canvasH
		})

		-- Canvas elements: background rectangle and text
		keyCanvas[1] = {
			type = "rectangle",
			action = "fill",
			fillColor = { black = 1, alpha = 0.6 },
			roundedRectRadii = { xRadius = 10, yRadius = 10 },
		}
		keyCanvas[2] = {
			type = "text",
			text = "等待按键...",
			textSize = 40,
			textColor = { white = 1, alpha = 1 },
			textAlignment = "center",
			frame = { x = "0%", y = "15%", w = "100%", h = "100%" }
		}

		keyCanvas:behavior(hs.canvas.windowBehaviors.canJoinAllSpaces)
		keyCanvas:show()

		local function buildModStr(flags)
			local s = ""
			if flags.cmd then s = s .. "⌘" end
			if flags.ctrl then s = s .. "⌃" end
			if flags.alt then s = s .. "⌥" end
			if flags.shift then s = s .. "⇧" end
			return s
		end

		-- Listen for keyDown events, including normal and function keys
		keyTap = hs.eventtap.new({ hs.eventtap.event.types.keyDown }, function(event)
			local flags = event:getFlags()
			local character = hs.keycodes.map[event:getKeyCode()] or ""
			local displayStr = buildModStr(flags) .. character:upper()
			if displayStr ~= "" then
				keyCanvas[2].text = displayStr
			end
			return false
		end)

		-- Track modifier-only presses and releases via flagsChanged
		local flagsTap = hs.eventtap.new({ hs.eventtap.event.types.flagsChanged }, function(event)
			local flags = event:getFlags()
			local modStr = buildModStr(flags)
			keyCanvas[2].text = modStr ~= "" and modStr or "等待按键..."
			return false
		end)

		keyTap:start()
		keyFlagsTap = flagsTap
		keyFlagsTap:start()
		hs.alert.show("显示按键: 已开启", 0.5)
	end
end

-- Toggle displayIdle and system sleep assertions together
local function toggleLidSleep()
	local currentSystem = hs.caffeinate.get("system")
	local currentDisplay = hs.caffeinate.get("displayIdle")
	local newState = not (currentSystem or currentDisplay)
	hs.caffeinate.set("system", newState, true)
	hs.caffeinate.set("displayIdle", newState, true)

	if newState then
		hs.alert.show("🔒☕️ 防休眠：已开启\n(屏幕与合盖均不休眠)")
	else
		hs.alert.show("💤 防休眠：已关闭\n(屏幕与合盖正常休眠)")
	end
end

local previousShutdown
local shutdown
local initialized = false

function M.stop()
	if keyTap then
		pcall(keyTap.stop, keyTap)
		keyTap = nil
	end
	if keyFlagsTap then
		pcall(keyFlagsTap.stop, keyFlagsTap)
		keyFlagsTap = nil
	end
	if keyCanvas then
		pcall(keyCanvas.delete, keyCanvas)
		keyCanvas = nil
	end
	if dock and dock.stop then pcall(dock.stop, dock) end
	if hs.urlevent and hs.urlevent.bind then
		for _, eventName in ipairs({
			"toggle-dock", "copy-bundle-id", "copy-app-name", "toggle-lid-sleep",
			"switch-to-english", "switch-to-chinese", "toggle-show-keypress",
		}) do
			hs.urlevent.bind(eventName, nil)
		end
	end
	if shutdown and hs.shutdownCallback == shutdown then
		hs.shutdownCallback = previousShutdown
	end
	initialized = false
end

function M.init()
	if initialized then return end
	initialized = true
	-- Enable sleep assertions on startup; Tab + H + Z toggles them off.
	hs.caffeinate.set("system", true, true)
	hs.caffeinate.set("displayIdle", true, true)
	dock.init()

	hs.urlevent.bind("toggle-dock", function()
		dock.toggle()
	end)

	-- URL scheme: hammerspoon://copy-bundle-id
	hs.urlevent.bind("copy-bundle-id", function()
		copyBundleID()
	end)

	-- URL scheme: hammerspoon://copy-app-name
	hs.urlevent.bind("copy-app-name", function()
		copyAppName()
	end)

	-- URL scheme: hammerspoon://toggle-lid-sleep
	hs.urlevent.bind("toggle-lid-sleep", function()
		toggleLidSleep()
	end)

	-- URL scheme: hammerspoon://switch-to-english
	hs.urlevent.bind("switch-to-english", function()
		inputSource.switchToEnglish()
	end)

	-- URL scheme: hammerspoon://switch-to-chinese
	hs.urlevent.bind("switch-to-chinese", function()
		inputSource.switchToChinese()
	end)

	-- URL scheme: hammerspoon://toggle-show-keypress
	hs.urlevent.bind("toggle-show-keypress", function()
		toggleShowKeyPress()
	end)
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

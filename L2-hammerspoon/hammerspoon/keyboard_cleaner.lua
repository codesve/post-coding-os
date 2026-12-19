-- Keyboard cleaning/lock mode
-- Triggered via hammerspoon://clean-keyboard (Karabiner: Tab + H + C):
-- 1. Select the Karabiner-Elements Clean profile, disabling shortcuts, launches, and remaps.
-- 2. Quit Mouseless gracefully to release its grid and event tap handles.
-- 3. Swallow keyDown, keyUp, flagsChanged, and systemDefined events.
-- 4. Unlock by pressing three spread-out keys together (Esc + Space + Return).

local M = {}

local isLocked = false
local tap = nil
local hudCanvas = nil
local pressedKeys = {}
local wasMouselessRunning = false
local profileTask = nil
local profileToken = nil

-- ============================================================================
-- Configuration
-- ============================================================================

-- Unlock chord definition: keycodes and display names.
-- Three physically spread keys reduce accidental unlocks while wiping the keyboard.
local UNLOCK_KEYS = {
	[53] = { name = "Esc", position = "左上角" },
	[49] = { name = "Space", position = "中下方" },
	[36] = { name = "Return", position = "右侧" },
}

-- ============================================================================
-- External service coordination (Karabiner and Mouseless)
-- ============================================================================

local KARABINER_CLI = "/Library/Application Support/org.pqrs/Karabiner-Elements/bin/karabiner_cli"
local MOUSELESS_BUNDLE_ID = "net.sonuscape.mouseless"
local RECOVERY_KEY = "keyboardCleanerRecovery"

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

local function finishProfileTask(token, terminate)
	if not token or profileToken ~= token then return end
	local task = profileTask
	profileTask, profileToken = nil, nil
	clearTaskCallback(task)
	if terminate and task then pcall(task.terminate, task) end
end

local function completeProfileTask(token, profileName, exitCode, stderr, onDone)
	if profileToken ~= token then return end
	local current = profileTask
	profileTask, profileToken = nil, nil
	clearTaskCallback(current)
	if exitCode ~= 0 then
		hs.alert.show("✗ Karabiner 切换至 " .. profileName .. " 失败: " .. (stderr or ""), 3)
		if onDone then onDone(false) end
		return
	end
	if onDone then onDone(true) end
end

local function readRecovery()
	if not hs.settings or not hs.settings.get then return nil end
	local saved = hs.settings.get(RECOVERY_KEY)
	if type(saved) == "table" and saved.restoreDefault == true then
		return { restoreDefault = true, reopenMouseless = saved.reopenMouseless == true }
	end
	return nil
end

local function saveRecovery(reopenMouseless)
	if not hs.settings or not hs.settings.set then return end
	hs.settings.set(RECOVERY_KEY, { restoreDefault = true, reopenMouseless = reopenMouseless == true })
end

local function clearRecovery()
	if not hs.settings then return end
	if hs.settings.clear then
		pcall(hs.settings.clear, RECOVERY_KEY)
	else
		pcall(hs.settings.set, RECOVERY_KEY, nil)
	end
end

local function reopenMouseless()
	if not hs.application or not hs.application.open then return false end
	local ok, opened = pcall(hs.application.open, MOUSELESS_BUNDLE_ID)
	return ok and opened ~= nil and opened ~= false
end

local function completeRecovery(reopen)
	if reopen and not reopenMouseless() then
		hs.alert.show("✗ 无法重新打开 Mouseless，将在下次重载重试", 3)
		return false
	end
	clearRecovery()
	return true
end

-- Select a Karabiner profile asynchronously and call onDone(success)
local function setKarabinerProfile(profileName, onDone)
	if profileToken then finishProfileTask(profileToken, true) end
	if not isExecutableFile(KARABINER_CLI) then
		hs.alert.show("✗ 无法启动 karabiner_cli: " .. KARABINER_CLI, 3)
		if onDone then onDone(false) end
		return
	end
	local token = {}
	local task = hs.task.new(KARABINER_CLI, function(exitCode, _, stderr)
		completeProfileTask(token, profileName, exitCode, stderr, onDone)
	end, { "--select-profile", profileName })
	if not task then
		hs.alert.show("✗ 无法启动 karabiner_cli: " .. KARABINER_CLI, 3)
		if onDone then onDone(false) end
		return
	end
	profileTask, profileToken = task, token
	if not task:start() then
		if profileToken == token then profileTask, profileToken = nil, nil end
		releaseFailedTask(task)
		hs.alert.show("✗ 无法启动 karabiner_cli: " .. KARABINER_CLI, 3)
		if onDone then onDone(false) end
	end
end

local function checkIsMouselessRunning()
	local apps = hs.application.applicationsForBundleID(MOUSELESS_BUNDLE_ID)
	return apps ~= nil and #apps > 0
end

local function handleMouselessBeforeLock()
	if not wasMouselessRunning then return end
	-- Quit cleanly so macOS unregisters the event tap and internal state.
	for _, app in ipairs(hs.application.applicationsForBundleID(MOUSELESS_BUNDLE_ID) or {}) do
		app:kill()
	end
end

local function restoreDefault(recovery)
	local reopen = recovery.reopenMouseless == true
	setKarabinerProfile("Default", function(ok)
		if not ok then return end
		completeRecovery(reopen)
	end)
end

local function resumeRecovery()
	local recovery = readRecovery()
	if not recovery then return end
	restoreDefault(recovery)
end

-- ============================================================================
-- HUD rendered with hs.canvas
-- ============================================================================

local function updateHud()
	if not hudCanvas then
		return
	end

	-- Format the unlock key indicators
	local keyIndicators = {}
	for code, info in pairs(UNLOCK_KEYS) do
		local isPressed = pressedKeys[code] == true
		local statusIcon = isPressed and "●" or "○"
		table.insert(keyIndicators, string.format("[%s %s (%s)]", statusIcon, info.name, info.position))
	end
	table.sort(keyIndicators)
	local statusStr = table.concat(keyIndicators, "   ")

	hudCanvas[4].text = statusStr
end

local function showHud()
	if hudCanvas then
		hudCanvas:delete()
		hudCanvas = nil
	end

	local screen = hs.screen.mainScreen()
	local frame = screen:frame()
	local w, h = 540, 200
	local x = frame.x + (frame.w - w) / 2
	local y = frame.y + (frame.h - h) / 2

	hudCanvas = hs.canvas.new({ x = x, y = y, w = w, h = h })

	-- Background rounded rectangle
	hudCanvas[1] = {
		type = "rectangle",
		action = "fillAndStroke",
		fillColor = { red = 0.08, green = 0.09, blue = 0.13, alpha = 0.95 },
		strokeColor = { red = 0.35, green = 0.55, blue = 0.95, alpha = 0.9 },
		strokeWidth = 2,
		roundedRectRadii = { xRadius = 16, yRadius = 16 },
	}

	-- Title text
	hudCanvas[2] = {
		type = "text",
		text = "🧹 键盘清洁模式（已锁定）",
		textSize = 22,
		textColor = { red = 1.0, green = 1.0, blue = 1.0, alpha = 1.0 },
		textAlignment = "center",
		frame = { x = "0%", y = "14%", w = "100%", h = "25%" },
	}

	-- Instructions
	hudCanvas[3] = {
		type = "text",
		text = "已拦截全键盘与 Fn 键，Mouseless 已暂退\n同时按下以下 3 个按键即可解锁恢复：",
		textSize = 14,
		textColor = { red = 0.75, green = 0.78, blue = 0.85, alpha = 1.0 },
		textAlignment = "center",
		frame = { x = "0%", y = "40%", w = "100%", h = "30%" },
	}

	-- Live key state row
	hudCanvas[4] = {
		type = "text",
		text = "",
		textSize = 15,
		textColor = { red = 0.31, green = 0.98, blue = 0.48, alpha = 1.0 },
		textAlignment = "center",
		frame = { x = "0%", y = "74%", w = "100%", h = "20%" },
	}

	hudCanvas:level(hs.canvas.windowLevels.overlay)
	hudCanvas:behavior(hs.canvas.windowBehaviors.canJoinAllSpaces)
	hudCanvas:show()

	updateHud()
end

local function hideHud()
	if hudCanvas then
		hudCanvas:delete()
		hudCanvas = nil
	end
end

-- ============================================================================
-- Lock and unlock logic
-- ============================================================================

local function checkUnlockCondition()
	for code, _ in pairs(UNLOCK_KEYS) do
		if not pressedKeys[code] then
			return false
		end
	end
	return true
end

local function unlockKeyboard()
	if tap then
		tap:stop()
		tap = nil
	end

	isLocked = false
	pressedKeys = {}
	hideHud()

	-- Restore the Karabiner Default profile, then reopen Mouseless.
	-- The recovery marker persists until the async task succeeds and is retried after reload.
	local recovery = readRecovery()
	local reopen = wasMouselessRunning or (recovery and recovery.reopenMouseless) or false
	wasMouselessRunning = false
	saveRecovery(reopen)
	setKarabinerProfile("Default", function(ok)
		if not ok then return end
		completeRecovery(reopen)
	end)

	-- Unlock sound and alert
	local sound = hs.sound.getByName("Hero")
	if sound then
		sound:play()
	end
	hs.alert.show("🟢 键盘已恢复可用 (Karabiner & Mouseless 已同步就绪)", 2)
end

local function lockKeyboard()
	if isLocked then
		return
	end

	isLocked = true
	pressedKeys = {}

	-- Persist recovery intent first so reload or quit still restores Default and Mouseless.
	local previousRecovery = readRecovery()
	local running = checkIsMouselessRunning()
	wasMouselessRunning = running
	local reopen = running or (previousRecovery and previousRecovery.reopenMouseless) or false
	saveRecovery(reopen)

	-- Switch Karabiner to the Clean profile, disabling shortcuts, Fn keys, and scripts.
	setKarabinerProfile("Clean")

	-- Quit Mouseless gracefully to release event-tap hooks.
	handleMouselessBeforeLock()

	-- Show the HUD
	showHud()

	-- Lock sound
	local sound = hs.sound.getByName("Blow")
	if sound then
		sound:play()
	end

	-- Listen for and swallow keyboard, modifier, and media key events.
	tap = hs.eventtap.new({
		hs.eventtap.event.types.keyDown,
		hs.eventtap.event.types.keyUp,
		hs.eventtap.event.types.flagsChanged,
		hs.eventtap.event.types.systemDefined,
	}, function(event)
		local eventType = event:getType()
		local keyCode = event:getKeyCode()

		if keyCode then
			if eventType == hs.eventtap.event.types.keyDown then
				pressedKeys[keyCode] = true
				updateHud()

				-- Check the three-key unlock chord
				if checkUnlockCondition() then
					unlockKeyboard()
					return true
				end
			elseif eventType == hs.eventtap.event.types.keyUp then
				pressedKeys[keyCode] = nil
				updateHud()
			end
		end

		-- Swallow every event, including modifiers, Fn keys, and media keys.
		return true
	end)

	tap:start()
end

-- ============================================================================
-- Module initialization and bindings
-- ============================================================================

local previousShutdown
local shutdown
local initialized = false

function M.stop()
	if profileToken then finishProfileTask(profileToken, true) end
	if tap then
		pcall(tap.stop, tap)
		tap = nil
	end
	hideHud()
	pressedKeys = {}
	isLocked = false
	wasMouselessRunning = false
	if hs.urlevent and hs.urlevent.bind then hs.urlevent.bind("clean-keyboard", nil) end
	if shutdown and hs.shutdownCallback == shutdown then
		hs.shutdownCallback = previousShutdown
	end
	initialized = false
end

function M.init()
	if initialized then return end
	initialized = true
	-- URL scheme: hammerspoon://clean-keyboard
	hs.urlevent.bind("clean-keyboard", function()
		lockKeyboard()
	end)
	if not shutdown then
		previousShutdown = hs.shutdownCallback
		shutdown = function()
			M.stop()
			if previousShutdown then previousShutdown() end
		end
	end
	if hs.shutdownCallback ~= shutdown then hs.shutdownCallback = shutdown end
	resumeRecovery()
end

return M

-- Input source module: single implementation shared by URL events, app focus, and the cheatsheet

local M = {}

M.ENGLISH = "com.apple.keylayout.ABC"
M.CHINESE = "com.tencent.inputmethod.wetype.pinyin"

-- Keep the current input source in these apps; switch all others to English
local KEEP_INPUT_SOURCE_BUNDLE_IDS = {
	["com.tencent.xinWeChat"] = true,
	["com.larksuite.larkApp"] = true,
	["com.tencent.qq"] = true,
}

-- Refresh the frontmost app input context with a harmless Right Control flags event
local function refreshInputContext()
	-- Use hardware keycode 62 (Right Control) to avoid layout-dependent key names
	local evDown = hs.eventtap.event.newKeyEvent({ "ctrl" }, 62, true)
	local evUp = hs.eventtap.event.newKeyEvent({}, 62, false)
	if evDown and evUp then
		evDown:post()
		evUp:post()
	end
end

-- Switch away and back so macOS rebinds the input source for the frontmost window
local function switchTo(target, other)
	if hs.keycodes.currentSourceID() == target then
		-- Already on the target source: just refresh to avoid redundant flapping
		refreshInputContext()
		return
	end

	hs.keycodes.currentSourceID(other)
	hs.timer.doAfter(0.015, function()
		hs.keycodes.currentSourceID(target)
		hs.timer.doAfter(0.015, function()
			if hs.keycodes.currentSourceID() ~= target then
				hs.keycodes.currentSourceID(target)
			end
			refreshInputContext()
		end)
	end)
end

function M.switchToEnglish()
	switchTo(M.ENGLISH, M.CHINESE)
end

function M.switchToChinese()
	switchTo(M.CHINESE, M.ENGLISH)
end

-- Apply the per-app policy: keep chat apps unchanged, switch others to English
function M.applyForApp(app)
	local bundleID = app and app:bundleID()
	if bundleID and KEEP_INPUT_SOURCE_BUNDLE_IDS[bundleID] then
		return
	end
	M.switchToEnglish()
end

return M

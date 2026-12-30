-- Command+1–9 switches Bots in the foreground Orca window.
local M = {}
local bundleID = "com.stablyai.orca"
local focusChat = nil
local maccyBundleID = "org.p0deje.Maccy"
local verificationDelay = 0.20
local verificationNanos = verificationDelay * 1e9
local MAX_ERROR_DETAIL_LENGTH = 160
local MAX_REDACT_SCAN_CHARS = 2048
local AX_SCAN_DEADLINE_NS = 250e6
local AGENT_SESSION_ENV = "ORCA_AGENT_SESSION_ID"
local maccyAppEvents = {
	"AXWindowCreated", "AXFocusedWindowChanged", "AXMainWindowChanged",
	"AXFocusedUIElementChanged", "AXApplicationActivated", "AXApplicationDeactivated",
	"AXApplicationHidden", "AXApplicationShown",
}
local maccyWindowEvents = {
	"AXUIElementDestroyed", "AXWindowMiniaturized", "AXWindowDeminiaturized",
}

local function stopWatcher(watcher)
	if watcher and watcher.stop then pcall(watcher.stop, watcher) end
end

local function appPid(app)
	if not app or not app.pid then return nil end
	local ok, pid = pcall(function() return app:pid() end)
	if ok then return pid end
end

local function appBundleID(app)
	if not app or not app.bundleID then return nil end
	local ok, id = pcall(function() return app:bundleID() end)
	if ok then return id end
end

local function isMaccyPanelWindow(window)
	if not window then return false end
	local okApp, app = pcall(function() return window:application() end)
	if not okApp or not app then return nil end
	local okBundle, id = pcall(function() return app:bundleID() end)
	if not okBundle or not id then return nil end
	if id ~= maccyBundleID then return false end
	local okVisible, visible = pcall(function() return window:isVisible() end)
	if not okVisible or visible == nil then return nil end
	if not visible then return false end
	local okRole, role = pcall(function() return window:role() end)
	if not okRole or not role then return nil end
	if role ~= "AXWindow" then return false end
	local okSubrole, subrole = pcall(function() return window:subrole() end)
	if not okSubrole or not subrole then return nil end
	if subrole ~= "AXSystemDialog" then return false end
	local okStandard, standard = pcall(function() return window:isStandard() end)
	if not okStandard or standard == nil then return nil end
	return not standard
end

local function maccyApplications()
	if not hs or not hs.application or not hs.application.applicationsForBundleID then
		return {}, false
	end
	local okApps, apps = pcall(hs.application.applicationsForBundleID, maccyBundleID)
	if not okApps or type(apps) ~= "table" then return {}, false end
	return apps, true
end

local function maccyPanelVisible(strict)
	local apps, known = maccyApplications()
	if strict and not known then error("无法确认 Maccy 状态") end
	for _, app in ipairs(apps) do
		local okWindows, windows = pcall(function() return app:allWindows() end)
		if okWindows and type(windows) == "table" then
			for _, window in ipairs(windows) do
				local panel = isMaccyPanelWindow(window)
				if panel then return true end
				if strict and panel == nil then error("无法确认 Maccy 面板状态") end
			end
		elseif strict then
			error("无法读取 Maccy 窗口")
		end
	end
	return false
end

local function attr(element, name)
	local value, err = element:attributeValue(name)
	if err and err ~= "Attribute is not supported by target" then error(err) end
	return value
end

local function isBotRowClasses(classes)
	return type(classes) == "table" and (
		hs.fnutils.contains(classes, "group/bot-row")
		or hs.fnutils.contains(classes, "group/row-end")
	)
end

local function isBotRow(element)
	return isBotRowClasses(attr(element, "AXDOMClassList"))
end

local function frame(element)
	local rect = attr(element, "AXFrame")
	if type(rect) == "table" and rect.w > 0 and rect.h > 0 then
		return rect
	end
end

local function sameFrame(a, b)
	return a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h
end

local function contains(rect, point)
	return point.x >= rect.x and point.x < rect.x + rect.w
		and point.y >= rect.y and point.y < rect.y + rect.h
end

local function foregroundWindow()
	local okApp, app = pcall(function() return hs.application.frontmostApplication() end)
	if not okApp or not app then return end
	local okBundle, appBundle = pcall(function() return app:bundleID() end)
	if not okBundle or appBundle ~= bundleID then return end
	local okWindow, window = pcall(function() return app:focusedWindow() end)
	if not okWindow or not window then return end
	local okStandard, standard = pcall(function() return window:isStandard() end)
	if not okStandard or not standard then return end
	local okId, id = pcall(function() return window:id() end)
	if not okId or not id then return end
	local okFrame, rect = pcall(function() return window:frame() end)
	if not okFrame or type(rect) ~= "table" then return end
	if type(rect.x) ~= "number" or type(rect.y) ~= "number"
		or type(rect.w) ~= "number" or type(rect.h) ~= "number"
		or rect.w <= 0 or rect.h <= 0 then
		return
	end
	local okPid, pid = pcall(function() return app:pid() end)
	if not okPid or not pid then return end
	return {
		app = app,
		pid = pid,
		id = id,
		frame = { x = rect.x, y = rect.y, w = rect.w, h = rect.h },
		window = window,
	}
end

local function sameWindow(a, b)
	return a and b and a.pid == b.pid and a.id == b.id
end

local function stillFocused(context)
	local current = foregroundWindow()
	if not sameWindow(context, current) or not sameFrame(context.frame, current.frame) then return false end
	local ok, frontmost = pcall(function() return context.app:isFrontmost() end)
	return ok and frontmost == true
end

local function isBotList(element)
	-- The search results use the same scrollbar class without "relative".
	local classes = attr(element, "AXDOMClassList")
	return type(classes) == "table" and hs.fnutils.contains(classes, "bot-sidebar-scrollbar")
		and hs.fnutils.contains(classes, "relative") and attr(element, "AXRole") == "AXGroup"
end

local function isChatPane(element)
	local classes = attr(element, "AXDOMClassList")
	return type(classes) == "table" and hs.fnutils.contains(classes, "bg-chat-pane")
end

local function findBotList(window)
	local remaining = 800
	local deadline = hs.timer.absoluteTime() + 120e6
	local function search(element, depth)
		if depth > 35 or remaining == 0 or hs.timer.absoluteTime() >= deadline then return end
		remaining = remaining - 1
		if isBotList(element) then return element end
		for _, child in ipairs(attr(element, "AXChildren") or {}) do
			local list = search(child, depth + 1)
			if list then return list end
		end
	end
	return search(window, 0)
end

local function rowInUniqueBotList(window, row)
	local seen, lists, found, remaining = {}, 0, false, 4000
	local deadline = hs.timer.absoluteTime() + 250e6
	local function search(element, depth, inList)
		if not element or depth > 128 or remaining <= 0 or hs.timer.absoluteTime() >= deadline
			or seen[element] then error("invalid bot list tree") end
		seen[element] = true
		remaining = remaining - 1
		if not element.isValid or element:isValid() ~= true then error("invalid bot list node") end
		if isBotList(element) then
			lists = lists + 1
			if lists > 1 then error("multiple bot lists") end
			inList = true
		end
		if inList and element == row then found = true end
		-- Chat history can be arbitrarily deep and never contains the Bot list.
		if not inList and isChatPane(element) then return end
		local children = attr(element, "AXChildren")
		if children ~= nil and type(children) ~= "table" then error("invalid bot list children") end
		for _, child in ipairs(children or {}) do search(child, depth + 1, inList) end
	end
	local ok = pcall(search, window, 0, false)
	if not ok or hs.timer.absoluteTime() >= deadline then return false end
	return lists == 1 and found
end

local function notifyFocusChat(context, confirm, syncConfirm)
	local callback = focusChat
	if type(callback) ~= "function" then return false end
	local ok, result = pcall(callback, context, confirm, syncConfirm)
	return ok and result == true
end

function M.setFocusChat(callback)
	if callback ~= nil and type(callback) ~= "function" then return false end
	focusChat = callback
	return true
end

local function targetRow(list, index)
	local viewport = frame(list)
	if not viewport then return end
	local count = 0
	local function findRow(element, depth)
		if attr(element, "AXRole") ~= "AXGroup" then return end
		if depth > 12 then error("Unexpected nesting in Orca's Bots list") end
		if isBotRow(element) then
			count = count + 1
			if count == index then return element end
		else
			for _, child in ipairs(attr(element, "AXChildren") or {}) do
				local row = findRow(child, depth + 1)
				if row then return row end
			end
		end
	end

	-- Orca virtualizes the list. A clipped start or a gap can hide earlier
	-- entries from AX, so we only number a continuous prefix from the top.
	local bottom = viewport.y
	for i, entry in ipairs(attr(list, "AXChildren") or {}) do
		local rect = frame(entry)
		local allowedGap = i == 1 and 1 or 8
		if not rect or rect.y < bottom - 1 or rect.y > bottom + allowedGap then return end
		bottom = rect.y + rect.h
		local row = findRow(entry, 0)
		if row then
			local rowFrame = frame(row)
			if not rowFrame or not row:isValid() or attr(row, "AXEnabled") ~= true then return end
			local point = { x = rowFrame.x + rowFrame.w / 2, y = rowFrame.y + rowFrame.h / 2 }
			if contains(viewport, point) then return row, point end
			return
		end
	end
end

local function selected(row)
	local classes = attr(row, "AXDOMClassList")
	if not isBotRowClasses(classes) then return end
	-- Orca 1.4.280 leaves AXSelected false. Its Bot row only adds the
	-- hover class when the row is inactive.
	return attr(row, "AXSelected") == true or not hs.fnutils.contains(classes, "worktree-sidebar-card-hover")
end

local function rowConfirmation(context, row)
	local function sync()
		local ok, valid, window = pcall(function()
			if not stillFocused(context) or not row or not row.isValid or row:isValid() ~= true then
				return false
			end
			if selected(row) ~= true then return false end
			local currentWindow = hs.axuielement.windowElement(context.window)
			if not currentWindow then return false end
			local rowWindow = attr(row, "AXWindow")
			if rowWindow ~= nil and rowWindow ~= currentWindow then return false end
			return true, currentWindow
		end)
		return ok and valid == true, window
	end
	local function full()
		local ok, confirmed = pcall(function()
			local valid, window = sync()
			if not valid then return false end
			if not rowInUniqueBotList(window, row) then return false end
			local validAfter, windowAfter = sync()
			if not validAfter or windowAfter ~= window then return false end
			if not rowInUniqueBotList(windowAfter, row) then return false end
			local validFinal, windowFinal = sync()
			return validFinal and windowFinal == windowAfter
		end)
		return ok and confirmed == true
	end
	return full, sync
end

local function focusSelectedRow(context, row)
	if type(focusChat) ~= "function" then return false end
	local confirm, sync = rowConfirmation(context, row)
	if not confirm() then return false end
	return notifyFocusChat(context, confirm, sync)
end

local function hitMatches(point, row, window)
	local hit = hs.axuielement.systemElementAtPosition(point)
	if not hit or attr(hit, "AXWindow") ~= window then return false end
	for _ = 1, 16 do
		if hit == row then return true end
		local role = attr(hit, "AXRole")
		if role ~= "AXGroup" and role ~= "AXStaticText" then return false end
		local actions = hit:actionNames()
		if not actions or hs.fnutils.contains(actions, "AXPress") then return false end
		hit = attr(hit, "AXParent")
		if not hit then return false end
	end
	return false
end

local function click(context, window, row, point, deadline, shouldAbort)
	local function aborted()
		if deadline and hs.timer.absoluteTime() >= deadline then return true end
		if shouldAbort then
			local ok, stop = pcall(shouldAbort, point)
			if not ok or stop then return true end
		end
		return deadline and hs.timer.absoluteTime() >= deadline
	end
	if deadline and hs.timer.absoluteTime() >= deadline then return false, "scan_timeout" end
	if not contains(context.frame, point) then return end
	local buttons = hs.eventtap.checkMouseButtons()
	if not buttons then return end
	for _, pressed in pairs(buttons) do
		if pressed then return end
	end
	local event = hs.eventtap.event
	local down = event.newMouseEvent(event.types.leftMouseDown, point, {})
	local up = event.newMouseEvent(event.types.leftMouseUp, point, {})
	down:setProperty(event.properties.mouseEventClickState, 1)
	up:setProperty(event.properties.mouseEventClickState, 1)
	if not row:isValid() then return end
	if not hitMatches(point, row, window) then return end
	local pointer = hs.mouse.absolutePosition()
	if not stillFocused(context) then return end
	if aborted() then return false, "scan_timeout" end
	-- A validator may block on AX. Finish with a fresh system hit and
	-- foreground check, never another scan between them and mouse-down.
	if not row:isValid() or not hitMatches(point, row, window) then return end
	if not stillFocused(context) then return end
	if deadline and hs.timer.absoluteTime() >= deadline then return false, "scan_timeout" end

	local function restorePointer()
		local after = hs.mouse.absolutePosition()
		if math.abs(after.x - point.x) < 1 and math.abs(after.y - point.y) < 1
			and (after.x ~= pointer.x or after.y ~= pointer.y) then
			hs.mouse.absolutePosition(pointer)
		end
	end
	-- Post the pair through the system event stream; Orca 1.4.315 ignores
	-- app-targeted posts. Never send mouse-up unless mouse-down succeeded.
	local downPosted, downError = pcall(down.post, down)
	if not downPosted then
		restorePointer()
		error(downError)
	end
	local upPosted, upError = pcall(up.post, up)
	restorePointer()
	if not upPosted then error(upError) end
	return true
end

local function clearTaskCallback(task)
	if task and task.setCallback then pcall(task.setCallback, task, nil) end
end

local function releaseFailedTask(task)
	if not task then return end
	clearTaskCallback(task)
	if type(task) == "userdata" and debug and debug.getmetatable and debug.setmetatable then
		local ok, mt = pcall(debug.getmetatable, task)
		local gc = ok and type(mt) == "table" and mt.__gc
		if type(gc) == "function" and pcall(debug.setmetatable, task, nil) then
			pcall(gc, task)
		end
	end
end

local function trimmed(value)
	if type(value) ~= "string" then return nil end
	return value:match("^[ \t\r\n\f\v]*(.-)[ \t\r\n\f\v]*$")
end

local function classListHas(classes, token)
	return type(classes) == "table" and hs.fnutils.contains(classes, token)
end

local function normalizeAsciiWhitespace(value)
	local pieces, pendingSpace = {}, false
	for index = 1, #value do
		local byte = value:byte(index)
		if byte <= 0x20 or byte == 0x7F then
			if #pieces > 0 then pendingSpace = true end
		else
			if pendingSpace then
				pieces[#pieces + 1] = " "
				pendingSpace = false
			end
			pieces[#pieces + 1] = value:sub(index, index)
		end
	end
	return table.concat(pieces)
end

local function asciiLower(value)
	local pieces = {}
	for index = 1, #value do
		local byte = value:byte(index)
		if byte >= 65 and byte <= 90 then byte = byte + 32 end
		pieces[index] = string.char(byte)
	end
	return table.concat(pieces)
end

local function isAsciiWhitespaceByte(byte)
	return byte == 32 or (byte >= 9 and byte <= 13)
end

local function stripAnsiSequences(value)
	local text = value:gsub("\27%[[0-9;:?]*[ -/]*[@-~]", "")
	text = text:gsub("\27%][^\7\27]*\7", "")
	text = text:gsub("\27%][^\7\27]*\27\\", "")
	text = text:gsub("\27[@-_]", "")
	return text
end

local function isKeyByte(byte)
	return (byte >= 48 and byte <= 57)
		or (byte >= 65 and byte <= 90)
		or (byte >= 97 and byte <= 122)
		or byte == 95 or byte == 45
end

local function parseRedactionValue(lower, scan)
	if scan > #lower then return nil, nil end
	local quote = lower:sub(scan, scan)
	if lower:sub(scan, scan + 1) == '\\"' then return scan, #lower end
	if quote == '"' or quote == "'" then
		local index = scan + 1
		while index <= #lower do
			local char = lower:sub(index, index)
			if char == quote then return scan, index end
			index = index + (char == "\\" and 2 or 1)
		end
		return scan, #lower
	end
	local valueStart = scan
	local valueEnd = scan - 1
	while valueEnd < #lower do
		local index = valueEnd + 1
		local byte = lower:byte(index)
		local char = lower:sub(index, index)
		if byte <= 0x20 or char == "," or char == ";" or char == "{"
			or char == "}" or char == '"' or char == "'" then
			break
		end
		valueEnd = index
	end
	if valueEnd < valueStart then return nil, nil end
	return valueStart, valueEnd
end

local function redactAuthorization(value)
	local lower = asciiLower(value)
	local search = 1
	while true do
		local startAt = lower:find("authorization", search, true)
		if not startAt then return value end
		local scan = startAt + #"authorization"
		if lower:sub(scan, scan + 1) == '\\"' then scan = scan + 1 end
		local quote = lower:sub(scan, scan)
		if quote == '"' or quote == "'" then scan = scan + 1 end
		while scan <= #lower and isAsciiWhitespaceByte(lower:byte(scan)) do
			scan = scan + 1
		end
		local delimiter = lower:sub(scan, scan)
		if delimiter == ":" or delimiter == "=" then
			return value:sub(1, startAt - 1) .. "Authorization: [REDACTED]"
		end
		search = startAt + 1
	end
end

local function redactBearer(value)
	local lower = asciiLower(value)
	local out, position, cursor = {}, 1, 1
	while cursor <= #lower do
		local startAt, endAt = lower:find("bearer", cursor, true)
		if not startAt then break end
		local scan = endAt + 1
		local sawWhitespace = false
		while scan <= #lower and isAsciiWhitespaceByte(lower:byte(scan)) do
			sawWhitespace = true
			scan = scan + 1
		end
		if sawWhitespace then
			local valueStart, valueEnd = parseRedactionValue(lower, scan)
			if valueStart and valueEnd then
				out[#out + 1] = value:sub(position, startAt - 1)
				out[#out + 1] = "[REDACTED]"
				position = valueEnd + 1
				cursor = position
			else
				cursor = endAt + 1
			end
		else
			cursor = endAt + 1
		end
	end
	if #out == 0 then return value end
	out[#out + 1] = value:sub(position)
	return table.concat(out)
end

local function isSensitiveFlagKey(key)
	return key:find("token", 1, true) ~= nil
		or key:find("api_key", 1, true) ~= nil
		or key:find("api-key", 1, true) ~= nil
		or key:find("apikey", 1, true) ~= nil
end

local function redactCliFlags(value)
	local lower = asciiLower(value)
	local out, position, cursor = {}, 1, 1
	while cursor <= #lower do
		local startAt = lower:find("%-%-", cursor)
		if not startAt then break end
		local scan = startAt + 2
		while scan <= #lower and isKeyByte(lower:byte(scan)) do scan = scan + 1 end
		local key = lower:sub(startAt, scan - 1)
		if isSensitiveFlagKey(key) then
			local valueScan = scan
			while valueScan <= #lower and isAsciiWhitespaceByte(lower:byte(valueScan)) do
				valueScan = valueScan + 1
			end
			local delimiter = lower:sub(valueScan, valueScan)
			if delimiter == "=" or delimiter == ":" then
				valueScan = valueScan + 1
				while valueScan <= #lower and isAsciiWhitespaceByte(lower:byte(valueScan)) do
					valueScan = valueScan + 1
				end
			elseif valueScan == scan then
				valueScan = nil
			end
			local valueStart, valueEnd = nil, nil
			if valueScan then valueStart, valueEnd = parseRedactionValue(lower, valueScan) end
			if valueStart and valueEnd then
				out[#out + 1] = value:sub(position, startAt - 1)
				out[#out + 1] = "[REDACTED]"
				position = valueEnd + 1
				cursor = position
			else
				cursor = scan > startAt and scan or (startAt + 2)
			end
		else
			cursor = scan > startAt and scan or (startAt + 2)
		end
	end
	if #out == 0 then return value end
	out[#out + 1] = value:sub(position)
	return table.concat(out)
end

local function redactAssignments(value)
	local lower = asciiLower(value)
	local out, position, cursor = {}, 1, 1
	local keywords = { "token", "api_key", "api-key", "apikey" }
	while cursor <= #lower do
		local bestStart, bestEnd = nil, nil
		for _, keyword in ipairs(keywords) do
			local startAt, endAt = lower:find(keyword, cursor, true)
			if startAt and (not bestStart or startAt < bestStart
				or (startAt == bestStart and endAt > bestEnd)) then
				bestStart, bestEnd = startAt, endAt
			end
		end
		if not bestStart then break end
		local keyStart = bestStart
		while keyStart > 1 and isKeyByte(lower:byte(keyStart - 1)) do
			keyStart = keyStart - 1
		end
		local scan = bestEnd + 1
		while scan <= #lower and isKeyByte(lower:byte(scan)) do scan = scan + 1 end
		-- An escaped JSON key ends in \". Do not unescape inner value quotes.
		if lower:sub(scan, scan + 1) == '\\"' then scan = scan + 1 end
		local keyQuote = lower:sub(scan, scan)
		if keyQuote == '"' or keyQuote == "'" then scan = scan + 1 end
		while scan <= #lower and isAsciiWhitespaceByte(lower:byte(scan)) do
			scan = scan + 1
		end
		local delimiter = lower:sub(scan, scan)
		local valueStart, valueEnd = nil, nil
		if delimiter == "=" or delimiter == ":" then
			scan = scan + 1
			while scan <= #lower and isAsciiWhitespaceByte(lower:byte(scan)) do
				scan = scan + 1
			end
			valueStart, valueEnd = parseRedactionValue(lower, scan)
		end
		if valueStart and valueEnd then
			out[#out + 1] = value:sub(position, keyStart - 1)
			out[#out + 1] = "[REDACTED]"
			position = valueEnd + 1
			cursor = position
		else
			cursor = bestEnd + 1
		end
	end
	if #out == 0 then return value end
	out[#out + 1] = value:sub(position)
	return table.concat(out)
end

local function redactSensitive(value)
	local redacted = redactAuthorization(value)
	redacted = redactBearer(redacted)
	redacted = redactCliFlags(redacted)
	return redactAssignments(redacted)
end

local function utf8CodepointCount(value)
	if not utf8 or not utf8.len then return nil end
	local ok, count = pcall(utf8.len, value)
	if not ok or type(count) ~= "number" then return nil end
	return count
end

local function utf8Prefix(value, maxChars)
	local count = utf8CodepointCount(value)
	if not count then return nil end
	if count <= maxChars then return value end
	if not utf8.offset then return nil end
	local ok, cut = pcall(utf8.offset, value, maxChars + 1)
	if not ok or type(cut) ~= "number" then return nil end
	return value:sub(1, cut - 1)
end

local function truncateUtf8(value, maxChars)
	local count = utf8CodepointCount(value)
	if not count then return nil end
	if count <= maxChars then return value end
	local limit = maxChars - 3
	if limit <= 0 then return "..." end
	local prefix = utf8Prefix(value, limit)
	if not prefix then return nil end
	prefix = prefix:gsub(" +$", "")
	return prefix .. "..."
end

local function normalizeErrorDetail(value)
	if type(value) ~= "string" then return nil end
	local text = stripAnsiSequences(value)
	-- Cap the scan window before running redaction patterns so long
	-- uninterrupted input cannot trigger repeated full-string backtracking.
	local prefix = utf8Prefix(text, MAX_REDACT_SCAN_CHARS)
	if not prefix then return nil end
	text = redactSensitive(prefix)
	text = normalizeAsciiWhitespace(text)
	if text == "" or not utf8CodepointCount(text) then return nil end
	return truncateUtf8(text, MAX_ERROR_DETAIL_LENGTH)
end

local ORCA_CLI_CANDIDATES = {
	"/Applications/Orca.app/Contents/Resources/bin/orca",
}

local function isExecutableFile(path)
	if type(path) ~= "string" or path == "" then return false end
	if not hs or not hs.fs or not hs.fs.attributes then return true end
	local okMode, mode = pcall(hs.fs.attributes, path, "mode")
	if not okMode or mode ~= "file" then return false end
	local okPermissions, permissions = pcall(hs.fs.attributes, path, "permissions")
	if okPermissions and type(permissions) == "string" and #permissions == 9
		and permissions:match("^[rwx%-]+$") then
		return permissions:find("x", 1, true) ~= nil
	end
	return true
end

local function resolveOrcaCli()
	if type(M.orcaCliResolver) == "function" then
		local ok, path = pcall(M.orcaCliResolver)
		if ok and isExecutableFile(path) then return path end
		return nil
	end
	for _, path in ipairs(ORCA_CLI_CANDIDATES) do
		if isExecutableFile(path) then return path end
	end
	local home = os.getenv("HOME")
	if type(home) == "string" and home ~= "" then
		local path = home .. "/Applications/Orca.app/Contents/Resources/bin/orca"
		if isExecutableFile(path) then return path end
	end
	return nil
end

local AX_SCAN_MAX_NODES = 20000
local AX_SCAN_MAX_DEPTH = 256
local AX_SCAN_MAX_TAB_GROUPS = 512
local CONFIRMATION_WINDOW_EVENTS = {
	"AXUIElementDestroyed", "AXWindowMoved", "AXWindowResized",
	"AXWindowMiniaturized", "AXWindowDeminiaturized", "AXTitleChanged",
}
local ORCA_APP_WATCH_EVENTS = {
	"AXFocusedWindowChanged", "AXMainWindowChanged", "AXFocusedUIElementChanged",
	"AXWindowCreated", "AXApplicationActivated", "AXApplicationDeactivated",
	"AXApplicationHidden", "AXApplicationShown",
}

local function readStaticTextSnapshot(element, read)
	read = read or attr
	for _, key in ipairs({ "AXValue", "AXTitle", "AXDescription", "AXHelp" }) do
		local value = read(element, key)
		if value ~= nil then
			if type(value) ~= "string" then return "" end
			return trimmed(value) or ""
		end
	end
	return ""
end

local function isUnreadText(text)
	local lower = text:lower()
	return lower:sub(1, 7) == "unread:"
end

local function parseHostMarker(text)
	local lower = text:lower()
	if not lower:find("runs[ \t\r\n\f\v]+on") then return nil end
	local _, last = lower:find("^runs[ \t\r\n\f\v]+on[: \t\r\n\f\v]")
	if not last then return false end
	local rest = trimmed(text:sub(last + 1))
	if rest:match("^:[ \t\r\n\f\v]+") then
		rest = rest:gsub("^:[ \t\r\n\f\v]+", "")
	end
	local hasContent = false
	for index = 1, #rest do
		local byte = rest:byte(index)
		if byte < 0x20 or byte == 0x7F then return false end
		if byte > 0x7F then
			hasContent = true
		elseif byte > 0x20 and not (
			(byte >= 33 and byte <= 47) or (byte >= 58 and byte <= 64)
			or (byte >= 91 and byte <= 96) or (byte >= 123 and byte <= 126)
		) then
			hasContent = true
		end
	end
	if not hasContent or rest:lower():find("runs[ \t\r\n\f\v]+on") then
		return false
	end
	return rest
end

local function readImageHost(element, read)
	read = read or attr
	-- A generic title (e.g. Server) can coexist with a remote hint in AXHelp.
	local found, host = false, nil
	for _, key in ipairs({ "AXDescription", "AXHelp", "AXTitle", "AXValue" }) do
		local value = read(element, key)
		if value ~= nil then
			local text = trimmed(value)
			if not text then return nil, "invalid_host" end
			if text ~= "" then
				found = true
				local parsed = parseHostMarker(text)
				if parsed == false then return nil, "invalid_host" end
				if parsed and host and host ~= parsed then return nil, "ambiguous_host" end
				host = parsed or host
			end
		end
	end
	if not found then return nil, "invalid_host" end
	return host
end

local function normalizeApostrophes(text)
	text = text:gsub("\226\128\153", "'")
	text = text:gsub("\226\128\152", "'")
	return text
end

local function isHomeChatTitle(title)
	local text = trimmed(title)
	if not text or text == "" then return false end
	text = normalizeApostrophes(text)
	if text == "Home" then return true end
	local rest = text:match("^Home:[ \t\r\n\f\v]*(.-)$")
		or text:match("^Home,[ \t\r\n\f\v]+Home:[ \t\r\n\f\v]*(.-)$")
	if not rest then return false end
	local prefix = "the bot's main chat"
	if rest == prefix then return true end
	return rest:sub(1, #prefix + 1) == prefix .. "."
end

local function truthyCurrent(value)
	if value == true or value == 1 then return true end
	if type(value) == "string" then
		local lower = value:lower()
		return lower == "true" or lower == "1" or lower == "page"
			or lower == "step" or lower == "location" or lower == "date"
			or lower == "time"
	end
	return false
end

local function scanOrcaAxWindow(window, deadline, verifyTree)
	if not deadline and hs and hs.timer and hs.timer.absoluteTime then
		deadline = hs.timer.absoluteTime() + AX_SCAN_DEADLINE_NS
	end
	local botListCount, botList = 0, nil
	local tabGroups = {}
	local botRows = {}
	local activeChat = false
	local nodeCount = 0
	local failure = nil
	local branches, chats = {}, {}
	local function expired()
		return deadline and hs.timer.absoluteTime() >= deadline
	end
	-- Guard individual AX calls, including reads inside text and host helpers.
	-- A single blocking call may overrun, but no further read may start.
	local function read(element, key)
		if expired() then error("scan_timeout") end
		local value = attr(element, key)
		if expired() then error("scan_timeout") end
		return value
	end

	local function setFailure(reason)
		if not failure then failure = reason end
	end

	local function walk(element, depth, inBotList, currentGroup, currentRow, inSrOnly)
		if failure or not element then return end
		if depth > AX_SCAN_MAX_DEPTH then setFailure("scan_depth"); return end
		if expired() then setFailure("scan_timeout"); return end
		if nodeCount >= AX_SCAN_MAX_NODES then setFailure("scan_limit"); return end
		local okValid, valid = pcall(function()
			if element.isValid then return element:isValid() end
			return true
		end)
		if not okValid or valid ~= true then setFailure("scan_is_valid"); return end
		nodeCount = nodeCount + 1

		local role = read(element, "AXRole")
		local classes = read(element, "AXDOMClassList")
		if classes ~= nil and type(classes) ~= "table" then
			setFailure("scan_classes")
			return
		end

		local nextSrOnly = inSrOnly or classListHas(classes, "sr-only")
		local nextBotList = inBotList
		if role == "AXGroup" and classListHas(classes, "bot-sidebar-scrollbar")
			and classListHas(classes, "relative") then
			botListCount = botListCount + 1
			botList = element
			nextBotList = true
		end

		local nextGroup = currentGroup
		if role == "AXGroup" and classListHas(classes, "group/tab-group") then
			if #tabGroups >= AX_SCAN_MAX_TAB_GROUPS then
				setFailure("scan_limit")
				return
			end
			local group = { element = element, activeButtons = {}, activeCount = 0, buttons = {} }
			tabGroups[#tabGroups + 1] = group
			nextGroup = group
		end

		local nextRow = currentRow
		if nextBotList and role == "AXGroup" and isBotRowClasses(classes) then
			local selected = read(element, "AXSelected")
			local row = {
				element = element,
				active = selected == true
					or not hs.fnutils.contains(classes, "worktree-sidebar-card-hover"),
				staticTexts = {},
			}
			botRows[#botRows + 1] = row
			nextRow = row
		end

		if nextBotList and nextRow and role == "AXStaticText" and not nextSrOnly then
			nextRow.staticTexts[#nextRow.staticTexts + 1] = readStaticTextSnapshot(element, read)
		end
		if nextBotList and nextRow and role == "AXImage" then
			local host, reason = readImageHost(element, read)
			if reason then
				nextRow.hostError = reason
			elseif host then
				if nextRow.host then nextRow.hostError = "ambiguous_host" end
				nextRow.host = host
			end
		end

		local rawDataBotSidebarChat = read(element, "AXDataBotSidebarChat")
		if rawDataBotSidebarChat == nil then rawDataBotSidebarChat = read(element, "data-bot-sidebar-chat") end
		local rawAriaCurrent = read(element, "AXAriaCurrent")
		local accent = classListHas(classes, "bg-sidebar-accent")
		local chatRow = classListHas(classes, "group/bot-chat")
			or classListHas(classes, "bot-chat")
			or classListHas(classes, "data-bot-sidebar-chat")
			or (rawDataBotSidebarChat ~= nil and rawDataBotSidebarChat ~= false)
			or (accent and truthyCurrent(rawAriaCurrent) and not classListHas(classes, "worktree-sidebar-row"))
		if chatRow then
			if accent or truthyCurrent(rawAriaCurrent) or truthyCurrent(read(element, "AXSelected"))
				or truthyCurrent(read(element, "aria-current")) or truthyCurrent(read(element, "AXCurrent")) then
				activeChat = true
			elseif verifyTree then
				chats[#chats + 1] = element
			end
		end

		if nextGroup and role == "AXButton" then
			nextGroup.buttons[#nextGroup.buttons + 1] = element
		end

		local children = read(element, "AXChildren")
		if children ~= nil and type(children) ~= "table" then
			setFailure("scan_children")
			return
		end
		if type(children) == "table" then
			if #children > AX_SCAN_MAX_NODES - nodeCount then setFailure("scan_limit"); return end
			if verifyTree and #children > 0 then
				-- Snapshot edges, not a mutable AXChildren array.
				branches[#branches + 1] = { parent = element, children = table.move(children, 1, #children, 1, {}) }
			end
			for _, child in ipairs(children) do
				walk(child, depth + 1, nextBotList, nextGroup, nextRow, nextSrOnly)
				if failure then return end
			end
		end
	end

	local ok, err = pcall(walk, window, 0, false, nil, nil, false)
	if expired() then return nil, "scan_timeout" end
	if not ok then return nil, "AX 查询失败：" .. tostring(err) end
	if failure then return nil, failure end
	local function refreshRowContent(row)
		local staticTexts = {}
		row.staticTexts = staticTexts
		row.host = nil
		row.hostError = nil
		local function visit(element, depth, inSrOnly)
			if failure or not element then return end
			if depth > AX_SCAN_MAX_DEPTH then setFailure("scan_depth"); return end
			if expired() then setFailure("scan_timeout"); return end
			local okValid, valid = pcall(function()
				if element.isValid then return element:isValid() end
				return true
			end)
			if not okValid or valid ~= true then setFailure("scan_is_valid"); return end
			local role = read(element, "AXRole")
			local classes = read(element, "AXDOMClassList")
			if classes ~= nil and type(classes) ~= "table" then
				setFailure("scan_classes"); return
			end
			local nextSrOnly = inSrOnly or classListHas(classes, "sr-only")
			if role == "AXStaticText" and not nextSrOnly then
				staticTexts[#staticTexts + 1] = readStaticTextSnapshot(element, read)
			elseif role == "AXImage" then
				local host, reason = readImageHost(element, read)
				if reason then
					row.hostError = row.hostError or reason
				elseif host then
					if row.host then row.hostError = "ambiguous_host" else row.host = host end
				end
			end
			local children = read(element, "AXChildren")
			if children ~= nil and type(children) ~= "table" then
				setFailure("scan_children"); return
			end
			for _, child in ipairs(children or {}) do
				visit(child, depth + 1, nextSrOnly)
				if failure then return end
			end
		end
		visit(row.element, 0, false)
	end
	local refreshOk, refreshErr = pcall(function()
		if botList then
			local classes = read(botList, "AXDOMClassList")
			if read(botList, "AXRole") ~= "AXGroup" or not classListHas(classes, "relative")
				or not classListHas(classes, "bot-sidebar-scrollbar") then
				setFailure("focus_changed"); return
			end
		end
		for _, row in ipairs(botRows) do
			if expired() then setFailure("scan_timeout"); return end
			local element = row.element
			local okValid, valid = pcall(function()
				if element.isValid then return element:isValid() end
				return true
			end)
			if not okValid or valid ~= true then setFailure("scan_is_valid"); return end
			local classes = read(element, "AXDOMClassList")
			if classes ~= nil and type(classes) ~= "table" then
				setFailure("scan_classes")
				return
			end
			if read(element, "AXRole") ~= "AXGroup" or not isBotRowClasses(classes) then
				setFailure("focus_changed"); return
			end
			local selected = read(element, "AXSelected")
			row.active = selected == true
				or not hs.fnutils.contains(classes or {}, "worktree-sidebar-card-hover")
			if row.active then refreshRowContent(row) end
			if failure then return end
		end
		for _, group in ipairs(tabGroups) do
			if read(group.element, "AXRole") ~= "AXGroup"
				or not classListHas(read(group.element, "AXDOMClassList"), "group/tab-group") then
				setFailure("focus_changed"); return
			end
			for _, button in ipairs(group.buttons or {}) do
				if expired() then setFailure("scan_timeout"); return end
				if read(button, "AXRole") ~= "AXButton" then setFailure("focus_changed"); return end
				local okValid, valid = pcall(function()
					if button.isValid then return button:isValid() end
					return true
				end)
				if not okValid or valid ~= true then setFailure("scan_is_valid"); return end
				local classes = read(button, "AXDOMClassList")
				if classes ~= nil and type(classes) ~= "table" then
					setFailure("scan_classes")
					return
				end
				if classListHas(classes, "bg-pill-active-bg") then
					local rawTitle = read(button, "AXTitle")
					local title, validTitle = nil, false
					if type(rawTitle) == "string" then
						title = trimmed(rawTitle)
						validTitle = title ~= nil and title ~= ""
					end
					group.activeCount = group.activeCount + 1
					group.activeButtons[#group.activeButtons + 1] = {
						element = button, title = title,
						valid = validTitle,
					}
				end
			end
			if failure then return end
		end
		-- Recheck historical rows even when they precede the last scanned node.
		for _, chat in ipairs(chats) do
			if expired() then setFailure("scan_timeout"); return end
			if not chat:isValid() then setFailure("scan_is_valid"); return end
			local classes = read(chat, "AXDOMClassList")
			local raw = read(chat, "AXDataBotSidebarChat")
			if raw == nil then raw = read(chat, "data-bot-sidebar-chat") end
			if not (classListHas(classes, "group/bot-chat") or classListHas(classes, "bot-chat")
				or classListHas(classes, "data-bot-sidebar-chat") or (raw ~= nil and raw ~= false)) then
				setFailure("focus_changed"); return
			end
			if classes ~= nil and type(classes) ~= "table" then setFailure("scan_classes"); return end
			if classListHas(classes, "bg-sidebar-accent") or truthyCurrent(read(chat, "AXSelected"))
				or truthyCurrent(read(chat, "AXAriaCurrent")) or truthyCurrent(read(chat, "aria-current"))
				or truthyCurrent(read(chat, "AXCurrent")) then
				activeChat = true
				break
			end
		end
		-- Detached rows and tabs may remain valid AX objects. Verify each edge
		-- back to the current window after refreshing the target attributes.
		for index = #branches, 1, -1 do
			local branch = branches[index]
			local children = read(branch.parent, "AXChildren")
			if type(children) ~= "table" or #children ~= #branch.children then
				setFailure("focus_changed"); return
			end
			for i, child in ipairs(branch.children) do
				if children[i] ~= child then setFailure("focus_changed"); return end
			end
		end
	end)
	if expired() then return nil, "scan_timeout" end
	if not refreshOk then return nil, "AX 查询失败：" .. tostring(refreshErr) end
	if failure then return nil, failure end
	return {
		botListCount = botListCount, botList = botList,
		tabGroups = tabGroups,
		botRows = botRows,
		activeChat = activeChat,
	}
end

local function activeBotName(row)
	for _, text in ipairs(row.staticTexts or {}) do
		if type(text) ~= "string" or text == "" then return nil end
		if not isUnreadText(text) then return text end
	end
	return nil
end

local function checkHomeChat(scan)
	local groups = scan.tabGroups or {}
	if #groups == 0 then return nil, "no_tab_group" end
	local totalActive = 0
	local selectedButton = nil
	for _, group in ipairs(groups) do
		local count = group.activeCount or #group.activeButtons
		if count == 0 then return nil, "no_active_tab" end
		if count > 1 then return nil, "multiple_active_tabs" end
		totalActive = totalActive + count
		if totalActive > 1 then return nil, "multiple_active_tabs" end
		selectedButton = group.activeButtons[1]
	end
	if totalActive ~= 1 then return nil, "no_active_tab" end
	if type(selectedButton) ~= "table" or selectedButton.valid ~= true
		or type(selectedButton.title) ~= "string" or selectedButton.title == "" then
		return nil, "missing_tab_title"
	end
	if not isHomeChatTitle(selectedButton.title) then return nil, "active_tab_not_home" end
	if scan.activeChat then return nil, "active_history_chat" end
	return selectedButton.title, nil, selectedButton.element
end

local function focusedElement(context)
	local app = hs.axuielement.applicationElement(context.app)
	return assert(attr(app, "AXFocusedUIElement"), "无法确认 Orca 焦点")
end

local function readNewChatTarget(context, deadline, verifyTree)
	local window = hs.axuielement.windowElement(context.window)
	if not window then return nil, "no_window" end
	local focus = focusedElement(context)
	local scan, scanError = scanOrcaAxWindow(window, deadline, verifyTree)
	if not scan then return nil, scanError end
	if scan.botListCount == 0 then return nil, "no_bot_list" end
	if scan.botListCount > 1 then return nil, "multiple_bot_lists" end
	local activeRow, activeCount = nil, 0
	for _, row in ipairs(scan.botRows) do
		if row.active then
			activeCount = activeCount + 1
			activeRow = row
		end
	end
	if activeCount == 0 then return nil, "no_active_bot" end
	if activeCount > 1 then return nil, "multiple_active_bots" end
	local name = activeBotName(activeRow)
	if not name then return nil, "missing_bot_name" end
	if activeRow.hostError then return nil, activeRow.hostError end
	local title, homeReason, button = checkHomeChat(scan)
	if not title then return nil, homeReason end
	return {
		name = name, remote = activeRow.host ~= nil, host = activeRow.host, title = title, focus = focus,
		window = window, row = activeRow.element, button = button,
		list = scan.botList, group = scan.tabGroups[1].element,
	}
end

local function newChatSnapshot(context, target)
	local f = context.frame
	return {
		pid = context.pid,
		windowId = context.id,
		frame = { x = f.x, y = f.y, w = f.w, h = f.h },
		name = target.name,
		remote = target.remote,
		host = target.host,
		title = target.title,
		focus = target.focus, window = target.window, row = target.row, button = target.button,
		list = target.list, group = target.group,
	}
end

local function sameNewChatSnapshot(a, b)
	if not a or not b then return false end
	return a.pid == b.pid and a.windowId == b.windowId
		and a.window == b.window and a.row == b.row and a.button == b.button
		and a.list == b.list and a.group == b.group
		and a.name == b.name and a.remote == b.remote
		and a.host == b.host and a.title == b.title and a.focus == b.focus
		and sameFrame(a.frame, b.frame)
end

local NEW_CHAT_ERROR_MESSAGES = {
	no_window = "未找到有效的 Orca 前台窗口",
	no_bot_list = "未找到唯一的 Bot 侧栏列表",
	multiple_bot_lists = "检测到多个 Bot 侧栏列表，已拒绝",
	no_active_bot = "未找到当前唯一活动 Bot",
	multiple_active_bots = "检测到多个活动 Bot，已拒绝",
	missing_bot_name = "无法识别当前 Bot 名称",
	invalid_host = "无法识别远端主机标签",
	ambiguous_host = "检测到多个远端主机标签，已拒绝",
	no_tab_group = "未找到主标签页区域",
	no_active_tab = "未找到唯一活动标签页",
	multiple_active_tabs = "检测到多个活动标签页，已拒绝",
	missing_tab_title = "Home 标签页缺少有效标题，已拒绝",
	active_tab_not_home = "当前标签页不是 Home 聊天，已拒绝",
	active_history_chat = "检测到活动历史聊天，已拒绝",
	scan_limit = "AX 树超过扫描上限，已拒绝",
	scan_depth = "AX 树嵌套超过扫描深度上限，已拒绝",
	scan_is_valid = "AX 节点有效性检查失败，已拒绝",
	scan_classes = "AX 节点 class 读取异常，已拒绝",
	scan_children = "AX 子节点读取异常，已拒绝",
	scan_timeout = "AX 查询超时，已取消",
	focus_changed = "焦点或窗口已变化，已取消",
}

-- Shared helpers for the companion Orca shortcut module.  Keeping them here
-- reuses the same AX tree, synthetic click, CLI resolution and task cleanup
-- primitives without duplicating them in orca_keys.lua.
M.helpers = {
	attr = attr,
	classListHas = classListHas,
	trimmed = trimmed,
	frame = frame,
	contains = contains,
	foregroundWindow = foregroundWindow,
	sameWindow = sameWindow,
	stillFocused = stillFocused,
	focusedElement = focusedElement,
	click = click,
	hitMatches = hitMatches,
	isBotList = isBotList,
	isBotRow = isBotRow,
	isBotRowClasses = isBotRowClasses,
	findBotList = findBotList,
	targetRow = targetRow,
	selected = selected,
	readStaticTextSnapshot = readStaticTextSnapshot,
	readImageHost = readImageHost,
	normalizeErrorDetail = normalizeErrorDetail,
	maccyPanelVisible = function()
		-- Strict query: any inner Maccy/AX failure fails closed as "blocked".
		local ok, visible = pcall(maccyPanelVisible, true)
		if not ok then return true end
		return visible == true
	end,
	resolveOrcaCli = resolveOrcaCli,
	scanOrcaAxWindow = scanOrcaAxWindow,
	clearTaskCallback = clearTaskCallback,
	releaseFailedTask = releaseFailedTask,
	AX_SCAN_MAX_NODES = AX_SCAN_MAX_NODES,
	AX_SCAN_MAX_DEPTH = AX_SCAN_MAX_DEPTH,
	AX_SCAN_MAX_TAB_GROUPS = AX_SCAN_MAX_TAB_GROUPS,
}

function M.init()
	if M.watcher then return end
	local watcher = hs.application.watcher
	local hotkeys, cache = {}, {}
	local pending, requestID = nil, 0
	local lastActionAt
	local enabled = false
	local panelOpen = false
	local maccyWatchers = {}
	local knownMaccyPids = {}
	local running = true
	local confirmation = nil
	local newChatJob = nil
	local newChatGeneration = 0
	local newChatWatchers = nil
	local invalidateNewChat = nil
	local guardListeners = {}
	local lastGuardActive = nil

	local function guardActive()
		return running and enabled and not panelOpen
	end

	local function notifyGuard()
		local active = guardActive()
		if lastGuardActive == active then return end
		lastGuardActive = active
		for _, listener in ipairs(guardListeners) do pcall(listener, active) end
	end

	local function cancelVerification()
		requestID = requestID + 1
		if pending then pending:stop() end
		pending = nil
	end

	local function showNewChatAlert(message)
		if running and hs.alert and hs.alert.show then pcall(hs.alert.show, message) end
	end

	local function showNewChatFailure(reason)
		local message = NEW_CHAT_ERROR_MESSAGES[reason] or tostring(reason or "未知原因")
		showNewChatAlert("重开 Orca Bot 新聊天失败：" .. message)
	end

	local function stopConfirmationResources(conf)
		if not conf then return end
		if conf.timer then pcall(conf.timer.stop, conf.timer) end
	end

	local function stopNewChatWatchers()
		local watch = newChatWatchers
		newChatWatchers = nil
		if watch then
			for _, watcher in ipairs(watch.watchers or {}) do stopWatcher(watcher) end
		end
	end

	local function ensureNewChatWatchers(context)
		if newChatWatchers then return false end
		local watch = { watchers = {} }
		newChatWatchers = watch
		local function onEvent()
			if newChatWatchers == watch then invalidateNewChat("窗口、焦点或标签变化") end
		end
		local function addWatcher(target, events)
			local watcher = target:newWatcher(onEvent)
			if not watcher then return false end
			if newChatWatchers ~= watch then
				stopWatcher(watcher)
				return false
			end
			watch.watchers[#watch.watchers + 1] = watcher
			return watcher:start(events) and newChatWatchers == watch
		end
		local ok, started = pcall(function()
			return addWatcher(context.window, CONFIRMATION_WINDOW_EVENTS)
				and addWatcher(context.app, ORCA_APP_WATCH_EVENTS)
		end)
		if ok and started then return true end
		if newChatWatchers == watch then stopNewChatWatchers() end
		return false
	end

	local function cancelNewChatConfirmation(keepWatchers)
		if confirmation then
			local conf = confirmation
			confirmation = nil
			stopConfirmationResources(conf)
		end
		if not keepWatchers then stopNewChatWatchers() end
	end

	local function beginNewChatConfirmation(snapshot, context)
		cancelNewChatConfirmation()
		if not ensureNewChatWatchers(context) then
			showNewChatFailure("无法监听 Orca 窗口和焦点变化，已取消")
			return false, "watch_failed"
		end
		local token = {}
		local expiresAt = hs.timer.absoluteTime() + 3e9
		local okTimer, timer = pcall(hs.timer.doAfter, 3, function()
			local okCallback = pcall(function()
				if confirmation and confirmation.token == token then
					local conf = confirmation
					confirmation = nil
					stopConfirmationResources(conf)
					stopNewChatWatchers()
				end
			end)
			if not okCallback and confirmation and confirmation.token == token then
				local conf = confirmation
				confirmation = nil
				stopConfirmationResources(conf)
				stopNewChatWatchers()
			end
		end)
		if not okTimer or not timer then
			stopNewChatWatchers()
			showNewChatFailure("无法创建确认定时器")
			return false, "timer_failed"
		end
		confirmation = {
			token = token,
			timer = timer,
			snapshot = snapshot,
			expiresAt = expiresAt,
			generation = newChatGeneration,
		}
		local where = snapshot.remote and snapshot.host or "本机"
		showNewChatAlert("再按一次 Cmd+Opt+N 重开 " .. snapshot.name .. "（" .. where .. "）新聊天")
		return true, "confirming"
	end

	local function detachNewChatTask(job, terminate, failedStart)
		if job.timer then
			pcall(job.timer.stop, job.timer)
			job.timer = nil
		end
		local task = job.task
		job.task = nil
		job.token = nil
		if task then
			if failedStart then
				releaseFailedTask(task)
			else
				clearTaskCallback(task)
				if terminate then pcall(task.terminate, task) end
			end
		end
	end

	local function abortNewChatJob(job, message, terminate)
		if newChatJob ~= job then return end
		newChatJob = nil
		newChatGeneration = newChatGeneration + 1
		detachNewChatTask(job, terminate == true, false)
		stopNewChatWatchers()
		if running then
			showNewChatAlert("重开 Orca Bot 新聊天失败：" .. tostring(message) .. "；请手动核对结果")
		end
	end

	invalidateNewChat = function(reason)
		-- A write can itself change the title or focus. Only exit, timeout
		-- or explicit cleanup may release its callback and single-flight lock.
		if newChatJob and newChatJob.phase == "submitting" then return end
		newChatGeneration = newChatGeneration + 1
		cancelNewChatConfirmation()
		if newChatJob then
			local job = newChatJob
			newChatJob = nil
			newChatGeneration = newChatGeneration + 1
			detachNewChatTask(job, true, false)
			if running then
				showNewChatAlert("重开 Orca Bot 新聊天失败：" .. tostring(reason or "状态变化")
					.. "，已取消；请手动核对结果")
			end
		end
		stopNewChatWatchers()
	end

	local function decodeJson(stdout)
		if type(stdout) ~= "string" or trimmed(stdout) == "" then return nil end
		if not hs.json or not hs.json.decode then return nil end
		local ok, decoded = pcall(hs.json.decode, stdout)
		if ok and type(decoded) == "table" then return decoded end
		return nil
	end

	local function firstErrorLine(stderr)
		if type(stderr) ~= "string" then return nil end
		for line in stderr:gmatch("[^\r\n]+") do
			local text = normalizeErrorDetail(line)
			if text then return text end
		end
		return nil
	end

	local function newChatErrorDetail(stdout, stderr)
		local data = decodeJson(stdout)
		if type(data) == "table" and type(data.error) == "table" then
			local message = normalizeErrorDetail(data.error.message)
			if message then return message end
		end
		return firstErrorLine(stderr)
	end

	local function stripInheritedAgentSession(task)
		local okEnv, environment = pcall(task.environment, task)
		if not okEnv or type(environment) ~= "table" then
			return false, "无法读取 orca 子进程环境"
		end
		local filtered = {}
		for key, value in pairs(environment) do
			if key ~= AGENT_SESSION_ENV then filtered[key] = value end
		end
		local okSet, result = pcall(task.setEnvironment, task, filtered)
		if not okSet or result == false or result == nil then
			return false, "无法隔离 " .. AGENT_SESSION_ENV
		end
		return true
	end

	local function runNewChatCommand(job, argv, onResult, beforeSubmit, options)
		if newChatJob ~= job or job.generation ~= newChatGeneration then return end
		if type(job.cliPath) ~= "string" or job.cliPath == "" then
			if newChatJob == job then newChatJob = nil end
			if running then
				showNewChatAlert("重开 Orca Bot 新聊天失败：未找到可执行的 Orca CLI；请手动核对结果")
			end
			return
		end
		local token = {}
		job.token = token
		local okNew, task = pcall(hs.task.new, job.cliPath, function(exitCode, stdout, stderr)
			if newChatJob ~= job or job.token ~= token
				or job.generation ~= newChatGeneration then
				return
			end
			job.token = nil
			local current = job.task
			job.task = nil
			if job.timer then
				pcall(job.timer.stop, job.timer)
				job.timer = nil
			end
			if current then clearTaskCallback(current) end
			onResult(exitCode, stdout, stderr)
		end, argv)
		if not okNew or not task then
			if newChatJob == job then
				newChatJob = nil
				newChatGeneration = newChatGeneration + 1
				job.token = nil
				job.task = nil
				stopNewChatWatchers()
			end
			if okNew and task then releaseFailedTask(task) end
			if running then
				showNewChatAlert("重开 Orca Bot 新聊天失败：无法启动 orca 命令；请手动核对结果")
			end
			return
		end
		if options and options.stripAgentSessionId then
			local stripped, reason = stripInheritedAgentSession(task)
			if not stripped then
				releaseFailedTask(task)
				abortNewChatJob(job, reason, false)
				return
			end
		end
		if beforeSubmit then
			local valid, reason = beforeSubmit()
			if not valid then
				releaseFailedTask(task)
				abortNewChatJob(job, reason, false)
				return
			end
		end
		if newChatJob ~= job or job.generation ~= newChatGeneration or job.token ~= token then
			releaseFailedTask(task)
			return
		end
		job.task = task
		if beforeSubmit then job.phase = "submitting" end
		local started, result = pcall(task.start, task)
		if not started or not result then
			if newChatJob == job then
				newChatJob = nil
				newChatGeneration = newChatGeneration + 1
				job.token = nil
				job.task = nil
				stopNewChatWatchers()
			end
			releaseFailedTask(task)
			if running then
				showNewChatAlert("重开 Orca Bot 新聊天失败：无法启动 orca 命令；请手动核对结果")
			end
			return
		end
		if newChatJob ~= job or job.token ~= token
			or job.generation ~= newChatGeneration then
			return
		end
		local okTimer, timer = pcall(hs.timer.doAfter, 15, function()
			local okCallback = pcall(function()
				if newChatJob ~= job or job.token ~= token
					or job.generation ~= newChatGeneration then
					return
				end
				abortNewChatJob(job, "超时，结果未知", true)
			end)
			if not okCallback and newChatJob == job then
				abortNewChatJob(job, "定时器回调失败，结果未知", true)
			end
		end)
		if not okTimer or not timer then
			abortNewChatJob(job, "无法创建超时定时器", true)
			return
		end
		job.timer = timer
	end

	local function finishNewChatSuccess(job, target)
		if newChatJob ~= job or job.generation ~= newChatGeneration then return end
		newChatJob = nil
		newChatGeneration = newChatGeneration + 1
		detachNewChatTask(job, false, false)
		stopNewChatWatchers()
		local where = target.remote and target.host or "本机"
		if running then
			showNewChatAlert("已重开 " .. target.name .. "（" .. where .. "）新聊天")
		end
	end

	local function revalidateBeforeNewChat(job, deadline)
		if newChatJob ~= job or job.generation ~= newChatGeneration then
			return false, "任务已取消"
		end
		deadline = deadline or (hs.timer.absoluteTime() + AX_SCAN_DEADLINE_NS)
		local function scanExpired()
			return hs.timer.absoluteTime() >= deadline
		end
		local ok, valid, reason = pcall(function()
			if scanExpired() then return false, "目标确认超时，已取消" end
			if panelOpen or maccyPanelVisible(true) then
				return false, "Maccy 面板已打开，已取消"
			end
			if not running then return false, "模块已停止，已取消" end
			local context = foregroundWindow()
			if not context then return false, "焦点已离开 Orca 或窗口已变化，已取消" end
			if not enabled then return false, "Orca 前台保护已停用，已取消" end
			if not stillFocused(context) then return false, "焦点或窗口已变化，已取消" end
			local currentTarget, readReason = readNewChatTarget(context, deadline, true)
			if not currentTarget and scanExpired() then
				return false, "当前目标无法确认，已取消（AX 查询超时，已取消）"
			end
			if not currentTarget then
				local message = NEW_CHAT_ERROR_MESSAGES[readReason] or tostring(readReason or "未知原因")
				return false, "当前目标无法确认，已取消（" .. message .. "）"
			end
			local current = newChatSnapshot(context, currentTarget)
			if not sameNewChatSnapshot(job.target, current) then
				return false, "目标、窗口、标签或主机已变化，已取消"
			end
			if panelOpen or maccyPanelVisible(true) then
				return false, "Maccy 面板已打开，已取消"
			end
			if not running or not enabled or not newChatWatchers
				or hs.axuielement.windowElement(context.window) ~= job.target.window
				or focusedElement(context) ~= job.target.focus or not stillFocused(context) then
				return false, "焦点或窗口已变化，已取消"
			end
			if scanExpired() then return false, "目标确认超时，已取消" end
			return true
		end)
		if not ok then return false, "AX 查询失败，已取消：" .. tostring(valid) end
		if newChatJob ~= job or job.generation ~= newChatGeneration then
			return false, "任务已取消"
		end
		return valid, reason
	end

	local function filterNonProxyBots(bots, targetName)
		local eligible, seenIds = {}, {}
		for _, bot in ipairs(bots) do
			if type(bot) ~= "table" then return nil, "Bot 列表格式异常" end
			local proxied = bot.server ~= nil and bot.server ~= false
			if not proxied then
				local name = bot.name
				local id = bot.id
				local cleanName = trimmed(name)
				local cleanId = trimmed(id)
				if type(name) ~= "string" or not cleanName or cleanName == ""
					or type(id) ~= "string" or not cleanId or cleanId == "" then
					return nil, "Bot 列表缺少唯一 ID 或名称"
				end
				if seenIds[id] then return nil, "Bot 列表存在重复 ID" end
				seenIds[id] = true
				eligible[#eligible + 1] = {
					name = name,
					id = id,
					nameLower = string.lower(cleanName),
					idLower = string.lower(cleanId),
				}
			end
		end
		if type(targetName) ~= "string" then
			return nil, "Bot 名称无效"
		end
		local targetClean = trimmed(targetName)
		if not targetClean or targetClean == "" then return nil, "Bot 名称无效" end
		local targetLower = string.lower(targetClean)
		local matches = {}
		for _, bot in ipairs(eligible) do
			if bot.nameLower == targetLower or bot.id == targetName
				or bot.idLower == targetLower then
				matches[#matches + 1] = bot
			end
		end
		if #matches == 0 then return nil, "未在 Bot 列表中找到唯一目标 " .. tostring(targetName) end
		if #matches > 1 then return nil, "Bot 列表中存在多个同名目标或 ID 冲突 " .. tostring(targetName) end
		local matched = matches[1]
		-- Orca 1.4.321 findBot searches the entire list by exact ID first,
		-- including proxies that cannot be chosen from the local sidebar.
		for _, bot in ipairs(bots) do
			if bot.server and bot.id == matched.id then return nil, "Bot 列表存在重复 ID" end
		end
		if matched.nameLower ~= targetLower then
			return nil, "Bot 选择器会按 ID 优先命中其他 Bot，已取消"
		end
		return matched
	end

	local function startBotListValidation(job, target, envId)
		local argv = {
			"bot", "list", "--environment", envId, "--json",
		}
		runNewChatCommand(job, argv, function(exitCode, stdout)
			if newChatJob ~= job or job.generation ~= newChatGeneration then return end
			if exitCode ~= 0 then
				abortNewChatJob(job, "Bot 列表查询失败（退出码 " .. tostring(exitCode) .. "）", false)
				return
			end
			local data = decodeJson(stdout)
			if not data then
				abortNewChatJob(job, "Bot 列表返回不是有效 JSON", false)
				return
			end
			if data.ok ~= true or data.error ~= nil then
				abortNewChatJob(job, "Bot 列表校验失败", false)
				return
			end
			local result = data.result
			if type(result) ~= "table" or type(result.bots) ~= "table" then
				abortNewChatJob(job, "Bot 列表格式异常", false)
				return
			end
			local matched, validationError = filterNonProxyBots(result.bots, target.name)
			if not matched then
				abortNewChatJob(job, validationError, false)
				return
			end
			local deadline = hs.timer.absoluteTime() + AX_SCAN_DEADLINE_NS
			local valid, reason = revalidateBeforeNewChat(job, deadline)
			if not valid then
				abortNewChatJob(job, reason or "目标已变化，已取消", false)
				return
			end
			local argvNew = {
				"bot", "new-chat", "--bot", matched.id,
				"--environment", envId, "--json",
			}
			runNewChatCommand(job, argvNew, function(newExit, newStdout, newStderr)
				if newChatJob ~= job or job.generation ~= newChatGeneration then return end
				if newExit ~= 0 then
					local message = "执行失败（退出码 " .. tostring(newExit) .. "）"
					local detail = newChatErrorDetail(newStdout, newStderr)
					if detail then message = message .. "：" .. detail end
					abortNewChatJob(job, message, false)
					return
				end
				local newData = decodeJson(newStdout)
				if not newData then
					abortNewChatJob(job, "返回结果不是有效 JSON，结果未知", false)
					return
				end
				if newData.ok ~= true or newData.error ~= nil then
					abortNewChatJob(job, "Orca 返回错误，结果未知", false)
					return
				end
				finishNewChatSuccess(job, target)
			end, function()
				-- Task construction and both final passes share the original budget.
				local valid, reason = revalidateBeforeNewChat(job, deadline)
				if not valid then return false, reason end
				return revalidateBeforeNewChat(job, deadline)
			end, { stripAgentSessionId = true })
		end)
	end

	local function resolveRemoteEnvironmentId(environments, hostLabel)
		local eligible, seenIds = {}, {}
		for _, env in ipairs(environments) do
			if type(env) ~= "table" then return nil, "远端环境列表格式异常" end
			local id = env.id
			local cleanId = trimmed(id)
			if type(id) ~= "string" or not cleanId or cleanId == "" then
				return nil, "远端环境缺少唯一 ID"
			end
			if seenIds[id] then return nil, "远端环境列表存在重复 ID" end
			seenIds[id] = true
			local name = env.name
			local cleanName = trimmed(name)
			eligible[#eligible + 1] = {
				id = id,
				name = type(name) == "string" and cleanName or "",
			}
		end
		local desired = trimmed(hostLabel)
		if not desired or desired == "" then return nil, "远端主机标签为空" end
		local matches = {}
		for _, env in ipairs(eligible) do
			if env.name == desired or env.id == desired then
				matches[#matches + 1] = env
			end
		end
		if #matches == 0 then
			return nil, "未找到匹配主机 " .. tostring(desired) .. " 的远端环境"
		end
		if #matches > 1 then
			return nil, "多个远端环境匹配主机 " .. tostring(desired)
		end
		local matched = matches[1]
		local matchedId = trimmed(matched.id)
		-- Orca strips wrapping quotes from environment selectors before routing.
		if matchedId:match([[^(["']).*%1$]]) then
			return nil, "远端环境 ID 不得带成对引号，以免误选 local"
		end
		if matchedId:lower() == "local" then
			return nil, "远端环境 ID 不得为保留值 local"
		end
		return matched.id
	end

	local function startNewChatExecution(target)
		if newChatJob then
			showNewChatAlert("重开 Orca Bot 新聊天失败：已有任务正在进行，请稍候")
			return false, "busy"
		end
		local watch = newChatWatchers
		local cliPath = resolveOrcaCli()
		if not watch or newChatWatchers ~= watch then return false, "watch_failed" end
		if not cliPath then
			stopNewChatWatchers()
			showNewChatAlert("重开 Orca Bot 新聊天失败：未找到可执行的 Orca CLI；请手动核对结果")
			return false, "missing_cli"
		end
		local job = {
			phase = "validating",
			target = target,
			cliPath = cliPath,
			generation = newChatGeneration,
		}
		newChatJob = job
		if not target.remote then
			startBotListValidation(job, target, "local")
			return true, "executing"
		end
		runNewChatCommand(job, { "environment", "list", "--json" }, function(exitCode, stdout)
			if newChatJob ~= job or job.generation ~= newChatGeneration then return end
			if exitCode ~= 0 then
				abortNewChatJob(job, "远端环境列表查询失败（退出码 " .. tostring(exitCode) .. "）", false)
				return
			end
			local data = decodeJson(stdout)
			if not data then
				abortNewChatJob(job, "远端环境列表返回不是有效 JSON", false)
				return
			end
			if data.ok ~= true or data.error ~= nil then
				abortNewChatJob(job, "远端环境列表校验失败", false)
				return
			end
			local result = data.result
			if type(result) ~= "table" or type(result.environments) ~= "table" then
				abortNewChatJob(job, "远端环境列表格式异常", false)
				return
			end
			local envId, envError = resolveRemoteEnvironmentId(result.environments, target.host)
			if not envId then
				abortNewChatJob(job, envError, false)
				return
			end
			local valid, reason = revalidateBeforeNewChat(job)
			if not valid then
				abortNewChatJob(job, reason or "目标已变化，已取消", false)
				return
			end
			startBotListValidation(job, target, envId)
		end)
		return true, "executing"
	end

	local function handleNewChatHotkey()
		if not running then return false, "stopped" end
		if not enabled or panelOpen then return false, "disabled" end
		if newChatJob then
			showNewChatAlert("重开 Orca Bot 新聊天失败：已有任务正在进行，请稍候")
			return false, "busy"
		end
		if confirmation and (confirmation.generation ~= newChatGeneration
			or hs.timer.absoluteTime() >= confirmation.expiresAt) then
			cancelNewChatConfirmation()
		end
		local context = foregroundWindow()
		if not context then
			invalidateNewChat("焦点或窗口变化")
			showNewChatFailure("no_window")
			return false, "no_window"
		end
		local readDeadline = nil
		if hs and hs.timer and hs.timer.absoluteTime then
			readDeadline = hs.timer.absoluteTime() + AX_SCAN_DEADLINE_NS
		end
		local okRead, target, reason = pcall(readNewChatTarget, context, readDeadline)
		if not okRead then
			invalidateNewChat("AX 查询失败")
			showNewChatAlert("重开 Orca Bot 新聊天失败：AX 查询失败：" .. tostring(target))
			return false, "read_failed"
		end
		if not target then
			invalidateNewChat(reason or "目标无法确认")
			showNewChatFailure(reason)
			return false, reason
		end
		if not stillFocused(context) then
			invalidateNewChat("焦点或窗口变化")
			showNewChatFailure("focus_changed")
			return false, "focus_changed"
		end
		local snapshot = newChatSnapshot(context, target)
		if confirmation then
			if sameNewChatSnapshot(confirmation.snapshot, snapshot)
				and confirmation.generation == newChatGeneration then
				cancelNewChatConfirmation(true)
				return startNewChatExecution(snapshot)
			else
				invalidateNewChat("目标已变化")
				showNewChatFailure("目标已变化，已取消确认")
				return false, "target_changed"
			end
		end
		return beginNewChatConfirmation(snapshot, context)
	end

	local function readTarget(context, index, refresh)
		local window = hs.axuielement.windowElement(context.window)
		if not window then return end
		local list = not refresh and cache.list
		local parent = list and list:isValid() and attr(list, "AXParent")
		if not parent or attr(list, "AXWindow") ~= window
			or not hs.fnutils.contains(attr(parent, "AXChildren") or {}, list) then
			list = findBotList(window)
			cache.row = nil
		end
		cache.list = list
		if not list then return end
		local row, point = targetRow(list, index)
		if row and attr(row, "AXWindow") ~= window then return end
		if cache.row == row and row and cache.row:isValid() then
			row = cache.row
		end
		cache.row = row
		return row, point, window
	end

	local function useClick(original, index, expected)
		local context = foregroundWindow()
		if not sameWindow(original, context) then return false, "focus_changed" end
		cache = { context = context }
		local row, point, window = readTarget(context, index, true)
		if not row then return false, "no_target" end
		-- A later reorder must not redirect an already issued shortcut.
		if row ~= expected then return false, "row_changed" end
		local active = selected(row)
		if active == false then
			if click(context, window, row, point) then
				lastActionAt = hs.timer.absoluteTime()
				return true
			end
			return false, "click_failed"
		end
		if active == true then return true end
		return false, "no_target"
	end

	local function reportFailure(reason, callback)
		if not running or not enabled then return end
		if type(callback) == "function" then
			if pcall(callback, reason) then return end
		end
		if hs.alert and hs.alert.show then
			pcall(hs.alert.show, "切换 Orca Bot 失败：" .. tostring(reason or "未知原因"))
		end
	end

	local function selectBot(index, context, callback)
		local previousWindow = sameWindow(cache.context, context)
		local moved = previousWindow and not sameFrame(cache.context.frame, context.frame)
		if not previousWindow then cache, lastActionAt = {}, nil end
		if moved then cache = {} end
		cache.context = context
		local cachedList = cache.list
		local row, point, window = readTarget(context, index, moved)
		if not row and cachedList and cache.list == cachedList then
			cache = { context = context }
			row, point, window = readTarget(context, index, true)
		end
		if not row then return false, "no_target" end
		local active = selected(row)
		if active == nil then return false, "no_target" end
		if not stillFocused(context) then return false, "focus_changed" end
		if not active then
			if moved then
				if click(context, window, row, point) then
					lastActionAt = hs.timer.absoluteTime()
					focusSelectedRow(context, row)
					return true
				end
				return false, "click_failed"
			elseif not row:performAction("AXPress") then
				local clicked, reason = useClick(context, index, row)
				if clicked then
					focusSelectedRow(context, row)
					return true
				end
				return false, reason or "click_failed"
			end
			lastActionAt = hs.timer.absoluteTime()
		elseif not lastActionAt or hs.timer.absoluteTime() - lastActionAt >= verificationNanos then
			focusSelectedRow(context, row)
			return true, "already_active"
		end

		local thisRequest = requestID
		local okTimer, timer = pcall(hs.timer.doAfter, verificationDelay, function()
			if thisRequest ~= requestID then return end
			pending = nil
			if not running or not enabled then return end
			local ok, success, reason = pcall(function()
				if not sameWindow(context, foregroundWindow()) then return false, "focus_changed" end
				local verified = row:isValid() and selected(row) == true
				local why = nil
				if not verified then
					verified, why = useClick(context, index, row)
				end
				if verified then focusSelectedRow(context, row) end
				return verified, why
			end)
			if not ok then
				cache = {}
				reportFailure("AX 查询失败：" .. tostring(success), callback)
			elseif not success then
				cache = {}
				if reason ~= "focus_changed" and reason ~= "row_changed" then
					reportFailure(reason or "no_target", callback)
				end
			end
		end)
		if not okTimer or not timer then
			cache = {}
			return false, "timer_failed"
		end
		pending = timer
		return true, "verifying"
	end

	local function trigger(index, callback)
		cancelVerification()
		local ok, selected, reason = pcall(function()
			local context = foregroundWindow()
			if not context then return false, "no_window" end
			return selectBot(index, context, callback)
		end)
		if not ok then
			cache = {}
			return false, "AX 查询失败：" .. tostring(selected)
		end
		if not selected then
			return false, reason or "no_target"
		end
		return true
	end

	M.select = function(index, callback)
		if not running then return false, "stopped" end
		invalidateNewChat("已切换 Bot")
		if not enabled then return false, "disabled" end
		if type(index) ~= "number" or index < 1 or index > 9 or index ~= math.floor(index) then
			return false, "invalid_index"
		end
		return trigger(index, callback)
	end

	M.newChat = function()
		return handleNewChatHotkey()
	end

	local function updateHotkeys()
		local active = enabled and not panelOpen
		for _, hotkey in ipairs(hotkeys) do
			if active then hotkey:enable() else hotkey:disable() end
		end
	end

	local function syncHotkeys(deactivatingOrca)
		local app = hs.application.frontmostApplication()
		enabled = not deactivatingOrca and app and app:bundleID() == bundleID
		updateHotkeys()
		notifyGuard()
	end

	local function setPanelOpen(open)
		if not running or panelOpen == open then return end
		panelOpen = open
		if open then
			cancelVerification()
			invalidateNewChat("Maccy 面板已打开")
			cache, lastActionAt = {}, nil
		end
		updateHotkeys()
		notifyGuard()
	end

	M.getGuardActive = guardActive
	M.addGuardListener = function(fn)
		if type(fn) ~= "function" then return function() end end
		guardListeners[#guardListeners + 1] = fn
		pcall(fn, guardActive())
		return function()
			for index, listener in ipairs(guardListeners) do
				if listener == fn then
					table.remove(guardListeners, index)
					break
				end
			end
		end
	end

	for index = 1, 9 do
		hotkeys[index] = hs.hotkey.new({ "cmd" }, tostring(index), function()
			if not enabled or panelOpen then return end
			M.select(index)
		end)
	end
	hotkeys[10] = hs.hotkey.new({ "cmd", "alt" }, "n", function()
		M.newChat()
	end)

	local refreshMaccyState
	local function syncMaccyWindowWatchers(record)
		local okWindows, windows = pcall(function() return record.app:allWindows() end)
		if not okWindows or type(windows) ~= "table" then return end
		local current = {}
		for _, window in ipairs(windows) do
			if isMaccyPanelWindow(window) then
				local okId, id = pcall(function() return window:id() end)
				local key = (okId and id ~= nil) and id or window
				current[key] = window
				if not record.windows[key] and window.newWatcher then
					local watcher
					local okNew, created = pcall(function()
						return window:newWatcher(function(_, event)
							if event == "AXUIElementDestroyed" and record.windows[key] == watcher then
								stopWatcher(watcher)
								record.windows[key] = nil
							end
							if running then refreshMaccyState() end
						end)
					end)
					if okNew and created and created.start then
						watcher = created
						record.windows[key] = watcher
						local okStart = pcall(function() watcher:start(maccyWindowEvents) end)
						if not okStart then
							record.windows[key] = nil
							stopWatcher(watcher)
						end
					elseif okNew and created then
						stopWatcher(created)
					end
				end
			end
		end
		for key, watcher in pairs(record.windows) do
			if not current[key] then
				record.windows[key] = nil
				stopWatcher(watcher)
			end
		end
	end

	local function stopMaccyWindowWatchers(record)
		for _, watcher in pairs(record.windows) do stopWatcher(watcher) end
		record.windows = {}
	end

	local function detachMaccyApp(pid)
		local record = maccyWatchers[pid]
		if not record then return end
		maccyWatchers[pid] = nil
		stopMaccyWindowWatchers(record)
		stopWatcher(record.watcher)
	end

	local function bindMaccyApp(app, forceRebind)
		if not running or not app then return end
		local pid = appPid(app)
		if pid == nil then return end
		local existing = maccyWatchers[pid]
		if existing then
			if not forceRebind and existing.app == app then
				syncMaccyWindowWatchers(existing)
				return
			end
			detachMaccyApp(pid)
		end
		local okNew, watcher = pcall(function()
			return app:newWatcher(function() refreshMaccyState() end)
		end)
		if not okNew or not watcher or not watcher.start then
			if okNew and watcher then stopWatcher(watcher) end
			return
		end
		local record = { app = app, watcher = watcher, windows = {} }
		maccyWatchers[pid] = record
		local okStart = pcall(function() watcher:start(maccyAppEvents) end)
		if not okStart then
			maccyWatchers[pid] = nil
			stopWatcher(watcher)
			return
		end
		knownMaccyPids[pid] = true
		syncMaccyWindowWatchers(record)
	end

	local function syncMaccyApps()
		for _, app in ipairs(maccyApplications()) do
			bindMaccyApp(app, false)
		end
	end

	refreshMaccyState = function()
		if not running then return end
		for _, record in pairs(maccyWatchers) do
			syncMaccyWindowWatchers(record)
		end
		setPanelOpen(maccyPanelVisible())
	end

	syncMaccyApps()
	refreshMaccyState()

	M.hotkeys = hotkeys
	M.cleanup = function()
		running = false
		enabled = false
		panelOpen = false
		cancelVerification()
		cancelNewChatConfirmation()
		if newChatJob then
			local job = newChatJob
			newChatJob = nil
			newChatGeneration = newChatGeneration + 1
			detachNewChatTask(job, true, false)
		end
		stopNewChatWatchers()
		cache = {}
		local pids = {}
		for pid in pairs(maccyWatchers) do pids[#pids + 1] = pid end
		for _, pid in ipairs(pids) do detachMaccyApp(pid) end
		knownMaccyPids = {}
		for _, item in ipairs(hotkeys) do
			if item then
				if item.disable then pcall(item.disable, item) end
				if item.delete then pcall(item.delete, item) end
			end
		end
		notifyGuard()
		for index = #guardListeners, 1, -1 do guardListeners[index] = nil end
	end
	M.watcher = watcher.new(function(_, event, app)
		local pid = appPid(app)
		local appBundle = appBundleID(app)
		if event == watcher.launched and pid ~= nil then
			local isMaccy = appBundle == maccyBundleID
				or (appBundle == nil and knownMaccyPids[pid] == true)
			if appBundle ~= nil and appBundle ~= maccyBundleID then
				knownMaccyPids[pid] = nil
			end
			if isMaccy then
				knownMaccyPids[pid] = true
				bindMaccyApp(app, true)
				refreshMaccyState()
			end
		elseif event == watcher.terminated then
			local tracked = pid ~= nil and maccyWatchers[pid] ~= nil
			if tracked then
				detachMaccyApp(pid)
			end
			if tracked or appBundle == maccyBundleID then
				if next(maccyWatchers) == nil then
					setPanelOpen(false)
				else
					refreshMaccyState()
				end
			end
		end
		local leaving = event == watcher.deactivated and enabled
			and (not app or appBundle == bundleID)
		if event == watcher.activated or leaving then
			cancelVerification()
			invalidateNewChat("焦点或应用切换")
			cache, lastActionAt = {}, nil
			if event == watcher.activated then syncMaccyApps() end
			refreshMaccyState()
			syncHotkeys(leaving)
		end
	end)
	M.watcher:start()
	syncHotkeys()
	if not M.shutdown then
		M.previousShutdown = hs.shutdownCallback
		M.shutdown = function()
			M.stop()
			if M.previousShutdown then M.previousShutdown() end
		end
	end
	if hs.shutdownCallback ~= M.shutdown then hs.shutdownCallback = M.shutdown end
end

function M.stop()
	if M.cleanup then
		M.cleanup()
		M.cleanup = nil
	end
	if M.watcher then
		if M.watcher.stop then pcall(M.watcher.stop, M.watcher) end
		M.watcher = nil
	end
	M.hotkeys = nil
	if M.shutdown and hs.shutdownCallback == M.shutdown then
		hs.shutdownCallback = M.previousShutdown
	end
end

return M

-- Command+1–9 switches Bots in the foreground Orca window.
local M = {}
local bundleID = "com.stablyai.orca"
local verificationDelay = 0.20
local verificationNanos = verificationDelay * 1e9

local function attr(element, name)
	local value, err = element:attributeValue(name)
	if err and err ~= "Attribute is not supported by target" then error(err) end
	return value
end

local function hasClass(element, name)
	local classes = attr(element, "AXDOMClassList")
	return type(classes) == "table" and hs.fnutils.contains(classes, name)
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
	local app = hs.application.frontmostApplication()
	if not app or app:bundleID() ~= bundleID then return end
	local window = app:focusedWindow()
	if not window or not window:isStandard() or not window:id() then return end
	return { app = app, pid = app:pid(), id = window:id(), frame = window:frame(), window = window }
end

local function sameWindow(a, b)
	return a and b and a.pid == b.pid and a.id == b.id
end

local function stillFocused(context)
	local current = foregroundWindow()
	return sameWindow(context, current) and sameFrame(context.frame, current.frame)
		and context.app:isFrontmost()
end

local function isBotList(element)
	-- The search results use the same scrollbar class without "relative".
	local classes = attr(element, "AXDOMClassList")
	return type(classes) == "table" and hs.fnutils.contains(classes, "bot-sidebar-scrollbar")
		and hs.fnutils.contains(classes, "relative") and attr(element, "AXRole") == "AXGroup"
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

local function targetRow(list, index)
	local viewport = frame(list)
	if not viewport then return end
	local count = 0
	local function findRow(element, depth)
		if attr(element, "AXRole") ~= "AXGroup" then return end
		if depth > 12 then error("Unexpected nesting in Orca's Bots list") end
		if hasClass(element, "group/bot-row") then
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
	if type(classes) ~= "table" or not hs.fnutils.contains(classes, "group/bot-row") then return end
	-- Orca 1.4.280 leaves AXSelected false. Its Bot row only adds the
	-- hover class when the row is inactive.
	return attr(row, "AXSelected") == true or not hs.fnutils.contains(classes, "worktree-sidebar-card-hover")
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

local function click(context, window, row, point)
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
	if not hitMatches(point, row, window) then return end
	local pointer = hs.mouse.absolutePosition()
	if not stillFocused(context) then return end
	-- Recheck immediately before system event delivery: an inactive window
	-- or overlay can cover the row without changing the frontmost app.
	if not row:isValid() then return end
	if not hitMatches(point, row, window) then return end
	if not stillFocused(context) then return end

	-- Post the pair through the system event stream; Orca 1.4.315 ignores
	-- app-targeted posts. Only post mouse-up after mouse-down is accepted.
	-- Preserve a real mouse movement if the pointer is now somewhere other
	-- than the click point.
	local downPosted, downError = pcall(down.post, down)
	local upPosted, upError = true, nil
	if downPosted then
		upPosted, upError = pcall(up.post, up)
	end
	local after = hs.mouse.absolutePosition()
	if math.abs(after.x - point.x) < 1 and math.abs(after.y - point.y) < 1
		and (after.x ~= pointer.x or after.y ~= pointer.y) then
		hs.mouse.absolutePosition(pointer)
	end
	if not downPosted or not upPosted then error(downError or upError) end
	return true
end

function M.init()
	if M.watcher then return end
	local watcher = hs.application.watcher
	local hotkeys, cache = {}, {}
	local pending, requestID = nil, 0
	local lastActionAt
	local enabled = false

	local function cancelVerification()
		requestID = requestID + 1
		if pending then pending:stop() end
		pending = nil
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
		if not sameWindow(original, context) then return end
		cache = { context = context }
		local row, point, window = readTarget(context, index, true)
		-- A later reorder must not redirect an already issued shortcut.
		if row and row == expected and selected(row) == false and click(context, window, row, point) then
			lastActionAt = hs.timer.absoluteTime()
		end
	end

	local function selectBot(index, context)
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
		if not row then return end
		local active = selected(row)
		if active == nil or not stillFocused(context) then return end
		if not active then
			if moved then
				if click(context, window, row, point) then lastActionAt = hs.timer.absoluteTime() end
				return
			elseif not row:performAction("AXPress") then
				useClick(context, index, row)
				return
			end
			lastActionAt = hs.timer.absoluteTime()
		elseif not lastActionAt or hs.timer.absoluteTime() - lastActionAt >= verificationNanos then
			return
		end

		local thisRequest = requestID
		pending = hs.timer.doAfter(verificationDelay, function()
			if thisRequest ~= requestID then return end
			pending = nil
			local ok = pcall(function()
				if not sameWindow(context, foregroundWindow()) then return end
				if row:isValid() and selected(row) == true then return end
				useClick(context, index, row)
			end)
			if not ok then cache = {} end
		end)
	end

	for index = 1, 9 do
		hotkeys[index] = hs.hotkey.new({ "cmd" }, tostring(index), function()
			if not enabled then return end
			cancelVerification()
			local ok = pcall(function()
				local context = foregroundWindow()
				if context then selectBot(index, context) end
			end)
			if not ok then cache = {} end
		end)
	end

	local function syncHotkeys(deactivatingOrca)
		local app = hs.application.frontmostApplication()
		enabled = not deactivatingOrca and app and app:bundleID() == bundleID
		for _, hotkey in ipairs(hotkeys) do
			if enabled then hotkey:enable() else hotkey:disable() end
		end
	end

	M.hotkeys = hotkeys
	M.cleanup = function()
		cancelVerification()
		cache = {}
		for _, item in ipairs(hotkeys) do
			if item then
				if item.disable then pcall(item.disable, item) end
				if item.delete then pcall(item.delete, item) end
			end
		end
	end
	M.watcher = watcher.new(function(_, event, app)
		local leaving = event == watcher.deactivated and enabled and (not app or app:bundleID() == bundleID)
		if event == watcher.activated or leaving then
			cancelVerification()
			cache, lastActionAt = {}, nil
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

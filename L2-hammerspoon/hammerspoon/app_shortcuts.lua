local M = {}

local chooser = nil
local targetAppPID = nil
local fallbackThreshold = 8

local function readFile(path)
	local f = io.open(path, "r")
	if not f then
		return nil
	end
	local s = f:read("*a")
	f:close()
	return s
end

local function dirname(path)
	return (path:gsub("[/\\][^/\\]+$", ""))
end

local function resolveConfigDir()
	return hs.fs.pathToAbsolute(hs.configdir) or hs.configdir
end

local function trim(s)
	return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function normalizeMenuModifierToken(token)
	local t = string.lower(tostring(token or ""))
	if t == "cmd" or t == "command" then
		return "Cmd"
	end
	if t == "ctrl" or t == "control" then
		return "Ctrl"
	end
	if t == "alt" or t == "option" then
		return "Opt"
	end
	if t == "shift" then
		return "Shift"
	end
	if t == "fn" or t == "function" then
		return "Fn"
	end
	return nil
end

local function formatModifiers(mods)
	local ordered = {}

	local function push(label)
		for _, v in ipairs(ordered) do
			if v == label then
				return
			end
		end
		table.insert(ordered, label)
	end

	if type(mods) == "table" then
		if #mods > 0 then
			for _, token in ipairs(mods) do
				local label = normalizeMenuModifierToken(token)
				if label then
					push(label)
				end
			end
		else
			if mods.cmd or mods.command then
				push("Cmd")
			end
			if mods.ctrl or mods.control then
				push("Ctrl")
			end
			if mods.alt or mods.option then
				push("Opt")
			end
			if mods.shift then
				push("Shift")
			end
			if mods.fn or mods["function"] then
				push("Fn")
			end
		end
	elseif type(mods) == "string" then
		for token in mods:gmatch("[^,%s]+") do
			local label = normalizeMenuModifierToken(token)
			if label then
				push(label)
			end
		end
	end

	return table.concat(ordered, "-")
end

local function normalizeTitleShortcutText(text)
	local s = trim(text)
	s = s:gsub("⌘", "Cmd+")
	s = s:gsub("⇧", "Shift+")
	s = s:gsub("⌥", "Opt+")
	s = s:gsub("⌃", "Ctrl+")
	s = s:gsub("⎋", "Esc")
	s = s:gsub("↩", "Enter")
	s = s:gsub("⏎", "Enter")
	s = s:gsub("⌫", "Delete")
	s = s:gsub("←", "Left")
	s = s:gsub("→", "Right")
	s = s:gsub("↑", "Up")
	s = s:gsub("↓", "Down")
	s = s:gsub("%s*%+%s*", "+")
	s = s:gsub("%s+", "")
	return s
end

local function parseTitleShortcut(title)
	if type(title) ~= "string" then
		return nil, nil
	end

	-- Many Java/SWT apps encode shortcuts in menu title as "Label<TAB>Shortcut"
	local label, accel = title:match("^(.-)\t(.+)$")
	if not label or not accel then
		return trim(title), nil
	end

	local normalized = normalizeTitleShortcutText(accel)
	if normalized == "" then
		return trim(label), nil
	end

	return trim(label), normalized
end

local function toEventtapModifiers(mods)
	local out = {}

	local function add(mod)
		for _, v in ipairs(out) do
			if v == mod then
				return
			end
		end
		table.insert(out, mod)
	end

	if type(mods) == "table" then
		if #mods > 0 then
			for _, token in ipairs(mods) do
				local t = string.lower(tostring(token or ""))
				if t == "cmd" or t == "command" then
					add("cmd")
				elseif t == "ctrl" or t == "control" then
					add("ctrl")
				elseif t == "alt" or t == "option" then
					add("alt")
				elseif t == "shift" then
					add("shift")
				elseif t == "fn" or t == "function" then
					add("fn")
				end
			end
		else
			if mods.cmd or mods.command then
				add("cmd")
			end
			if mods.ctrl or mods.control then
				add("ctrl")
			end
			if mods.alt or mods.option then
				add("alt")
			end
			if mods.shift then
				add("shift")
			end
			if mods.fn or mods["function"] then
				add("fn")
			end
		end
	elseif type(mods) == "string" then
		for token in mods:gmatch("[^,%s]+") do
			local t = string.lower(token)
			if t == "cmd" or t == "command" then
				add("cmd")
			elseif t == "ctrl" or t == "control" then
				add("ctrl")
			elseif t == "alt" or t == "option" then
				add("alt")
			elseif t == "shift" then
				add("shift")
			elseif t == "fn" or t == "function" then
				add("fn")
			end
		end
	end

	return out
end

local function formatKey(item)
	local char = item.AXMenuItemCmdChar
	if type(char) == "string" and char ~= "" then
		if char == " " then
			return "Space"
		end
		return string.upper(char)
	end

	local virtualKey = item.AXMenuItemCmdVirtualKey
	if type(virtualKey) == "string" and virtualKey ~= "" then
		return virtualKey
	end
	if type(virtualKey) == "number" then
		return "VK(" .. tostring(virtualKey) .. ")"
	end

	local glyph = item.AXMenuItemCmdGlyph
	if type(glyph) == "number" and glyph > 0 then
		return "Glyph(" .. tostring(glyph) .. ")"
	end

	return nil
end

local function parseModsAndKeyFromText(shortcutText)
	local raw = trim(shortcutText or "")
	if raw == "" then
		return nil, nil
	end
	if raw:find("%s") then
		-- Multi-stroke chords like "Cmd+K Cmd+C" are displayed but not executable via single keyStroke.
		return nil, nil
	end

	local tokens = {}
	for token in raw:gmatch("[^+]+") do
		table.insert(tokens, trim(token))
	end
	if #tokens == 0 then
		return nil, nil
	end

	local key = string.lower(tokens[#tokens])
	local mods = {}
	for i = 1, #tokens - 1 do
		local t = string.lower(tokens[i])
		if t == "cmd" or t == "command" then
			table.insert(mods, "cmd")
		elseif t == "ctrl" or t == "control" then
			table.insert(mods, "ctrl")
		elseif t == "opt" or t == "option" or t == "alt" then
			table.insert(mods, "alt")
		elseif t == "shift" then
			table.insert(mods, "shift")
		elseif t == "fn" then
			table.insert(mods, "fn")
		end
	end

	local keyMap = {
		esc = "escape",
		enter = "return",
		returnkey = "return",
		space = "space",
		left = "left",
		right = "right",
		up = "up",
		down = "down",
		delete = "delete",
		backspace = "delete",
	}
	key = keyMap[key] or key

	return mods, key
end

local function parseCsvLine(line)
	local out = {}
	local i = 1
	local n = #line

	while i <= n do
		local c = line:sub(i, i)
		if c == '"' then
			i = i + 1
			local field = {}
			while i <= n do
				local ch = line:sub(i, i)
				if ch == '"' then
					if i < n and line:sub(i + 1, i + 1) == '"' then
						table.insert(field, '"')
						i = i + 2
					else
						i = i + 1
						break
					end
				else
					table.insert(field, ch)
					i = i + 1
				end
			end
			table.insert(out, table.concat(field))
			if i <= n and line:sub(i, i) == "," then
				i = i + 1
			end
		else
			local j = i
			while j <= n and line:sub(j, j) ~= "," do
				j = j + 1
			end
			table.insert(out, line:sub(i, j - 1))
			i = j + 1
		end
	end

	return out
end

local function normalizeShortcutFromCsv(s)
	local text = normalizeTitleShortcutText(s or "")
	text = text:gsub("Numpad_", "")
	text = text:gsub("Return", "Enter")
	return text
end

local function loadDBeaverCsvChoices()
	local configDir = resolveConfigDir()
	local raw = readFile(configDir .. "/shortcuts/dbeaver_keys.csv")
	if not raw then
		return {}
	end

	local rows = {}
	local seen = {}
	for line in raw:gmatch("[^\r\n]+") do
		local cols = parseCsvLine(line)
		local category = trim(cols[1] or "")
		local command = trim(cols[2] or "")
		local shortcutRaw = trim(cols[3] or "")
		local context = trim(cols[4] or "")
		local shortcut = normalizeShortcutFromCsv(shortcutRaw)

		if command ~= "" and shortcut ~= "" then
			local id = shortcut .. "|" .. command .. "|" .. context
			if not seen[id] then
				seen[id] = true
				local mods, key = parseModsAndKeyFromText(shortcut)
				local action = nil
				if key then
					action = { key = key, mods = mods or {} }
				end
				table.insert(rows, {
					text = shortcut .. "  ->  " .. command,
					subText = category .. " | " .. context,
					valid = action ~= nil,
					action = action,
				})
			end
		end
	end

	table.sort(rows, function(a, b)
		return (a.text or "") < (b.text or "")
	end)

	return rows
end

local function loadJsonShortcuts(filename, displayName)
	local configDir = resolveConfigDir()
	local raw = readFile(configDir .. "/shortcuts/" .. filename)
	if not raw then
		return {}
	end

	local entries = hs.json.decode(raw)
	if type(entries) ~= "table" then
		return {}
	end

	local rows = {}
	for _, entry in ipairs(entries) do
		local shortcut = entry.shortcut or ""
		local command = entry.command or ""
		local category = entry.category or ""
		if shortcut ~= "" and command ~= "" then
			local normalized = normalizeTitleShortcutText(shortcut)
			local mods, key = parseModsAndKeyFromText(normalized)
			local action = nil
			if key then
				action = { key = key, mods = mods or {} }
			end
			table.insert(rows, {
				text = shortcut .. "  ->  " .. command,
				subText = displayName .. " | " .. category,
				valid = action ~= nil,
				action = action,
			})
		end
	end
	table.sort(rows, function(a, b)
		return (a.text or "") < (b.text or "")
	end)
	return rows
end

local function splitCsv(s)
	local out = {}
	for token in tostring(s or ""):gmatch("[^,]+") do
		table.insert(out, trim(token))
	end
	return out
end

local function shortcutTextFromParts(cmdChar, modsRaw, glyphRaw)
	local key = trim(cmdChar)
	if key == "" then
		local g = tonumber(trim(glyphRaw))
		if g and g > 0 then
			key = "Glyph(" .. tostring(g) .. ")"
		end
	end
	if key == "" then
		return nil
	end

	local mods = formatModifiers(splitCsv(modsRaw))
	key = key == " " and "Space" or string.upper(key)
	if mods ~= "" then
		return mods .. "-" .. key
	end
	return key
end

local function keyForEventtap(item)
	local char = item.AXMenuItemCmdChar
	if type(char) == "string" and char ~= "" then
		if char == " " then
			return "space"
		end
		return string.lower(char)
	end

	local virtualKey = item.AXMenuItemCmdVirtualKey
	if type(virtualKey) == "string" and virtualKey ~= "" then
		return string.lower(virtualKey)
	end

	return nil
end

local function formatShortcut(item)
	local key = formatKey(item)
	if not key then
		return nil
	end

	local mods = formatModifiers(item.AXMenuItemCmdModifiers)
	if mods ~= "" then
		return mods .. "-" .. key
	end
	return key
end

local function hasAnyChildren(node)
	local children = node.AXChildren
	if type(children) == "table" and next(children) ~= nil then
		return true
	end
	local menu = node.AXMenu
	if type(menu) == "table" and next(menu) ~= nil then
		return true
	end
	return false
end

local function collectShortcuts(node, path, out, seenRows, seenTables)
	if type(node) ~= "table" then
		return
	end
	if seenTables[node] then
		return
	end
	seenTables[node] = true

	local originalTitle = node.AXTitle
	local title, shortcutFromTitle = parseTitleShortcut(originalTitle)
	local nextPath = path
	if type(title) == "string" and title ~= "" then
		if path == "" then
			nextPath = title
		else
			nextPath = path .. " > " .. title
		end
	end

	local shortcut = formatShortcut(node) or shortcutFromTitle
	if shortcut and type(title) == "string" and title ~= "" and node.AXEnabled ~= false then
		local isLikelyMenuBarCategory = path == "" and hasAnyChildren(node)
		if not isLikelyMenuBarCategory then
			local id = shortcut .. "|" .. nextPath
			if not seenRows[id] then
				seenRows[id] = true
				local actionKey = keyForEventtap(node)
				local actionMods = toEventtapModifiers(node.AXMenuItemCmdModifiers)
				if (not actionKey) and shortcutFromTitle then
					local parsedMods, parsedKey = parseModsAndKeyFromText(shortcutFromTitle)
					actionMods = parsedMods or actionMods
					actionKey = parsedKey or actionKey
				end
				local action = nil
				if actionKey then
					action = {
						key = actionKey,
						mods = actionMods,
					}
				end
				table.insert(out, {
					text = shortcut .. "  ->  " .. title,
					subText = nextPath,
					valid = action ~= nil,
					action = action,
				})
			end
		end
	end

	for _, value in pairs(node) do
		if type(value) == "table" then
			collectShortcuts(value, nextPath, out, seenRows, seenTables)
		end
	end
end

local function escapeAppleScriptString(s)
	return tostring(s or ""):gsub("\\", "\\\\"):gsub('"', '\\"')
end

local function collectByAppleScript(appName)
	local script = string.format(
		[[
set appName to "%s"
set outLines to {}

on joinBy(theList, theDelim)
	set oldTids to AppleScript's text item delimiters
	set AppleScript's text item delimiters to theDelim
	set outText to theList as text
	set AppleScript's text item delimiters to oldTids
	return outText
end joinBy

on toTextSafe(v)
	try
		return v as text
	on error
		return ""
	end try
end toTextSafe

on modifiersText(mi)
	try
		set mods to value of attribute "AXMenuItemCmdModifiers" of mi
		if class of mods is list then
			set parts to {}
			repeat with m in mods
				set end of parts to my toTextSafe(m)
			end repeat
			return my joinBy(parts, ",")
		end if
		return my toTextSafe(mods)
	on error
		return ""
	end try
end modifiersText

on walkMenu(theMenu, prefixPath)
	try
		set menuItems to every menu item of theMenu
	on error
		return
	end try
	repeat with mi in menuItems
		set itemTitle to ""
		try
			set itemTitle to name of mi
		end try
		set itemTitle to my toTextSafe(itemTitle)
		if itemTitle is not "" then
			set cmdChar to ""
			set cmdGlyph to ""
			set modsText to ""
			try
				set cmdChar to my toTextSafe(value of attribute "AXMenuItemCmdChar" of mi)
			end try
			try
				set cmdGlyph to my toTextSafe(value of attribute "AXMenuItemCmdGlyph" of mi)
			end try
			set modsText to my modifiersText(mi)
			if cmdChar is not "" or cmdGlyph is not "" then
				set rowPath to prefixPath & " > " & itemTitle
				set end of outLines to rowPath & tab & itemTitle & tab & cmdChar & tab & modsText & tab & cmdGlyph
			end if
		end if
		try
			set subMenu to menu 1 of mi
			my walkMenu(subMenu, prefixPath & " > " & itemTitle)
		end try
	end repeat
end walkMenu

tell application "System Events"
	tell process appName
		set frontmost to true
		set tops to every menu bar item of menu bar 1
		repeat with topItem in tops
			set topTitle to my toTextSafe(name of topItem)
			if topTitle is not "" then
				try
					set topMenu to menu 1 of topItem
					my walkMenu(topMenu, topTitle)
				end try
			end if
		end repeat
	end tell
end tell

return "OK:" & my joinBy(outLines, linefeed)
]],
		escapeAppleScriptString(appName)
	)

	local ok, result = hs.osascript.applescript(script)
	if not ok then
		return {}, "AppleScript failed: " .. tostring(result)
	end
	if type(result) ~= "string" then
		return {}, "AppleScript returned non-string result"
	end
	if not result:match("^OK:") then
		return {}, "AppleScript malformed result"
	end
	result = result:sub(4)
	if result == "" then
		return {}, "AppleScript returned 0 shortcuts"
	end

	local choices = {}
	local seen = {}
	for line in result:gmatch("[^\r\n]+") do
		local path, title, cmdChar, modsRaw, glyphRaw = line:match("([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)")
		if path and title then
			local shortcut = shortcutTextFromParts(cmdChar, modsRaw, glyphRaw)
			if shortcut and title ~= "" then
				local id = shortcut .. "|" .. path
				if not seen[id] then
					seen[id] = true
					local parsedMods, parsedKey = parseModsAndKeyFromText(shortcut)
					local action = nil
					if parsedKey then
						action = { key = parsedKey, mods = parsedMods or {} }
					end
					table.insert(choices, {
						text = shortcut .. "  ->  " .. title,
						subText = path,
						valid = action ~= nil,
						action = action,
					})
				end
			end
		end
	end
	return choices, nil
end

local function buildChoicesFromMenuItems(items)
	local choices = {}
	local seenRows = {}
	local seenTables = {}
	collectShortcuts(items, "", choices, seenRows, seenTables)

	table.sort(choices, function(a, b)
		return (a.text or "") < (b.text or "")
	end)

	return choices
end

function M.show()
	if hs.accessibilityState and not hs.accessibilityState() then
		hs.alert.show("Accessibility permission is required for Hammerspoon")
		return
	end

	local app = hs.application.frontmostApplication()
	if not app then
		hs.alert.show("No frontmost app")
		return
	end

	local appName = app:name() or "Unknown App"
	targetAppPID = app:pid()

	if not chooser then
		chooser = hs.chooser.new(function(choice)
			if not choice or not choice.action then
				return
			end
			local targetApp = nil
			if targetAppPID then
				targetApp = hs.application.applicationForPID(targetAppPID)
			end
			if targetApp then
				targetApp:activate()
			end
			hs.eventtap.keyStroke(choice.action.mods or {}, choice.action.key, 0, targetApp)
			chooser:hide()
		end)
		chooser:rows(14)
		chooser:width(46)
		chooser:bgDark(true)
	end

	chooser:placeholderText("Shortcuts for " .. (appName or "Current App"))

	local function render(items)
		if appName == "DBeaver" then
			local csvChoices = loadDBeaverCsvChoices()
			if #csvChoices > 0 then
				chooser:placeholderText("Shortcuts for DBeaver (CSV)")
				chooser:choices(csvChoices)
				chooser:show()
				return
			end
		end

		local jsonApps = {
			["Obsidian"] = { file = "obsidian.json", label = "Obsidian" },
			["Google Chrome"] = { file = "chrome.json", label = "Chrome" },
		}
		local jsonCfg = jsonApps[appName]
		if jsonCfg then
			local jsonChoices = loadJsonShortcuts(jsonCfg.file, jsonCfg.label)
			if #jsonChoices > 0 then
				chooser:placeholderText("Shortcuts for " .. jsonCfg.label)
				chooser:choices(jsonChoices)
				chooser:show()
				return
			end
		end

		local choices = buildChoicesFromMenuItems(items or {})
		local fallback, fallbackErr = collectByAppleScript(appName)
		local forceFallback = appName == "DBeaver"
		if forceFallback then
			if #fallback > 0 then
				choices = fallback
			end
		elseif #choices < fallbackThreshold then
			if #fallback > #choices then
				choices = fallback
			end
		end
		if #choices == 0 then
			local rows = {
				{
					text = "No menu shortcuts found",
					subText = appName .. " (check Accessibility permissions for Hammerspoon and System Events)",
					valid = false,
				},
			}
			if fallbackErr then
				table.insert(rows, {
					text = fallbackErr,
					subText = "Open System Settings > Privacy & Security > Accessibility / Automation",
					valid = false,
				})
			end
			chooser:choices(rows)
		else
			chooser:placeholderText("Shortcuts for " .. appName)
			chooser:choices(choices)
		end
		chooser:show()
	end

	-- First try synchronous read while target app is still frontmost.
	local syncItems = app:getMenuItems()
	if type(syncItems) == "table" and next(syncItems) ~= nil then
		render(syncItems)
		return
	end

	-- Fallback to async read.
	app:getMenuItems(function(items)
		render(items)
	end)
end

function M.init()
	hs.urlevent.bind("show-app-shortcuts", function()
		M.show()
	end)
end

return M

local M = {}

local chooser = nil
local shortcutsCache = nil
local hotkey = nil
local openPathTask = nil
local openPathToken = nil
local inputSource = require("input_source")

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

local function finishOpenPathTask(token, terminate)
	if not token or openPathToken ~= token then return end
	local task = openPathTask
	openPathTask, openPathToken = nil, nil
	clearTaskCallback(task)
	if terminate and task and task.isRunning then
		local ok, running = pcall(task.isRunning, task)
		if ok and running then pcall(task.terminate, task) end
	end
end

local function openPath(path)
	if openPathToken then finishOpenPathTask(openPathToken, true) end
	local token = {}
	local task = hs.task.new("/usr/bin/open", function()
		finishOpenPathTask(token, false)
	end, { path })
	if not task then return end
	openPathTask, openPathToken = task, token
	if not task:start() then
		if openPathToken == token then openPathTask, openPathToken = nil, nil end
		releaseFailedTask(task)
	end
end

local function readFile(path)
	local f = io.open(path, "r")
	if not f then
		return nil
	end
	local content = f:read("*a")
	f:close()
	return content
end

local function dirname(path)
	return (path:gsub("[/\\][^/\\]+$", ""))
end

local function resolveConfigDir()
	return hs.fs.pathToAbsolute(hs.configdir) or hs.configdir
end

local function keyCodeToLabel(code)
	local map = {
		spacebar = "Space",
		tab = "Tab",
		return_or_enter = "Enter",
		open_bracket = "[",
		close_bracket = "]",
		quote = "'",
		semicolon = ";",
		comma = ",",
		period = ".",
		slash = "/",
		backslash = "\\",
		hyphen = "-",
		equal_sign = "=",
		grave_accent_and_tilde = "`",
		left_arrow = "Left",
		right_arrow = "Right",
		up_arrow = "Up",
		down_arrow = "Down",
		caps_lock = "Caps Lock",
	}
	if map[code] then
		return map[code]
	end
	if code:match("^f%d+$") then
		return code:upper()
	end
	return code
end

local function addShortcut(list, item)
	if not item.group then
		item.group = item.app
	end
	table.insert(list, item)
end

local function baseShortcuts()
	local home = os.getenv("HOME") or "~"
	return {
		{ app = "Neovim", key = "<leader> e", desc = "File Explorer (NeoTree)", group = "Neovim/Core" },
		{ app = "Neovim", key = "<leader> ff", desc = "Find Files (Telescope)", group = "Neovim/Core" },
		{ app = "Neovim", key = "<leader> sg", desc = "Grep Text (Telescope)", group = "Neovim/Core" },
		{ app = "Neovim", key = "<leader> bb", desc = "Switch Buffer", group = "Neovim/Core" },
		{ app = "Neovim", key = "<leader> bd", desc = "Delete Buffer", group = "Neovim/Core" },
		{ app = "Neovim", key = "<leader> gg", desc = "LazyGit", group = "Neovim/Core" },
		{ app = "Neovim", key = "gcc", desc = "Comment Line", group = "Neovim/Core" },
		{ app = "Neovim", key = "Ctrl-h/j/k/l", desc = "切换 NeoVim 分屏，到边界后切换 Rex 窗格", group = "Neovim/Core" },
		{ app = "Vimium", key = "f", desc = "Link Hints (Click)", group = "Vimium/Core" },
		{ app = "Vimium", key = "j/k", desc = "Scroll Down/Up", group = "Vimium/Core" },
		{ app = "Vimium", key = "u/d", desc = "Page Up/Down", group = "Vimium/Core" },
		{ app = "Vimium", key = "x", desc = "Close Tab", group = "Vimium/Core" },
		{ app = "Vimium", key = "Shift-x", desc = "Restore Tab", group = "Vimium/Core" },
		{ app = "Vimium", key = "Shift-t", desc = "Search Open Tabs", group = "Vimium/Core" },
		{ app = "Vimium", key = "Shift-j/k", desc = "Switch Tab Left/Right", group = "Vimium/Core" },
		{ app = "Typeless", key = "Left Option + Left Ctrl + D", desc = "Dictate（听写）", group = "Typeless/Voice" },
		{ app = "Typeless", key = "Left Option + Left Ctrl + T", desc = "Translate（翻译）", group = "Typeless/Voice" },
		{ app = "Typeless", key = "Left Option + Left Ctrl + A", desc = "Ask anything（问答）", group = "Typeless/Voice" },
		{
			app = "Maccy",
			key = "Ctrl-Opt-c",
			desc = "Open Clipboard History",
			group = "Maccy/Core",
			action = { type = "keystroke", mods = { "ctrl", "alt" }, key = "c" },
		},
		{ app = "微信输入法", key = "- / =", desc = "候选词向上 / 向下翻页", group = "WeType" },
		{ app = "微信输入法", key = "[ / ]", desc = "候选词向上 / 向下翻页", group = "WeType" },
		{ app = "微信输入法", key = "Option + Shift + H", desc = "切换全角 / 半角", group = "WeType" },
		{ app = "微信输入法", key = "V", desc = "V 模式（计算、剪贴板、常用语、符号）", group = "WeType" },
		{ app = "微信输入法", key = "输入后按 =", desc = "AI 助手（提问、表情推荐）", group = "WeType" },
		{ app = "微信输入法", key = "Fn + Space", desc = "启动语音输入，按任意键结束（全局）", group = "WeType" },
		{ app = "微信输入法", key = "按住 Fn", desc = "按住说话，松开结束（全局）", group = "WeType" },
		-- Space Navigation Layer rules
		{ app = "Karabiner", key = "Space-h/j/k/l", desc = "Arrow Keys (Left / Down / Up / Right)", group = "Karabiner/Space Layer" },
		{ app = "Karabiner", key = "Space-s/d/f/g", desc = "Move Cursor (Left / Up / Down / Right, same fingers as hjkl)", group = "Karabiner/Space Layer" },
		{ app = "Karabiner", key = "Space-v/c", desc = "Left / Right Click", group = "Karabiner/Space Layer" },
		{ app = "Karabiner", key = "Space-m/,/./ /", desc = "Mouse Scroll (Up / Down / Left / Right, same as Mouseless)", group = "Karabiner/Space Layer" },
		{ app = "Karabiner", key = "Space-u/p", desc = "Home / End (Line Start / End)", group = "Karabiner/Space Layer" },
		{ app = "Karabiner", key = "Space-i/o", desc = "Page Up / Page Down", group = "Karabiner/Space Layer" },
		{ app = "Karabiner", key = "Space-b/w", desc = "Word Left / Word Right", group = "Karabiner/Space Layer" },
		{ app = "Karabiner", key = "Space-Backspace", desc = "Forward Delete", group = "Karabiner/Space Layer" },
		-- Mouseless: overlay grid
		{ app = "Mouseless", key = "Cmd(Left) tap", desc = "Show Overlay Grid (Esc to hide)", group = "Mouseless/Grid" },
		{ app = "Mouseless", key = "2 chars -> Space", desc = "Pick Cell, Click Its Center", group = "Mouseless/Grid" },
		{ app = "Mouseless", key = "2 chars -> subgrid key", desc = "Click Sub-cell (QWERTYUIOP / ASDFGHJKL; / ZXCVBNM,./)", group = "Mouseless/Grid" },
		{ app = "Mouseless", key = "Space (before picking)", desc = "Click at Current Cursor", group = "Mouseless/Grid" },
		{ app = "Mouseless", key = "Hold Cmd(Right) + final key", desc = "Right Click", group = "Mouseless/Grid" },
		{ app = "Mouseless", key = "Final key x2 / x3", desc = "Double / Triple Click (within 400ms)", group = "Mouseless/Grid" },
		{ app = "Mouseless", key = "Hold Cmd(Left) + final key", desc = "Start Drag (pick drop point without Cmd)", group = "Mouseless/Grid" },
		{ app = "Mouseless", key = "Opt(Left) tap (in grid)", desc = "Move Cursor Only (Hover)", group = "Mouseless/Grid" },
		{ app = "Mouseless", key = "Hold subgrid key + S/J F/L E/I D/K", desc = "Nudge Left/Right/Up/Down, Release to Click", group = "Mouseless/Grid" },
		{ app = "Mouseless", key = "Backspace / 1 / [ ]", desc = "Undo Key / Continuous Mode / Switch Monitor", group = "Mouseless/Grid" },
		-- Mouseless: free mode
		{ app = "Mouseless", key = "Opt(Left) tap", desc = "Toggle Free Mode (auto off after 10s)", group = "Mouseless/Free Mode" },
		{ app = "Mouseless", key = "h/j/k/l", desc = "Move Cursor", group = "Mouseless/Free Mode" },
		{ app = "Mouseless", key = "Space / r / e", desc = "Left / Right / Middle Button (hold to drag)", group = "Mouseless/Free Mode" },
		{ app = "Mouseless", key = "m/,/./ /", desc = "Scroll Up / Down / Left / Right", group = "Mouseless/Free Mode" },
		{ app = "Mouseless", key = "Hold s/d/f | a", desc = "Speed Up (more keys = faster) | Slow Down", group = "Mouseless/Free Mode" },
		{
			app = "macOS",
			key = "Cmd-space",
			desc = "Spotlight",
			group = "macOS/System",
			action = { type = "keystroke", mods = { "cmd" }, key = "space" },
		},
		{
			app = "macOS",
			key = "Cmd-Shift-O (Finder)",
			desc = "Open Documents Folder (Finder)",
			group = "macOS/Finder",
			action = { type = "open_path", path = home .. "/Documents" },
		},
		{
			app = "macOS",
			key = "Cmd-Opt-L (Finder)",
			desc = "Open Downloads Folder (Finder)",
			group = "macOS/Finder",
			action = { type = "open_path", path = home .. "/Downloads" },
		},
		{
			app = "macOS",
			key = "Ctrl-Cmd-q",
			desc = "Lock Screen",
			group = "macOS/System",
			action = { type = "keystroke", mods = { "ctrl", "cmd" }, key = "q" },
		},
		{
			app = "macOS",
			key = "Cmd-tab",
			desc = "Switch App",
			group = "macOS/System",
			action = { type = "keystroke", mods = { "cmd" }, key = "tab" },
		},
		{
			app = "macOS",
			key = "Cmd-`",
			desc = "Switch Window in App",
			group = "macOS/System",
			action = { type = "keystroke", mods = { "cmd" }, key = "`" },
		},
		{
			app = "macOS",
			key = "Cmd-c",
			desc = "Copy",
			group = "macOS/Edit",
			action = { type = "keystroke", mods = { "cmd" }, key = "c" },
		},
		{
			app = "macOS",
			key = "Cmd-v",
			desc = "Paste",
			group = "macOS/Edit",
			action = { type = "keystroke", mods = { "cmd" }, key = "v" },
		},
		{
			app = "macOS",
			key = "Cmd-x",
			desc = "Cut",
			group = "macOS/Edit",
			action = { type = "keystroke", mods = { "cmd" }, key = "x" },
		},
		{
			app = "macOS",
			key = "Cmd-a",
			desc = "Select All",
			group = "macOS/Edit",
			action = { type = "keystroke", mods = { "cmd" }, key = "a" },
		},
		{
			app = "macOS",
			key = "Cmd-z",
			desc = "Undo",
			group = "macOS/Edit",
			action = { type = "keystroke", mods = { "cmd" }, key = "z" },
		},
		{
			app = "macOS",
			key = "Cmd-Shift-z",
			desc = "Redo",
			group = "macOS/Edit",
			action = { type = "keystroke", mods = { "cmd", "shift" }, key = "z" },
		},
		{
			app = "macOS",
			key = "Cmd-s",
			desc = "Save",
			group = "macOS/File",
			action = { type = "keystroke", mods = { "cmd" }, key = "s" },
		},
		{
			app = "macOS",
			key = "Cmd-p",
			desc = "Print",
			group = "macOS/File",
			action = { type = "keystroke", mods = { "cmd" }, key = "p" },
		},
		{
			app = "macOS",
			key = "Cmd-w",
			desc = "Close Window/Tab",
			group = "macOS/File",
			action = { type = "keystroke", mods = { "cmd" }, key = "w" },
		},
		{
			app = "macOS",
			key = "Cmd-q",
			desc = "Quit App",
			group = "macOS/File",
			action = { type = "keystroke", mods = { "cmd" }, key = "q" },
		},
		{
			app = "macOS",
			key = "Cmd-n",
			desc = "New Window/Document",
			group = "macOS/File",
			action = { type = "keystroke", mods = { "cmd" }, key = "n" },
		},
		{
			app = "macOS",
			key = "Cmd-o",
			desc = "Open",
			group = "macOS/File",
			action = { type = "keystroke", mods = { "cmd" }, key = "o" },
		},
		{
			app = "macOS",
			key = "Cmd-f",
			desc = "Find",
			group = "macOS/Edit",
			action = { type = "keystroke", mods = { "cmd" }, key = "f" },
		},
	}
end

local function parseKarabinerShell(shellCommand)
	local winAction = shellCommand:match("hammerspoon://window%?action=([^'&%s]+)")
	if winAction then
		return { type = "window", action = winAction }
	end

	local encodedAppName = shellCommand:match("hammerspoon://app%?name=([^'&%s]+)")
	if encodedAppName then
		local appName = encodedAppName:gsub("%%(%x%x)", function(hex)
			return string.char(tonumber(hex, 16))
		end)
		return { type = "launch", app = appName }
	end

	local hsEvent = shellCommand:match("hammerspoon://([%w%-]+)")
	if hsEvent then
		return { type = "hammerspoon", event = hsEvent }
	end

	local quitName = shellCommand:match('quit app "([^"]+)"')
	if quitName then
		return { type = "quit", app = quitName }
	end

	local url = shellCommand:match("open%s+'(https?://[^']+)'") or shellCommand:match("open%s+(https?://%S+)")
	if url then
		return { type = "url", url = url }
	end

	return nil
end

local function parseOpenAppLayer(manipulator)
	local from = manipulator.from or {}
	if not from.key_code then
		return nil
	end

	local hasOpenApp = false
	local sublayer = nil
	for _, condition in ipairs(manipulator.conditions or {}) do
		if condition.type == "variable_if" and condition.value == 1 then
			if condition.name == "open_app" then
				hasOpenApp = true
			else
				local s = condition.name:match("^open_app_sublayer_(.+)$")
				if s then
					hasOpenApp = true
					sublayer = s
				end
			end
		end
	end

	if not hasOpenApp then
		return nil
	end

	local key = "tab"
	if sublayer then
		key = key .. "+" .. string.lower(keyCodeToLabel(sublayer))
	end
	key = key .. "+" .. string.lower(keyCodeToLabel(from.key_code))

	local group = "Karabiner/OpenApp/root"
	if sublayer == "w" then
		group = "Karabiner/Window"
	elseif sublayer == "h" then
		group = "Karabiner/Hammerspoon"
	elseif sublayer then
		group = "Karabiner/OpenApp/" .. keyCodeToLabel(sublayer)
	end

	return key, group
end

local function parseKarabinerShortcuts(configDir)
	local shortcuts = {}
	local raw = readFile(configDir .. "/sources/karabiner.json")
	if not raw then
		return shortcuts
	end

	local decoded = hs.json.decode(raw)
	if not decoded then
		return shortcuts
	end

	local profile = decoded.profiles and decoded.profiles[1]
	if not profile or not profile.complex_modifications then
		return shortcuts
	end

	for _, rule in ipairs(profile.complex_modifications.rules or {}) do
		local ruleDesc = rule.description or ""

		if ruleDesc:match("^f24 %-%> Hyper") then
			addShortcut(shortcuts, {
				app = "Karabiner",
				key = "F24",
				desc = "Hyper Trigger Key",
				group = "Karabiner/System",
			})
		elseif ruleDesc:match("^Caps Lock %-%>") then
			addShortcut(shortcuts, {
				app = "Karabiner",
				key = "Caps Lock",
				desc = "Control (Escape + English if alone)",
				group = "Karabiner/System",
			})
		elseif ruleDesc:match("^Right Command %-%>") then
			addShortcut(shortcuts, {
				app = "Karabiner",
				key = "Right Command",
				desc = "Command (Chinese if alone)",
				group = "Karabiner/System",
			})
		elseif ruleDesc:match("^F13 %-%> English") then
			addShortcut(shortcuts, {
				app = "Karabiner",
				key = "F13 / F14",
				desc = "Switch Input: English / Chinese",
				group = "Karabiner/System",
			})
		end

		for _, manipulator in ipairs(rule.manipulators or {}) do
			local desc = manipulator.description or ""
			local to = manipulator.to or {}
			local shellCommand = to[1] and to[1].shell_command
			if shellCommand then
				local action = parseKarabinerShell(shellCommand)
				if action then
					local layerKey, layerGroup = parseOpenAppLayer(manipulator)
					if layerKey and desc ~= "" and not desc:match("^Toggle open_app") then
						local prettyDesc = desc
						if prettyDesc:match("^Open https?://") then
							prettyDesc = "Site: " .. prettyDesc:gsub("^Open%s+", "")
						elseif prettyDesc:match("^Open ") then
							prettyDesc = "App: " .. prettyDesc:gsub("^Open%s+", "")
						end

						addShortcut(shortcuts, {
							app = "Karabiner",
							key = layerKey,
							desc = prettyDesc,
							group = layerGroup,
							action = action,
						})
					elseif desc == "Hammerspoon: toggle-cheatsheet" then
						addShortcut(shortcuts, {
							app = "Karabiner",
							key = "tab+h+/",
							desc = "Show Cheatsheet",
							group = "Karabiner/Hammerspoon",
							action = action,
						})
					elseif ruleDesc == "Cmd+Shift+W -> Hammerspoon Window Close" then
						addShortcut(shortcuts, {
							app = "Karabiner",
							key = "Cmd-Shift-w",
							desc = "Close Window (via Hammerspoon)",
							group = "Karabiner/System",
							action = action,
						})
					end
				end
			end
		end
	end

	return shortcuts
end

local function parseMarkdownRow(line)
	line = line:match("^%s*(.-)%s*$")
	if not line:match("^|.*|$") then
		return nil
	end

	local cells, cell = {}, ""
	local body = line:sub(2, -2)
	local i = 1
	while i <= #body do
		local char = body:sub(i, i)
		if char == "\\" and body:sub(i + 1, i + 1) == "|" then
			cell = cell .. "|"
			i = i + 2
		elseif char == "|" then
			table.insert(cells, cell:match("^%s*(.-)%s*$"))
			cell = ""
			i = i + 1
		else
			cell = cell .. char
			i = i + 1
		end
	end
	table.insert(cells, cell:match("^%s*(.-)%s*$"))
	return cells
end

local function parseRexShortcuts(configDir)
	local shortcuts = {}
	local content = readFile(configDir .. "/sources/rex-guide.md")
	if not content then
		return shortcuts
	end

	local inSection, inTable = false, false
	for line in content:gmatch("[^\r\n]+") do
		if line:match("^##%s+日常键位%s*$") then
			inSection = true
		elseif inSection and line:match("^%s*#+%s") then
			break
		elseif inSection then
			local cells = parseMarkdownRow(line)
			if cells and #cells == 2 then
				if cells[1]:match("^:?-+:?$") and cells[2]:match("^:?-+:?$") then
					inTable = true
				elseif inTable then
					addShortcut(shortcuts, {
						app = "Rex",
						key = cells[1]:gsub("`+", ""):gsub("^前缀%s+", "Ctrl+A > "),
						desc = cells[2]:gsub("`+", ""),
						group = "Rex/Core",
					})
				end
			elseif inTable then
				break
			end
		end
	end
	return shortcuts
end

local function formatActionId(actionId)
	local words = {}
	for token in actionId:gmatch("[^.]+") do
		table.insert(words, token)
	end
	if #words == 0 then
		return actionId
	end
	return words[#words]
end

local function parseNeovimShortcuts(configDir)
	local shortcuts = {}
	local content = readFile(configDir .. "/sources/neovim-keymaps.lua")
	if not content then
		return shortcuts
	end

	local seen = {}
	for line in content:gmatch("[^\r\n]+") do
		local key = line:match('keymap%([^,]+,%s*"([^"]+)"')
		local action = line:match("action%('([^']+)'%)")
		if key and action then
			local id = "Neovim/VSCode|" .. key .. "|" .. action
			if not seen[id] then
				seen[id] = true
				addShortcut(shortcuts, {
					app = "Neovim",
					key = key,
					desc = "VSCode Action: " .. formatActionId(action),
					group = "Neovim/VSCode",
				})
			end
		end
	end

	return shortcuts
end

local function buildShortcuts()
	local configDir = resolveConfigDir()
	local shortcuts = {}

	for _, s in ipairs(parseRexShortcuts(configDir)) do
		addShortcut(shortcuts, s)
	end
	for _, s in ipairs(parseKarabinerShortcuts(configDir)) do
		addShortcut(shortcuts, s)
	end
	for _, s in ipairs(parseNeovimShortcuts(configDir)) do
		addShortcut(shortcuts, s)
	end
	for _, s in ipairs(baseShortcuts()) do
		addShortcut(shortcuts, s)
	end

	return shortcuts
end

local function allShortcuts()
	if not shortcutsCache then
		shortcutsCache = buildShortcuts()
	end
	return shortcutsCache
end

local patternAliases = {
	["wechat"] = "weixin wx 微信",
	["typeless"] = "type 打字",
	["system settings"] = "settings 设置 系统设置",
	["hammerspoon"] = "hammer hs",
	["github"] = "gh github",
	["chrome"] = "google browser 浏览器",
	["rex"] = "terminal 终端 session 会话 pane 窗格",
	["复制"] = "copy clipboard 剪贴板",
	["neovim"] = "nvim vim",
	["document"] = "documents doc 文件 文档 finder",
	["documents"] = "document doc 文件夹 finder",
}

local function aliasText(item)
	local parts = { item.app or "", item.group or "", item.key or "", item.desc or "" }
	local haystack = string.lower(table.concat(parts, " "))
	for pattern, aliases in pairs(patternAliases) do
		if haystack:find(pattern, 1, true) then
			table.insert(parts, aliases)
		end
	end
	if haystack:find("cmd", 1, true) then
		table.insert(parts, "command")
	end
	if haystack:find("ctrl", 1, true) then
		table.insert(parts, "control")
	end
	if haystack:find("opt", 1, true) then
		table.insert(parts, "option alt")
	end
	return string.lower(table.concat(parts, " "))
end

local function parseQuery(query)
	local groups = {}
	local terms = {}
	local normalized = string.lower(query or "")
	for token in normalized:gmatch("%S+") do
		local groupToken = token:match("^group:(.+)$")
		if groupToken and groupToken ~= "" then
			table.insert(groups, groupToken)
		else
			table.insert(terms, token)
		end
	end
	return groups, terms
end

local function containsAllTerms(haystack, terms)
	for _, term in ipairs(terms) do
		if not haystack:find(term, 1, true) then
			return false
		end
	end
	return true
end

local function matchesGroups(item, groupTokens)
	if #groupTokens == 0 then
		return true
	end
	local g = string.lower(item.group or "")
	for _, token in ipairs(groupTokens) do
		if not g:find(token, 1, true) then
			return false
		end
	end
	return true
end

local function executeShortcut(item)
	if not item then
		return
	end

	local action = item.action
	if (not action) and item.app == "Karabiner" then
		local appName = (item.desc or ""):match("^App:%s+(.+)$")
		if appName then
			action = { type = "launch", app = appName }
		end
		local siteUrl = (item.desc or ""):match("^Site:%s+(.+)$")
		if siteUrl and not action then
			if not siteUrl:match("^https?://") then
				siteUrl = "https://" .. siteUrl
			end
			action = { type = "url", url = siteUrl }
		end
		local quitName = (item.desc or ""):match("^Quit:%s+(.+)$")
		if quitName and not action then
			action = { type = "quit", app = quitName }
		end
	end

	if not action then
		hs.alert.show("该条目暂不支持直接触发")
		return
	end

	if action.type == "window" then
		hs.urlevent.openURL("hammerspoon://window?action=" .. action.action)
		return
	end
	if action.type == "hammerspoon" then
		hs.urlevent.openURL("hammerspoon://" .. action.event)
		return
	end
	if action.type == "launch" then
		require("window").focusApp(action.app)
		return
	end
	if action.type == "quit" then
		local app = hs.application.get(action.app)
		if app then
			app:kill()
		end
		return
	end
	if action.type == "url" then
		hs.urlevent.openURL(action.url)
		return
	end
	if action.type == "open_path" then
		local path = action.path or ""
		if path:match("^~/") then
			local home = os.getenv("HOME") or hs.fs.pathToAbsolute("~") or ""
			if home ~= "" then
				path = home .. path:sub(2)
			end
		end
		local absolute = hs.fs.pathToAbsolute(path) or path
		openPath(absolute)
		return
	end
	if action.type == "keystroke" then
		hs.eventtap.keyStroke(action.mods or {}, action.key or "", 0)
		return
	end

	hs.alert.show("该条目暂不支持直接触发")
end

local function generateChoices(query)
	local items = allShortcuts()
	local groupTokens, terms = parseQuery(query)
	local normalizedQuery = string.lower(query or "")

	local filtered = {}
	for _, item in ipairs(items) do
		local searchable = aliasText(item)
		local matchedGroup = matchesGroups(item, groupTokens)
		if matchedGroup and containsAllTerms(searchable, terms) then
			table.insert(filtered, item)
		end
	end

	local function score(item)
		local s = 0
		local desc = string.lower(item.desc or "")
		local group = string.lower(item.group or "")
		local key = string.lower(item.key or "")

		if normalizedQuery ~= "" then
			if desc == normalizedQuery then
				s = s + 200
			elseif desc:find(normalizedQuery, 1, true) then
				s = s + 80
			end
			if key:find(normalizedQuery, 1, true) then
				s = s + 40
			end
			if group:find(normalizedQuery, 1, true) then
				s = s + 30
			end
		end

		for _, term in ipairs(terms) do
			if desc:find(term, 1, true) then
				s = s + 20
			elseif group:find(term, 1, true) then
				s = s + 12
			elseif key:find(term, 1, true) then
				s = s + 10
			end
		end

		local actionType = item.action and item.action.type or ""
		if actionType == "open_path" then
			s = s + 25
		elseif actionType == "launch" or actionType == "window" or actionType == "url" then
			s = s + 10
		end

		return s
	end

	table.sort(filtered, function(a, b)
		local sa = score(a)
		local sb = score(b)
		if sa ~= sb then
			return sa > sb
		end
		if (a.group or "") == (b.group or "") then
			return (a.desc or "") < (b.desc or "")
		end
		return (a.group or "") < (b.group or "")
	end)

	local choices = {}
	if (query and query ~= "") and #filtered > 0 and #groupTokens == 0 then
		table.insert(choices, {
			text = "Run Top Result",
			subText = string.format("Press Enter to run: %s", filtered[1].desc or ""),
			valid = true,
			isRunTop = true,
			item = filtered[1],
		})
	end

	for _, item in ipairs(filtered) do
		table.insert(choices, {
			text = string.format("%s  ->  %s", item.key or "", item.desc or ""),
			subText = string.format("[%s] %s", item.group or item.app, item.app),
			valid = true,
			item = item,
		})
	end

	return choices
end

function M.toggle()
	shortcutsCache = buildShortcuts()

	if not chooser then
		chooser = hs.chooser.new(function(choice)
			if not choice then
				return
			end
			if choice.isRunTop and choice.item then
				executeShortcut(choice.item)
				chooser:hide()
				return
			end
			if choice.item then
				executeShortcut(choice.item)
				chooser:hide()
			end
		end)
		chooser:choices(generateChoices(""))
		chooser:queryChangedCallback(function(q)
			chooser:choices(generateChoices(q))
		end)
		chooser:rows(14)
		chooser:width(42)
		chooser:bgDark(true)
	end

	if chooser:isVisible() then
		chooser:hide()
	else
		inputSource.switchToEnglish()
		chooser:show()
	end
end

local previousShutdown
local shutdown
local initialized = false

function M.stop()
	if openPathToken then finishOpenPathTask(openPathToken, true) end
	if chooser then
		pcall(chooser.hide, chooser)
		if chooser.delete then pcall(chooser.delete, chooser) end
		chooser = nil
	end
	if hotkey then
		pcall(hotkey.delete, hotkey)
		hotkey = nil
	end
	if hs.urlevent and hs.urlevent.bind then hs.urlevent.bind("toggle-cheatsheet", nil) end
	if shutdown and hs.shutdownCallback == shutdown then
		hs.shutdownCallback = previousShutdown
	end
	initialized = false
end

function M.init()
	if initialized then return end
	initialized = true
	hs.urlevent.bind("toggle-cheatsheet", function()
		M.toggle()
	end)

	hotkey = hs.hotkey.bind({ "alt" }, "space", function()
		M.toggle()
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

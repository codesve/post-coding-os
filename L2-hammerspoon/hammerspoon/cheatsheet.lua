local M = {}

local chooser = nil
local shortcutsCache = nil
local hotkey = nil
local openPathTask = nil
local openPathToken = nil
local inputSource = require("input_source")
local ORCA_BUNDLE_ID = "com.stablyai.orca"
local ORCA_FRONTMOST_ALERT = "该快捷键仅在 Orca 前台时生效，请先切换到 Orca 窗口。"
local ORCA_BOT_ERROR_MESSAGES = {
	disabled = "当前不在 Orca 前台或 Bot 切换快捷键已停用",
	stopped = "Orca Bot 切换模块已停止",
	invalid_index = "无效的 Bot 序号",
	no_window = "未找到有效的 Orca 前台窗口",
	no_target = "未找到目标 Bot 条目",
	focus_changed = "焦点已离开 Orca 或窗口已变化",
	click_failed = "无法点击目标 Bot 条目",
}

local function showOrcaBotFailure(reason)
	hs.alert.show("切换 Orca Bot 失败：" .. (ORCA_BOT_ERROR_MESSAGES[reason] or tostring(reason or "未知原因")))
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

local function parseOrcaMods(spec)
	if not spec or spec == "" then
		return {}
	end
	local mods = {}
	for mod in spec:gmatch("[^,]+") do
		table.insert(mods, mod)
	end
	return mods
end

local function orcaShortcuts()
	local shortcuts = {}
	local function add(group, key, desc, modsSpec, actionKey, actionType, orcaAction)
		local action = nil
		if actionType == "orca_bot_new_chat" then
			action = {
				type = "orca_bot_new_chat",
				requireFrontmostBundleId = ORCA_BUNDLE_ID,
			}
		elseif actionType == "orca_key" then
			action = {
				type = "orca_key",
				name = orcaAction,
				requireFrontmostBundleId = ORCA_BUNDLE_ID,
			}
		elseif actionKey then
			action = {
				type = "keystroke",
				mods = parseOrcaMods(modsSpec),
				key = actionKey,
				requireFrontmostBundleId = ORCA_BUNDLE_ID,
			}
			local botIndex = group == "Global" and desc:match("^切换第 (%d+) 个 Bot")
			if botIndex then
				action.orcaBotIndex = tonumber(botIndex)
			end
		end
		addShortcut(shortcuts, {
			app = "Orca",
			key = key,
			desc = desc,
			group = "Orca/" .. group,
			action = action,
		})
	end
	local entries = {
			{ "Global", "Cmd-p", "打开文件（Go to File）", "cmd", "p" },
			{ "Global", "Cmd-,", "打开设置（Open Settings）", "cmd", "," },
			{ "Global", "Cmd-Shift-r", "强制重新加载（Force Reload）", "cmd,shift", "r" },
			{ "Global", "Cmd-k", "搜索全部 / 打开 Worktree 面板（Search everything / Open Worktree Palette）", "cmd", "k" },
			{ "Global", "Cmd-Shift-Up", "上一个工作区（Previous worktree）", "cmd,shift", "up" },
			{ "Global", "Cmd-Shift-Down", "下一个工作区（Next worktree）", "cmd,shift", "down" },
			{ "Global", "Cmd-n", "新建工作区（Create worktree）", "cmd", "n" },
			{ "Global", "Cmd-Shift-n", "新建工作区（Create worktree）", "cmd,shift", "n" },
			{ "Global", "Cmd-Opt-n", "重开当前 Bot 的新聊天（Restart Home Chat / New chat；Hammerspoon 二次确认）", "cmd,alt", "n", "orca_bot_new_chat" },
			{ "Global", "Cmd-Opt-r", "重命名工作区（Rename worktree）", "cmd,alt", "r" },
			{ "Global", "Cmd-Shift-Backspace", "删除所选工作区（Delete Selected Workspace）", "cmd,shift", "delete" },
			{ "Global", "Cmd-1", "切换第 1 个 Bot（Select Bot，Orca 前台）", "cmd", "1" },
			{ "Global", "Cmd-2", "切换第 2 个 Bot（Select Bot，Orca 前台）", "cmd", "2" },
			{ "Global", "Cmd-3", "切换第 3 个 Bot（Select Bot，Orca 前台）", "cmd", "3" },
			{ "Global", "Cmd-4", "切换第 4 个 Bot（Select Bot，Orca 前台）", "cmd", "4" },
			{ "Global", "Cmd-5", "切换第 5 个 Bot（Select Bot，Orca 前台）", "cmd", "5" },
			{ "Global", "Cmd-6", "切换第 6 个 Bot（Select Bot，Orca 前台）", "cmd", "6" },
			{ "Global", "Cmd-7", "切换第 7 个 Bot（Select Bot，Orca 前台）", "cmd", "7" },
			{ "Global", "Cmd-8", "切换第 8 个 Bot（Select Bot，Orca 前台）", "cmd", "8" },
			{ "Global", "Cmd-9", "切换第 9 个 Bot（Select Bot，Orca 前台）", "cmd", "9" },
			{ "Global", "Cmd-e", "听写（Dictation）", "cmd", "e" },
			{ "Global", "Cmd-Opt-x", "打开插件（Open Plugins）", "cmd,alt", "x" },
			{ "Global", "Cmd-b", "切换左侧栏（Toggle Left Sidebar / Toggle Sidebar）", "cmd", "b" },
			{ "Global", "Cmd-l", "切换右侧栏（Toggle Right Sidebar）", "cmd", "l" },
			{ "Global", "Cmd-Shift-e", "显示资源管理器（Show Explorer）", "cmd,shift", "e" },
			{ "Global", "Cmd-Shift-f", "显示搜索（Show Search）", "cmd,shift", "f" },
			{ "Global", "Cmd-Shift-g", "显示源代码管理（Show Source Control）", "cmd,shift", "g" },
			{ "Global", "Cmd-Shift-i", "显示端口（Show Ports）", "cmd,shift", "i" },
			{ "Global", "Cmd-Shift-0", "聚焦工作区列表（Focus worktree list）", "cmd,shift", "0" },
			{ "Global", "Cmd-Opt-a", "切换浮动终端（Toggle Floating Terminal）", "cmd,alt", "a" },
			{ "Global", "Cmd-Opt-Shift-a", "最大化浮动工作区面板（Maximize Floating Workspace Panel）", "cmd,alt,shift", "a" },
			{ "Global", "Cmd-=", "放大界面（Zoom In）", "cmd", "=" },
			{ "Global", "Cmd-Shift-+", "放大界面（Zoom In）", "cmd,shift", "=" },
			{ "Global", "Cmd-NumpadAdd", "放大界面（Zoom In，小键盘 pad+）", "cmd", "pad+" },
			{ "Global", "Cmd--", "缩小界面（Zoom Out）", "cmd", "-" },
			{ "Global", "Cmd-NumpadSubtract", "缩小界面（Zoom Out，小键盘 pad-）", "cmd", "pad-" },
			{ "Global", "Cmd-0", "重置界面大小（Reset Size）", "cmd", "0" },
			{ "Global", "Cmd-Opt-Left", "工作区历史后退（Worktree History Back）", "cmd,alt", "left" },
			{ "Global", "Cmd-Opt-Right", "工作区历史前进（Worktree History Forward）", "cmd,alt", "right" },
			{ "Global", "Cmd-f", "搜索当前页面（Search this page）", "cmd", "f" },
			{ "Global", "Cmd-Opt-p", "折叠 / 展开所有项目（Collapse / Expand All Projects）", "cmd,alt", "p" },
			{ "Global", "Cmd-Opt-i", "切换开发者工具（Toggle Developer Tools，Orca 菜单快捷键，不在可配置快捷键列表）", "cmd,alt", "i" },
			{ "Tabs", "Cmd-t", "新建终端标签页（New terminal tab）", "cmd", "t" },
			{ "Tabs", "Cmd-Opt-t", "新建 Agent 标签页（默认 Agent）（New agent tab (default agent)）", "cmd,alt", "t" },
			{ "Tabs", "Cmd-Shift-b", "新建浏览器标签页（New browser tab）", "cmd,shift", "b" },
			{ "Tabs", "Cmd-Opt-b", "在右侧分屏新建浏览器标签页（New browser tab in right split）", "cmd,alt", "b" },
			{ "Tabs", "Cmd-Opt-Shift-e", "新建移动模拟器标签页（New mobile emulator tab）", "cmd,alt,shift", "e" },
			{ "Tabs", "Cmd-Shift-m", "新建 Markdown 标签页（New markdown tab）", "cmd,shift", "m" },
			{ "Tabs", "Cmd-Shift-o", "打开 Markdown 标签页（Open markdown tab）", "cmd,shift", "o" },
			{ "Tabs", "Cmd-w", "关闭当前标签页（Close active tab）", "cmd", "w" },
			{ "Tabs", "Cmd-Opt-w", "关闭所有编辑器标签页（Close all editor tabs）", "cmd,alt", "w" },
			{ "Tabs", "Cmd-r", "重命名当前标签页（Rename active tab）", "cmd", "r" },
			{ "Tabs", "Cmd-Shift-t", "重新打开已关闭的标签页（Reopen closed tab）", "cmd,shift", "t" },
			{ "Tab Navigation", "Cmd-Opt-]", "下一个同类型标签页（Next tab (same type)）", "cmd,alt", "]" },
			{ "Tab Navigation", "Cmd-Opt-[", "上一个同类型标签页（Previous tab (same type)）", "cmd,alt", "[" },
			{ "Tab Navigation", "Cmd-Shift-]", "下一个标签页（所有类型）（Next tab (all types)）", "cmd,shift", "]" },
			{ "Tab Navigation", "Cmd-Shift-[", "上一个标签页（所有类型）（Previous tab (all types)）", "cmd,shift", "[" },
			{ "Tab Navigation", "Ctrl-Tab", "上一个最近使用的标签页（Previous recent tab）", "ctrl", "tab" },
			{ "Tab Navigation", "Ctrl-PageDown", "下一个终端标签页（Next terminal tab）", "ctrl", "pagedown" },
			{ "Tab Navigation", "Ctrl-PageUp", "上一个终端标签页（Previous terminal tab）", "ctrl", "pageup" },
			{ "Tab Navigation", "Ctrl-1", "选择第 1 个标签页（Select Tab；Orca 提示与 Mission Control 冲突）", "ctrl", "1" },
			{ "Tab Navigation", "Ctrl-2", "选择第 2 个标签页（Select Tab；Orca 提示与 Mission Control 冲突）", "ctrl", "2" },
			{ "Tab Navigation", "Ctrl-3", "选择第 3 个标签页（Select Tab；Orca 提示与 Mission Control 冲突）", "ctrl", "3" },
			{ "Tab Navigation", "Ctrl-4", "选择第 4 个标签页（Select Tab；Orca 提示与 Mission Control 冲突）", "ctrl", "4" },
			{ "Tab Navigation", "Ctrl-5", "选择第 5 个标签页（Select Tab；Orca 提示与 Mission Control 冲突）", "ctrl", "5" },
			{ "Tab Navigation", "Ctrl-6", "选择第 6 个标签页（Select Tab；Orca 提示与 Mission Control 冲突）", "ctrl", "6" },
			{ "Tab Navigation", "Ctrl-7", "选择第 7 个标签页（Select Tab；Orca 提示与 Mission Control 冲突）", "ctrl", "7" },
			{ "Tab Navigation", "Ctrl-8", "选择第 8 个标签页（Select Tab；Orca 提示与 Mission Control 冲突）", "ctrl", "8" },
			{ "Tab Navigation", "Ctrl-9", "选择第 9 个标签页（Select Tab；Orca 提示与 Mission Control 冲突）", "ctrl", "9" },
			{ "Browser", "Cmd-f", "在浏览器中查找（Find in Browser）", "cmd", "f" },
			{ "Browser", "Cmd-[", "浏览器后退（Go Back in Browser）", "cmd", "[" },
			{ "Browser", "Cmd-]", "浏览器前进（Go Forward in Browser）", "cmd", "]" },
			{ "Browser", "Cmd-y", "显示浏览器历史（Show Browser History）", "cmd", "y" },
			{ "Browser", "Cmd-r", "重新加载浏览器页面（Reload Browser Page）", "cmd", "r" },
			{ "Browser", "Cmd-Shift-r", "强制重新加载浏览器页面（Hard Reload Browser Page）", "cmd,shift", "r" },
			{ "Browser", "Cmd-l", "聚焦浏览器地址栏（Focus Browser Address Bar）", "cmd", "l" },
			{ "Browser", "Cmd-c", "抓取页面元素（Grab Page Element）", "cmd", "c" },
			{ "Browser", "Cmd-Shift-c", "标注页面元素（Annotate Page Element）", "cmd,shift", "c" },
			{ "Editors", "Cmd-f", "在编辑器中查找（Find in editor）", "cmd", "f" },
			{ "Editors", "Cmd-Opt-f", "在编辑器中替换（Replace in editor）", "cmd,alt", "f" },
			{ "Editors", "Cmd-s", "保存文件（Save File）", "cmd", "s" },
			{ "Editors", "Cmd-Shift-v", "显示 Markdown 预览（Show Markdown Preview）", "cmd,shift", "v" },
			{ "Editors", "Opt-z", "切换自动换行（Toggle Word Wrap）", "alt", "z" },
			{ "Editors", "Cmd-Opt-c", "复制上下文（Copy Context）", "cmd,alt", "c" },
			{ "Editors", "Shift-F7", "跳到上一个更改（Go to Previous Change）", "shift", "f7" },
			{ "Editors", "F7", "跳到下一个更改（Go to Next Change）", "", "f7" },
			{ "Editors", "Cmd-Shift-a", "添加评审备注（Add Review Note）", "cmd,shift", "a" },
			{ "Editors", "Ctrl--", "导航后退（Navigate Back）", "ctrl", "-" },
			{ "Editors", "Ctrl-Shift-_", "导航前进（Navigate Forward，Underscore 绑定）", "ctrl,shift", "-" },
			{ "Editors", "Ctrl-Shift--", "导航前进（Navigate Forward，Minus 绑定）", "ctrl,shift", "-" },
			{ "Editors", "Cmd-Shift-s", "跳转到工作区符号（Go to Symbol in Workspace）", "cmd,shift", "s" },
			{ "File Explorer", "Cmd-z", "撤销文件操作（Undo file operation）", "cmd", "z" },
			{ "File Explorer", "Cmd-Shift-z", "重做文件操作（Redo file operation）", "cmd,shift", "z" },
			{ "File Explorer", "Cmd-Opt-c", "复制文件路径（Copy file path）", "cmd,alt", "c" },
			{ "File Explorer", "Cmd-Opt-Shift-c", "复制相对文件路径（Copy relative file path）", "cmd,alt,shift", "c" },
			{ "File Explorer", "Cmd-Backspace", "删除文件（Delete file）", "cmd", "delete" },
			{ "File Explorer", "Delete", "删除文件（Delete file）；Delete 为前向删除键（Forward Delete）", "", "forwarddelete" },
			{ "File Explorer", "Cmd-Shift-.", "切换隐藏文件（Toggle dotfiles）", "cmd,shift", "." },
			{ "Settings", "Cmd-f", "搜索设置（Search Settings）", "cmd", "f" },
			{ "Terminal Panes", "Cmd-c", "复制终端选中内容（Copy terminal selection）", "cmd", "c" },
			{ "Terminal Panes", "Cmd-a", "选择全部终端文本（Select all terminal text）", "cmd", "a" },
			{ "Terminal Panes", "Cmd-v", "粘贴到终端（Paste into terminal）", "cmd", "v" },
			{ "Terminal Panes", "Cmd-f", "搜索当前终端窗格（Search active pane）", "cmd", "f" },
			{ "Terminal Panes", "Cmd-]", "聚焦下一个窗格（Focus next pane）", "cmd", "]" },
			{ "Terminal Panes", "Cmd-[", "聚焦上一个窗格（Focus previous pane）", "cmd", "[" },
			{ "Terminal Panes", "Cmd-Shift-Enter", "展开 / 折叠窗格（Expand / collapse pane）", "cmd,shift", "return" },
			{ "Terminal Panes", "Cmd-w", "关闭当前窗格（Close active pane）", "cmd", "w" },
			{ "Terminal Panes", "Cmd-d", "向右分屏终端（Split terminal right）", "cmd", "d" },
			{ "Terminal Panes", "Cmd-Shift-d", "向下分屏终端（Split terminal down）", "cmd,shift", "d" },
			{ "Chat", "Cmd-f", "在聊天中查找（Find in chat）", "cmd", "f" },
			{ "Chat", "Cmd-Shift-j", "切换聊天 UI 与终端（Switch between Chat UI and terminal）", "cmd,shift", "j" },
			{ "Bots", "Cmd-[", "返回条目列表（Back to Items）", "cmd", "[" },
			{ "Bots", "Cmd-Opt-Up", "上一个条目（Previous item）", "cmd,alt", "up" },
			{ "Bots", "Cmd-Opt-Down", "下一个条目（Next item）", "cmd,alt", "down" },
			{ "Hammerspoon", "Cmd-Ctrl-b", "展开 / 收起 Bots 侧栏分组（Toggle Bots section；Hammerspoon）", "cmd,ctrl", nil, "orca_key", "toggle_bots_section" },
			{ "Hammerspoon", "Cmd-Ctrl-p", "展开 / 收起当前 Workspaces / Threads 侧栏分组（Toggle merged Workspaces/Threads section；Hammerspoon）", "cmd,ctrl", nil, "orca_key", "toggle_projects_section" },
			{ "Hammerspoon", "Cmd-Ctrl-t", "展开 / 收起当前 Workspaces / Threads 侧栏分组（Toggle merged Workspaces/Threads section；Hammerspoon）", "cmd,ctrl", nil, "orca_key", "toggle_threads_section" },
			{ "Hammerspoon", "Cmd-Ctrl-e", "展开 / 收起当前 Bot 聊天（无选中 Bot 时用当前会话所属 Bot；Hammerspoon）", "cmd,ctrl", nil, "orca_key", "toggle_bot_chats" },
			{ "Hammerspoon", "Cmd-Ctrl-o", "打开当前 Bot 的待办 Item（优先 Needs you，组内优先 Home 会话，再按列表顺序；Hammerspoon）", "cmd,ctrl", nil, "orca_key", "activate_item" },
			{ "Hammerspoon", "Cmd-Ctrl-h", "打开当前 Bot 明细首页（直达总览，含退出 Item 详情 / 设置页；Hammerspoon）", "cmd,ctrl", nil, "orca_key", "open_bot_home" },
			{ "Hammerspoon", "Cmd-Ctrl-,", "打开当前 Bot 设置页（Bot settings；Hammerspoon）", "cmd,ctrl", nil, "orca_key", "open_bot_settings" },
	}
	for _, entry in ipairs(entries) do
		add(entry[1], entry[2], entry[3], entry[4], entry[5], entry[6], entry[7])
	end
	return shortcuts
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
	local hasOpenOrca = false
	for _, s in ipairs(parseKarabinerShortcuts(configDir)) do
		if s.action and s.action.type == "launch" and s.action.app == "Orca" then
			if not hasOpenOrca then
				hasOpenOrca = true
				addShortcut(shortcuts, {
					app = "Orca",
					key = s.key,
					desc = "打开 Orca",
					group = "Orca/Core",
					action = s.action,
				})
			end
		else
			addShortcut(shortcuts, s)
		end
	end
	for _, s in ipairs(parseNeovimShortcuts(configDir)) do
		addShortcut(shortcuts, s)
	end
	for _, s in ipairs(orcaShortcuts()) do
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
	["orca"] = "机器人 工作区 worktree",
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
	if item.app == "Orca" and not haystack:find("tab navigation", 1, true) then
		table.insert(parts, "bot")
	end
	if item.app == "Orca" then
		local key = item.key or ""
		if item.group == "Orca/Global" and key:match("^Cmd%-[1-9]$") then
			table.insert(parts, "选 bot 选择 bot 选机器人 选择机器人 切换 bot")
		elseif item.group == "Orca/Tab Navigation" and key:match("^Ctrl%-[1-9]$") then
			table.insert(parts, "选标签页 选择标签页 选标签 选择标签")
		elseif key == "Cmd-Shift-Backspace" then
			table.insert(parts, "删除工作区 删工作区 删除所选工作区 删所选工作区")
		elseif key == "Cmd-Backspace" or key == "Delete" then
			table.insert(parts, "删除文件 删文件")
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

local function frontmostApplicationInfo()
	if not (hs and hs.application and type(hs.application.frontmostApplication) == "function") then
		return nil, nil
	end
	local ok, app = pcall(hs.application.frontmostApplication)
	if not ok or not app then
		return nil, nil
	end
	local okBundle, bundleId = pcall(function()
		return app:bundleID()
	end)
	if not okBundle or type(bundleId) ~= "string" then
		return app, nil
	end
	return app, bundleId
end

local function currentBundleId()
	local _, bundleId = frontmostApplicationInfo()
	return bundleId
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
	if action.type == "orca_key" then
		local _, frontmostBundleId = frontmostApplicationInfo()
		if action.requireFrontmostBundleId and frontmostBundleId ~= action.requireFrontmostBundleId then
			hs.alert.show(ORCA_FRONTMOST_ALERT)
			return
		end
		local ok, keys = pcall(require, "orca_keys")
		if not ok or type(keys) ~= "table" or type(keys.perform) ~= "function" then
			hs.alert.show("执行 Orca 快捷键失败：orca_keys 模块不可用")
			return
		end
		local called, result = pcall(keys.perform, action.name)
		if not called then
			hs.alert.show("执行 Orca 快捷键失败：" .. tostring(result))
		end
		return
	end
	if action.type == "orca_bot_new_chat" then
		local _, frontmostBundleId = frontmostApplicationInfo()
		if action.requireFrontmostBundleId and frontmostBundleId ~= action.requireFrontmostBundleId then
			hs.alert.show(ORCA_FRONTMOST_ALERT)
			return
		end
		local ok, bots = pcall(require, "orca_bots")
		if not ok or type(bots) ~= "table" or type(bots.newChat) ~= "function" then
			hs.alert.show("重开 Orca Bot 新聊天失败：orca_bots 模块不可用")
			return
		end
		local called, result = pcall(bots.newChat)
		if not called then
			hs.alert.show("重开 Orca Bot 新聊天失败：" .. tostring(result))
		end
		return
	end
	if action.type == "keystroke" then
		local targetApp, frontmostBundleId = frontmostApplicationInfo()
		local guarded = action.requireFrontmostBundleId
		if guarded and frontmostBundleId ~= action.requireFrontmostBundleId then
			hs.alert.show(ORCA_FRONTMOST_ALERT)
			return
		end
		if action.orcaBotIndex then
			local ok, bots = pcall(require, "orca_bots")
			if ok and type(bots) == "table" and type(bots.select) == "function" then
				local function onFailure(reason) showOrcaBotFailure(reason) end
				local called, selected, reason = pcall(bots.select, action.orcaBotIndex, onFailure)
				if not called then
					showOrcaBotFailure(tostring(selected))
				elseif not selected then
					showOrcaBotFailure(reason)
				end
				return
			end
		end
		if guarded then
			hs.eventtap.keyStroke(action.mods or {}, action.key or "", 0, targetApp)
		else
			hs.eventtap.keyStroke(action.mods or {}, action.key or "", 0)
		end
		return
	end

	hs.alert.show("该条目暂不支持直接触发")
end

local function generateChoices(query)
	local items = allShortcuts()
	local groupTokens, terms = parseQuery(query)
	local normalizedQuery = string.lower(query or "")

	local deleteIntent = normalizedQuery:find("删", 1, true)
		or normalizedQuery:find("delete", 1, true)
		or normalizedQuery:find("remove", 1, true)
		or normalizedQuery:find("移除", 1, true)
		or normalizedQuery:find("清除", 1, true)
	local function isOrcaDeleteItem(item)
		if item.app ~= "Orca" then
			return false
		end
		local action = item.action
		if action and (action.key == "delete" or action.key == "forwarddelete") then
			return true
		end
		local desc = string.lower(item.desc or "")
		return desc:find("删除", 1, true) ~= nil or desc:find("delete", 1, true) ~= nil
	end
	local function exactKeyMatch(item)
		local key = string.lower(item.key or "")
		if key == "" then return false end
		if normalizedQuery == key then return true end
		for _, term in ipairs(terms) do
			if term == key then return true end
		end
		return false
	end
	local function forbiddenDelete(item)
		if #terms == 0 then return false end
		return isOrcaDeleteItem(item) and not deleteIntent and not exactKeyMatch(item)
	end

	local filtered = {}
	for _, item in ipairs(items) do
		local searchable = aliasText(item)
		local matchedGroup = matchesGroups(item, groupTokens)
		if matchedGroup and containsAllTerms(searchable, terms) then
			table.insert(filtered, item)
		end
	end

	local frontmostBundleId = currentBundleId()
	local function hasWholeWord(haystack, term)
		if not term:match("^%a+$") then
			return false
		end
		local start = 1
		while true do
			local first, last = haystack:find(term, start, true)
			if not first then
				return false
			end
			local before = first > 1 and haystack:sub(first - 1, first - 1) or ""
			local after = last < #haystack and haystack:sub(last + 1, last + 1) or ""
			if not before:match("%a") and not after:match("%a") then
				return true
			end
			start = last + 1
		end
	end

	local function score(item)
		local s = 0
		local desc = string.lower(item.desc or "")
		local group = string.lower(item.group or "")
		local key = string.lower(item.key or "")
		local appName = string.lower(item.app or "")

		if normalizedQuery ~= "" then
			if key == normalizedQuery then
				s = s + 600
			elseif key:find(normalizedQuery, 1, true) then
				s = s + 40
			end
			if desc == normalizedQuery then
				s = s + 500
			elseif desc:find(normalizedQuery, 1, true) then
				s = s + 80
			end
			if group:find(normalizedQuery, 1, true) then
				s = s + 30
			end
		end

		for _, term in ipairs(terms) do
			if key == term then
				s = s + 400
			elseif desc == term then
				s = s + 300
			elseif hasWholeWord(desc, term) then
				s = s + 60
			elseif desc:find(term, 1, true) then
				s = s + 20
			elseif hasWholeWord(group, term) then
				s = s + 18
			elseif group:find(term, 1, true) then
				s = s + 12
			elseif hasWholeWord(key, term) then
				s = s + 15
			elseif key:find(term, 1, true) then
				s = s + 10
			end
		end

		local descTerms = {}
		for _, term in ipairs(terms) do
			if term ~= appName then
				table.insert(descTerms, term)
			end
		end
		if #descTerms > 1 then
			local phrase = table.concat(descTerms, " ")
			if desc:find(phrase, 1, true) then
				s = s + 120
			end
		end

		local actionType = item.action and item.action.type or ""
		if actionType == "open_path" then
			s = s + 25
		elseif actionType == "launch" or actionType == "window" or actionType == "url" then
			s = s + 10
		end
		if forbiddenDelete(item) then
			s = s - 100000
		end

		return s
	end

	local function contextPriority(item)
		local isOrca = item.app == "Orca"
		if frontmostBundleId == ORCA_BUNDLE_ID then
			return isOrca and 1 or 0
		end
		return isOrca and 0 or 1
	end

	table.sort(filtered, function(a, b)
		local sa = score(a)
		local sb = score(b)
		if sa ~= sb then
			return sa > sb
		end
		local pa = contextPriority(a)
		local pb = contextPriority(b)
		if pa ~= pb then
			return pa > pb
		end
		local descA = a.desc or ""
		local descB = b.desc or ""
		if #terms > 0 and #descA ~= #descB then
			return #descA < #descB
		end
		if (a.group or "") == (b.group or "") then
			return descA < descB
		end
		return (a.group or "") < (b.group or "")
	end)

	if #filtered > 0 and forbiddenDelete(filtered[1]) then
		filtered = {}
	end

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

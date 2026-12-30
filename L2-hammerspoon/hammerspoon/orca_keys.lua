-- Extra Orca shortcuts that the native keybinding catalog does not expose:
-- sidebar section toggles, bot chat folding and opening a Bot item from the
-- Home pane.
local M = {}

local CLI_TIMEOUT_SECONDS = 15
local REMOTE_CLI_TIMEOUT_SECONDS = 40
local AGENT_SESSION_ENV = "ORCA_AGENT_SESSION_ID"
local MAX_ITEM_OUTPUT_BYTES = 8 * 1024 * 1024
local TERMINATE_CLEANUP_POLL_DELAY = 0.02
local TERMINATE_CLEANUP_SLOW_POLL_DELAY = 0.20
local ITEM_COMMAND_SHELL = "/bin/sh"
-- Every caller-controlled value is passed as a positional argument. The
-- redirect shell only applies umask and redirects stdout/stderr to the two
-- private temp paths before exec'ing the CLI argv unchanged.
local ITEM_COMMAND_SCRIPT = 'umask 077; out="$1"; err="$2"; shift 2; exec "$@" >"$out" 2>"$err"'
local RIGHT_TAB_ALIASES = {
	home = { "Home", "首页", "主页" },
}
local SECTION_ALIASES = {
	bots = { "bots" },
	projects = { "workspaces", "threads", "projects" },
	threads = { "workspaces", "threads", "projects" },
}
local BOT_COUNT_LABELS = {
	["bot"] = true,
	["bots"] = true,
	["need you"] = true,
	["unread"] = true,
	["working"] = true,
}
local ACTION_LABELS = {
	toggle_bots_section = "切换 Orca Bots 侧栏分组",
	toggle_projects_section = "切换 Orca 当前 Workspaces / Threads 侧栏分组",
	toggle_threads_section = "切换 Orca 当前 Workspaces / Threads 侧栏分组",
	toggle_bot_chats = "展开或收起当前 Orca Bot 聊天",
	activate_item = "打开 Orca 当前 Bot 的待办 Item",
	open_bot_home = "打开 Orca 当前 Bot 明细首页",
	open_bot_settings = "打开 Orca 当前 Bot 设置页",
}
local ERROR_MESSAGES = {
	stopped = "Orca 快捷键模块已停止",
	disabled = "当前不在 Orca 前台或快捷键守卫已停用",
	no_window = "未找到有效的 Orca 前台窗口",
	focus_changed = "焦点已离开 Orca 或窗口已变化",
	no_frame = "目标控件缺少有效位置",
	outside_window = "目标控件不在前台窗口内",
	click_failed = "无法点击目标控件",
	scan_depth = "AX 树超过扫描深度上限",
	scan_limit = "AX 树超过扫描节点上限",
	scan_is_valid = "AX 节点有效性检查失败",
	scan_children = "AX 子节点读取异常",
	scan_timeout = "AX 查询超时，请重试",
	section_not_found = "未找到目标侧栏分组标题",
	ambiguous_section = "检测到多个目标侧栏分组标题，已拒绝操作",
	ambiguous_left_sidebar = "检测到多个左侧栏容器，已拒绝操作",
	section_disabled = "目标侧栏分组当前不可操作",
	no_bot_list = "未找到 Bot 侧栏列表",
	no_active_bot = "未找到当前选中的 Bot",
	ambiguous_active_bot = "检测到多个选中的 Bot，已拒绝操作",
	ambiguous_bot_lists = "检测到多个 Bot 侧栏列表，已拒绝操作",
	fold_not_found = "当前 Bot 没有可展开或收起的聊天",
	no_bot_rows = "Bot 侧栏列表中没有可切换的条目",
	no_threads = "Threads 列表中没有可切换的条目",
	no_item_target = "当前焦点不在 Bot 条目按钮上",
	not_in_bot_item = "当前焦点不在 Bot 详情条目中",
	item_disabled = "当前选中的 Bot 条目不可操作",
	no_right_sidebar = "未找到右侧栏",
	tab_not_found = "未找到目标右侧栏标签",
	missing_cli = "未找到可执行的 Orca CLI",
	item_busy = "已有打开 Item 任务正在进行，请稍候",
	no_open_items = "当前 Bot 没有待办的 Item",
	item_not_found = "未在 Home 侧栏找到目标 Item",
	item_offscreen = "目标 Item 不在当前可视区域，请滚动 Home 列表后重试",
	item_back_not_found = "未找到返回 Item 列表的入口",
	back_to_home_not_found = "未找到返回 Bot 明细首页的入口",
	settings_button_not_found = "未找到 Bot 设置按钮",
	ui_busy = "已有右侧栏界面任务正在进行，请稍候",
	ui_timeout = "右侧栏界面切换超时，请重试",
	home_tab_not_found = "未找到右侧栏 Home 标签",
	ambiguous_home_tab = "检测到多个右侧栏 Home 标签，已拒绝操作",
	ambiguous_toggle = "检测到多个右侧栏切换按钮，已拒绝操作",
	ambiguous_back_home = "检测到多个返回主页入口，已拒绝操作",
	ambiguous_back_settings = "检测到多个返回设置入口，已拒绝操作",
	ambiguous_settings_button = "检测到多个 Bot 设置按钮，已拒绝操作",
	ambiguous_right_sidebar = "检测到多个右侧栏容器，已拒绝操作",
	ambiguous_item_pane = "检测到多个 Item 详情容器，已拒绝操作",
	home_state_unknown = "无法确认当前处于 Bot 明细首页",
	item_list_truncated = "Item 列表分页超过上限，未确认目标 Item",
	item_changed = "当前 Bot 或远端环境已变化，已取消",
	maccy_open = "Maccy 面板已打开，已取消操作",
	maccy_unknown = "无法确认 Maccy 面板状态，已取消操作",
	temp_output_failed = "无法创建 orca 临时输出文件",
	output_read_failed = "无法读取 orca 命令输出",
	response_too_large = "orca 命令输出超过 8 MiB 上限（response_too_large）",
	missing_bot_name = "无法识别当前 Bot 名称",
	invalid_host = "无法识别远端主机标签",
	ambiguous_host = "检测到多个远端主机标签，已拒绝",
	unknown_action = "未知的 Orca 快捷键动作",
}

local HOTKEY_SPECS = {
	{ mods = { "cmd", "ctrl" }, key = "b", action = "toggle_bots_section" },
	{ mods = { "cmd", "ctrl" }, key = "p", action = "toggle_projects_section" },
	{ mods = { "cmd", "ctrl" }, key = "t", action = "toggle_threads_section" },
	{ mods = { "cmd", "ctrl" }, key = "e", action = "toggle_bot_chats" },
	{ mods = { "cmd", "ctrl" }, key = "o", action = "activate_item" },
	{ mods = { "cmd", "ctrl" }, key = "h", action = "open_bot_home" },
	{ mods = { "cmd", "ctrl" }, key = ",", action = "open_bot_settings" },
}
local ITEM_UI_RETRY_DELAY = 0.15
local UI_RETRY_DELAY = 0.15
local UI_TRANSITION_WAITS = 4
local UI_MAX_STEPS = 30
local ITEM_UI_MAX_RETRIES = 12
local ITEM_UI_MISSING_ITEM_RETRIES = 4
local ITEM_UI_FOCUS_MAX_RETRIES = 8
local ITEM_UI_TRANSITION_WAITS = 4
local ITEM_PAGE_LIMIT = 100
local ITEM_MAX_PAGES = 10
local BOT_SCAN_NODE_LIMIT = 4000
local BOT_SCAN_DEADLINE_NS = 250e6
local UI_SCAN_DEADLINE_NS = 250e6
local FOCUS_TIMING = {
	itemDeadlineNs = 600e6,
	composerScanNs = 250e6,
	composerFocusNs = 800e6,
	verifyTimeoutNs = 60e6,
	verifyPollUs = 3000,
	verifyAttempts = 24,
}
local RIGHT_SIDEBAR_FIND_OPTIONS = {
	reverse = true,
	skipLongContent = true,
	skipWorkspaceChrome = true,
}
local CONTENT_SCAN_OPTIONS = { skipLongContent = true }

local running = false
local guardActive = false
local hotkeys = {}
local removeGuardListener = nil
local pendingItemJob = nil
local itemJobGeneration = 0
local retainedOutputPaths = {}
local pendingCleanupEntries = {}
local pendingUiJob = nil
local uiJobGeneration = 0
local pendingFocusRetry = nil
local focusRetryGeneration = 0
local cancelPendingFocusRetry

local function botsModule()
	return require("orca_bots")
end

local function getHelpers()
	local bots = botsModule()
	assert(bots and type(bots.helpers) == "table", "orca_bots helpers unavailable")
	return bots.helpers
end

local function showAlert(message)
	if hs and hs.alert and hs.alert.show then pcall(hs.alert.show, message) end
end

local function errorText(reason)
	if type(reason) == "string" and (ERROR_MESSAGES[reason] or reason:find("失败：", 1, true)) then
		return ERROR_MESSAGES[reason] or reason
	end
	return ERROR_MESSAGES[reason] or tostring(reason or "未知原因")
end

local function showActionFailure(label, reason)
	showAlert(label .. "失败：" .. errorText(reason))
end

local function validElement(element)
	if not element then return false end
	local ok, value = pcall(function()
		if element.isValid then return element:isValid() end
		return true
	end)
	return ok and value == true
end

local function nodeLabels(element, H)
	local labels = {}
	for _, key in ipairs({ "AXTitle", "AXDescription", "AXHelp" }) do
		local value = H.attr(element, key)
		local text = H.trimmed(value)
		if text and text ~= "" then labels[#labels + 1] = text end
	end
	return labels
end

local function isSkippedScanSubtree(element, H, skipLongContent, skipWorkspaceChrome)
	local classes = H.attr(element, "AXDOMClassList")
	if H.classListHas(classes, "bot-sidebar-scrollbar")
		or H.classListHas(classes, "group/bot-chat")
		or H.classListHas(classes, "bot-chat")
		or H.classListHas(classes, "@container/thread") then
		return true
	end
	-- Workspace sidebar and editor tab groups never contain right-sidebar controls.
	if skipWorkspaceChrome and (H.classListHas(classes, "worktree-sidebar-scrollbar")
		or H.classListHas(classes, "group/tab-group")) then
		return true
	end
	if skipLongContent and type(classes) == "table" then
		for _, class in ipairs(classes) do
			if type(class) == "string" then
				if class == "bg-chat-pane"
					or class == "group/timeline-row"
					or class == "@container/item-activity"
					or class:sub(1, 12) == "native-chat-" then
					return true
				end
			end
		end
	end
	local raw = H.attr(element, "AXDataBotSidebarChat")
	if raw == nil then raw = H.attr(element, "data-bot-sidebar-chat") end
	return raw ~= nil and raw ~= false
end

local function makeScanBudget(deadlineNs)
	local nodeCount = 0
	local failure = nil
	local deadline = nil
	if hs and hs.timer and hs.timer.absoluteTime then
		deadline = hs.timer.absoluteTime() + (deadlineNs or BOT_SCAN_DEADLINE_NS)
	end
	local function checkTime()
		if failure then return false end
		if deadline and hs.timer.absoluteTime() >= deadline then
			failure = failure or "scan_timeout"
			return false
		end
		return true
	end
	local function visited()
		if failure then return false end
		nodeCount = nodeCount + 1
		if nodeCount > BOT_SCAN_NODE_LIMIT then
			failure = "scan_limit"
			return false
		end
		return checkTime()
	end
	return {
		deadline = deadline,
		visited = visited,
		check = checkTime,
		failure = function() return failure end,
	}
end

local function findNodes(root, H, predicate, maxMatches, budget, options)
	local matches = {}
	local count = 0
	local failure = nil
	local max = maxMatches or 1
	local reverse = options and options.reverse == true
	local skipLongContent = options and options.skipLongContent == true
	local skipWorkspaceChrome = options and options.skipWorkspaceChrome == true
	local nodeLimit = math.min(H.AX_SCAN_MAX_NODES or BOT_SCAN_NODE_LIMIT, BOT_SCAN_NODE_LIMIT)
	local deadline = nil
	if not budget and hs and hs.timer and hs.timer.absoluteTime then
		deadline = hs.timer.absoluteTime() + BOT_SCAN_DEADLINE_NS
	end
	local function consumeNode()
		if budget then
			if not budget.visited() then
				failure = (budget.failure and budget.failure()) or "scan_timeout"
				return false
			end
			return true
		end
		if deadline and hs.timer.absoluteTime() > deadline then
			failure = "scan_timeout"
			return false
		end
		count = count + 1
		if count > nodeLimit then
			failure = "scan_limit"
			return false
		end
		return true
	end
	local function walk(element, depth)
		if failure or #matches >= max then return true end
		if depth > H.AX_SCAN_MAX_DEPTH then failure = "scan_depth"; return true end
		if not validElement(element) then failure = "scan_is_valid"; return true end
		if not consumeNode() then return true end
		if isSkippedScanSubtree(element, H, skipLongContent, skipWorkspaceChrome) then return false end
		if predicate(element, depth) then
			matches[#matches + 1] = element
			if #matches >= max then return true end
		end
		local children = H.attr(element, "AXChildren")
		if children ~= nil and type(children) ~= "table" then
			failure = "scan_children"
			return true
		end
		if type(children) == "table" then
			if reverse then
				for index = #children, 1, -1 do
					if walk(children[index], depth + 1) then return true end
				end
			else
				for _, child in ipairs(children) do
					if walk(child, depth + 1) then return true end
				end
			end
		end
		return false
	end
	local ok, err = pcall(walk, root, 0)
	if not ok then return nil, "AX 查询失败：" .. tostring(err) end
	if failure then return nil, failure end
	if budget then
		if not budget.check() then
			return nil, (budget.failure and budget.failure()) or "scan_timeout"
		end
	elseif deadline and hs.timer.absoluteTime() > deadline then
		return nil, "scan_timeout"
	end
	return matches
end

local function findOne(root, H, predicate, budget, options)
	local matches, reason = findNodes(root, H, predicate, 1, budget, options)
	if not matches then return nil, reason end
	return matches[1]
end

local function frameIntersects(a, b)
	if not a or not b then return true end
	return a.x + a.w > b.x and a.x < b.x + b.w
		and a.y + a.h > b.y and a.y < b.y + b.h
end

local function isHiddenNode(element, H)
	return H.attr(element, "AXHidden") == true or H.attr(element, "AXVisible") == false
end

local function isModalNode(element, role, H)
	if H.attr(element, "AXModal") == true then return true end
	if role == "AXModal" or role == "AXSheet" or role == "AXDialog" then return true end
	local subrole = H.attr(element, "AXSubrole")
	if subrole == "AXApplicationDialog" or subrole == "AXApplicationAlertDialog" then return true end
	if role == "AXWindow" then
		return subrole == "AXDialog" or subrole == "AXSystemDialog"
	end
	return false
end

local function elementVisibleInBounds(element, H, bounds, requireFrame)
	if not element or not validElement(element) then return false end
	local seen = {}
	local current = element
	for _ = 1, 128 do
		if not current then return true end
		if seen[current] then return false end
		seen[current] = true
		local role = H.attr(current, "AXRole")
		if isHiddenNode(current, H) or isModalNode(current, role, H) then return false end
		local rect = H.attr(current, "AXFrame")
		if type(rect) == "table" then
			if type(rect.x) ~= "number" or type(rect.y) ~= "number"
				or type(rect.w) ~= "number" or type(rect.h) ~= "number"
				or rect.w <= 0 or rect.h <= 0 then
				return false
			end
			if current == element and bounds and not frameIntersects(rect, bounds) then
				return false
			end
		elseif current == element and requireFrame then
			return false
		end
		current = H.attr(current, "AXParent")
	end
	return false
end

local function elementInModalChain(element, H)
	local seen = {}
	local current = element
	for _ = 1, 128 do
		if not current then return false end
		if seen[current] then return true end
		seen[current] = true
		local role = H.attr(current, "AXRole")
		if isModalNode(current, role, H) then return true end
		current = H.attr(current, "AXParent")
	end
	return true
end

local function focusElement(context, element, H, preWriteCheck, deadlineCheck, syncCheck)
	if not context or not element or not H then return false end
	local function callCheck(check)
		if type(check) ~= "function" then return true end
		local okCheck, resultCheck = pcall(check)
		return okCheck and resultCheck == true
	end
	local function alive()
		return callCheck(deadlineCheck)
	end
	local function matchesFocused(app)
		local focused = app and H.attr(app, "AXFocusedUIElement")
		if not focused then return false end
		local seen = {}
		local current = focused
		for _ = 1, 128 do
			if not current then return false end
			if current == element then return true end
			if seen[current] then return false end
			seen[current] = true
			current = H.attr(current, "AXParent")
		end
		return false
	end
	local ok, result = pcall(function()
		if not validElement(element) or not H.stillFocused(context) or not alive() then return false end
		local window = hs.axuielement.windowElement(context.window)
		if not window then return false end
		local elementWindow = H.attr(element, "AXWindow")
		if elementWindow ~= nil and elementWindow ~= window then return false end
		if not elementVisibleInBounds(element, H, context.frame, true) then return false end
		local app = hs.axuielement.applicationElement(context.app)
		local focusedBefore = app and H.attr(app, "AXFocusedUIElement")
		if not focusedBefore or elementInModalChain(focusedBefore, H) then return false end
		if not H.stillFocused(context) or not alive() or not callCheck(preWriteCheck) then
			return false
		end
		-- Synchronous final recheck immediately before AXFocused is written.
		if not alive() or not H.stillFocused(context) then return false end
		local focusedNow = app and H.attr(app, "AXFocusedUIElement")
		if not focusedNow or elementInModalChain(focusedNow, H) then return false end
		if not elementVisibleInBounds(element, H, context.frame, true) then return false end
		if not callCheck(syncCheck) or not alive() or not H.stillFocused(context) then
			return false
		end
		-- Success returns the AXUIElement, not boolean true; only a thrown error fails.
		local setOk = pcall(function() element:setAttributeValue("AXFocused", true) end)
		if not setOk or not alive() or not H.stillFocused(context) then return false end
		-- Chromium publishes AXFocusedUIElement asynchronously (typically ~5 ms).
		-- Poll briefly instead of requiring it to be visible on the next read.
		local verifyDeadline = nil
		if hs and hs.timer and hs.timer.absoluteTime then
			verifyDeadline = hs.timer.absoluteTime() + FOCUS_TIMING.verifyTimeoutNs
		end
		for attempt = 1, FOCUS_TIMING.verifyAttempts do
			if not alive() or not H.stillFocused(context) then return false end
			if matchesFocused(app) then return true end
			if not alive() or not H.stillFocused(context) then return false end
			if verifyDeadline and hs.timer.absoluteTime() >= verifyDeadline then return false end
			if attempt >= FOCUS_TIMING.verifyAttempts then return false end
			if hs and hs.timer and type(hs.timer.usleep) == "function" then
				pcall(hs.timer.usleep, FOCUS_TIMING.verifyPollUs)
			end
		end
		return false
	end)
	return ok and result == true
end

local COMPOSER_SKIP_TOKENS = {
	"workspace-list-region", "bot-sidebar-scrollbar", "worktree-sidebar-scrollbar",
	"right-sidebar", "@container/item-pane", "@container/settings-view", "data-bot-item-pane",
}
local COMPOSER_SCAN_NODE_LIMIT = 20000
local COMPOSER_SCAN_DEPTH_LIMIT = 128

local function isComposerSkippedSubtree(element, role, classes, H)
	local id = H.attr(element, "AXDOMIdentifier")
	for _, token in ipairs(COMPOSER_SKIP_TOKENS) do
		if H.classListHas(classes, token) or id == token then return true end
	end
	local raw = H.attr(element, "AXDataBotItemPane")
	if raw == nil then raw = H.attr(element, "data-bot-item-pane") end
	if raw ~= nil and raw ~= false then return true end
	return isModalNode(element, role, H)
end

local function isEditableComposer(element, H)
	if H.attr(element, "AXEnabled") == false then return false end
	if H.attr(element, "AXReadOnly") == true then return false end
	local editable = H.attr(element, "AXEditable")
	if editable == false then return false end
	if editable == true then return true end
	local settable = H.attr(element, "AXValueSettable")
	if settable ~= nil then return settable == true end
	for _, method in ipairs({ "isAttributeSettable", "isAttributeWritable" }) do
		if type(element[method]) == "function" then
			return element[method](element, "AXValue") == true
		end
	end
	return type(H.attr(element, "AXValue")) == "string"
end

local function focusedInsideModal(context, H)
	local app = hs.axuielement.applicationElement(context.app)
	local focused = app and H.attr(app, "AXFocusedUIElement")
	if not focused then return true end
	return elementInModalChain(focused, H)
end

local function findMainChatComposer(context, H, deadline)
	local ok, result = pcall(function()
		if not H.stillFocused(context) then return nil end
		local window = hs.axuielement.windowElement(context.window)
		if not window then return nil end
		if focusedInsideModal(context, H) then return nil end
		local matches = {}
		local seen = {}
		local nodeCount = 0
		local failed = false
		local scanDeadline = deadline
		if not scanDeadline and hs and hs.timer and hs.timer.absoluteTime then
			scanDeadline = hs.timer.absoluteTime() + FOCUS_TIMING.composerScanNs
		end
		local function expired()
			return scanDeadline and hs.timer.absoluteTime() > scanDeadline
		end
		local function walk(element, depth)
			if failed then return end
			if not element or depth > COMPOSER_SCAN_DEPTH_LIMIT or seen[element] then
				failed = true; return
			end
			seen[element] = true
			nodeCount = nodeCount + 1
			if nodeCount > COMPOSER_SCAN_NODE_LIMIT or expired() then
				failed = true; return
			end
			if not validElement(element) then failed = true; return end
			local role = H.attr(element, "AXRole")
			if isHiddenNode(element, H) then return end
			local classes = H.attr(element, "AXDOMClassList")
			if isComposerSkippedSubtree(element, role, classes, H) then return end
			if role == "AXTextArea" and isEditableComposer(element, H)
				and elementVisibleInBounds(element, H, context.frame, true) then
				matches[#matches + 1] = element
				if #matches > 1 then failed = true; return end
			end
			local children = H.attr(element, "AXChildren")
			if children ~= nil and type(children) ~= "table" then failed = true; return end
			for _, child in ipairs(children or {}) do
				walk(child, depth + 1)
				if failed then return end
			end
		end
		walk(window, 0)
		if failed or expired() or #matches ~= 1 then return nil end
		if not H.stillFocused(context) or expired() then return nil end
		return matches[1]
	end)
	if ok then return result end
	return nil
end

local function focusMainChatComposer(context, confirm, syncConfirm)
	cancelPendingFocusRetry()
	local ok, result = pcall(function()
		local H = getHelpers()
		local deadline = nil
		if hs and hs.timer and hs.timer.absoluteTime then
			deadline = hs.timer.absoluteTime() + FOCUS_TIMING.composerFocusNs
		end
		local function alive()
			return not deadline or hs.timer.absoluteTime() <= deadline
		end
		local function scanDeadline()
			if not (hs and hs.timer and hs.timer.absoluteTime) then return nil end
			local cap = hs.timer.absoluteTime() + FOCUS_TIMING.composerScanNs
			if deadline and deadline < cap then return deadline end
			return cap
		end
		local function syncConfirmed()
			if not context or not alive() or not H.stillFocused(context) then return false end
			if focusedInsideModal(context, H) then return false end
			if type(syncConfirm) == "function" then
				local okSync, resultSync = pcall(syncConfirm)
				if not okSync or resultSync ~= true then return false end
			end
			return alive() and H.stillFocused(context) and not focusedInsideModal(context, H)
		end
		local function confirmed()
			if not context or not alive() or not H.stillFocused(context) then return false end
			if type(confirm) == "function" then
				local okConfirm, resultConfirm = pcall(confirm)
				if not okConfirm or resultConfirm ~= true then return false end
			end
			return alive() and H.stillFocused(context) and not focusedInsideModal(context, H)
		end
		if not confirmed() then return false end
		local target = findMainChatComposer(context, H, scanDeadline())
		if not target or not syncConfirmed() then return false end
		local function preWrite()
			if not syncConfirmed() then return false end
			if not alive() or not isEditableComposer(target, H) then return false end
			if not elementVisibleInBounds(target, H, context.frame, true) then return false end
			return syncConfirmed()
		end
		return focusElement(context, target, H, preWrite, alive, syncConfirmed)
	end)
	return ok and result == true
end

local function labelMatchesAny(element, H, matcher)
	for _, label in ipairs(nodeLabels(element, H)) do
		if matcher(label) then return true end
	end
	return false
end

local function normalizeButtonLabel(label)
	local text = label:match("^[ \t\r\n\f\v]*(.-)[ \t\r\n\f\v]*$") or ""
	local arrows = { "←", "‹", "<", "«", "◀" }
	local changed = true
	while changed do
		changed = false
		for _, arrow in ipairs(arrows) do
			if text:sub(1, #arrow) == arrow then
				text = text:sub(#arrow + 1):match("^[ \t\r\n\f\v]*(.-)[ \t\r\n\f\v]*$") or ""
				changed = true
			end
		end
	end
	return text
end

local function stripTrailingEllipsis(text)
	text = text:gsub("[ \t\r\n\f\v]+$", "")
	text = text:gsub("…$", "")
	text = text:gsub("%.%.%.$", "")
	return (text:gsub("[ \t\r\n\f\v]+$", ""))
end

local function isContentBackLabel(label)
	local text = normalizeButtonLabel(label)
	local lower = text:lower()
	return lower == "home" or text == "首页" or text == "主页"
end

local function isBackToHomeLabel(label)
	local text = normalizeButtonLabel(label)
	local lower = text:lower()
	return lower == "back to home" or text == "返回主页" or text == "返回首页"
end

local function isBackToSettingsLabel(label)
	local text = normalizeButtonLabel(label)
	local lower = text:lower()
	return lower == "back to settings" or text == "返回设置"
		or lower == "返回 bot 设置" or lower == "返回bot设置"
end

local function isBotSettingsLabel(label)
	local text = stripTrailingEllipsis(normalizeButtonLabel(label))
	local lower = text:lower()
	return lower == "bot settings" or lower == "bot 设置" or lower == "bot设置"
end

local function isSidebarToggleLabel(label, hasToggleClass)
	local text = normalizeButtonLabel(label)
	local lower = text:lower()
	if lower == "toggle right sidebar" and hasToggleClass then return true end
	if text == "切换右侧边栏" or text == "切换右侧栏"
		or text == "展开右侧边栏" or text == "展开右侧栏" then
		return true
	end
	if lower:match("^show panel[ \t\r\n\f\v]*[·•%-–—:|]*[ \t\r\n\f\v]*%d+[ \t\r\n\f\v]+needs? you$") then
		return true
	end
	if hasToggleClass and lower:match("^show panel$") then return true end
	if text == "显示面板" then return true end
	if text:match("^显示面板[ \t\r\n\f\v]*[·•%-–—:|]*[ \t\r\n\f\v]*%d+[ \t\r\n\f\v]*个[ \t\r\n\f\v]*需要你$")
		or text:match("^显示面板[ \t\r\n\f\v]*[·•%-–—:|]*[ \t\r\n\f\v]*%d+[ \t\r\n\f\v]*需要你$") then
		return true
	end
	if hasToggleClass and text == "右侧边栏" then return true end
	return false
end

local function findUniqueMatches(root, H, predicate, ambiguousReason, budget, options)
	local matches, reason = findNodes(root, H, predicate, 2, budget, options)
	if not matches then return nil, reason end
	if #matches > 1 then return nil, ambiguousReason end
	return matches[1]
end

local function findUniqueButtonByLabel(root, H, matcher, ambiguousReason, budget, options)
	return findUniqueMatches(root, H, function(element)
		if H.attr(element, "AXRole") ~= "AXButton" then return false end
		return labelMatchesAny(element, H, matcher)
	end, ambiguousReason, budget, options)
end

local function actionContext()
	if not running then return nil, "stopped" end
	if not guardActive then return nil, "disabled" end
	local H = getHelpers()
	local context = H.foregroundWindow()
	if not context then return nil, "no_window" end
	if not H.stillFocused(context) then return nil, "focus_changed" end
	local window = hs.axuielement.windowElement(context.window)
	if not window then return nil, "no_window" end
	return context, window, H
end

local function interactionAllowed(context, window, element, H)
	if not running then return false, "stopped" end
	if not guardActive then return false, "disabled" end
	if not H.stillFocused(context) then return false, "focus_changed" end
	if H.maccyPanelVisible then
		local ok, blocked = pcall(H.maccyPanelVisible)
		if not ok or blocked == nil then return false, "maccy_unknown" end
		if blocked == true then return false, "maccy_open" end
	end
	if element ~= nil then
		if not validElement(element) then return false, "focus_changed" end
		local elementWindow = H.attr(element, "AXWindow")
		if elementWindow ~= nil and elementWindow ~= window then return false, "focus_changed" end
	end
	return true
end

local function pressElement(context, window, element, H, budget, validate, afterPressFailure)
	local function expired()
		if not budget or budget.check() then return false end
		return true, (budget.failure and budget.failure()) or "scan_timeout"
	end
	local function validTarget(point, prepare)
		if not validate then return true end
		local ok, valid, reason = pcall(validate, point, prepare)
		local timedOut, failure = expired()
		if timedOut then return false, failure end
		if not ok then return false, "AX 查询失败：" .. tostring(valid) end
		if valid ~= true then return false, reason or "focus_changed" end
		return true
	end
	local isExpired, expiryReason = expired()
	if isExpired then return false, expiryReason end
	local allowed, allowedReason = interactionAllowed(context, window, element, H)
	if not allowed then return false, allowedReason end
	local supportsPress = false
	local okActions, actions = pcall(function() return element:actionNames() end)
	local actionsExpired, actionsReason = expired()
	if actionsExpired then return false, actionsReason end
	if okActions and type(actions) == "table" then
		for _, action in ipairs(actions) do
			if action == "AXPress" then supportsPress = true; break end
		end
	end
	if supportsPress then
		local stillAllowed, stillReason = interactionAllowed(context, window, element, H)
		local allowedExpired, allowedReasonAfter = expired()
		if allowedExpired then return false, allowedReasonAfter end
		if not stillAllowed then return false, stillReason end
		local validPress, validPressReason = validTarget(nil, true)
		if not validPress then return false, validPressReason end
		if not H.stillFocused(context) then return false, "focus_changed" end
		local finalExpired, finalReason = expired()
		if finalExpired then return false, finalReason end
		local okPress, result = pcall(function() return element:performAction("AXPress") end)
		if okPress and result then return true end
		if afterPressFailure then
			local okAfter, flipped = pcall(afterPressFailure)
			if not okAfter then return false, "AX 查询失败：" .. tostring(flipped) end
			if flipped == true then return true end
		end
		local pressExpired, pressReason = expired()
		if pressExpired then return false, pressReason end
	end
	local rect = H.frame(element)
	if not rect then return false, "no_frame" end
	-- Electron overlays sometimes put another button inside a wider clickable
	-- header (for example collapsed Bot avatar chips over the section toggle).
	-- Probe a few points inside the element and only post a click where the
	-- hit-test proves it reaches this element.
	local considerations = {
		{ 0.5, 0.5 }, { 0.02, 0.5 }, { 0.1, 0.5 }, { 0.25, 0.5 },
		{ 0.75, 0.5 }, { 0.9, 0.5 }, { 0.98, 0.5 },
		{ 0.02, 0.25 }, { 0.02, 0.75 }, { 0.5, 0.25 }, { 0.5, 0.75 },
	}
	local inside = false
	local clickAbortReason = nil
	local function abortForClick(point)
		local ok, reason = validTarget(point, false)
		if not ok then clickAbortReason = reason; return true end
		if budget and not budget.check() then
			clickAbortReason = budget.failure() or "scan_timeout"
			return true
		end
		return false
	end
	for _, fraction in ipairs(considerations) do
		if budget and not budget.check() then return false, budget.failure() end
		local point = {
			x = rect.x + rect.w * fraction[1],
			y = rect.y + rect.h * fraction[2],
		}
		if H.contains(context.frame, point) then
			inside = true
			if H.hitMatches(point, element, window) then
				local stillAllowed, stillReason = interactionAllowed(context, window, element, H)
				if not stillAllowed then return false, stillReason end
				local validMouse, validMouseReason = validTarget(point, true)
				if not validMouse then return false, validMouseReason end
				local clicked, clickReason = H.click(context, window, element, point, budget and budget.deadline, abortForClick)
				if clicked then return true end
				if clickAbortReason then return false, clickAbortReason end
				if clickReason == "scan_timeout" then
					return false, (budget and budget.failure and budget.failure()) or clickReason
				end
				-- A previously confirmed hit was lost. Do not probe a new target.
				return false, "click_failed"
			end
		end
	end
	if not inside then return false, "outside_window" end
	return false, "click_failed"
end

local function validBotCountSuffix(suffix)
	local count = 0
	for part in (suffix .. ","):gmatch("([^,]*),") do
		count = count + 1
		local segment = part:match("^[ \t\r\n\f\v]*(.-)[ \t\r\n\f\v]*$")
		local _, name = segment:match("^(%d+)[ \t\r\n\f\v]+(.+)$")
		if not name or not BOT_COUNT_LABELS[name] then return false end
	end
	return count > 0
end

local function sectionLabelMatches(label, section, aliases)
	if type(label) ~= "string" then return false end
	local lower = label:match("^[ \t\r\n\f\v]*(.-)[ \t\r\n\f\v]*$"):lower()
	for _, word in ipairs(aliases) do
		if lower:match("^collapse[ \t\r\n\f\v]+" .. word .. "$")
			or lower:match("^expand[ \t\r\n\f\v]+" .. word .. "$")
			or lower:match("^折叠[ \t\r\n\f\v]*" .. word .. "$")
			or lower:match("^展开[ \t\r\n\f\v]*" .. word .. "$") then
			return true
		end
		if section == "bots" and word == "bots" then
			local suffix = lower:match("^collapse[ \t\r\n\f\v]+bots(,.*)$")
			if not suffix then suffix = lower:match("^expand[ \t\r\n\f\v]+bots(,.*)$") end
			if suffix and validBotCountSuffix(suffix:sub(2)) then return true end
		end
	end
	return false
end

local function isTruthyFlag(value)
	return value == true or value == "true" or value == 1
end

local function sectionLabelDirection(label)
	if type(label) ~= "string" then return nil end
	local lower = label:match("^[ \t\r\n\f\v]*(.-)[ \t\r\n\f\v]*$"):lower()
	if lower:match("^collapse[ \t\r\n\f\v]+") or lower:match("^折叠[ \t\r\n\f\v]*") then
		return "collapse"
	end
	if lower:match("^expand[ \t\r\n\f\v]+") or lower:match("^展开[ \t\r\n\f\v]*") then
		return "expand"
	end
	return nil
end

local function sectionButtonMenuOnly(element)
	local ok, actions = pcall(function() return element:actionNames() end)
	if not ok or type(actions) ~= "table" then return false end
	local hasPress, hasShowMenu = false, false
	for _, action in ipairs(actions) do
		if action == "AXPress" then hasPress = true
		elseif action == "AXShowMenu" then hasShowMenu = true end
	end
	return hasShowMenu and not hasPress
end

local function sectionButtonInfo(element, H, section, aliases, knownRole)
	if (knownRole or H.attr(element, "AXRole")) ~= "AXButton" then return nil end
	if isTruthyFlag(H.attr(element, "AXHasPopup")) then return nil end
	local title = H.trimmed(H.attr(element, "AXTitle"))
	local description = H.trimmed(H.attr(element, "AXDescription"))
	if title == "" then title = nil end
	if description == "" then description = nil end
	-- AXHelp is advisory tooltip text and must never establish or override a
	-- section header identity. Both trusted labels must agree when present.
	if title and description and title:lower() ~= description:lower() then return nil end
	local label = title or description
	if not label or not sectionLabelMatches(label, section, aliases) then return nil end
	if sectionButtonMenuOnly(element) then return nil end
	return label, sectionLabelDirection(label)
end

local function matchesSectionButton(element, H, section, aliases, knownRole)
	return sectionButtonInfo(element, H, section, aliases, knownRole) ~= nil
end

local function sectionButtonState(button, H, section, expectedDirection)
	local aliases = SECTION_ALIASES[section]
	if not aliases or not validElement(button) then return "section_not_found" end
	local _, direction = sectionButtonInfo(button, H, section, aliases)
	if not direction then return "section_not_found" end
	if expectedDirection and direction ~= expectedDirection then return "section_not_found" end
	if H.attr(button, "AXEnabled") == false then return "section_disabled" end
	return nil
end

local LEAF_SCAN_ROLES = {
	AXStaticText = true,
	AXImage = true,
	AXHeading = true,
	AXSeparator = true,
	AXSplitter = true,
}

local function isSkippedSectionScanSubtree(element, H, classes, role)
	if H.classListHas(classes, "bot-sidebar-scrollbar")
		or H.classListHas(classes, "group/bot-chat")
		or H.classListHas(classes, "bot-chat")
		or H.classListHas(classes, "@container/thread")
		or H.classListHas(classes, "bg-chat-pane")
		or H.classListHas(classes, "group/tab-group") then
		return true
	end
	if type(classes) == "table" then
		for _, class in ipairs(classes) do
			if type(class) == "string" then
				if class == "right-sidebar" or class:sub(1, 14) == "right-sidebar-"
					or class == "@container" or class:sub(1, 11) == "@container/"
					or class == "group/timeline-row" or class == "@container/item-activity"
					or class:sub(1, 12) == "native-chat-" then
					return true
				end
			end
		end
	end
	if role ~= "AXStaticText" and role ~= "AXImage" then
		local raw = H.attr(element, "AXDataBotSidebarChat")
		if raw == nil then raw = H.attr(element, "data-bot-sidebar-chat") end
		if raw ~= nil and raw ~= false then return true end
	end
	return false
end

local function scanSectionButton(window, H, section, aliases)
	local budget = makeScanBudget()
	local regions = {}
	local regionMatches = {}
	local fallbackMatches = {}
	local failure = nil
	local function visit(element, depth, inRegion)
		if failure then return end
		if depth > H.AX_SCAN_MAX_DEPTH then failure = "scan_depth"; return end
		if not validElement(element) then failure = "scan_is_valid"; return end
		if not budget.visited() then failure = budget.failure() or "scan_timeout"; return end
		local role = H.attr(element, "AXRole")
		if LEAF_SCAN_ROLES[role] then return end
		local classes = H.attr(element, "AXDOMClassList")
		if isSkippedSectionScanSubtree(element, H, classes, role) then return end
		local isRegion = role == "AXGroup"
			and H.attr(element, "AXDOMIdentifier") == "workspace-list-region"
		local activeRegion = inRegion
		if isRegion then
			regions[#regions + 1] = element
			activeRegion = true
			if #regions >= 2 then failure = "ambiguous_left_sidebar"; return end
		end
		if matchesSectionButton(element, H, section, aliases, role) then
			local target = activeRegion and regionMatches or fallbackMatches
			if #target < 2 then target[#target + 1] = element end
		end
		local children = H.attr(element, "AXChildren")
		if children ~= nil and type(children) ~= "table" then failure = "scan_children"; return end
		if type(children) == "table" then
			for _, child in ipairs(children) do
				visit(child, depth + 1, activeRegion)
				if failure then return end
			end
		end
	end
	local ok, err = pcall(visit, window, 0, false)
	if not ok then return nil, "AX 查询失败：" .. tostring(err) end
	if failure then return nil, failure end
	if not budget.check() then return nil, budget.failure() or "scan_timeout" end
	if #regions > 1 then return nil, "ambiguous_left_sidebar" end
	local matches = (#regions == 1) and regionMatches or fallbackMatches
	if #matches > 1 then return nil, "ambiguous_section" end
	if #matches == 0 then return nil, "section_not_found" end
	return matches[1]
end

local function findSectionButton(window, H, section)
	local aliases = SECTION_ALIASES[section]
	if not aliases then return nil, "section_not_found" end
	return scanSectionButton(window, H, section, aliases)
end

local function findFoldButton(row, H, budget)
	local found, timedOut = nil, false
	local function over()
		if budget and not budget.visited() then
			timedOut = true
			return true
		end
		return false
	end
	local function walk(element, depth)
		if found or timedOut or depth > 16 then return end
		if over() then return end
		local classes = H.attr(element, "AXDOMClassList")
		if element ~= row and H.classListHas(classes, "group/bot-chat") then
			return
		end
		local role = H.attr(element, "AXRole")
		if role == "AXButton" then
			if over() then return end
			local matched = labelMatchesAny(element, H, function(label)
				local lower = label:lower()
				return lower:match("^unfold[ \t\r\n\f\v]+.+") ~= nil
					or lower:match("^fold[ \t\r\n\f\v]+.+") ~= nil
			end)
			if matched then found = element; return end
		end
		for _, child in ipairs(H.attr(element, "AXChildren") or {}) do
			if over() then return end
			walk(child, depth + 1)
			if found or timedOut then return end
		end
	end
	walk(row, 0)
	if timedOut then return nil, "scan_timeout" end
	return found
end

local function foldButtonOpen(fold, H, budget)
	if budget and not budget.check() then return nil, "scan_timeout" end
	local open = labelMatchesAny(fold, H, function(label)
		return label:lower():match("^fold[ \t\r\n\f\v]+.+") ~= nil
	end)
	if budget and not budget.check() then return nil, "scan_timeout" end
	return open
end

local function isChatRowInfo(element, classes, H)
	if H.classListHas(classes, "group/bot-chat") or H.classListHas(classes, "bot-chat")
		or H.classListHas(classes, "data-bot-sidebar-chat") then
		return true
	end
	local raw = H.attr(element, "AXDataBotSidebarChat")
	if raw == nil then raw = H.attr(element, "data-bot-sidebar-chat") end
	return raw ~= nil and raw ~= false
end

local function truthyCurrent(value)
	if value == true then return true end
	if type(value) == "string" then
		local lower = value:lower()
		return lower == "true" or lower == "1" or lower == "page"
			or lower == "step" or lower == "location" or lower == "date"
			or lower == "time"
	end
	return false
end

local function chatRowActiveInfo(element, classes, H)
	if H.classListHas(classes, "bg-sidebar-accent") then return true end
	if truthyCurrent(H.attr(element, "AXSelected")) then return true end
	for _, key in ipairs({ "AXAriaCurrent", "aria-current", "AXCurrent" }) do
		if truthyCurrent(H.attr(element, key)) then return true end
	end
	return false
end

local function isChatContainerInfo(element, classes, H)
	if not H.classListHas(classes, "flex") or not H.classListHas(classes, "flex-col") then
		return false
	end
	if H.classListHas(classes, "gap-1") and H.classListHas(classes, "pt-1")
		and H.classListHas(classes, "pb-2") then
		return true
	end
	return false
end

local function findBotLists(window, H, budget)
	local lists = {}
	local seen = {}
	local failure = nil
	local function visit(element, depth)
		if failure or #lists >= 2 or not element then return end
		if depth > H.AX_SCAN_MAX_DEPTH then failure = "scan_depth"; return end
		if not budget.visited() then
			failure = (budget.failure and budget.failure()) or "scan_timeout"
			return
		end
		if seen[element] then failure = "scan_children"; return end
		seen[element] = true
		if not validElement(element) then failure = "scan_is_valid"; return end
		if H.isBotList(element) then
			lists[#lists + 1] = element
			return
		end
		local classes = H.attr(element, "AXDOMClassList")
		if H.classListHas(classes, "bot-sidebar-scrollbar")
			or H.classListHas(classes, "bg-chat-pane")
			or H.classListHas(classes, "group/timeline-row")
			or H.classListHas(classes, "@container/thread")
			or H.classListHas(classes, "right-sidebar")
			or H.classListHas(classes, "group/tab-group") then
			return
		end
		if type(classes) == "table" then
			for _, class in ipairs(classes) do
				if type(class) == "string" and (class:sub(1, 12) == "native-chat-"
					or class == "@container/item-activity") then
					return
				end
			end
		end
		local children = H.attr(element, "AXChildren")
		if children ~= nil and type(children) ~= "table" then
			failure = "scan_children"
			return
		end
		for _, child in ipairs(children or {}) do
			visit(child, depth + 1)
			if failure or #lists >= 2 then return end
		end
	end
	local ok, err = pcall(visit, window, 0)
	if not ok then return nil, "AX 查询失败：" .. tostring(err) end
	if failure then return nil, failure end
	return lists
end

local function findSelectedBotRow(window, H, budget)
	budget = budget or makeScanBudget()
	local lists, listsReason = findBotLists(window, H, budget)
	if not lists then return nil, listsReason end
	if #lists == 0 then return nil, "no_bot_list" end
	if #lists > 1 then return nil, "ambiguous_bot_lists" end
	local list = lists[1]
	local rows = {}
	local chatTasks = {}
	local selectedRows = {}
	local failure = nil

	local function scanContainer(container, depth)
		if failure then return end
		if depth > 32 then failure = "scan_depth"; return end
		if not budget.visited() then failure = "scan_timeout"; return end
		local children = H.attr(container, "AXChildren")
		if children ~= nil and type(children) ~= "table" then
			failure = "scan_children"
			return
		end
		if type(children) ~= "table" then return end
		-- owner is scoped to the immediately preceding sibling Bot row in this
		-- container: orphan chat areas after another sibling are not assigned.
		local pendingRow = nil
		for _, child in ipairs(children) do
			if failure then return end
			if not budget.visited() then failure = "scan_timeout"; return end
			local role = H.attr(child, "AXRole")
			local classes = H.attr(child, "AXDOMClassList")
			local kind = "other"
			local isGroup = role == "AXGroup" or role == "AXScrollArea" or role == "AXOutline"
			if type(classes) == "table" then
				if isChatRowInfo(child, classes, H) then
					kind = "chatRow"
				elseif isChatContainerInfo(child, classes, H) then
					kind = "chatContainer"
				elseif H.isBotRowClasses(classes) then
					kind = "botRow"
				elseif isGroup then
					kind = "container"
				end
			elseif isGroup then
				kind = "container"
			end
			if kind == "botRow" then
				rows[#rows + 1] = child
				pendingRow = child
				-- Do not recurse into non-selected Bot cards; only read the
				-- selected marker and continue with the next sibling entry.
				if H.attr(child, "AXSelected") == true
					or not H.classListHas(classes, "worktree-sidebar-card-hover") then
					selectedRows[#selectedRows + 1] = child
				end
			elseif kind == "chatRow" or kind == "chatContainer" then
				-- Only the immediately following sibling chat area belongs to
				-- this Bot row; consume pendingRow to avoid orphan mis-attachment.
				chatTasks[#chatTasks + 1] = {
					element = child,
					owner = pendingRow,
					container = kind == "chatContainer",
				}
				pendingRow = nil
			elseif kind == "container" then
				pendingRow = nil
				scanContainer(child, depth + 1)
			else
				pendingRow = nil
			end
		end
	end

	scanContainer(list, 0)
	if failure then return nil, failure end
	if #selectedRows > 1 then return nil, "ambiguous_active_bot" end
	if #selectedRows == 1 then
		return selectedRows[1], nil, nil, { rows = rows, selected = selectedRows[1] }
	end
	local expandedRows, expandedFolds = {}, {}
	for _, row in ipairs(rows) do
		local fold, foldReason = findFoldButton(row, H, budget)
		if foldReason then return nil, foldReason end
		if fold then
			local open, openReason = foldButtonOpen(fold, H, budget)
			if openReason then return nil, openReason end
			if open then
				expandedRows[#expandedRows + 1] = row
				expandedFolds[#expandedFolds + 1] = fold
			end
		end
	end
	local chatOwners, activeChat = {}, nil
	local function addChatOwner(owner)
		if not owner then return end
		for _, existing in ipairs(chatOwners) do
			if existing == owner then return end
		end
		chatOwners[#chatOwners + 1] = owner
	end
	local function scanChatElement(element, owner, depth)
		if failure then return end
		if depth > 16 then failure = "scan_depth"; return end
		if not budget.visited() then failure = "scan_timeout"; return end
		local role = H.attr(element, "AXRole")
		local classes = H.attr(element, "AXDOMClassList")
		if type(classes) == "table" and isChatRowInfo(element, classes, H) then
			if chatRowActiveInfo(element, classes, H) then
				addChatOwner(owner)
				activeChat = element
			end
			return
		end
		if role == "AXGroup" or role == "AXScrollArea" or role == "AXOutline" then
			for _, child in ipairs(H.attr(element, "AXChildren") or {}) do
				scanChatElement(child, owner, depth + 1)
				if failure then return end
			end
		end
	end
	for _, task in ipairs(chatTasks) do
		if task.owner then
			scanChatElement(task.element, task.owner, 0)
			if failure then return nil, failure end
		end
	end
	local evidence = { rows = rows, chat = activeChat }
	if #expandedRows == 1 then
		if #chatOwners == 0 or (#chatOwners == 1 and chatOwners[1] == expandedRows[1]) then
			evidence.fold = expandedFolds[1]
			return expandedRows[1], nil, expandedFolds[1], evidence
		end
		return nil, "ambiguous_active_bot"
	end
	if #chatOwners == 1 then return chatOwners[1], nil, nil, evidence end
	return nil, "no_active_bot"
end

local function readBotRowInfo(row, H, budget)
	budget = budget or makeScanBudget()
	local name, host, hostError, failure = nil, nil, nil, nil
	local function walk(element, depth, inSrOnly)
		if failure then return end
		if depth > 16 then failure = "scan_depth"; return end
		if not budget.visited() then failure = "scan_timeout"; return end
		local classes = H.attr(element, "AXDOMClassList")
		local skipText = inSrOnly or H.classListHas(classes, "sr-only")
		if element ~= row and isChatRowInfo(element, classes, H) then return end
		local role = H.attr(element, "AXRole")
		if not name and role == "AXStaticText" and not skipText then
			local value = H.trimmed(H.attr(element, "AXValue"))
			if not value or value == "" then value = H.trimmed(H.attr(element, "AXTitle")) end
			if value and value ~= "" and value:lower():sub(1, 7) ~= "unread:" then
				name = value
			end
		end
		if role == "AXImage" then
			local parsed, reason = H.readImageHost(element)
			if reason then
				hostError = hostError or reason
			elseif parsed then
				if host and host ~= parsed then
					hostError = "ambiguous_host"
				else
					host = parsed
				end
			end
		end
		for _, child in ipairs(H.attr(element, "AXChildren") or {}) do
			walk(child, depth + 1, skipText)
			if failure then return end
		end
	end
	walk(row, 0, false)
	if failure then return nil, failure end
	if not name then return nil, "missing_bot_name" end
	if hostError then return nil, hostError end
	return { row = row, name = name, host = host, remote = host ~= nil }
end

local function readActiveBotInfo(window, H, budget)
	budget = budget or makeScanBudget()
	local row, reason, _, evidence = findSelectedBotRow(window, H, budget)
	if not row then return nil, reason end
	local info, infoReason = readBotRowInfo(row, H, budget)
	if not info then return nil, infoReason end
	info.evidence = evidence
	if not budget.check() then
		return nil, (budget.failure and budget.failure()) or "scan_timeout"
	end
	return info
end

local function normalizeEnvironmentSelector(host)
	if type(host) ~= "string" then return nil end
	local trimmed = host:match("^[ \t\r\n\f\v]*(.-)[ \t\r\n\f\v]*$")
	if not trimmed or trimmed == "" then return nil end
	if trimmed:lower() == "local" then return nil end
	for index = 1, #trimmed do
		local byte = trimmed:byte(index)
		if byte < 0x20 or byte == 0x7F then return nil end
	end
	local first, last = trimmed:sub(1, 1), trimmed:sub(-1)
	if (first == "'" or first == "\"") and last == first then return nil end
	return trimmed
end

local function botEnvironment(bot)
	if bot.remote then
		return normalizeEnvironmentSelector(bot.host)
	end
	return "local"
end

local function rightTabLabelMatches(label, aliases)
	local lower = label:lower()
	for _, alias in ipairs(aliases) do
		local needle = alias:lower()
		if lower == needle or lower:sub(1, #needle) == needle then
			local nextChar = lower:sub(#needle + 1, #needle + 1)
			if nextChar == "" or not nextChar:match("%w") then return true end
		end
	end
	return false
end

local function findRightSidebarTab(window, H, name, budget)
	local aliases = RIGHT_TAB_ALIASES[name]
	if not aliases then return nil, "tab_not_found" end
	local found, reason = findUniqueMatches(window, H, function(element)
		if H.attr(element, "AXRole") ~= "AXButton" then return false end
		if not H.classListHas(H.attr(element, "AXDOMClassList"), "right-sidebar-header-no-drag") then
			return false
		end
		return labelMatchesAny(element, H, function(label)
			return rightTabLabelMatches(label, aliases)
		end)
	end, "ambiguous_home_tab", budget, RIGHT_SIDEBAR_FIND_OPTIONS)
	if reason then return nil, reason end
	if not found then return nil, "tab_not_found" end
	return found
end

local function rightTabActive(tab, H)
	return H.classListHas(H.attr(tab, "AXDOMClassList"), "bg-pill-active-bg")
end

local function findRightSidebarToggle(window, H, budget)
	local found, reason = findUniqueMatches(window, H, function(element)
		if H.attr(element, "AXRole") ~= "AXButton" then return false end
		local hasToggleClass = H.classListHas(
			H.attr(element, "AXDOMClassList"), "sidebar-toggle")
		return labelMatchesAny(element, H, function(label)
			return isSidebarToggleLabel(label, hasToggleClass)
		end)
	end, "ambiguous_toggle", budget, RIGHT_SIDEBAR_FIND_OPTIONS)
	if reason then return nil, reason end
	if not found then return nil, "no_right_sidebar" end
	return found
end

local function isRightSidebarHeaderContainer(element, H)
	local classes = H.attr(element, "AXDOMClassList")
	if type(classes) ~= "table" then return false end
	for _, class in ipairs(classes) do
		if type(class) == "string" and class:sub(1, 21) == "right-sidebar-header-"
			and class ~= "right-sidebar-header-no-drag" then
			return true
		end
	end
	return false
end

local function isRightSidebarContainer(element, H)
	if H.attr(element, "AXRole") ~= "AXGroup" then return false end
	local classes = H.attr(element, "AXDOMClassList")
	if type(classes) ~= "table" then return false end
	for _, class in ipairs(classes) do
		-- Exclude unrelated query containers such as @container/thread.
		if class == "@container" or class == "@container/item-pane"
			or class == "@container/settings-view" then
			return true
		end
	end
	return false
end

local function isRightSidebarBoundary(element, H, window)
	if not element then return true end
	if window and element == window then return true end
	if H.attr(element, "AXRole") == "AXWindow" then return true end
	-- Never treat Orca's application root as a right-sidebar scope: another
	-- column under it may still contain a decoy @container while the real
	-- right sidebar is loading.
	return H.attr(element, "AXDOMIdentifier") == "root"
end

local function trustedElementLabels(element, H)
	local labels = {}
	for _, key in ipairs({ "AXTitle", "AXDescription" }) do
		local value = H.attr(element, key)
		local text = H.trimmed(value)
		if text and text ~= "" then labels[#labels + 1] = text end
	end
	return labels
end

local function trustedLabelMatchesAny(element, H, matcher)
	for _, label in ipairs(trustedElementLabels(element, H)) do
		if matcher(label) then return true end
	end
	return false
end

local function isBotSettingsNavLabel(label)
	local text = normalizeButtonLabel(label)
	local lower = text:lower()
	return lower == "bot settings" or lower == "bot 设置" or lower == "bot设置"
end

local function isTrustedNavigationLandmark(element, H)
	local role = H.attr(element, "AXRole")
	if role == "AXButton" or role == "AXStaticText" or role == "AXHeading" then
		return false
	end
	local subrole = H.attr(element, "AXSubrole")
	return subrole == "AXLandmarkNavigation"
		or subrole == "AXNavigation"
		or role == "AXLandmarkNavigation"
		or role == "AXNavigation"
		or role == "AXLandmark"
end

local function isBotSettingsNavContainer(element, H)
	if H.attr(element, "AXEnabled") == false then return false end
	if not isTrustedNavigationLandmark(element, H) then return false end
	return trustedLabelMatchesAny(element, H, isBotSettingsNavLabel)
end

local function isSettingsBackLabel(label)
	return isBackToHomeLabel(label) or isBackToSettingsLabel(label)
end

local function findFlatSettingsBackButton(root, H, budget)
	local matches, reason = findNodes(root, H, function(element)
		if H.attr(element, "AXRole") ~= "AXButton" then return false end
		return trustedLabelMatchesAny(element, H, isSettingsBackLabel)
	end, 2, budget, RIGHT_SIDEBAR_FIND_OPTIONS)
	if not matches then return nil, reason end
	if #matches == 0 then return nil end
	if #matches > 1 then
		local hasBackToHome = false
		for _, match in ipairs(matches) do
			if trustedLabelMatchesAny(match, H, isBackToHomeLabel) then
				hasBackToHome = true
				break
			end
		end
		return nil, hasBackToHome and "ambiguous_back_home" or "ambiguous_back_settings"
	end
	return matches[1]
end

local function findFlatSettingsBackControl(scope, H, budget)
	-- Real Orca 1.4.324 can drop the unlabeled @container/settings-view div
	-- from Chromium's AX tree, leaving the Bot settings nav/region directly
	-- under the right-sidebar shell. Require an enabled Bot settings nav so a
	-- generic Back to Home/AXHelp button elsewhere can never enter this branch,
	-- then enforce uniqueness across every back-to-home/settings control in
	-- the whole scope (thread and long-chat subtrees stay skipped).
	local navs, navReason = findNodes(scope, H, function(element)
		return isBotSettingsNavContainer(element, H)
	end, 1, budget, RIGHT_SIDEBAR_FIND_OPTIONS)
	if not navs then return nil, navReason end
	if #navs == 0 then return nil end
	return findFlatSettingsBackButton(scope, H, budget)
end

local function findRightSidebarContent(tab, H, budget, window)
	-- Real Orca 1.4.324 attaches the Home tab directly to the right-sidebar
	-- shell (AXParent). Older builds wrapped tabs in a right-sidebar-header-*
	-- group whose parent is the shell; look up one extra level only for that
	-- legacy wrapper and never climb into the window or application root.
	local scope = tab and H.attr(tab, "AXParent")
	if not scope or isRightSidebarBoundary(scope, H, window) then
		return nil, "no_right_sidebar"
	end
	if isRightSidebarHeaderContainer(scope, H) then
		scope = H.attr(scope, "AXParent")
		if not scope or isRightSidebarBoundary(scope, H, window) then
			return nil, "no_right_sidebar"
		end
	end
	local matches, reason = findNodes(scope, H, function(element)
		return isRightSidebarContainer(element, H)
	end, 16, budget, RIGHT_SIDEBAR_FIND_OPTIONS)
	if not matches then return nil, reason end
	if #matches == 0 then
		local back, backReason = findFlatSettingsBackControl(scope, H, budget)
		if backReason then return nil, backReason end
		if back then return scope, nil, back end
		return nil, "no_right_sidebar"
	end
	if #matches >= 16 then return nil, "ambiguous_right_sidebar" end
	local candidateSet = {}
	for _, match in ipairs(matches) do candidateSet[match] = true end
	local topLevel = {}
	for _, match in ipairs(matches) do
		local ancestor = H.attr(match, "AXParent")
		local nested = false
		for _ = 1, 16 do
			if not ancestor or isRightSidebarBoundary(ancestor, H, window) then break end
			if candidateSet[ancestor] then nested = true; break end
			ancestor = H.attr(ancestor, "AXParent")
		end
		if not nested then topLevel[#topLevel + 1] = match end
	end
	if #topLevel == 0 or #topLevel > 1 then return nil, "ambiguous_right_sidebar" end
	return topLevel[1]
end

local function actionToggleSection(section)
	local context, window, H = actionContext()
	if not context then return false, window end
	local button, reason = findSectionButton(window, H, section)
	if not button then return false, reason end
	local stateReason = sectionButtonState(button, H, section)
	if stateReason then return false, stateReason end
	local aliases = SECTION_ALIASES[section]
	local _, initialDirection = sectionButtonInfo(button, H, section, aliases)
	local initialExpanded = H.attr(button, "AXExpanded")
	local function validate()
		if not running then return false, "stopped" end
		if not guardActive then return false, "disabled" end
		local problem = sectionButtonState(button, H, section, initialDirection)
		if problem then return false, problem end
		return true
	end
	local function flippedAfterPress()
		local function flipped()
			if not validElement(button) then return false end
			local _, direction = sectionButtonInfo(button, H, section, aliases)
			if direction and direction ~= initialDirection then return true end
			local expanded = H.attr(button, "AXExpanded")
			return type(initialExpanded) == "boolean" and type(expanded) == "boolean"
				and expanded ~= initialExpanded
		end
		if flipped() then return true end
		if hs and hs.timer and hs.timer.usleep then
			pcall(hs.timer.usleep, 5000)
			if flipped() then return true end
		end
		return false
	end
	local pressBudget = makeScanBudget(UI_SCAN_DEADLINE_NS)
	local pressed, pressReason = pressElement(
		context, window, button, H, pressBudget, validate, flippedAfterPress)
	if not pressed then return false, pressReason or "click_failed" end
	return true
end

local function actionToggleBotChats()
	local budget = makeScanBudget()
	local context, window, H = actionContext()
	if not context then return false, window end
	local row, reason, fold = findSelectedBotRow(window, H, budget)
	if not row then return false, reason end
	if not fold then
		fold, reason = findFoldButton(row, H, budget)
		if not fold then return false, reason or "fold_not_found" end
	end
	local pressed, pressReason = pressElement(context, window, fold, H, budget)
	if not pressed then return false, pressReason or "click_failed" end
	return true
end

local function clearTaskCallback(task)
	if not task then return end
	local bots = botsModule()
	if bots.helpers and bots.helpers.clearTaskCallback then
		bots.helpers.clearTaskCallback(task)
	elseif task.setCallback then
		pcall(task.setCallback, task, nil)
	end
end

local function releaseFailedTask(task)
	if not task then return end
	local bots = botsModule()
	if bots.helpers and bots.helpers.releaseFailedTask then
		bots.helpers.releaseFailedTask(task)
	else
		clearTaskCallback(task)
	end
end

local function decodeJson(stdout)
	if type(stdout) ~= "string" then return nil end
	local trimmed = stdout:match("^[ \t\r\n\f\v]*(.-)[ \t\r\n\f\v]*$")
	if not trimmed or trimmed == "" then return nil end
	if not hs.json or not hs.json.decode then return nil end
	local ok, decoded = pcall(hs.json.decode, stdout)
	if ok and type(decoded) == "table" then return decoded end
	return nil
end

local function inspectPathState(path)
	if type(path) ~= "string" or path == "" then return "absent", nil end
	local ok, file, openErr = pcall(io.open, path, "rb")
	if not ok then return "unknown", tostring(file) end
	if file then
		pcall(file.close, file)
		return "exists", nil
	end
	if type(openErr) == "string" then
		local lower = openErr:lower()
		if lower:find("no such file", 1, true) or lower:find("enoent", 1, true) then
			return "absent", nil
		end
	end
	return "unknown", type(openErr) == "string" and openErr or "io.open failed"
end

local function removeTrackedOutputPath(path)
	if type(path) ~= "string" or path == "" then return true end
	local okRemove, removeResult, removeErr = pcall(os.remove, path)
	if okRemove and removeResult == true then
		retainedOutputPaths[path] = nil
		return true
	end
	local state, inspectErr = inspectPathState(path)
	if state == "absent" then
		retainedOutputPaths[path] = nil
		return true
	end
	-- Keep tracking whenever the file still exists or its state cannot be
	-- inspected: concurrent os.remove and io.open failures must not drop it.
	retainedOutputPaths[path] = true
	local reason
	if okRemove then
		reason = "remove failed"
		if removeErr ~= nil then reason = reason .. ": " .. tostring(removeErr) end
	else
		reason = "remove threw: " .. tostring(removeResult)
	end
	if state == "unknown" then
		reason = reason .. "; inspect failed: " .. tostring(inspectErr)
	end
	return false, reason
end

local function retryRetainedOutputCleanups()
	for path in pairs(retainedOutputPaths) do
		removeTrackedOutputPath(path)
	end
end

local function takeJobCleanup(job)
	local cleanup = job and job.cleanupOutputs
	if job then job.cleanupOutputs = nil end
	return cleanup
end

local function cleanupJobOutputs(job)
	local cleanup = takeJobCleanup(job)
	if cleanup then pcall(cleanup) end
end

local function taskRunningState(task)
	if not task then return nil, false end
	local ok, running = pcall(function()
		if type(task.isRunning) ~= "function" then return nil end
		return task.isRunning(task)
	end)
	if not ok then return nil, false end
	if running == true then return true, true end
	if running == false then return false, true end
	return nil, false
end

local function cleanupAfterTaskExit(task, cleanup)
	if not cleanup then return end
	local running, known = taskRunningState(task)
	if known and not running then
		cleanup()
		return
	end
	-- This registry owns both the process and its timer independently of
	-- shortcut lifecycle. stop() and a slow exit must not release either.
	local entry = { task = task, attempts = 0 }
	pendingCleanupEntries[entry] = true
	local function finish()
		if not pendingCleanupEntries[entry] then return end
		pendingCleanupEntries[entry] = nil
		if entry.timer then pcall(entry.timer.stop, entry.timer) end
		clearTaskCallback(task)
		pcall(cleanup)
	end
	-- The original command callback has been detached. Keep a cleanup-only
	-- exit callback as well, so a timer allocation failure cannot lose exit.
	if task.setCallback then pcall(task.setCallback, task, finish) end
	local function poll()
		if not pendingCleanupEntries[entry] then return end
		if entry.timer then pcall(entry.timer.stop, entry.timer) end
		entry.timer = nil
		local alive, certain = taskRunningState(task)
		if certain and not alive then return finish() end
		entry.attempts = entry.attempts + 1
		local delay = entry.attempts > 25 and TERMINATE_CLEANUP_SLOW_POLL_DELAY
			or TERMINATE_CLEANUP_POLL_DELAY
		local ok, timer = pcall(hs.timer.doAfter, delay, poll)
		if ok and timer then entry.timer = timer end
	end
	entry.poll = poll
	poll()
end

local function sweepPendingCleanupEntries()
	for entry in pairs(pendingCleanupEntries) do
		local alive, known = taskRunningState(entry.task)
		if not entry.timer or (known and not alive) then entry.poll() end
	end
	retryRetainedOutputCleanups()
end

local function detachJobTask(job, terminate, failedStart)
	if job.timer then
		pcall(job.timer.stop, job.timer)
		job.timer = nil
	end
	local task = job.task
	job.task = nil
	job.token = nil
	local cleanup = takeJobCleanup(job)
	if not task then
		if cleanup then pcall(cleanup) end
		return
	end
	if failedStart then
		-- A failed task start never launched a process; remove outputs before
		-- releaseFailedTask clears the userdata metatable.
		if cleanup then pcall(cleanup) end
		releaseFailedTask(task)
		return
	end
	clearTaskCallback(task)
	local running, known = taskRunningState(task)
	if terminate or not known or running == true then
		-- Terminate first and only remove temp outputs after the process has
		-- actually exited, otherwise a late shell redirect could recreate them.
		pcall(task.terminate, task)
		cleanupAfterTaskExit(task, cleanup)
	elseif cleanup then
		pcall(cleanup)
	end
end

local function normalizeErrorDetail(value)
	local bots = botsModule()
	local helper = bots and bots.helpers and bots.helpers.normalizeErrorDetail
	if type(helper) ~= "function" then return nil end
	return helper(value)
end

local function firstErrorLine(text)
	if type(text) ~= "string" then return nil end
	for line in text:gmatch("[^\r\n]+") do
		local normalized = normalizeErrorDetail(line)
		if normalized then return normalized end
	end
	return nil
end

local function itemErrorDetail(stdout, stderr)
	local data = decodeJson(stdout)
	if type(data) == "table" then
		local err = data.error
		if type(err) == "table" then err = err.message end
		local message = normalizeErrorDetail(err)
		if message then return message end
	end
	local line = firstErrorLine(stderr)
	if line then return line end
	if data == nil then return firstErrorLine(stdout) end
	return nil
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

local function itemCommandTimeout(environment)
	if environment == "local" then return CLI_TIMEOUT_SECONDS end
	return REMOTE_CLI_TIMEOUT_SECONDS
end

local function itemContext(job)
	return string.format("Bot %s，环境 %s", tostring(job.botName), tostring(job.environment))
end

local function showItemFailure(message)
	showAlert("打开 Orca Item 失败：" .. errorText(message))
end

local function abortItemJob(job, message, terminate)
	if pendingItemJob ~= job then return end
	pendingItemJob = nil
	itemJobGeneration = itemJobGeneration + 1
	detachJobTask(job, terminate == true, false)
	if running then showItemFailure(message) end
end

local function cancelPendingItemJob(message, alert)
	if not pendingItemJob then return end
	local job = pendingItemJob
	pendingItemJob = nil
	itemJobGeneration = itemJobGeneration + 1
	detachJobTask(job, true, false)
	if alert and running then showItemFailure(message) end
end

local function finishItemJob(job)
	if pendingItemJob ~= job then return end
	pendingItemJob = nil
	itemJobGeneration = itemJobGeneration + 1
	if job.timer then
		pcall(job.timer.stop, job.timer)
		job.timer = nil
	end
	cleanupJobOutputs(job)
end

local function invokeItemCallback(job, fn)
	local ok, err = pcall(fn)
	if not ok and pendingItemJob == job then
		abortItemJob(job, "AX 查询失败：" .. tostring(err), false)
	end
end

local function makeTempOutputPaths()
	local okOut, stdoutPath = pcall(os.tmpname)
	if not okOut or type(stdoutPath) ~= "string" or stdoutPath == "" then
		return nil, nil
	end
	local okErr, stderrPath = pcall(os.tmpname)
	if not okErr or type(stderrPath) ~= "string" or stderrPath == ""
		or stderrPath == stdoutPath then
		removeTrackedOutputPath(stdoutPath)
		if okErr and type(stderrPath) == "string" and stderrPath ~= ""
			and stderrPath ~= stdoutPath then
			removeTrackedOutputPath(stderrPath)
		end
		return nil, nil
	end
	return stdoutPath, stderrPath
end

local function readOutputFile(path, maxBytes)
	local ok, dataOrReason = pcall(function()
		local file, openErr = io.open(path, "rb")
		if not file then error("open failed: " .. tostring(openErr), 0) end
		local okRead, data, readErr = pcall(function()
			return file:read(maxBytes + 1)
		end)
		local okClose, closeErr = pcall(file.close, file)
		if not okRead then error(data, 0) end
		if data == nil and readErr ~= nil then error(readErr, 0) end
		if not okClose then error(closeErr, 0) end
		return data or ""
	end)
	if not ok then return nil, "output_read_failed" end
	if #dataOrReason > maxBytes then return nil, "response_too_large" end
	return dataOrReason
end

local function runItemCommand(job, argv, onFinish)
	if pendingItemJob ~= job or job.generation ~= itemJobGeneration then return end
	if type(job.cliPath) ~= "string" or job.cliPath == "" then
		abortItemJob(job, ERROR_MESSAGES.missing_cli, false)
		return
	end
	sweepPendingCleanupEntries()
	local stdoutPath, stderrPath = makeTempOutputPaths()
	if not stdoutPath or not stderrPath then
		abortItemJob(job, "temp_output_failed", false)
		return
	end
	local cleaned = false
	local function cleanupOutputs()
		if cleaned then return true end
		local allRemoved = true
		if not removeTrackedOutputPath(stdoutPath) then allRemoved = false end
		if not removeTrackedOutputPath(stderrPath) then allRemoved = false end
		if allRemoved then cleaned = true end
		return allRemoved
	end
	local function releaseCleanupSlot()
		if job.cleanupOutputs == cleanupOutputs then job.cleanupOutputs = nil end
	end
	job.cleanupOutputs = cleanupOutputs
	local token = {}
	job.token = token
	-- Fixed script + positional argv only; never concatenate caller values
	-- into the shell script string.
	local commandArgv = {
		"-c", ITEM_COMMAND_SCRIPT, "orca_item_cmd",
		stdoutPath, stderrPath, job.cliPath,
	}
	for _, arg in ipairs(argv or {}) do commandArgv[#commandArgv + 1] = arg end
	local okNew, task = pcall(hs.task.new, ITEM_COMMAND_SHELL,
		function(exitCode, _stdout, _stderr)
			if pendingItemJob ~= job or job.token ~= token or job.generation ~= itemJobGeneration then
				cleanupOutputs()
				releaseCleanupSlot()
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
			local okRead, stdout, stdoutReason, stderr, stderrReason = pcall(function()
				local out, outReason = readOutputFile(stdoutPath, MAX_ITEM_OUTPUT_BYTES)
				local err, errReason = readOutputFile(stderrPath, MAX_ITEM_OUTPUT_BYTES)
				return out, outReason, err, errReason
			end)
			cleanupOutputs()
			releaseCleanupSlot()
			if not okRead then
				abortItemJob(job, "output_read_failed", false)
				return
			end
			if stdoutReason == "response_too_large" or stderrReason == "response_too_large" then
				abortItemJob(job, "response_too_large", false)
				return
			end
			if stdoutReason or stderrReason then
				abortItemJob(job, "output_read_failed", false)
				return
			end
			invokeItemCallback(job, function()
				onFinish(exitCode, stdout, stderr)
			end)
		end, commandArgv)
	if not okNew or not task then
		cleanupOutputs()
		releaseCleanupSlot()
		if pendingItemJob == job then
			pendingItemJob = nil
			itemJobGeneration = itemJobGeneration + 1
		end
		if okNew and task then releaseFailedTask(task) end
		if running then showItemFailure("无法启动 orca 命令") end
		return
	end
	local stripped, stripReason = stripInheritedAgentSession(task)
	if not stripped then
		releaseFailedTask(task)
		abortItemJob(job, stripReason, false)
		return
	end
	job.task = task
	local started, result = pcall(task.start, task)
	if not started or not result then
		if pendingItemJob == job then
			pendingItemJob = nil
			itemJobGeneration = itemJobGeneration + 1
		end
		detachJobTask(job, false, true)
		if running then showItemFailure("无法启动 orca 命令") end
		return
	end
	if pendingItemJob ~= job or job.token ~= token or job.generation ~= itemJobGeneration then
		detachJobTask(job, true, false)
		return
	end
	local timeoutSeconds = itemCommandTimeout(job.environment)
	local okTimer, timer = pcall(hs.timer.doAfter, timeoutSeconds, function()
		local okCallback = pcall(function()
			if pendingItemJob ~= job or job.token ~= token or job.generation ~= itemJobGeneration then
				return
			end
			local message = string.format("查询 Item 超时（%s，超时 %d 秒），结果未知",
				itemContext(job), timeoutSeconds)
			abortItemJob(job, message, true)
		end)
		if not okCallback and pendingItemJob == job then
			abortItemJob(job, "查询超时定时器回调失败", true)
		end
	end)
	if not okTimer or not timer then
		abortItemJob(job, "无法创建查询超时定时器", true)
		return
	end
	job.timer = timer
end

local ITEM_GROUP_RANK = {
	needs_you = 1, working = 2, waiting = 3, planned = 4,
	snoozed = 5, stale = 6, closed = 7,
}

local function validateItems(items)
	if type(items) ~= "table" then return nil, "invalid_item_list" end
	local out, seen = {}, {}
	for _, item in ipairs(items) do
		if type(item) ~= "table" then return nil, "invalid_item_list" end
		local number = item.number
		if type(number) ~= "number" or number <= 0 or number ~= math.floor(number) then
			return nil, "invalid_item_list"
		end
		if not seen[number] then
			seen[number] = true
			out[#out + 1] = item
		end
	end
	return out
end

-- The CLI item JSON exposes status and snoozedUntil, but not seenEventId /
-- unread state or staleDays / stale classification.  Grouping can therefore
-- match Home panel group order and snoozed expiry, while unseen-first and
-- stale grouping cannot be reproduced from CLI data alone.
local function itemDisplayGroup(item, now)
	local status = item.status
	if status == "done" or status == "canceled" then return "closed" end
	if type(item.snoozedUntil) == "number" and item.snoozedUntil > now then return "snoozed" end
	if status == "needs_you" then return "needs_you" end
	if status == "working" or status == "in_progress" then return "working" end
	if status == "waiting" then return "waiting" end
	if status == "planned" then return "planned" end
	return "planned"
end

local function orderItemsForDisplay(items, now)
	now = now or (os.time() * 1000)
	local decorated = {}
	for index, item in ipairs(items) do
		local group = itemDisplayGroup(item, now)
		local activity = type(item.lastActivityAt) == "number" and item.lastActivityAt or 0
		local snoozedUntil = type(item.snoozedUntil) == "number" and item.snoozedUntil or nil
		-- Orca 1.4.324 uses botItemActivityAt: an expired snooze raises the
		-- sort activity to max(lastActivityAt, snoozedUntil).
		if snoozedUntil and snoozedUntil <= now and snoozedUntil > activity then
			activity = snoozedUntil
		end
		decorated[#decorated + 1] = {
			item = item,
			index = index,
			rank = ITEM_GROUP_RANK[group] or ITEM_GROUP_RANK.planned,
			activity = activity,
			snoozedUntil = snoozedUntil or 0,
			number = item.number,
		}
	end
	local snoozedRank = ITEM_GROUP_RANK.snoozed
	table.sort(decorated, function(a, b)
		if a.rank ~= b.rank then return a.rank < b.rank end
		if a.rank == snoozedRank then
			if a.snoozedUntil ~= b.snoozedUntil then return a.snoozedUntil < b.snoozedUntil end
			if a.number ~= b.number then return a.number > b.number end
			return a.index < b.index
		end
		if a.activity ~= b.activity then return a.activity > b.activity end
		if a.number ~= b.number then return a.number > b.number end
		return a.index < b.index
	end)
	local ordered = {}
	for _, entry in ipairs(decorated) do ordered[#ordered + 1] = entry.item end
	return ordered
end

local function selectTargetItem(items, now)
	local valid, reason = validateItems(items)
	if not valid then return nil, reason end
	if #valid == 0 then return nil, "no_open_items" end
	now = now or (os.time() * 1000)
	-- Active Needs you items rank first. Prefer Home only within the
	-- highest available group, preserving display order among matches.
	local ordered = orderItemsForDisplay(valid, now)
	local topGroup = itemDisplayGroup(ordered[1], now)
	for _, item in ipairs(ordered) do
		if itemDisplayGroup(item, now) ~= topGroup then break end
		if type(item.chat) == "table" and item.chat.kind == "home" then
			return item.number, nil, true
		end
	end
	return ordered[1].number, nil, false
end

function M.selectItemTarget(items, now)
	return selectTargetItem(items, now)
end

function M.orderItemTargets(items, now)
	local valid, reason = validateItems(items)
	if not valid then return nil, reason end
	return orderItemsForDisplay(valid, now)
end

local function revalidateItemTarget(job, window, H, budget)
	budget = budget or makeScanBudget()
	if not running or not guardActive then return false, "disabled" end
	if not H.stillFocused(job.context) or hs.axuielement.windowElement(job.context.window) ~= window then
		return false, "focus_changed"
	end
	local currentBot, botReason = readActiveBotInfo(window, H, budget)
	if not currentBot then return false, botReason or "no_active_bot" end
	local currentEnv = botEnvironment(currentBot)
	if not currentEnv then return false, "invalid_host" end
	if currentBot.row ~= job.botRow or currentBot.name ~= job.botName or currentEnv ~= job.environment then
		return false, "item_changed"
	end
	return true, currentBot
end

local function isItemDetailPane(content, H)
	return H.classListHas(H.attr(content, "AXDOMClassList"), "@container/item-pane")
end

local function labelStartsWithItemNumber(label, number)
	local prefix = "#" .. tostring(number)
	if type(label) ~= "string" or label:sub(1, #prefix) ~= prefix then return false end
	local nextChar = label:sub(#prefix + 1, #prefix + 1)
	return nextChar == "" or not nextChar:match("%d")
end

local function findHomeItemButton(content, number, H, budget)
	return findOne(content, H, function(element)
		if H.attr(element, "AXRole") ~= "AXButton" then return false end
		local title = H.attr(element, "AXTitle")
		if not labelStartsWithItemNumber(title, number) then return false end
		local ancestor = H.attr(element, "AXParent")
		for _ = 1, 8 do
			if not ancestor then break end
			if H.attr(ancestor, "AXRole") == "AXGroup"
				and H.classListHas(H.attr(ancestor, "AXDOMClassList"), "group/item") then
				return true
			end
			ancestor = H.attr(ancestor, "AXParent")
		end
		return false
	end, budget, CONTENT_SCAN_OPTIONS)
end

local function findItemDetailPane(content, H, budget)
	local matches, reason = findNodes(content, H, function(element)
		if H.attr(element, "AXRole") ~= "AXGroup" then return false end
		return isItemDetailPane(element, H)
	end, 2, budget, CONTENT_SCAN_OPTIONS)
	if not matches then return nil, reason end
	if #matches > 1 then return nil, "ambiguous_item_pane" end
	return matches[1]
end

local function parseItemNumberLabel(label)
	if type(label) ~= "string" then return nil end
	local digits = label:match("^#(%d+)")
	if not digits then return nil end
	return tonumber(digits)
end

local function validRect(rect)
	return type(rect) == "table"
		and type(rect.x) == "number" and type(rect.y) == "number"
		and type(rect.w) == "number" and type(rect.h) == "number"
		and rect.w > 0 and rect.h > 0
end

local function frameInside(rect, bounds)
	return validRect(rect) and validRect(bounds)
		and rect.x >= bounds.x and rect.y >= bounds.y
		and rect.x + rect.w <= bounds.x + bounds.w
		and rect.y + rect.h <= bounds.y + bounds.h
end

local function trustedHeadingNumber(heading, H)
	local labels = trustedElementLabels(heading, H)
	if #labels == 0 then return nil end
	local number = nil
	for _, label in ipairs(labels) do
		local value = parseItemNumberLabel(label)
		if not value then return nil end
		if number and number ~= value then return nil end
		number = value
	end
	return number
end

local function classifyItemDetailHeading(detailPane, number, H, budget, windowBounds)
	if not validElement(detailPane) or not validRect(windowBounds) then return "unknown" end
	if not elementVisibleInBounds(detailPane, H, windowBounds, true) then return "unknown" end
	local paneRect = H.attr(detailPane, "AXFrame")
	if not validRect(paneRect) then return "unknown" end
	local matches, reason = findNodes(detailPane, H, function(element)
		return H.attr(element, "AXRole") == "AXHeading"
	end, 16, budget, CONTENT_SCAN_OPTIONS)
	if not matches or reason then return "unknown" end
	local candidates = {}
	for _, heading in ipairs(matches) do
		if elementVisibleInBounds(heading, H, windowBounds, true) then
			local rect = H.attr(heading, "AXFrame")
			if validRect(rect) and frameInside(rect, paneRect) and frameInside(rect, windowBounds) then
				-- Sticky activity labels can sit above the item title without an item number.
				local headingNumber = trustedHeadingNumber(heading, H)
				if headingNumber ~= nil then
					candidates[#candidates + 1] = {
						element = heading, y = rect.y, number = headingNumber,
					}
				end
			end
		end
	end
	if #candidates == 0 then return "unknown" end
	local best = candidates[1]
	local ties = 1
	for index = 2, #candidates do
		local candidate = candidates[index]
		if candidate.y < best.y then
			best = candidate
			ties = 1
		elseif candidate.y == best.y then
			ties = ties + 1
		end
	end
	if ties > 1 then return "unknown" end
	if best.number == number then return "match", best.element end
	return "different", best.element
end

local function focusItemDetailPane(job, window, H, budget, expectedPane, focusGuard)
	budget = budget or makeScanBudget(FOCUS_TIMING.itemDeadlineNs)
	local function preWrite()
		if not budget.check() then return false end
		local okClass, status = pcall(classifyItemDetailHeading,
			expectedPane, job.targetNumber, H, budget, job.context.frame)
		if not okClass or status ~= "match" then return false end
		if not budget.check() then return false end
		-- Revalidate Bot, active Home tab and pane attachment after heading reads.
		local okBot = revalidateItemTarget(job, window, H, budget)
		if not okBot then return false end
		local homeTab = findRightSidebarTab(window, H, "home", budget)
		if not homeTab or not rightTabActive(homeTab, H) then return false end
		local content = findRightSidebarContent(homeTab, H, budget, window)
		if not content then return false end
		local currentPane = findItemDetailPane(content, H, budget)
		if not currentPane or currentPane ~= expectedPane then return false end
		if not elementVisibleInBounds(expectedPane, H, job.context.frame, true) then return false end
		return budget.check()
	end
	local function alive()
		return budget.check()
	end
	return focusElement(job.context, expectedPane, H, preWrite, alive, focusGuard)
end

local function focusConfirmedItemDetail(job, window, H, budget, expectedPane, focusGuard)
	budget = budget or makeScanBudget(FOCUS_TIMING.itemDeadlineNs)
	local okBot = revalidateItemTarget(job, window, H, budget)
	if not okBot then return false end
	local homeTab = findRightSidebarTab(window, H, "home", budget)
	if not homeTab or not rightTabActive(homeTab, H) then return false end
	local content = findRightSidebarContent(homeTab, H, budget, window)
	if not content then return false end
	local detailPane = findItemDetailPane(content, H, budget)
	if not detailPane or (expectedPane and detailPane ~= expectedPane) then return false end
	if not elementVisibleInBounds(detailPane, H, job.context.frame, true) then return false end
	return focusItemDetailPane(job, window, H, makeScanBudget(FOCUS_TIMING.itemDeadlineNs), detailPane, focusGuard)
end

local function findBackToHome(root, H, budget)
	return findUniqueButtonByLabel(root, H, isBackToHomeLabel, "ambiguous_back_home", budget, CONTENT_SCAN_OPTIONS)
end

local function findBackToSettings(root, H, budget)
	return findUniqueButtonByLabel(root, H, isBackToSettingsLabel, "ambiguous_back_settings", budget, CONTENT_SCAN_OPTIONS)
end

local function findBotSettingsButton(root, H, budget)
	return findUniqueButtonByLabel(root, H, isBotSettingsLabel, "ambiguous_settings_button", budget, CONTENT_SCAN_OPTIONS)
end

local function contentHasItemRow(content, H, budget)
	local row, reason = findOne(content, H, function(element)
		return H.classListHas(H.attr(element, "AXDOMClassList"), "group/item")
	end, budget, CONTENT_SCAN_OPTIONS)
	if reason then return false, reason end
	return row ~= nil
end

local function revalidateUiBot(job, window, H)
	local currentBot, reason = readActiveBotInfo(window, H, makeScanBudget(BOT_SCAN_DEADLINE_NS))
	if not job.botName then
		-- If the initial identity was unknown, any newly visible Bot is treated
		-- as a state change so we never click a new Bot's controls blindly.
		if currentBot then return false, "item_changed" end
		if reason and reason ~= "no_active_bot" and reason ~= "no_bot_list" then
			return false, reason
		end
		return true
	end
	if not currentBot then return false, reason or "no_active_bot" end
	local currentEnv = botEnvironment(currentBot)
	if not currentEnv then return false, "invalid_host" end
	if currentBot.name ~= job.botName or currentEnv ~= job.environment then
		return false, "item_changed"
	end
	return true
end

local attemptUiJob
local scheduleUiRetry

local function uiWaitTransition(job, key, reason)
	local count = (job.waits[key] or 0) + 1
	job.waits[key] = count
	if count <= UI_TRANSITION_WAITS then return false, reason, true end
	return false, reason
end

attemptUiJob = function(job, budget)
	if not running or not guardActive then return false, "disabled" end
	local H = getHelpers()
	local window = hs.axuielement.windowElement(job.context.window)
	if not window then return false, "no_window" end
	local allowed, allowedReason = interactionAllowed(job.context, window, nil, H)
	if not allowed then return false, allowedReason end
	local sameBot, botReason = revalidateUiBot(job, window, H)
	if not sameBot then return false, botReason end
	-- Start the UI scan budget only after Bot revalidation finishes so a slow
	-- Bot check cannot consume the time reserved for sidebar lookup.
	budget = budget or makeScanBudget(UI_SCAN_DEADLINE_NS)

	local function pressAfterBotCheck(element)
		local okBot, reasonBot = revalidateUiBot(job, window, H)
		if not okBot then return false, reasonBot end
		-- Pre-press revalidation has its own Bot budget; give the press guard
		-- a fresh budget instead of adding it to the earlier UI scan budget.
		local pressBudget = makeScanBudget(UI_SCAN_DEADLINE_NS)
		local pressed, pressReason = pressElement(job.context, window, element, H, pressBudget)
		if not pressed then return false, pressReason or "click_failed" end
		return true
	end

	local homeTab, tabReason = findRightSidebarTab(window, H, "home", budget)
	if not homeTab then
		if tabReason and tabReason ~= "tab_not_found" then return false, tabReason end
		if not job.sidebarAttempted then
			local toggle, toggleReason = findRightSidebarToggle(window, H, budget)
			if not toggle then return false, toggleReason or "no_right_sidebar" end
			if H.attr(toggle, "AXEnabled") == false then return false, "no_right_sidebar" end
			local pressed, pressReason = pressAfterBotCheck(toggle)
			if not pressed then return false, pressReason end
			job.sidebarAttempted = true
			return false, "home_tab_not_found", true
		end
		return uiWaitTransition(job, "sidebarWait", "home_tab_not_found")
	end

	if not rightTabActive(homeTab, H) then
		if not job.homeTabAttempted then
			local pressed, pressReason = pressAfterBotCheck(homeTab)
			if not pressed then return false, pressReason or "tab_not_found" end
			job.homeTabAttempted = true
			return false, "tab_not_found", true
		end
		return uiWaitTransition(job, "tabWait", "tab_not_found")
	end

	local content, contentReason, flatBack = findRightSidebarContent(homeTab, H, budget, window)
	if not content then
		if contentReason and contentReason ~= "no_right_sidebar" then
			return false, contentReason
		end
		return uiWaitTransition(job, "contentWait", contentReason or "no_right_sidebar")
	end

	local backToHome, backToHomeReason, backToSettings, backToSettingsReason
	local gear, gearReason = nil, nil
	if flatBack then
		-- Reuse the already validated unique flat-settings back button directly
		-- instead of rescanning the scope with separate finders.
		if trustedLabelMatchesAny(flatBack, H, isBackToHomeLabel) then
			backToHome = flatBack
		else
			backToSettings = flatBack
		end
	else
		backToHome, backToHomeReason = findBackToHome(content, H, budget)
		if backToHomeReason then return false, backToHomeReason end
		backToSettings, backToSettingsReason = findBackToSettings(content, H, budget)
		if backToSettingsReason then return false, backToSettingsReason end
		gear, gearReason = findBotSettingsButton(content, H, budget)
		if gearReason then return false, gearReason end
	end

	if backToHome and not gear then
		if job.kind == "settings" then return true end
		if job.backToHomeAttempted then
			return uiWaitTransition(job, "backToHomeWait", "back_to_home_not_found")
		end
		local pressed, pressReason = pressAfterBotCheck(backToHome)
		if not pressed then return false, pressReason or "click_failed" end
		job.backToHomeAttempted = true
		return false, "back_to_home_not_found", true
	end

	if backToSettings then
		if job.backToSettingsAttempted then
			return uiWaitTransition(job, "backToSettingsWait", "back_to_home_not_found")
		end
		local pressed, pressReason = pressAfterBotCheck(backToSettings)
		if not pressed then return false, pressReason or "click_failed" end
		job.backToSettingsAttempted = true
		return false, "back_to_home_not_found", true
	end

	local detailPane, detailReason = findItemDetailPane(content, H, budget)
	if detailReason then return false, detailReason end
	if detailPane then
		local back, backReason = findUniqueButtonByLabel(
			detailPane, H, isContentBackLabel, "ambiguous_back_home", budget, CONTENT_SCAN_OPTIONS)
		if not back then
			if backReason then return false, backReason end
			return uiWaitTransition(job, "detailBackWait", "item_back_not_found")
		end
		if job.detailBackAttempted then
			return uiWaitTransition(job, "detailBackWait", "item_back_not_found")
		end
		local pressed, pressReason = pressAfterBotCheck(back)
		if not pressed then return false, pressReason or "click_failed" end
		job.detailBackAttempted = true
		return false, "item_back_not_found", true
	end

	local hasItemRow, itemRowReason = contentHasItemRow(content, H, budget)
	if itemRowReason then return false, itemRowReason end
	local onHomeOverview = gear ~= nil or hasItemRow
	if not onHomeOverview then
		return uiWaitTransition(job, "homeStateWait", "home_state_unknown")
	end
	if job.kind == "home" then return true end

	if not gear then
		gear, gearReason = findBotSettingsButton(content, H, budget)
		if gearReason then return false, gearReason end
	end
	if not gear then
		return uiWaitTransition(job, "gearWait", "settings_button_not_found")
	end
	local pressed, pressReason = pressAfterBotCheck(gear)
	if not pressed then return false, pressReason or "click_failed" end
	return true
end

local function releaseUiJob(job)
	if pendingUiJob ~= job then return false end
	if job.retryTimer then
		pcall(job.retryTimer.stop, job.retryTimer)
		job.retryTimer = nil
	end
	job.retryToken = nil
	pendingUiJob = nil
	uiJobGeneration = uiJobGeneration + 1
	return true
end

local function cancelPendingUiJob(message, alert)
	if not pendingUiJob then return end
	local job = pendingUiJob
	releaseUiJob(job)
	if alert and running then showActionFailure(job.label, message) end
end

scheduleUiRetry = function(job)
	if pendingUiJob ~= job or job.generation ~= uiJobGeneration then return end
	if job.steps >= UI_MAX_STEPS then
		releaseUiJob(job)
		if running then showActionFailure(job.label, "ui_timeout") end
		return
	end
	local token = {}
	job.retryToken = token
	local function retry()
		if pendingUiJob ~= job or job.generation ~= uiJobGeneration
			or job.retryToken ~= token then
			return
		end
		job.retryTimer = nil
		job.retryToken = nil
		if not running then return end
		local ok, err = pcall(function()
			if not guardActive then
				releaseUiJob(job)
				if running then showActionFailure(job.label, "disabled") end
				return
			end
			job.steps = job.steps + 1
			local success, reason, again = attemptUiJob(job)
			if pendingUiJob ~= job then return end
			if success then
				releaseUiJob(job)
				return
			end
			if again then
				scheduleUiRetry(job)
				return
			end
			releaseUiJob(job)
			if running then showActionFailure(job.label, reason) end
		end)
		if not ok then
			if pendingUiJob == job then releaseUiJob(job) end
			if running then
				showActionFailure(job.label, "AX 查询失败：" .. tostring(err))
			end
		end
	end
	local okTimer, timer = pcall(hs.timer.doAfter, UI_RETRY_DELAY, retry)
	if not okTimer or not timer then
		releaseUiJob(job)
		if running then showActionFailure(job.label, "无法创建重试定时器") end
		return
	end
	job.retryTimer = timer
end

local function runUiJob(kind, actionName)
	if not running then return false, "stopped" end
	if not guardActive then return false, "disabled" end
	if pendingUiJob and pendingUiJob.kind == kind then return false, "ui_busy" end
	local context, window, H = actionContext()
	if not context then return false, window end
	if pendingUiJob then cancelPendingUiJob("已被新的右侧栏操作取消", false) end
	if pendingItemJob then cancelPendingItemJob("已被新的右侧栏操作取消", false) end
	cancelPendingFocusRetry()
	local budget = makeScanBudget(BOT_SCAN_DEADLINE_NS)
	local okBot, bot, botReason = pcall(readActiveBotInfo, window, H, budget)
	if not okBot then return false, "AX 查询失败：" .. tostring(bot) end
	local botName, environment = nil, nil
	if bot then
		environment = botEnvironment(bot)
		if not environment then return false, "invalid_host" end
		botName = bot.name
	elseif botReason ~= "no_active_bot" and botReason ~= "no_bot_list" then
		return false, botReason
	end
	local job = {
		kind = kind,
		label = ACTION_LABELS[actionName],
		context = context,
		generation = uiJobGeneration,
		steps = 1,
		waits = {},
		botName = botName,
		environment = environment,
	}
	pendingUiJob = job
	local ok, success, reason, again = pcall(attemptUiJob, job)
	if not ok then
		releaseUiJob(job)
		return false, "AX 查询失败：" .. tostring(success)
	end
	if pendingUiJob ~= job then return true end
	if success then
		releaseUiJob(job)
		return true
	end
	if again then
		local okSchedule, err = pcall(scheduleUiRetry, job)
		if not okSchedule then
			if pendingUiJob == job then releaseUiJob(job) end
			if running then
				showActionFailure(job.label, "AX 查询失败：" .. tostring(err))
			end
		end
		return true
	end
	releaseUiJob(job)
	return false, reason
end

local function actionOpenBotHome()
	return runUiJob("home", "open_bot_home")
end

local function actionOpenBotSettings()
	return runUiJob("settings", "open_bot_settings")
end

local tryOpenItem
local scheduleItemRetry
local startOpenItem

local function handleItemAttempt(job, success, reason, retry)
	if pendingItemJob ~= job or job.generation ~= itemJobGeneration then return end
	if success then
		finishItemJob(job)
		return
	end
	if retry then
		scheduleItemRetry(job, reason)
		return
	end
	abortItemJob(job, reason or "item_not_found", false)
end

scheduleItemRetry = function(job, reason)
	if pendingItemJob ~= job or job.generation ~= itemJobGeneration then return end
	local attempts = job.attempts or 0
	if attempts >= ITEM_UI_MAX_RETRIES then
		abortItemJob(job, reason or "item_not_found", false)
		return
	end
	job.attempts = attempts + 1
	local token = {}
	job.retryToken = token
	local function retry()
		if pendingItemJob ~= job or job.generation ~= itemJobGeneration or job.retryToken ~= token then
			return
		end
		job.timer = nil
		job.retryToken = nil
		if not running then return end
		local okCallback = pcall(function()
			invokeItemCallback(job, function()
				if not guardActive then
					abortItemJob(job, "焦点已离开 Orca，已取消", false)
					return
				end
				local budget = makeScanBudget()
				local ok, success, attemptReason, retryAgain = pcall(tryOpenItem, job, budget)
				if not ok then
					abortItemJob(job, "AX 查询失败：" .. tostring(success), false)
					return
				end
				handleItemAttempt(job, success, attemptReason, retryAgain)
			end)
		end)
		if not okCallback and pendingItemJob == job then
			abortItemJob(job, "重试定时器回调失败", false)
		end
	end
	local okTimer, timer = pcall(hs.timer.doAfter, ITEM_UI_RETRY_DELAY, retry)
	if not okTimer or not timer then
		abortItemJob(job, "无法创建重试定时器", false)
		return
	end
	job.timer = timer
end

cancelPendingFocusRetry = function()
	focusRetryGeneration = focusRetryGeneration + 1
	if pendingFocusRetry then
		local entry = pendingFocusRetry
		pendingFocusRetry = nil
		if entry.timer then pcall(entry.timer.stop, entry.timer) end
	end
end

local function scheduleItemFocusRetry(job, window, H)
	cancelPendingFocusRetry()
	local generation = focusRetryGeneration
	local app = hs.axuielement.applicationElement(job.context.app)
	local initial = app and H.attr(app, "AXFocusedUIElement")
	if not initial then return end
	local function focusUnchanged()
		if generation ~= focusRetryGeneration or not running or not guardActive then return false end
		local current = H.attr(app, "AXFocusedUIElement")
		if current ~= initial then return false end
		for _ = 1, 128 do
			if not current then return H.attr(app, "AXFocusedUIElement") == initial end
			local role = H.attr(current, "AXRole")
			if role == "AXTextArea" or role == "AXTextField" or role == "AXComboBox"
				or role == "AXSearchField" or H.attr(current, "AXEditable") == true then
				return false
			end
			current = H.attr(current, "AXParent")
		end
		return false
	end
	if not focusUnchanged() then return end
	local entry = { attempts = 0 }
	pendingFocusRetry = entry
	local schedule
	schedule = function()
		if pendingFocusRetry ~= entry or generation ~= focusRetryGeneration then return end
		local okTimer, timer = pcall(hs.timer.doAfter, ITEM_UI_RETRY_DELAY, function()
			if pendingFocusRetry ~= entry or generation ~= focusRetryGeneration then return end
			entry.timer = nil
			pendingFocusRetry = nil
			local okCallback = pcall(function()
				if not running or not guardActive then return end
				if not H.stillFocused(job.context) then return end
				local currentWindow = hs.axuielement.windowElement(job.context.window)
				if currentWindow ~= window or not focusUnchanged() then return end
				local allowed = revalidateItemTarget(job, currentWindow, H,
					makeScanBudget(BOT_SCAN_DEADLINE_NS))
				if not allowed then return end
				local okFocus, focused = pcall(focusConfirmedItemDetail, job,
					currentWindow, H, makeScanBudget(FOCUS_TIMING.itemDeadlineNs), nil, focusUnchanged)
				if (okFocus and focused) or not focusUnchanged() then return end
				entry.attempts = entry.attempts + 1
				if entry.attempts >= ITEM_UI_FOCUS_MAX_RETRIES then return end
				pendingFocusRetry = entry
				schedule()
			end)
			if not okCallback then pendingFocusRetry = nil end
		end)
		if not okTimer or not timer then
			pendingFocusRetry = nil
			return
		end
		entry.timer = timer
	end
	schedule()
end

-- AXParent and AXWindow can outlive a detached subtree. Require every
-- parent to still publish the child, up through the current window.
local function attachedToWindow(element, window, H, budget, itemContent)
	local inGroup, inContent = false, false
	for _ = 1, 128 do
		if not budget.check() or not validElement(element) then return false end
		if element == window then return not itemContent or (inGroup and inContent) end
		local parent = H.attr(element, "AXParent")
		if not parent then return false end
		local children = H.attr(parent, "AXChildren")
		local contained = false
		for _, child in ipairs(children or {}) do
			if child == element then contained = true; break end
		end
		if not contained then return false end
		if itemContent and not inContent then
			if parent == itemContent then inContent = true
			elseif H.attr(parent, "AXRole") == "AXGroup"
				and H.classListHas(H.attr(parent, "AXDOMClassList"), "group/item") then inGroup = true end
		end
		element = parent
	end
	return false
end

local function selectionStillMatches(evidence, window, H, budget)
	if evidence.chat then
		local chat = evidence.chat
		local classes = H.attr(chat, "AXDOMClassList")
		if not isChatRowInfo(chat, classes, H) or not chatRowActiveInfo(chat, classes, H)
			or not attachedToWindow(chat, window, H, budget) then return false end
	end
	if evidence.fold and not foldButtonOpen(evidence.fold, H, budget) then return false end
	for _, row in ipairs(evidence.rows) do
		if not budget.check() or not validElement(row) or H.selected(row) ~= (row == evidence.selected) then
			return false
		end
	end
	return true
end

tryOpenItem = function(job, budget)
	budget = budget or makeScanBudget()
	if not running or not guardActive then return false, "disabled" end
	local H = getHelpers()
	local window = hs.axuielement.windowElement(job.context.window)
	if not window then return false, "no_window" end
	local allowed, allowedReason = revalidateItemTarget(job, window, H, budget)
	if not allowed then return false, allowedReason end
	local function waitTransition(flag, reason)
		if (job[flag] or 0) < ITEM_UI_TRANSITION_WAITS then
			job[flag] = (job[flag] or 0) + 1
			return false, "retry", true
		end
		return false, reason
	end
	local homeTab, tabReason = findRightSidebarTab(window, H, "home", budget)
	if not homeTab then
		if tabReason and tabReason ~= "tab_not_found" then return false, tabReason end
		if job.sidebarAttempted then return waitTransition("sidebarWaits", "home_tab_not_found") end
		local toggle, toggleReason = findRightSidebarToggle(window, H, budget)
		if not toggle then return false, toggleReason or tabReason or "no_right_sidebar" end
		local ok, reason = revalidateItemTarget(job, window, H, budget)
		if not ok then return false, reason end
		local pressed, pressReason = pressElement(job.context, window, toggle, H, budget)
		if not pressed then return false, pressReason or "click_failed" end
		job.sidebarAttempted = true
		job.sidebarWaits = 0
		return false, "retry", true
	end
	if not rightTabActive(homeTab, H) then
		if job.homeTabAttempted then return waitTransition("homeTabWaits", "tab_not_found") end
		local ok, reason = revalidateItemTarget(job, window, H, budget)
		if not ok then return false, reason end
		local pressed, pressReason = pressElement(job.context, window, homeTab, H, budget)
		if not pressed then return false, pressReason or "tab_not_found" end
		job.homeTabAttempted = true
		job.homeTabWaits = 0
		return false, "retry", true
	end
	local content, contentReason = findRightSidebarContent(homeTab, H, budget, window)
	if not content then return false, contentReason or "no_right_sidebar" end
	local detailPane, detailReason = findItemDetailPane(content, H, budget)
	if detailReason then return false, detailReason end
	if detailPane then
		local okClass, status = pcall(classifyItemDetailHeading,
			detailPane, job.targetNumber, H, budget, job.context.frame)
		if not okClass or status == "unknown" or status == "match" then
			-- Focus uses its own budget so slow discovery scans cannot starve it.
			-- A genuinely ambiguous heading still fails closed in preWrite.
			pcall(focusItemDetailPane, job, window, H,
				makeScanBudget(FOCUS_TIMING.itemDeadlineNs), detailPane)
			return true
		end
		if job.backAttempted then return waitTransition("backWaits", "item_back_not_found") end
		local back = findOne(detailPane, H, function(element)
			if H.attr(element, "AXRole") ~= "AXButton" then return false end
			return labelMatchesAny(element, H, function(label)
				local text = label:match("^[ \t\r\n\f\v]*(.-)[ \t\r\n\f\v]*$")
				return text == "Home" or text == "首页"
			end)
		end, budget, CONTENT_SCAN_OPTIONS)
		if not back then return false, "item_back_not_found" end
		local ok, reason = revalidateItemTarget(job, window, H, budget)
		if not ok then return false, reason end
		local pressed, pressReason = pressElement(job.context, window, back, H, budget)
		if not pressed then return false, pressReason or "click_failed" end
		job.backAttempted = true
		job.backWaits = 0
		return false, "retry", true
	end
	local button, findReason = findHomeItemButton(content, job.targetNumber, H, budget)
	if not button then
		if findReason then return false, findReason end
		job.missingItemAttempts = (job.missingItemAttempts or 0) + 1
		if job.missingItemAttempts > ITEM_UI_MISSING_ITEM_RETRIES then
			return false, "item_not_found"
		end
		return false, "item_not_found", true
	end
	if H.attr(button, "AXEnabled") == false then return false, "item_disabled" end
	if not frameIntersects(H.frame(button), H.frame(content)) then
		return false, "item_offscreen"
	end
	local bot
	local function validateTargetButton(point, prepare)
		if not budget.check() then return false, budget.failure() end
		if prepare then
			-- One discovery pass after actionNames. Subsequent hit tests only
			-- inspect the resolved row, selection markers and target ancestry.
			local ok, result = revalidateItemTarget(job, window, H, budget)
			if not ok then return false, result end
			bot = result
		end
		if not bot or not validElement(button) then return false, "focus_changed" end
		local firstTitle = H.attr(button, "AXTitle")
		if not budget.check() then return false, budget.failure() end
		if not labelStartsWithItemNumber(firstTitle, job.targetNumber) then return false, "item_changed" end
		local rect, bounds = H.frame(button), H.frame(content)
		if not rect or not bounds or not frameIntersects(rect, bounds) then return false, "item_offscreen" end
		point = point or { x = rect.x + rect.w / 2, y = rect.y + rect.h / 2 }
		if not H.contains(rect, point) or not H.contains(bounds, point)
			or not H.contains(job.context.frame, point) then return false, "item_offscreen" end
		local current, reason = readBotRowInfo(bot.row, H, budget)
		if not current then return false, reason end
		if current.name ~= job.botName or botEnvironment(current) ~= job.environment then
			return false, "item_changed"
		end
		if not attachedToWindow(button, window, H, budget, content)
			or not attachedToWindow(homeTab, window, H, budget)
			or not attachedToWindow(bot.row, window, H, budget)
			or not rightTabActive(homeTab, H) then return false, "item_changed" end
		local permitted, why = interactionAllowed(job.context, window, button, H)
		if not permitted then return false, why end
		if not budget.check() then return false, budget.failure() end
		if not H.hitMatches(point, button, window) then return false, "click_failed" end
		if H.attr(button, "AXRole") ~= "AXButton" or H.attr(button, "AXEnabled") == false
			or H.attr(button, "AXTitle") ~= firstTitle
			or not selectionStillMatches(bot.evidence, window, H, budget)
			or hs.axuielement.windowElement(job.context.window) ~= window then return false, "item_changed" end
		if not budget.check() then return false, budget.failure() end
		if H.attr(button, "AXTitle") ~= firstTitle then return false, "item_changed" end
		if not H.hitMatches(point, button, window) then return false, "click_failed" end
		return true
	end
	local pressed, pressReason = pressElement(
		job.context, window, button, H, budget, validateTargetButton)
	if not pressed then return false, pressReason or "click_failed" end
	-- Optional focus retry is isolated from the already-successful open: if the
	-- detail pane appears asynchronously, retry only focusing it without
	-- pressing the item row again or keeping the item shortcut busy.
	local okFocus, focused = pcall(focusConfirmedItemDetail, job, window, H,
		makeScanBudget(FOCUS_TIMING.itemDeadlineNs))
	if not okFocus or not focused then
		-- Retry only when the target detail pane is not ready yet; focus
		-- errors on an already-rendered target pane stay silent.
		local paneReady = false
		local uncertain = false
		local okCheck = pcall(function()
			local homeTab, tabReason = findRightSidebarTab(window, H, "home",
				makeScanBudget(FOCUS_TIMING.itemDeadlineNs))
			if not homeTab then
				if tabReason and tabReason ~= "tab_not_found" then uncertain = true end
				return
			end
			if not rightTabActive(homeTab, H) then uncertain = true; return end
			local content, contentReason = findRightSidebarContent(homeTab, H,
				makeScanBudget(FOCUS_TIMING.itemDeadlineNs), window)
			if not content then
				if contentReason and contentReason ~= "no_right_sidebar" then uncertain = true end
				return
			end
			local detailPane = findItemDetailPane(content, H,
				makeScanBudget(FOCUS_TIMING.itemDeadlineNs))
			if not detailPane then return end
			local okClass, status = pcall(classifyItemDetailHeading, detailPane,
				job.targetNumber, H, makeScanBudget(FOCUS_TIMING.itemDeadlineNs), job.context.frame)
			paneReady = okClass and status == "match"
			if not okClass then uncertain = true end
		end)
		if not okCheck then uncertain = true end
		if not paneReady and not uncertain then pcall(scheduleItemFocusRetry, job, window, H) end
	end
	return true
end

startOpenItem = function(job)
	if pendingItemJob ~= job or job.generation ~= itemJobGeneration then return end
	invokeItemCallback(job, function()
		if not running or not guardActive then
			abortItemJob(job, "焦点已离开 Orca，已取消", false)
			return
		end
		local budget = makeScanBudget()
		local okCall, success, attemptReason, retry = pcall(tryOpenItem, job, budget)
		if not okCall then
			abortItemJob(job, "AX 查询失败：" .. tostring(success), false)
			return
		end
		handleItemAttempt(job, success, attemptReason, retry)
	end)
end

local function buildItemListArgv(job, cursor)
	local argv = {
		"bot", "item", "list", "--bot", job.botName,
		"--environment", job.environment,
		"--limit", tostring(ITEM_PAGE_LIMIT),
	}
	if cursor then
		argv[#argv + 1] = "--cursor"
		argv[#argv + 1] = cursor
	end
	argv[#argv + 1] = "--json"
	return argv
end

local function requestItemPage(job, cursor)
	if pendingItemJob ~= job or job.generation ~= itemJobGeneration then return end
	job.pages = job.pages + 1
	if job.pages > ITEM_MAX_PAGES then
		abortItemJob(job, ERROR_MESSAGES.item_list_truncated, false)
		return
	end
	runItemCommand(job, buildItemListArgv(job, cursor), function(exitCode, stdout, stderr)
		if pendingItemJob ~= job or job.generation ~= itemJobGeneration then return end
		if exitCode ~= 0 then
			local message = string.format("读取 Item 列表失败（%s，退出码 %s）",
				itemContext(job), tostring(exitCode))
			local detail = itemErrorDetail(stdout, stderr)
			if detail then message = message .. "：" .. detail end
			abortItemJob(job, message, false)
			return
		end
		local data = decodeJson(stdout)
		if not data then
			abortItemJob(job, "Item 列表返回不是有效 JSON", false)
			return
		end
		if data.ok ~= true or data.error ~= nil then
			local message = "Item 列表校验失败"
			local detail = itemErrorDetail(stdout, stderr)
			if detail then message = message .. "：" .. detail end
			abortItemJob(job, message, false)
			return
		end
		local result = data.result
		if type(result) ~= "table" or type(result.items) ~= "table" then
			abortItemJob(job, "Item 列表格式异常", false)
			return
		end
		local items, itemReason = validateItems(result.items)
		if not items then
			abortItemJob(job, "Item 列表格式异常", false)
			return
		end
		for _, item in ipairs(items) do
			job.items[#job.items + 1] = item
		end
		local nextCursor = result.nextCursor
		if nextCursor ~= nil then
			if type(nextCursor) ~= "string" or nextCursor == "" then
				abortItemJob(job, "Item 列表格式异常", false)
				return
			end
			if job.seenCursors[nextCursor] then
				abortItemJob(job, ERROR_MESSAGES.item_list_truncated, false)
				return
			end
			job.seenCursors[nextCursor] = true
			requestItemPage(job, nextCursor)
			return
		end
		-- A later page can outrank even a Needs you Home item. Deduplicate
		-- across pages and select only after the cursor is exhausted.
		local number, reason, fromHome = selectTargetItem(job.items)
		if not number then
			abortItemJob(job, ERROR_MESSAGES[reason] or "Item 列表格式异常", false)
			return
		end
		job.targetNumber = number
		job.fromHome = fromHome
		startOpenItem(job)
	end)
end

local function actionActivateItem()
	local budget = makeScanBudget()
	if not running then return false, "stopped" end
	if not guardActive then return false, "disabled" end
	if pendingItemJob then return false, "item_busy" end
	local context, window, H = actionContext()
	if not context then return false, window end
	if pendingUiJob then cancelPendingUiJob("已被打开 Item 操作取消", false) end
	cancelPendingFocusRetry()
	local bot, reason = readActiveBotInfo(window, H, budget)
	if not bot then return false, reason or "no_active_bot" end
	local environment = botEnvironment(bot)
	if not environment then return false, "invalid_host" end
	local cliPath = H.resolveOrcaCli()
	if not cliPath then return false, "missing_cli" end
	local job = {
		phase = "listing",
		cliPath = cliPath,
		generation = itemJobGeneration,
		context = context,
		botName = bot.name, botRow = bot.row,
		environment = environment,
		items = {},
		pages = 0,
		seenCursors = {},
	}
	pendingItemJob = job
	local ok, err = pcall(requestItemPage, job, nil)
	if not ok then
		abortItemJob(job, "无法启动 orca 命令：" .. tostring(err), false)
		return true
	end
	return true
end

local ACTIONS = {
	toggle_bots_section = function() return actionToggleSection("bots") end,
	toggle_projects_section = function() return actionToggleSection("projects") end,
	toggle_threads_section = function() return actionToggleSection("threads") end,
	toggle_bot_chats = actionToggleBotChats,
	activate_item = actionActivateItem,
	open_bot_home = actionOpenBotHome,
	open_bot_settings = actionOpenBotSettings,
}

function M.perform(name, expectedContext)
	local label = ACTION_LABELS[name] or ("执行 Orca 快捷键 " .. tostring(name))
	if not running then
		showActionFailure(label, "stopped")
		return false, "stopped"
	end
	if not guardActive then
		showActionFailure(label, "disabled")
		return false, "disabled"
	end
	local action = ACTIONS[name]
	if type(action) ~= "function" then
		showActionFailure(label, "unknown_action")
		return false, "unknown_action"
	end
	local ok, success, reason = pcall(action, expectedContext)
	if not ok then
		showActionFailure(label, "AX 查询失败：" .. tostring(success))
		return false, "error"
	end
	if not success then
		showActionFailure(label, reason)
		return false, reason
	end
	return true
end

function M.findMainChatComposer(context)
	if type(context) ~= "table" then return nil end
	local ok, result = pcall(findMainChatComposer, context, getHelpers())
	return ok and result or nil
end

local function cleanup()
	if not running then return end
	running = false
	guardActive = false
	cancelPendingItemJob("模块已停止", false)
	cancelPendingUiJob("模块已停止", false)
	cancelPendingFocusRetry()
	retryRetainedOutputCleanups()
	if removeGuardListener then
		removeGuardListener()
		removeGuardListener = nil
	end
	local okBots, bots = pcall(botsModule)
	if okBots and type(bots.setFocusChat) == "function" then pcall(bots.setFocusChat, nil) end
	for _, hotkey in ipairs(hotkeys) do
		if hotkey then
			if hotkey.disable then pcall(hotkey.disable, hotkey) end
			if hotkey.delete then pcall(hotkey.delete, hotkey) end
		end
	end
	hotkeys = {}
	M.hotkeys = nil
end

function M.init()
	if running then return end
	running = true
	local bots = botsModule()
	if type(bots.addGuardListener) ~= "function" then
		running = false
		error("orca_bots guard is unavailable")
	end
	hotkeys = {}
	local function dispatch(actionName)
		if not running or not guardActive then return end
		M.perform(actionName)
	end
	for _, spec in ipairs(HOTKEY_SPECS) do
		local binding = hs.hotkey.new(spec.mods, spec.key, function() dispatch(spec.action) end)
		if binding then
			if binding.disable then pcall(binding.disable, binding) end
			hotkeys[#hotkeys + 1] = binding
		end
	end
	M.hotkeys = hotkeys
	if type(bots.setFocusChat) == "function" then
		pcall(bots.setFocusChat, function(context, confirm, syncConfirm)
			if not running or not guardActive then return false end
			return focusMainChatComposer(context, confirm, syncConfirm)
		end)
	end
	removeGuardListener = bots.addGuardListener(function(active)
		guardActive = active == true
		if not guardActive and running then
			cancelPendingItemJob("焦点已离开 Orca 或 Maccy 面板已打开，已取消", true)
			cancelPendingUiJob("焦点已离开 Orca 或 Maccy 面板已打开，已取消", true)
			cancelPendingFocusRetry()
		end
		for _, hotkey in ipairs(hotkeys) do
			if running and guardActive then
				if hotkey.enable then pcall(hotkey.enable, hotkey) end
			else
				if hotkey.disable then pcall(hotkey.disable, hotkey) end
			end
		end
	end)
	M.cleanup = cleanup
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
	sweepPendingCleanupEntries()
	if M.shutdown and hs.shutdownCallback == M.shutdown then
		hs.shutdownCallback = M.previousShutdown
	end
end

return M

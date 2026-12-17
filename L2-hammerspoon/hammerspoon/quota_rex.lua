local M = {}
local sessionLabel = "AI Quota"
local settingsKey = "quotaRexSession"
local nasLabel = "Remote Host"
local rexHelper = "/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"
local phaseTimeout = 30
local commandTimeout = 10
local cleanupTimeout = 15
local active
local screen = require("quota_tui")

M.sources = {
	{ id = "codex", label = "本机 Codex", window = "Mac Codex", program = "codex", slash = "status" },
	{ id = "agy", location = "本机", window = "Mac AGY", program = "agy", slash = "usage" },
	{ id = "nas", location = "Remote", window = "Remote Host AGY", program = "ssh", slash = "usage" },
}

local function requireValue(value, message)
	if not value then error(message, 0) end
	return value
end

local function rexId(value, kind)
	return type(value) == "string" and value:match("^" .. kind .. ":[%x%-]+$") and value
end

local function monotonic()
	return hs.timer.absoluteTime() / 1e9
end

local function timeLeft(ctx, message)
	local remaining = ctx.deadline - monotonic()
	requireValue(remaining > 0, message or "Rex 额度读取超时")
	return remaining
end

local function stopTimer(ctx)
	if ctx.timer then
		ctx.timer:stop()
		ctx.timer = nil
	end
end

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

local function releaseActiveTask(ctx, terminate)
	local task = ctx.task
	ctx.task, ctx.token = nil, nil
	if not task then return end
	clearTaskCallback(task)
	if terminate then pcall(task.terminate, task) end
end

function M.cancel()
	local ctx = active
	if not ctx then return end
	active = nil
	stopTimer(ctx)
	releaseActiveTask(ctx, true)
	ctx.co, ctx.done = nil, nil
end

local function finish(ctx, failure)
	if active ~= ctx then return end
	local done = ctx.done
	M.cancel()
	if done then done(failure) end
end

local function resume(ctx, ...)
	if active == ctx and not coroutine.resume(ctx.co, ...) then
		finish(ctx, "后台读取意外结束")
	end
end

local function run(ctx, args, message, server, raw)
	local timeout = math.min(commandTimeout, timeLeft(ctx))
	local command = {
		"-u", "REX_HOME", "-u", "REX_SERVER", "-u", "REX_SESSION", "-u", "REX_BLOCK", "-u", "REX_CLIENT",
		ctx.binary, "--autostart=false", "--timeout", "5s",
	}
	if server then
		table.insert(command, "--server")
		table.insert(command, server)
	end
	for _, arg in ipairs(args) do table.insert(command, arg) end
	requireValue(isExecutableFile("/usr/bin/env") and isExecutableFile(ctx.binary), message)
	-- Keep task userdata out of its own callback closure: hs.task keeps the
	-- callback in the Lua registry until the task is destroyed, so capturing
	-- the task from its callback creates an uncollectible cycle.
	local token = {}
	ctx.token = token
	local task = hs.task.new("/usr/bin/env", function(code, stdout)
		if active ~= ctx or ctx.token ~= token then return end
		local current = ctx.task
		ctx.task, ctx.token = nil, nil
		stopTimer(ctx)
		clearTaskCallback(current)
		resume(ctx, code, stdout)
	end, command)
	requireValue(task, message)
	ctx.task = task
	if not task:start() then
		ctx.task, ctx.token = nil, nil
		releaseFailedTask(task)
		error(message, 0)
	end
	ctx.timer = hs.timer.doAfter(timeout, function()
		if active ~= ctx or ctx.token ~= token then return end
		ctx.timer = nil
		releaseActiveTask(ctx, true)
		resume(ctx)
	end)
	local code, stdout = coroutine.yield()
	requireValue(code ~= nil, "Rex 额度读取超时")
	timeLeft(ctx)
	requireValue(code == 0, message)
	if raw then return end
	local ok, result = pcall(hs.json.decode, stdout)
	return requireValue(ok and type(result) == "table" and result, message)
end

local function onMac(ctx, args, message, raw)
	return run(ctx, args, message, ctx.endpoint, raw)
end

local function pause(ctx, seconds, timeoutMessage)
	ctx.timer = hs.timer.doAfter(math.min(seconds, timeLeft(ctx, timeoutMessage)), function()
		ctx.timer = nil
		resume(ctx)
	end)
	coroutine.yield()
	timeLeft(ctx, timeoutMessage)
end

local function readSession(ctx)
	local hosts = run(ctx, { "hosts", "--json" }, "无法读取本机 Rex 路由")
	local home = hosts.home
	ctx.endpoint = requireValue(home and home.this_machine == true and home.reached == true
		and type(home.endpoint) == "string" and home.endpoint:match("^unix:///") and home.endpoint,
		"本机 Rex 不可用")
	local identity = onMac(ctx, { "whoami", "--json" }, "无法确认本机 Rex 身份")
	ctx.hostId = requireValue(identity.endpoint == ctx.endpoint and type(identity.host_id) == "string"
		and identity.host_id, "本机 Rex 身份不符")
	ctx.hosts = hosts.hosts or {}

	local saved = hs.settings.get(settingsKey)
	local state = type(saved) == "table" and saved.host == ctx.hostId and saved
		or { host = ctx.hostId, panes = {} }
	local listed = onMac(ctx, { "ls", "--json" }, "无法读取 Rex 会话").sessions
	for _, session in ipairs(requireValue(listed, "Rex 会话列表无效")) do
		if session.label:lower() == sessionLabel:lower() then
			requireValue(session.session_id == state.session, "存在同名 Rex 会话，已跳过")
		end
		if session.session_id == state.session then
			requireValue(session.label == sessionLabel, "专用 Rex 会话已改名，已跳过")
			ctx.state = state
		end
	end
	if ctx.state then return end
	-- Creating a session through the server API does not select it in any Rex app.
	local created = onMac(ctx, { "api", "call", "session.create", hs.json.encode({ label = sessionLabel }) },
		"无法创建 Rex 专用会话")
	ctx.state = { host = ctx.hostId, session = requireValue(rexId(created.session_id, "session"),
		"Rex 会话创建回执无效"), panes = {} }
	hs.settings.set(settingsKey, ctx.state)
end

local function nasCommand(ctx)
	local matches = 0
	for _, entry in ipairs(ctx.hosts) do
		if entry.host and entry.host.label == nasLabel then matches = matches + 1 end
	end
	requireValue(matches == 1, "Remote host Rex label missing or duplicated")
	local checked = run(ctx, { "hosts", "check", nasLabel, "--json" }, "Remote host Rex check failed").hosts
	local host = checked and #checked == 1 and checked[1]
	local endpoint = requireValue(host and host.label == nasLabel and host.status == "reachable"
		and not host.detail and type(host.endpoint) == "string" and host.endpoint, "Remote host Rex route unavailable or changed")
	local user, name, port = endpoint:match("^ssh://([%w_][%w_.%-]*)@([%w][%w.%-]*):(%d+)/[^%c]+$")
	requireValue(user and tonumber(port) >= 1 and tonumber(port) <= 65535, "Remote host did not provide a verifiable SSH route")
	local remote = run(ctx, { "whoami", "--json" }, "Remote host Rex identity failed", endpoint)
	requireValue(remote.endpoint == endpoint and remote.account == user and type(remote.host_id) == "string"
		and remote.host_id ~= ctx.hostId, "Remote host Rex identity mismatch")
	-- The SSH route comes from Rex. Pass connection fields as argv and use a fixed remote command.
	return {
		"/usr/bin/ssh", "-tt", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes",
		"-o", "ConnectTimeout=5", "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=2",
		"-o", "ControlPath=none", "-o", "ClearAllForwardings=yes", "-o", "ForwardAgent=no",
		"-o", "PermitLocalCommand=no", "-p", port, "-l", user, "--", name,
		[[printf 'Rex quota on %s PID %s\n' "$(hostname -s)" "$$"; export AGY_CLI_DISABLE_AUTO_UPDATE=true; exec agy --mode default]],
	}, { endpoint = endpoint, host = remote.host_id }
end

local function blockCall(ctx, pane, method, payload)
	local args = { "block", "call", "-s", ctx.state.session, "-b", pane, method }
	if payload then table.insert(args, hs.json.encode(payload)) end
	return onMac(ctx, args, "Rex 专用窗格读取失败")
end

local function ownedPane(ctx, source)
	local session = ctx.state.session
	local saved = ctx.state.panes[source.id]
	local view = onMac(ctx, { "session", "inspect", session, "--json" }, "Rex 专用会话不可用")
	requireValue(view.session_id == session and view.label == sessionLabel, "Rex 专用会话身份不符")
	local window
	for _, item in ipairs(view.windows or {}) do
		if item.label:lower() == source.window:lower() then
			requireValue(saved and item.window_id == saved.window and not window, "专用标签同名或归属不明")
			window = item
		elseif saved and item.window_id == saved.window then
			error("专用标签已改名，已跳过", 0)
		end
	end
	if saved then
		local blocks = onMac(ctx, { "block", "ls", "-s", session, "--json" }, "无法核对专用窗格归属").blocks
		local owned
		for _, block in ipairs(requireValue(blocks, "Rex 窗格列表无效")) do
			if window and block.window_id == window.window_id then
				requireValue(block.block_id == saved.block and block.host_id == ctx.hostId, "专用标签包含非专用窗格")
			end
			if block.block_id == saved.block then owned = block end
		end
		if window or owned then
			requireValue(window and owned and owned.window_id == window.window_id and rexId(saved.block, "block"),
				"专用窗格已移动，已跳过")
			return saved.block
		end
	end
end

local function token()
	-- A full host identifier can wrap the completion marker at 132 columns.
	return hs.hash.SHA256(hs.host.globallyUniqueString()):sub(1, 24)
end

local function save(ctx)
	hs.settings.set(settingsKey, ctx.state)
end

local function ensurePane(ctx, source, result)
	local existing = ownedPane(ctx, source)
	result.pane = existing or false
	if existing then
		local saved = ctx.state.panes[source.id]
		requireValue(saved.shell, "旧版专用窗格待迁移，已跳过输入")
		return saved
	end
	local session = ctx.state.session
	local home = requireValue(os.getenv("HOME"), "本机 HOME 不可用")
	local executable = home .. "/.local/bin/" .. source.program
	local script = hs.configdir .. "/quota_shell.sh"
	requireValue(hs.fs.attributes(script, "mode") == "file", "Rex 额度专用 shell 脚本不可用")
	local shell = token()
	local argv = { "window", "new", "-s", session, source.window, "-c", home, "--focus=false", "--shell=none",
		"--json", "--", "/bin/bash", "-p", script, shell }
	local command, route = { executable }, nil
	if source.id == "nas" then
		command, route = nasCommand(ctx)
	else
		requireValue(hs.fs.attributes(executable, "mode") == "file", "本机 CLI 不存在")
		if source.id == "agy" then
			command = { "/usr/bin/env", "AGY_CLI_DISABLE_AUTO_UPDATE=true", executable, "--mode", "default" }
		end
	end
	for _, arg in ipairs(command) do table.insert(argv, arg) end
	local response = onMac(ctx, argv, "Rex 专用标签创建失败")
	local block = requireValue(response.block_ids and #response.block_ids == 1
		and rexId(response.block_ids[1], "block"), "Rex 窗格创建回执无效")
	local saved = { block = block, window = requireValue(rexId(response.window_id, "window"),
		"Rex 标签创建回执无效"), shell = shell, route = route }
	ctx.state.panes[source.id] = saved
	save(ctx)
	result.pane = block
	return saved, true
end

local function process(ctx, pane)
	local details = blockCall(ctx, pane, "process")
	requireValue(type(details.last_exit) ~= "table", "Rex 专用 shell 已退出")
	local shell, front = details.child, details.foreground
	local pid = type(shell) == "table" and shell.name == "bash" and type(shell.pid) == "number" and shell.pid
	return pid, type(front) == "table" and front or {}
end

local function paneSize(ctx, pane)
	local size = blockCall(ctx, pane, "size")
	requireValue(type(size.rows) == "number" and type(size.columns) == "number" and size.columns > 0,
		"Rex 专用窗格尺寸无效")
	return size
end

local function readScreen(ctx, pane)
	local size = paneSize(ctx, pane)
	local rows = size.rows
	requireValue(rows >= 12 and rows <= 300, "终端尺寸不适合读取额度")
	local result = blockCall(ctx, pane, "format", { format = "text", trim = true, max_bytes = 16384 })
	local content = requireValue(type(result.content) == "string" and utf8.len(result.content)
		and result.content, "Rex 终端快照无效")
	local truncated = false
	if result.id then
		local offset = #content
		local total = result.total
		requireValue(type(result.id) == "number" and result.id > 0 and result.id % 1 == 0
			and type(total) == "number" and total > offset and total % 1 == 0 and result.eof ~= true,
			"Rex 终端快照无效")
		-- Continue from the returned prefix, which ends on a UTF-8 boundary.
		-- Rex applies max_bytes to JSON encoding, so offsets must use decoded bytes.
		while offset < total do
			local page = blockCall(ctx, pane, "blob_read", { id = result.id, offset = offset, max_bytes = 983040 })
			local part = requireValue(page.id == result.id and page.total == total and type(page.data) == "string"
				and #page.data > 0 and utf8.len(page.data) and page.data, "Rex 终端快照不完整")
			offset = offset + #part
			requireValue(offset <= total and page.eof == (offset == total), "Rex 终端快照分段边界无效")
			content = content .. part
			if #content > 65536 then
				content = content:sub(-65536)
				truncated = true
			end
		end
	elseif result.total ~= nil then
		requireValue(result.total == #content and result.eof ~= false, "Rex 终端快照不完整")
	end
	local current = paneSize(ctx, pane)
	requireValue(current.rows == rows and current.columns == size.columns, "专用窗格尺寸变化，无法确认终端快照")
	-- A retained suffix can start within a line (or a UTF-8 codepoint).
	if truncated then
		local newline = requireValue(content:find("\n", 1, true), "Rex 终端快照缺少可见行")
		content = content:sub(newline + 1)
	end
	local lines = {}
	for line in (content:gsub("\n$", "") .. "\n"):gmatch("(.-)\n") do
		lines[#lines + 1] = line:match("^%s*(.-)%s*$")
	end
	requireValue(not truncated or #lines >= rows, "Rex 终端快照缺少可见行")
	local visible = {}
	for i = math.max(1, #lines - rows + 1), #lines do visible[#visible + 1] = lines[i] end
	return visible, size.columns, not truncated and #lines <= rows
end

local function shellStatus(ctx, pane, shell, generation)
	local lines = readScreen(ctx, pane)
	for i = #lines, 1, -1 do
		if lines[i] ~= "" then
			local observedShell, observedGeneration, status =
				lines[i]:match("^Rex quota shell ([%w%-]+) ([%w%-]+) (%d+)$")
			if observedShell == shell and observedGeneration == generation then return tonumber(status) end
			return
		end
	end
end

local function foreground(ctx, source, saved)
	local round = saved.round
	local shellPid, front = process(ctx, saved.block)
	if shellPid ~= round.shellPid or front.pid ~= round.pid or front.name ~= source.program then
		ctx.result.identityUncertain, ctx.result.account = true, nil
		error("CLI 进程已变化，已停止输入", 0)
	end
end

local function write(ctx, source, saved, command, input, expected, nextPhase)
	local pane, round = saved.block, saved.round
	requireValue(ownedPane(ctx, source) == pane, "专用窗格归属已变化，已停止输入")
	if command == "send" then
		local shellPid, front = process(ctx, pane)
		requireValue(shellPid == round.shellPid and front.pid == shellPid and front.name == "bash",
			"专用 shell 不再空闲，已停止输入")
		requireValue(shellStatus(ctx, pane, saved.shell, saved.completed or "idle"), "专用 shell 等待状态已变化")
	else
		foreground(ctx, source, saved)
		requireValue(expected(readScreen(ctx, pane)), "CLI 输入状态已变化，已停止输入")
	end
	-- Persist intent first. A timed out or interrupted Rex write may still arrive.
	-- Do not issue another input in this pane when delivery is uncertain.
	round.writing = true
	if command == "send" then ctx.result.started = true end
	save(ctx)
	local args = { command, "-s", ctx.state.session, "-b", pane }
	for _, value in ipairs(input) do args[#args + 1] = value end
	onMac(ctx, args, "Rex 输入未确认，专用窗格已暂停", true)
	round.writing = nil
	round.phase = nextPhase or round.phase
	if command == "send" then round.launched = true end
	save(ctx)
end

local function returned(ctx, source, saved)
	local round = saved.round
	local shellPid, front = process(ctx, saved.block)
	requireValue(shellPid == round.shellPid, "Rex 专用 shell 进程已变化")
	if front.pid == shellPid and front.name == "bash" then
		local code = shellStatus(ctx, saved.block, saved.shell, round.token)
		if code then
			if round.phase == "exit_sent" then
				requireValue(ownedPane(ctx, source) == saved.block, "专用窗格归属已变化，已跳过退出")
				local child, current = process(ctx, saved.block)
				requireValue(child == round.shellPid and current.pid == child and current.name == "bash",
					"Rex 专用 shell 进程已变化")
			end
			saved.completed, saved.round = round.token, nil
			save(ctx)
			return code
		end
	elseif round.pid and front.pid ~= round.pid then
		if round.phase == "exit_sent" then return nil, true end
		ctx.result.identityUncertain, ctx.result.account = true, nil
		error("CLI 进程已变化，已跳过退出", 0)
	end
end

local function waitForExit(ctx, source, saved)
	local uncertain
	local ok, value = pcall(function()
		while true do
			local code, changed = returned(ctx, source, saved)
			if code then return code end
			uncertain = uncertain or changed
			-- The exit was acknowledged. Only observe until the cleanup deadline.
			pause(ctx, 0.25, "CLI 未确认退出到专用 shell，将保留现场")
		end
	end)
	if ok then return value end
	if uncertain then ctx.result.identityUncertain, ctx.result.account = true, nil end
	error(value, 0)
end

local function phase(ctx, saved, name)
	saved.round.phase = name
	save(ctx)
end

local function choose(ctx, source, saved, command, slash, nextPhase)
	local pane = saved.block
	local draft = { "[Slash]" }
	for letter in slash:gmatch(".") do draft[#draft + 1] = letter end
	phase(ctx, saved, command)
	write(ctx, source, saved, "send-key", draft, function(lines) return screen.ready(source.slash, lines) end)
	for _ = 1, 6 do
		pause(ctx, 0.25)
		foreground(ctx, source, saved)
		local lines = readScreen(ctx, pane)
		if screen.selected(command, lines) then
			write(ctx, source, saved, "send-key", { "enter" }, function(current)
				return screen.selected(command, current)
			end, nextPhase)
			return
		end
		local blocker = screen.blocker(lines)
		requireValue(not blocker, blocker)
	end
	error("CLI 未确认内置命令 /" .. slash, 0)
end

local function cleanup(ctx, source, saved)
	ctx.deadline = monotonic() + cleanupTimeout
	local round = saved.round
	requireValue(not round.writing, "Rex 输入回执不明，专用窗格已暂停")
	requireValue(ownedPane(ctx, source) == saved.block, "专用窗格归属已变化，已跳过退出")
	if round.phase == "exit_sent" then return waitForExit(ctx, source, saved) end
	local code = returned(ctx, source, saved)
	if code then return code end
	requireValue(round.pid, "CLI 启动或退出状态未确认，专用窗格已暂停")
	local exitCommand = source.slash == "usage" and "agy_exit" or "codex_exit"
	local pane = saved.block
	for _ = 1, 8 do
		foreground(ctx, source, saved)
		local lines = readScreen(ctx, pane)
		if screen.ready(source.slash, lines) then
			choose(ctx, source, saved, exitCommand, "exit", "exit_sent")
			return waitForExit(ctx, source, saved)
		end
		local blocker = screen.blocker(lines)
		requireValue(not blocker, blocker)
		if round.phase == "panel" and screen.usagePanel(lines) then
			write(ctx, source, saved, "send-key", { "esc" }, screen.usagePanel, "query_sent")
		elseif source.slash == "status" and round.phase == "query_sent" and screen.statusPanel(lines) then
			write(ctx, source, saved, "send-key", { "esc" }, screen.statusPanel, "ready")
		elseif (round.phase == source.slash or round.phase == exitCommand) and screen.draft(round.phase, lines) then
			local slash = round.phase == source.slash and source.slash or "exit"
			local keys = {}
			for _ = 1, #slash + 1 do keys[#keys + 1] = "backspace" end
			write(ctx, source, saved, "send-key", keys, function(current)
				return screen.draft(round.phase, current)
			end, "ready")
		end
		pause(ctx, 0.25)
		code = returned(ctx, source, saved)
		if code then return code end
	end
	error("CLI 未确认退出到专用 shell，将保留现场", 0)
end

local function widen(ctx, pane)
	local size = paneSize(ctx, pane)
	-- A connected owner controls geometry. Background input can use its viewport.
	if type(size.owner) ~= "string" and (size.rows < 44 or size.columns < 132) then
		blockCall(ctx, pane, "resize", { rows = 44, columns = 132 })
		pause(ctx, 0.25)
	end
end

local function launch(ctx, source, saved, created)
	local pane = saved.block
	if source.id == "nas" and not created then
		local _, route = nasCommand(ctx)
		requireValue(saved.route and saved.route.endpoint == route.endpoint and saved.route.host == route.host,
			"Remote host Rex route changed; dedicated pane needs review")
	end
	widen(ctx, pane)
	local shellPid
	for _ = 1, 8 do
		local child, front = process(ctx, pane)
		if child and front.pid == child and front.name == "bash"
			and shellStatus(ctx, pane, saved.shell, saved.completed or "idle") then
			shellPid = child
			break
		end
		pause(ctx, 0.25)
	end
	requireValue(shellPid, "Rex 额度专用 shell 尚未就绪")
	local generation = token()
	saved.round = { token = generation, shellPid = shellPid, phase = "starting" }
	local round = saved.round
	local expires = os.time() + commandTimeout
	write(ctx, source, saved, "send", { ("%s %s %d\n"):format(saved.shell, generation, expires) })
	local readyAt
	local deadline = ctx.deadline - 8
	repeat
		local child, front = process(ctx, pane)
		requireValue(child == shellPid, "Rex 专用 shell 进程已变化")
		if front.name == source.program and type(front.pid) == "number" and front.pid ~= shellPid then
			if not round.pid then
					round.pid = front.pid
					save(ctx)
				end
			foreground(ctx, source, saved)
			local lines, columns, complete = readScreen(ctx, pane)
			local blocker = screen.blocker(lines)
			requireValue(not blocker, blocker)
			if screen.ready(source.slash, lines) then
				if source.slash == "status" then return lines end
				readyAt = readyAt or monotonic()
				local account, ambiguous
				if complete and columns >= 132 then account, ambiguous = screen.agyStartupAccount(lines) end
				if account or ambiguous or monotonic() >= math.min(deadline, readyAt + 2) then
					foreground(ctx, source, saved)
					ctx.result.account = account
					return lines
				end
			end
		elseif returned(ctx, source, saved) then
			error("CLI 启动失败，已返回专用 shell", 0)
		elseif round.pid then
			foreground(ctx, source, saved)
		end
		pause(ctx, 0.5)
	until monotonic() > deadline
	error("CLI 尚未进入空闲输入框", 0)
end

local function query(ctx, source, saved, before)
	choose(ctx, source, saved, source.slash, source.slash, source.slash == "usage" and "panel" or "query_sent")
	for _ = 1, 16 do
		pause(ctx, 0.5)
		foreground(ctx, source, saved)
		local lines = readScreen(ctx, saved.block)
		local blocker = screen.blocker(lines)
		requireValue(not blocker, blocker)
		local windows
		if source.slash == "usage" then
			windows = screen.parse("usage", lines)
		else
			windows = screen.freshStatus(before, lines)
		end
		if windows then
			foreground(ctx, source, saved)
			return windows
		end
	end
	error("未取得可确认的新额度数据", 0)
end

local function readSource(ctx, source, result)
	local saved, created = ensurePane(ctx, source, result)
	if saved.round then
		cleanup(ctx, source, saved)
		ctx.deadline = monotonic() + phaseTimeout
	end
	local success, value = pcall(function()
		local before = launch(ctx, source, saved, created)
		return query(ctx, source, saved, before)
	end)
	if saved.round and not saved.round.launched and not saved.round.writing then saved.round = nil end
	if saved.round then
		local cleaned, code = pcall(cleanup, ctx, source, saved)
		if not cleaned then
			error(success and code or (value .. "；" .. code), 0)
		end
		if code ~= 0 and success then error("CLI 退出状态异常，已返回专用 shell", 0) end
	end
	if not success then error(value, 0) end
	return value
end

function M.refresh(onSource, done)
	if active then return false end
	local ctx = { done = done, deadline = monotonic() + phaseTimeout }
	active = ctx
	ctx.co = coroutine.create(function()
		local ok, err = pcall(function()
			local app = hs.application.pathForBundleID("com.superlogical.rex")
			ctx.binary = requireValue(app and hs.fs.attributes(app .. rexHelper, "mode") == "file"
				and app .. rexHelper, "本机 Rex CLI 不可用")
			readSession(ctx)
		end)
		if not ok then return finish(ctx, err) end
		for _, source in ipairs(M.sources) do
			ctx.deadline = monotonic() + phaseTimeout
			local result = {}
			ctx.result = result
			local success, value = pcall(function()
				return readSource(ctx, source, result)
			end)
			if success then result.windows, result.checkedAt = value, os.time()
			else result.error = value end
			onSource(source, result)
		end
		finish(ctx)
	end)
	resume(ctx)
	return true
end

return M

-- Run from the L2-hammerspoon directory: lua tests/test_quota_menubar.lua
package.path = "hammerspoon/?.lua;" .. package.path
local tui = require("quota_tui")

local idle = { "────", ">", "────", "? for shortcuts   Gemini" }
local usage = { "> /usage", "> /usage  View model quota usage", "↑/↓ Navigate · enter Select · tab Complete" }
local agyExit = { "> /exit", "> /exit                   Exit the CLI", usage[3] }
local codexExit = { "› /exit    exit Codex", "", "› /exit" }
local status = { "› /status    show current session configuration and token usage", "", "› /status" }
local codexFooter = "gpt-5 · quota-fixture"
local panel = {
	"└ Models & Quota", "GEMINI MODELS", "Weekly Limit Remaining", "[████░] 82%", "Refreshes in 3d 1h",
	"Five Hour Limit Remaining", "[█░░░] 18%", "CLAUDE AND GPT MODELS", "Weekly Limit Remaining", "[████] 100%",
	"Five Hour Limit Remaining", "[████] 100%", "↑/↓ Scroll · esc Close",
}
local codex = {
	"Model:   test", "Account: SAMPLE-PRIVATE-ID", "5h limit: [██░░] 45% left (resets 17:00)",
	"Weekly limit: 0% left (resets 6:30 PM on 6 Dec)",
}
local statusPanel = {
	">_ Session status                           v0.174.0", "",
	"Overview   Configuration   Session", "", "Model:               test",
	"5h limit:        [██░░] 61% left (resets 17:00)",
	"Weekly limit:    [█░░░] 51% left (resets 15:38 on 10 Dec)", "",
	"←/→ tabs · ↑/↓/j/k select · c copy all · u usage settings · esc close",
}
local partialStatusPanel = { table.unpack(statusPanel, 1, 5) }
partialStatusPanel[#partialStatusPanel + 1] = statusPanel[#statusPanel]
assert(tui.ready("usage", idle))
assert(tui.ready("status", { "› Ask Codex to do anything" }))
assert(not tui.ready("usage", { "Accessing workspace:", table.unpack(idle) }))
assert(not tui.ready("status", { "Hooks need review", "› Ask Codex to do anything" }))
assert(not tui.ready("usage", { "────", "> typed text", "────", "? for shortcuts  Gemini" }))
assert(not tui.ready("status", { "Working · esc to interrupt", "› Ask Codex to do anything" }))
assert(tui.selected("usage", usage) and tui.selected("status", status))
assert(tui.selected("agy_exit", agyExit) and tui.selected("codex_exit", codexExit))
assert(not tui.selected("agy_exit", { agyExit[1], "> /exit Wrong command", agyExit[3] }))
assert(not tui.selected("usage", { usage[1], usage[3] }))
assert(not tui.selected("status", { "/statusline  customize TUI", "", status[3] }))
assert(not tui.selected("status", { (status[1]:gsub("^› ", "")), "", status[3] }))
assert(not tui.selected("status", { status[1], "", "", status[3], "", codexFooter }),
	"An old chooser row must not authorize submitting the current draft")
for command, draft in pairs({ status = status[3], codex_exit = codexExit[3] }) do
	assert(tui.draft(command, { draft, "", codexFooter }), "An exact composer draft may be above the footer")
	assert(not tui.selected(command, { draft, "", codexFooter }), "A draft is never enough to submit")
	assert(not tui.draft(command, { draft, "History", "› another input", "", codexFooter }))
	assert(not tui.draft(command, { draft, "Arbitrary output", "", codexFooter }))
	assert(not tui.draft(command, { "echo " .. draft, "", codexFooter }))
	assert(not tui.draft(command, { draft .. " extra", "", codexFooter }))
	assert(not tui.draft(command, { draft, "", codexFooter, "Working · esc to interrupt" }))
end
local windows = assert(tui.parse("usage", panel))
assert(#windows == 4 and windows[1].remaining == 82 and windows[2].remaining == 18)
assert(windows[1].reset == "3d 1h 后重置")
assert(tui.parse("usage", { table.unpack(panel, 1, #panel - 1) }) == nil)
local function address(handle, domain)
	return handle .. "@" .. (domain or "gmail.com")
end
local function banner(row)
	return { "▄▀▀▄        Antigravity CLI 1.5.21", "▀▀▀▀▀▀       " .. row, "▀▀▀▀▀▀▀▀      ~" }
end
local a1 = banner(address("alpha"))
local b1 = banner(address("beta") .. " · Google AI Pro")
local modeDiagnostic = 'Warning: Invalid value for "example" (values: a, b, c)'
assert(tui.agyStartupAccount({ "", table.unpack(a1) }) == "A1")
assert(tui.agyStartupAccount({ "", "Rex quota on fixture", "", table.unpack(b1) }) == "B1")
assert(tui.agyStartupAccount(banner(address("gamma"))) == "G1")
assert(tui.agyStartupAccount({ "Rex quota on fixture", modeDiagnostic, "", table.unpack(a1) }) == "A1")
assert(tui.agyStartupAccount({ modeDiagnostic, "", "Prior interaction", "", table.unpack(a1) }) == nil)
assert(tui.agyStartupAccount({ "Unrelated output", table.unpack(a1) }) == nil)
assert(tui.agyStartupAccount({ address("alpha"), table.unpack(idle) }) == nil)
assert(tui.agyStartupAccount({ a1[1], address("alpha"), a1[3] }) == nil)
assert(tui.agyStartupAccount({ a1[1], a1[2] }) == nil)
for _, row in ipairs({
	address("unknown"), address("alpha+extra"), address("alpha", "other.test"),
	address("beta", "gmail.co"), address("alpha") .. "…", address("alpha") .. " (Google AI",
}) do
	assert(tui.agyStartupAccount(banner(row)) == nil)
end
local multiple = { table.unpack(a1) }
table.move(b1, 1, #b1, #multiple + 1, multiple)
local ambiguous, duplicated = tui.agyStartupAccount(multiple)
assert(ambiguous == nil and duplicated)
local oldPanel = { table.unpack(panel) }
table.move(panel, 1, #panel, #oldPanel + 1, oldPanel)
assert(tui.parse("usage", oldPanel)[1].remaining == 82, "Only read the active quota panel")
assert(tui.parse("status", { table.unpack(codex) })[2].remaining == 0)
assert(tui.parse("status", codex)[2].reset == "重置 6:30 PM on 6 Dec")
assert(tui.parse("status", { codex[1], codex[3], "Limits: limits may be stale" }) == nil)
assert(tui.parse("status", { codex[1], "Weekly limit: 120% left" }) == nil)
local composer = "› Ask Codex to do anything"
assert(tui.statusPanel(statusPanel) and not tui.ready("status", statusPanel))
assert(not tui.freshStatus(statusPanel, statusPanel), "A modal already open before /status is not a fresh result")
local modalWindows = assert(tui.freshStatus({ composer }, statusPanel))
assert(#modalWindows == 2 and modalWindows[1].kind == "session" and modalWindows[1].remaining == 61)
assert(modalWindows[1].reset == "重置 17:00")
assert(modalWindows[2].kind == "weekly" and modalWindows[2].remaining == 51)
assert(modalWindows[2].reset == "重置 15:38 on 10 Dec")
local weeklyOnlyPanel = { table.unpack(statusPanel) }
table.remove(weeklyOnlyPanel, 6)
assert(tui.freshStatus({ composer }, weeklyOnlyPanel)[1].kind == "weekly")
local oldInlineWithPartialPanel = { table.unpack(codex) }
table.move(partialStatusPanel, 1, #partialStatusPanel, #oldInlineWithPartialPanel + 1, oldInlineWithPartialPanel)
assert(tui.statusPanel(oldInlineWithPartialPanel) and not tui.freshStatus({ composer }, oldInlineWithPartialPanel))
assert(not tui.statusPanel({ statusPanel[1], statusPanel[3], "unfamiliar footer · esc close" }))
assert(not tui.freshStatus({ composer }, { table.unpack(statusPanel, 1, #statusPanel - 1) }))
local function statusFrame(history)
	local result = { table.unpack(history) }
	result[#result + 1] = composer
	return result
end
local previous = statusFrame({ "Older line", table.unpack(codex) })
local stale = { table.unpack(previous, 1, #previous - 1) }
stale[#stale + 1] = "Unrelated new output"
assert(not tui.freshStatus(previous, statusFrame(stale)))
local repeating = { table.unpack(previous, 1, #previous - 1) }
table.move(codex, 1, #codex, #repeating + 1, repeating)
assert(tui.freshStatus(previous, statusFrame(repeating))[1].remaining == 45)
local cut = { codex[#codex], table.unpack(codex) }
local equalBytes = statusFrame({ ("x"):rep(#codex[#codex]), table.unpack(codex) })
local rolled = statusFrame(cut)
assert(#table.concat(equalBytes, "\n") == #table.concat(rolled, "\n") and tui.freshStatus(equalBytes, rolled))
assert(tui.freshStatus(statusFrame({ ("x"):rep(100), "Removed", table.unpack(codex) }), rolled))
assert(not tui.freshStatus(previous, previous), "An identical viewport is not proof of a new card")
assert(not tui.freshStatus(previous, statusFrame(codex)), "Moving the viewport must not refresh the old card")
assert(tui.freshStatus(statusFrame({ "Welcome" }), statusFrame(codex)), "A first status card may replace the welcome screen")

local rex = require("quota_rex")
local endpoint = "unix:///tmp/mock-rex.sock"
local remote = "ssh://fixture" .. "@" .. "remote.example.test:22/tmp/mock-rex.sock"
local host = "Remote Host"
local windowsById, blocks, invocations, queue, keys = {}, {}, {}, {}, {}
local state, creates, serial, mode = nil, 0, 0, "initial"
local encoded, blobOffsets = {}, {}
local useCodex = true
local pidSerial, tokenSerial = 100, 0
local accounts, weekly = {}, {}
local resizes = 0
local timerClock = 0

local function findArg(args, flag)
	for i, value in ipairs(args) do
		if value == flag then return args[i + 1] end
	end
end

local function assertRoute(args, expected)
	assert(findArg(args, "--server") == expected)
end

local function reply(args)
	invocations[#invocations + 1] = args
	local selected = findArg(args, "--server")
	local first = selected and 17 or 15
	local command, sub = args[first], args[first + 1]
	if command == "hosts" and sub == "check" then
		assertRoute(args, nil)
		assert(args[first + 2] == host)
		return 0, { hosts = { { label = host, status = mode == "offline" and "offline" or "reachable", endpoint = remote } } }
	elseif command == "hosts" then
		assertRoute(args, nil)
		return 0, { home = { this_machine = true, reached = true, endpoint = endpoint }, hosts = { { host = { label = host } } } }
	elseif command == "whoami" and selected == remote then
		return 0, { endpoint = remote, account = "fixture", host_id = "nas" }
	elseif command == "whoami" then
		assertRoute(args, endpoint)
		return 0, { endpoint = endpoint, host_id = "mac" }
	end
	assertRoute(args, endpoint)
	if command == "ls" then
		local sessions = state and { { label = "AI Quota", session_id = "session:aa" } } or {}
		if mode == "duplicate" then sessions[#sessions + 1] = { label = "AI Quota", session_id = "session:ff" } end
		return 0, { sessions = sessions }
	elseif command == "api" then
		assert(sub == "call" and args[first + 2] == "session.create")
		creates = creates + 1
		return 0, { session_id = "session:aa" }
	end
	if command ~= "session" then assert(findArg(args, "-s") == "session:aa") end
	if command == "session" then
		local list = {}
		for _, window in pairs(windowsById) do list[#list + 1] = window end
		return 0, { label = "AI Quota", session_id = "session:aa", windows = list }
	elseif command == "window" then
		assert(sub == "new" and findArg(args, "--focus=false"))
		serial = serial + 1
		local window, block = "window:" .. serial, "block:" .. serial
		local label = args[first + 4]
		assert(findArg(args, "--") == "/bin/bash")
		assert(args[first + 12] == "-p" and args[first + 13] == "/fixture/quota_shell.sh")
		local token, executable = args[first + 14], args[first + 15]
		local program = executable:match("[^/]+$")
		if program == "env" then
			assert(findArg(args, executable) == "AGY_CLI_DISABLE_AUTO_UPDATE=true")
			assert(args[#args - 2]:match("/agy$") and args[#args - 1] == "--mode" and args[#args] == "default")
			assert(args[#args - 4] == executable)
			program = "agy"
		elseif program == "ssh" then
			assert(label == "Remote Host AGY" and findArg(args, "-l") == "fixture")
			assert(table.concat(args, " "):find("StrictHostKeyChecking=yes", 1, true))
			assert(args[#args] == [[printf 'Rex quota on %s PID %s\n' "$(hostname -s)" "$$"; export AGY_CLI_DISABLE_AUTO_UPDATE=true; exec agy --mode default]])
		end
		for _, forbidden in ipairs({"/status", "/usage", "--settings", "statusLine", "--help"}) do
			assert(not table.concat(args, " "):find(forbidden, 1, true))
		end
		windowsById[window] = { label = label, window_id = window }
		blocks[block] = { block_id = block, window_id = window, host_id = "mac", program = program,
			token = token, generation = "idle", shellPid = 10 + serial,
			columns = (mode == "width" or mode == "still_narrow") and 80 or 132 }
		return 0, { window_id = window, block_ids = { block } }
	elseif command == "block" and sub == "ls" then
		local list = {}
		for _, block in pairs(blocks) do list[#list + 1] = block end
		return 0, { blocks = list }
	end
	local block = assert(blocks[findArg(args, "-b")])
	if command == "send" then
		assert(not block.active, "Never send a launch to a CLI")
		local token, generation, expires = args[first + 5]:match("^([%w%-]+) ([%w%-]+) (%d+)\n$")
		assert(token == block.token and generation ~= block.generation)
		assert(tonumber(expires) >= os.time() and tonumber(expires) <= os.time() + 10)
		pidSerial = pidSerial + 1
		block.active, block.pid, block.generation = true, pidSerial, generation
		block.history, block.screen, block.used, block.exitAt = nil, nil, nil, nil
		block.readyAt = mode == "nas_cold_start" and block.program == "ssh" and timerClock + 12 or nil
		block.bannerAt = mode == "late_banner" and block.program ~= "codex" and timerClock + 1.5 or nil
		block.pidAt = mode == "late_pid" and timerClock + 1.5 or nil
		keys[#keys + 1] = block.program .. ":launch"
		return 0
	elseif command == "send-key" then
		assert(block.active, "Never send keys to the shell")
		assert(not block.readyAt or timerClock >= block.readyAt, "Do not send input while NAS starts")
		assert(not block.bannerAt or timerClock >= block.bannerAt, "Wait for the delayed banner before input")
		local key = args[first + 5]
		if key == "[Slash]" then
			assert(block.screen ~= "status_panel", "Close the Codex modal before sending a slash command")
			key = "/" .. table.concat(args, "", first + 6)
			block.screen = key == "/exit" and "quit" or "selected"
			block.polls = 0
			if key ~= "/exit" then block.used = true end
		end
		keys[#keys + 1] = block.program .. ":" .. key
		if key == "enter" then
			assert(block.screen == "selected" or block.screen == "quit")
			if block.screen == "quit" then
				assert(mode ~= "codex_exit_draft" or block.program ~= "codex", "Do not submit an unconfirmed exit")
				if (mode == "exit_transition" or mode == "exit_foreign" or mode == "exit_moved"
					or mode == "exit_error" or mode == "exit_no_marker") and block.program == "agy" then
					block.screen = "exit_pending"
					if mode ~= "exit_foreign" then block.exitAt = timerClock + 1 end
				elseif mode == "exit_timeout" and block.program == "agy" then
					block.screen = "exit_pending"
				elseif mode == "slow_exit" and block.program == "ssh" then
					block.screen, block.exitAt = "exit_pending", timerClock + 12
				else
					block.active = false
				end
				return 0
			end
			assert(mode ~= "codex_status_draft" or block.program ~= "codex", "Do not submit an unconfirmed status")
			block.screen = "result"
			if block.program == "codex" then
				if mode == "codex_modal" or mode == "codex_modal_partial" or mode == "codex_modal_unrecognized" then
					block.screen = "status_panel"
					return 0
				end
				local history = block.history or { "OpenAI Codex fixture" }
				if mode == "codex_old" then
					history[#history + 1] = "Unrelated asynchronous output"
				else
					table.move(codex, 1, #codex, #history + 1, history)
				end
				block.history = history
			end
		end
		if key == "backspace" and block.program == "codex" then
			local slash = block.screen == "quit" and "/exit" or "/status"
			assert(#args - (first + 4) == #slash)
			for i = first + 5, #args do assert(args[i] == "backspace") end
		end
		if key == "esc" and block.program == "codex" then
			assert(block.screen == "status_panel", "Escape is only sent to a recognized Codex modal")
		end
		if key == "esc" or key == "backspace" then block.screen = nil end
		return 0
	end
	assert(command == "block" and sub == "call")
	local method = args[first + 6]
	if method == "process" then
		if block.exitAt and timerClock >= block.exitAt then
			block.active, block.exitAt = false, nil
			if mode == "exit_moved" and block.program == "agy" then block.window_id = "window:feed" end
		end
		if block.program == "agy" and block.screen == "exit_pending" and block.active
			and (mode == "exit_transition" or mode == "exit_moved" or mode == "exit_foreign") then
			-- The runtime proved an unmatched observation, not a particular intermediate PID.
			return 0, { child = { pid = block.shellPid, name = "bash" }, foreground = {} }
		end
		local active = block.active and (not block.pidAt or timerClock >= block.pidAt)
		local pid = block.pid
		if mode == "changes_during_query" and block.program == "agy" and block.screen == "result" then
			block.pid = block.pid + 1000
			pid = block.pid
		end
		return 0, { child = { pid = block.shellPid, name = "bash" },
			foreground = { pid = active and pid or block.shellPid, name = active and block.program or "bash" } }
	elseif method == "size" then
		local shown = mode == "visible" or mode == "desired_only" or mode == "visible_mid" and block.program == "agy"
			and block.screen == "result" or mode == "resize_mid" and block.program == "agy"
		local columns = mode == "resize_mid" and block.resized and 140 or block.columns
		return 0, { rows = 44, columns = columns, desired = shown and { { client_id = "client:123" } } or {},
			owner = shown and mode ~= "desired_only" and "client:123" or nil }
	elseif method == "resize" then
		local size = assert(encoded[args[first + 7]])
		assert(size.columns == 132 and size.rows == 44)
		if mode ~= "still_narrow" then block.columns = size.columns end
		resizes = resizes + 1
		return 0, {}
	elseif method == "format" then
		local lines
		if not block.active then
			local statusCode = mode == "exit_error" and block.program == "agy" and 1 or 0
			lines = { ("Rex quota shell %s %s %d"):format(block.token, block.generation, statusCode) }
			if mode == "exit_no_marker" and block.program == "agy" and block.screen == "exit_pending" then
				lines = { "Shell has not printed a completion marker" }
			end
		elseif block.screen == "quit" then
			if block.program == "codex" then
				lines = mode == "codex_exit_draft" and { codexExit[3], "", codexFooter } or codexExit
			else
				lines = agyExit
			end
		elseif block.screen == "exit_pending" then
			lines = { "Shutting down…" }
		elseif block.readyAt and timerClock < block.readyAt then
			lines = { "Rex quota on fixture" }
		elseif block.program == "codex" then
			if block.screen == "selected" then
				lines = mode == "codex_status_draft" and { status[3], "", codexFooter } or status
			elseif block.screen == "status_panel" then
				lines = mode == "codex_modal_partial" and partialStatusPanel
					or mode == "codex_modal_unrecognized" and { table.unpack(statusPanel, 1, #statusPanel - 1) }
					or statusPanel
			else
				lines = not useCodex and { "Hooks need review" } or statusFrame(block.history or { "OpenAI Codex fixture" })
			end
		elseif block.screen == "selected" then
			block.polls = block.polls + 1
			if mode == "resize_mid" then block.resized = true end
			if mode == "ambiguous" then lines = { "> /usage" }
			elseif mode == "draft" then lines = { "────", "> /usage", "────", "? for shortcuts   Gemini" }
			elseif mode == "slow_chooser" and block.polls < 3 then lines = idle
			else lines = usage end
		elseif block.screen == "result" then
			lines = (mode == "panel_pending") and { "Loading…" }
				or mode == "panel_partial" and { panel[1], panel[#panel] } or panel
		else
			lines = idle
		end
		local row = accounts[block.program]
		if block.program ~= "codex" and block.screen == "result" and lines == panel then
			lines = { table.unpack(panel) }
			lines[4] = "[████░] " .. (weekly[block.program] or 82) .. "%"
		elseif lines == idle and row and (not block.used or mode == "historical_banner")
			and (not block.bannerAt or timerClock >= block.bannerAt) then
			local frame = banner(row)
			if mode == "width" then assert(block.columns == 132, "Resize before reading the startup frame") end
			if mode == "multiple_banners" then table.move(b1, 1, #b1, #frame + 1, frame) end
			table.move(idle, 1, #idle, #frame + 1, frame)
			lines = frame
		end
		local content = table.concat(lines, "\n")
		if block.program == "agy" and block.active and (mode == "short_blob"
			or (not block.used and (mode == "bad_blob" or mode == "invalid_utf8"))) then
			local prefix = ("x\n"):rep(math.floor((11999 - #content - #"汉\n") / 2)) .. "汉\n"
			content = prefix .. content
			if #content < 11999 then content = "x" .. content end
			assert(#content == 11999)
			block.blob = content
			local first = mode == "invalid_utf8" and ("x"):rep(5000) .. "\228" or content:sub(1, 5001)
			return 0, { id = 6, total = #content, content = first }
		end
		return 0, { content = content }
	elseif method == "blob_read" then
		local request = assert(encoded[args[first + 7]])
		assert(request.id == 6 and request.offset >= 5001)
		blobOffsets[#blobOffsets + 1] = request.offset
		local last = request.offset == 5001 and 9001 or #block.blob
		local data = block.blob:sub(request.offset + 1, last)
		return 0, { id = 6, total = #block.blob, data = data, eof = mode == "bad_blob" or last == #block.blob }
	end
	error(method)
end

local menubar, opened = {}, {}
local timers = setmetatable({}, { __mode = "v" })
local timerCount, nextTick, ticksScheduled = 0, nil, 0
local terminated, shutdowns, deleted = 0, 0, 0
local lateCallback, onHang
local lateMode
local taskCount, callbackCleared, taskCallbacks = 0, 0, {}

local function fireTimer(id)
	local timer = timers[id]
	if not timer or timer.stopped then return end
	timer.stopped = true
	timerClock = math.max(timerClock, timer.at)
	timer.callback()
end

local function fireTick()
	local id = assert(nextTick)
	nextTick = nil
	assert(timers[id] and not timers[id].stopped, "A scheduled refresh must retain its timer")
	fireTimer(id)
end

local previousShutdown = function() shutdowns = shutdowns + 1 end
hs = {
	configdir = "/fixture",
	host = { globallyUniqueString = function() tokenSerial = tokenSerial + 1; return tostring(tokenSerial) end },
	hash = { SHA256 = function(input) return ("%024d"):format(tonumber(input)) end },
	application = { pathForBundleID = function(id) assert(id == "com.superlogical.rex"); return "/Applications/Rex.app" end },
	fs = { attributes = function() return "file" end },
	json = { encode = function(value)
		encoded[#encoded + 1] = value
		local key = "json:" .. #encoded
		encoded[key] = value
		return key
	end, decode = function(value) return value end },
	settings = { get = function() return state end, set = function(_, value) state = value end },
	task = { new = function(path, cb, args)
		assert(path == "/usr/bin/env")
		taskCount = taskCount + 1
		local meta = { callbackCleared = false, started = false, running = false }
		taskCallbacks[taskCount] = meta
		local handle
		local function assertNoSelfCapture()
			-- Check after hs.task.new has returned and the caller assigned the
			-- result; checking inside new() misses a not-yet-assigned local.
			for i = 1, math.huge do
				local name, value = debug.getupvalue(cb, i)
				if not name then break end
				assert(value ~= handle, "task callback captured its own task userdata via " .. name)
			end
		end
		handle = { start = function()
			assertNoSelfCapture()
			meta.started, meta.running = true, true
			local block = blocks[findArg(args, "-b")]
			local sendKey = findArg(args, "-b") and args[17] == "send-key"
			local uncertain = mode == "late_write" and block and block.program == "agy" and sendKey
			if mode == "hang_initial" or mode == "hang_nas" and block and block.program == "ssh" or uncertain then
				lateCallback = function() cb(reply(args)) end
				if uncertain then lateMode = lateCallback end
				if onHang then onHang() end
			else
				queue[#queue + 1] = function()
					if mode == "slow_nas" and block and block.program == "ssh" then timerClock = timerClock + 6 end
					meta.running = false
					cb(reply(args))
				end
			end
			return true
		end, terminate = function()
			assertNoSelfCapture()
			terminated = terminated + 1
			meta.terminated = true
			meta.running = false
		end, setCallback = function(_, fn)
			assertNoSelfCapture()
			assert(not meta.callbackCleared, "callback must be cleared once")
			if fn == nil then
				meta.callbackCleared = true
				callbackCleared = callbackCleared + 1
			end
		end }
		return handle
	end },
	timer = {
		absoluteTime = function() return timerClock * 1e9 end,
		doAfter = function(seconds, cb)
			timerCount = timerCount + 1
			local id = timerCount
			local timer = { at = timerClock + seconds, callback = cb, stop = function(self) self.stopped = true end }
			timers[id] = timer
			if seconds == 600 then
				nextTick = id
				ticksScheduled = ticksScheduled + 1
			else
				queue[#queue + 1] = function() fireTimer(id) end
			end
			return timer
		end,
	},
	shutdownCallback = previousShutdown,
	menubar = { new = function() return menubar end },
	styledtext = { new = function(s) return s end },
	urlevent = { openURL = function(url) opened[#opened + 1] = url end },
}
function menubar:setTitle(title) self.title = title end
function menubar:setTooltip() end
function menubar:setMenu(fn) self.menu = fn end
function menubar:delete() deleted = deleted + 1 end
local function drain()
	while #queue > 0 do
		-- Model Hammerspoon: an unreferenced doAfter timer can be collected.
		collectgarbage("collect")
		table.remove(queue, 1)()
	end
end

local quota = require("quota_menubar")
quota.init()
assert(#queue == 2 and ticksScheduled == 0, "Startup reads immediately before scheduling the first tick")
quota.init()
menubar.menu()[9].fn()
assert(#queue == 2, "Refresh must be single flight")
drain()
assert(ticksScheduled == 1 and timers[nextTick].at == timerClock + 600)
assert(creates == 1 and serial == 3)
assert(menubar.title == "额度!")
assert(menubar.menu()[1].title == "本机 Codex · 5h 45% / 周 0%")
assert(menubar.menu()[2].title == "AGY（本机） · 5h 18% / 周 82%")
assert(menubar.menu()[3].title == "AGY（Remote） · 5h 18% / 周 82%")
local codexRun = "codex:launch,codex:/status,codex:enter,codex:/exit,codex:enter"
local function agyRun(program)
	return table.concat({ program .. ":launch", program .. ":/usage", program .. ":enter",
		program .. ":esc", program .. ":/exit", program .. ":enter" }, ",")
end
local all = table.concat({ codexRun, agyRun("agy"), agyRun("ssh") }, ",")
assert(table.concat(keys, ",") == all)
local function allIdle()
	for _, block in pairs(blocks) do assert(not block.active, "CLI returned to the original shell") end
end
allIdle()
for index = 5, 7 do
	for _, link in ipairs(menubar.menu()[index].menu) do link.fn() end
end
assert(#opened == 10 and opened[1] == "https://platform.deepseek.com/usage")
assert(opened[10] == "https://aistudio.google.com/apikey")

local function refresh(nextMode, manual)
	mode = nextMode
	local firstInput = #keys + 1
	if manual then menubar.menu()[9].fn() else fireTick() end
	drain()
	return table.concat(keys, ",", firstInput)
end
local function closePane(id)
	local pane = state.panes[id]
	blocks[pane.block], windowsById[pane.window] = nil, nil
end

local mac, nas, codexPane = state.panes.agy.block, state.panes.nas.block, state.panes.codex.block
local previousPid = pidSerial
assert(refresh("initial", true) == all)
assert(refresh("initial") == all)
assert(creates == 1 and serial == 3 and pidSerial == previousPid + 6)
assert(blocks[mac].shellPid == 12 and blocks[nas].shellPid == 13 and blocks[codexPane].shellPid == 11)
allIdle()

local codexModalRun = "codex:launch,codex:/status,codex:enter,codex:esc,codex:/exit,codex:enter"
local agyRuns = agyRun("agy") .. "," .. agyRun("ssh")
assert(refresh("codex_modal") == codexModalRun .. "," .. agyRuns)
assert(menubar.menu()[1].title == "本机 Codex · 5h 61% / 周 51%")
assert(not state.panes.codex.round and blocks[codexPane].shellPid == 11)
allIdle()
assert(refresh("codex_modal_partial") == codexModalRun .. "," .. agyRuns)
assert(menubar.menu()[1].title == "本机 Codex · ~5h 61% / 周 51%")
allIdle()
assert(refresh("codex_modal_unrecognized") == "codex:launch,codex:/status,codex:enter," .. agyRuns)
assert(state.panes.codex.round.phase == "query_sent" and blocks[codexPane].screen == "status_panel")
assert(refresh("initial") == "codex:esc,codex:/exit,codex:enter," .. all,
	"Recover a leftover modal and confirm the shell returned before launching again")
assert(menubar.menu()[1].title == "本机 Codex · 5h 45% / 周 0%")
assert(not state.panes.codex.round and blocks[codexPane].shellPid == 11)
allIdle()

blocks[mac].columns = 120
assert(refresh("visible") == all and menubar.title == "额度!" and resizes == 0,
	"Query an attached pane without trying to replace the client's size")
blocks[mac].columns = 132
assert(refresh("desired_only") == all)
allIdle()
assert(refresh("duplicate") == "")
assert(menubar.menu()[1].title:find("~5h", 1, true))
assert(refresh("offline"):find(agyRun("agy"), 1, true))
assert(menubar.menu()[3].menu[6].title:find("route unavailable", 1, true))

accounts.agy, accounts.ssh = address("gamma"), address("gamma")
assert(refresh("initial") == all)
assert(menubar.menu()[2].title == "AGY G1（本机） · 5h 18% / 周 82%")
assert(menubar.menu()[3].title == "AGY G1（Remote） · 5h 18% / 周 82%")
accounts.agy = address("alpha")
assert(refresh("initial") == all)
assert(menubar.menu()[2].title == "AGY A1 · 5h 18% / 周 82%")
assert(menubar.menu()[3].title == "AGY G1 · 5h 18% / 周 82%")

accounts.agy, accounts.ssh = address("alpha"), address("beta")
weekly.agy, weekly.ssh = 83.21, 47
assert(refresh("late_banner") == all)
assert(menubar.menu()[2].title == "AGY A1 · 5h 18% / 周 83%")
assert(menubar.menu()[3].title == "AGY B1 · 5h 18% / 周 47%")
assert(not state.panes.agy.agyIdentity and not state.panes.nas.agyIdentity)

local clock = os.time
local failureTime = clock() + 600
local knownRows = menubar.menu()
local function assertStaleAgy(index, reason)
	local row, original = menubar.menu()[index], knownRows[index]
	assert(row.title == original.title:gsub(" · ", " · ~", 1), "A retained snapshot keeps its verified alias and values")
	for i, detail in ipairs(original.menu) do
		assert(row.menu[i].title == detail.title, "A retained snapshot keeps its original details and read time")
	end
	local status = row.menu[#original.menu + 1].title
	assert(status:find("数据已过期", 1, true) and status:find(reason, 1, true))
end
os.time = function() return failureTime end
assert(refresh("duplicate") == "")
assertStaleAgy(2, "同名 Rex 会话")
assertStaleAgy(3, "同名 Rex 会话")
assert(refresh("offline") == codexRun .. "," .. agyRun("agy"))
assertStaleAgy(3, "route unavailable")
assert(refresh("initial") == all)
assert(menubar.menu()[3].title == knownRows[3].title)
local previousDetails = knownRows[3].menu
assert(menubar.menu()[3].menu[#previousDetails].title ~= previousDetails[#previousDetails].title,
	"A successful round gets a new read time")
os.time = clock

accounts.agy = address("unknown")
assert(refresh("initial") == all)
assert(menubar.menu()[2].title:find("^AGY · 5h"), "A new snapshot without identity uses a generic label")
accounts.agy = address("alpha")
assert(refresh("initial") == all)

assert(refresh("panel_partial") == all, "A recognized partial panel must close, then exit")
assert(menubar.menu()[2].title == "AGY A1 · ~5h 18% / 周 83%", "Keep stale values for the same verified account across PIDs")
allIdle()

accounts.agy = address("beta")
assert(refresh("panel_partial") == all)
assert(menubar.menu()[2].title:find("^AGY B1（本机） · ") and not menubar.menu()[2].menu, "Never keep quota after account replacement")
assert(refresh("initial") == all)
accounts.agy = address("unknown")
assert(refresh("panel_partial") == all)
assert(not menubar.menu()[2].menu and menubar.menu()[2].title:find("^AGY · "))
assert(refresh("initial") == all)
assert(menubar.menu()[2].title == "AGY · 5h 18% / 周 83%")
accounts.agy = address("alpha")
refresh("multiple_banners")
assert(menubar.menu()[2].title == "AGY（本机） · 5h 18% / 周 83%")
accounts.ssh = address("beta")
assert(refresh("nas_cold_start") == all)
assert(refresh("late_pid") == all)
assert(refresh("slow_chooser") == all)
assert(refresh("draft"):find("agy:launch,agy:/usage,agy:backspace,agy:/exit,agy:enter", 1, true))
allIdle()

assert(refresh("short_blob") == all)
assert(#blobOffsets > 4 and blobOffsets[1] == 5001 and blobOffsets[2] == 9001)
assert(not refresh("bad_blob"):find("agy:/usage", 1, true))
assert(not refresh("invalid_utf8"):find("agy:/exit", 1, true))
assert(refresh("initial"):find("agy:/exit,agy:enter,agy:launch", 1, true),
	"A recoverable previous CLI exits before a new PID is launched")
allIdle()

local actualTime = os.time
local now = actualTime()
os.time = function() return now end
assert(refresh("initial") == all)
local codexTime = menubar.menu()[1].menu[3].title
now = now + 600
assert(refresh("codex_old") == all)
assert(menubar.menu()[1].menu[3].title == codexTime and menubar.menu()[1].title:find("~5h", 1, true))
os.time = actualTime

assert(refresh("codex_status_draft") == "codex:launch,codex:/status,codex:backspace,codex:/exit,codex:enter,"
	.. agyRun("agy") .. "," .. agyRun("ssh"))
assert(menubar.menu()[1].menu[3].title == codexTime and menubar.menu()[1].title:find("~5h", 1, true))
allIdle()

assert(refresh("codex_exit_draft") == codexRun:gsub(",codex:enter$", "") .. "," .. agyRun("agy") .. "," .. agyRun("ssh"))
assert(state.panes.codex.round.phase == "codex_exit")
assert(refresh("initial") == "codex:backspace,codex:/exit,codex:enter," .. all,
	"Recover the existing Codex draft before opening a new CLI")
allIdle()

assert(refresh("slow_exit") == all, "A slow exit must not be submitted again")
assert(not state.panes.nas.round and not menubar.menu()[3].title:find("~5h", 1, true),
	"Keep the new NAS snapshot when the same shell returns within the cleanup deadline")
allIdle()

local clockBeforeExit = os.time
local exitFixtureTime = clockBeforeExit() + 600
os.time = function() return exitFixtureTime end
assert(refresh("exit_transition") == all, "Post-exit observations must never send additional keys")
assert(not state.panes.agy.round and menubar.menu()[2].title:find("^AGY A1 · 5h")
	and menubar.menu()[2].menu[5].title == "上次读取 " .. os.date("%m-%d %H:%M", exitFixtureTime),
	"Publish the new AGY result only after the original Bash confirms the same generation")
os.time = clockBeforeExit
allIdle()

assert(refresh("exit_moved") == all)
assert(state.panes.agy.round.phase == "exit_sent" and menubar.menu()[2].title:find("专用窗格已移动", 1, true))
blocks[mac].window_id = state.panes.agy.window
assert(refresh("initial") == all)

assert(refresh("exit_error") == all)
assert(not state.panes.agy.round and menubar.menu()[2].menu[6].title:find("退出状态异常", 1, true))
assert(refresh("initial") == all)

assert(refresh("exit_no_marker") == all)
assert(state.panes.agy.round.phase == "exit_sent" and menubar.menu()[2].menu[6].title:find("未确认退出", 1, true))
assert(refresh("initial") == all, "A late marker only releases the old fence before a new query")

assert(refresh("exit_foreign") == all)
assert(state.panes.agy.round.phase == "exit_sent" and not menubar.menu()[2].menu,
	"An unresolved foreground transition must not publish or keep an uncertain identity")
assert(not refresh("exit_foreign"):find("agy:", 1, true), "No input to an unresolved previous exit")
blocks[mac].active = false
assert(refresh("initial") == all)
allIdle()

assert(refresh("exit_timeout") == all)
assert(state.panes.agy.round.phase == "exit_sent")
assert(menubar.menu()[2].menu[6].title:find("未确认退出", 1, true))
assert(not refresh("initial"):find("agy:", 1, true), "An unconfirmed exit cannot trigger another write")
blocks[mac].active = false
local expectedGeneration = blocks[mac].generation
blocks[mac].generation = "another-generation"
assert(not refresh("initial"):find("agy:", 1, true), "A different completion marker must not release the exit fence")
blocks[mac].generation = expectedGeneration
assert(refresh("initial") == all)
allIdle()

assert(refresh("visible_mid") == all, "An attached pane can finish the query and exit")
allIdle()
local resized = refresh("resize_mid")
assert(resized:find("agy:launch,agy:/usage,agy:backspace", 1, true)
	and not resized:find("agy:/usage,agy:enter", 1, true), "Never submit a chooser captured across a resize")
assert(menubar.menu()[2].menu[6].title:find("尺寸变化", 1, true))
allIdle()

local extra = "block:feed"
blocks[extra] = { block_id = extra, window_id = state.panes.agy.window, host_id = "mac" }
assert(refresh("visible") == codexRun .. "," .. agyRun("ssh"), "Never send input to a window containing an unregistered block")
assert(menubar.menu()[2].menu[6].title:find("包含非专用窗格", 1, true))
blocks[extra] = nil
blocks[mac].host_id = "wrong-host"
assert(refresh("visible") == codexRun .. "," .. agyRun("ssh"), "Never send input to the wrong host")
blocks[mac].host_id = "mac"
assert(refresh("initial") == all)
allIdle()

assert(refresh("changes_during_query"):find("agy:launch,agy:/usage,agy:enter,ssh:launch", 1, true))
assert(not menubar.menu()[2].menu and not menubar.menu()[2].title:find("A1", 1, true))
assert(not refresh("initial"):find("agy:", 1, true), "Never exit a replacement process")
closePane("agy")
assert(refresh("width") == all and resizes == 1)
mac = state.panes.agy.block

local beforeHang = ticksScheduled
onHang = function() assert(menubar.menu()[9].disabled) end
assert(refresh("late_write"):find("agy:launch,ssh:launch", 1, true))
assert(state.panes.agy.round.writing and ticksScheduled == beforeHang + 1)
assert(not refresh("initial"):find("agy:", 1, true), "An uncertain key cannot reach a later generation")
lateMode()
assert(state.panes.agy.round.writing)
assert(not refresh("initial"):find("agy:", 1, true), "A late callback cannot clear the fence")
onHang = nil
closePane("agy")
assert(refresh("initial") == all)
allIdle()

state.panes.nas.shell = nil
assert(not refresh("initial"):find("ssh:", 1, true), "Skip legacy CLI panes without sending keys")
assert(menubar.menu()[3].menu[6].title:find("待迁移", 1, true))
closePane("nas")
assert(refresh("initial") == all)
allIdle()
local scheduledBeforeTimeout = ticksScheduled
local terminationsBeforeTimeout = terminated
refresh("hang_nas")
assert(terminated == terminationsBeforeTimeout + 1)
assert(ticksScheduled == scheduledBeforeTimeout + 1 and not menubar.menu()[9].disabled)
lateCallback()
assert(ticksScheduled == scheduledBeforeTimeout + 1, "Late completion must not schedule a second timer")
local beforeSlow = ticksScheduled
refresh("slow_nas")
assert(ticksScheduled == beforeSlow + 1, "A sequence of slow successful calls must still finish")

mode = "hang_initial"
local waitingTick = timers[nextTick]
menubar.menu()[9].fn()
assert(waitingTick.stopped and quota.timer == nil, "Manual refresh resets the countdown")
local beforeReload = ticksScheduled
local beforeStop = terminated
hs.shutdownCallback()
assert(shutdowns == 1 and hs.shutdownCallback == previousShutdown)
assert(terminated == beforeStop + 1 and deleted == 1 and quota.menubar == nil)
lateCallback()
drain()
assert(ticksScheduled == beforeReload, "A canceled refresh cannot schedule after reload")
mode = "initial"
quota.init()
drain()
assert(ticksScheduled == beforeReload + 1 and not menubar.menu()[9].disabled)
hs.shutdownCallback()
assert(shutdowns == 2 and deleted == 2 and not quota.timer)
assert(taskCount > 100, "fixture should exercise many quota tasks")
assert(callbackCleared == taskCount, "every quota task must release its Lua callback")
for index, meta in ipairs(taskCallbacks) do
	assert(meta.started, "task " .. index .. " was not started")
	assert(not meta.running or meta.terminated, "task " .. index .. " leaked while running")
end
local activeTimers = 0
for _, timer in pairs(timers) do
	if not timer.stopped then activeTimers = activeTimers + 1 end
end
assert(activeTimers == 0, "canceled quota refresh must not leave an active timer")
print("quota: fresh CLI generations, guarded exit, stale fallback, timers and reload passed")

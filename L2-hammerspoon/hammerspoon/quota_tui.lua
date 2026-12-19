local M = {}

local function has(lines, expected)
	for _, line in ipairs(lines) do
		if line == expected then return true end
	end
	return false
end

local function contains(lines, fragment)
	for _, line in ipairs(lines) do
		if line:find(fragment, 1, true) then return true end
	end
	return false
end

local function lastLine(lines)
	local last = #lines
	while last > 0 and lines[last] == "" do last = last - 1 end
	return last
end

local function codexComposer(lines)
	local last = lastLine(lines)
	for i = last, math.max(1, last - 4), -1 do
		-- The current prompt is the bottommost one. Codex separates its
		-- status footer from the composer with a blank row.
		if lines[i] == "›" or lines[i]:match("^›%s") then
			if i == last or lines[i + 1] == "" then return i end
			return
		end
	end
end

function M.blocker(lines)
	for _, line in ipairs(lines) do
		local lower = line:lower()
		if lower:find("hooks need review", 1, true) or lower:find("review hooks", 1, true) then
			return "Codex 启动需要审核 Hooks"
		end
		if lower:find("accessing workspace:", 1, true) or lower:find("trust this", 1, true) then
			return "CLI 启动需要确认工作目录信任"
		end
		if lower:find("sign in", 1, true) or lower:find("log in", 1, true) then
			return "CLI 启动需要登录"
		end
		if lower:find("enter confirm", 1, true) or lower:find("do you approve", 1, true) then
			return "CLI 等待确认"
		end
	end
end

function M.statusPanel(lines)
	local footer = lastLine(lines)
	if not (lines[footer] or ""):match("^←/→ tabs · .+ · esc close$") or M.blocker(lines) then return end
	for i = footer - 1, 1, -1 do
		if lines[i]:match("^Overview%s+Configuration%s+Session$") then
			local header = i - 1
			while lines[header] == "" do header = header - 1 end
			if (lines[header] or ""):match("^>_ Session status%s+v%d+%.%d+%.%d+[%w.%-]*$") then return i, footer end
			return
		end
	end
end

function M.ready(command, lines)
	if M.blocker(lines) then return false end
	if command == "usage" then
		local last = lastLine(lines)
		local prompt = lines[last - 2]
		return last >= 4 and lines[last - 3]:match("^────") and (prompt == ">"
			or prompt == "> Auto mode: edits & safe commands auto-approved (shift+tab to cycle)")
			and lines[last - 1]:match("^────") and lines[last]:match("^%? for shortcuts%s")
			and not contains(lines, "Models & Quota")
	end
	return not M.statusPanel(lines) and not contains(lines, "to interrupt")
		and lines[codexComposer(lines)] == "› Ask Codex to do anything"
end

local agyAccounts = { alpha = "A1", beta = "B1", gamma = "G1" }

-- Called only on a complete, wide startup viewport before issuing any commands.
function M.agyStartupAccount(lines)
	local first, header
	for i, line in ipairs(lines) do
		if line ~= "" then first = first or i end
		if line:match("^▄▀▀▄%s+Antigravity CLI v?%d+%.%d+%.%d+$") then
			if header then return nil, true end
			header = i
		end
	end
	if not header then return end
	if lines[first]:match("^Rex quota on [%w.%-]+ PID %d+$") or lines[first]:match("^Rex quota on [%w.%-]+$") then
		first = first + 1
		while lines[first] == "" do first = first + 1 end
	end
	-- The stable launch can print a one-line mode diagnostic before the logo.
	if first < header and lines[first + 1] == ""
		and lines[first]:match('^%a+: [^%c"]+ "[%w_%.%-]+" %(%a+: [%w_, %-]+%)$') then
		first = first + 1
		while lines[first] == "" do first = first + 1 end
	end
	if header ~= first or not (lines[header + 2] or ""):match("^▀▀▀▀▀▀▀▀") then return end
	local row = (lines[header + 1] or ""):match("^▀▀▀▀▀▀%s+(.+)$")
	if not row then return end
	-- The account row can include a plan suffix. A wrapped or elided address
	-- can never match a known local part and complete domain.
	local handle, domain, suffix = row:lower():match("^([%w_.+%%-]+)@([%w.%-]+)(.*)$")
	if suffix ~= "" and not (suffix and (suffix:match("^ %([%w][%w %-]*%)$")
		or suffix:match("^ · [%w][%w %-]*[%w]$"))) then return end
	if domain == "gmail.com" then return agyAccounts[handle] end
end

function M.draft(command, lines)
	if M.selected(command, lines) then return true end
	if M.blocker(lines) then return false end
	local last = lastLine(lines)
	if command == "usage" or command == "agy_exit" then
		local slash = command == "usage" and "/usage" or "/exit"
		return last >= 4 and lines[last - 3]:match("^────") and lines[last - 2] == "> " .. slash
			and lines[last - 1]:match("^────") and lines[last]:match("^%? for shortcuts%s")
	end
	local slash = command == "status" and "/status" or "/exit"
	return lines[codexComposer(lines)] == "› " .. slash and not contains(lines, "to interrupt")
end

function M.usagePanel(lines)
	if M.blocker(lines) then return false end
	local last = lastLine(lines)
	for i = last, math.max(1, last - 2), -1 do
		if lines[i]:match("^↑/↓ Scroll.*esc Close$") then
			for header = i - 1, 1, -1 do
				if lines[header] == "└ Models & Quota" then return header, i end
			end
		end
	end
	return false
end

function M.selected(command, lines)
	if M.blocker(lines) then return false end
	if command == "usage" or command == "agy_exit" then
		local slash = command == "usage" and "/usage" or "/exit"
		local description = command == "usage" and "View model quota usage" or "Exit the CLI"
		if not has(lines, "> " .. slash) or not has(lines, "↑/↓ Navigate · enter Select · tab Complete") then return false end
		for _, line in ipairs(lines) do
			if line:match("^>%s+" .. slash .. "%s+" .. description .. "$") then return true end
		end
		return false
	end
	local slash = command == "status" and "/status" or "/exit"
	local description = command == "status" and "show current session configuration and token usage" or "exit Codex"
	local composer = codexComposer(lines)
	if lines[composer] ~= "› " .. slash or lines[composer - 1] ~= "" or contains(lines, "to interrupt") then return false end
	-- Codex puts the chooser just above the active prompt, before its
	-- separating blank row. An older matching row in history is insufficient.
	for i = composer - 2, 1, -1 do
		if lines[i] == "" then break end
		if lines[i]:match("^›%s+" .. slash .. "%s+" .. description .. "$") then
			return true
		end
	end
	return false
end

local function remaining(value)
	local n = tonumber(value)
	return n and n >= 0 and n <= 100 and n or nil
end

local agyGroups = { ["GEMINI MODELS"] = "Gemini", ["CLAUDE AND GPT MODELS"] = "Claude / GPT" }
local agyWindows = { ["Weekly Limit Remaining"] = "weekly", ["Five Hour Limit Remaining"] = "session" }
local kindLabels = { session = "5 小时", weekly = "每周", monthly = "每月" }
local codexWindows = { ["5h limit"] = "session", ["Weekly limit"] = "weekly", ["Monthly limit"] = "monthly" }
local months = {
	Jan = true, Feb = true, Mar = true, Apr = true, May = true, Jun = true,
	Jul = true, Aug = true, Sep = true, Oct = true, Nov = true, Dec = true,
}

local function parseAgy(lines)
	local header, footer = M.usagePanel(lines)
	if not header then return end
	local windows, seen = {}, {}
	local group, kind, current
	for i = header + 1, footer - 1 do
		local line = lines[i]
		if agyGroups[line] then
			group, kind, current = agyGroups[line], nil, nil
		elseif group and agyWindows[line] then
			kind, current = agyWindows[line], nil
		elseif kind and line:match("^%[") then
			local number = remaining(line:match("^%[[█░]+%]%s+([%d.]+)%%$"))
			if not number or seen[group .. kind] then return end
			current = { label = group .. " · " .. kindLabels[kind], kind = kind, remaining = number }
			seen[group .. kind] = true
			windows[#windows + 1] = current
			kind = nil
		elseif current then
			local reset = line:match("^Refreshes in ([%d dhms]+)$")
			if reset then current.reset = reset .. " 后重置" end
		end
	end
	if #windows == 4 then return windows end
end

local function codexReset(line)
	local reset = line:match("%(resets ([^%)]+)%)")
	if not reset then return end
	local clock, date = reset:match("^(.-) on (%d%d? %a%a%a)$")
	clock = clock or reset
	if not (clock:match("^%d%d?:%d%d$") or clock:match("^%d%d?:%d%d [AP]M$")) then return end
	if not date or months[date:sub(-3)] then return "重置 " .. reset end
end

local function parseCodex(lines, first, last)
	-- Start from the latest model row inside the panel or fresh inline output.
	local windows, seen, found = {}, {}, false
	for i = first or 1, last or #lines do
		local line = lines[i]
		if line:match("^Model:") then
			windows, seen, found = {}, {}, true
		elseif found then
			if line:find("limits may be stale", 1, true) or line:find("refresh requested", 1, true) then
				windows, seen, found = {}, {}, false
			end
			local label, number = line:match("^([^:]+):%s+[%[█░%]%s]*([%d.]+)%% left")
			local kind = codexWindows[label]
			if kind then
				number = remaining(number)
				if not number or seen[kind] then return end
				windows[#windows + 1] = { label = kindLabels[kind], kind = kind, remaining = number,
					reset = codexReset(line) }
				seen[kind] = true
			end
		end
	end
	if found and #windows > 0 then return windows end
end

local function codexHistory(lines)
	local endOfHistory = codexComposer(lines) - 1
	while endOfHistory > 0 and lines[endOfHistory] == "" do endOfHistory = endOfHistory - 1 end
	local startOfHistory = 1
	while startOfHistory <= endOfHistory and lines[startOfHistory] == "" do startOfHistory = startOfHistory + 1 end
	return table.move(lines, startOfHistory, endOfHistory, 1, {})
end

function M.freshStatus(before, after)
	local tabs, footer = M.statusPanel(after)
	if tabs then
		if M.ready("status", before) then return parseCodex(after, tabs + 1, footer - 1) end
		return
	end
	if not M.ready("status", after) then return end
	local previous, current = codexHistory(before), codexHistory(after)
	-- Terminal history can lose its oldest lines. Only parse rows after its
	-- longest surviving overlap, so a formerly visible card cannot be reused.
	local overlap = math.min(#previous, #current)
	while overlap > 0 do
		local same, anchor = true, false
		for i = 1, overlap do
			if previous[#previous - overlap + i] ~= current[i] then
				same = false
				break
			end
			anchor = anchor or current[i]:match("%w") ~= nil
		end
		if same and anchor then break end
		overlap = overlap - 1
	end
	-- A newly launched CLI can repaint the whole welcome screen. Its first
	-- status card is still fresh if the prior viewport had no status header.
	if overlap == 0 then
		for _, line in ipairs(previous) do
			if line:match("^Model:") then return end
		end
	end
	return parseCodex(table.move(current, overlap + 1, #current, 1, {}))
end

function M.parse(command, lines)
	if command == "usage" then return parseAgy(lines) end
	local tabs, footer = M.statusPanel(lines)
	if tabs then return parseCodex(lines, tabs + 1, footer - 1) end
	return parseCodex(lines)
end

return M

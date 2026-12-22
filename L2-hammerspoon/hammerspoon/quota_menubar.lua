local tasks = require("quota_tasks")
local M = {}
local refreshInterval = 900
local staleAfter = 1020
local accounts = { "A1", "B1", "G1" }
local sources = { agy = "本机", remote = "Remote Host" }
local opencodeCacheKey = "quotaSnapshot.opencode"
local function remoteEnabled()
	local host = os.getenv and os.getenv("QUOTA_REMOTE_HOST") or ""
	return type(host) == "string" and host:match("%S") ~= nil
end
local cacheKeys = {}
for _, alias in ipairs(accounts) do cacheKeys[alias] = "quotaSnapshot." .. alias end

local links = {
	{ label = "DeepSeek 开放平台", links = {
		{ "余额与用量", "https://platform.deepseek.com/usage" },
	} },
	{ label = "OpenAI API", links = {
		{ "用量", "https://platform.openai.com/usage" },
		{ "账单", "https://platform.openai.com/settings/organization/billing/overview" },
		{ "赠送额度", "https://platform.openai.com/settings/organization/billing/credit-grants" },
		{ "API Keys", "https://platform.openai.com/api-keys" },
	} },
	{ label = "Google AI Studio", links = {
		{ "账单与可用 credits", "https://aistudio.google.com/billing" },
		{ "Google Cloud 赠送 credits", "https://console.cloud.google.com/billing/credits" },
		{ "Gemini API 用量", "https://aistudio.google.com/usage" },
		{ "Gemini API 限额", "https://aistudio.google.com/rate-limit?timeRange=last-28-days" },
		{ "API Keys", "https://aistudio.google.com/apikey" },
	} },
	{ label = "OpenCode Go", links = {
		{ "订阅与用量", "https://opencode.ai/console/go" },
	} },
}

local function percent(value)
	return value and string.format("%.0f%%", value) or "—"
end

local function gemini(window)
	return type(window.group) == "string" and window.group:lower():find("gemini", 1, true) ~= nil
end

local function agy(record)
	return record.id == "agy" or record.id == "remote" or record.source == "agy" or record.source == "remote"
end

local function counted(record, window)
	return not agy(record) or gemini(window)
end

local function summary(record)
	local minimum = {}
	for _, window in ipairs(record.windows or {}) do
		if counted(record, window) then
			minimum[window.kind] = math.min(minimum[window.kind] or 100, window.remaining)
		end
	end
	if minimum.session or minimum.weekly then
		local text = "5h " .. percent(minimum.session) .. " / 周 " .. percent(minimum.weekly)
		if minimum.monthly then text = text .. " / 月 " .. percent(minimum.monthly) end
		return text
	end
	if minimum.monthly then return "月 " .. percent(minimum.monthly) end
	if agy(record) and #(record.windows or {}) > 0 then return "5h — / 周 —" end
end

local errors = {
	cancelled = "查询已取消",
	launch = "采集器启动失败", missing = "缺少 CLI、脚本或运行环境", exit = "采集进程异常退出",
	version_timeout = "版本检查超时", login_timeout = "登录状态检查超时",
	timeout = "读取超时", init_timeout = "初始化超时", rpc_timeout = "额度请求超时",
	rpc = "额度请求失败", usage = "AGY 查询失败", schema = "额度数据格式异常",
	ssh = "SSH 连接失败", ssh_auth = "SSH 认证失败", denied = "登录失效或请求被拒绝",
	busy = "同一目录已有查询", version = "需要 AGY 1.5.30 或更新版本", changed = "查询期间账号变化",
	entitlement = "未订阅 OpenCode Go",
}
local kinds = { session = "5 小时", weekly = "每周", monthly = "每月" }
local groups = { gemini = "Gemini · ", third = "Claude / GPT · " }

local function timestamp(t)
	return t and os.date("%m-%d %H:%M:%S", t) or "暂无"
end

local function valid(result)
	if result.error or type(result.windows) ~= "table" or #result.windows == 0 or #result.windows > 4 then
		return false
	end
	for i = 1, #result.windows do
		local w = result.windows[i]
		if type(w) ~= "table" or not kinds[w.kind] or type(w.remaining) ~= "number"
			or not (w.remaining >= 0 and w.remaining <= 100)
			or (w.reset ~= nil and (type(w.reset) ~= "number" or not math.tointeger(w.reset)
				or w.reset <= 0 or w.reset >= 2^34)) then return false end
	end
	return true
end

-- Keep stored snapshots separate from live source state. Never serialize a
-- provider response, task, timer or an unrecognized identifier.
local function snapshot(source, result)
	local windows = {}
	for i, w in ipairs(result.windows) do
		windows[i] = { kind = w.kind, remaining = w.remaining, reset = w.reset,
			group = gemini(w) and "gemini" or (w.group == "third" and "third" or nil) }
	end
	return { source = source, checkedAt = result.checkedAt, windows = windows }
end

local function cacheable(saved, source)
	return type(saved) == "table" and saved.source == source and valid(saved)
		and type(saved.checkedAt) == "number" and math.tointeger(saved.checkedAt)
		and saved.checkedAt > 0 and saved.checkedAt <= os.time()
end

local function loadSnapshots()
	local cache = {}
	for alias, key in pairs(cacheKeys) do
		local saved = hs.settings.get(key)
		if type(saved) == "table" and sources[saved.source] and valid(saved)
			and type(saved.checkedAt) == "number" and math.tointeger(saved.checkedAt)
			and saved.checkedAt > 0 and saved.checkedAt <= os.time() then
			cache[alias] = snapshot(saved.source, saved)
		end
	end
	local saved = hs.settings.get(opencodeCacheKey)
	if cacheable(saved, "opencode") then cache.opencode = snapshot("opencode", saved) end
	return cache
end

local function problem(r)
	if r.error then return errors[r.error] end
	if r.checkedAt and os.time() - r.checkedAt >= staleAfter then return "数据已过期" end
end

local function status(r, checkedAt)
	local reason = problem(r)
	local nextRead = r.running and "正在读取" or r.hold and "暂停自动重试，点立即刷新恢复"
		or (reason and "下次重试 " or "下次刷新 ") .. timestamp(r.nextAt)
	return (reason and reason .. " · " or "") .. "上次成功 " .. timestamp(checkedAt or r.checkedAt) .. " · " .. nextRead
end

local function stopTimer(r)
	if r.timer then pcall(r.timer.stop, r.timer) end
	r.timer, r.timerToken = nil, nil
end

local function complete(r, result)
	r.running = false
	if valid(result) then
		r.windows, r.checkedAt = result.windows, os.time()
		r.account = sources[r.id] and cacheKeys[result.account] and result.account or nil
		r.failures, r.refusals, r.error, r.hold = 0, 0, nil, false
		r.nextAt = r.checkedAt + refreshInterval
		hs.settings.clear(r.key)
		return
	end
	r.error = errors[result.error] and result.error or "schema"
	r.failures = math.min(6, r.failures + 1)
	r.refusals = r.error == "denied" and r.refusals + 1 or 0
	if r.id == "codex" then
		r.hold = r.refusals >= 3
	else
		-- A failed query cannot attest the current account.
		r.account, r.windows = nil, nil
		r.hold = r.refusals > 0 or r.error == "ssh_auth" or r.error == "version"
			or r.error == "entitlement" or r.failures >= 5
	end
	r.nextAt = os.time() + math.min(900, 30 * 2^(r.failures - 1))
	hs.settings.set(r.key, { failures = r.failures, refusals = r.refusals,
		error = r.error, hold = r.hold, nextAt = r.nextAt })
	print("[quota] " .. r.id .. " " .. status(r))
end

local function info(title) return { title = title, disabled = true } end

local function details(r)
	local items = {}
	for _, w in ipairs(r.windows or {}) do
		items[#items + 1] = info((groups[w.group] or "") .. kinds[w.kind] .. " · 剩余 "
			.. percent(w.remaining) .. (w.reset and " · 重置 " .. timestamp(w.reset) or ""))
	end
	return items
end

local function liveRow(r)
	local label = r.account and ("AGY " .. r.account .. "（" .. sources[r.id] .. "）") or r.label
	local items = details(r)
	items[#items + 1] = info(status(r))
	local overview, reason = summary(r), problem(r)
	local value = overview and ((reason and "~" or "") .. overview) or reason or "正在读取"
	return { title = label .. " · " .. value, menu = items }
end

local function cachedRow(alias, saved, uncertain)
	local state = uncertain and "登录待确认" or "未登录"
	local label = "AGY " .. alias .. " · "
	if not saved then return info(label .. "— " .. state .. "（暂无缓存）") end
	local items = details(saved)
	local source = sources[saved.source]
	items[#items + 1] = info(source .. " · 上次成功 " .. os.date("%Y-%m-%d %H:%M:%S", saved.checkedAt))
	return { title = label .. summary(saved) .. " · " .. state .. "（缓存） · " .. source, menu = items }
end

local function opencodeCachedRow(r, saved)
	local state = r.error == "denied" and "未登录"
		or r.error == "entitlement" and "未订阅"
		or r.error and "查询失败" or "登录待确认"
	local items = details(saved)
	if r.error then
		items[#items + 1] = info("本机 · " .. status(r, r.checkedAt or saved.checkedAt))
	else
		items[#items + 1] = info("本机 · 上次成功 " .. os.date("%Y-%m-%d %H:%M:%S", saved.checkedAt))
	end
	return { title = r.label .. " · " .. summary(saved) .. " · " .. state .. "（缓存） · 本机", menu = items }
end

local function opencodeRow(r, saved)
	if r.windows and r.checkedAt and not r.error then return liveRow(r) end
	if saved then return opencodeCachedRow(r, saved) end
	return liveRow(r)
end

function M.init()
	if M.menubar then return end
	local menubar = hs.menubar.new()
	if not menubar then return end
	M.menubar = menubar
	local stopped = false
	local cache, sequence = loadSnapshots(), 0
	local opencode = { id = "opencode", label = "OpenCode Go" }
	local records = {
		{ id = "codex", label = "本机 Codex" },
		{ id = "agy", label = "本机 AGY" },
	}
	if remoteEnabled() then
		records[#records + 1] = { id = "remote", label = "Remote Host AGY" }
	end
	records[#records + 1] = opencode

	local function update()
		if stopped then return end
		-- The most recently completed live observation wins even within one second.
		-- Errors and expiry are still evaluated per source, including duplicates.
		local active, uncertain = {}, false
		for _, r in ipairs(records) do
			if r.account then
				local current = active[r.account]
				if not current or r.sequence > current.sequence then active[r.account] = r end
			end
			if sources[r.id] and (not r.checkedAt or problem(r)) then uncertain = true end
		end
		local lowest, warning, lines = 100, false, {}
		for _, r in ipairs(records) do
			local alias = r.account and (" " .. r.account) or ""
			local displayCheckedAt = r.id == "opencode" and not r.checkedAt
				and cache.opencode and cache.opencode.checkedAt or nil
			lines[#lines + 1] = r.label .. alias .. " · " .. status(r, displayCheckedAt)
			if problem(r) then
				warning = true
				if not r.error and not r.warned then
					print("[quota] " .. r.id .. " " .. status(r))
					r.warned = true
				end
			elseif not r.account or active[r.account] == r then
				for _, w in ipairs(r.windows or {}) do
					if counted(r, w) then lowest = math.min(lowest, w.remaining) end
				end
			end
		end
		menubar:setTooltip(table.concat(lines, "\n"))
		local title = warning and "额度 ⚠" or "额度"
		if lowest <= 20 then
			local color = lowest <= 5 and { red = 0.96, green = 0.27, blue = 0.24 }
				or { red = 0.95, green = 0.55, blue = 0.14 }
			menubar:setTitle(hs.styledtext.new(title) .. hs.styledtext.new("!", { color = color }))
		else
			menubar:setTitle(title)
		end
		return active, uncertain
	end

	local read
	local function schedule(r)
		if r.hold then return end
		local token = {}
		r.timerToken = token
		r.timer = hs.timer.doAfter(math.max(1, r.nextAt - os.time()), function()
			if stopped or r.timerToken ~= token then return end
			r.timer, r.timerToken = nil, nil
			read(r)
		end)
	end

	read = function(r)
		if stopped or r.running then return end
		stopTimer(r)
		r.running = true
		update()
		tasks.run(r.id, function(result)
			if stopped then return end
			r.warned = nil
			complete(r, result)
			if r.id == "opencode" then
				if r.windows then
					local saved = snapshot(r.id, r)
					cache.opencode = saved
					if not pcall(hs.settings.set, opencodeCacheKey, saved) then
						print("[quota] OpenCode Go 快照保存失败")
					end
				end
			elseif r.account then
				sequence = sequence + 1
				r.sequence = sequence
				local saved = snapshot(r.id, r)
				cache[r.account] = saved
				if not pcall(hs.settings.set, cacheKeys[r.account], saved) then
					print("[quota] 账号快照保存失败")
				end
			end
			schedule(r)
			update()
		end)
	end

	local function refresh()
		if stopped then return end
		for _, r in ipairs(records) do
			if r.hold then r.failures, r.refusals = 0, 0 end
			read(r)
		end
	end

	menubar:setMenu(function()
		if stopped then return {} end
		local active, uncertain = update()
		local rows, refreshing = { liveRow(records[1]) }, false
		for _, alias in ipairs(accounts) do
			local r = active[alias]
			rows[#rows + 1] = r and liveRow(r) or cachedRow(alias, cache[alias], uncertain)
		end
		rows[#rows + 1] = opencodeRow(opencode, cache.opencode)
		for _, r in ipairs(records) do
			refreshing = refreshing or r.running
			if sources[r.id] and not r.account then
				rows[#rows + 1] = liveRow(r)
			elseif r.account and problem(r) and active[r.account] ~= r then
				rows[#rows + 1] = info(r.label .. " · " .. status(r))
			end
		end
		rows[#rows + 1] = { title = "-" }
		for _, group in ipairs(links) do
			local submenu = {}
			for _, link in ipairs(group.links) do
				submenu[#submenu + 1] = { title = link[1], fn = function() hs.urlevent.openURL(link[2]) end }
			end
			rows[#rows + 1] = { title = group.label, menu = submenu }
		end
		rows[#rows + 1] = { title = "-" }
		rows[#rows + 1] = { title = refreshing and "正在刷新…" or "立即刷新", disabled = refreshing, fn = refresh }
		return rows
	end)

	-- A sleeping Mac can cross the stale threshold before a timer fires.
	local wake = hs.caffeinate.watcher.new(function(event)
		if event == hs.caffeinate.watcher.systemDidWake then update() end
	end)
	wake:start()
	local previousShutdown = hs.shutdownCallback
	local function shutdown()
		M.stop()
		if previousShutdown then previousShutdown() end
	end
	function M.stop()
		if stopped then return end
		stopped = true
		for _, r in ipairs(records) do stopTimer(r) end
		pcall(wake.stop, wake)
		pcall(tasks.cancel)
		pcall(menubar.delete, menubar)
		M.menubar = nil
		M.stop = function() end
		if hs.shutdownCallback == shutdown then hs.shutdownCallback = previousShutdown end
	end
	hs.shutdownCallback = shutdown
	for _, r in ipairs(records) do
		r.key = "quotaRetry." .. r.id
		r.failures, r.refusals = 0, 0
		local saved = hs.settings.get(r.key)
		if type(saved) == "table" and errors[saved.error] and type(saved.nextAt) == "number"
			and type(saved.failures) == "number" and type(saved.refusals) == "number" then
			r.error, r.hold, r.nextAt = saved.error, saved.hold, saved.nextAt
			r.failures, r.refusals = saved.failures, saved.refusals
		end
		if r.hold or (r.nextAt and r.nextAt > os.time()) then schedule(r) else read(r) end
	end
	update()
end

return M

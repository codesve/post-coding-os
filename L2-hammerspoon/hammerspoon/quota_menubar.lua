local rex = require("quota_rex")
local M = {}
local refreshInterval = 600
local staleAfter = 900
local agyLabels = { A1 = "AGY A1", B1 = "AGY B1", G1 = "AGY G1" }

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
}

local function isStale(record)
	return record.error or (record.checkedAt and os.time() - record.checkedAt > staleAfter)
end

local function percent(value)
	return value and string.format("%.0f%%", value) or "—"
end

local function summary(record)
	local minimum = {}
	for _, window in ipairs(record.windows or {}) do
		minimum[window.kind] = math.min(minimum[window.kind] or 100, window.remaining)
	end
	if minimum.session or minimum.weekly then
		return "5h " .. percent(minimum.session) .. " / 周 " .. percent(minimum.weekly)
	end
	if minimum.monthly then return "月 " .. percent(minimum.monthly) end
end

function M.init()
	if M.menubar then return end
	local menubar = hs.menubar.new()
	if not menubar then return end
	M.menubar = menubar
	menubar:setTooltip("AI 额度与余额")
	menubar:setTitle("额度")
	local data, refreshing, stopped = {}, false, false

	local function updateTitle()
		local lowest = 100
		for _, record in pairs(data) do
			if not isStale(record) then
				for _, window in ipairs(record.windows or {}) do lowest = math.min(lowest, window.remaining) end
			end
		end
		if lowest <= 20 then
			local color = lowest <= 5 and { red = 0.96, green = 0.27, blue = 0.24 }
				or { red = 0.95, green = 0.55, blue = 0.14 }
			menubar:setTitle(hs.styledtext.new("额度") .. hs.styledtext.new("!", { color = color }))
		else
			menubar:setTitle("额度")
		end
	end

	local function publish(source, result)
		local record = data[source.id] or {}
		if result.windows then
			record = result
		else
			if source.slash == "usage" then
				local replaced = (result.pane ~= nil and record.pane ~= result.pane)
				local unknown = result.started and (not result.account or result.account ~= record.account)
				-- A retained snapshot keeps the alias verified when it was read.
				if replaced or unknown or result.identityUncertain or not record.windows then record = result end
			end
			record.error = result.error
		end
		data[source.id] = record
		updateTitle()
	end

	local function stopTimer()
		if M.timer then
			M.timer:stop()
			M.timer = nil
		end
	end

	local function refresh()
		if refreshing or stopped then return end
		stopTimer()
		refreshing = true
		local completed = {}
		local started = rex.refresh(function(source, result)
			if stopped then return end
			completed[source.id] = true
			publish(source, result)
		end, function(failure)
			if stopped then return end
			if failure then
				for _, source in ipairs(rex.sources) do
					if not completed[source.id] then publish(source, { error = failure }) end
				end
			end
			refreshing = false
			M.timer = hs.timer.doAfter(refreshInterval, function()
				M.timer = nil
				refresh()
			end)
		end)
		if not started then
			refreshing = false
			return
		end
	end

	menubar:setMenu(function()
		local rows = {}
		local function info(title) return { title = title, disabled = true } end
		local labels, counts = {}, {}
		for _, source in ipairs(rex.sources) do
			if source.slash == "usage" then
				local record = data[source.id] or {}
				local label = agyLabels[record.account] or "AGY"
				labels[source.id] = label
				counts[label] = (counts[label] or 0) + 1
			end
		end
		for _, source in ipairs(rex.sources) do
			local record = data[source.id] or {}
			local label = labels[source.id] or source.label
			if counts[label] and counts[label] > 1 then label = label .. "（" .. source.location .. "）" end
			local overview = summary(record)
			local stale = isStale(record)
			if overview then
				local details = {}
				for _, window in ipairs(record.windows) do
					details[#details + 1] = info(window.label .. " · 剩余 " .. percent(window.remaining)
						.. (window.reset and " · " .. window.reset or ""))
				end
				details[#details + 1] = info("上次读取 " .. os.date("%m-%d %H:%M", record.checkedAt))
				if stale then
					local status = record.error or "数据已过期"
					if record.error and source.slash == "usage" then status = "数据已过期 · " .. status end
					details[#details + 1] = info(status)
				end
				rows[#rows + 1] = { title = label .. " · " .. (stale and "~" or "") .. overview, menu = details }
			else
				rows[#rows + 1] = info(label .. " · " .. (record.error or "正在读取"))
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
		rows[#rows + 1] = { title = refreshing and "正在刷新…" or "刷新额度", disabled = refreshing, fn = refresh }
		return rows
	end)

	local previousShutdown = hs.shutdownCallback
	local function shutdown()
		M.stop()
		if previousShutdown then previousShutdown() end
	end
	function M.stop()
		if stopped then return end
		stopped = true
		stopTimer()
		rex.cancel()
		menubar:delete()
		M.menubar = nil
		if hs.shutdownCallback == shutdown then hs.shutdownCallback = previousShutdown end
	end
	hs.shutdownCallback = shutdown
	refresh()
end

return M

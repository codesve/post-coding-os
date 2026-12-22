-- Run from the L2-hammerspoon directory: lua tests/test_quota_menubar.lua
package.path = "hammerspoon/?.lua;" .. package.path
local now = 1800000000
os.time = function() return now end
local envRemote = "fixture-host"
local realGetenv = os.getenv
os.getenv = function(name)
	if name == "QUOTA_REMOTE_HOST" then return envRemote end
	return realGetenv and realGetenv(name)
end
local bar, saved, opened, logs = {}, {}, {}, {}
local previous = print
print = function(message)
	assert(not message:find("PRIVATE", 1, true))
	logs[#logs + 1] = message
end
local running, callbacks, timers = {}, {}, {}
local weak = setmetatable({}, { __mode = "k" })
local created, cleared, terminated, deleted, shutdowns = 0, 0, 0, 0, 0
local fail, wake
local function mayFailCleanup()
	if fail == "cleanup" then error("simulated native cleanup error") end
end
local function prior() shutdowns = shutdowns + 1 end
function bar:setMenu(fn) self.menu = fn end
function bar:setTooltip(s) self.tip = s end
function bar:setTitle(s) self.title = s end
function bar:delete() self.menu = nil; deleted = deleted + 1; mayFailCleanup() end

hs = {
	configdir = "/fixture",
	shutdownCallback = prior,
	caffeinate = { watcher = { systemDidWake = 1, new = function(cb)
		local watcher = { start = function() wake = cb end, stop = function() wake = nil; mayFailCleanup() end }
		weak[watcher] = true
		return watcher
	end } },
	settings = {
		get = function(k) return saved[k] end,
		set = function(k, v)
			if k:match("^quotaSnapshot%.") then
				if fail == "storage" then error("PRIVATE") end
			else
				assert(not v.account and not v.windows)
			end
			saved[k] = v
		end,
		clear = function(k) saved[k] = nil end,
	},
	fs = { attributes = function() return "file" end },
	menubar = { new = function() return bar end },
	styledtext = { new = function(s) return s end },
	urlevent = { openURL = function(s) opened[#opened + 1] = s end },
	json = { decode = function(v) if v == "PRIVATE" then error(v) end; return v end },
	timer = { doAfter = function(delay, cb)
		local timer = { at = now + delay, cb = cb }
		function timer:stop() timers[self] = nil; mayFailCleanup() end
		timers[timer], weak[timer] = true, true
		return timer
	end },
	task = { new = function(path, cb, args)
		assert(path == "/usr/bin/python3" and args[3] == "/fixture/quota_provider.py")
		local id = args[4]
		assert(not running[id], "concurrent query")
		if fail == "new" then return nil end
		created = created + 1
		local handle = { serial = created }
		weak[handle], callbacks[created] = true, cb
		function handle:start()
			for i = 1, math.huge do
				local name, value = debug.getupvalue(cb, i)
				if not name then break end
				assert(value ~= self, "callback captured task")
			end
			if fail == "start" then return false end
			running[id] = self
			return self
		end
		function handle:setCallback(fn)
			assert(fn == nil and callbacks[self.serial])
			callbacks[self.serial] = nil
			cleared = cleared + 1
		end
		function handle:terminate()
			assert(not callbacks[self.serial] and running[id] == self)
			terminated = terminated + 1
			running[id] = nil
		end
		return handle
	end },
}

local function tick(delay)
	now = now + delay
	local due = {}
	for timer in pairs(timers) do
		if timer.at <= now then due[#due + 1] = timer end
	end
	for _, timer in ipairs(due) do
		if timers[timer] then timer:stop(); timer.cb() end
	end
end

local function finish(id, result, code)
	local task = assert(running[id], id)
	running[id] = nil
	callbacks[task.serial](code or 0, result, "PRIVATE")
	assert(not callbacks[task.serial])
end
local function good(account, left)
	return { account = account, windows = {
		{ kind = "weekly", remaining = left or 45, reset = now + 5000, group = "gemini" },
		{ kind = "session", remaining = 69, group = "gemini" },
		{ kind = "session", remaining = 53, group = "third" },
	} }
end
local function success()
	finish("codex", good())
	finish("agy", good("G1"))
	finish("remote", good("B1"))
	finish("opencode", { windows = {
		{ kind = "session", remaining = 75, reset = now + 5000 },
		{ kind = "weekly", remaining = 60, reset = now + 10000 },
		{ kind = "monthly", remaining = 40, reset = now + 20000 },
	} })
end
local function menu()
	local rows = bar.menu()
	for i, alias in ipairs({ "A1", "B1", "G1" }) do
		assert(rows[i + 1].title:find("^AGY " .. alias), "missing fixed slot " .. alias)
	end
	assert(rows[5].title:find("^OpenCode Go"), "missing OpenCode Go slot")
	return rows
end
local function manual()
	local rows = menu()
	rows[#rows].fn()
end
local quota = require("quota_menubar")
local function shutdown()
	hs.shutdownCallback()
	assert(hs.shutdownCallback == prior and deleted == shutdowns and not quota.menubar and not wake)
	assert(not next(timers) and not next(running) and not next(callbacks) and cleared == created)
	collectgarbage("collect")
	collectgarbage("collect")
	assert(not next(weak), "a task or timer survived GC")
end

quota.init()
quota.init()
manual()
assert(created == 4 and menu()[#menu()].disabled)
finish("codex", good(nil, 5))
assert(bar.title == "额度!" and bar.menu()[1].title == "本机 Codex · 5h 53% / 周 5%")
assert(bar.menu()[1].menu[1].title:find("重置"))
local first = good("A1", 1)
first.extra, first.windows[1].extra, first.windows[2].group = "PRIVATE", "PRIVATE", "PRIVATE"
finish("agy", first)
finish("remote", good("B1"))
finish("opencode", { windows = {
	{ kind = "session", remaining = 75, reset = now + 5000 },
	{ kind = "weekly", remaining = 60, reset = now + 10000 },
	{ kind = "monthly", remaining = 40, reset = now + 20000 },
} })
local stored = saved["quotaSnapshot.A1"]
assert(stored.source == "agy" and stored.checkedAt == now and stored.windows[1].remaining == 1)
assert(not stored.account and not stored.extra and not stored.windows[1].extra and not stored.windows[2].group)
assert(stored.windows[1].reset == now + 5000 and stored.windows[3].group == "third")
first.windows[1].remaining = 2
assert(stored.windows[1].remaining == 1, "must copy the snapshot")
assert(menu()[4].title == "AGY G1 · — 未登录（暂无缓存）")
assert(menu()[5].title == "OpenCode Go · 5h 75% / 周 60% / 月 40%")
assert(menu()[5].menu[1].title:find("重置"))
assert(saved["quotaSnapshot.opencode"].source == "opencode")
for index = 7, 10 do
	for _, link in ipairs(bar.menu()[index].menu) do link.fn() end
end
assert(#opened == 11 and opened[1] == "https://platform.deepseek.com/usage")
assert(opened[10] == "https://aistudio.google.com/apikey")
assert(opened[11] == "https://opencode.ai/console/go")
tick(899)
assert(not next(running))
tick(1)
finish("agy", good("G1", 3))
finish("remote", good("G1", 66))
finish("codex", good())
finish("opencode", { windows = {
	{ kind = "session", remaining = 75 },
	{ kind = "weekly", remaining = 60 },
	{ kind = "monthly", remaining = 40 },
} })
assert(menu()[4].title:find("G1（Remote Host）") and menu()[4].title:find("周 66%%"))
assert(menu()[6].title == "-" and saved["quotaSnapshot.G1"].source == "remote")
assert(menu()[2].title:find("周 1%% · 未登录（缓存） · 本机"))
assert(menu()[2].menu[4].title:find(os.date("%Y-%m-%d %H:%M:%S", stored.checkedAt), 1, true))
assert(menu()[2].menu[1].title:find("重置") and menu()[2].menu[3].title:find("Claude / GPT"))
assert(bar.title == "额度", "inactive or superseded low usage must not alert")
manual()
finish("remote", good("G1", 4))
assert(bar.title == "额度!")
now = now + 1
finish("agy", good("G1", 79))
finish("codex", good())
finish("opencode", { windows = {
	{ kind = "session", remaining = 75 },
	{ kind = "weekly", remaining = 60 },
	{ kind = "monthly", remaining = 40 },
} })
assert(menu()[4].title:find("G1（本机）") and menu()[4].title:find("周 79%%"))
assert(saved["quotaSnapshot.G1"].source == "agy" and saved["quotaSnapshot.G1"].checkedAt == now)
assert(bar.title == "额度")
now = now + 1100
wake(1)
assert(bar.title == "额度 ⚠" and not next(running))
tick(0)
assert(bar.title == "额度 ⚠" and bar.tip:find("数据已过期"))
success()
assert(bar.title == "额度")
manual()
finish("codex", { error = "denied" })
finish("agy", { error = "denied" })
finish("remote", { error = "version" })
finish("opencode", { error = "denied" })
assert(bar.title == "额度 ⚠" and bar.tip:find("下次重试") and bar.tip:find("上次成功"))
assert(bar.menu()[1].title:find("~5h") and not bar.menu()[2].title:find("G1"))
assert(menu()[5].title:find("未登录（缓存） · 本机", 1, true))
assert(menu()[6].title:find("本机 AGY") and menu()[6].menu[1].title:find("暂停"))
assert(menu()[7].title:find("Remote Host AGY") and bar.tip:find("1.5.30", 1, true))
assert(menu()[4].title:find("登录待确认（缓存）") and saved["quotaSnapshot.A1"] == stored)
tick(29)
assert(not next(running))
tick(1)
finish("codex", { error = "denied" })
tick(59)
assert(not next(running))
tick(1)
finish("codex", { error = "denied" })
tick(3600)
assert(not next(running) and not next(timers))
shutdown()
quota.init()
assert(not next(running) and bar.tip:find("暂停"))
manual()
success()
assert(not saved["quotaRetry.agy"] and not saved["quotaRetry.codex"]
	and not saved["quotaRetry.remote"] and not saved["quotaRetry.opencode"])
assert(menu()[2].title:find("未登录（缓存）") and bar.title == "额度")
shutdown()
package.loaded.quota_menubar = nil
quota = require("quota_menubar")
quota.init()
assert(menu()[2].title:find("周 1%%") and menu()[2].title:find("登录待确认（缓存）"))
assert(menu()[5].title:find("5h 75%% / 周 60%% / 月 40%%") and menu()[5].title:find("登录待确认（缓存）"))
assert(bar.title == "额度", "restored cache is never live")
finish("codex", good())
finish("agy", good("PRIVATE", 5))
finish("remote", good())
finish("opencode", { windows = {
	{ kind = "session", remaining = 75 },
	{ kind = "weekly", remaining = 60 },
	{ kind = "monthly", remaining = 40 },
} })
assert(menu()[6].title:find("本机 AGY") and menu()[7].title:find("Remote Host AGY"))
assert(not bar.tip:find("PRIVATE") and bar.title == "额度!")
for k in pairs(saved) do
	assert(k == "quotaSnapshot.A1" or k == "quotaSnapshot.B1" or k == "quotaSnapshot.G1"
		or k == "quotaSnapshot.opencode")
end
manual()
finish("codex", good())
finish("agy", { error = "cancelled" })
finish("remote", good("B1"))
finish("opencode", { windows = {
	{ kind = "session", remaining = 75 },
	{ kind = "weekly", remaining = 60 },
	{ kind = "monthly", remaining = 40 },
} })
assert(bar.title == "额度 ⚠" and menu()[6].title:find("查询已取消"))
tick(30)
finish("agy", good("G1"))
assert(bar.title == "额度" and not saved["quotaRetry.agy"])

manual()
finish("codex", good())
finish("remote", good())
finish("opencode", { error = "PRIVATE" })
finish("agy", "PRIVATE")
assert(bar.tip:find("格式异常") and not bar.tip:find("PRIVATE"))
assert(menu()[5].title:find("查询失败（缓存） · 本机", 1, true))
for _, delay in ipairs({ 30, 60, 120, 240 }) do
	tick(delay)
	finish("agy", { error = "PRIVATE" })
	finish("opencode", { error = "rpc" })
end
assert(saved["quotaRetry.agy"].hold and saved["quotaRetry.opencode"].hold and bar.tip:find("暂停") and #logs > 5)
manual()
success()
manual()
local late = callbacks[running.codex.serial]
tick(50)
assert(terminated == 2 and bar.tip:find("读取超时"))
finish("agy", { windows = { { kind = "weekly", remaining = 110 } } })
finish("remote", nil, 1)
assert(bar.tip:find("格式异常") and bar.tip:find("异常退出"))
manual()
late(0, good())
assert(running.codex and bar.tip:find("读取超时"))
success()
manual()
late = callbacks[running.remote.serial]
shutdown()
assert(terminated == 6)
late(0, good())
assert(not next(timers))
for _, failure in ipairs({ "new", "start" }) do
	fail, saved = failure, {}
	quota.init()
	assert(bar.tip:find("启动失败") and not next(running))
	shutdown()
end

fail, saved = nil, {}
saved["quotaSnapshot.G1"] = { checkedAt = now, source = "remote", windows = { { remaining = 200 } } }
quota.init()
assert(menu()[4].title:find("暂无缓存"))
fail = "storage"
success()
assert(bar.title == "额度" and menu()[4].title:find("G1（本机）") and next(timers))
manual()
finish("codex", good())
fail = "cleanup"
shutdown()
assert(terminated == 9)
fail, saved = nil, {}
for _ = 1, 50 do
	quota.init()
	success()
	shutdown()
end
assert(created > 200 and cleared == created)

-- AGY main rows and low-quota alerts only summarize Gemini groups.
fail, saved = nil, {}
quota.init()
finish("codex", { windows = { { kind = "weekly", remaining = 50 } } })
finish("agy", { account = "G1", windows = {
	{ kind = "session", remaining = 86, group = "gemini" },
	{ kind = "weekly", remaining = 85, group = "gemini" },
	{ kind = "weekly", remaining = 0, group = "third" },
} })
finish("remote", { windows = { { kind = "weekly", remaining = 0, group = "third" } } })
finish("opencode", { windows = {
	{ kind = "session", remaining = 75 },
	{ kind = "weekly", remaining = 60 },
	{ kind = "monthly", remaining = 40 },
} })
assert(bar.title == "额度", "Claude / GPT low quota must not trigger !")
local rows = menu()
assert(rows[4].title:find("G1（本机）") and rows[4].title:find("5h 86% / 周 85%", 1, true))
local seen_third = false
for _, item in ipairs(rows[4].menu) do
	if item.title:find("Claude / GPT · 每周 · 剩余 0%", 1, true) then seen_third = true end
end
assert(seen_third, "submenu must keep Claude / GPT details")
assert(rows[6].title:find("5h — / 周 —", 1, true), "AGY without Gemini windows must not fall back")

manual()
finish("codex", { windows = { { kind = "weekly", remaining = 5 } } })
finish("agy", good("G1"))
finish("remote", good("B1"))
finish("opencode", { windows = { { kind = "monthly", remaining = 40 } } })
assert(bar.title == "额度!", "Codex low quota still triggers !")

manual()
finish("codex", { windows = { { kind = "weekly", remaining = 50 } } })
finish("agy", { account = "G1", windows = {
	{ kind = "session", remaining = 86, group = "gemini" },
	{ kind = "weekly", remaining = 10, group = "gemini" },
	{ kind = "weekly", remaining = 100, group = "third" },
} })
finish("remote", { windows = { { kind = "weekly", remaining = 100, group = "gemini" } } })
finish("opencode", { windows = { { kind = "monthly", remaining = 40 } } })
assert(bar.title == "额度!", "Gemini low quota still triggers !")

manual()
finish("codex", { windows = { { kind = "weekly", remaining = 50 } } })
finish("agy", { account = "G1", windows = {
	{ kind = "session", remaining = 86, group = "gemini" },
	{ kind = "weekly", remaining = 0, group = "third" },
} })
finish("remote", { windows = { { kind = "weekly", remaining = 100, group = "gemini" } } })
finish("opencode", { windows = { { kind = "monthly", remaining = 40 } } })
assert(bar.title == "额度", "missing Gemini weekly must not use Claude / GPT")
rows = menu()
assert(rows[4].title:find("5h 86% / 周 —", 1, true) and not rows[4].title:find("0%", 1, true))
seen_third = false
for _, item in ipairs(rows[4].menu) do
	if item.title:find("Claude / GPT · 每周 · 剩余 0%", 1, true) then seen_third = true end
end
assert(seen_third)
shutdown()

-- Cached low Gemini/OpenCode snapshots remain informative without alerting (even past staleAfter).
fail, saved = nil, {}
saved["quotaSnapshot.G1"] = { source = "agy", checkedAt = now - 2000, windows = {
	{ kind = "session", remaining = 1, group = "Gemini" },
	{ kind = "weekly", remaining = 0, group = "Gemini Models" },
	{ kind = "weekly", remaining = 100, group = "third" },
} }
saved["quotaSnapshot.opencode"] = { source = "opencode", checkedAt = now - 2000, windows = {
	{ kind = "session", remaining = 2 },
	{ kind = "weekly", remaining = 10 },
	{ kind = "monthly", remaining = 50 },
} }
quota.init()
rows = menu()
assert(rows[4].title:find("5h 1% / 周 0%", 1, true) and rows[4].title:find("缓存", 1, true))
assert(rows[5].title:find("5h 2% / 周 10% / 月 50%", 1, true) and rows[5].title:find("缓存", 1, true))
assert(bar.title == "额度", "cached low Gemini or OpenCode must not trigger ! or ⚠")
shutdown()

-- Restart with saved OpenCode snapshot and persisted error uses snapshot time (never "暂无") and warns.
fail, saved = nil, {}
local savedAt = now - 3600
saved["quotaSnapshot.opencode"] = { source = "opencode", checkedAt = savedAt, windows = {
	{ kind = "session", remaining = 80 },
	{ kind = "weekly", remaining = 55 },
	{ kind = "monthly", remaining = 35 },
} }
saved["quotaRetry.opencode"] = { failures = 1, refusals = 1, error = "denied", hold = true, nextAt = now + 30 }
quota.init()
finish("codex", { windows = { { kind = "weekly", remaining = 50 } } })
finish("agy", good("G1"))
finish("remote", good("B1"))
rows = menu()
assert(bar.title == "额度 ⚠", "persisted OpenCode failure must warn")
local expectedTime = os.date("%m-%d %H:%M:%S", savedAt)
local ocSubmenu = rows[5].menu
local ocLast = ocSubmenu[#ocSubmenu].title
assert(ocLast:find(expectedTime, 1, true) and not ocLast:find("暂无", 1, true), "submenu must use snapshot timestamp")
assert(not bar.tip:match("OpenCode Go[^\n]*暂无"), "tooltip must use snapshot timestamp")
assert(rows[2].title:find("未登录（暂无缓存）", 1, true), "OpenCode failure must not mark AGY uncertain")
shutdown()

-- OpenCode Go entitlement/no-cache failure holds without corrupting AGY confirmation.
fail, saved = nil, {}
quota.init()
finish("codex", { windows = { { kind = "weekly", remaining = 50 } } })
finish("agy", good("G1"))
finish("remote", good("B1"))
finish("opencode", { error = "entitlement" })
rows = menu()
assert(saved["quotaRetry.opencode"].hold and not saved["quotaSnapshot.opencode"])
assert(rows[5].title:find("未订阅 OpenCode Go", 1, true))
assert(rows[2].title:find("未登录（暂无缓存）", 1, true), "OpenCode failure must not mark AGY uncertain")
assert(bar.title == "额度 ⚠")
manual()
finish("codex", { windows = { { kind = "weekly", remaining = 50 } } })
finish("agy", good("G1"))
finish("remote", good("B1"))
finish("opencode", { windows = {
	{ kind = "session", remaining = 10 },
	{ kind = "weekly", remaining = 55 },
	{ kind = "monthly", remaining = 35 },
} })
assert(bar.title == "额度!", "live OpenCode low quota triggers !")
assert(not saved["quotaRetry.opencode"] and saved["quotaSnapshot.opencode"].source == "opencode")
shutdown()

-- Remote probing is disabled by default until QUOTA_REMOTE_HOST is configured.
envRemote = ""
fail, saved = nil, {}
package.loaded.quota_menubar = nil
quota = require("quota_menubar")
local before = created
quota.init()
assert(created == before + 3 and not running.remote)
assert(bar.tip:find("本机 Codex", 1, true) and bar.tip:find("本机 AGY", 1, true))
assert(not bar.tip:find("Remote Host", 1, true))
for _, row in ipairs(menu()) do
	assert(not row.title:find("Remote Host", 1, true))
end
finish("codex", good())
finish("agy", good("G1"))
assert(not saved["quotaRetry.remote"])
shutdown()
previous("quota: independent scheduling, hold, menu, stale, shutdown and GC passed")

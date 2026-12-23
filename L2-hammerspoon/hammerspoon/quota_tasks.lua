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

local M = {}
local jobs = {}
local python = "/usr/bin/python3"
local deadlines = { codex = 50, agy = 55, remote = 110, opencode = 45 }

local function finish(token, reason, code, stdout)
	local job = jobs[token]
	if not job then return end
	jobs[token] = nil
	if job.timer then pcall(job.timer.stop, job.timer) end
	if reason == "launch" then
		releaseFailedTask(job.task)
	else
		clearTaskCallback(job.task)
		if reason then pcall(job.task.terminate, job.task) end
	end
	if reason == "cancel" then return end
	if reason then return job.done({ error = reason }) end
	if code ~= 0 then return job.done({ error = "exit" }) end
	local ok, result = pcall(hs.json.decode, stdout)
	if not ok or type(result) ~= "table" then result = { error = "schema" } end
	job.done(result)
end

function M.run(source, done)
	local script = hs.configdir .. "/quota_provider.py"
	if not isExecutableFile(python) or hs.fs.attributes(script, "mode") ~= "file" then
		return done({ error = "missing" })
	end
	-- Only the token identifies this launch. Neither callback closes over the task.
	local token = {}
	local ok, task = pcall(hs.task.new, python, function(code, stdout)
		finish(token, nil, code, stdout)
	end, { "-I", "-B", script, source })
	if not ok or not task then return done({ error = "launch" }) end
	local job = { task = task, done = done }
	jobs[token] = job
	local started, result = pcall(task.start, task)
	if not started or not result then return finish(token, "launch") end
	if jobs[token] then
		job.timer = hs.timer.doAfter(deadlines[source], function() finish(token, "timeout") end)
	end
end

function M.cancel()
	for token in pairs(jobs) do pcall(finish, token, "cancel") end
end

return M

-- Run from the L2-hammerspoon directory: lua tests/test_orca_bots.lua
local source = "hammerspoon/orca_bots.lua"
local MOCK_ORCA_CLI = "/Applications/Orca.app/Contents/Resources/bin/orca"
local function contains(values, target)
	for _, value in ipairs(values) do
		if value == target then return true end
	end
	return false
end

local function fixture(startInOrca, options)
	options = options or {}
	local s = { keys = {}, timers = {}, presses = {}, events = {}, alerts = {}, delivered = {},
		now = 0, restores = 0, maccyApps = {}, appWatchers = {}, windowWatchers = {},
		appWatcherRegistry = {}, windowWatcherRegistry = {},
		appWatcherActive = 0, windowWatcherActive = 0,
		appWatcherStarts = {}, createdWatchers = {}, stops = {}, eventQueue = {},
		taskHandles = {}, tasks = {}, jsonMap = {}, nextJson = 0,
		orcaWindowWatchers = {}, orcaWindowWatcherActive = 0,
		orcaAppWatchers = {}, orcaAppWatcherActive = 0,
		cliMode = "file", cliPermissions = "rwxr-xr-x",
		expectedCliPath = options.expectedCliPath or MOCK_ORCA_CLI,
		inheritedEnv = { PATH = "/usr/bin:/bin:/usr/sbin:/sbin", HOME = "/tmp/hammerspoon-test" },
		nextWindowId = 1000 }

	function s:json(value)
		self.nextJson = self.nextJson + 1
		local raw = "__json_" .. self.nextJson
		self.jsonMap[raw] = value
		return raw
	end
	local orca, other = {}, {}
	function orca.bundleID() return "com.stablyai.orca" end
	function other.bundleID() return "com.example.other" end
	function orca.pid() return 100 end
	function other.pid() return 101 end
	function orca:isFrontmost() return s.front == self end
	function orca.focusedWindow()
		if s.focusedWindowError then error("focusedWindow failed") end
		if s.focusedWindowNil then return nil end
		return s.window
	end
	function orca:newWatcher(callback)
		local watcher = { app = self, callback = callback, started = false, stopped = false }
		function watcher:start(events)
			if self.stopped then return false end
			assert(not self.started)
			self.started = true
			self.events = events
			s.orcaAppWatchers[#s.orcaAppWatchers + 1] = self
			s.orcaAppWatcherActive = s.orcaAppWatcherActive + 1
			return self
		end
		function watcher:stop()
			if not self.stopped then
				self.stopped = true
				if self.started then
					s.orcaAppWatcherActive = math.max(0, s.orcaAppWatcherActive - 1)
				end
			end
			return self
		end
		return watcher
	end
	s.orca, s.other = orca, other
	s.front = startInOrca and orca or other
	s.pointer = { x = 900, y = 700 }

	local function newMaccyApp(pid)
		local app = { _pid = pid, _windows = {} }
		function app:bundleID()
			if self._bundleError then error("bundle id unavailable") end
			return "org.p0deje.Maccy"
		end
		function app:pid() return self._pid end
		function app:allWindows() return self._windows end
		function app:newWatcher(callback)
			local watcher = { app = self, callback = callback, started = false, stopped = false }
			function watcher:start(events)
				s.appWatcherStarts[#s.appWatcherStarts + 1] = { watcher = self, time = s.now }
				if s.appWatcherStartError then error("app watcher start failed") end
				assert(not self.started, "app watcher already started")
				self.started, self.events = true, events
				self.app._watcher = self
				s.appWatchers[#s.appWatchers + 1] = self
				s.appWatcherRegistry[self] = true
				s.appWatcherActive = s.appWatcherActive + 1
				return self
			end
			function watcher:stop()
				if not self.stopped then
					self.stopped = true
					if self.started and s.appWatcherRegistry[self] then
						s.appWatcherRegistry[self] = nil
						s.appWatcherActive = s.appWatcherActive - 1
					end
					s.stops[#s.stops + 1] = self
				end
				return self
			end
			s.createdWatchers[#s.createdWatchers + 1] = watcher
			return watcher
		end
		return app
	end

	s.maccy = newMaccyApp(200)
	s.maccyApps = { s.maccy }
	s.maccyWindows = {}

	local function maccyWindow(opts)
		opts = opts or {}
		local app = opts.app or s.maccy
		s.nextWindowId = s.nextWindowId + 1
		local standard = opts.standard == true
		local window = {
			app = app,
			visible = opts.visible ~= false,
			standard = standard,
			roleName = opts.role or "AXWindow",
			subroleName = opts.subrole or (standard and "AXStandardWindow" or "AXSystemDialog"),
			idValue = opts.id or s.nextWindowId,
			opts = opts,
		}
		function window:application() return self.app end
		function window:id() return self.idValue end
		function window:isVisible()
			if self.opts.visibleError then error("visibility failed") end
			return self.visible
		end
		function window:isStandard()
			if self.opts.standardError then error("standard query failed") end
			return self.standard
		end
		function window:role()
			if self.opts.roleError then error("role query failed") end
			return self.roleName
		end
		function window:subrole()
			if self.opts.subroleError then error("subrole query failed") end
			return self.subroleName
		end
		function window:newWatcher(callback)
			local watcher = { window = self, callback = callback, started = false, stopped = false }
			function watcher:start(events)
				if s.windowWatcherStartError then error("window watcher start failed") end
				assert(not self.started, "window watcher already started")
				self.started, self.events = true, events
				s.windowWatchers[#s.windowWatchers + 1] = self
				s.windowWatcherRegistry[self] = true
				s.windowWatcherActive = s.windowWatcherActive + 1
				return self
			end
			function watcher:stop()
				if not self.stopped then
					self.stopped = true
					if self.started and s.windowWatcherRegistry[self] then
						s.windowWatcherRegistry[self] = nil
						s.windowWatcherActive = s.windowWatcherActive - 1
					end
					s.stops[#s.stops + 1] = self
				end
				return self
			end
			s.createdWatchers[#s.createdWatchers + 1] = watcher
			return watcher
		end
		return window
	end

	local function node(role, attrs)
		local element = { attrs = attrs or {}, valid = true }
		element.attrs.AXRole = role
		function element:attributeValue(key)
			if self.readError == key then error("AX query failed") end
			if self.readFailure == key then return nil, "Messaging failed" end
			return self.attrs[key]
		end
		function element:isValid() return self.valid end
		function element:actionNames() return self.actions or {} end
		function element:performAction(action)
			assert(action == "AXPress" and self.valid)
			s.presses[#s.presses + 1] = self
			if s.pressMode == "fails" then return nil end
			if s.pressMode ~= "no-op" then s:select(self) end
			return self
		end
		return element
	end

	s.axApp = node("AXApplication", { AXFocusedUIElement = node("AXTextArea") })

	function s:select(row)
		for _, bot in ipairs(self.bots) do
			bot.attrs.AXDOMClassList = bot == row and { self.rowClass }
				or { self.rowClass, "worktree-sidebar-card-hover" }
		end
		self.active = row
	end

	function s:layout(entries)
		local window = self.window
		local x, y = window.rect.x + 40, window.rect.y + 120
		for i, row in ipairs(entries) do
			row.attrs.AXFrame = { x = x + 8, y = y + 48 * (i - 1), w = 250, h = 48 }
		end
		self.list.attrs.AXFrame = { x = x, y = y, w = 276, h = math.max(4, #entries * 48 + 4) }
		self.list.attrs.AXChildren = entries
	end

	function s:setWindow(id)
		local axWindow = node("AXWindow")
		local window = { rect = { x = 0, y = 30, w = 1200, h = 800 }, ax = axWindow }
		function window.frame() return window.rect end
		function window.id() return id end
		function window.isStandard() return true end
		function window:newWatcher(callback)
			local watcher = { window = self, callback = callback, started = false, stopped = false }
			function watcher:start(events)
				assert(not self.started)
				self.started = true
				self.events = events
				s.orcaWindowWatchers[#s.orcaWindowWatchers + 1] = self
				s.orcaWindowWatcherActive = s.orcaWindowWatcherActive + 1
				return self
			end
			function watcher:stop()
				if not self.stopped then
					self.stopped = true
					if self.started then
						s.orcaWindowWatcherActive = math.max(0, s.orcaWindowWatcherActive - 1)
					end
				end
				return self
			end
			return watcher
		end
		self.window = window
		self.section = node("AXGroup")
		self.list = node("AXGroup", {
			AXDOMClassList = { "bot-sidebar-scrollbar", "relative" },
			AXParent = self.section,
			AXWindow = axWindow,
		})
		local searchResults = node("AXGroup", { AXDOMClassList = { "bot-sidebar-scrollbar" } })
		self.tabGroup = node("AXGroup", {
			AXDOMClassList = { "group/tab-group" },
			AXParent = axWindow,
			AXWindow = axWindow,
		})
		self.homeTab = node("AXButton", {
			AXDOMClassList = { "bg-pill-active-bg" },
			AXTitle = "Home",
			AXParent = self.tabGroup,
			AXWindow = axWindow,
		})
		self.tabGroup.attrs.AXChildren = { self.homeTab }
		axWindow.attrs.AXChildren = { searchResults, self.section, self.tabGroup }
		self.section.attrs.AXChildren = { self.list }
		self.bots = {}
		for i = 1, 9 do
			local row = node("AXGroup", { AXEnabled = true, AXSelected = false, AXWindow = axWindow })
			row.actions = { "AXPress" }
			row.label = node("AXStaticText", {
				AXValue = "Unread: 1",
				AXWindow = axWindow,
				AXParent = row,
			})
			row.nameText = node("AXStaticText", {
				AXValue = "Bot " .. i,
				AXWindow = axWindow,
				AXParent = row,
			})
			row.attrs.AXChildren = { row.label, row.nameText }
			self.bots[i] = row
		end
		self:layout(self.bots)
		self:select(nil)
	end

	function s:setBotName(index, name)
		local row = self.bots[index]
		row.nameText.attrs.AXValue = name
	end

	function s:setBotHost(index, host)
		local row = self.bots[index]
		row.attrs.AXChildren = row.attrs.AXChildren or {}
		if row.hostImage then
			for i, child in ipairs(row.attrs.AXChildren) do
				if child == row.hostImage then table.remove(row.attrs.AXChildren, i) break end
			end
			row.hostImage = nil
		end
		if host then
			local image = node("AXImage", {
				AXDescription = "Runs on " .. host,
				AXParent = row,
				AXWindow = self.window.ax,
			})
			row.hostImage = image
			table.insert(row.attrs.AXChildren, image)
		end
	end

	function s:addWindowChild(element)
		self.window.ax.attrs.AXChildren[#self.window.ax.attrs.AXChildren + 1] = element
	end

	function s:addTab(element)
		element.attrs.AXParent = self.tabGroup
		element.attrs.AXWindow = self.window.ax
		self.tabGroup.attrs.AXChildren[#self.tabGroup.attrs.AXChildren + 1] = element
	end

	function s:dispatchOrcaWindowEvent(event)
		for _, watcher in ipairs(self.orcaWindowWatchers) do
			if watcher.started and not watcher.stopped then
				watcher.callback(self.window, event, watcher)
			end
		end
	end

	function s:dispatchOrcaAppEvent(event)
		for _, watcher in ipairs(self.orcaAppWatchers) do
			if watcher.started and not watcher.stopped then
				watcher.callback(self.orca, event, watcher)
			end
		end
	end

	function s:hitAt(point)
		if self.hitOverride then return self.hitOverride(point) end
		for _, row in ipairs(self.list.attrs.AXChildren) do
			local f = row.attrs.AXFrame
			if point.x >= f.x and point.x < f.x + f.w and point.y >= f.y and point.y < f.y + f.h then
				return row.label
			end
		end
	end

	local watcher = { activated = 1, deactivated = 2, launched = 3, terminated = 4 }
	function watcher.new(callback)
		s.watch = callback
		local globalWatcher = { started = false, stopped = false }
		function globalWatcher:start() self.started = true; s.watching = true end
		function globalWatcher:stop() self.stopped = true end
		s.globalWatcher = globalWatcher
		return globalWatcher
	end
	local mock = {
		application = {
			watcher = watcher,
			frontmostApplication = function() return s.front end,
			applicationsForBundleID = function(id)
				if s.applicationsError then error("application query failed") end
				if id == "org.p0deje.Maccy" then
					local apps = {}
					for _, app in ipairs(s.maccyApps) do apps[#apps + 1] = app end
					return apps
				end
				return {}
			end,
		},
		axuielement = {
			applicationElement = function(app)
				assert(app == orca)
				return s.axApp
			end,
			windowElement = function(window) return window.ax end,
			systemElementAtPosition = function(point) return s:hitAt(point) end,
		},
		fnutils = { contains = contains },
		hotkey = { new = function(mods, key, callback)
			assert(not s.keys[key], "duplicate hotkey: " .. tostring(key))
			local validMods = (#mods == 1 and mods[1] == "cmd")
				or (#mods == 2 and mods[1] == "cmd" and mods[2] == "alt")
			assert(validMods, "unexpected hotkey modifiers")
			local binding = { callback = callback, mods = mods, key = key }
			function binding:enable() self.enabled = true end
			function binding:disable() self.enabled = false end
			function binding:delete() self.deleted = true end
			s.keys[key] = binding
			return binding
		end },
		timer = {
			absoluteTime = function() return s.now end,
			doAfter = function(delay, callback)
				if s.timerCreateErrorDelay == delay then error("timer create failed") end
				local timer = { callback = callback, due = s.now + delay * 1e9 }
				function timer:stop() self.stopped = true end
				s.timers[#s.timers + 1] = timer
				return timer
			end,
		},
		mouse = { absolutePosition = function(point)
			if point then s.pointer, s.restores = point, s.restores + 1 end
			return s.pointer
		end },
		alert = { show = function(message) s.alerts[#s.alerts + 1] = message end },
		fs = { attributes = function(path, attribute)
			local cliPath = s.cliPathOverride or MOCK_ORCA_CLI
			if path ~= cliPath then return nil end
			if s.cliMissing then return nil end
			if attribute == "mode" then return s.cliMode end
			if attribute == "permissions" then return s.cliPermissions end
			return nil
		end },
		json = { decode = function(raw)
			local value = s.jsonMap[raw]
			if value == nil then error("invalid json") end
			return value
		end },
		task = { new = function(path, callback, args)
			assert(path == s.expectedCliPath, "unexpected task path: " .. tostring(path))
			assert(type(args) == "table" and #args > 0, "orca task requires argv array")
			local function copyEnv(source)
				local copy = {}
				for key, value in pairs(source or {}) do copy[key] = value end
				return copy
			end
			local handle = { path = path, args = args, callback = callback,
				started = false, running = false, terminated = false, cleared = false,
				env = copyEnv(s.inheritedEnv) }
			function handle:environment()
				return copyEnv(self.env)
			end
			function handle:setEnvironment(environment)
				if self.started or self.running or self.cleared then return false end
				if type(environment) ~= "table" then return false end
				self.env = copyEnv(environment)
				self.environmentSets = (self.environmentSets or 0) + 1
				return self
			end
			function handle:start()
				if s.taskStartError then return false end
				self.started = true
				self.running = true
				s.tasks[#s.tasks + 1] = self
				return true
			end
			function handle:terminate()
				self.terminated = true
				self.running = false
			end
			function handle:setCallback(fn)
				if fn == nil then self.cleared = true end
				self.callback = fn
				return self
			end
			function handle:finish(code, stdout, stderr)
				self.running = false
				local fn = self.callback
				assert(fn, "finished task callback was cleared")
				return fn(code or 0, stdout or "", stderr or "")
			end
			s.taskHandles[#s.taskHandles + 1] = handle
			if s.onTaskCreated then s.onTaskCreated(handle) end
			return handle
		end },
		eventtap = {
			checkMouseButtons = function() return { left = s.dragging == true } end,
			event = {
				types = { leftMouseDown = "down", leftMouseUp = "up" },
				properties = { mouseEventClickState = 1 },
				newMouseEvent = function(kind, point, modifiers)
					assert(#modifiers == 0)
					return {
						setProperty = function(_, property, value) assert(property == 1 and value == 1) end,
						post = function(_, ...)
							assert(select("#", ...) == 0, "clicks must use the system event stream")
							assert(s.front == s.orca)
							s.events[#s.events + 1] = { kind = kind, point = point }
							s.pointer = s.userMovedTo or point
							if kind == "down" and s.postDownError then error("down post failed") end
							if kind == "up" and s.postError then error("post failed") end
							if kind == "up" then
								local hit = s:hitAt(point)
								s:select(hit.attrs.AXParent)
							end
						end,
					}
				end,
			},
		},
	}

	function s:key(index)
		local binding = self.keys[tostring(index)]
		if binding.enabled then
			binding.callback()
		else
			self.delivered[#self.delivered + 1] = index
		end
	end

	function s:newChatKey()
		local binding = self.keys.n
		assert(binding, "missing Cmd+Opt+N hotkey")
		if binding.enabled then
			binding.callback()
		else
			self.delivered[#self.delivered + 1] = "n"
		end
	end

	function s:lastTask()
		return self.taskHandles[#self.taskHandles]
	end

	function s:finishTask(code, response, stderr)
		local task = self:lastTask()
		assert(task and task.running, "no active orca task to finish")
		local stdout = response
		if type(response) ~= "string" then
			stdout = self:json(response)
		end
		return task:finish(code or 0, stdout, stderr or "")
	end

	function s:setMaccyWindows(windows, app)
		app = app or self.maccy
		app._windows = windows
		if app == self.maccy then self.maccyWindows = windows end
	end

	function s:dispatchAppWatcher(app, event, element)
		local watcherObj = app._watcher
		if watcherObj and watcherObj.started and not watcherObj.stopped then
			watcherObj.callback(element or app, event, watcherObj)
		end
	end

	function s:schedule(delay, callback)
		local entry = { due = self.now + delay, callback = callback, stopped = false }
		function entry:stop() self.stopped = true end
		self.eventQueue[#self.eventQueue + 1] = entry
		return entry
	end

	function s:advance(seconds)
		local target = self.now + seconds
		while true do
			local nextIndex, nextEntry
			for i, entry in ipairs(self.eventQueue) do
				if not entry.stopped and entry.due <= target
					and (not nextEntry or entry.due < nextEntry.due) then
					nextIndex, nextEntry = i, entry
				end
			end
			if not nextEntry then break end
			table.remove(self.eventQueue, nextIndex)
			self.now = nextEntry.due
			nextEntry.callback()
		end
		self.now = target
	end

	function s:openMaccyPanel(app, opts)
		app = app or self.maccy
		opts = opts or {}
		local window = opts.window or maccyWindow(opts)
		if window.app ~= app then window.app = app end
		self:setMaccyWindows({ window }, app)
		local deliver = function()
			self:dispatchAppWatcher(app, "AXWindowCreated", window)
		end
		if opts.async then
			self:schedule(opts.delay or 0.01, deliver)
		else
			deliver()
		end
		return window
	end

	function s:closeMaccyPanel(app, opts)
		app = app or self.maccy
		opts = opts or {}
		local closing = {}
		for _, window in ipairs(app._windows or {}) do closing[#closing + 1] = window end
		self:setMaccyWindows({}, app)
		local deliver = function()
			for _, window in ipairs(closing) do
				for _, watcherObj in ipairs(self.windowWatchers) do
					if watcherObj.window == window and watcherObj.started and not watcherObj.stopped then
						-- Match HSuicore direct callback delivery: it does not stop the watcher.
						watcherObj.callback(window, "AXUIElementDestroyed", watcherObj)
					end
				end
			end
		end
		if opts.async then
			self:schedule(opts.delay or 0.01, deliver)
		else
			deliver()
		end
	end

	function s:terminateMaccy(app, opts)
		app = app or self.maccy
		opts = opts or {}
		local pid = app:pid()
		for i, item in ipairs(self.maccyApps) do
			if item == app then table.remove(self.maccyApps, i) break end
		end
		if opts.pidOnly then
			self.watch("Maccy", watcher.terminated, { pid = function() return pid end })
		else
			self.watch("Maccy", watcher.terminated, app)
		end
	end

	function s:launchMaccy(pid, opts)
		opts = opts or {}
		if opts.replace then
			for i, item in ipairs(self.maccyApps) do
				if item:pid() == pid then table.remove(self.maccyApps, i) break end
			end
		end
		local app = newMaccyApp(pid or (300 + #self.maccyApps))
		self.maccyApps[#self.maccyApps + 1] = app
		if opts.pidOnly then app._bundleError = true end
		self.watch("Maccy", watcher.launched, app)
		if opts.pidOnly then app._bundleError = nil end
		return app
	end

	function s:fire(timer)
		self.now = timer.due
		-- Simulate callbacks already dequeued when stop() was called.
		timer.callback()
	end
	function s:activate(app)
		self.front = app
		self.watch(nil, watcher.activated, app)
	end
	s.node, s.deactivated, s.maccyWindow, s.newMaccyApp = node, watcher.deactivated, maccyWindow, newMaccyApp
	s.rowClass = options.rowClass or "group/bot-row"
	s.appWatcherStartError = options.appWatcherStartError and true or nil
	s.windowWatcherStartError = options.windowWatcherStartError and true or nil
	if options.maccyPanel then
		s.maccyWindows = { maccyWindow({ standard = false, visible = true }) }
		s.maccy._windows = s.maccyWindows
	elseif options.maccySettings then
		s.maccyWindows = { maccyWindow({ standard = true, visible = true }) }
		s.maccy._windows = s.maccyWindows
	end
	s:setWindow(1)
	local module = assert(loadfile(source, "t", setmetatable({ hs = mock }, { __index = _G })))()
	module.init()
	s.module = module
	return s
end

local passed = 0
local function test(name, run)
	run()
	passed = passed + 1
	print("PASS " .. name)
end

test("initial state and watcher only enable Command+1–9 in Orca", function()
	local s = fixture(false)
	assert(s.watching and not s.keys["0"] and not s.keys.k)
	for i = 1, 9 do assert(s.keys[tostring(i)].enabled == false) end
	s:activate(s.orca)
	for i = 1, 9 do assert(s.keys[tostring(i)].enabled == true) end
	-- The workspace can still report Orca during its deactivation callback.
	s.watch(nil, s.deactivated, s.orca)
	assert(s.keys["1"].enabled == false and s.keys["9"].enabled == false)
	s:key(9)
	assert(#s.presses == 0 and #s.events == 0)
	local initial = fixture(true)
	assert(initial.keys["1"].enabled and initial.keys["9"].enabled)
	initial:activate(initial.other)
	assert(not initial.keys["1"].enabled and not initial.keys["9"].enabled)
end)

test("Command+9 follows sidebar reordering and does nothing with only eight rows", function()
	local s = fixture(true)
	s:key(9)
	assert(s.active == s.bots[9])
	local rows = { table.unpack(s.bots) }
	rows[8], rows[9] = rows[9], rows[8]
	s:layout(rows)
	s:key(9)
	assert(s.active == s.bots[8])
	table.remove(rows)
	s:layout(rows)
	s:key(9)
	assert(s.active == s.bots[8] and #s.presses == 2 and #s.events == 0)
end)

test("AXPress selects without pointer activity, and already-selected is a no-op", function()
	local s = fixture(true)
	s:key(8)
	assert(s.presses[1] == s.bots[8] and s.active == s.bots[8] and #s.events == 0 and s.restores == 0)
	s:fire(s.timers[1])
	s:key(8)
	assert(#s.presses == 1 and #s.timers == 1 and #s.events == 0)
end)

test("Orca 1.4.320 group/row-end and legacy group/bot-row rows both target and report selected", function()
	for _, rowClass in ipairs({ "group/row-end", "group/bot-row" }) do
		local s = fixture(true, { rowClass = rowClass })
		s:key(2)
		assert(#s.presses == 1 and s.presses[1] == s.bots[2])
		assert(s.active == s.bots[2])
		-- selected() sees the active row without the hover class as active.
		local ok, reason = s.module.select(2)
		assert(ok == true and reason == nil)
		assert(#s.presses == 1 and #s.events == 0)
		-- selected() sees an inactive row with the hover class as inactive.
		s:key(3)
		assert(#s.presses == 2 and s.presses[2] == s.bots[3])
		assert(s.active == s.bots[3] and #s.events == 0)
	end
end)

test("selected uses one class snapshot when consecutive class reads differ", function()
	local s = fixture(true, { rowClass = "group/row-end" })
	local row = s.bots[1]
	local original = row.attributeValue
	local reads = 0
	function row:attributeValue(key)
		if key == "AXDOMClassList" then
			reads = reads + 1
			if reads == 2 then return { "group/row-end", "worktree-sidebar-card-hover" } end
			if reads == 3 then return { "unrelated" } end
		end
		return original(self, key)
	end
	local ok, reason = s.module.select(1)
	assert(ok == true and reason == nil)
	assert(reads == 2, "selected() must reuse the first class snapshot")
	assert(#s.presses == 1 and s.presses[1] == s.bots[1] and s.active == s.bots[1])
end)

test("bot row class matching requires exact class tokens", function()
	local s = fixture(true)
	for _, bad in ipairs({ "group/row-end-extra", "group/bot-row-extra", "xgroup/row-end", "group/bot-rowish" }) do
		for _, bot in ipairs(s.bots) do
			bot.attrs.AXDOMClassList = { bad, "worktree-sidebar-card-hover" }
		end
		local ok, reason = s.module.select(1)
		assert(ok == false and reason == "no_target", bad)
	end
	assert(#s.presses == 0 and #s.events == 0)
end)

test("cached list follows reordering and replacement AX references", function()
	local s = fixture(true)
	s:key(1)
	s:layout({ s.bots[2], s.bots[1], s.bots[3] })
	s:key(1)
	assert(s.presses[2] == s.bots[2])
	s.bots[2].valid = false
	s:setWindow(1)
	s:key(1)
	assert(s.presses[3] == s.bots[1] and s.presses[3]:isValid())
end)

test("move and resize use current row geometry, click once, and restore the pointer", function()
	local s = fixture(true)
	s:key(1)
	local before = s.pointer
	s.window.rect = { x = -200, y = 10, w = 1200, h = 800 }
	s:layout(s.bots)
	s:key(2)
	assert(#s.presses == 1 and #s.events == 2 and s.active == s.bots[2])
	assert(s.events[1].kind == "down" and s.events[2].kind == "up")
	assert(s.events[1].point.x == -27 and s.events[1].point.y == 202)
	s.window.rect = { x = -200, y = 10, w = 1100, h = 700 }
	s:key(3)
	assert(#s.presses == 1 and #s.events == 4 and s.active == s.bots[3])
	assert(s.pointer == before and s.restores == 2)
end)

test("a successful AXPress with no selection falls back using the latest frame", function()
	local s = fixture(true)
	s.pressMode = "no-op"
	s:key(2)
	assert(#s.presses == 1 and #s.events == 0 and not s.active)
	s.window.rect = { x = 100, y = 80, w = 1100, h = 760 }
	s:layout(s.bots)
	s:fire(s.timers[1])
	assert(#s.events == 2 and s.active == s.bots[2] and s.restores == 1)
	assert(s.events[1].point.x == 273 and s.events[1].point.y == 272)
end)

test("late callbacks never act on a superseded key, reordered row, another window or app", function()
	local s = fixture(true)
	s.pressMode = "no-op"
	s:key(1)
	s:key(2)
	assert(s.timers[1].stopped)
	s:fire(s.timers[1])
	assert(#s.events == 0)
	s:layout({ s.bots[2], s.bots[1] })
	s:fire(s.timers[2])
	assert(#s.events == 0)
	s:key(2)
	s:setWindow(2)
	s:fire(s.timers[3])
	assert(#s.events == 0)
	s:key(2)
	s:activate(s.other)
	s:fire(s.timers[4])
	assert(#s.events == 0)
end)

test("a quick return to the still-selected row wins over the previous request", function()
	local s = fixture(true)
	s:select(s.bots[1])
	s.pressMode = "no-op"
	s:key(2)
	s:key(1)
	assert(#s.presses == 1 and #s.events == 0)
	s:select(s.bots[2])
	s:fire(s.timers[1])
	s:fire(s.timers[2])
	assert(s.active == s.bots[1] and #s.events == 2)
end)

test("collapsed and hidden lists, missing ordinals and clipped start are safe, and re-expand recovers", function()
	local s = fixture(true)
	s:key(1)
	s.section.attrs.AXChildren = {}
	s:key(2)
	assert(#s.presses == 1)
	s.section.attrs.AXChildren = { s.list }
	s:layout({ s.bots[1], s.bots[2] })
	s:key(8)
	assert(#s.presses == 1)
	s.bots[1].attrs.AXFrame.y = 94
	s:key(2)
	assert(#s.presses == 1)
	s:layout(s.bots)
	s:key(2)
	assert(s.presses[2] == s.bots[2] and #s.events == 0)
end)

test("counts nested Bot rows, excluding unrelated groups and controls", function()
	local s = fixture(true)
	local first = s.bots[1]
	local wrapper = s.node("AXGroup", {
		AXChildren = { s.node("AXButton"), first },
		AXFrame = first.attrs.AXFrame,
	})
	s.list.attrs.AXChildren = { wrapper, s.bots[2] }
	s:key(2)
	assert(s.presses[1] == s.bots[2])
end)

test("hit test rejects an unrelated row, same-window menu, foreign window and focus race", function()
	local s = fixture(true)
	s.pressMode = "fails"
	s.hitOverride = function() return s.bots[2].label end
	s:key(1)
	s.hitOverride = function()
		return s.node("AXMenuItem", { AXWindow = s.window.ax, AXParent = s.bots[1] })
	end
	s:key(1)
	s.hitOverride = function()
		return s.node("AXStaticText", { AXWindow = {}, AXParent = s.bots[1] })
	end
	s:key(1)
	s.hitOverride = function()
		s.front = s.other
		return s.bots[1].label
	end
	s:key(1)
	assert(#s.presses == 4 and #s.events == 0 and s.restores == 0)
	s:key(1)
	assert(#s.presses == 4)
end)

test("AX and event exceptions recover, mouse drag and real pointer movement are preserved", function()
	local s = fixture(true)
	local before = s.pointer
	s.list.readError = "AXChildren"
	s:key(1)
	assert(#s.presses == 0 and #s.events == 0)
	s.list.readError = nil
	s.bots[1].readFailure = "AXDOMClassList"
	s:key(1)
	assert(#s.presses == 0 and #s.events == 0)
	s.bots[1].readFailure = nil
	s.pressMode = "fails"
	s.dragging = true
	s:key(1)
	assert(#s.events == 0)
	s.dragging = false
	s.postError = true
	s:key(1)
	assert(#s.events == 2 and s.pointer == before and s.restores == 1)
	s.postError = false
	s.userMovedTo = { x = 321, y = 654 }
	s:key(1)
	assert(s.active == s.bots[1] and s.pointer == s.userMovedTo and s.restores == 1)
end)

test("Maccy panel releases Command+1–9 while frontmostApplication still reports Orca", function()
	local s = fixture(true)
	assert(s.front == s.orca and s.keys["1"].enabled and s.keys["9"].enabled)
	assert(s.maccy._watcher and s.maccy._watcher.started, "Maccy AX watcher must attach at init")
	s:openMaccyPanel()
	assert(s.front == s.orca, "Maccy panel must not change frontmostApplication in this regression")
	for i = 1, 9 do assert(s.keys[tostring(i)].enabled == false) end
	assert(#s.windowWatchers == 1 and s.windowWatchers[1].started,
		"open panel must get a window-level destroy watcher")
	s:key(1)
	assert(#s.presses == 0 and #s.events == 0 and s.active == nil)
	assert(#s.delivered == 1 and s.delivered[1] == 1, "key must pass through instead of selecting a Bot")
	s.keys["1"].callback()
	assert(#s.presses == 0 and s.active == nil, "a late hotkey callback must also reject a suppressed press")
	s:closeMaccyPanel()
	for i = 1, 9 do assert(s.keys[tostring(i)].enabled == true) end
	assert(s.windowWatchers[1].stopped and s.windowWatcherActive == 0)
	assert(next(s.windowWatcherRegistry) == nil)
	s:key(2)
	assert(s.active == s.bots[2] and #s.presses == 1 and #s.delivered == 1)
end)

test("cold start virtual-time race: immediate AX watcher catches panel before first Command+digit", function()
	local s = fixture(true)
	assert(#s.appWatcherStarts == 1 and s.appWatcherStarts[1].time == 0,
		"Maccy AX watcher must attach immediately even with focusedWindow=nil")
	assert(#s.windowWatchers == 0)
	s.now = 3.05
	s:openMaccyPanel(s.maccy, { async = true, delay = 0.01 })
	s:advance(0.25) -- panel notification at 3.06; key pressed at 3.30
	assert(#s.windowWatchers == 1 and s.windowWatchers[1].started)
	for i = 1, 9 do assert(s.keys[tostring(i)].enabled == false) end
	assert(#s.timers == 0, "panel detection must not rely on polling timers")
	s:key(2)
	assert(#s.presses == 0 and #s.events == 0 and s.active == nil)
	assert(#s.delivered == 1 and s.delivered[1] == 2, "first key must be passed through to Maccy")
	s:closeMaccyPanel(s.maccy, { async = true, delay = 0.01 })
	s:advance(0.02)
	assert(s.keys["2"].enabled == true)
	s:key(2)
	assert(s.active == s.bots[2] and #s.presses == 1)
end)

test("Maccy restart immediately rebinds AX watcher for the new PID and catches first key", function()
	local s = fixture(true)
	local oldApp = s.maccy
	local oldWatcher = oldApp._watcher
	s:advance(1.0)
	s:terminateMaccy(oldApp)
	assert(oldWatcher.stopped, "terminated Maccy watcher must be stopped")
	assert(s.keys["1"].enabled, "closing Maccy by quitting must restore Orca hotkeys")
	s:advance(0.25)
	local newApp = s:launchMaccy(201)
	assert(newApp._watcher and newApp._watcher.started, "restarted Maccy must be watched before any window exists")
	assert(#s.appWatcherStarts == 2 and s.appWatcherStarts[2].time == 1.25)
	s.now = 3.05
	s:openMaccyPanel(newApp, { async = true, delay = 0.01 })
	s:advance(0.25)
	assert(s.keys["3"].enabled == false)
	s:key(3)
	assert(s.active == nil and #s.presses == 0)
	assert(#s.delivered == 1 and s.delivered[1] == 3)
	s:closeMaccyPanel(newApp, { async = true, delay = 0.01 })
	s:advance(0.02)
	assert(s.keys["3"].enabled == true)
	s:key(3)
	assert(s.active == s.bots[3] and #s.presses == 1)
end)

test("PID-only Maccy termination restores hotkeys and same-PID restart or launched event rebinds", function()
	local s = fixture(true)
	s:openMaccyPanel()
	local pid = s.maccy:pid()
	local oldWatcher = s.maccy._watcher
	assert(s.keys["1"].enabled == false and s.appWatcherActive == 1 and s.windowWatcherActive == 1)
	s:terminateMaccy(s.maccy, { pidOnly = true })
	assert(oldWatcher.stopped and s.appWatcherActive == 0 and s.windowWatcherActive == 0)
	assert(s.keys["1"].enabled == true, "PID-only termination must restore Orca hotkeys")
	local restarted = s:launchMaccy(pid, { pidOnly = true })
	assert(restarted._watcher and restarted._watcher.started)
	assert(s.appWatcherActive == 1 and s.keys["1"].enabled == true)
	s:openMaccyPanel(restarted)
	assert(s.keys["1"].enabled == false and s.windowWatcherActive == 1)
	s:key(2)
	assert(s.active == nil and #s.presses == 0 and s.delivered[1] == 2)
	s:closeMaccyPanel(restarted)
	assert(s.keys["1"].enabled == true and s.windowWatcherActive == 0)

	local replacement = s:launchMaccy(pid, { replace = true })
	assert(restarted._watcher.stopped, "same-PID launched event must detach the previous watcher")
	assert(replacement._watcher and replacement._watcher.started and s.appWatcherActive == 1)
	s:openMaccyPanel(replacement)
	assert(s.keys["2"].enabled == false)
	s:key(2)
	assert(#s.presses == 0 and s.delivered[2] == 2)
	s:closeMaccyPanel(replacement)
	assert(s.keys["2"].enabled == true and s.windowWatcherActive == 0)
end)

test("Maccy panel already open at init binds its window watcher and restores after close", function()
	local s = fixture(true, { maccyPanel = true })
	assert(s.front == s.orca)
	assert(s.maccy._watcher.started and #s.windowWatchers == 1 and s.windowWatchers[1].started,
		"existing panel window must be watched immediately at init")
	for i = 1, 9 do assert(s.keys[tostring(i)].enabled == false) end
	s:key(1)
	assert(#s.presses == 0 and #s.delivered == 1)
	s:closeMaccyPanel()
	assert(s.windowWatcherActive == 0 and s.windowWatchers[1].stopped)
	assert(s.keys["1"].enabled and s.keys["9"].enabled)
	s:key(1)
	assert(s.active == s.bots[1] and #s.presses == 1)
end)

test("only visible Maccy AXSystemDialog panels suppress Orca hotkeys", function()
	local s = fixture(true, { maccySettings = true })
	for i = 1, 9 do assert(s.keys[tostring(i)].enabled == true) end
	s:key(1)
	assert(s.active == s.bots[1] and #s.presses == 1)

	local function checkWindows(label, windows, expectedEnabled)
		s:setMaccyWindows(windows)
		s:dispatchAppWatcher(s.maccy, "AXWindowCreated", windows[1])
		assert(s.keys["2"].enabled == expectedEnabled, label)
	end

	checkWindows("hidden Maccy window", {
		s.maccyWindow({ standard = false, visible = false, role = "AXWindow", subrole = "AXSystemDialog" }),
	}, true)
	checkWindows("Maccy settings window", {
		s.maccyWindow({ standard = true, visible = true, role = "AXWindow", subrole = "AXStandardWindow" }),
	}, true)
	checkWindows("settings when isStandard throws", {
		s.maccyWindow({ standard = true, standardError = true, role = "AXWindow", subrole = "AXStandardWindow" }),
	}, true)
	checkWindows("AXSystemDialog when isStandard throws cannot be confirmed", {
		s.maccyWindow({ standard = true, standardError = true, role = "AXWindow", subrole = "AXSystemDialog" }),
	}, true)
	checkWindows("Maccy AXDialog", {
		s.maccyWindow({ standard = false, visible = true, role = "AXWindow", subrole = "AXDialog" }),
	}, true)
	checkWindows("Maccy AXFloatingWindow", {
		s.maccyWindow({ standard = false, visible = true, role = "AXWindow", subrole = "AXFloatingWindow" }),
	}, true)
	checkWindows("wrong AX role", {
		s.maccyWindow({ standard = false, visible = true, role = "AXGroup", subrole = "AXSystemDialog" }),
	}, true)
	checkWindows("role or subrole query errors", {
		s.maccyWindow({ standard = false, visible = true, roleError = true }),
		s.maccyWindow({ standard = false, visible = true, subroleError = true }),
	}, true)
	checkWindows("other app dialog with same subrole", {
		s.maccyWindow({ app = s.other, standard = false, visible = true,
			role = "AXWindow", subrole = "AXSystemDialog" }),
	}, true)
	s:setMaccyWindows({})
	s:openMaccyPanel()
	assert(s.keys["2"].enabled == false)
	s:closeMaccyPanel()
	assert(s.keys["2"].enabled == true)
end)

test("destroyed panel windows are explicitly stopped so watcher registrations return to zero", function()
	local s = fixture(true)
	assert(s.appWatcherActive == 1 and s.windowWatcherActive == 0)
	for round = 1, 50 do
		s:openMaccyPanel()
		assert(s.keys["1"].enabled == false)
		assert(s.windowWatcherActive == 1, "exactly one live panel window watcher")
		s:closeMaccyPanel()
		assert(s.keys["1"].enabled == true)
		assert(s.windowWatcherActive == 0,
			"AXUIElementDestroyed must call stop before dropping the record (round " .. round .. ")")
	end
	assert(#s.windowWatchers == 50 and s.windowWatcherActive == 0)
	for _, watcherObj in ipairs(s.windowWatchers) do assert(watcherObj.stopped) end
	s:openMaccyPanel()
	assert(s.windowWatcherActive == 1)
	s.module.stop()
	assert(s.windowWatcherActive == 0 and s.appWatcherActive == 0)
	s:advance(5)
	assert(s.windowWatcherActive == 0 and s.appWatcherActive == 0 and next(s.windowWatcherRegistry) == nil)
end)

test("panel toggles, deactivation and other apps do not leave stale hotkey state or timers", function()
	local s = fixture(true)
	for _ = 1, 3 do
		s:openMaccyPanel()
		assert(s.keys["1"].enabled == false)
		s:closeMaccyPanel()
		assert(s.keys["1"].enabled == true)
	end
	assert(#s.timers == 0, "panel visibility must be event driven without timers")
	s:openMaccyPanel()
	s.watch(nil, s.deactivated, s.orca)
	assert(s.front == s.orca and s.keys["1"].enabled == false)
	s:closeMaccyPanel()
	assert(s.keys["1"].enabled == false, "closing Maccy must not undo Orca deactivation")
	s:activate(s.orca)
	assert(s.keys["1"].enabled == true)
	s:activate(s.other)
	s:openMaccyPanel()
	assert(s.keys["1"].enabled == false)
	s:closeMaccyPanel()
	assert(s.keys["1"].enabled == false, "hotkeys stay disabled outside Orca")
	s:activate(s.orca)
	assert(s.keys["1"].enabled == true)
	s:key(3)
	assert(s.active == s.bots[3] and #s.presses == 1)
end)

test("opening Maccy cancels pending Orca verification and keeps exported select semantics", function()
	local s = fixture(true)
	s.pressMode = "no-op"
	s:key(1)
	assert(#s.timers == 1 and not s.active)
	s:openMaccyPanel()
	assert(s.timers[1].stopped, "pending verification must be cancelled when Maccy opens")
	s:fire(s.timers[1])
	assert(#s.events == 0 and not s.active)
	s.pressMode = nil
	local ok, reason = s.module.select(4)
	assert(ok == true and reason == nil and s.active == s.bots[4] and #s.presses == 2)
	assert(#s.delivered == 0)
end)

test("Maccy detection errors do not disable Orca hotkeys", function()
	local s = fixture(true)
	s.applicationsError = true
	s:dispatchAppWatcher(s.maccy, "AXFocusedWindowChanged", s.maccy)
	assert(s.keys["1"].enabled)
	s.applicationsError = nil
	s:setMaccyWindows({ s.maccyWindow({ visibleError = true }) })
	s:dispatchAppWatcher(s.maccy, "AXWindowCreated", s.maccy)
	assert(s.keys["1"].enabled)
	s:key(1)
	assert(s.active == s.bots[1] and #s.presses == 1)
	s.maccyWindows = { s.maccyWindow({ standard = false, visible = true }) }
	s:setMaccyWindows(s.maccyWindows)
	s:dispatchAppWatcher(s.maccy, "AXWindowCreated", s.maccy)
	assert(s.keys["1"].enabled == false)
end)

test("subscription failures are contained and Maccy can recover on restart", function()
	local s = fixture(true, { appWatcherStartError = true })
	assert(#s.appWatchers == 0, "failed app watcher must not remain active")
	assert(#s.createdWatchers == 1 and s.createdWatchers[1].stopped, "failed watcher must be stopped")
	assert(s.keys["1"].enabled)
	s:key(1)
	assert(s.active == s.bots[1] and #s.presses == 1)

	s.appWatcherStartError = nil
	s:terminateMaccy(s.maccy)
	local newApp = s:launchMaccy(201)
	assert(newApp._watcher and newApp._watcher.started)
	s:openMaccyPanel(newApp, { async = true, delay = 0.01 })
	s:advance(0.02)
	assert(s.keys["2"].enabled == false)
	s:closeMaccyPanel(newApp, { async = true, delay = 0.01 })
	s:advance(0.02)
	assert(s.keys["2"].enabled == true)
end)

test("initially open panel with failing window watcher recovers and retries on next open", function()
	local s = fixture(true, { maccyPanel = true, windowWatcherStartError = true })
	local appWatcher = s.maccy._watcher
	assert(appWatcher.started and s.appWatcherActive == 1)
	assert(#s.windowWatchers == 0 and s.windowWatcherActive == 0,
		"failed window watcher must not remain active")
	local failed = s.createdWatchers[#s.createdWatchers]
	assert(failed and failed.stopped, "failed panel window watcher must be stopped")
	for i = 1, 9 do assert(s.keys[tostring(i)].enabled == false) end

	-- Simulate the panel closing without a window event (subscription failed).
	s:setMaccyWindows({})
	s.windowWatcherStartError = nil
	s:activate(s.orca)
	assert(s.maccy._watcher == appWatcher and appWatcher.started, "same PID stays bound")
	for i = 1, 9 do assert(s.keys[tostring(i)].enabled == true) end
	s:key(1)
	assert(s.active == s.bots[1] and #s.presses == 1)

	s:openMaccyPanel()
	assert(s.keys["2"].enabled == false and s.windowWatcherActive == 1,
		"next panel open must attach the window watcher after the failure clears")
	s:key(2)
	assert(#s.presses == 1 and s.delivered[#s.delivered] == 2)
	s:closeMaccyPanel()
	assert(s.keys["2"].enabled == true and s.windowWatcherActive == 0)
end)

test("app watcher failure with initially open panel rebinds same PID on Orca activation", function()
	local s = fixture(true, { maccyPanel = true, appWatcherStartError = true })
	assert(s.appWatcherActive == 0, "failed app watcher must not register")
	local failed = s.createdWatchers[1]
	assert(failed and failed.stopped)
	for i = 1, 9 do assert(s.keys[tostring(i)].enabled == false) end

	-- Close panel with no AX event because no watcher was ever bound.
	s:setMaccyWindows({})
	for i = 1, 9 do assert(s.keys[tostring(i)].enabled == false) end
	s.appWatcherStartError = nil
	s:activate(s.orca)
	assert(s.maccy._watcher and s.maccy._watcher.started,
		"Orca activation must retry and bind the running Maccy PID")
	assert(s.appWatcherActive == 1)
	for i = 1, 9 do assert(s.keys[tostring(i)].enabled == true) end

	s:openMaccyPanel()
	assert(s.keys["2"].enabled == false and s.windowWatcherActive == 1,
		"next panel open must be watched by the rebound same-PID watcher")
	s:key(2)
	assert(s.active == nil and #s.presses == 0 and s.delivered[1] == 2)
	s:closeMaccyPanel()
	assert(s.keys["2"].enabled == true and s.windowWatcherActive == 0)
end)

test("stop releases watchers and leaves no delayed listener or timer", function()
	local s = fixture(true)
	s:openMaccyPanel()
	local appWatcher = s.maccy._watcher
	local windowWatcher = s.windowWatchers[1]
	assert(appWatcher.started and windowWatcher.started and s.keys["1"].enabled == false)
	s:schedule(0.1, function()
		s:dispatchAppWatcher(s.maccy, "AXWindowCreated")
	end)
	local createdBefore = #s.createdWatchers
	s.module.stop()
	assert(appWatcher.stopped and windowWatcher.stopped)
	assert(s.appWatcherActive == 0 and s.windowWatcherActive == 0)
	assert(next(s.appWatcherRegistry) == nil and next(s.windowWatcherRegistry) == nil)
	assert(s.globalWatcher.stopped)
	for i = 1, 9 do assert(s.keys[tostring(i)].deleted) end
	assert(#s.timers == 0)
	s:advance(5)
	assert(#s.createdWatchers == createdBefore, "no delayed AX watcher may register after stop")
	assert(s.appWatcherActive == 0 and s.windowWatcherActive == 0)
	assert(#s.timers == 0 and #s.eventQueue == 0)
	assert(s.maccy._watcher == appWatcher and appWatcher.stopped)
	for _, watcherObj in ipairs(s.windowWatchers) do assert(watcherObj.stopped) end
	assert(s.module.watcher == nil and s.module.hotkeys == nil and s.module.cleanup == nil)
end)

test("exported select switches Bots directly only while Orca is foreground", function()
	local s = fixture(true)
	local ok, reason = s.module.select(4)
	assert(ok == true and reason == nil)
	assert(s.active == s.bots[4] and #s.presses == 1 and #s.events == 0)
	for _, bad in ipairs({ 0, 10, 1.5, "4" }) do
		local valid, why = s.module.select(bad)
		assert(valid == false and why == "invalid_index")
	end
	assert(#s.presses == 1 and s.active == s.bots[4])
	s:activate(s.other)
	local disabled, why = s.module.select(6)
	assert(disabled == false and why == "disabled")
	assert(s.active == s.bots[4] and #s.presses == 1 and #s.events == 0)
	s:activate(s.orca)
	ok, reason = s.module.select(6)
	assert(ok == true and reason == nil)
	assert(s.active == s.bots[6] and #s.presses == 2 and #s.events == 0)
end)

test("exported select respects disabled state even when frontmost value lags", function()
	local s = fixture(true)
	s.watch(nil, s.deactivated, s.orca)
	assert(s.front == s.orca, "fixture keeps stale Orca frontmost value")
	local ok, reason = s.module.select(2)
	assert(ok == false and reason == "disabled")
	assert(#s.presses == 0 and #s.events == 0 and #s.timers == 0)
	s:activate(s.orca)
	ok, reason = s.module.select(2)
	assert(ok == true and reason == nil and s.active == s.bots[2] and #s.presses == 1)
end)

test("exported select is inert after stop and does not create timers", function()
	local s = fixture(true)
	s.module.stop()
	local ok, reason = s.module.select(2)
	assert(ok == false and reason == "stopped")
	assert(#s.presses == 0 and #s.events == 0 and #s.timers == 0)
end)

test("exported select reports AX exceptions and missing targets", function()
	local s = fixture(true)
	s.list.readError = "AXChildren"
	local ok, reason = s.module.select(1)
	assert(ok == false and type(reason) == "string" and reason:find("AX query failed", 1, true))
	assert(#s.presses == 0 and #s.events == 0 and #s.timers == 0)
	s.list.readError = nil
	s:layout({})
	ok, reason = s.module.select(1)
	assert(ok == false and reason == "no_target")
	assert(#s.presses == 0 and #s.events == 0 and #s.timers == 0)
	s:layout(s.bots)
	s.bots[1].readError = "AXDOMClassList"
	ok, reason = s.module.select(1)
	assert(ok == false and type(reason) == "string" and reason:find("AX query failed", 1, true))
	assert(#s.presses == 0 and #s.events == 0 and #s.timers == 0)
end)

test("select reports async click failures, AX errors and empty layouts", function()
	local s = fixture(true)
	s.pressMode = "no-op"
	local failures = {}
	local ok = s.module.select(6, function(reason) failures[#failures + 1] = reason end)
	assert(ok == true and #s.timers == 1 and not s.active)
	s.bots[6].readError = "AXDOMClassList"
	s:fire(s.timers[1])
	assert(#failures == 1 and type(failures[1]) == "string" and failures[1]:find("AX query failed", 1, true))
	assert(not s.active and #s.events == 0)

	local s2 = fixture(true)
	s2.pressMode = "no-op"
	local failures2 = {}
	ok = s2.module.select(6, function(reason) failures2[#failures2 + 1] = reason end)
	assert(ok == true and #s2.timers == 1)
	s2:layout({})
	s2:fire(s2.timers[1])
	assert(#failures2 == 1 and failures2[1] == "no_target")
	assert(not s2.active and #s2.events == 0)

	local s3 = fixture(true)
	s3.pressMode = "no-op"
	local failures3 = {}
	ok = s3.module.select(6, function(reason) failures3[#failures3 + 1] = reason end)
	assert(ok == true and #s3.timers == 1)
	s3.hitOverride = function() return s3.bots[2].label end
	s3:fire(s3.timers[1])
	assert(#failures3 == 1 and failures3[1] == "click_failed")
	assert(not s3.active and #s3.events == 0)

	local s4 = fixture(true)
	s4.pressMode = "no-op"
	s4.module.select(6)
	s4:layout({})
	s4:fire(s4.timers[1])
	assert(#s4.alerts == 1 and s4.alerts[1]:find("切换 Orca Bot 失败", 1, true))
end)

test("async select failures stay silent on cancellation, disable and stop", function()
	local s = fixture(true)
	s.pressMode = "no-op"
	local failures = {}
	s.module.select(6, function(reason) failures[#failures + 1] = reason end)
	s.module.select(2)
	s:fire(s.timers[1])
	assert(#failures == 0)

	local s2 = fixture(true)
	s2.pressMode = "no-op"
	local failures2 = {}
	s2.module.select(6, function(reason) failures2[#failures2 + 1] = reason end)
	s2.watch(nil, s2.deactivated, s2.orca)
	s2:fire(s2.timers[1])
	assert(#failures2 == 0 and #s2.alerts == 0)

	local s3 = fixture(true)
	s3.pressMode = "no-op"
	local failures3 = {}
	s3.module.select(6, function(reason) failures3[#failures3 + 1] = reason end)
	s3.module.stop()
	s3:fire(s3.timers[1])
	assert(#failures3 == 0 and #s3.alerts == 0)
	local ok, reason = s3.module.select(6)
	assert(ok == false and reason == "stopped" and #s3.timers == 1)
end)


local function taskArgs(task)
	return table.concat(task.args or {}, "\0")
end

local function confirmTarget(s, expectedText)
	local alertsBefore = #s.alerts
	local tasksBefore = #s.tasks
	s:newChatKey()
	assert(#s.tasks == tasksBefore, "first Cmd+Opt+N must not execute a task")
	assert(#s.alerts == alertsBefore + 1, "first Cmd+Opt+N must show confirmation HUD")
	if expectedText then
		assert(s.alerts[#s.alerts]:find(expectedText, 1, true),
			"confirmation HUD missing target: " .. tostring(s.alerts[#s.alerts]))
	end
	s:newChatKey()
	assert(#s.tasks == tasksBefore + 1, "second Cmd+Opt+N must start the first command")
end

test("Cmd+Opt+N is guarded, confirms the local target, filters proxy bots and never uses a shell", function()
	local s = fixture(true)
	assert(s.keys.n and s.keys.n.enabled, "Cmd+Opt+N must be enabled in Orca")
	assert(s.keys.n.mods[1] == "cmd" and s.keys.n.mods[2] == "alt" and s.keys.n.key == "n")
	s:activate(s.other)
	assert(not s.keys.n.enabled)
	s:newChatKey()
	assert(#s.delivered == 1 and s.delivered[1] == "n")
	s:activate(s.orca)
	assert(s.keys.n.enabled)
	s:select(s.bots[1])
	s:setBotName(1, "Example Bot")
	confirmTarget(s, "再按一次 Cmd+Opt+N 重开 Example Bot（本机）新聊天")
	local first = s:lastTask()
	assert(taskArgs(first) == "bot\0list\0--environment\0local\0--json",
		"unexpected local bot list argv: " .. taskArgs(first))
	assert(first.path == MOCK_ORCA_CLI)
	local timer = s.timers[#s.timers]
	assert(timer.due - s.now == 15e9, "task timeout should be 15 seconds")
	s:finishTask(0, { ok = true, result = { bots = {
		{ id = "proxy-1", name = "Example Bot", server = { id = "remote" } },
		{ id = "bot-example-id", name = "Example Bot" },
		{ id = "bot-other", name = "Other" },
	} } })
	local second = s:lastTask()
	assert(second ~= first and taskArgs(second)
		== "bot\0new-chat\0--bot\0bot-example-id\0--environment\0local\0--json",
		"unexpected local new-chat argv: " .. taskArgs(second))
	assert(second.path == MOCK_ORCA_CLI and type(second.args) == "table")
	s:finishTask(0, { ok = true, result = {} })
	assert(s.alerts[#s.alerts] == "已重开 Example Bot（本机）新聊天")
	assert(second.cleared and first.cleared, "finished task callbacks must be released")
	assert(timer.stopped, "completed stage timer must be stopped")
end)

test("Cmd+Opt+N resolves remote environment ID and validates the remote bot list", function()
	local s = fixture(true)
	s:select(s.bots[2])
	s:setBotName(2, "Remote Bot")
	s:setBotHost(2, "remote-host-a")
	confirmTarget(s, "再按一次 Cmd+Opt+N 重开 Remote Bot（remote-host-a）新聊天")
	local first = s:lastTask()
	assert(taskArgs(first) == "environment\0list\0--json", taskArgs(first))
	s:finishTask(0, { ok = true, result = { environments = {
		{ id = "env-other", name = "remote-host-b" },
		{ id = "env-stable-id", name = "remote-host-a" },
	} } })
	local second = s:lastTask()
	assert(taskArgs(second) == "bot\0list\0--environment\0env-stable-id\0--json",
		"unexpected remote bot list argv: " .. taskArgs(second))
	s:finishTask(0, { ok = true, result = { bots = {
		{ id = "remote-bot-id", name = "Remote Bot" },
	} } })
	local third = s:lastTask()
	assert(taskArgs(third)
		== "bot\0new-chat\0--bot\0remote-bot-id\0--environment\0env-stable-id\0--json",
		"unexpected remote new-chat argv: " .. taskArgs(third))
	s:finishTask(0, { ok = true, result = {} })
	assert(s.alerts[#s.alerts] == "已重开 Remote Bot（remote-host-a）新聊天")
	assert(#s.tasks == 3)
end)

test("Home recognition accepts documented title variants and rejects non-Home or multiple active tabs", function()
	for _, title in ipairs({
		"Home",
		"Home: the bot's main chat. Its memory lands here.",
		"Home: the bot\u{2019}s main chat. Its memory lands here.",
		"Home, Home: the bot's main chat. Its memory, automations and requests from others land here.",
		"Home, Home: the bot\u{2019}s main chat. Its memory, automations and requests from others land here.",
	}) do
		local s = fixture(true)
		s:select(s.bots[1])
		s:setBotName(1, "Example Bot")
		s.homeTab.attrs.AXTitle = title
		confirmTarget(s, "重开 Example Bot（本机）新聊天")
		assert(#s.tasks == 1)
	end

	local nonHome = fixture(true)
	nonHome:select(nonHome.bots[1])
	nonHome.homeTab.attrs.AXTitle = "Side chat: another topic"
	nonHome:newChatKey()
	assert(#nonHome.tasks == 0 and #nonHome.alerts == 1)
	assert(nonHome.alerts[1]:find("不是 Home 聊天", 1, true), nonHome.alerts[1])

	local noActive = fixture(true)
	noActive:select(noActive.bots[1])
	noActive.homeTab.attrs.AXDOMClassList = { "bg-pill-bg" }
	noActive:newChatKey()
	assert(#noActive.tasks == 0 and #noActive.alerts == 1)
	assert(noActive.alerts[1]:find("唯一活动标签页", 1, true), noActive.alerts[1])

	local multiple = fixture(true)
	multiple:select(multiple.bots[1])
	local extra = multiple.node("AXButton", {
		AXDOMClassList = { "bg-pill-active-bg" },
		AXTitle = "Home",
	})
	multiple:addTab(extra)
	multiple:newChatKey()
	assert(#multiple.tasks == 0 and #multiple.alerts == 1)
	assert(multiple.alerts[1]:find("多个活动标签页", 1, true), multiple.alerts[1])
end)

test("active Bot recognition fails closed and ignores non-chat sidebar active markers", function()
	local noActive = fixture(true)
	noActive:select(nil)
	noActive:newChatKey()
	assert(#noActive.tasks == 0 and #noActive.alerts == 1)
	assert(noActive.alerts[1]:find("唯一活动 Bot", 1, true), noActive.alerts[1])

	local multiple = fixture(true)
	multiple:select(multiple.bots[1])
	multiple.bots[2].attrs.AXDOMClassList = { multiple.rowClass }
	multiple.bots[2].attrs.AXSelected = false
	multiple:newChatKey()
	assert(#multiple.tasks == 0 and #multiple.alerts == 1)
	assert(multiple.alerts[1]:find("多个活动 Bot", 1, true), multiple.alerts[1])

	local multipleLists = fixture(true)
	multipleLists:select(multipleLists.bots[1])
	multipleLists:addWindowChild(multipleLists.node("AXGroup", {
		AXDOMClassList = { "bot-sidebar-scrollbar", "relative" },
	}))
	multipleLists:newChatKey()
	assert(#multipleLists.tasks == 0 and #multipleLists.alerts == 1)
	assert(multipleLists.alerts[1]:find("多个 Bot 侧栏列表", 1, true), multipleLists.alerts[1])

	local unreadOnly = fixture(true)
	unreadOnly:select(unreadOnly.bots[1])
	unreadOnly:setBotName(1, "Unread: 9")
	unreadOnly:newChatKey()
	assert(#unreadOnly.tasks == 0 and #unreadOnly.alerts == 1)
	assert(unreadOnly.alerts[1]:find("无法识别当前 Bot 名称", 1, true), unreadOnly.alerts[1])

	local invalidHost = fixture(true)
	invalidHost:select(invalidHost.bots[1])
	invalidHost:setBotHost(1, "")
	invalidHost:newChatKey()
	assert(#invalidHost.tasks == 0 and #invalidHost.alerts == 1)
	assert(invalidHost.alerts[1]:find("远端主机标签", 1, true), invalidHost.alerts[1])

	for _, marker in ipairs({
		{ classes = { "group/bot-chat", "bg-sidebar-accent" }, attrs = { AXSelected = false } },
		{ classes = { "group/bot-chat" }, attrs = { ["aria-current"] = "true", AXSelected = false } },
		{ classes = { "group/bot-chat" }, attrs = { ["aria-current"] = true, AXSelected = false } },
	}) do
		local history = fixture(true)
		history:select(history.bots[1])
		local row = history.node("AXGroup", marker.attrs)
		row.attrs.AXDOMClassList = marker.classes
		history:addWindowChild(row)
		history:newChatKey()
		assert(#history.tasks == 0 and #history.alerts == 1)
		assert(history.alerts[1]:find("活动历史聊天", 1, true), history.alerts[1])
	end

	local decoy = fixture(true)
	decoy:select(decoy.bots[1])
	decoy:setBotName(1, "Example Bot")
	decoy:addWindowChild(decoy.node("AXGroup", {
		AXDOMClassList = { "worktree-sidebar-row", "bg-sidebar-accent" },
		AXSelected = true,
		["aria-current"] = "true",
	}))
	confirmTarget(decoy, "重开 Example Bot（本机）新聊天")
	assert(#decoy.tasks == 1)
end)

test("confirmation cancels on timeout, focus, window, frame, Bot and tab changes", function()
	local timeout = fixture(true)
	timeout:select(timeout.bots[1])
	timeout:setBotName(1, "Example Bot")
	timeout:newChatKey()
	local timer = timeout.timers[#timeout.timers]
	assert(timer.due - timeout.now == 3e9, "confirmation timer must be 3 seconds")
	timeout:fire(timer)
	timeout:newChatKey()
	assert(#timeout.tasks == 0, "expired confirmation must not execute")
	assert(#timeout.alerts == 2 and timeout.alerts[2]:find("再按一次 Cmd+Opt+N 重开 Example Bot（本机）新聊天", 1, true))
	timeout:newChatKey()
	assert(#timeout.tasks == 1, "a fresh confirmation after timeout should execute on the next press")

	local botChange = fixture(true)
	botChange:select(botChange.bots[1])
	botChange:setBotName(1, "Example Bot")
	botChange:setBotName(2, "Other Bot")
	botChange:newChatKey()
	botChange:select(botChange.bots[2])
	botChange:newChatKey()
	assert(#botChange.tasks == 0 and #botChange.alerts == 2)
	assert(botChange.alerts[2]:find("目标已变化", 1, true), botChange.alerts[2])
	botChange:newChatKey()
	assert(#botChange.alerts == 3 and botChange.alerts[3]:find("Other Bot", 1, true), "must re-confirm new target")
	assert(#botChange.tasks == 0)

	local windowChange = fixture(true)
	windowChange:select(windowChange.bots[1])
	windowChange:setBotName(1, "Example Bot")
	windowChange:newChatKey()
	windowChange:setWindow(2)
	windowChange:select(windowChange.bots[1])
	windowChange:setBotName(1, "Example Bot")
	windowChange:newChatKey()
	assert(#windowChange.tasks == 0 and windowChange.alerts[2]:find("目标已变化", 1, true))

	local frameChange = fixture(true)
	frameChange:select(frameChange.bots[1])
	frameChange:setBotName(1, "Example Bot")
	frameChange:newChatKey()
	frameChange.window.rect.x = frameChange.window.rect.x + 12
	frameChange:newChatKey()
	assert(#frameChange.tasks == 0 and frameChange.alerts[2]:find("目标已变化", 1, true))

	local tabChange = fixture(true)
	tabChange:select(tabChange.bots[1])
	tabChange:setBotName(1, "Example Bot")
	tabChange:newChatKey()
	tabChange.homeTab.attrs.AXTitle = "Side chat"
	tabChange:newChatKey()
	assert(#tabChange.tasks == 0 and tabChange.alerts[2]:find("不是 Home 聊天", 1, true))

	local focusChange = fixture(true)
	focusChange:select(focusChange.bots[1])
	focusChange:setBotName(1, "Example Bot")
	focusChange:newChatKey()
	local oldTimer = focusChange.timers[#focusChange.timers]
	focusChange:activate(focusChange.other)
	assert(oldTimer.stopped, "leaving Orca must stop the confirmation timer")
	focusChange:activate(focusChange.orca)
	focusChange:newChatKey()
	assert(#focusChange.tasks == 0 and #focusChange.alerts == 2)
	assert(focusChange.alerts[2]:find("再按一次 Cmd+Opt+N 重开 Example Bot", 1, true))

	local panel = fixture(true)
	panel:select(panel.bots[1])
	panel:setBotName(1, "Example Bot")
	panel:newChatKey()
	local panelTimer = panel.timers[#panel.timers]
	panel:openMaccyPanel()
	assert(panelTimer.stopped and not panel.keys.n.enabled)
	panel:closeMaccyPanel()
	panel:newChatKey()
	assert(#panel.tasks == 0 and panel.alerts[2]:find("再按一次 Cmd+Opt+N 重开 Example Bot", 1, true))
end)

test("new-chat execution is single-flight and failure/timeout results never retry", function()
	local busy = fixture(true)
	busy:select(busy.bots[1])
	busy:setBotName(1, "Example Bot")
	confirmTarget(busy)
	local first = busy:lastTask()
	busy:newChatKey()
	assert(#busy.tasks == 1, "running command must block another execution")
	assert(busy.alerts[#busy.alerts]:find("已有任务正在进行", 1, true), busy.alerts[#busy.alerts])
	busy:newChatKey()
	assert(#busy.tasks == 1)

	local timeout = fixture(true)
	timeout:select(timeout.bots[1])
	timeout:setBotName(1, "Example Bot")
	confirmTarget(timeout)
	local timeoutTask = timeout:lastTask()
	local timeoutTimer = timeout.timers[#timeout.timers]
	timeout:fire(timeoutTimer)
	assert(timeoutTask.terminated and timeoutTask.cleared)
	assert(timeout.alerts[#timeout.alerts]:find("超时", 1, true))
	assert(timeout.alerts[#timeout.alerts]:find("手动核对", 1, true))
	assert(#timeout.tasks == 1)

	local function failedExecution(setup, response, code, needle)
		local s = fixture(true)
		s:select(s.bots[1])
		s:setBotName(1, "Example Bot")
		confirmTarget(s)
		local firstTask = s:lastTask()
		if setup then setup(s, firstTask) end
		s:finishTask(code or 0, response)
		assert(#s.tasks == (setup and 2 or 1),
			"failure must stop before starting new-chat, got " .. #s.tasks .. " tasks")
		assert(s.alerts[#s.alerts]:find("失败", 1, true) or s.alerts[#s.alerts]:find("超时", 1, true),
			s.alerts[#s.alerts])
		assert(s.alerts[#s.alerts]:find("手动核对", 1, true), s.alerts[#s.alerts])
		if needle then assert(s.alerts[#s.alerts]:find(needle, 1, true), s.alerts[#s.alerts]) end
		return s
	end

	failedExecution(nil, "not json", 0, "不是有效 JSON")
	failedExecution(nil, { ok = false, error = "nope" }, 0, "校验失败")
	failedExecution(nil, { ok = true, error = "nope", result = { bots = { { id = "bot-example-id", name = "Example Bot" } } } }, 0, "校验失败")
	failedExecution(nil, { ok = true, result = { bots = {
		{ name = "Example Bot", server = "proxy" },
	} } }, 0, "未在 Bot 列表中找到唯一目标")
	failedExecution(nil, { ok = true, result = { bots = {
		{ id = "bot-example-1", name = "Example Bot" },
		{ id = "bot-example-2", name = "Example Bot" },
	} } }, 0, "多个同名目标")
	failedExecution(nil, { ok = true, result = { bots = {
		{ id = "bot-example-id", name = "Example Bot" },
	} } }, 1, "退出码")

	local function newChatFailed(response, code, needle)
		local s = fixture(true)
		s:select(s.bots[1])
		s:setBotName(1, "Example Bot")
		confirmTarget(s)
		local first = s:lastTask()
		s:finishTask(0, { ok = true, result = { bots = {
			{ id = "bot-example-id", name = "Example Bot" },
		} } })
		local second = s:lastTask()
		assert(second ~= first)
		s:finishTask(code or 0, response)
		assert(#s.tasks == 2, "new-chat failure must not retry automatically")
		assert(s.alerts[#s.alerts]:find("手动核对", 1, true), s.alerts[#s.alerts])
		if needle then assert(s.alerts[#s.alerts]:find(needle, 1, true), s.alerts[#s.alerts]) end
		return s, second
	end

	newChatFailed("not json", 0, "结果未知")
	newChatFailed({ ok = false, error = "failed" }, 0, "结果未知")
	newChatFailed({ ok = true, error = "failed" }, 0, "结果未知")
	local exitFail, exitTask = newChatFailed({ ok = true, result = {} }, 7, "退出码")
	assert(exitTask.cleared and exitTask.terminated == false)

	local remoteMissingEnv = fixture(true)
	remoteMissingEnv:select(remoteMissingEnv.bots[1])
	remoteMissingEnv:setBotName(1, "Example Bot")
	remoteMissingEnv:setBotHost(1, "remote-host-a")
	confirmTarget(remoteMissingEnv)
	remoteMissingEnv:finishTask(0, { ok = true, result = { environments = {} } })
	assert(#remoteMissingEnv.tasks == 1)
	assert(remoteMissingEnv.alerts[#remoteMissingEnv.alerts]:find("未找到匹配主机", 1, true))

	local remoteAmbiguous = fixture(true)
	remoteAmbiguous:select(remoteAmbiguous.bots[1])
	remoteAmbiguous:setBotName(1, "Example Bot")
	remoteAmbiguous:setBotHost(1, "remote-host-a")
	confirmTarget(remoteAmbiguous)
	remoteAmbiguous:finishTask(0, { ok = true, result = { environments = {
		{ id = "env-1", name = "remote-host-a" },
		{ id = "env-2", name = "remote-host-a" },
	} } })
	assert(#remoteAmbiguous.tasks == 1)
	assert(remoteAmbiguous.alerts[#remoteAmbiguous.alerts]:find("多个远端环境", 1, true))

	local remoteEnvFail = fixture(true)
	remoteEnvFail:select(remoteEnvFail.bots[1])
	remoteEnvFail:setBotName(1, "Example Bot")
	remoteEnvFail:setBotHost(1, "remote-host-a")
	confirmTarget(remoteEnvFail)
	remoteEnvFail:finishTask(0, "not json")
	assert(#remoteEnvFail.tasks == 1)
	assert(remoteEnvFail.alerts[#remoteEnvFail.alerts]:find("不是有效 JSON", 1, true))
end)

local function newChatWriteFixture()
	local s = fixture(true)
	s:select(s.bots[1])
	s:setBotName(1, "Example Bot")
	confirmTarget(s)
	s:finishTask(0, { ok = true, result = { bots = {
		{ id = "bot-example-id", name = "Example Bot" },
	} } })
	local write = s:lastTask()
	assert(#s.tasks == 2 and write.running, "new-chat write task must be running")
	return s, write
end

test("new-chat scrubs inherited ORCA_AGENT_SESSION_ID while preserving other environment values", function()
	local s = fixture(true)
	s.inheritedEnv.ORCA_AGENT_SESSION_ID = "caller-session-id"
	s:select(s.bots[1])
	s:setBotName(1, "Example Bot")
	confirmTarget(s)
	local listTask = s:lastTask()
	assert(listTask.env.ORCA_AGENT_SESSION_ID == "caller-session-id")
	assert(not listTask.environmentSets)
	s:finishTask(0, { ok = true, result = { bots = {
		{ id = "bot-example-id", name = "Example Bot" },
	} } })
	local write = s:lastTask()
	assert(write.environmentSets == 1, "new-chat must set a filtered environment")
	assert(write.env.ORCA_AGENT_SESSION_ID == nil, "new-chat must not inherit ORCA_AGENT_SESSION_ID")
	assert(write.env.PATH == s.inheritedEnv.PATH, "new-chat must preserve PATH")
	assert(write.env.HOME == s.inheritedEnv.HOME, "new-chat must preserve other environment values")
	assert(taskArgs(write) == "bot\0new-chat\0--bot\0bot-example-id\0--environment\0local\0--json")
	s:finishTask(0, { ok = true, result = {} })
	assert(s.alerts[#s.alerts] == "已重开 Example Bot（本机）新聊天")
end)

test("new-chat aborts before start when environment isolation fails", function()
	local cases = {
		{ name = "environment read", patch = function(handle)
			handle.environment = function() error("environment unavailable") end
		end, needle = "无法读取 orca 子进程环境" },
		{ name = "environment set", patch = function(handle)
			handle.setEnvironment = function() return false end
		end, needle = "无法隔离 ORCA_AGENT_SESSION_ID" },
	}
	for _, case in ipairs(cases) do
		local s = fixture(true)
		s:select(s.bots[1])
		s:setBotName(1, "Example Bot")
		confirmTarget(s)
		s.onTaskCreated = function(handle)
			if #s.taskHandles == 2 then case.patch(handle) end
		end
		s:finishTask(0, { ok = true, result = { bots = {
			{ id = "bot-example-id", name = "Example Bot" },
		} } })
		assert(#s.tasks == 1, case.name .. " failure must not start new-chat")
		local failed = s.taskHandles[2]
		assert(failed and not failed.started and not failed.running, case.name)
		assert(failed.cleared, case.name .. " must release failed task callback")
		local alert = s.alerts[#s.alerts]
		assert(alert:find(case.needle, 1, true), alert)
		assert(alert:find("手动核对", 1, true), alert)
	end
end)

test("new-chat nonzero exit surfaces stdout JSON error.message", function()
	local s, write = newChatWriteFixture()
	local message = "Only the bot own Home Chat can start a new Home Chat"
	local stdout = '{"ok":false,"error":{"message":"Only the bot own Home Chat can start a new Home Chat"}}'
	s.jsonMap[stdout] = { ok = false, error = { message = message } }
	write:finish(1, stdout, "stderr should not win")
	local alert = s.alerts[#s.alerts]
	assert(alert:find("退出码 1", 1, true), alert)
	assert(alert:find(message, 1, true), alert)
	assert(not alert:find("stderr should not win", 1, true), alert)
	assert(alert:find("手动核对", 1, true), alert)
	assert(write.cleared and write.terminated == false)
end)

test("new-chat nonzero exit falls back to stderr summary when stdout is not JSON", function()
	local s, write = newChatWriteFixture()
	write:finish(1, "not json", "\n  Only the bot own Home Chat can start a new Home Chat  \r\nstack line\n")
	local alert = s.alerts[#s.alerts]
	assert(alert:find("退出码 1", 1, true), alert)
	assert(alert:find("Only the bot own Home Chat can start a new Home Chat", 1, true), alert)
	assert(not alert:find("stack line", 1, true), alert)
	assert(not alert:find("\n", 1, true) and not alert:find("\r", 1, true), alert)
	assert(alert:find("手动核对", 1, true), alert)
end)

test("new-chat nonzero exit falls back to exit code when output is empty", function()
	local s, write = newChatWriteFixture()
	write:finish(9, "", "  \n")
	local alert = s.alerts[#s.alerts]
	assert(alert:find("执行失败（退出码 9）", 1, true), alert)
	assert(alert:find("手动核对", 1, true), alert)
end)

test("new-chat JSON error.message internal newlines are cleaned", function()
	local s, write = newChatWriteFixture()
	local raw = '{"ok":false,"error":{"message":"first\\nsecond\\tline"}}'
	s.jsonMap[raw] = { ok = false, error = { message = "first\nsecond\tline" } }
	write:finish(1, raw, "")
	local alert = s.alerts[#s.alerts]
	assert(alert:find("first second line", 1, true), alert)
	assert(not alert:find("\n", 1, true) and not alert:find("\t", 1, true), alert)
	assert(utf8.len(alert) ~= nil, alert)
end)

test("new-chat error detail preserves 54 multibyte characters without byte truncation", function()
	local s, write = newChatWriteFixture()
	local detail = string.rep("错", 54)
	write:finish(2, "", detail)
	local alert = s.alerts[#s.alerts]
	assert(alert:find("执行失败（退出码 2）：" .. detail .. "；请手动核对结果", 1, true), alert)
	assert(not alert:find("...", 1, true), alert)
	assert(utf8.len(alert) ~= nil, "54 multibyte chars must stay valid UTF-8")
end)

test("new-chat error details collapse newlines and truncate long messages at codepoints", function()
	local s, write = newChatWriteFixture()
	write:finish(2, "", string.rep("错误", 120) .. "\nsecond line")
	local alert = s.alerts[#s.alerts]
	assert(alert:find("退出码 2", 1, true), alert)
	local truncated = string.rep("错误", 78) .. "错..."
	assert(alert:find(truncated, 1, true), alert)
	assert(not alert:find(string.rep("错误", 79), 1, true), alert)
	assert(not alert:find("\n", 1, true), alert)
	assert(utf8.len(alert) ~= nil, "truncation must keep valid UTF-8")
	assert(utf8.len(alert) < 250, alert)
end)

test("new-chat invalid UTF-8 error details safely fall back to exit code", function()
	local stderrCase, stderrWrite = newChatWriteFixture()
	stderrWrite:finish(3, "not json", "\255\254 broken")
	local stderrAlert = stderrCase.alerts[#stderrCase.alerts]
	assert(stderrAlert:find("执行失败（退出码 3）", 1, true), stderrAlert)
	assert(not stderrAlert:find("broken", 1, true), stderrAlert)
	assert(utf8.len(stderrAlert) ~= nil, stderrAlert)

	local jsonCase, jsonWrite = newChatWriteFixture()
	local raw = '{"ok":false,"error":{"message":"bad"}}'
	jsonCase.jsonMap[raw] = { ok = false, error = { message = "\255\254" } }
	jsonWrite:finish(4, raw, "")
	local jsonAlert = jsonCase.alerts[#jsonCase.alerts]
	assert(jsonAlert:find("执行失败（退出码 4）", 1, true), jsonAlert)
	assert(utf8.len(jsonAlert) ~= nil, jsonAlert)
end)

test("new-chat error details redact bearer and credential values", function()
	local cases = {
		{ detail = "upstream rejected Bearer raw-bearer-secret",
			secrets = { "Bearer", "raw-bearer-secret" } },
		{ detail = "Authorization: Bearer auth-secret; api_key=api-secret; token: tok-secret",
			secrets = { "Bearer", "auth-secret", "api-secret", "tok-secret" } },
	}
	for _, case in ipairs(cases) do
		local s, write = newChatWriteFixture()
		write:finish(1, "", case.detail)
		local alert = s.alerts[#s.alerts]
		for _, secret in ipairs(case.secrets) do
			assert(not alert:find(secret, 1, true), "leaked " .. secret .. ": " .. alert)
		end
		assert(alert:find("[REDACTED]", 1, true), alert)
	end
end)

test("stop releases confirmation timers, active new-chat tasks and hotkey resources", function()
	local pending = fixture(true)
	pending:select(pending.bots[1])
	pending:setBotName(1, "Example Bot")
	pending:newChatKey()
	local confirmTimer = pending.timers[#pending.timers]
	pending.module.stop()
	assert(confirmTimer.stopped, "confirmation timer must stop on cleanup")
	assert(pending.orcaWindowWatcherActive == 0, "confirmation window watcher must stop on cleanup")
	assert(pending.orcaAppWatcherActive == 0, "confirmation app watcher must stop on cleanup")
	assert(pending.keys.n.deleted and pending.keys.n.enabled == false)
	assert(#pending.tasks == 0 and pending.module.hotkeys == nil and pending.module.cleanup == nil)
	local alertsBefore = #pending.alerts
	pending:fire(confirmTimer)
	pending.keys.n.callback()
	assert(#pending.alerts == alertsBefore and #pending.tasks == 0)

	local active = fixture(true)
	active:select(active.bots[1])
	active:setBotName(1, "Example Bot")
	confirmTarget(active)
	local runningTask = active:lastTask()
	local taskTimer = active.timers[#active.timers]
	active.module.stop()
	assert(runningTask.terminated and runningTask.cleared, "active task must be terminated and callback released")
	assert(taskTimer.stopped, "task timeout timer must stop on cleanup")
	assert(active.keys.n.deleted and active.keys.n.enabled == false)
	assert(#active.tasks == 1 and active.module.hotkeys == nil and active.module.cleanup == nil)
	local beforeAlerts = #active.alerts
	active:fire(taskTimer)
	assert(#active.alerts == beforeAlerts, "late timeout callback after stop must stay silent")
end)


local function pressTwiceFailure(s, needle)
	local alertsBefore = #s.alerts
	s:newChatKey()
	s:newChatKey()
	assert(#s.tasks == 0, "rejected target must not create tasks")
	assert(#s.alerts >= alertsBefore + 1)
	local last = s.alerts[#s.alerts]
	if needle then
		assert(last:find(needle, 1, true), "missing alert text '" .. needle .. "': " .. tostring(last))
	end
end

test("Orca CLI path resolves absolute executable and rejects missing/non-executable CLI", function()
	local missing = fixture(true)
	missing:select(missing.bots[1])
	missing:setBotName(1, "Example Bot")
	missing.cliMissing = true
	pressTwiceFailure(missing, "Orca CLI")
	assert(#missing.taskHandles == 0, "missing CLI must not create hs.task")

	local nonexec = fixture(true)
	nonexec:select(nonexec.bots[1])
	nonexec:setBotName(1, "Example Bot")
	nonexec.cliPermissions = "rw-r--r--"
	pressTwiceFailure(nonexec, "Orca CLI")
	assert(#nonexec.taskHandles == 0, "non-executable CLI must not create hs.task")

	local custom = fixture(true, { expectedCliPath = "/custom/orca" })
	custom.cliPathOverride = "/custom/orca"
	custom.module.orcaCliResolver = function() return "/custom/orca" end
	custom:select(custom.bots[1])
	custom:setBotName(1, "Example Bot")
	confirmTarget(custom)
	assert(custom:lastTask().path == "/custom/orca")
end)

test("AX scan fails closed on isValid errors, depth limits, empty text and host read errors", function()
	local invalid = fixture(true)
	invalid:select(invalid.bots[1])
	invalid.window.ax.isValid = function() error("isValid failed") end
	invalid:newChatKey()
	assert(#invalid.tasks == 0 and invalid.alerts[1]:find("有效性", 1, true), invalid.alerts[1])

	local deep = fixture(true)
	deep:select(deep.bots[1])
	local parent = deep.window.ax
	for _ = 1, 270 do
		local nextNode = deep.node("AXGroup", { AXDOMClassList = { "wrapper" } })
		nextNode.attrs.AXChildren = {}
		parent.attrs.AXChildren[#parent.attrs.AXChildren + 1] = nextNode
		parent = nextNode
	end
	deep:newChatKey()
	assert(#deep.tasks == 0 and deep.alerts[1]:find("深度上限", 1, true), deep.alerts[1])

	local emptyName = fixture(true)
	emptyName:select(emptyName.bots[1])
	emptyName.bots[1].nameText.attrs.AXValue = ""
	local later = emptyName.node("AXStaticText", { AXValue = "LaterName" })
	table.insert(emptyName.bots[1].attrs.AXChildren, later)
	emptyName:newChatKey()
	assert(#emptyName.tasks == 0 and emptyName.alerts[1]:find("无法识别当前 Bot 名称", 1, true), emptyName.alerts[1])

	local nameError = fixture(true)
	nameError:select(nameError.bots[1])
	nameError.bots[1].nameText.readError = "AXValue"
	table.insert(nameError.bots[1].attrs.AXChildren, nameError.node("AXStaticText", { AXValue = "LaterName" }))
	nameError:newChatKey()
	assert(#nameError.tasks == 0 and nameError.alerts[1]:find("AX 查询失败", 1, true), nameError.alerts[1])

	local emptyHost = fixture(true)
	emptyHost:select(emptyHost.bots[1])
	emptyHost:setBotName(1, "Example Bot")
	emptyHost:setBotHost(1, "remote-host-a")
	emptyHost.bots[1].hostImage.attrs.AXDescription = ""
	emptyHost:newChatKey()
	assert(#emptyHost.tasks == 0 and emptyHost.alerts[1]:find("远端主机标签", 1, true), emptyHost.alerts[1])

	local hostError = fixture(true)
	hostError:select(hostError.bots[1])
	hostError:setBotName(1, "Example Bot")
	hostError:setBotHost(1, "remote-host-a")
	hostError.bots[1].hostImage.readError = "AXDescription"
	hostError:newChatKey()
	assert(#hostError.tasks == 0 and hostError.alerts[1]:find("AX 查询失败", 1, true), hostError.alerts[1])

	local ambiguous = fixture(true)
	ambiguous:select(ambiguous.bots[1])
	ambiguous:setBotName(1, "Example Bot")
	ambiguous:setBotHost(1, "remote-host-a")
	table.insert(ambiguous.bots[1].attrs.AXChildren, ambiguous.node("AXImage", {
		AXDescription = "Runs on remote-host-b",
	}))
	ambiguous:newChatKey()
	assert(#ambiguous.tasks == 0 and ambiguous.alerts[1]:find("多个远端主机标签", 1, true), ambiguous.alerts[1])
end)

test("Home tab requires non-empty AXTitle exact Home prefix and main group active tab", function()
	local invalidTitles = {
		{ title = nil },
		{ title = "" },
		{ title = "Home Chat" },
		{ title = "Not Home" },
		{ title = "Home: the bot's main chatroom" },
		{ title = "Home: something else" },
		{ title = "X Home: the bot's main chat. Its memory lands here." },
		{ title = "Home, Home: something else" },
		{ title = "Home, Home: the bot's main chatroom" },
		{ title = "Home, Side chat: another topic" },
		{ title = "Home, Home, Home: the bot's main chat" },
	}
	local testedTitles = 0
	for i = 1, #invalidTitles do
		local s = fixture(true)
		s:select(s.bots[1])
		s:setBotName(1, "Example Bot")
		s.homeTab.attrs.AXTitle = invalidTitles[i].title
		pressTwiceFailure(s)
		testedTitles = testedTitles + 1
	end
	assert(testedTitles == 11, "all invalid Home title cases must execute")

	for _, title in ipairs({
		"Home",
		"Home: the bot's main chat",
		"Home: the bot's main chat. Its memory lands here.",
		"Home: the bot\u{2019}s main chat. Its memory lands here.",
		"Home, Home: the bot's main chat. Its memory, automations and requests from others land here.",
		"Home, Home: the bot\u{2019}s main chat. Its memory, automations and requests from others land here.",
	}) do
		local s = fixture(true)
		s:select(s.bots[1])
		s:setBotName(1, "Example Bot")
		s.homeTab.attrs.AXTitle = title
		confirmTarget(s, "重开 Example Bot（本机）新聊天")
	end

	local secondary = fixture(true)
	secondary:select(secondary.bots[1])
	secondary.homeTab.attrs.AXTitle = "Other"
	local group2 = secondary.node("AXGroup", {
		AXDOMClassList = { "group/tab-group" },
		AXChildren = {
			secondary.node("AXButton", {
				AXDOMClassList = { "bg-pill-active-bg" },
				AXTitle = "Home",
			}),
		},
	})
	secondary:addWindowChild(group2)
	pressTwiceFailure(secondary)

	local mainEmpty = fixture(true)
	mainEmpty:select(mainEmpty.bots[1])
	mainEmpty.homeTab.attrs.AXDOMClassList = { "bg-pill-bg" }
	mainEmpty.homeTab.attrs.AXTitle = "Other"
	local secondaryHome = mainEmpty.node("AXGroup", {
		AXDOMClassList = { "group/tab-group" },
		AXChildren = {
			mainEmpty.node("AXButton", {
				AXDOMClassList = { "bg-pill-active-bg" },
				AXTitle = "Home",
			}),
		},
	})
	mainEmpty:addWindowChild(secondaryHome)
	pressTwiceFailure(mainEmpty)

	local outsideSidebarAccepted = fixture(true)
	outsideSidebarAccepted:select(outsideSidebarAccepted.bots[1])
	outsideSidebarAccepted:setBotName(1, "Example Bot")
	outsideSidebarAccepted:addWindowChild(outsideSidebarAccepted.node("AXGroup", {
		AXDOMClassList = { "right-sidebar" },
		AXChildren = {
			outsideSidebarAccepted.node("AXButton", {
				AXDOMClassList = { "bg-pill-active-bg" },
				AXTitle = "Home",
			}),
		},
	}))
	confirmTarget(outsideSidebarAccepted, "重开 Example Bot（本机）新聊天")

	local outsideSidebarRejected = fixture(true)
	outsideSidebarRejected:select(outsideSidebarRejected.bots[1])
	outsideSidebarRejected:setBotName(1, "Example Bot")
	outsideSidebarRejected.homeTab.attrs.AXTitle = "Side chat"
	outsideSidebarRejected:addWindowChild(outsideSidebarRejected.node("AXGroup", {
		AXDOMClassList = { "right-sidebar" },
		AXChildren = {
			outsideSidebarRejected.node("AXButton", {
				AXDOMClassList = { "bg-pill-active-bg" },
				AXTitle = "Home",
			}),
		},
	}))
	pressTwiceFailure(outsideSidebarRejected, "不是 Home 聊天")
end)

test("history chat rows at depth 41 are rejected with a single class snapshot", function()
	local deepChat = fixture(true)
	deepChat:select(deepChat.bots[1])
	deepChat:setBotName(1, "Example Bot")
	local parent = deepChat.window.ax
	local previous
	for _ = 1, 45 do
		local wrapper = deepChat.node("AXGroup", { AXDOMClassList = { "wrapper" } })
		wrapper.attrs.AXChildren = {}
		parent.attrs.AXChildren[#parent.attrs.AXChildren + 1] = wrapper
		parent = wrapper
		previous = wrapper
	end
	local chat = deepChat.node("AXGroup", {
		AXDOMClassList = { "group/bot-chat", "bg-sidebar-accent" },
	})
	previous.attrs.AXChildren = { chat }
	deepChat:newChatKey()
	assert(#deepChat.tasks == 0 and deepChat.alerts[1]:find("活动历史聊天", 1, true), deepChat.alerts[1])

	local snapshot = fixture(true)
	snapshot:select(snapshot.bots[1])
	snapshot:setBotName(1, "Example Bot")
	local row = snapshot.node("AXGroup", {
		AXDOMClassList = { "group/bot-chat", "bg-sidebar-accent" },
	})
	local original = row.attributeValue
	local classReads = 0
	function row:attributeValue(key)
		if key == "AXDOMClassList" then classReads = classReads + 1 end
		return original(self, key)
	end
	snapshot:addWindowChild(row)
	snapshot:newChatKey()
	assert(#snapshot.tasks == 0 and snapshot.alerts[1]:find("活动历史聊天", 1, true))
	assert(classReads == 1, "chat row class list must be read once, got " .. classReads)
end)

test("revalidation after async validation cancels new-chat on any change", function()
	local function checkCancelled(mutate, needle)
		local s = fixture(true)
		s:select(s.bots[1])
		s:setBotName(1, "Example Bot")
		confirmTarget(s)
		assert(#s.tasks == 1)
		local task = s:lastTask()
		mutate(s)
		if task.running then
			s:finishTask(0, { ok = true, result = { bots = {
				{ id = "bot-example-id", name = "Example Bot" },
			} } })
		end
		assert(task.cleared and not task.running, "in-flight validation must be cancelled or settled")
		assert(#s.tasks == 1, "changed state must not start new-chat")
		local last = s.alerts[#s.alerts]
		assert(last:find("取消", 1, true), "expected cancellation HUD: " .. tostring(last))
		if needle then assert(last:find(needle, 1, true), last) end
		return s
	end

	checkCancelled(function(s) s:activate(s.other) end, "焦点")
	checkCancelled(function(s) s:openMaccyPanel() end, "Maccy")
	checkCancelled(function(s) s.window.rect.x = s.window.rect.x + 17 end, "变化")
	checkCancelled(function(s) s:select(s.bots[2]) end, "变化")
	checkCancelled(function(s)
		s:setBotHost(1, "remote-host-a")
	end, "变化")
	checkCancelled(function(s) s.homeTab.attrs.AXTitle = "Side chat" end, "Home")
	checkCancelled(function(s)
		s:addWindowChild(s.node("AXGroup", {
			AXDOMClassList = { "group/bot-chat", "bg-sidebar-accent" },
		}))
	end, "历史聊天")
	checkCancelled(function(s) s.list.readError = "AXChildren" end, "AX 查询失败")

	local remote = fixture(true)
	remote:select(remote.bots[1])
	remote:setBotName(1, "Example Bot")
	remote:setBotHost(1, "remote-host-a")
	confirmTarget(remote)
	assert(#remote.tasks == 1)
	remote.window.rect.x = remote.window.rect.x + 9
	remote:finishTask(0, { ok = true, result = { environments = {
		{ id = "env-1", name = "remote-host-a" },
	} } })
	assert(#remote.tasks == 1, "remote env validation must recheck before bot list")
	assert(remote.alerts[#remote.alerts]:find("取消", 1, true))
end)

test("Bot switches, window title events, read failures and Maccy open clear pending confirmation immediately", function()
	local selectSwitch = fixture(true)
	selectSwitch:select(selectSwitch.bots[1])
	selectSwitch:setBotName(1, "Example Bot")
	selectSwitch:newChatKey()
	local timer = selectSwitch.timers[#selectSwitch.timers]
	assert(selectSwitch.orcaWindowWatcherActive == 1)
	local ok, reason = selectSwitch.module.select(2)
	assert(ok == true and reason == nil)
	assert(timer.stopped, "selecting another Bot must stop confirmation timer")
	assert(selectSwitch.orcaWindowWatcherActive == 0, "confirmation window watcher must stop")
	assert(#selectSwitch.tasks == 0)
	selectSwitch:newChatKey()
	assert(#selectSwitch.tasks == 0 and selectSwitch.alerts[#selectSwitch.alerts]:find("Bot 2", 1, true))
	local okBack = selectSwitch.module.select(1)
	assert(okBack == true)
	assert(#selectSwitch.tasks == 0)

	local titleEvent = fixture(true)
	titleEvent:select(titleEvent.bots[1])
	titleEvent:setBotName(1, "Example Bot")
	titleEvent:newChatKey()
	local titleTimer = titleEvent.timers[#titleEvent.timers]
	titleEvent:dispatchOrcaWindowEvent("AXTitleChanged")
	assert(titleTimer.stopped and titleEvent.orcaWindowWatcherActive == 0)
	titleEvent:newChatKey()
	assert(#titleEvent.tasks == 0 and titleEvent.alerts[#titleEvent.alerts]:find("再按一次", 1, true))

	local readError = fixture(true)
	readError:select(readError.bots[1])
	readError:setBotName(1, "Example Bot")
	readError:newChatKey()
	local readTimer = readError.timers[#readError.timers]
	readError.list.readError = "AXChildren"
	readError:newChatKey()
	assert(readTimer.stopped)
	assert(#readError.tasks == 0 and readError.alerts[#readError.alerts]:find("AX 查询失败", 1, true))
	readError.list.readError = nil
	readError:newChatKey()
	assert(#readError.tasks == 0 and readError.alerts[#readError.alerts]:find("再按一次", 1, true))

	local panel = fixture(true)
	panel:select(panel.bots[1])
	panel:setBotName(1, "Example Bot")
	panel:newChatKey()
	local panelTimer = panel.timers[#panel.timers]
	panel:openMaccyPanel()
	assert(panelTimer.stopped and panel.orcaWindowWatcherActive == 0)
end)

test("bot list validation enforces explicit environment, proxy filtering and unique id/name routing", function()
	local remoteLocalId = fixture(true)
	remoteLocalId:select(remoteLocalId.bots[1])
	remoteLocalId:setBotName(1, "Example Bot")
	remoteLocalId:setBotHost(1, "remote-host-a")
	confirmTarget(remoteLocalId)
	remoteLocalId:finishTask(0, { ok = true, result = { environments = {
		{ id = "local", name = "remote-host-a" },
	} } })
	assert(#remoteLocalId.tasks == 1 and remoteLocalId.alerts[#remoteLocalId.alerts]:find("local", 1, true))

	local remoteProxy = fixture(true)
	remoteProxy:select(remoteProxy.bots[1])
	remoteProxy:setBotName(1, "Example Bot")
	remoteProxy:setBotHost(1, "remote-host-a")
	confirmTarget(remoteProxy)
	remoteProxy:finishTask(0, { ok = true, result = { environments = {
		{ id = "env-1", name = "remote-host-a" },
	} } })
	assert(taskArgs(remoteProxy:lastTask()) == "bot\0list\0--environment\0env-1\0--json")
	remoteProxy:finishTask(0, { ok = true, result = { bots = {
		{ id = "proxy", name = "Example Bot", server = {} },
		{ id = "remote-real", name = "Example Bot" },
	} } })
	assert(#remoteProxy.tasks == 3)
	assert(taskArgs(remoteProxy:lastTask())
		== "bot\0new-chat\0--bot\0remote-real\0--environment\0env-1\0--json")

	local remoteOnlyProxy = fixture(true)
	remoteOnlyProxy:select(remoteOnlyProxy.bots[1])
	remoteOnlyProxy:setBotName(1, "Example Bot")
	remoteOnlyProxy:setBotHost(1, "remote-host-a")
	confirmTarget(remoteOnlyProxy)
	remoteOnlyProxy:finishTask(0, { ok = true, result = { environments = {
		{ id = "env-1", name = "remote-host-a" },
	} } })
	remoteOnlyProxy:finishTask(0, { ok = true, result = { bots = {
		{ id = "proxy", name = "Example Bot", server = {} },
	} } })
	assert(#remoteOnlyProxy.tasks == 2, "proxy rows must be filtered for remote list too")
	assert(remoteOnlyProxy.alerts[#remoteOnlyProxy.alerts]:find("唯一目标", 1, true))

	local function localBotListCase(bots, needle)
		local s = fixture(true)
		s:select(s.bots[1])
		s:setBotName(1, "Example Bot")
		confirmTarget(s)
		s:finishTask(0, { ok = true, result = { bots = bots } })
		assert(#s.tasks == 1, "invalid bot list must not start new-chat")
		local last = s.alerts[#s.alerts]
		if needle then assert(last:find(needle, 1, true), last) end
	end
	localBotListCase({ { name = "Example Bot" } }, "唯一 ID")
	localBotListCase({
		{ id = "dup-id", name = "Example Bot" },
		{ id = "dup-id", name = "Other" },
	}, "重复 ID")
	localBotListCase({
		{ id = "dup-id", name = "Proxy", server = {} },
		{ id = "dup-id", name = "Example Bot" },
	}, "重复 ID")
	localBotListCase({
		{ id = "Example Bot", name = "Other" },
	}, "ID 优先")
end)

test("single AX traversal handles wide windows within limits without excessive reads", function()
	local s = fixture(true)
	s:select(s.bots[1])
	s:setBotName(1, "Example Bot")
	s:newChatKey() -- confirmation prompt; scan happens on both presses
	local wrapper = s.node("AXGroup", { AXDOMClassList = { "wide-wrapper" } })
	local children = {}
	local reads = 0
	for i = 1, 2500 do
		local item = s.node("AXGroup", { AXDOMClassList = { "wide-item" } })
		local original = item.attributeValue
		function item:attributeValue(key)
			reads = reads + 1
			return original(self, key)
		end
		children[i] = item
	end
	wrapper.attrs.AXChildren = children
	s:addWindowChild(wrapper)
	reads = 0
	s:newChatKey()
	assert(#s.tasks == 1, "wide AX tree within limits must still work")
	assert(reads < 18000, "single traversal read too many attributes: " .. reads)
end)



test("image description snapshots and adjacent untitled active tabs fail closed", function()
	local missingHost = fixture(true)
	missingHost:select(missingHost.bots[1])
	missingHost:setBotName(1, "Example Bot")
	missingHost:setBotHost(1, "remote-host-a")
	local image = missingHost.bots[1].hostImage
	image.attrs.AXDescription = nil
	image.attrs.AXTitle = nil
	image.attrs.AXValue = nil
	image.attrs.AXHelp = nil
	missingHost:newChatKey()
	assert(#missingHost.tasks == 0 and missingHost.alerts[1]:find("远端主机标签", 1, true))

	local nonStringHost = fixture(true)
	nonStringHost:select(nonStringHost.bots[1])
	nonStringHost:setBotName(1, "Example Bot")
	nonStringHost:setBotHost(1, "remote-host-a")
	nonStringHost.bots[1].hostImage.attrs.AXDescription = 123
	nonStringHost:newChatKey()
	assert(#nonStringHost.tasks == 0 and nonStringHost.alerts[1]:find("远端主机标签", 1, true))

	local unknownPlusValid = fixture(true)
	unknownPlusValid:select(unknownPlusValid.bots[1])
	unknownPlusValid:setBotName(1, "Example Bot")
	unknownPlusValid:setBotHost(1, "remote-host-a")
	table.insert(unknownPlusValid.bots[1].attrs.AXChildren, unknownPlusValid.node("AXImage", {}))
	unknownPlusValid:newChatKey()
	assert(#unknownPlusValid.tasks == 0 and unknownPlusValid.alerts[1]:find("远端主机标签", 1, true),
		"nil image description must not be dropped from the array")

	local adjacent = fixture(true)
	adjacent:select(adjacent.bots[1])
	adjacent:setBotName(1, "Example Bot")
	local untitled = adjacent.node("AXButton", {
		AXDOMClassList = { "bg-pill-active-bg" },
		AXTitle = nil,
	})
	adjacent:addTab(untitled)
	adjacent:newChatKey()
	assert(#adjacent.tasks == 0 and adjacent.alerts[1]:find("多个活动标签页", 1, true),
		"untitled active pill must still count toward activeCount")
end)

test("in-flight validation is invalidated immediately by events and late callbacks are ignored", function()
	local function startJob()
		local s = fixture(true)
		s:select(s.bots[1])
		s:setBotName(1, "Example Bot")
		confirmTarget(s)
		local task = s:lastTask()
		local callback = task.callback
		assert(task.running and callback)
		return s, task, callback
	end

	local maccy, maccyTask, maccyCb = startJob()
	maccy:openMaccyPanel()
	assert(maccyTask.terminated and maccyTask.cleared and not maccyTask.running)
	local maccyJson = maccy:json({ ok = true, result = { bots = {
		{ id = "bot-example-id", name = "Example Bot" },
	} } })
	maccyCb(0, maccyJson, "")
	assert(#maccy.tasks == 1, "late callback after Maccy open must not start new-chat")
	assert(#maccy.alerts == 2 and maccy.alerts[2]:find("取消", 1, true))

	local botSwitch, botTask, botCb = startJob()
	local ok, reason = botSwitch.module.select(2)
	assert(ok == true and reason == nil)
	assert(botTask.terminated and botTask.cleared and not botTask.running)
	local botJson = botSwitch:json({ ok = true, result = { bots = {
		{ id = "bot-example-id", name = "Example Bot" },
	} } })
	botCb(0, botJson, "")
	assert(#botSwitch.tasks == 1, "late callback after Bot switch must not start new-chat")

	local tab, tabTask, tabCb = startJob()
	tab:dispatchOrcaWindowEvent("AXTitleChanged")
	assert(tabTask.terminated and tabTask.cleared and not tabTask.running)
	local tabJson = tab:json({ ok = true, result = { bots = {
		{ id = "bot-example-id", name = "Example Bot" },
	} } })
	tabCb(0, tabJson, "")
	assert(#tab.tasks == 1, "late callback after tab change must not start new-chat")

	local focus, focusTask = startJob()
	focus:activate(focus.other)
	assert(focusTask.terminated and focusTask.cleared and not focusTask.running)
	assert(#focus.tasks == 1)

	local uncachedMaccy = fixture(true)
	uncachedMaccy:select(uncachedMaccy.bots[1])
	uncachedMaccy:setBotName(1, "Example Bot")
	confirmTarget(uncachedMaccy)
	local panelWindow = uncachedMaccy.maccyWindow({ standard = false, visible = true })
	uncachedMaccy:setMaccyWindows({ panelWindow })
	uncachedMaccy:finishTask(0, { ok = true, result = { bots = {
		{ id = "bot-example-id", name = "Example Bot" },
	} } })
	assert(#uncachedMaccy.tasks == 1, "uncached Maccy panel must still block new-chat")
	assert(uncachedMaccy.alerts[#uncachedMaccy.alerts]:find("Maccy", 1, true))
end)

test("same-app window switch events and focusedWindow/frame failures cancel confirmation", function()
	local appSwitch = fixture(true)
	appSwitch:select(appSwitch.bots[1])
	appSwitch:setBotName(1, "Example Bot")
	appSwitch:newChatKey()
	local timer = appSwitch.timers[#appSwitch.timers]
	assert(appSwitch.orcaWindowWatcherActive == 1 and appSwitch.orcaAppWatcherActive == 1)
	appSwitch:setWindow(2)
	appSwitch:dispatchOrcaAppEvent("AXFocusedWindowChanged")
	assert(timer.stopped, "same-app window switch event must stop confirmation timer")
	assert(appSwitch.orcaWindowWatcherActive == 0 and appSwitch.orcaAppWatcherActive == 0)
	assert(#appSwitch.tasks == 0)
	appSwitch:select(appSwitch.bots[1])
	appSwitch:setBotName(1, "Example Bot")
	appSwitch:newChatKey()
	assert(#appSwitch.tasks == 0 and appSwitch.alerts[#appSwitch.alerts]:find("再按一次", 1, true))

	local focusError = fixture(true)
	focusError:select(focusError.bots[1])
	focusError:setBotName(1, "Example Bot")
	focusError:newChatKey()
	local errorTimer = focusError.timers[#focusError.timers]
	focusError.focusedWindowError = true
	focusError:newChatKey()
	assert(errorTimer.stopped and focusError.orcaWindowWatcherActive == 0 and focusError.orcaAppWatcherActive == 0)
	assert(#focusError.tasks == 0 and focusError.alerts[#focusError.alerts]:find("失败", 1, true))

	local nilFrame = fixture(true)
	nilFrame:select(nilFrame.bots[1])
	nilFrame:setBotName(1, "Example Bot")
	nilFrame:newChatKey()
	local frameTimer = nilFrame.timers[#nilFrame.timers]
	nilFrame.window.rect = nil
	nilFrame:newChatKey()
	assert(frameTimer.stopped and #nilFrame.tasks == 0)
	assert(nilFrame.alerts[#nilFrame.alerts]:find("失败", 1, true))
end)

test("sr-only status labels are ignored for Bot names but sr-only host icons still mark remote Bots", function()
	local s = fixture(true)
	s:select(s.bots[1])
	s:setBotName(1, "Beta Bot")
	local srOnly = s.node("AXGroup", { AXDOMClassList = { "sr-only" } })
	local working = s.node("AXStaticText", { AXValue = "Working" })
	working.attrs.AXParent = srOnly
	srOnly.attrs.AXParent = s.bots[1]
	srOnly.attrs.AXChildren = { working }
	table.insert(s.bots[1].attrs.AXChildren, 1, srOnly)
	confirmTarget(s, "重开 Beta Bot（本机）新聊天")
	assert(#s.tasks == 1, "local Bot name should come from the title, not the sr-only status")
	assert(taskArgs(s:lastTask()) == "bot\0list\0--environment\0local\0--json")
	s:finishTask(0, { ok = true, result = { bots = {} } })

	-- A remote host icon wrapped in sr-only must still identify the Bot as remote.
	local remote = fixture(true)
	remote:select(remote.bots[1])
	remote:setBotName(1, "Beta Bot")
	remote:setBotHost(1, "remote-host-a")
	local host = remote.bots[1].hostImage
	for index, child in ipairs(remote.bots[1].attrs.AXChildren) do
		if child == host then table.remove(remote.bots[1].attrs.AXChildren, index) break end
	end
	local hostSrOnly = remote.node("AXGroup", { AXDOMClassList = { "sr-only" } })
	hostSrOnly.attrs.AXParent = remote.bots[1]
	hostSrOnly.attrs.AXChildren = { host }
	host.attrs.AXParent = hostSrOnly
	table.insert(remote.bots[1].attrs.AXChildren, 1, hostSrOnly)
	confirmTarget(remote, "重开 Beta Bot（remote-host-a）新聊天")
	assert(taskArgs(remote:lastTask()) == "environment\0list\0--json",
		"sr-only host marker must keep Cmd+Opt+N remote: " .. taskArgs(remote:lastTask()))
end)

test("case-insensitive Bot names, reserved Local env IDs and Unread Bot names", function()
	local caseInsensitive = fixture(true)
	caseInsensitive:select(caseInsensitive.bots[1])
	caseInsensitive:setBotName(1, "Example Bot")
	confirmTarget(caseInsensitive)
	caseInsensitive:finishTask(0, { ok = true, result = { bots = {
		{ id = "bot-1", name = "example bot" },
	} } })
	assert(#caseInsensitive.tasks == 2, "Bot name comparison must ignore case")
	assert(taskArgs(caseInsensitive:lastTask())
		== "bot\0new-chat\0--bot\0bot-1\0--environment\0local\0--json")

	local caseDuplicate = fixture(true)
	caseDuplicate:select(caseDuplicate.bots[1])
	caseDuplicate:setBotName(1, "Example Bot")
	confirmTarget(caseDuplicate)
	caseDuplicate:finishTask(0, { ok = true, result = { bots = {
		{ id = "bot-1", name = "example bot" },
		{ id = "bot-2", name = "EXAMPLE BOT" },
	} } })
	assert(#caseDuplicate.tasks == 1 and caseDuplicate.alerts[#caseDuplicate.alerts]:find("多个同名", 1, true))

	for _, envId in ipairs({ " Local ", "LOCAL", "local", '"local"', " 'LoCaL' ", '" local "' }) do
		local reserved = fixture(true)
		reserved:select(reserved.bots[1])
		reserved:setBotName(1, "Example Bot")
		reserved:setBotHost(1, "remote-host-a")
		confirmTarget(reserved)
		reserved:finishTask(0, { ok = true, result = { environments = {
			{ id = envId, name = "remote-host-a" },
		} } })
		assert(#reserved.tasks == 1, "reserved env id must not start bot list: " .. envId)
		assert(reserved.alerts[#reserved.alerts]:find("local", 1, true))
	end

	local unreadName = fixture(true)
	unreadName:select(unreadName.bots[1])
	unreadName:setBotName(1, "Unread")
	confirmTarget(unreadName, "重开 Unread（本机）新聊天")
	assert(#unreadName.tasks == 1)
end)

test("attribute-only historical chat rows are rejected", function()
	local attributeRows = {
		{ AXDataBotSidebarChat = true, AXAriaCurrent = "true", AXSelected = false },
		{ AXDataBotSidebarChat = true, AXSelected = true },
		{ ["data-bot-sidebar-chat"] = "", AXAriaCurrent = "true", AXSelected = false },
		{ ["data-bot-sidebar-chat"] = "", AXSelected = true },
		{ AXDOMClassList = { "data-bot-sidebar-chat" }, AXAriaCurrent = "page" },
		{ AXDOMClassList = { "bg-sidebar-accent" }, AXAriaCurrent = true },
	}
	for _, attrs in ipairs(attributeRows) do
		local s = fixture(true)
		s:select(s.bots[1])
		s:setBotName(1, "Example Bot")
		local row = s.node("AXGroup", attrs)
		s:addWindowChild(row)
		s:newChatKey()
		assert(#s.tasks == 0 and #s.alerts == 1)
		assert(s.alerts[1]:find("活动历史聊天", 1, true), s.alerts[1])
	end
end)


local function exampleBotFixture()
	local s = fixture(true)
	s:select(s.bots[1])
	s:setBotName(1, "Example Bot")
	return s
end

local function finishExampleBotList(s)
	s:finishTask(0, { ok = true, result = { bots = { { id = "stable-id", name = "Example Bot" } } } })
end

test("generic image titles cannot hide a remote AXHelp marker", function()
	local s = exampleBotFixture()
	s:setBotHost(1, "server-a")
	local image = s.bots[1].hostImage
	image.attrs.AXDescription = nil
	image.attrs.AXTitle = "Server"
	image.attrs.AXHelp = "Runs on server-a"
	confirmTarget(s, "Example Bot（server-a）")
	assert(taskArgs(s:lastTask()) == "environment\0list\0--json")
end)

test("malformed, conflicting or unreadable secondary image attributes block confirmation", function()
	for _, mutate in ipairs({
		function(i) i.attrs.AXHelp = "Runs on " end,
		function(i) i.attrs.AXHelp = "Runs on : " end,
		function(i) i.attrs.AXTitle = "Server: Runs on " end,
		function(i) i.attrs.AXTitle = "Runs on server-b" end,
		function(i) i.readError = "AXHelp" end,
		function(i) i.readFailure = "AXTitle" end,
	}) do
		local s = exampleBotFixture()
		s:setBotHost(1, "server-a")
		mutate(s.bots[1].hostImage)
		pressTwiceFailure(s)
	end
end)

test("changes at the last AX node block submission even before notifications arrive", function()
	for _, mutate in ipairs({
		function(s) s:openMaccyPanel(nil, { async = true }) end,
		function(s) s:select(s.bots[2]) end,
		function(s) s:setBotName(1, "Other") end,
		function(s) s:setBotHost(1, "server-a") end,
		function(s) s.homeTab.attrs.AXTitle = "Other" end,
		function(s) s.axApp.attrs.AXFocusedUIElement = s.node("AXButton") end,
		function(s) s.section.attrs.AXChildren = {} end,
		function(s) s.front = s.other end,
		function(s) s:dispatchOrcaWindowEvent("AXTitleChanged") end,
	}) do
		local s = exampleBotFixture()
		confirmTarget(s)
		local tail = s.node("AXGroup")
		local read = tail.attributeValue
		function tail:attributeValue(key)
			if key == "AXChildren" then mutate(s) end
			return read(self, key)
		end
		s:addWindowChild(tail)
		finishExampleBotList(s)
		assert(#s.tasks == 1 and s.alerts[#s.alerts]:find("取消", 1, true))
	end
end)

test("the final start guard also covers changes while constructing a write task", function()
	for _, mutate in ipairs({
		function(s) s:openMaccyPanel(nil, { async = true }) end,
		function(s) s.window.rect.x = 1 end,
		function(s) s.axApp.attrs.AXFocusedUIElement = nil end,
		function(s) s.applicationsError = true end,
		function(s) s:setMaccyWindows({ s.maccyWindow({ visibleError = true }) }) end,
		function(s) s.front = s.other end,
		function(s) s:dispatchOrcaAppEvent("AXFocusedUIElementChanged") end,
	}) do
		local s = exampleBotFixture()
		confirmTarget(s)
		s.onTaskCreated = function() mutate(s) end
		finishExampleBotList(s)
		assert(#s.tasks == 1)
		for _, handle in ipairs(s.taskHandles) do assert(handle.cleared) end
	end
end)

test("submitted writes retain the callback and lock through UI events until exit", function()
	for _, result in ipairs({
		{ 0, { ok = true }, "已重开 Example Bot" },
		{ 7, "", "退出码 7" },
		{ 0, "malformed", "结果未知" },
	}) do
		local s = exampleBotFixture()
		confirmTarget(s)
		finishExampleBotList(s)
		local write, timer = s:lastTask(), s.timers[#s.timers]
		s:dispatchOrcaWindowEvent("AXTitleChanged")
		s:dispatchOrcaAppEvent("AXFocusedUIElementChanged")
		s:openMaccyPanel()
		s:closeMaccyPanel()
		s:activate(s.other)
		s:activate(s.orca)
		assert(write.running and not write.terminated and not write.cleared and not timer.stopped)
		assert(#s.alerts == 1)
		s:newChatKey()
		s:newChatKey()
		assert(#s.tasks == 2 and s.alerts[#s.alerts]:find("已有任务", 1, true))
		s:finishTask(result[1], result[2])
		assert(s.alerts[#s.alerts]:find(result[3], 1, true))
		assert(timer.stopped and write.cleared and not write.terminated)
		confirmTarget(s)
	end
end)

test("only timeout or explicit shutdown can interrupt submitted writes", function()
	for _, stop in ipairs({ false, true }) do
		local s = exampleBotFixture()
		confirmTarget(s)
		finishExampleBotList(s)
		local task, timer = s:lastTask(), s.timers[#s.timers]
		s:dispatchOrcaWindowEvent("AXTitleChanged")
		assert(task.running)
		if stop then
			s.module.stop()
			assert(#s.alerts == 1)
		else
			s:fire(timer)
			assert(s.alerts[#s.alerts]:find("超时，结果未知", 1, true))
		end
		assert(task.terminated and task.cleared and timer.stopped)
		assert(s.orcaAppWatcherActive == 0 and s.orcaWindowWatcherActive == 0)
	end
end)

test("isFrontmost exceptions revoke confirmation before a later press", function()
	local s = exampleBotFixture()
	s:newChatKey()
	local original = s.orca.isFrontmost
	s.orca.isFrontmost = function() error("frontmost unavailable") end
	s:newChatKey()
	assert(s.orcaAppWatcherActive == 0 and s.orcaWindowWatcherActive == 0)
	s.orca.isFrontmost = original
	confirmTarget(s)
end)

test("both Orca subscriptions must start before confirmation", function()
	for _, broken in ipairs({
		function() error("newWatcher failed") end,
		function() return { start = function() return false end } end,
		function() return { start = function() error("start failed") end } end,
		function() return { start = function() return nil end } end,
	}) do
		for _, target in ipairs({ "window", "orca" }) do
			local s = exampleBotFixture()
			s[target].newWatcher = broken
			pressTwiceFailure(s, "监听")
			assert(s.orcaAppWatcherActive == 0 and s.orcaWindowWatcherActive == 0)
		end
	end
end)

test("late callbacks from retired subscriptions cannot revoke a new confirmation or job", function()
	local s = exampleBotFixture()
	s:newChatKey()
	local window, app = s.orcaWindowWatchers[1], s.orcaAppWatchers[1]
	s:fire(s.timers[#s.timers])
	s:newChatKey()
	window.callback(s.window, "AXTitleChanged")
	s:newChatKey()
	assert(#s.tasks == 1)
	app.callback(s.orca, "AXFocusedWindowChanged")
	assert(s:lastTask().running)
	finishExampleBotList(s)
	assert(#s.tasks == 2)
end)

test("quoted local environment selectors cannot reach bot list", function()
	local s = exampleBotFixture()
	s:setBotHost(1, "server-a")
	confirmTarget(s)
	s:finishTask(0, { ok = true, result = { environments = { { name = "server-a", id = '"local"' } } } })
	assert(#s.tasks == 1 and s.alerts[#s.alerts]:find("local", 1, true))
end)

test("a reassigned name cannot redirect a validated Bot ID", function()
	local s = exampleBotFixture()
	confirmTarget(s)
	finishExampleBotList(s)
	local selector = s:lastTask().args[4]
	assert(selector == "stable-id", "name Example Bot could now belong to a different bot")
end)

test("ordinary current workspace rows and page links do not identify history chats", function()
	local s = exampleBotFixture()
	s:addWindowChild(s.node("AXGroup", { AXDOMClassList = { "worktree-sidebar-row" }, AXAriaCurrent = true }))
	s:addWindowChild(s.node("AXLink", { AXAriaCurrent = "page" }))
	confirmTarget(s, "Example Bot（本机）")
end)

test("focusChat runs for already-active rows and confirmed switches only", function()
	local s = fixture(true)
	local calls = {}
	s.module.setFocusChat(function(context)
		calls[#calls + 1] = context
		return true
	end)
	s:select(s.bots[2])
	s:key(2)
	assert(#calls == 1 and s.active == s.bots[2], "already-active must focus once")
	assert(calls[1].window == s.window and #s.presses == 0)
	-- A real switch must wait for selection confirmation before focusing.
	s:key(3)
	assert(#calls == 1 and #s.presses == 1, "switch must not focus before confirmation")
	s:fire(s.timers[#s.timers])
	assert(s.active == s.bots[3] and #calls == 2)
	assert(calls[2].window == s.window)
	-- A second confirmation must not produce a duplicate focus call.
	s.module.setFocusChat(nil)
	s:key(4)
	s:fire(s.timers[#s.timers])
	assert(s.active == s.bots[4] and #calls == 2)
end)

test("focusChat is skipped for failed, detached or reordered rows", function()
	local s = fixture(true)
	local calls = {}
	s.module.setFocusChat(function() calls[#calls + 1] = true end)
	s:key(2)
	-- The old row remains selected and valid, but is detached from the unique list.
	s.list.attrs.AXChildren = { s.bots[1], s.bots[3] }
	s:fire(s.timers[#s.timers])
	assert(#calls == 0, "detached row must not receive focus")
	-- Reattach the old row and verify its replacement is treated as a changed row.
	s:layout(s.bots)
	s.pressMode = "no-op"
	s.hitOverride = function() return s.bots[1].label end
	s:key(4)
	s:fire(s.timers[#s.timers])
	assert(#calls == 0 and s.active ~= s.bots[4], "failed switch must not receive focus")
	-- Without an injected callback, successful selection still works quietly.
	s.module.setFocusChat(nil)
	s.pressMode = nil
	s.hitOverride = nil
	s:key(5)
	s:fire(s.timers[#s.timers])
	assert(s.active == s.bots[5] and #calls == 0)
	assert(s.module.setFocusChat("bad") == false)
end)

test("focusChat receives a confirmation closure that tracks selection and attachment", function()
	local s = fixture(true)
	local seen = {}
	s.module.setFocusChat(function(context, confirm)
		assert(type(confirm) == "function")
		seen[1] = confirm()
		s:select(s.bots[4])
		seen[2] = confirm()
		return false
	end)
	s:select(s.bots[2])
	s:key(2)
	assert(seen[1] == true and seen[2] == false, "selection change must revoke confirmation")

	local detached = fixture(true)
	local seenDetached = {}
	detached.module.setFocusChat(function(context, confirm)
		seenDetached[1] = confirm()
		detached.list.attrs.AXChildren = { detached.bots[1] }
		seenDetached[2] = confirm()
		return false
	end)
	detached:select(detached.bots[2])
	detached:key(2)
	assert(seenDetached[1] == true and seenDetached[2] == false,
		"detaching the row must revoke confirmation")
end)

test("focusChat receives a fast sync closure that avoids full Bot list rescans", function()
	local s = fixture(true)
	local called = false
	s.module.setFocusChat(function(context, confirm, sync)
		assert(type(confirm) == "function" and type(sync) == "function")
		local farReads = 0
		local original = s.bots[9].nameText.attributeValue
		s.bots[9].nameText.attributeValue = function(self, key)
			farReads = farReads + 1
			return original(self, key)
		end
		assert(confirm() == true)
		assert(farReads > 0, "full confirmation must scan the unique Bot list")
		farReads = 0
		assert(sync() == true)
		assert(farReads == 0, "fast sync must not rescan unrelated rows")
		s:select(s.bots[3])
		assert(sync() == false, "fast sync must reject a changed selection")
		called = true
		return false
	end)
	s:select(s.bots[2])
	s:key(2)
	assert(called)
end)

test("click fallback paths call focusChat at most once per switch", function()
	local s = fixture(true)
	local calls = 0
	s.module.setFocusChat(function() calls = calls + 1; return true end)
	s.pressMode = "fails"
	s:key(2)
	assert(s.active == s.bots[2] and calls == 1,
		"AXPress failure click fallback must focus once")

	local s2 = fixture(true)
	local calls2 = 0
	s2.module.setFocusChat(function() calls2 = calls2 + 1; return true end)
	s2.pressMode = "no-op"
	s2:key(3)
	assert(calls2 == 0)
	s2:fire(s2.timers[#s2.timers])
	assert(s2.active == s2.bots[3] and calls2 == 1,
		"verification click fallback must focus once")

	local s3 = fixture(true)
	local calls3 = 0
	s3.module.setFocusChat(function() calls3 = calls3 + 1; return true end)
	s3:key(1)
	s3:fire(s3.timers[#s3.timers])
	assert(calls3 == 1)
	s3.window.rect = { x = -200, y = 10, w = 1200, h = 800 }
	s3:layout(s3.bots)
	s3:key(2)
	assert(s3.active == s3.bots[2] and calls3 == 2,
		"moved-window click path must focus once")
end)

test("focusChat confirmation fails closed when the final list read crosses the deadline", function()
	local s = fixture(true)
	local calls = 0
	s.module.setFocusChat(function() calls = calls + 1; return true end)
	s:select(s.bots[2])
	local original = s.bots[9].nameText.attributeValue
	s.bots[9].nameText.attributeValue = function(self, key)
		local value = original(self, key)
		if key == "AXChildren" then s.now = s.now + 260e6 end
		return value
	end
	s:key(2)
	assert(calls == 0, "expired confirmation must not call focusChat")
end)

test("focusChat accepts depth-40 non-Bot history and skips deep chat panes", function()
	local s = fixture(true)
	local calls = 0
	s.module.setFocusChat(function(context, confirm, sync)
		assert(type(confirm) == "function" and type(sync) == "function")
		assert(confirm() == true)
		calls = calls + 1
		return true
	end)
	s:select(s.bots[2])

	-- Deeply nested links deeper than the old 35-level cap.
	local history = s.node("AXGroup", {
		AXDOMClassList = { "history-panel" },
		AXParent = s.window.ax,
		AXChildren = {},
	})
	s:addWindowChild(history)
	local parent = history
	for level = 1, 40 do
		local child = s.node(level % 2 == 0 and "AXLink" or "AXGroup", {
			AXDOMClassList = { "sample-history" },
			AXParent = parent,
			AXChildren = {},
		})
		parent.attrs.AXChildren = { child }
		parent = child
	end
	parent.attrs.AXChildren = {
		s.node("AXStaticText", { AXValue = "Sample.md", AXParent = parent }),
	}
	s:key(2)
	assert(calls == 1 and #s.presses == 0, "depth-40 non-Bot subtree must not block focusChat")

	-- Chat panes may be deeper and larger, and never contain the Bot list.
	local deepPane = s.node("AXGroup", {
		AXDOMClassList = { "relative", "flex", "bg-chat-pane" },
		AXParent = s.window.ax,
		AXChildren = {},
	})
	s:addWindowChild(deepPane)
	parent = deepPane
	for level = 1, 200 do
		local child = s.node("AXGroup", {
			AXDOMClassList = { "nested-chat" },
			AXParent = parent,
			AXChildren = {},
		})
		parent.attrs.AXChildren = { child }
		parent = child
	end
	s:key(2)
	assert(calls == 2 and #s.presses == 0, "deep chat pane must be skipped")
end)

test("focusChat confirmation rechecks selection and attachment after row scans", function()
	local s = fixture(true)
	local calls = 0
	s.module.setFocusChat(function() calls = calls + 1; return true end)
	s:select(s.bots[2])
	local mutated = false
	local original = s.bots[9].nameText.attributeValue
	s.bots[9].nameText.attributeValue = function(self, key)
		local value = original(self, key)
		if key == "AXChildren" and not mutated then
			mutated = true
			s:select(s.bots[3])
		end
		return value
	end
	s:key(2)
	assert(mutated and calls == 0, "selection change at scan end must revoke focus")

	local s2 = fixture(true)
	local calls2 = 0
	s2.module.setFocusChat(function() calls2 = calls2 + 1; return true end)
	s2:select(s2.bots[2])
	local mutated2 = false
	local original2 = s2.bots[9].nameText.attributeValue
	s2.bots[9].nameText.attributeValue = function(self, key)
		local value = original2(self, key)
		if key == "AXChildren" and not mutated2 then
			mutated2 = true
			s2.list.attrs.AXChildren = { s2.bots[1], s2.bots[3] }
		end
		return value
	end
	s2:key(2)
	assert(mutated2 and calls2 == 0, "detachment at scan end must revoke focus")

	local s3 = fixture(true)
	local calls3 = 0
	s3.module.setFocusChat(function() calls3 = calls3 + 1; return true end)
	s3:select(s3.bots[2])
	local mutated3 = false
	local original3 = s3.bots[9].nameText.attributeValue
	s3.bots[9].nameText.attributeValue = function(self, key)
		local value = original3(self, key)
		if key == "AXChildren" and not mutated3 then
			mutated3 = true
			s3.front = s3.other
		end
		return value
	end
	s3:key(2)
	assert(mutated3 and calls3 == 0, "focus loss at scan end must revoke focus")
end)

test("guard listeners follow Orca frontmost state, Maccy panel suppression and cleanup", function()
	local s = fixture(true)
	local states = {}
	local remove = s.module.addGuardListener(function(active)
		states[#states + 1] = active
	end)
	assert(#states == 1 and states[1] == true, "initial listener state must match active Orca guard")
	s:activate(s.other)
	assert(states[#states] == false, "leaving Orca must notify guard listeners")
	s:activate(s.orca)
	assert(states[#states] == true, "returning to Orca must notify guard listeners")
	s:openMaccyPanel()
	assert(states[#states] == false, "opening the Maccy panel must notify guard listeners")
	s:closeMaccyPanel()
	assert(states[#states] == true, "closing the Maccy panel must restore guard listeners")
	remove()
	local count = #states
	s:activate(s.other)
	assert(#states == count, "removed guard listeners must not be called again")
	s.module.stop()
end)


test("pre-delivery click checks abort on occlusion and focus loss", function()
	for _, mode in ipairs({ "occluded", "focus" }) do
		local s = fixture(true)
		s.pressMode = "fails"
		local hits = 0
		s.hitOverride = function()
			hits = hits + 1
			if hits >= 2 then
				if mode == "occluded" then return nil end
				s.front = s.other
			end
			return s.bots[1].label
		end
		s:key(1)
		assert(hits >= 2, mode .. " must reach the pre-delivery recheck")
		assert(#s.events == 0, mode .. " must not post mouse events")
		s.front = s.orca
	end
end)

test("mouse-down post failure never sends mouse-up and restores the pointer", function()
	local s = fixture(true)
	local before = s.pointer
	s.pressMode = "fails"
	s.postDownError = true
	s:key(1)
	assert(#s.events == 1 and s.events[1].kind == "down", "only mouse-down may be attempted")
	assert(s.pointer == before and s.restores == 1, "pointer must be restored after down failure")
end)

test("new-chat write precheck rescans the whole window for new conflicting state", function()
	local mutations = {
		function(s)
			s:addWindowChild(s.node("AXGroup", {
				AXDOMClassList = { "group/bot-chat", "bg-sidebar-accent" },
			}))
		end,
		function(s)
			local group = s.node("AXGroup", { AXDOMClassList = { "group/tab-group" } })
			local button = s.node("AXButton", {
				AXDOMClassList = { "bg-pill-active-bg" }, AXTitle = "Home",
				AXParent = group, AXWindow = s.window.ax,
			})
			group.attrs.AXChildren = { button }
			s:addWindowChild(group)
		end,
		function(s)
			s:addWindowChild(s.node("AXGroup", {
				AXDOMClassList = { "bot-sidebar-scrollbar", "relative" },
			}))
		end,
	}
	for index, mutate in ipairs(mutations) do
		local s = exampleBotFixture()
		confirmTarget(s)
		s.onTaskCreated = function(handle)
			if handle == s.taskHandles[2] then mutate(s) end
		end
		finishExampleBotList(s)
		assert(#s.tasks == 1, "case " .. index .. " must not submit new-chat")
		assert(s.taskHandles[2] and s.taskHandles[2].cleared, "case " .. index .. " must release failed task")
		assert(s.alerts[#s.alerts]:find("取消", 1, true), s.alerts[#s.alerts])
	end
end)

test("new-chat error details redact ANSI bearer, --token and multiline credentials", function()
	local key = "tok" .. "en"
	local quote = string.char(34)
	local cases = {
		{ detail = "upstream \27[31mBearer\27[0m ansi-secret-value failed", leaked = "ansi-secret-value" },
		{ detail = "bad flag --token cli-secret-value ignored", leaked = "cli-secret-value" },
		{ detail = key .. "=" .. quote .. "line-one\nline-two-secret" .. quote .. " tail",
			leaked = "line-two-secret" },
	}
	for _, case in ipairs(cases) do
		local s, write = newChatWriteFixture()
		write:finish(1, "", case.detail)
		local alert = s.alerts[#s.alerts]
		assert(alert:find("[REDACTED]", 1, true), alert)
		assert(not alert:find(case.leaked, 1, true), "leaked " .. case.leaked .. ": " .. alert)
		assert(not alert:find("\27", 1, true), alert)
	end
end)

test("new-chat error detail stays fast on an 8 KiB unbroken word", function()
	local s, write = newChatWriteFixture()
	local started = os.clock()
	write:finish(2, "", string.rep("a", 8192))
	local elapsed = os.clock() - started
	local alert = s.alerts[#s.alerts]
	assert(alert:find("退出码 2", 1, true), alert)
	assert(elapsed < 0.2, string.format("8 KiB word took %.3fs", elapsed))
	assert(#alert < 400, "detail must stay capped")
end)

test("host trimming preserves multibyte UTF-8 endings", function()
	local s = fixture(true)
	s:select(s.bots[1])
	s:setBotName(1, "Example Bot")
	s:setBotHost(1, "主机你")
	confirmTarget(s, "Example Bot（主机你）")
	assert(#s.tasks == 1 and s.alerts[#s.alerts]:find("主机你", 1, true))
end)

test("new-chat timeout timer creation failure releases busy state", function()
	local s = exampleBotFixture()
	confirmTarget(s)
	s.onTaskCreated = function(handle)
		if handle == s.taskHandles[2] then s.timerCreateErrorDelay = 15 end
	end
	finishExampleBotList(s)
	local write = s.taskHandles[2]
	assert(write and not write.running and write.terminated and write.cleared)
	assert(s.alerts[#s.alerts]:find("无法创建超时定时器", 1, true), s.alerts[#s.alerts])
	-- Busy lock is released: another Cmd+Opt+N can start a fresh confirmation.
	local alertsBefore = #s.alerts
	s:newChatKey()
	assert(#s.alerts == alertsBefore + 1 and s.alerts[#s.alerts]:find("再按一次", 1, true))
end)

test("new-chat scans honor the AX deadline", function()
	local s = exampleBotFixture()
	local original = s.window.ax.attributeValue
	local reads = 0
	s.window.ax.attributeValue = function(self, key)
		reads = reads + 1
		if reads == 3 then s.now = s.now + 300e6 end
		return original(self, key)
	end
	s:newChatKey()
	assert(#s.tasks == 0 and #s.alerts == 1)
	assert(s.alerts[1]:find("超时", 1, true), s.alerts[1])
end)


test("new-chat JSON error.message redacts cross-line credentials", function()
	local key = "tok" .. "en"
	local multiline = '"prefix\nJSON_SECRET_MARKER"'
	local cases = {
		"Authorization: Bearer\nJSON_SECRET_MARKER",
		"Bearer\nJSON_SECRET_MARKER",
		key .. "=\nJSON_SECRET_MARKER",
		"--token\nJSON_SECRET_MARKER",
		"--token = " .. multiline,
		"--api-key : " .. multiline,
		"--api-key\t:\r\n'prefix\nJSON_SECRET_MARKER'",
		'--token \27[32m=\27[0m \t"prefix\nJSON_SECRET_MARKER"',
		'--token\t"prefix\nJSON_SECRET_MARKER"',
		'Authorization \n: Bearer "prefix\nJSON_SECRET_MARKER"',
		key .. ' = \n"prefix\nJSON_SECRET_MARKER"',
		"--api-key : " .. multiline:sub(1, -2),
		'--token = "prefix\\"inner\nJSON_SECRET_MARKER"',
		'--api-key\t:\t\\"prefix\nJSON_SECRET_MARKER\\"',
		"upstream \27[31mBearer\27[0m\nJSON_SECRET_MARKER",
	}
	for index, detail in ipairs(cases) do
		local s, write = newChatWriteFixture()
		local raw = "__crossline_json_" .. index
		s.jsonMap[raw] = { ok = false, error = { message = detail } }
		write:finish(1, raw, "")
		local alert = s.alerts[#s.alerts]
		assert(alert:find("[REDACTED]", 1, true), index .. ": " .. alert)
		assert(not alert:find("JSON_SECRET_MARKER", 1, true), index .. " leaked: " .. alert)
		assert(not alert:find("\27", 1, true), index .. " leaked ANSI: " .. alert)
	end
end)

test("new-chat write precheck refreshes row, host and Home after a tail-node change", function()
	local mutations = {
		function(s) s:select(s.bots[2]) end,
		function(s) s:setBotHost(1, "server-a") end,
		function(s) s.homeTab.attrs.AXTitle = "Other" end,
		function(s) s.list.attrs.AXChildren[1] = s.node("AXGroup", s.bots[1].attrs) end,
		function(s) s.tabGroup.attrs.AXChildren = { s.node("AXButton", s.homeTab.attrs) } end,
		function(s) s.history.attrs.AXSelected = true end,
		function(s) s.history.attrs.AXAriaCurrent = "page" end,
		function(s) s.history.attrs.AXDOMClassList = { "group/bot-chat", "bg-sidebar-accent" } end,
		function(s) s.section.attrs.AXChildren = {} end,
	}
	for index, mutate in ipairs(mutations) do
		local s = exampleBotFixture()
		confirmTarget(s)
		s.history = s.node("AXButton", { AXDOMClassList = { "group/bot-chat" } })
		s:addWindowChild(s.history)
		local tail = s.node("AXGroup")
		local original = tail.attributeValue
		local reads, mutated = 0, false
		tail.attributeValue = function(self, key)
			if key == "AXChildren" then
				reads = reads + 1
				if reads == 3 and not mutated then
					mutated = true
					mutate(s)
				end
			end
			return original(self, key)
		end
		s:addWindowChild(tail)
		finishExampleBotList(s)
		assert(mutated, "case " .. index .. " mutation must run during final full scan")
		assert(#s.tasks == 1, "case " .. index .. " must not start new-chat")
		assert(s.taskHandles[2] and s.taskHandles[2].cleared, "case " .. index .. " must release write task")
		assert(s.alerts[#s.alerts]:find("取消", 1, true), s.alerts[#s.alerts])
	end
end)

test("new-chat shares one deadline across scans and stops slow button refreshes", function()
	for _, mode in ipairs({ "refresh", "scans" }) do
		local s = exampleBotFixture()
		confirmTarget(s)
		local start
		s.onTaskCreated = function()
			start = s.now
			if mode == "refresh" then
				for _ = 1, 21 do
					local button = s.node("AXButton")
					local read, reads = button.attributeValue, 0
					function button:attributeValue(key)
						if key == "AXDOMClassList" then
							reads = reads + 1
							if reads == 2 then s.now = s.now + 50e6 end
						end
						return read(self, key)
					end
					table.insert(s.tabGroup.attrs.AXChildren, button)
				end
			else
				local tail = s.node("AXGroup")
				local read = tail.attributeValue
				function tail:attributeValue(key)
					if key == "AXChildren" then s.now = s.now + 190e6 end
					return read(self, key)
				end
				s:addWindowChild(tail)
			end
		end
		finishExampleBotList(s)
		assert(start and #s.tasks == 1 and s.taskHandles[2].cleared, mode)
		assert(s.alerts[#s.alerts]:find("超时", 1, true), s.alerts[#s.alerts])
		assert(s.now - start == (mode == "refresh" and 250e6 or 380e6), mode)
	end
end)

test("8 KiB hyphen runs stay linear and fast in error redaction", function()
	local s, write = newChatWriteFixture()
	local started = os.clock()
	write:finish(2, "", string.rep("-", 8192))
	local elapsed = os.clock() - started
	assert(s.alerts[#s.alerts]:find("退出码 2", 1, true), s.alerts[#s.alerts])
	print(("8 KiB hyphens %.3f ms CPU"):format(elapsed * 1000))
	assert(elapsed < 0.2, string.format("8 KiB hyphen error detail took %.3fs", elapsed))
end)

print(("%d Orca Bot shortcut tests passed"):format(passed))

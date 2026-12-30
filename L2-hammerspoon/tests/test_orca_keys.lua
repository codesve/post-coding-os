-- Run from the L2-hammerspoon directory: lua tests/test_orca_keys.lua
local keysSource = "hammerspoon/orca_keys.lua"
local botsSource = "hammerspoon/orca_bots.lua"
local MOCK_CLI = "/Applications/Orca.app/Contents/Resources/bin/orca"
local ITEM_COMMAND_SCRIPT = 'umask 077; out="$1"; err="$2"; shift 2; exec "$@" >"$out" 2>"$err"'

local function contains(values, target)
	for _, value in ipairs(values) do
		if value == target then return true end
	end
	return false
end

local function fixture(options)
	options = options or {}
	local f = {
		presses = {}, focuses = {}, alerts = {}, hotkeys = {}, tasks = {},
		timers = {}, selectedBots = {}, events = {}, jsonMap = {}, nextJson = 0,
		guardListeners = {}, guardActive = options.guardActive ~= false,
		pointer = { x = 900, y = 700 }, restores = 0, stops = 0, taps = {},
		reads = 0, botEntries = {}, clockNs = 0,
		readCostNs = options.readCostNs or 50e3,
		inheritedEnv = options.inheritedEnv or {
			PATH = "/usr/bin:/bin:/usr/sbin:/sbin",
			HOME = "/tmp/hammerspoon-test",
			LANG = "en_US.UTF-8",
			ORCA_AGENT_SESSION_ID = "caller-session-id",
		},
	}
	local makeNode
	local root
	f.window = nil
	f.orca = {
		_pid = 100,
		_front = true,
	}
	function f.orca:bundleID() return "com.stablyai.orca" end
	function f.orca:pid() return self._pid end
	function f.orca:isFrontmost() return self._front end
	function f.orca:focusedWindow() return f.window end
	f.other = { _pid = 101 }
	function f.other:bundleID() return "com.example.other" end
	function f.other:pid() return self._pid end
	function f.other:isFrontmost() return not f.orca._front end
	function f.other:focusedWindow() return f.window end

	local axApp = { attrs = { AXRole = "AXApplication" }, valid = true }
	axApp.attrs.AXFocusedUIElement = axApp
	function axApp:attributeValue(key) return self.attrs[key] end
	function axApp:isValid() return self.valid end
	f.axApp = axApp

	makeNode = function(role, attrs)
		local node = { attrs = attrs or {}, valid = true }
		node.attrs.AXRole = role
		function node:attributeValue(key)
			f.reads = f.reads + 1
			f.clockNs = f.clockNs + f.readCostNs
			if self.readError == key then error("AX read failed") end
			return self.attrs[key]
		end
		function node:isValid() return self.valid end
		function node:actionNames() return self.actions or { "AXPress" } end
		function node:performAction(action)
			assert(action == "AXPress", "unexpected action: " .. tostring(action))
			f.presses[#f.presses + 1] = self
			if self.pressFails then return nil end
			if self.onPress then self.onPress(self) end
			return self
		end
		function node:setAttributeValue(attribute, value)
			assert(attribute == "AXFocused" and value == true, "unexpected focus update")
			f.focuses[#f.focuses + 1] = self
			if self.focusFails then return nil, "focus failed" end
			if not f.focusIgnored then f.axApp.attrs.AXFocusedUIElement = self end
			return self
		end
		return node
	end
	f.node = makeNode
	root = makeNode("AXWindow")
	f.window = { rect = { x = 0, y = 30, w = 1600, h = 1000 }, _id = 77, ax = root }
	function f.window:frame() return self.rect end
	function f.window:id() return self._id end
	function f.window:isStandard() return true end
	function f.window:newWatcher()
		return { start = function() return true end, stop = function() end }
	end
	local function addChild(parent, child)
		child.attrs.AXParent = parent
		child.attrs.AXWindow = root
		parent.attrs.AXChildren = parent.attrs.AXChildren or {}
		parent.attrs.AXChildren[#parent.attrs.AXChildren + 1] = child
		return child
	end
	f.addChild = addChild
	root.attrs.AXChildren = {}
	-- Real Orca 1.4.324 exposes the app content beneath an AXDOMIdentifier=root
	-- group inside the AXWindow; the right sidebar is a direct child of root.
	local appRoot = makeNode("AXGroup", { AXDOMIdentifier = "root" })
	f.appRoot = addChild(root, appRoot)

	-- Sidebar section headers. Real Orca 1.4.327 merges the old Projects and
	-- Threads sections into a single switchable Workspaces/Threads block inside
	-- the workspace-list-region left sidebar container.
	f.leftSidebar = addChild(appRoot, makeNode("AXGroup", {
		AXDOMIdentifier = "workspace-list-region",
		AXDOMClassList = {
			"relative", "min-h-0", "flex-shrink-0", "grow", "bg-worktree-sidebar",
			"flex", "flex-col", "overflow-hidden",
		},
	}))
	f.sidebarScroll = f.leftSidebar
	f.sectionButtons = {}
	local function makeSectionToggle(title)
		local button = makeNode("AXButton", { AXTitle = title, AXExpanded = true })
		button.onPress = function(self)
			if self.attrs.AXTitle:match("^Collapse") then
				self.attrs.AXTitle = self.attrs.AXTitle:gsub("^Collapse", "Expand", 1)
				self.attrs.AXExpanded = false
			else
				self.attrs.AXTitle = self.attrs.AXTitle:gsub("^Expand", "Collapse", 1)
				self.attrs.AXExpanded = true
			end
			if self.attrs.AXDescription ~= nil then
				self.attrs.AXDescription = self.attrs.AXTitle
			end
		end
		return button
	end
	f.sectionButtons.bots = addChild(f.sidebarScroll, makeSectionToggle(
		"Collapse Bots, 3 bots, 0 need you, 0 unread, 0 working"))
	-- Real Orca 1.4.327 section header: group/section-header wraps the toggle
	-- button and its AXStaticText label.
	f.sectionHeader = addChild(f.sidebarScroll, makeNode("AXGroup", {
		AXDOMClassList = { "group/section-header", "flex", "items-center" },
	}))
	f.sectionButtons.workspaces = addChild(f.sectionHeader, makeSectionToggle("Collapse Workspaces"))
	f.sectionLabel = addChild(f.sectionHeader, makeNode("AXStaticText", { AXValue = "Workspaces" }))
	local allProjects = makeNode("AXButton", { AXTitle = "Collapse all projects" })
	addChild(f.sidebarScroll, allProjects)
	f.allProjectsButton = allProjects
	function f:setMergedSectionView(view, expanded)
		expanded = expanded ~= false
		f.sectionButtons.workspaces.attrs.AXTitle = (expanded and "Collapse " or "Expand ") .. view
		f.sectionButtons.workspaces.attrs.AXExpanded = expanded
		f.sectionLabel.attrs.AXValue = view
	end

	-- Bot sidebar list.
	local list = makeNode("AXGroup", {
		AXDOMClassList = { "bot-sidebar-scrollbar", "relative" },
		AXFrame = { x = 40, y = 150, w = 300, h = 200 },
	})
	f.list = addChild(appRoot, list)
	f.botRows = {}
	for index = 1, 3 do
		-- Real Orca 1.4.324 BotSidebarEntry: the entry wrapper contains the
		-- Bot card row and the chat container as siblings.
		local entry = makeNode("AXGroup", {
			AXDOMClassList = { "flex", "flex-col" },
			AXDataBotSidebarEntry = "bot-" .. index,
			AXFrame = { x = 40, y = 150 + (index - 1) * 80, w = 300, h = 78 },
		})
		addChild(list, entry)
		local row = makeNode("AXGroup", {
			AXDOMClassList = { "group/row-end", "worktree-sidebar-card-hover" },
			AXSelected = false,
			AXEnabled = true,
			AXFrame = { x = 40, y = 150 + (index - 1) * 80, w = 300, h = 48 },
		})
		addChild(entry, row)
		addChild(row, makeNode("AXStaticText", { AXValue = "Bot " .. index }))
		local fold = addChild(row, makeNode("AXButton", {
			AXTitle = "Unfold Bot " .. index,
			AXFrame = { x = 40, y = 150 + (index - 1) * 80 + 12, w = 20, h = 20 },
		}))
		fold.onPress = function(self)
			if self.attrs.AXTitle:match("^Unfold") then
				self.attrs.AXTitle = self.attrs.AXTitle:gsub("^Unfold", "Fold", 1)
				self.attrs.AXExpanded = true
			else
				self.attrs.AXTitle = self.attrs.AXTitle:gsub("^Fold", "Unfold", 1)
				self.attrs.AXExpanded = false
			end
		end
		local chatContainer = addChild(entry, makeNode("AXGroup", {
			AXDOMClassList = { "flex", "flex-col", "gap-1", "pt-1", "pb-2", "transition-opacity", "duration-200", "empty:hidden" },
			AXFrame = { x = 40, y = 198 + (index - 1) * 80, w = 300, h = 30 },
		}))
		row.foldButton = fold
		row.entry = entry
		row.chatContainer = chatContainer
		entry.row = row
		f.botRows[index] = row
		f.botEntries[index] = entry
	end
	function f:addBotChat(index, chatOptions)
		chatOptions = chatOptions or {}
		local classes = { "group/bot-chat", "flex", "h-6" }
		if chatOptions.active then classes[#classes + 1] = "bg-sidebar-accent" end
		local chat = makeNode("AXButton", {
			AXTitle = chatOptions.title or ("Home Chat " .. index),
			AXDOMClassList = classes,
			AXDataBotSidebarChat = chatOptions.id or ("chat-" .. index),
			AXSelected = chatOptions.selected == true,
			AXAriaCurrent = chatOptions.ariaCurrent,
			AXCurrent = chatOptions.current,
			AXFrame = { x = 48, y = 200, w = 280, h = 24 },
		})
		addChild(self.botRows[index].chatContainer, chat)
		return chat
	end
	function f:selectBot(index)
		for i, row in ipairs(self.botRows) do
			if i == index then
				row.attrs.AXDOMClassList = { "group/row-end" }
				row.attrs.AXSelected = true
			else
				row.attrs.AXDOMClassList = { "group/row-end", "worktree-sidebar-card-hover" }
				row.attrs.AXSelected = false
			end
		end
	end

	-- Threads rows.
	f.threadButtons = {}
	f.threadRows = {}
	for index = 1, 2 do
		local row = makeNode("AXGroup", {
			AXDOMClassList = { "group/thread", "worktree-agent-row-hover" },
		})
		addChild(appRoot, row)
		local action = addChild(row, makeNode("AXButton", {
			AXTitle = "Thread " .. index .. ", Antigravity, repo, Open",
			AXAriaCurrent = false,
			AXDOMClassList = { "absolute", "inset-0", "cursor-pointer" },
		}))
		-- Decoy action inside the same row; must not be treated as the open button.
		addChild(row, makeNode("AXButton", {
			AXTitle = "Move to Done: Thread " .. index,
			AXDOMClassList = { "inline-flex", "shrink-0" },
		}))
		f.threadRows[index] = row
		f.threadButtons[index] = action
	end
	f.threadRows[2].attrs.AXDOMClassList = { "group/thread", "worktree-agent-row-hover", "bg-worktree-sidebar-accent" }
	f.threadButtons[2].attrs.AXAriaCurrent = true

	-- Real Orca 1.4.324 RightSidebarShell: tabs attach directly to the shell
	-- (no right-sidebar-header-* wrapper) and the shell is a child of root.
	f.rightSidebar = addChild(appRoot, makeNode("AXGroup", {
		AXDOMClassList = { "right-sidebar", "relative", "flex-shrink-0", "flex", "flex-row", "overflow-visible" },
	}))
	f.tabs = {}
	local tabSpecs = {
		{ key = "home", title = "Home", active = true },
		{ key = "connectors", title = "Connectors" },
		{ key = "chats", title = "Chats" },
		{ key = "people", title = "People" },
		{ key = "files", title = "Files (⌘⇧E)" },
	}
	for _, spec in ipairs(tabSpecs) do
		local classes = { "right-sidebar-header-no-drag" }
		if spec.active then classes[#classes + 1] = "bg-pill-active-bg" end
		local tab = addChild(f.rightSidebar, makeNode("AXButton", {
			AXTitle = spec.title,
			AXDOMClassList = classes,
		}))
		tab.onPress = function()
			for _, item in pairs(f.tabs) do
				local cs = item.attrs.AXDOMClassList
				for i = #cs, 1, -1 do
					if cs[i] == "bg-pill-active-bg" then table.remove(cs, i) end
				end
			end
			table.insert(tab.attrs.AXDOMClassList, "bg-pill-active-bg")
		end
		f.tabs[spec.key] = tab
	end
	function f:addSidebarHomeTab()
		f.tabs.home = addChild(f.rightSidebar, makeNode("AXButton", {
			AXTitle = "Home",
			AXDOMClassList = { "right-sidebar-header-no-drag", "bg-pill-active-bg" },
		}))
		return f.tabs.home
	end
	f.pane = addChild(f.rightSidebar, makeNode("AXGroup", {
		AXDOMClassList = { "@container", "flex", "min-h-0", "flex-1", "flex-col" },
		AXFrame = { x = 1100, y = 66, w = 450, h = 600 },
	}))
	f.pane.focusFails = options.paneFocusFails == true
	function f:addSidebarItem(number, title, itemOptions)
		itemOptions = itemOptions or {}
		local buttonFrame = itemOptions.frame or {
			x = 1130, y = 170 + 28 * (#f.pane.attrs.AXChildren - 1), w = 410, h = 20,
		}
		local row = makeNode("AXGroup", {
			AXDOMClassList = { "group/item", "relative", "flex" },
			AXFrame = { x = 1100, y = buttonFrame.y - 4, w = 450, h = 28 },
		})
		addChild(f.pane, row)
		local button = addChild(row, makeNode("AXButton", {
			AXTitle = "#" .. tostring(number) .. " " .. tostring(title or "Item"),
			AXEnabled = itemOptions.enabled ~= false,
			AXFrame = buttonFrame,
		}))
		row.button = button
		return row, button
	end
	function f:addBotSettingsButton(options)
		options = options or {}
		local attrs = {
			AXTitle = options.title,
			AXDescription = options.description,
			AXFrame = { x = 1500, y = 72, w = 24, h = 24 },
		}
		if attrs.AXTitle == nil and attrs.AXDescription == nil then
			attrs.AXTitle = "Bot settings…"
		end
		local button = addChild(f.pane, makeNode("AXButton", attrs))
		button.onPress = options.onPress
		f.settingsButton = button
		return button
	end
	function f:showItemDetail(number, title, options)
		options = options or {}
		f.pane.attrs.AXDOMClassList = { "@container/item-pane", "flex", "min-h-0", "flex-1", "flex-col" }
		f.pane.attrs.AXChildren = {}
		local back = addChild(f.pane, makeNode("AXButton", {
			AXTitle = options.backTitle or "Home",
			AXFrame = { x = 1842, y = 74, w = 62, h = 24 },
		}))
		if options.onBack then back.onPress = options.onBack end
		local heading = addChild(f.pane, makeNode("AXHeading", {
			AXTitle = "#" .. tostring(number) .. " " .. tostring(title or "Item"),
			AXFrame = { x = 1130, y = 106, w = 350, h = 21 },
		}))
		f.detailBack = back
		f.detailHeading = heading
		f.settingsButton = nil
		f.settingsBack = nil
		return back, heading
	end
	function f:showBotSettings(options)
		options = options or {}
		f.pane.attrs.AXDOMClassList = { "@container/settings-view", "flex", "min-h-0", "flex-1", "flex-col" }
		f.pane.attrs.AXChildren = {}
		local back = addChild(f.pane, makeNode("AXButton", {
			AXTitle = options.title or "Back to Home",
			AXFrame = { x = 1140, y = 96, w = 120, h = 24 },
		}))
		if options.onBack then back.onPress = options.onBack end
		f.settingsBack = back
		f.detailBack = nil
		f.detailHeading = nil
		f.settingsButton = nil
		return back
	end
	function f:showItemList()
		f.pane.attrs.AXDOMClassList = { "@container", "flex", "min-h-0", "flex-1", "flex-col" }
		f.pane.attrs.AXChildren = {}
		f.detailBack = nil
		f.detailHeading = nil
		f.settingsBack = nil
		f:addBotSettingsButton()
	end
	f:showItemList()
	f.sidebarToggle = addChild(appRoot, makeNode("AXButton", {
		AXTitle = "Toggle right sidebar",
		AXDOMClassList = { "sidebar-toggle", "mr-1" },
	}))
	f.sidebarToggle.onPress = function()
		if not f.tabs.home then f:addSidebarHomeTab() end
		local shellChildren = f.rightSidebar.attrs.AXChildren or {}
		local hasPane = false
		for _, child in ipairs(shellChildren) do
			if child == f.pane then hasPane = true; break end
		end
		if not hasPane then addChild(f.rightSidebar, f.pane) end
	end

	f.unrelatedButton = f.tabs.connectors

	-- hs mocks.
	local fs = {}
	local taskHandles = {}
	local eventtapEvents = {}
	local mock = {
		axuielement = {
			windowElement = function(window) return window.ax end,
			applicationElement = function(app)
				if app == f.orca then return f.axApp end
				return axApp
			end,
			systemElementAtPosition = function(point)
				if f.hitOverride then return f.hitOverride(point) end
				if f.hitElement then return f.hitElement end
				for _, row in ipairs(f.pane.attrs.AXChildren or {}) do
					local rect = row.button and row.button.attrs.AXFrame
					if rect and point.x >= rect.x and point.x < rect.x + rect.w
						and point.y >= rect.y and point.y < rect.y + rect.h then return row.button end
				end
			end,
		},
		fnutils = { contains = contains },
		keycodes = { map = { left = 123, right = 124 } },
		application = {
			frontmostApplication = function()
				if f.frontmostError then error("frontmost failed") end
				return f.orca._front and f.orca or f.other
			end,
			applicationsForBundleID = function(bundle)
				if f.maccyApplicationsError then error("maccy lookup failed") end
				if bundle == "org.p0deje.Maccy" and f.maccyApps then return f.maccyApps end
				return {}
			end,
		},
		hotkey = {
			new = function(mods, key, callback)
				local binding = { mods = mods, key = key, callback = callback, enabled = false, deleted = false }
				function binding:enable() self.enabled = true end
				function binding:disable() self.enabled = false end
				function binding:delete() self.deleted = true end
				f.hotkeys[#f.hotkeys + 1] = binding
				return binding
			end,
		},
		timer = {
			absoluteTime = function() return f.clockNs end,
			doAfter = function(delay, callback)
				if f.timerCreateErrorDelay == delay then error("timer create failed") end
				local timer = { delay = delay, callback = callback, stopped = false }
				function timer:stop() self.stopped = true; f.stops = f.stops + 1 end
				f.timers[#f.timers + 1] = timer
				return timer
			end,
		},
		alert = { show = function(message) f.alerts[#f.alerts + 1] = message end },
		fs = {
			attributes = function(path, attribute)
				if path ~= (f.cliPath or MOCK_CLI) then return nil end
				if f.cliMissing then return nil end
				if attribute == "mode" then return "file" end
				if attribute == "permissions" then return "rwxr-xr-x" end
				return nil
			end,
		},
		json = {
			decode = function(raw)
				f.lastJsonRaw = raw
				if f.jsonMap[raw] == nil then error("invalid json") end
				return f.jsonMap[raw]
			end,
		},
		task = {
			new = function(path, callback, args)
				if f.taskNewThrows then error(f.taskNewThrows) end
				if f.taskNewReturnsNil then return nil, "task new failed" end
				local function copyEnv(source)
					local copy = {}
					for key, value in pairs(source or {}) do copy[key] = value end
					return copy
				end
				local shellScript, cliPath, cliArgs, stdoutPath, stderrPath
				if path == "/bin/sh" and type(args) == "table" and args[1] == "-c" then
					shellScript = args[2]
					stdoutPath = args[4]
					stderrPath = args[5]
					cliPath = args[6]
					cliArgs = {}
					for index = 7, #args do cliArgs[#cliArgs + 1] = args[index] end
				else
					cliPath = path
					cliArgs = args
				end
				local handle = {
					path = path, callback = callback, args = args, started = false,
					running = false, terminated = false, cleared = false, clearCount = 0,
					shellScript = shellScript, cliPath = cliPath, cliArgs = cliArgs,
					stdoutPath = stdoutPath, stderrPath = stderrPath,
					env = copyEnv(f.inheritedEnv),
				}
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
					if f.taskStartFails then return false end
					self.started = true
					self.running = true
					return true
				end
				function handle:terminate()
					self.terminated = true
					self.terminateCount = (self.terminateCount or 0) + 1
					if f.deferTerminate then
						self.running = true
						self.pendingTermination = true
					else
						self.running = false
					end
				end
				function handle:isRunning()
					return self.running
				end
				function handle:finishTermination()
					self.running = false
					self.pendingTermination = false
				end
				function handle:waitUntilExit()
					self.waitUntilExitCount = (self.waitUntilExitCount or 0) + 1
					self.running = false
					self.pendingTermination = false
					return true
				end
				function handle:setCallback(fn)
					if fn == nil then
						self.cleared = true
						self.clearCount = self.clearCount + 1
					end
					self.callback = fn
					return self
				end
				function handle:finish(code, stdout, stderr)
					self.running = false
					local fn = self.callback
					assert(fn, "task callback was cleared")
					if self.stdoutPath then
						local function writeOutput(path, content)
							local file, err = io.open(path, "wb")
							assert(file, "cannot write mock task output " .. tostring(path) .. ": " .. tostring(err))
							file:write(content or "")
							file:close()
						end
						writeOutput(self.stdoutPath, stdout or "")
						writeOutput(self.stderrPath, stderr or "")
						if f.afterTaskOutputWritten then f.afterTaskOutputWritten(self) end
						return fn(code or 0, "", "")
					end
					return fn(code or 0, stdout or "", stderr or "")
				end
				f.tasks[#f.tasks + 1] = handle
				taskHandles[#taskHandles + 1] = handle
				if f.onTaskCreated then f.onTaskCreated(handle) end
				return handle
			end,
		},
		mouse = {
			absolutePosition = function(point)
				if point then f.pointer, f.restores = point, f.restores + 1 end
				return f.pointer
			end,
		},
		eventtap = {
			new = function(types, callback)
				local tap = {
					types = types, callback = callback, started = false, stopped = false,
				}
				function tap:start()
					self.started = true
					self.stopped = false
					self.startCount = (self.startCount or 0) + 1
					return self
				end
				function tap:stop()
					self.stopped = true
					self.stopCount = (self.stopCount or 0) + 1
					return self
				end
				f.taps[#f.taps + 1] = tap
				return tap
			end,
			checkMouseButtons = function() return { left = f.dragging == true } end,
			event = {
				types = { keyDown = "keydown", leftMouseDown = "down", leftMouseUp = "up" },
				properties = { mouseEventClickState = 1 },
				newMouseEvent = function(kind, point, modifiers)
					assert(#modifiers == 0)
					return {
						setProperty = function(_, property, value)
							assert(property == 1 and value == 1)
						end,
						post = function(_, ...)
							assert(select("#", ...) == 0, "clicks must use system event stream")
							assert(f.orca._front and not f.frontmostError, "click outside Orca")
							eventtapEvents[#eventtapEvents + 1] = { kind = kind, point = point }
							if kind == "down" then f.pointer = f.userMovedTo or point end
							if kind == "up" then
								if f.clickElement and f.clickElement.onPress then
									f.clickElement.onPress(f.clickElement)
								end
							end
						end,
					}
				end,
			},
		},
		shutdownCallback = function() f.baseShutdowns = (f.baseShutdowns or 0) + 1 end,
	}
	f.hs = mock
	f.events = eventtapEvents

	local realBots = assert(loadfile(botsSource, "t", setmetatable({ hs = mock }, { __index = _G })))()
	realBots.orcaCliResolver = function() return f.cliPath or MOCK_CLI end
	function realBots.getGuardActive() return f.guardActive end
	function realBots.addGuardListener(listener)
		f.guardListeners[#f.guardListeners + 1] = listener
		listener(f.guardActive)
		return function()
			for index, item in ipairs(f.guardListeners) do
				if item == listener then table.remove(f.guardListeners, index) break end
			end
		end
	end
	function realBots.select(index, callback)
		f.selectedBots[#f.selectedBots + 1] = index
		if f.selectFailure then
			return false, f.selectFailure
		end
		f:selectBot(index)
		return true
	end
	f.realBots = realBots
	local realSetFocusChat = realBots.setFocusChat
	if type(realSetFocusChat) == "function" then
		realBots.setFocusChat = function(callback)
			f.focusChatCallback = callback
			return realSetFocusChat(callback)
		end
	end
	local previous = package.loaded["orca_bots"]
	package.loaded["orca_bots"] = realBots
	f.module = assert(loadfile(keysSource, "t", setmetatable({ hs = mock }, { __index = _G })))()
	if options.noInit ~= true then
		f.module.init()
		f.moduleInitialized = true
	end
	function f:setGuard(active)
		self.guardActive = active
		for _, listener in ipairs(self.guardListeners) do listener(active) end
	end
	function f:json(value)
		self.nextJson = self.nextJson + 1
		local raw = "__json_" .. self.nextJson
		self.jsonMap[raw] = value
		return raw
	end
	function f:lastTask() return self.tasks[#self.tasks] end
	function f:finishTask(handle, code, value, stderr)
		local stdout = value
		if type(value) ~= "string" then stdout = self:json(value) end
		return handle:finish(code or 0, stdout, stderr or "")
	end
	function f:activeTimers()
		local out = {}
		for _, timer in ipairs(self.timers) do
			if not timer.stopped then out[#out + 1] = timer end
		end
		return out
	end
	function f:hotkey(mods, key)
		local wanted = table.concat(mods, "+") .. "+" .. key
		for _, binding in ipairs(self.hotkeys) do
			if table.concat(binding.mods, "+") .. "+" .. binding.key == wanted then return binding end
		end
	end
	function f:teardown()
		if self.moduleInitialized then
			self.hs.shutdownCallback()
			self.moduleInitialized = false
		end
		if previous == nil then package.loaded["orca_bots"] = nil else package.loaded["orca_bots"] = previous end
	end
	return f
end

local passed = 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if not ok then
		io.stderr:write("FAIL: " .. name .. "\n  " .. tostring(err) .. "\n")
		os.exit(1)
	end
	passed = passed + 1
	print("PASS " .. name)
end

local function setBotName(f, index, name)
	for _, child in ipairs(f.botRows[index].attrs.AXChildren or {}) do
		if child.attrs.AXRole == "AXStaticText" then
			child.attrs.AXValue = name
			return
		end
	end
	error("Bot row has no static text name")
end

local function clearBotHosts(f, index)
	local children = f.botRows[index].attrs.AXChildren or {}
	for i = #children, 1, -1 do
		local child = children[i]
		local classes = child.attrs.AXDOMClassList
		if child.attrs.AXRole == "AXImage"
			or (child.attrs.AXRole == "AXGroup" and contains(classes or {}, "sr-only")) then
			table.remove(children, i)
		end
	end
end

local function addBotHost(f, index, host, hostOptions)
	hostOptions = hostOptions or {}
	clearBotHosts(f, index)
	local image = f.node("AXImage", {
		AXTitle = "Runs on " .. host,
		AXDescription = "Runs on " .. host,
	})
	if hostOptions.srOnly then
		local wrapper = f.node("AXGroup", { AXDOMClassList = { "sr-only" } })
		f.addChild(f.botRows[index], wrapper)
		f.addChild(wrapper, image)
	else
		f.addChild(f.botRows[index], image)
	end
	return image
end

local function addBotChat(f, index, chatOptions)
	return f:addBotChat(index, chatOptions)
end

local function addLongHomeChat(f, options)
	options = options or {}
	local bgRows = options.bgRows or 400
	local nativeRows = options.nativeRows or 400
	local timelineNodes = options.timelineNodes or 600
	local chat = f.node("AXGroup", {
		AXDOMClassList = { "relative", "flex", "flex-1", "min-w-0", "flex-col" },
	})
	f.addChild(f.appRoot, chat)
	local children = f.appRoot.attrs.AXChildren
	table.remove(children)
	local insertAt = #children + 1
	for index, child in ipairs(children) do
		local isSidebar = child == f.rightSidebar or child == f.sidebarToggle
		if not isSidebar then
			for _, tab in pairs(f.tabs) do
				if tab == child then isSidebar = true; break end
			end
		end
		if isSidebar then insertAt = index; break end
	end
	table.insert(children, insertAt, chat)

	local pane = f.addChild(chat, f.node("AXGroup", {
		AXDOMClassList = { "relative", "flex", "min-h-0", "flex-1", "bg-chat-pane" },
	}))
	for index = 1, bgRows do
		local row = f.addChild(pane, f.node("AXGroup", {
			AXDOMClassList = { "native-chat-p", "group/timeline-row", "flex" },
		}))
		f.addChild(row, f.node("AXStaticText", { AXValue = "chat " .. index }))
		f.addChild(row, f.node("AXButton", { AXTitle = "Back to Home" }))
		f.addChild(row, f.node("AXStaticText", { AXValue = "more" }))
	end
	f.addChild(pane, f.node("AXButton", {
		AXTitle = "Home",
		AXDOMClassList = { "right-sidebar-header-no-drag", "bg-pill-active-bg" },
	}))
	f.addChild(pane, f.node("AXButton", {
		AXTitle = "Show panel · 2 need you",
		AXDOMClassList = { "sidebar-toggle" },
	}))

	local nativeChat = f.addChild(chat, f.node("AXGroup", {
		AXDOMClassList = { "native-chat-appearance", "flex" },
	}))
	for index = 1, nativeRows do
		local row = f.addChild(nativeChat, f.node("AXGroup", {
			AXDOMClassList = { "native-chat-p", "flex" },
		}))
		f.addChild(row, f.node("AXStaticText", { AXValue = "native " .. index }))
		f.addChild(row, f.node("AXButton", { AXTitle = "Bot settings…" }))
		f.addChild(row, f.node("AXStaticText", { AXValue = "tail" }))
	end

	local timeline = f.addChild(chat, f.node("AXGroup", {
		AXDOMClassList = { "group/timeline-row", "flex" },
	}))
	for index = 1, timelineNodes do
		f.addChild(timeline, f.node("AXStaticText", { AXValue = "timeline " .. index }))
	end
	return chat
end

local function addLongBgChatPane(f, nodes)
	local pane = f.addChild(f.appRoot, f.node("AXGroup", {
		AXDOMClassList = { "relative", "flex", "min-h-0", "flex-1", "bg-chat-pane" },
	}))
	for index = 1, nodes do
		f.addChild(pane, f.node("AXStaticText", { AXValue = "chat " .. index }))
	end
	return pane
end

local function addLongItemActivity(f, options)
	options = options or {}
	local rows = options.rows or 400
	local activity = f.addChild(f.pane, f.node("AXGroup", {
		AXDOMClassList = { "@container/item-activity", "flex", "flex-col", "min-h-0" },
	}))
	f.addChild(activity, f.node("AXButton", { AXTitle = "Back to Home" }))
	f.addChild(activity, f.node("AXButton", { AXTitle = "Bot settings…" }))
	for index = 1, rows do
		local row = f.addChild(activity, f.node("AXGroup", {
			AXDOMClassList = { "group/activity-row", "flex" },
		}))
		f.addChild(row, f.node("AXStaticText", { AXValue = "activity " .. index }))
		f.addChild(row, f.node("AXButton", { AXTitle = "Activity " .. index }))
	end
	return activity
end

local function hasChild(parent, node)
	for _, child in ipairs(parent.attrs.AXChildren or {}) do
		if child == node then return true end
	end
	return false
end

local function removeNodeFromParent(parent, node)
	if not parent then return false end
	local children = parent.attrs.AXChildren or {}
	for index = #children, 1, -1 do
		if children[index] == node then
			table.remove(children, index)
			return true
		end
	end
	return false
end

local function removeRightSidebarTabs(f)
	local keys = {}
	for key in pairs(f.tabs) do keys[#keys + 1] = key end
	for _, key in ipairs(keys) do
		local tab = f.tabs[key]
		removeNodeFromParent(tab.attrs.AXParent, tab)
		f.tabs[key] = nil
	end
end

local function removeRightSidebarPane(f)
	removeNodeFromParent(f.pane.attrs.AXParent, f.pane)
end

local function addFlatBotSettings(f, options)
	options = options or {}
	if f.flatSettings then
		removeNodeFromParent(f.flatSettings.shell, f.flatSettings.nav)
		removeNodeFromParent(f.flatSettings.shell, f.flatSettings.region)
	end
	removeRightSidebarPane(f)
	local nav = f.addChild(f.rightSidebar, f.node("AXGroup", {
		AXSubrole = "AXLandmarkNavigation",
		AXTitle = options.navTitle,
		AXDescription = options.navLabel or "Bot settings",
	}))
	local back = f.addChild(nav, f.node("AXButton", {
		AXTitle = options.title or "Back to Home",
		AXFrame = { x = 1140, y = 96, w = 120, h = 24 },
	}))
	local region = f.addChild(f.rightSidebar, f.node("AXGroup", {
		AXSubrole = "AXLandmarkRegion",
		AXDescription = options.regionLabel or "Settings",
	}))
	f.flatSettings = { nav = nav, region = region, back = back, shell = f.rightSidebar }
	return back
end

local function restoreHomePane(f)
	if f.flatSettings then
		removeNodeFromParent(f.flatSettings.shell, f.flatSettings.nav)
		removeNodeFromParent(f.flatSettings.shell, f.flatSettings.region)
		f.flatSettings = nil
	end
	if not hasChild(f.rightSidebar, f.pane) then
		f.addChild(f.rightSidebar, f.pane)
	end
	f:showItemList()
end

local function collapseRightSidebar(f)
	removeRightSidebarTabs(f)
	removeRightSidebarPane(f)
end

local function assertNoTimeoutAlerts(f, label)
	for _, alert in ipairs(f.alerts) do
		assert(not alert:find("超时", 1, true), label .. ": " .. alert)
	end
end

local function installMaccyPanel(f)
	local maccyApp = { _pid = 999 }
	function maccyApp:bundleID() return "org.p0deje.Maccy" end
	local maccyWindow = {}
	function maccyWindow:isVisible() return true end
	function maccyWindow:role() return "AXWindow" end
	function maccyWindow:subrole() return "AXSystemDialog" end
	function maccyWindow:isStandard() return false end
	function maccyWindow:application() return maccyApp end
	function maccyApp:allWindows() return { maccyWindow } end
	f.maccyApps = { maccyApp }
	return maccyApp, maccyWindow
end

local function assertShellItemTask(task, cliPath)
	assert(task.path == "/bin/sh", "item command must launch /bin/sh, got " .. tostring(task.path))
	assert(type(task.args) == "table" and task.args[1] == "-c", "item command must use sh -c")
	assert(task.args[2] == ITEM_COMMAND_SCRIPT, "item command must use the fixed redirect script")
	assert(task.args[3] == "orca_item_cmd", "item command must pass a fixed argv0")
	assert(type(task.args[4]) == "string" and task.args[4] ~= "", "missing stdout temp path")
	assert(type(task.args[5]) == "string" and task.args[5] ~= "", "missing stderr temp path")
	assert(task.args[4] ~= task.args[5], "stdout and stderr temp paths must differ")
	assert(task.shellScript == ITEM_COMMAND_SCRIPT)
	assert(task.cliPath == (cliPath or MOCK_CLI), "unexpected CLI path: " .. tostring(task.cliPath))
	return task
end

local function tempPathExists(path)
	local file = io.open(path, "rb")
	if file then
		file:close()
		return true
	end
	return false
end

local function assertTempOutputsRemoved(task, label)
	for _, path in ipairs({ task.stdoutPath, task.stderrPath }) do
		assert(type(path) == "string" and path ~= "", "missing temp output path")
		assert(not tempPathExists(path),
			tostring(label or "item task") .. " left temp output: " .. tostring(path))
	end
end

local function withTempOutputSpy(fn)
	local created, removed = {}, {}
	local realTmpname, realRemove = os.tmpname, os.remove
	os.tmpname = function()
		local path = realTmpname()
		created[#created + 1] = path
		return path
	end
	os.remove = function(path)
		removed[path] = true
		return realRemove(path)
	end
	local ok, err = pcall(fn, created, removed)
	os.tmpname = realTmpname
	os.remove = realRemove
	if not ok then error(err, 0) end
	return created, removed
end

local function startItemLookup(f)
	local ok, reason = f.module.perform("activate_item")
	assert(ok, "activate_item failed to start: " .. tostring(reason))
	local task = f:lastTask()
	assert(task and task.started, "item lookup task must start")
	return task
end

local function pulseUiRetry(f)
	local timer = f:activeTimers()[1]
	assert(timer, "expected a pending UI retry timer")
	assert(timer.delay == 0.15, "unexpected UI retry delay: " .. tostring(timer.delay))
	timer.stopped = true
	timer.callback()
end

local function setTabActive(f, activeKey)
	for _, tab in pairs(f.tabs) do
		local classes = tab.attrs.AXDOMClassList
		for i = #classes, 1, -1 do
			if classes[i] == "bg-pill-active-bg" then table.remove(classes, i) end
		end
	end
	table.insert(f.tabs[activeKey].attrs.AXDOMClassList, "bg-pill-active-bg")
end

local function finishItemLookup(f, task, items, code, nextCursor)
	local result = { items = items }
	if nextCursor ~= nil then result.nextCursor = nextCursor end
	return f:finishTask(task, code or 0, { ok = true, result = result })
end

test("hotkeys register, respond to the shared Orca guard, and clean up on shutdown", function()
	local sourceFile = assert(io.open(keysSource, "r"))
	local source = sourceFile:read("*a")
	sourceFile:close()
	assert(not source:find("eventtap", 1, true), "orca_keys must not install event taps")
	local f = fixture()
	assert(#f.hotkeys == 7, "expected 7 fallback hotkeys, got " .. #f.hotkeys)
	for _, binding in ipairs(f.hotkeys) do
		assert(binding.enabled, "hotkey should start enabled while Orca guard is active")
	end
	assert(#f.taps == 0, "init must not install an event tap")
	assert(f:hotkey({ "cmd", "ctrl" }, "b") ~= nil)
	assert(f:hotkey({ "cmd", "ctrl" }, "p") ~= nil)
	assert(f:hotkey({ "cmd", "ctrl" }, "t") ~= nil)
	assert(f:hotkey({ "cmd", "ctrl" }, "e") ~= nil)
	assert(f:hotkey({ "cmd", "ctrl" }, "o") ~= nil)
	assert(f:hotkey({ "cmd", "ctrl" }, "h") ~= nil, "Cmd+Ctrl+h must open the Bot Home overview")
	assert(f:hotkey({ "cmd", "ctrl" }, ",") ~= nil, "Cmd+Ctrl+, must open Bot settings")
	assert(f:hotkey({ "cmd", "ctrl" }, "n") == nil, "Cmd+Ctrl+n must be removed")
	assert(f:hotkey({ "cmd", "ctrl" }, "j") == nil, "Cmd+Ctrl+j must be removed")
	assert(f:hotkey({ "cmd", "shift" }, "left") == nil, "Cmd+Shift+Left must be removed")
	assert(f:hotkey({ "cmd", "shift" }, "right") == nil, "Cmd+Shift+Right must be removed")
	assert(f:hotkey({ "cmd", "ctrl" }, "[") == nil, "Cmd+Ctrl+[ must be removed")
	assert(f:hotkey({ "cmd", "ctrl" }, "]") == nil, "Cmd+Ctrl+] must be removed")
	assert(f:hotkey({ "cmd", "ctrl", "shift" }, "[") == nil, "Cmd+Ctrl+Shift+[ must be removed")
	assert(f:hotkey({ "cmd", "ctrl", "shift" }, "]") == nil, "Cmd+Ctrl+Shift+] must be removed")
	for _, removed in ipairs({ "collapse_bot", "expand_bot", "new_context_chat", "cycle_panel" }) do
		local okRemoved, reasonRemoved = f.module.perform(removed)
		assert(okRemoved == false and reasonRemoved == "unknown_action", removed .. " must be removed")
	end
	f.alerts = {}
	f:setGuard(false)
	for _, binding in ipairs(f.hotkeys) do
		assert(not binding.enabled, "hotkey must be disabled outside Orca or while Maccy is open")
	end
	local ok, reason = f.module.perform("toggle_bots_section")
	assert(ok == false and reason == "disabled")
	f:setGuard(true)
	for _, binding in ipairs(f.hotkeys) do assert(binding.enabled) end
	-- Invoking through the registered hotkey callback reaches the action.
	local binding = f:hotkey({ "cmd", "ctrl" }, "b")
	binding.callback()
	assert(f.presses[#f.presses] == f.sectionButtons.bots)
	local projectsBinding = f:hotkey({ "cmd", "ctrl" }, "p")
	projectsBinding.callback()
	assert(f.presses[#f.presses] == f.sectionButtons.workspaces,
		"Cmd+Ctrl+p must toggle the merged sidebar section, not Bots")
	local threadsBinding = f:hotkey({ "cmd", "ctrl" }, "t")
	threadsBinding.callback()
	assert(f.presses[#f.presses] == f.sectionButtons.workspaces,
		"Cmd+Ctrl+t must toggle the merged sidebar section")
	-- Cmd+Ctrl+o must be wired to activate_item, not just present in the list.
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	local _, itemButton = f:addSidebarItem(516, "Target")
	local itemHotkey = f:hotkey({ "cmd", "ctrl" }, "o")
	local tasksBefore = #f.tasks
	itemHotkey.callback()
	assert(#f.tasks == tasksBefore + 1, "Cmd+Ctrl+o must start an activate_item lookup")
	local itemTask = f:lastTask()
	assert(itemTask.started)
	assertShellItemTask(itemTask, MOCK_CLI)
	assert(table.concat(itemTask.cliArgs, " "):find("--bot Beta Bot", 1, true), table.concat(itemTask.cliArgs, " "))
	finishItemLookup(f, itemTask, { { number = 516, chat = { kind = "home" } } })
	assert(f.presses[#f.presses] == itemButton, "Cmd+Ctrl+o must open the target Item")
	f.hs.shutdownCallback()
	assert(f.module.cleanup == nil and f.module.hotkeys == nil)
	assert(#f.taps == 0, "no event tap should exist on shutdown")
	assert(#f.guardListeners == 0, "guard listener must be removed on shutdown")
	for _, item in ipairs(f.hotkeys) do assert(item.deleted, "hotkey must be deleted on shutdown") end
	assert(f.baseShutdowns == 1, "previous shutdown callback must still run")
	f.moduleInitialized = false
	package.loaded["orca_bots"] = nil
end)

test("sidebar section toggles target the matching header button only", function()
	local f = fixture()
	for _, case in ipairs({
		{ action = "toggle_bots_section", button = f.sectionButtons.bots },
		{ action = "toggle_projects_section", button = f.sectionButtons.workspaces },
		{ action = "toggle_threads_section", button = f.sectionButtons.workspaces },
	}) do
		local ok = f.module.perform(case.action)
		assert(ok, "action failed: " .. case.action)
		assert(f.presses[#f.presses] == case.button, "wrong button for " .. case.action)
		assert(f.presses[#f.presses] ~= f.allProjectsButton)
	end
	assert(#f.alerts == 0)
	f.sectionButtons.workspaces.attrs.AXEnabled = false
	local ok, reason = f.module.perform("toggle_projects_section")
	assert(ok == false and reason == "section_disabled")
	assert(f.alerts[#f.alerts]:find("Workspaces / Threads", 1, true))
	f:teardown()
end)

test("Orca 1.4.327 merged Workspaces/Threads section supports both hotkeys", function()
	local f = fixture()
	assert(contains(f.sectionHeader.attrs.AXDOMClassList or {}, "group/section-header"),
		"fixture must model the 1.4.327 group/section-header block")
	assert(f.leftSidebar.attrs.AXDOMIdentifier == "workspace-list-region")
	assert(f.sectionButtons.workspaces.attrs.AXTitle == "Collapse Workspaces")
	assert(f.sectionLabel.attrs.AXRole == "AXStaticText" and f.sectionLabel.attrs.AXValue == "Workspaces")
	assert(f.allProjectsButton.attrs.AXTitle == "Collapse all projects")
	for _, view in ipairs({ "Workspaces", "Threads" }) do
		for _, action in ipairs({ "toggle_projects_section", "toggle_threads_section" }) do
			for _, initiallyExpanded in ipairs({ true, false }) do
				f:setMergedSectionView(view, initiallyExpanded)
				local expectedTitle = (initiallyExpanded and "Expand " or "Collapse ") .. view
				assert(f.module.perform(action), action .. " failed for " .. view)
				assert(f.presses[#f.presses] == f.sectionButtons.workspaces)
				assert(f.sectionButtons.workspaces.attrs.AXTitle == expectedTitle,
					action .. " produced " .. tostring(f.sectionButtons.workspaces.attrs.AXTitle))
			end
		end
	end
	for _, pressed in ipairs(f.presses) do
		assert(pressed ~= f.allProjectsButton, "must never press Collapse all projects")
		assert(pressed ~= f.sectionButtons.bots, "must never press the Bots header")
	end
	assert(#f.alerts == 0)
	f:teardown()
end)

test("legacy Projects and Threads section headers remain supported", function()
	local f = fixture()
	-- Replace the merged header with the legacy per-section title button.
	removeNodeFromParent(f.sectionHeader, f.sectionButtons.workspaces)
	removeNodeFromParent(f.sidebarScroll, f.sectionHeader)
	f.addChild(f.sidebarScroll, f.sectionButtons.workspaces)
	for _, title in ipairs({ "Collapse Projects", "Collapse threads" }) do
		f.sectionButtons.workspaces.attrs.AXTitle = title
		f.sectionButtons.workspaces.attrs.AXExpanded = true
		local expandedTitle = title:gsub("^Collapse", "Expand", 1)
		for _, action in ipairs({ "toggle_projects_section", "toggle_threads_section" }) do
			assert(f.module.perform(action), action .. " failed for " .. title)
			assert(f.presses[#f.presses] == f.sectionButtons.workspaces)
			assert(f.sectionButtons.workspaces.attrs.AXTitle == expandedTitle)
			assert(f.module.perform(action), action .. " failed for " .. expandedTitle)
			assert(f.presses[#f.presses] == f.sectionButtons.workspaces)
			assert(f.sectionButtons.workspaces.attrs.AXTitle == title)
		end
	end
	assert(#f.alerts == 0)
	f:teardown()
end)

test("ambiguous merged section headers fail closed without pressing", function()
	local f = fixture()
	local duplicate = f.addChild(f.sectionHeader, f.node("AXButton", {
		AXTitle = "Expand Projects",
		AXExpanded = false,
	}))
	for _, action in ipairs({ "toggle_projects_section", "toggle_threads_section" }) do
		local before = #f.presses
		local ok, reason = f.module.perform(action)
		assert(ok == false and reason == "ambiguous_section", action .. ": " .. tostring(reason))
		assert(#f.presses == before, "ambiguous section must not be pressed")
		assert(f.alerts[#f.alerts]:find("多个目标侧栏分组标题", 1, true))
	end
	removeNodeFromParent(f.sectionHeader, duplicate)
	assert(f.module.perform("toggle_projects_section"))
	assert(f.presses[#f.presses] == f.sectionButtons.workspaces)
	f:teardown()
end)

test("identical duplicate section titles also fail closed", function()
	local f = fixture()
	local workspaceDuplicate = f.addChild(f.sidebarScroll, f.node("AXButton", {
		AXTitle = "Collapse Workspaces",
		AXExpanded = true,
	}))
	local botsDuplicate = f.addChild(f.sidebarScroll, f.node("AXButton", {
		AXTitle = f.sectionButtons.bots.attrs.AXTitle,
		AXExpanded = true,
	}))
	for _, action in ipairs({
		"toggle_projects_section", "toggle_threads_section", "toggle_bots_section",
	}) do
		local before = #f.presses
		local ok, reason = f.module.perform(action)
		assert(ok == false and reason == "ambiguous_section", action .. ": " .. tostring(reason))
		assert(#f.presses == before, "identical duplicate section must not be pressed")
	end
	removeNodeFromParent(f.sidebarScroll, workspaceDuplicate)
	removeNodeFromParent(f.sidebarScroll, botsDuplicate)
	for _, action in ipairs({
		"toggle_projects_section", "toggle_threads_section", "toggle_bots_section",
	}) do
		assert(f.module.perform(action), action .. " should work after duplicates are removed")
	end
	f:teardown()
end)

test("section toggles reject decoy Collapse/Expand buttons when no header matches", function()
	local f = fixture()
	removeNodeFromParent(f.sidebarScroll, f.sectionHeader)
	local expandAll = f.addChild(f.sidebarScroll, f.node("AXButton", {
		AXTitle = "Expand all projects",
		AXExpanded = false,
	}))
	for _, action in ipairs({ "toggle_projects_section", "toggle_threads_section" }) do
		local before = #f.presses
		local ok, reason = f.module.perform(action)
		assert(ok == false and reason == "section_not_found", action .. ": " .. tostring(reason))
		assert(#f.presses == before, "decoy section button must not be pressed")
	end
	assert(#f.presses == 0)
	assert(f.allProjectsButton.attrs.AXTitle == "Collapse all projects")
	assert(expandAll.attrs.AXTitle == "Expand all projects")
	f:teardown()
end)

test("section titles require exact anchors and ignore AXHelp spoofing", function()
	local f = fixture()
	-- Trusted title and description agree on the real 1.4.327 button.
	f.sectionButtons.workspaces.attrs.AXDescription = "Collapse Workspaces"
	-- Decoys and pseudo titles must not add matches or get pressed.
	f.allProjectsButton.attrs.AXHelp = "Collapse Workspaces"
	for _, pseudo in ipairs({
		{ AXTitle = "Collapse Workspaces and other sections", AXExpanded = true },
		{ AXTitle = "Collapse WorkspacesX", AXExpanded = true },
		{ AXTitle = "Collapse Threads extra", AXExpanded = true },
		{ AXTitle = "Collapse Projects extra", AXExpanded = true },
		{ AXTitle = "Collapse Bots and other sections", AXExpanded = true },
		{ AXTitle = "Collapse Bots, 3 bots and other sections", AXExpanded = true },
		{
			AXTitle = "Collapse Workspaces",
			AXDescription = "Collapse all projects",
			AXExpanded = true,
		},
	}) do
		f.addChild(f.sectionHeader, f.node("AXButton", pseudo))
	end
	f.addChild(f.sidebarScroll, f.node("AXButton", {
		AXTitle = "Collapse all bots",
		AXHelp = "Collapse Bots, 3 bots, 0 need you, 0 unread, 0 working",
		AXExpanded = true,
	}))
	assert(f.module.perform("toggle_projects_section"))
	assert(f.presses[#f.presses] == f.sectionButtons.workspaces)
	assert(f.sectionButtons.workspaces.attrs.AXTitle == "Expand Workspaces")
	assert(f.module.perform("toggle_threads_section"))
	assert(f.presses[#f.presses] == f.sectionButtons.workspaces)
	assert(f.sectionButtons.workspaces.attrs.AXTitle == "Collapse Workspaces")
	assert(f.module.perform("toggle_bots_section"))
	assert(f.presses[#f.presses] == f.sectionButtons.bots)
	for _, pressed in ipairs(f.presses) do
		assert(pressed ~= f.allProjectsButton, "AXHelp must never make Collapse all projects pressable")
	end
	assert(#f.alerts == 0)
	-- Without the real headers, pseudo titles, AXHelp spoofs and conflicting
	-- title/description pairs all fail closed without a press.
	local g = fixture()
	removeNodeFromParent(g.sidebarScroll, g.sectionHeader)
	g.sectionButtons.bots.attrs.AXTitle = "Collapse all bots"
	g.sectionButtons.bots.attrs.AXHelp = "Collapse Bots, 3 bots, 0 need you, 0 unread, 0 working"
	g.allProjectsButton.attrs.AXHelp = "Collapse Workspaces"
	for _, pseudo in ipairs({
		{ AXTitle = "Collapse Workspaces and other sections", AXExpanded = true },
		{ AXTitle = "Collapse WorkspacesX", AXExpanded = true },
		{ AXTitle = "Collapse Bots and other sections", AXExpanded = true },
		{ AXTitle = "Collapse Bots, 3 bots and other sections", AXExpanded = true },
		{
			AXTitle = "Collapse Workspaces",
			AXDescription = "Collapse all projects",
			AXExpanded = true,
		},
	}) do
		g.addChild(g.sidebarScroll, g.node("AXButton", pseudo))
	end
	for _, action in ipairs({
		"toggle_projects_section", "toggle_threads_section", "toggle_bots_section",
	}) do
		local before = #g.presses
		local ok, reason = g.module.perform(action)
		assert(ok == false and reason == "section_not_found", action .. ": " .. tostring(reason))
		assert(#g.presses == before, "pseudo or spoofed section must not be pressed")
	end
	g:teardown()
	f:teardown()
end)

test("section toggles stay fast with a long tail bg-chat-pane", function()
	local f = fixture({ readCostNs = 50e3 })
	addLongBgChatPane(f, 1200)
	for _, case in ipairs({
		{ action = "toggle_bots_section", button = f.sectionButtons.bots },
		{ action = "toggle_projects_section", button = f.sectionButtons.workspaces },
		{ action = "toggle_threads_section", button = f.sectionButtons.workspaces },
	}) do
		local beforeClock = f.clockNs
		local ok, reason = f.module.perform(case.action)
		local elapsed = f.clockNs - beforeClock
		assert(ok, case.action .. " failed: " .. tostring(reason))
		assert(f.presses[#f.presses] == case.button, "wrong button for " .. case.action)
		assert(elapsed < 50e6, string.format("%s took %.2fms with long chat tail",
			case.action, elapsed / 1e6))
	end
	assert(#f.alerts == 0)
	f:teardown()
end)

test("multiple workspace-list-region containers fail closed", function()
	local f = fixture()
	local second = f.addChild(f.appRoot, f.node("AXGroup", {
		AXDOMIdentifier = "workspace-list-region",
		AXDOMClassList = { "relative", "flex", "flex-col" },
	}))
	f.addChild(second, f.node("AXButton", { AXTitle = "Collapse Workspaces", AXExpanded = true }))
	f.addChild(second, f.node("AXButton", {
		AXTitle = f.sectionButtons.bots.attrs.AXTitle, AXExpanded = true,
	}))
	for _, action in ipairs({
		"toggle_projects_section", "toggle_threads_section", "toggle_bots_section",
	}) do
		local before = #f.presses
		local ok, reason = f.module.perform(action)
		assert(ok == false and reason == "ambiguous_left_sidebar", action .. ": " .. tostring(reason))
		assert(#f.presses == before, "ambiguous left sidebar containers must not be pressed")
		assert(f.alerts[#f.alerts]:find("多个左侧栏容器", 1, true))
	end
	f:teardown()
end)

test("section toggles ignore same-name buttons outside the left sidebar", function()
	local f = fixture()
	local rightDecoy = f.addChild(f.rightSidebar, f.node("AXButton", {
		AXTitle = "Expand Workspaces", AXExpanded = false,
	}))
	local paneDecoy = f.addChild(f.pane, f.node("AXButton", {
		AXTitle = "Collapse Workspaces", AXExpanded = true,
	}))
	assert(f.module.perform("toggle_projects_section"))
	assert(f.presses[#f.presses] == f.sectionButtons.workspaces)
	assert(f.presses[#f.presses] ~= rightDecoy and f.presses[#f.presses] ~= paneDecoy)
	assert(f.sectionButtons.workspaces.attrs.AXTitle == "Expand Workspaces")
	removeNodeFromParent(f.sidebarScroll, f.sectionHeader)
	local before = #f.presses
	local ok, reason = f.module.perform("toggle_threads_section")
	assert(ok == false and reason == "section_not_found", tostring(reason))
	assert(#f.presses == before, "right sidebar same-name buttons must not be pressed")
	f:teardown()

	local g = fixture()
	g.leftSidebar.attrs.AXDOMIdentifier = nil
	g:setMergedSectionView("Workspaces", true)
	local rightDecoy2 = g.addChild(g.rightSidebar, g.node("AXButton", {
		AXTitle = "Collapse Workspaces", AXExpanded = true,
	}))
	local paneDecoy2 = g.addChild(g.pane, g.node("AXButton", {
		AXTitle = "Collapse Workspaces", AXExpanded = true,
	}))
	assert(g.module.perform("toggle_projects_section"))
	assert(g.presses[#g.presses] == g.sectionButtons.workspaces)
	assert(g.presses[#g.presses] ~= rightDecoy2 and g.presses[#g.presses] ~= paneDecoy2)
	assert(g.sectionButtons.workspaces.attrs.AXTitle == "Expand Workspaces")
	removeNodeFromParent(g.sidebarScroll, g.sectionHeader)
	local before2 = #g.presses
	local ok2, reason2 = g.module.perform("toggle_threads_section")
	assert(ok2 == false and reason2 == "section_not_found", tostring(reason2))
	assert(#g.presses == before2, "fallback must prune right sidebar same-name buttons")
	g:teardown()
end)

test("section scan prunes long non-sidebar subtrees inside and outside the sidebar", function()
	local f = fixture({ readCostNs = 50e3 })
	addLongBgChatPane(f, 1200)
	local innerPane = f.addChild(f.sidebarScroll, f.node("AXGroup", {
		AXDOMClassList = { "relative", "flex", "min-h-0", "flex-1", "bg-chat-pane" },
	}))
	for index = 1, 1200 do
		f.addChild(innerPane, f.node("AXStaticText", { AXValue = "inner chat " .. index }))
	end
	f.addChild(f.rightSidebar, f.node("AXButton", {
		AXTitle = "Collapse Workspaces", AXExpanded = true,
	}))
	local beforeClock = f.clockNs
	assert(f.module.perform("toggle_projects_section"))
	local elapsed = f.clockNs - beforeClock
	assert(f.presses[#f.presses] == f.sectionButtons.workspaces)
	assert(elapsed < 50e6, string.format("pruned container scan took %.2fms", elapsed / 1e6))
	f:teardown()
end)

test("legacy fallback performs one bounded scan without a container", function()
	local g = fixture({ readCostNs = 50e3 })
	g.leftSidebar.attrs.AXDOMIdentifier = nil
	addLongBgChatPane(g, 1200)
	local plainTail = g.addChild(g.leftSidebar, g.node("AXGroup", {
		AXDOMClassList = { "relative", "flex", "flex-col" },
	}))
	for index = 1, 750 do
		g.addChild(plainTail, g.node("AXStaticText", { AXValue = "legacy row " .. index }))
	end
	local rightDecoy = g.addChild(g.rightSidebar, g.node("AXButton", {
		AXTitle = "Collapse Workspaces", AXExpanded = true,
	}))
	local beforeClock = g.clockNs
	assert(g.module.perform("toggle_threads_section"))
	local elapsed = g.clockNs - beforeClock
	assert(g.presses[#g.presses] == g.sectionButtons.workspaces)
	assert(g.presses[#g.presses] ~= rightDecoy)
	assert(g.sectionButtons.workspaces.attrs.AXTitle == "Expand Workspaces")
	assert(elapsed < 70e6, string.format("legacy fallback scan took %.2fms", elapsed / 1e6))
	g:teardown()
end)

test("legacy fallback still fails closed on duplicate section headers", function()
	local f = fixture()
	f.leftSidebar.attrs.AXDOMIdentifier = nil
	local duplicate = f.addChild(f.sidebarScroll, f.node("AXButton", {
		AXTitle = "Expand Workspaces", AXExpanded = false,
	}))
	for _, action in ipairs({ "toggle_projects_section", "toggle_threads_section" }) do
		local before = #f.presses
		local ok, reason = f.module.perform(action)
		assert(ok == false and reason == "ambiguous_section", action .. ": " .. tostring(reason))
		assert(#f.presses == before, "duplicate fallback section must not be pressed")
	end
	removeNodeFromParent(f.sidebarScroll, duplicate)
	assert(f.module.perform("toggle_projects_section"))
	assert(f.presses[#f.presses] == f.sectionButtons.workspaces)
	f:teardown()
end)

test("section toggles revalidate label and enabled state before pressing", function()
	local f = fixture()
	local target = f.sectionButtons.workspaces
	local originalAllProjectsAttr = f.allProjectsButton.attributeValue
	local mutated = false
	f.allProjectsButton.attributeValue = function(self, key)
		local value = originalAllProjectsAttr(self, key)
		if not mutated and key == "AXRole" then
			mutated = true
			target.attrs.AXTitle = "Collapse all projects"
		end
		return value
	end
	local ok, reason = f.module.perform("toggle_projects_section")
	assert(mutated, "target must be rewritten during the post-match scan")
	assert(ok == false and reason == "section_not_found", tostring(reason))
	assert(#f.presses == 0, "rewritten target must not be pressed")
	f:teardown()
end)

test("section toggles revalidate disabled state after actionNames before press", function()
	local f = fixture()
	local target = f.sectionButtons.workspaces
	local originalActionNames = target.actionNames
	local mutated = false
	target.actionNames = function(self)
		if not mutated then
			mutated = true
			self.attrs.AXEnabled = false
		end
		return originalActionNames(self)
	end
	local ok, reason = f.module.perform("toggle_threads_section")
	assert(mutated, "actionNames must run before the press")
	assert(ok == false and reason == "section_disabled", tostring(reason))
	assert(#f.presses == 0, "disabled target must not be pressed")
	f:teardown()
end)

test("section toggles revalidate label before fallback mouse click", function()
	local f = fixture()
	local target = f.sectionButtons.workspaces
	target.attrs.AXFrame = { x = 100, y = 100, w = 120, h = 24 }
	target.performAction = function() return nil end
	local originalAttr = target.attributeValue
	local mutated = false
	target.attributeValue = function(self, key)
		local value = originalAttr(self, key)
		if not mutated and key == "AXFrame" then
			mutated = true
			self.attrs.AXTitle = "Collapse all projects"
		end
		return value
	end
	f.hitElement = target
	f.clickElement = target
	local ok, reason = f.module.perform("toggle_projects_section")
	assert(mutated, "target must be rewritten before the click fallback")
	assert(ok == false and reason == "section_not_found", tostring(reason))
	assert(#f.presses == 0 and #f.events == 0, "rewritten target must not fall back to a click")
	f:teardown()
end)

test("section toggles abort mouse fallback when state changes before down/up", function()
	for _, mutation in ipairs({ "label", "disabled" }) do
		local f = fixture()
		local target = f.sectionButtons.workspaces
		target.attrs.AXFrame = { x = 100, y = 100, w = 120, h = 24 }
		target.performAction = function() return nil end
		f.hitElement = target
		f.clickElement = target
		local hitCalls = 0
		f.hitOverride = function()
			hitCalls = hitCalls + 1
			if hitCalls == 2 then
				if mutation == "label" then
					target.attrs.AXTitle = "Collapse all projects"
				else
					target.attrs.AXEnabled = false
				end
			end
			return target
		end
		local ok, reason = f.module.perform("toggle_projects_section")
		local expected = mutation == "label" and "section_not_found" or "section_disabled"
		assert(hitCalls >= 2, "second hit test must run before the abort check")
		assert(ok == false and reason == expected, mutation .. ": " .. tostring(reason))
		assert(#f.events == 0, "aborted click must not post mouse down/up events")
		f:teardown()
	end
end)

test("section toggles treat nil AXPress with flipped state as success without click", function()
	for _, mode in ipairs({ "label", "expanded" }) do
		local f = fixture()
		local target = f.sectionButtons.workspaces
		target.attrs.AXFrame = { x = 100, y = 100, w = 120, h = 24 }
		local pressCalls = 0
		target.performAction = function(self)
			pressCalls = pressCalls + 1
			if mode == "label" then
				self.attrs.AXTitle = "Expand Workspaces"
			else
				self.attrs.AXExpanded = false
			end
			return nil
		end
		f.hitElement = target
		f.clickElement = target
		local ok, reason = f.module.perform("toggle_projects_section")
		assert(pressCalls == 1, mode .. ": AXPress must be attempted once")
		assert(ok, mode .. " failed: " .. tostring(reason))
		assert(#f.events == 0, mode .. ": flipped state must not fall back to mouse click")
		f:teardown()
	end
end)

test("section toggles exclude popup and menu-only buttons", function()
	local f = fixture()
	f.sectionButtons.workspaces.attrs.AXHasPopup = true
	for _, action in ipairs({ "toggle_projects_section", "toggle_threads_section" }) do
		local before = #f.presses
		local ok, reason = f.module.perform(action)
		assert(ok == false and reason == "section_not_found", action .. ": " .. tostring(reason))
		assert(#f.presses == before)
	end
	f.sectionButtons.bots.attrs.AXHasPopup = true
	local okBots, reasonBots = f.module.perform("toggle_bots_section")
	assert(okBots == false and reasonBots == "section_not_found", tostring(reasonBots))
	f:teardown()

	local g = fixture()
	removeNodeFromParent(g.sidebarScroll, g.sectionHeader)
	local menuOnly = g.addChild(g.sidebarScroll, g.node("AXButton", {
		AXTitle = "Collapse Workspaces", AXExpanded = true,
	}))
	menuOnly.actions = { "AXShowMenu" }
	g.sectionButtons.bots.actions = { "AXShowMenu" }
	for _, action in ipairs({
		"toggle_projects_section", "toggle_threads_section", "toggle_bots_section",
	}) do
		local before = #g.presses
		local ok, reason = g.module.perform(action)
		assert(ok == false and reason == "section_not_found", action .. ": " .. tostring(reason))
		assert(#g.presses == before, "menu-only button must not be pressed")
	end
	g:teardown()
end)

test("toggle Bot chats presses the selected Bot's Fold/Unfold button", function()
	local f = fixture()
	f:selectBot(2)
	assert(f.module.perform("toggle_bot_chats"))
	assert(f.presses[#f.presses] == f.botRows[2].foldButton)
	assert(f.botRows[2].foldButton.attrs.AXTitle == "Fold Bot 2")
	assert(f.module.perform("toggle_bot_chats"))
	assert(f.presses[#f.presses] == f.botRows[2].foldButton)
	assert(f.botRows[2].foldButton.attrs.AXTitle == "Unfold Bot 2")
	f.botRows[2].foldButton = nil
	-- Remove the button from the AX tree as well.
	local children = f.botRows[2].attrs.AXChildren
	for index = #children, 1, -1 do
		if children[index].attrs.AXTitle == "Unfold Bot 2" then table.remove(children, index) end
	end
	local ok, reason = f.module.perform("toggle_bot_chats")
	assert(ok == false and reason == "fold_not_found")
	assert(f.alerts[#f.alerts]:find("展开或收起当前 Orca Bot 聊天失败", 1, true))
	f:teardown()
end)

test("expanded active Bot row still matches for folding", function()
	local f = fixture()
	local row = f.botRows[2]
	row.attrs.AXDOMClassList = { "group/row-end", "worktree-sidebar-card-hover" }
	row.foldButton.attrs.AXTitle = "Fold Bot 2"
	row.foldButton.attrs.AXExpanded = true
	assert(f.module.perform("toggle_bot_chats"))
	assert(f.presses[#f.presses] == row.foldButton)
	assert(row.foldButton.attrs.AXTitle == "Unfold Bot 2")
	f:teardown()
end)

test("Bot chat rows do not shadow the selected Bot row or its fold button", function()
	local f = fixture()
	f:selectBot(2)
	-- Real Orca 1.4.324 supports row-end Bot cards with chat rows in a sibling
	-- container of the same BotSidebarEntry wrapper.
	local chatRow = addBotChat(f, 2, { active = true, title = "Home Chat · now" })
	local chatFold = f.addChild(chatRow, f.node("AXButton", { AXTitle = "Unfold Home Chat" }))
	assert(f.module.perform("toggle_bot_chats"))
	assert(f.presses[#f.presses] == f.botRows[2].foldButton,
		"must press the Bot's fold button, not a chat row button")
	assert(chatFold.attrs.AXTitle == "Unfold Home Chat")
	f:teardown()
end)

test("two expanded Bot entries resolve the unique owning Bot through the shared entry wrapper", function()
	local f = fixture()
	for index, row in ipairs(f.botRows) do
		row.attrs.AXDOMClassList = { "group/row-end", "worktree-sidebar-card-hover" }
		row.attrs.AXSelected = false
		row.foldButton.attrs.AXTitle = "Fold Bot " .. index
	end
	-- Two expanded entries with no selected row; the highlighted chat lives as a
	-- sibling of the Bot card, not as a descendant of the Bot row.
	addBotChat(f, 2, { active = true })
	assert(f.module.perform("toggle_bot_chats"))
	assert(f.presses[#f.presses] == f.botRows[2].foldButton,
		"toggle must use the Bot that owns the active sibling chat")
	-- Item navigation uses the same active-Bot resolution.
	setBotName(f, 2, "Beta Bot")
	local _, button = f:addSidebarItem(516, "Target")
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(f.presses[#f.presses] == button)
	f:teardown()
end)

test("flattened BotSidebarEntry siblings still map active chats to the preceding Bot row", function()
	local f = fixture()
	local flat = {}
	for index = 1, #f.botRows do
		local row = f.botRows[index]
		row.attrs.AXDOMClassList = { "group/row-end", "worktree-sidebar-card-hover" }
		row.attrs.AXSelected = false
		row.foldButton.attrs.AXTitle = "Fold Bot " .. index
		table.insert(flat, row)
		table.insert(flat, row.chatContainer)
	end
	for _, element in ipairs(flat) do
		element.attrs.AXParent = f.list
		element.attrs.AXWindow = f.window.ax
	end
	f.list.attrs.AXChildren = flat
	addBotChat(f, 2, { active = true })
	assert(f.module.perform("toggle_bot_chats"))
	assert(f.presses[#f.presses] == f.botRows[2].foldButton)
	f:teardown()
end)

test("toggle Bot chats falls back to the Bot owning the active chat session", function()
	local f = fixture()
	for _, row in ipairs(f.botRows) do
		row.attrs.AXDOMClassList = { "group/row-end", "worktree-sidebar-card-hover" }
		row.attrs.AXSelected = false
	end
	addBotChat(f, 1, { active = true })
	assert(f.module.perform("toggle_bot_chats"))
	assert(f.presses[#f.presses] == f.botRows[1].foldButton,
		"must use the Bot that owns the highlighted session chat")
	-- A selected Bot row still takes priority over the session fallback.
	local before = #f.presses
	f.botRows[3].attrs.AXDOMClassList = { "group/row-end" }
	f.botRows[3].attrs.AXSelected = true
	assert(f.module.perform("toggle_bot_chats"))
	assert(f.presses[#f.presses] == f.botRows[3].foldButton,
		"selected Bot row must win over the session fallback")
	assert(#f.presses == before + 1)
	f:teardown()
end)

test("two expanded Bots with 100 leading chats resolve E/O within the scan budget", function()
	local f = fixture({ readCostNs = 50e3 })
	local row1, row2 = f.botRows[1], f.botRows[2]
	for _, row in ipairs(f.botRows) do
		row.attrs.AXDOMClassList = { "group/row-end", "worktree-sidebar-card-hover" }
		row.attrs.AXSelected = false
	end
	row1.foldButton.attrs.AXTitle = "Fold Bot 1"
	row2.foldButton.attrs.AXTitle = "Fold Bot 2"
	for index = 1, 100 do
		addBotChat(f, 1, { title = "Leading chat " .. index })
	end
	addBotChat(f, 2, { active = true, title = "Home" })
	-- E: toggle the active Bot's chats.
	assert(f.module.perform("toggle_bot_chats"))
	assert(f.presses[#f.presses] == row2.foldButton)
	row1.foldButton.attrs.AXTitle = "Unfold Bot 1"
	-- O: item activation resolves the same active Bot and opens its item.
	setBotName(f, 2, "Beta Bot")
	local _, button = f:addSidebarItem(516, "Target")
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(f.presses[#f.presses] == button)
	for _, alert in ipairs(f.alerts) do
		assert(not alert:find("超时", 1, true), "unexpected scan timeout: " .. alert)
	end
	f:teardown()
end)

test("orphan chat containers are not assigned to the previous Bot row", function()
	local f = fixture()
	for index, row in ipairs(f.botRows) do
		row.attrs.AXDOMClassList = { "group/row-end", "worktree-sidebar-card-hover" }
		row.attrs.AXSelected = false
		row.foldButton.attrs.AXTitle = "Fold Bot " .. index
	end
	-- Wrapper without a Bot row containing an active chat must stay orphaned.
	local orphanWrapper = f.addChild(f.list, f.node("AXGroup", { AXDOMClassList = { "flex", "flex-col" } }))
	local orphanContainer = f.addChild(orphanWrapper, f.node("AXGroup", {
		AXDOMClassList = { "flex", "flex-col", "gap-1", "pt-1", "pb-2", "transition-opacity", "duration-200", "empty:hidden" },
	}))
	f.addChild(orphanContainer, f.node("AXButton", {
		AXTitle = "Orphan active chat",
		AXDOMClassList = { "group/bot-chat", "bg-sidebar-accent" },
	}))
	local ok, reason = f.module.perform("toggle_bot_chats")
	assert(ok == false and reason == "no_active_bot", "orphan chat must not resolve a Bot row")
	assert(#f.presses == 0)
	f:teardown()
end)

test("Bot scan enforces its time budget during fold lookup and large chat scans", function()
	-- Fold button lookup must consume budget and fail closed when exhausted.
	local foldBudget = fixture()
	foldBudget.botRows[2].attrs.AXDOMClassList = { "group/row-end", "worktree-sidebar-card-hover" }
	foldBudget.botRows[2].attrs.AXSelected = false
	-- Add many dummy children before row 2's fold button so the fold walk is huge.
	local row2 = foldBudget.botRows[2]
	local fold = row2.foldButton
	row2.attrs.AXChildren = { fold }
	for _ = 1, 2600 do
		local dummy = foldBudget.node("AXStaticText", { AXValue = "spacer" })
		table.insert(row2.attrs.AXChildren, 1, dummy)
	end
	foldBudget.botRows[1].attrs.AXTitle = nil
	foldBudget.botRows[1].attrs.AXDOMClassList = { "group/row-end", "worktree-sidebar-card-hover" }
	foldBudget.botRows[1].attrs.AXSelected = false
	foldBudget.botRows[3].attrs.AXDOMClassList = { "group/row-end", "worktree-sidebar-card-hover" }
	foldBudget.botRows[3].attrs.AXSelected = false
	row2.foldButton.attrs.AXTitle = "Fold Bot 2"
	local okFold, foldReason = foldBudget.module.perform("toggle_bot_chats")
	assert(okFold == false and foldReason == "scan_timeout", tostring(foldReason))
	assert(#foldBudget.presses == 0)
	foldBudget:teardown()

	-- Chat scan exceeding the time budget must time out rather than succeeding.
	local chatBudget = fixture()
	for index, row in ipairs(chatBudget.botRows) do
		row.attrs.AXDOMClassList = { "group/row-end", "worktree-sidebar-card-hover" }
		row.attrs.AXSelected = false
		row.foldButton.attrs.AXTitle = "Fold Bot " .. index
	end
	for index = 1, 2600 do
		addBotChat(chatBudget, 1, { title = "Chat " .. index })
	end
	addBotChat(chatBudget, 2, { active = true, title = "Late active" })
	local okChat, chatReason = chatBudget.module.perform("toggle_bot_chats")
	assert(okChat == false and chatReason == "scan_timeout", tostring(chatReason))
	assert(#chatBudget.presses == 0)
	chatBudget:teardown()
end)

test("flattened orphan chat after an intervening sibling is not attached to the previous Bot", function()
	local f = fixture()
	for _, row in ipairs(f.botRows) do
		row.attrs.AXDOMClassList = { "group/row-end", "worktree-sidebar-card-hover" }
		row.attrs.AXSelected = false
	end
	local row1, row2 = f.botRows[1], f.botRows[2]
	row1.foldButton.attrs.AXTitle = "Fold Bot 1"
	row2.foldButton.attrs.AXTitle = "Fold Bot 2"
	local spacer = f.node("AXGroup", { AXDOMClassList = { "flex", "flex-col" } })
	local orphanContainer = f.node("AXGroup", {
		AXDOMClassList = { "flex", "flex-col", "gap-1", "pt-1", "pb-2", "transition-opacity", "duration-200", "empty:hidden" },
	})
	f.addChild(orphanContainer, f.node("AXButton", {
		AXTitle = "Orphan active chat",
		AXDOMClassList = { "group/bot-chat", "bg-sidebar-accent" },
	}))
	for _, element in ipairs({ row1, row2, spacer, orphanContainer }) do
		element.attrs.AXParent = f.list
		element.attrs.AXWindow = f.window.ax
	end
	f.list.attrs.AXChildren = { row1, row2, spacer, orphanContainer }
	local ok, reason = f.module.perform("toggle_bot_chats")
	assert(ok == false and reason == "no_active_bot", tostring(reason))
	assert(#f.presses == 0)
	f:teardown()
end)

test("active chat rows still honor aria-current and AXCurrent markers", function()
	for _, marker in ipairs({ "aria", "current" }) do
		local f = fixture()
		for _, row in ipairs(f.botRows) do
			row.attrs.AXDOMClassList = { "group/row-end", "worktree-sidebar-card-hover" }
			row.attrs.AXSelected = false
		end
		f.botRows[1].foldButton.attrs.AXTitle = "Fold Bot 1"
		f.botRows[2].foldButton.attrs.AXTitle = "Fold Bot 2"
		local chat
		if marker == "aria" then
			chat = addBotChat(f, 2, { ariaCurrent = "true" })
		else
			chat = addBotChat(f, 2, { current = "true" })
		end
		assert(chat)
		assert(f.module.perform("toggle_bot_chats"))
		assert(f.presses[#f.presses] == f.botRows[2].foldButton,
			"active chat marker must resolve owning Bot: " .. marker)
		f:teardown()
	end
end)

test("selected Bot with 2600 leading card children stops E/O within the shared budget", function()
	local function makeLargeCard()
		local f = fixture({ readCostNs = 50e3 })
		f:selectBot(2)
		local row2 = f.botRows[2]
		local children = {}
		for _ = 1, 2600 do
			children[#children + 1] = f.node("AXStaticText", { AXValue = "" })
		end
		for _, child in ipairs(row2.attrs.AXChildren or {}) do
			children[#children + 1] = child
		end
		row2.attrs.AXChildren = children
		return f
	end
	local function assertWithinBudget(f, before, label)
		local elapsed = f.clockNs - before
		assert(elapsed <= 251e6, label .. " exceeded shared scan budget: " .. tostring(elapsed))
	end
	-- E
	local e = makeLargeCard()
	local beforeE = e.clockNs
	local okE, reasonE = e.module.perform("toggle_bot_chats")
	assert(okE == false and reasonE == "scan_timeout", tostring(reasonE))
	assert(#e.presses == 0)
	assertWithinBudget(e, beforeE, "toggle_bot_chats")
	assert(e.alerts[#e.alerts]:find("AX 查询超时", 1, true), e.alerts[#e.alerts])
	e:teardown()
	-- O/activate item
	local o = makeLargeCard()
	local beforeO = o.clockNs
	local okO, reasonO = o.module.perform("activate_item")
	assert(okO == false and reasonO == "scan_timeout", tostring(reasonO))
	assert(#o.tasks == 0)
	assertWithinBudget(o, beforeO, "activate_item")
	o:teardown()
end)

test("selected Bot reuses a reachable Fold reference without rescanning trailing card children", function()
	local f = fixture({ readCostNs = 50e3 })
	f:selectBot(2)
	local row2 = f.botRows[2]
	local children = row2.attrs.AXChildren or {}
	for _ = 1, 2600 do
		children[#children + 1] = f.node("AXStaticText", { AXValue = "" })
	end
	row2.attrs.AXChildren = children
	row2.foldButton.attrs.AXTitle = "Unfold Bot 2"
	local before = f.clockNs
	assert(f.module.perform("toggle_bot_chats"))
	assert(f.presses[#f.presses] == row2.foldButton)
	assert(f.clockNs - before < 20e6, "fold lookup should stop once the Fold button is found")
	f:teardown()
end)

test("pressElement revalidates frontmost and Maccy right before AXPress", function()
	local f = fixture()
	f:selectBot(2)
	installMaccyPanel(f)
	local ok, reason = f.module.perform("toggle_bot_chats")
	assert(ok == false and reason == "maccy_open")
	assert(#f.presses == 0)
	assert(f.alerts[#f.alerts]:find("Maccy 面板已打开", 1, true), f.alerts[#f.alerts])
	f.maccyApps = nil
	-- Focus/frontmost lost after reading actions but before AXPress.
	local fold = f.botRows[2].foldButton
	fold.actionNames = function()
		f.orca._front = false
		return { "AXPress" }
	end
	local ok2, reason2 = f.module.perform("toggle_bot_chats")
	assert(ok2 == false and reason2 == "focus_changed")
	assert(#f.presses == 0)
	f.orca._front = true
	-- Maccy appears during the same final window.
	fold.actionNames = function()
		installMaccyPanel(f)
		return { "AXPress" }
	end
	local ok3, reason3 = f.module.perform("toggle_bot_chats")
	assert(ok3 == false and reason3 == "maccy_open")
	assert(#f.presses == 0)
	f.maccyApps = nil
	f:teardown()
end)

test("real Maccy panel detection and inner query failures fail closed", function()
	local f = fixture()
	f:selectBot(2)
	installMaccyPanel(f)
	local ok, reason = f.module.perform("toggle_bot_chats")
	assert(ok == false and reason == "maccy_open", tostring(reason))
	assert(#f.presses == 0)
	assert(#f.taps == 0)
	f.maccyApps = nil
	-- Inner Maccy lookup failure (applicationsForBundleID throws) must fail closed.
	f.maccyApplicationsError = true
	local ok2, reason2 = f.module.perform("toggle_bot_chats")
	assert(ok2 == false and reason2 == "maccy_open", tostring(reason2))
	assert(#f.presses == 0)
	f.maccyApplicationsError = false
	f:teardown()
end)

test("toggle Bot chats falls back to a guarded click when AXPress fails", function()
	local f = fixture()
	f:selectBot(2)
	local fold = f.botRows[2].foldButton
	fold.actions = { "AXShowMenu", "AXScrollToVisible" }
	f.clickElement = fold
	f.hitElement = fold
	assert(f.module.perform("toggle_bot_chats"))
	assert(#f.presses == 0 and #f.events == 2)
	assert(f.events[1].kind == "down" and f.events[2].kind == "up")
	assert(f.pointer.x == 900 and f.pointer.y == 700, "pointer must be restored after synthetic click")
	assert(fold.attrs.AXTitle == "Fold Bot 2")
	f:teardown()
end)

test("activate item prefers the Home chat item with strict number matching and passes explicit local environment", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	local _, btn400 = f:addSidebarItem(400, "Automation item")
	-- Decoy #5160 is listed first; matching #516 must respect the number boundary.
	local _, btn5160 = f:addSidebarItem(5160, "Decoy item")
	local _, btn516 = f:addSidebarItem(516, "Home item")
	local task = startItemLookup(f)
	assertShellItemTask(task, MOCK_CLI)
	assert(table.concat(task.cliArgs, " ")
		== "bot item list --bot Beta Bot --environment local --limit 100 --json",
		"unexpected item list argv: " .. table.concat(task.cliArgs, " "))
	assert(#f:activeTimers() == 1, "item lookup timeout must be armed")
	finishItemLookup(f, task, {
		{ number = 400, chat = { kind = "automation" }, status = "working" },
		{ number = 516, chat = { kind = "home" }, status = "in_progress" },
		{ number = 517, chat = { kind = "chat" }, status = "working" },
	})
	assert(f.presses[#f.presses] == btn516, "must open the Home chat item even when it is not first")
	local focusRetry = f:activeTimers()[1]
	assert(focusRetry and focusRetry.delay == 0.15, "asynchronous detail focus retry must be armed")
	assert(btn400 ~= btn516 and btn516 ~= btn5160)
	f:teardown()
end)

-- Put every candidate on screen and assert that no intermediate page
-- triggers a press, even if it already contains a Needs you Home item.
local function assertItemChoice(pages, expected)
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	local buttons = {}
	for _, items in ipairs(pages) do
		for _, item in ipairs(items) do
			if not buttons[item.number] then
				local _, button = f:addSidebarItem(item.number, "Candidate")
				buttons[item.number] = button
			end
		end
	end
	local task = startItemLookup(f)
	for index, items in ipairs(pages) do
		local cursor = index < #pages and ("page-" .. (index + 1)) or nil
		finishItemLookup(f, task, items, 0, cursor)
		if cursor then
			assert(#f.presses == 0 and #f.events == 0 and #f.tasks == index + 1)
			task = f:lastTask()
		end
	end
	assert(#f.tasks == #pages and #f.presses == 1 and f.presses[1] == buttons[expected])
	assert(#f.events == 0 and #f.alerts == 0)
	f:teardown()
end

test("activate item prioritizes Needs you over a working Home item", function()
	assertItemChoice({ {
		{ number = 1, status = "in_progress", chat = { kind = "home" }, lastActivityAt = 900 },
		{ number = 2, status = "needs_you", chat = { kind = "automation" }, lastActivityAt = 100 },
	} }, 2)
end)

test("activate item prefers Home within Needs you, then the most recent activity", function()
	assertItemChoice({ {
		{ number = 1, status = "needs_you", chat = { kind = "automation" }, lastActivityAt = 900 },
		{ number = 2, status = "needs_you", chat = { kind = "home" }, lastActivityAt = 100 },
		{ number = 3, status = "needs_you", chat = { kind = "home" }, lastActivityAt = 300 },
	} }, 3)
end)

test("activate item looks past a working Home item for Needs you on later pages", function()
	assertItemChoice({
		{ { number = 1, status = "in_progress", chat = { kind = "home" }, lastActivityAt = 900 } },
		{ { number = 2, status = "needs_you", chat = { kind = "automation" }, lastActivityAt = 100 } },
	}, 2)
end)

test("activate item compares expired snoozes across pages of Needs you Home items", function()
	local now = os.time() * 1000
	assertItemChoice({
		{ { number = 1, status = "needs_you", chat = { kind = "home" }, lastActivityAt = now - 2000 } },
		{ { number = 2, status = "needs_you", chat = { kind = "home" },
			lastActivityAt = now - 3000, snoozedUntil = now - 1000 } },
	}, 2)
end)

test("activate item keeps the first copy of a conflicting number across pages", function()
	assertItemChoice({
		{ { number = 1, status = "in_progress", chat = { kind = "home" } } },
		{ { number = 1, status = "needs_you", chat = { kind = "home" } } },
		{ { number = 2, status = "needs_you", chat = { kind = "automation" } } },
	}, 2)
end)

test("activate item keeps display group order without active Needs you items", function()
	assertItemChoice({ {
		{ number = 1, status = "waiting", chat = { kind = "home" }, lastActivityAt = 999 },
		{ number = 2, status = "in_progress", lastActivityAt = 100 },
		{ number = 3, status = "planned", lastActivityAt = 999 },
		{ number = 4, status = "needs_you", chat = { kind = "home" }, snoozedUntil = os.time() * 1000 + 60000 },
	} }, 2)
end)

test("activate item paginates, guards repeated cursors, and orders fallback like the Home panel", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	local _, btn514 = f:addSidebarItem(514, "Needs you item")
	local _, btn515 = f:addSidebarItem(515, "In progress item")
	local _, btn516 = f:addSidebarItem(516, "Home item")
	-- Page 1 has no Home item but advertises a cursor; page 2 holds the Home item.
	local task1 = startItemLookup(f)
	finishItemLookup(f, task1, {
		{ number = 515, status = "in_progress", chat = { kind = "automation" }, lastActivityAt = 500 },
	}, 0, "cursor-1")
	assert(#f.tasks == 2, "nextCursor must trigger a second page")
	local page2 = f:lastTask()
	assertShellItemTask(page2, MOCK_CLI)
	assert(table.concat(page2.cliArgs, " ")
		== "bot item list --bot Beta Bot --environment local --limit 100 --cursor cursor-1 --json",
		"unexpected page 2 argv: " .. table.concat(page2.cliArgs, " "))
	finishItemLookup(f, page2, {
		{ number = 516, status = "needs_you", chat = { kind = "home" }, lastActivityAt = 100 },
	}, 0, "cursor-2")
	assert(#f.tasks == 3 and #f.presses == 0, "must wait for the last page")
	finishItemLookup(f, f:lastTask(), {
		{ number = 517, status = "in_progress", chat = { kind = "automation" }, lastActivityAt = 900 },
	})
	assert(f.presses[#f.presses] == btn516, "Home item on page 2 must still be opened")
	-- Fallback uses the Home panel group order (needs_you before working), not raw CLI order.
	f:showItemList()
	btn514 = select(2, f:addSidebarItem(514, "Needs you item"))
	btn515 = select(2, f:addSidebarItem(515, "In progress item"))
	local task3 = startItemLookup(f)
	finishItemLookup(f, task3, {
		{ number = 515, status = "in_progress", chat = { kind = "automation" }, lastActivityAt = 900 },
		{ number = 514, status = "needs_you", chat = { kind = "automation" }, lastActivityAt = 100 },
	})
	assert(f.presses[#f.presses] == btn514, "fallback must follow Home panel group order")
	-- Repeated cursor must terminate instead of looping forever.
	f:showItemList()
	f:addSidebarItem(515, "Other")
	local tasksBeforeRepeat = #f.tasks
	local task4 = startItemLookup(f)
	finishItemLookup(f, task4, {
		{ number = 515, status = "working", chat = { kind = "automation" } },
	}, 0, "same-cursor")
	local task5 = f:lastTask()
	finishItemLookup(f, task5, {
		{ number = 515, status = "working", chat = { kind = "automation" } },
	}, 0, "same-cursor")
	assert(f.alerts[#f.alerts]:find("分页超过上限", 1, true), f.alerts[#f.alerts])
	assert(#f.tasks == tasksBeforeRepeat + 2, "repeated cursor must not start another page")
	assert(#f:activeTimers() == 0)
	assert(btn515 ~= btn514)
	f:teardown()
end)

test("activate item stops at the pagination page cap", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	f:addSidebarItem(500, "Item")
	local task = startItemLookup(f)
	for page = 1, 10 do
		finishItemLookup(f, task, {
			{ number = 500, status = "working", chat = { kind = "automation" } },
		}, 0, "cursor-" .. tostring(page + 1))
		if page < 10 then
			assert(#f.tasks == 1 + page, "expected page " .. tostring(page + 1))
			task = f:lastTask()
		end
	end
	assert(f.alerts[#f.alerts]:find("分页超过上限", 1, true), f.alerts[#f.alerts])
	assert(#f.tasks == 10, "page cap must stop before an 11th request")
	assert(#f:activeTimers() == 0)
	f:teardown()
end)

test("activate item uses a hit-tested click when the item row lacks AXPress", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	local _, button = f:addSidebarItem(516, "Target")
	button.actions = { "AXShowMenu", "AXScrollToVisible" }
	f.clickElement = button
	f.hitElement = button
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(#f.presses == 0 and #f.events == 2, "real item rows need the synthetic click fallback")
	assert(f.events[1].kind == "down" and f.events[2].kind == "up")
	assert(f.pointer.x == 900 and f.pointer.y == 700, "pointer must be restored after the click")
	f:teardown()
end)

test("activate item detects remote environment even inside sr-only host icon and rejects reserved hosts", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Alpha Bot")
	addBotHost(f, 2, "remote-host-a", { srOnly = true })
	local _, button = f:addSidebarItem(239, "Architecture")
	local task = startItemLookup(f)
	assertShellItemTask(task, MOCK_CLI)
	assert(table.concat(task.cliArgs, " ")
		== "bot item list --bot Alpha Bot --environment remote-host-a --limit 100 --json")
	finishItemLookup(f, task, { { number = 239, chat = { kind = "home" } } })
	assert(f.presses[#f.presses] == button)
	-- Reserved "local" or quoted environment labels must be refused before any task.
	for _, host in ipairs({ "local", "LOCAL", "'local'", '"local"' }) do
		f:showItemList()
		addBotHost(f, 2, host)
		local before = #f.tasks
		local ok, reason = f.module.perform("activate_item")
		assert(ok == false and reason == "invalid_host", "bad host should be rejected: " .. host)
		assert(#f.tasks == before)
	end
	f:teardown()
end)

test("activate item revalidates Bot name and environment before every press and retry", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	local _, button = f:addSidebarItem(516, "Target")
	-- Switch to a same-name Bot on another host while the CLI lookup is in flight.
	local task = startItemLookup(f)
	addBotHost(f, 2, "remote-host-a")
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(#f.presses == 0, "environment change before press must cancel")
	assert(f.alerts[#f.alerts]:find("当前 Bot 或远端环境已变化", 1, true), f.alerts[#f.alerts])
	-- Switch Bot/environment during a UI retry window.
	clearBotHosts(f, 2)
	f:showItemDetail(400, "Other")
	local back = f.detailBack
	back.onPress = function()
		f:showItemList()
		f.targetButton = select(2, f:addSidebarItem(516, "Target"))
	end
	local task2 = startItemLookup(f)
	finishItemLookup(f, task2, { { number = 516, chat = { kind = "home" } } })
	assert(f.presses[#f.presses] == back, "detail back should be pressed once")
	local before = #f.presses
	addBotHost(f, 2, "remote-host-a")
	local timer = f:activeTimers()[1]
	assert(timer and timer.delay == 0.15)
	timer.stopped = true
	timer.callback()
	assert(#f.presses == before, "Bot/environment change before retry must prevent item click")
	assert(f.alerts[#f.alerts]:find("当前 Bot 或远端环境已变化", 1, true), f.alerts[#f.alerts])
	assert(button ~= f.targetButton)
	f:teardown()
end)

test("activate item rejects a Bot name change before pressing the target item", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	f:addSidebarItem(516, "Target")
	local task = startItemLookup(f)
	setBotName(f, 2, "Other Bot")
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(#f.presses == 0, "name change after lookup must cancel item opening")
	assert(f.alerts[#f.alerts]:find("当前 Bot 或远端环境已变化", 1, true), f.alerts[#f.alerts])
	f:teardown()
end)

test("activate item waits through a wider transition window before giving up", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	local back, _ = f:showItemDetail(400, "Other")
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(f.presses[#f.presses] == back)
	-- The detail pane stays in place for two 150ms retry slices, then renders.
	for _ = 1, 2 do
		local timer = f:activeTimers()[1]
		assert(timer and timer.delay == 0.15)
		timer.stopped = true
		timer.callback()
	end
	assert(f.presses[#f.presses] == back, "back must not be pressed again while waiting")
	f:showItemList()
	local _, target = f:addSidebarItem(516, "Target")
	local timer = f:activeTimers()[1]
	assert(timer and timer.delay == 0.15)
	timer.stopped = true
	timer.callback()
	assert(f.presses[#f.presses] == target, "wider transition window must still complete")
	local focusRetry = f:activeTimers()[1]
	assert(focusRetry and focusRetry.delay == 0.15, "asynchronous detail focus retry must be armed")
	f:teardown()
end)

test("activate item returns from another item detail, skips open targets, and bounds missing rows", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	f:showItemDetail(516, "Target")
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(#f.presses == 0, "already-open target item must not be clicked again")
	-- Showing another item: press Home back, then retry on the list.
	local back, _ = f:showItemDetail(400, "Other")
	back.onPress = function()
		f:showItemList()
		f.targetButton = select(2, f:addSidebarItem(516, "Target"))
	end
	local task2 = startItemLookup(f)
	finishItemLookup(f, task2, { { number = 516, chat = { kind = "home" } } })
	assert(f.presses[#f.presses] == back, "other item detail must go back to the list first")
	assert(f.targetButton, "back handler should render the list")
	local timer = f:activeTimers()[1]
	assert(timer and timer.delay == 0.15, "detail-to-list transition must retry")
	timer.stopped = true
	timer.callback()
	assert(f.presses[#f.presses] == f.targetButton, "retry must press the target item row")
	local focusRetry = f:activeTimers()[1]
	assert(focusRetry and focusRetry.delay == 0.15, "asynchronous detail focus retry must be armed")
	-- A back button that does not leave the detail view must not be pressed again,
	-- but the transition window waits several 150ms slices before giving up.
	local back2, _ = f:showItemDetail(400, "Still other")
	local beforeBack = #f.presses
	local taskBack = startItemLookup(f)
	finishItemLookup(f, taskBack, { { number = 516, chat = { kind = "home" } } })
	assert(f.presses[#f.presses] == back2 and #f.presses == beforeBack + 1)
	for _ = 1, 8 do
		timer = f:activeTimers()[1]
		if not timer then break end
		assert(timer.delay == 0.15)
		timer.stopped = true
		timer.callback()
	end
	assert(#f.presses == beforeBack + 1, "failed detail back must not repeat clicks")
	assert(f.alerts[#f.alerts]:find("未找到返回 Item 列表的入口", 1, true), f.alerts[#f.alerts])
	-- Missing/hidden row retries only a bounded number of times then reports an error.
	f:showItemList()
	local task3 = startItemLookup(f)
	finishItemLookup(f, task3, { { number = 999, chat = { kind = "home" } } })
	for _ = 1, 8 do
		local retryTimer = f:activeTimers()[1]
		if not retryTimer then break end
		assert(retryTimer.delay == 0.15, "missing row should schedule a retry")
		retryTimer.stopped = true
		retryTimer.callback()
	end
	assert(f.alerts[#f.alerts]:find("未在 Home 侧栏找到目标 Item", 1, true), f.alerts[#f.alerts])
	assert(#f:activeTimers() == 0)
	f:teardown()
end)

test("activate item dedupes sidebar/tab switches and reports offscreen or missing Home clearly", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	local _, button = f:addSidebarItem(516, "Target")
	-- Offscreen target is rejected explicitly without retries.
	button.attrs.AXFrame = { x = 1130, y = 700, w = 410, h = 20 }
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(#f.presses == 0)
	assert(f.alerts[#f.alerts]:find("不在当前可视区域", 1, true), f.alerts[#f.alerts])
	assert(#f:activeTimers() == 0)
	-- Missing Home tab: press the sidebar toggle at most once, then stop clearly.
	f:showItemList()
	button.attrs.AXFrame = { x = 1130, y = 170, w = 410, h = 20 }
	removeRightSidebarTabs(f)
	f.sidebarToggle.onPress = function() end
	local beforeToggle = #f.presses
	local task2 = startItemLookup(f)
	finishItemLookup(f, task2, { { number = 516, chat = { kind = "home" } } })
	assert(#f.presses == beforeToggle + 1 and f.presses[#f.presses] == f.sidebarToggle)
	for _ = 1, 6 do
		local retry = f:activeTimers()[1]
		if not retry then break end
		assert(retry.delay == 0.15)
		retry.stopped = true
		retry.callback()
	end
	assert(#f.presses == beforeToggle + 1, "sidebar toggle must not be repeated on retries")
	assert(f.alerts[#f.alerts]:find("未找到右侧栏 Home 标签", 1, true), f.alerts[#f.alerts])
	assert(#f:activeTimers() == 0)
	f:teardown()
end)

test("activate item validates item responses and handles busy, CLI failures, timeout and callback crashes", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	f:addSidebarItem(516, "Target")
	local task = startItemLookup(f)
	finishItemLookup(f, task, {})
	assert(f.alerts[#f.alerts]:find("没有待办的 Item", 1, true))
	assert(#f.presses == 0 and #f:activeTimers() == 0)
	local task2 = startItemLookup(f)
	local okBusy, reasonBusy = f.module.perform("activate_item")
	assert(okBusy == false and reasonBusy == "item_busy")
	f:finishTask(task2, 0, {
		ok = true,
		result = { items = { { number = 516, chat = { kind = "home" } } } },
	})
	assert(f.presses[#f.presses] ~= nil)
	local before = #f.presses
	local t3 = startItemLookup(f)
	finishItemLookup(f, t3, nil, 3)
	assert(f.alerts[#f.alerts]:find("退出码 3", 1, true))
	local t4 = startItemLookup(f)
	f:finishTask(t4, 0, "not json")
	assert(f.alerts[#f.alerts]:find("不是有效 JSON", 1, true))
	local t5 = startItemLookup(f)
	f:finishTask(t5, 0, { ok = false, error = "nope" })
	assert(f.alerts[#f.alerts]:find("Item 列表校验失败", 1, true))
	local t6 = startItemLookup(f)
	finishItemLookup(f, t6, { { number = "516", chat = { kind = "home" } } })
	assert(f.alerts[#f.alerts]:find("Item 列表格式异常", 1, true))
	assert(#f.presses == before, "invalid responses must not press anything")
	-- Timeout terminates the task and unlocks the shortcut.
	local t7 = startItemLookup(f)
	local timer = f:activeTimers()[1]
	assert(timer and timer.delay == 15)
	timer.stopped = true
	timer.callback()
	assert(t7.terminated and t7.cleared and t7.clearCount == 1)
	assert(f.alerts[#f.alerts]:find("超时", 1, true))
	assert(#f:activeTimers() == 0)
	-- An exception in the post-CLI AX callback must release item_busy and timers.
	local t8 = startItemLookup(f)
	local originalStillFocused = f.realBots.helpers.stillFocused
	f.realBots.helpers.stillFocused = function() error("boom") end
	f:finishTask(t8, 0, {
		ok = true,
		result = { items = { { number = 516, chat = { kind = "home" } } } },
	})
	assert(f.alerts[#f.alerts]:find("AX 查询失败", 1, true), f.alerts[#f.alerts])
	assert(#f:activeTimers() == 0)
	f.realBots.helpers.stillFocused = originalStillFocused
	local t9 = startItemLookup(f)
	finishItemLookup(f, t9, { { number = 516, chat = { kind = "home" } } })
	assert(f.presses[#f.presses] ~= nil, "busy state must be released after callback failure")
	-- Missing CLI is rejected before any task starts.
	local tasksBefore = #f.tasks
	f.cliMissing = true
	local okMissing, reasonMissing = f.module.perform("activate_item")
	assert(okMissing == false and reasonMissing == "missing_cli")
	assert(#f.tasks == tasksBefore)
	f:teardown()
end)

test("activate item scrubs inherited ORCA_AGENT_SESSION_ID while preserving PATH and paginates", function()
	local f = fixture()
	f.inheritedEnv.ORCA_AGENT_SESSION_ID = "caller-session-id"
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	f:addSidebarItem(516, "Target")
	local task1 = startItemLookup(f)
	assert(task1.environmentSets == 1, "item lookup must set a filtered environment")
	assert(task1.env.ORCA_AGENT_SESSION_ID == nil, "item lookup must not inherit ORCA_AGENT_SESSION_ID")
	assert(task1.env.PATH == f.inheritedEnv.PATH, "item lookup must preserve PATH")
	assert(task1.env.HOME == f.inheritedEnv.HOME, "item lookup must preserve other environment values")
	assertShellItemTask(task1, MOCK_CLI)
	assert(table.concat(task1.cliArgs, " ") == "bot item list --bot Beta Bot --environment local --limit 100 --json",
		"item lookup must pass explicit argv with explicit --bot and --environment")
	finishItemLookup(f, task1, {
		{ number = 515, status = "working", chat = { kind = "automation" } },
	}, 0, "cursor-1")
	assert(#f.tasks == 2, "nextCursor must trigger a second page")
	local task2 = f:lastTask()
	assert(task2.environmentSets == 1, "second page must also set a filtered environment")
	assert(task2.env.ORCA_AGENT_SESSION_ID == nil, "second page must not inherit ORCA_AGENT_SESSION_ID")
	assert(task2.env.PATH == f.inheritedEnv.PATH, "second page must preserve PATH")
	finishItemLookup(f, task2, { { number = 516, status = "in_progress", chat = { kind = "home" } } })
	assert(f.presses[#f.presses] ~= nil)
	f:teardown()
end)

test("activate item aborts before start when environment isolation fails", function()
	local cases = {
		{ name = "environment read", patch = function(handle)
			handle.environment = function() error("environment unavailable") end
		end, needle = "无法读取 orca 子进程环境" },
		{ name = "environment set", patch = function(handle)
			handle.setEnvironment = function() return false end
		end, needle = "无法隔离 ORCA_AGENT_SESSION_ID" },
	}
	for _, case in ipairs(cases) do
		local f = fixture()
		f:selectBot(2)
		setBotName(f, 2, "Beta Bot")
		f:addSidebarItem(516, "Target")
		f.onTaskCreated = function(handle) case.patch(handle) end
		local ok, reason = f.module.perform("activate_item")
		assert(ok == true, case.name .. " should enqueue the lookup: " .. tostring(reason))
		local failedTask = f:lastTask()
		assert(failedTask and not failedTask.started, case.name .. " must not start the orca task")
		assert(f.alerts[#f.alerts]:find(case.needle, 1, true), f.alerts[#f.alerts])
		assert(#f:activeTimers() == 0, case.name .. " must not arm a timeout timer")
		-- The failed start must release item_busy for the next attempt.
		f.onTaskCreated = nil
		local task = startItemLookup(f)
		assert(task.started)
		f:teardown()
	end
end)

test("activate item applies 15s local and 40s remote timeouts with Bot and environment context", function()
	local localF = fixture()
	localF:selectBot(2)
	setBotName(localF, 2, "Beta Bot")
	localF:addSidebarItem(516, "Target")
	local localTask = startItemLookup(localF)
	local localTimer = localF:activeTimers()[1]
	assert(localTimer and localTimer.delay == 15, "local timeout must stay 15s")
	localTimer.stopped = true
	localTimer.callback()
	local localAlert = localF.alerts[#localF.alerts]
	assert(localAlert:find("超时", 1, true), localAlert)
	assert(localAlert:find("Bot Beta Bot", 1, true), localAlert)
	assert(localAlert:find("环境 local", 1, true), localAlert)
	assert(localAlert:find("15 秒", 1, true), localAlert)
	assert(localTask.terminated and localTask.cleared and localTask.clearCount == 1)
	assert(#localF:activeTimers() == 0)
	localF:teardown()

	local remote = fixture()
	remote:selectBot(2)
	setBotName(remote, 2, "Alpha Bot")
	addBotHost(remote, 2, "remote-host-a")
	remote:addSidebarItem(239, "Architecture")
	local remoteTask = startItemLookup(remote)
	assertShellItemTask(remoteTask, MOCK_CLI)
	assert(table.concat(remoteTask.cliArgs, " ")
		== "bot item list --bot Alpha Bot --environment remote-host-a --limit 100 --json",
		"remote lookup must keep explicit --bot and --environment")
	local remoteTimer = remote:activeTimers()[1]
	assert(remoteTimer and remoteTimer.delay == 40, "remote timeout must be 40s")
	remoteTimer.stopped = true
	remoteTimer.callback()
	local remoteAlert = remote.alerts[#remote.alerts]
	assert(remoteAlert:find("超时", 1, true), remoteAlert)
	assert(remoteAlert:find("Bot Alpha Bot", 1, true), remoteAlert)
	assert(remoteAlert:find("环境 remote-host-a", 1, true), remoteAlert)
	assert(remoteAlert:find("40 秒", 1, true), remoteAlert)
	assert(remoteTask.terminated and remoteTask.cleared and remoteTask.clearCount == 1)
	assert(#remote:activeTimers() == 0)
	remote:teardown()
end)

test("activate item error HUD includes Bot, environment, exit code and redacted stderr or JSON detail", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Alpha Bot")
	addBotHost(f, 2, "remote-host-a")
	f:addSidebarItem(239, "Architecture")
	local t1 = startItemLookup(f)
	f:finishTask(t1, 7, "", "fatal: authorization: Bearer secret-token-123 failed")
	local alert = f.alerts[#f.alerts]
	assert(alert:find("读取 Item 列表失败", 1, true), alert)
	assert(alert:find("Bot Alpha Bot", 1, true), alert)
	assert(alert:find("环境 remote-host-a", 1, true), alert)
	assert(alert:find("退出码 7", 1, true), alert)
	assert(alert:find("Authorization: [REDACTED]", 1, true), alert)
	assert(not alert:find("secret-token-123", 1, true), "stderr secret must be redacted: " .. alert)

	local t2 = startItemLookup(f)
	f:finishTask(t2, 1, { ok = false, error = { message = "remote list boom token=abc123" } }, "ignored stderr")
	local alert2 = f.alerts[#f.alerts]
	assert(alert2:find("Bot Alpha Bot", 1, true), alert2)
	assert(alert2:find("环境 remote-host-a", 1, true), alert2)
	assert(alert2:find("退出码 1", 1, true), alert2)
	assert(alert2:find("remote list boom", 1, true), alert2)
	assert(alert2:find("[REDACTED]", 1, true), alert2)
	assert(not alert2:find("abc123", 1, true), "JSON secret must be redacted: " .. alert2)

	local t3 = startItemLookup(f)
	f:finishTask(t3, 0, { ok = false, error = "validation boom" })
	local alert3 = f.alerts[#f.alerts]
	assert(alert3:find("Item 列表校验失败", 1, true), alert3)
	assert(alert3:find("validation boom", 1, true), alert3)
	f:teardown()
end)

test("activate item error redaction covers bearer, ANSI bearer, --token flags and escaped JSON keys", function()
	local quote = string.char(34)
	local cases = {
		{ name = "plain bearer", stderr = "upstream rejected Bearer raw-bearer-secret", leaked = "raw-bearer-secret" },
		{ name = "ANSI bearer", stderr = "upstream \27[31mBearer\27[0m ansi-bearer-secret failed", leaked = "ansi-bearer-secret" },
		{ name = "truecolor ANSI bearer", stderr = "upstream Bearer \27[38:2::255:0:0mtruecolor-bearer-value\27[0m failed", leaked = "truecolor-bearer-value" },
		{ name = "--token value", stderr = "bad flag --token cli-token-secret ignored", leaked = "cli-token-secret" },
		{ name = "--token=value", stderr = "bad flag --token=cli-eq-secret ignored", leaked = "cli-eq-secret" },
		{ name = "--api-key space value", stderr = "bad flag --api-key api-space-value ignored", leaked = "api-space-value" },
		{ name = "--api-key=value", stderr = "bad flag --api-key=api-eq-value ignored", leaked = "api-eq-value" },
		{ name = "quoted token with space", stderr = 'token="a b" failed', leaked = "a b" },
		{ name = "quoted api_key with space", stderr = 'api_key="x y" failed', leaked = "x y" },
		{ name = "escaped JSON token", stderr = 'payload \\"token\\":\\"escaped-token-secret\\"', leaked = "escaped-token-secret" },
		{ name = "escaped JSON api_key", stderr = 'payload \\"api_key\\":\\"escaped-api-secret\\"', leaked = "escaped-api-secret" },
		{ name = "composite authorization", stderr = "Authorization: Token " .. "token" .. "=" .. quote .. "composite-value" .. quote, leaked = "composite-value" },
	}
	for _, case in ipairs(cases) do
		local f = fixture()
		f:selectBot(2)
		setBotName(f, 2, "Beta Bot")
		f:addSidebarItem(516, "Target")
		local task = startItemLookup(f)
		f:finishTask(task, 5, "", case.stderr)
		local alert = f.alerts[#f.alerts]
		assert(alert:find("[REDACTED]", 1, true), case.name .. " did not redact: " .. alert)
		assert(not alert:find(case.leaked, 1, true), case.name .. " leaked value: " .. alert)
		assert(not alert:find("\27", 1, true), case.name .. " leaked ANSI sequence: " .. alert)
		f:teardown()
	end
end)

test("activate item long stderr stays fast and error detail is capped at 160 chars", function()
	for _, size in ipairs({ 4096, 8192, 16384 }) do
		local f = fixture()
		f:selectBot(2)
		setBotName(f, 2, "Beta Bot")
		f:addSidebarItem(516, "Target")
		local task = startItemLookup(f)
		local started = os.clock()
		f:finishTask(task, 6, "", string.rep("a", size))
		local elapsed = os.clock() - started
		local alert = f.alerts[#f.alerts]
		assert(alert:find("退出码 6", 1, true), alert)
		local detail = alert:match("退出码 6）：(.*)$")
		assert(detail, "missing error detail in " .. alert)
		local length = utf8.len(detail)
		assert(length and length <= 160, "detail must be <=160 chars, got " .. tostring(length))
		assert(detail:sub(-3) == "...", "truncated detail must end with ellipsis")
		assert(elapsed < 0.25, string.format("%d-byte stderr took too long: %.3fs", size, elapsed))
		f:teardown()
	end
end)

test("item command reads large UTF-8 stdout completely and enforces response size cap", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	local _, target = f:addSidebarItem(516, "Target")
	local filler = string.rep("中文字段内容", 7000)
	local payload = '{"ok":true,"result":{"items":[{"number":516,"chat":{"kind":"home"},"title":"' .. filler .. '"}]}}'
	assert(#payload >= 118525, "payload should exceed the 64KB pipe buffer: " .. #payload)
	f.jsonMap[payload] = { ok = true, result = { items = { { number = 516, chat = { kind = "home" } } } } }
	local task = startItemLookup(f)
	assertShellItemTask(task, MOCK_CLI)
	local stdoutPath, stderrPath = task.stdoutPath, task.stderrPath
	local started = os.clock()
	f:finishTask(task, 0, payload)
	local elapsed = os.clock() - started
	assert(f.lastJsonRaw == payload, "large UTF-8 stdout must reach JSON decode intact")
	assert(#f.lastJsonRaw == #payload and #f.lastJsonRaw >= 118525)
	assert(f.presses[#f.presses] == target, "large response must still open the target item")
	assert(#f:activeTimers() == 1 and f:activeTimers()[1].delay == 0.15 and #f.alerts == 0)
	assertTempOutputsRemoved(task, "large response")
	assert(not tempPathExists(stdoutPath) and not tempPathExists(stderrPath))
	assert(elapsed < 0.5, string.format("large response handling took too long: %.3fs", elapsed))
	f:teardown()

	-- Oversized output fails closed with response_too_large and cleans both files.
	local g = fixture()
	g:selectBot(2)
	setBotName(g, 2, "Bot A")
	local _, targetG = g:addSidebarItem(516, "Target")
	local huge = string.rep("x", 8 * 1024 * 1024 + 1)
	local taskG = startItemLookup(g)
	local stdoutPathG, stderrPathG = taskG.stdoutPath, taskG.stderrPath
	g:finishTask(taskG, 0, huge, "stderr body")
	local alertG = g.alerts[#g.alerts]
	assert(alertG:find("response_too_large", 1, true), alertG)
	assert(#g.presses == 0 and #g:activeTimers() == 0)
	assertTempOutputsRemoved(taskG, "oversized response")
	assert(not tempPathExists(stdoutPathG) and not tempPathExists(stderrPathG))
	assert(targetG ~= nil)
	g:teardown()
end)

test("item command cleans temp output files across failure timeout cancel and start errors", function()
	-- Non-zero exit.
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	f:addSidebarItem(516, "Target")
	local task = startItemLookup(f)
	assertShellItemTask(task, MOCK_CLI)
	f:finishTask(task, 4, "", "failure details")
	assert(f.alerts[#f.alerts]:find("退出码 4", 1, true))
	assertTempOutputsRemoved(task, "nonzero exit")
	f:teardown()

	-- Timeout terminates the task and cleans files.
	local timeoutF = fixture()
	timeoutF:selectBot(2)
	setBotName(timeoutF, 2, "Bot A")
	timeoutF:addSidebarItem(516, "Target")
	local timeoutTask = startItemLookup(timeoutF)
	local timer = timeoutF:activeTimers()[1]
	assert(timer and timer.delay == 15)
	timer.stopped = true
	timer.callback()
	assert(timeoutTask.terminated and timeoutTask.cleared)
	assertTempOutputsRemoved(timeoutTask, "timeout")
	assert(timeoutF.alerts[#timeoutF.alerts]:find("超时", 1, true))
	timeoutF:teardown()

	-- Guard loss cancels pending command and cleans files.
	local cancelF = fixture()
	cancelF:selectBot(2)
	setBotName(cancelF, 2, "Bot A")
	cancelF:addSidebarItem(516, "Target")
	local cancelTask = startItemLookup(cancelF)
	cancelF:setGuard(false)
	assert(cancelTask.terminated and cancelTask.cleared)
	assertTempOutputsRemoved(cancelTask, "guard cancel")
	cancelF:teardown()

	-- Module stop cancels pending command and cleans files.
	local stopF = fixture()
	stopF:selectBot(2)
	setBotName(stopF, 2, "Bot A")
	stopF:addSidebarItem(516, "Target")
	local stopTask = startItemLookup(stopF)
	stopF.module.stop()
	stopF.moduleInitialized = false
	assert(stopTask.terminated and stopTask.cleared)
	assertTempOutputsRemoved(stopTask, "module stop")
	stopF:teardown()

	-- Environment isolation failure before start cleans files.
	local envF = fixture()
	envF:selectBot(2)
	setBotName(envF, 2, "Bot A")
	envF:addSidebarItem(516, "Target")
	envF.onTaskCreated = function(handle)
		handle.environment = function() error("environment unavailable") end
	end
	assert(envF.module.perform("activate_item"))
	local envTask = envF:lastTask()
	assert(not envTask.started)
	assertTempOutputsRemoved(envTask, "env failure")
	envF:teardown()

	-- hs.task.new throwing or returning nil cleans both created paths.
	for _, field in ipairs({ "taskNewThrows", "taskNewReturnsNil" }) do
		local newF = fixture()
		newF:selectBot(2)
		setBotName(newF, 2, "Bot A")
		newF:addSidebarItem(516, "Target")
		newF[field] = true
		local created, removed = withTempOutputSpy(function()
			local ok, reason = newF.module.perform("activate_item")
			assert(ok == true, tostring(reason))
		end)
		assert(#created == 2, "two temp outputs must be created before task start")
		assert(removed[created[1]] and removed[created[2]],
			"task.new failure must remove both temp outputs")
		assert(not tempPathExists(created[1]) and not tempPathExists(created[2]))
		assert(newF.alerts[#newF.alerts]:find("无法启动 orca 命令", 1, true))
		newF:teardown()
	end

	-- task.start throwing cleans files before releaseFailedTask clears the
	-- task metatable, and releases busy state without raising.
	local throwF = fixture()
	throwF:selectBot(2)
	setBotName(throwF, 2, "Bot A")
	throwF:addSidebarItem(516, "Target")
	throwF.onTaskCreated = function(handle)
		handle.start = function() error("start exploded") end
		local originalSetCallback = handle.setCallback
		handle.setCallback = function(self, fn)
			local result = originalSetCallback(self, fn)
			if fn == nil then
				self.isRunning = nil
				setmetatable(self, {
					__index = function(_, key)
						if key == "isRunning" then error("released task metatable accessed") end
					end,
				})
			end
			return result
		end
	end
	local okStart, startReason = pcall(throwF.module.perform, "activate_item")
	assert(okStart and startReason == true, "start failure must not throw: " .. tostring(startReason))
	local throwTask = throwF:lastTask()
	assert(not throwTask.running)
	assertTempOutputsRemoved(throwTask, "task start throw")
	assert(throwF.alerts[#throwF.alerts]:find("无法启动 orca 命令", 1, true),
		tostring(throwF.alerts[#throwF.alerts]))
	throwF.onTaskCreated = nil
	local retryTask = startItemLookup(throwF)
	assert(retryTask.started)
	throwF:teardown()
end)

test("item command accepts exactly 8 MiB stdout and rejects oversized stderr", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	local _, target = f:addSidebarItem(516, "Target")
	local exact = string.rep("x", 8 * 1024 * 1024)
	f.jsonMap[exact] = { ok = true, result = { items = { { number = 516, chat = { kind = "home" } } } } }
	local task = startItemLookup(f)
	assertShellItemTask(task, MOCK_CLI)
	f:finishTask(task, 0, exact)
	assert(f.lastJsonRaw == exact, "exactly 8 MiB stdout must be accepted intact")
	assert(#f.lastJsonRaw == 8 * 1024 * 1024)
	assert(f.presses[#f.presses] == target)
	assert(#f:activeTimers() == 1 and f:activeTimers()[1].delay == 0.15 and #f.alerts == 0)
	assertTempOutputsRemoved(task, "exact 8 MiB response")
	f:teardown()

	local g = fixture()
	g:selectBot(2)
	setBotName(g, 2, "Bot A")
	local _, targetG = g:addSidebarItem(516, "Target")
	local hugeStderr = string.rep("e", 8 * 1024 * 1024 + 1)
	local taskG = startItemLookup(g)
	g:finishTask(taskG, 0, "{}", hugeStderr)
	local alert = g.alerts[#g.alerts]
	assert(alert:find("response_too_large", 1, true), alert)
	assert(#g.presses == 0 and #g:activeTimers() == 0)
	assertTempOutputsRemoved(taskG, "oversized stderr")
	assert(targetG ~= nil)
	g:teardown()
end)

test("item command removes temp files only after terminated tasks exit", function()
	for _, mode in ipairs({ "cancel", "stop" }) do
		local f = fixture()
		f:selectBot(2)
		setBotName(f, 2, "Bot A")
		f:addSidebarItem(516, "Target")
		local task = startItemLookup(f)
		f.deferTerminate = true
		local events = {}
		local realRemove = os.remove
		os.remove = function(path)
			events[#events + 1] = {
				path = path, running = task.running,
				terminated = task.terminated,
				terminateCount = task.terminateCount or 0,
			}
			return realRemove(path)
		end
		local ok, err = pcall(function()
			if mode == "cancel" then
				f:setGuard(false)
			else
				f.module.stop()
				f.moduleInitialized = false
			end
			assert(task.terminated and (task.terminateCount or 0) >= 1,
				mode .. " must call terminate before deleting")
			assert(task.running, mode .. " simulated process should still be running")
			assert(#events == 0, mode .. " must not delete temp files while process is alive")
			assert(tempPathExists(task.stdoutPath) and tempPathExists(task.stderrPath),
				mode .. " temp outputs should exist until process exit")
			local cleanupTimer = f:activeTimers()[1]
			assert(cleanupTimer and cleanupTimer.delay <= 0.02,
				mode .. " should schedule a cleanup poll timer")
			cleanupTimer.stopped = true
			cleanupTimer.callback()
			assert(#events == 0, mode .. " must keep waiting while process is alive")
			local nextTimer = f:activeTimers()[1]
			assert(nextTimer, mode .. " must reschedule cleanup polling")
			task:finishTermination()
			nextTimer.stopped = true
			nextTimer.callback()
			assert(#events == 2, mode .. " must remove both temp files after process exit")
			for _, event in ipairs(events) do
				assert(event.terminated and event.terminateCount >= 1 and not event.running,
					mode .. " deleted temp file before process exit")
			end
			assertTempOutputsRemoved(task, mode)
			assert(#f:activeTimers() == 0, mode .. " cleanup poll must stop after removal")
		end)
		os.remove = realRemove
		if not ok then error(err, 0) end
		f:teardown()
	end
end)

test("item command cleanup timers stay strongly referenced across garbage collection", function()
	for _, mode in ipairs({ "cancel", "stop" }) do
		local f = fixture()
		f:selectBot(2)
		setBotName(f, 2, "Bot A")
		f:addSidebarItem(516, "Target")
		local task = startItemLookup(f)
		f.deferTerminate = true
		if mode == "cancel" then
			f:setGuard(false)
		else
			f.module.stop()
			f.moduleInitialized = false
		end
		assert(task.terminated and task.running, mode .. " task should be terminating")
		assert(tempPathExists(task.stdoutPath) and tempPathExists(task.stderrPath))
		local cleanupTimer = f:activeTimers()[1]
		assert(cleanupTimer and cleanupTimer.delay <= 0.02, mode .. " cleanup poll must be scheduled")
		-- Drop fixture-list references so only the module can keep the timer alive.
		for index = #f.timers, 1, -1 do
			if f.timers[index] == cleanupTimer then table.remove(f.timers, index) end
		end
		local weak = setmetatable({ timer = cleanupTimer }, { __mode = "v" })
		cleanupTimer = nil
		collectgarbage("collect")
		collectgarbage("collect")
		local alive = weak.timer
		assert(alive, mode .. " cleanup timer must survive forced GC")
		task:finishTermination()
		alive.callback()
		assertTempOutputsRemoved(task, mode .. " cleanup after GC")
		assert(#f:activeTimers() == 0)
		f:teardown()
	end
end)

test("shutdown finalizer cleans pending terminated task outputs without timer callback", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	f:addSidebarItem(516, "Target")
	local task = startItemLookup(f)
	f.deferTerminate = true
	f.timerCreateErrorDelay = 0.02
	task.waitUntilExit = function() error("shutdown must not call blocking waitUntilExit") end
	f.hs.shutdownCallback()
	assert(task.terminated and (task.terminateCount or 0) >= 1)
	assert((task.waitUntilExitCount or 0) == 0, "shutdown sweep must stay non-blocking")
	assert(task.running and tempPathExists(task.stdoutPath) and tempPathExists(task.stderrPath))
	assert(#f:activeTimers() == 0, "cleanup callback must survive missing timer")
	task:finishTermination()
	task.callback(143, "", "")
	assertTempOutputsRemoved(task, "shutdown finalizer")
	assert(#f:activeTimers() == 0)
	assert(f.baseShutdowns == 1, "previous shutdown callback must still run")
	f.moduleInitialized = false
	f:teardown()
end)

test("item command does not treat throwing or nil isRunning as process exit", function()
	for _, mode in ipairs({ "throw", "nil" }) do
		local f = fixture()
		f:selectBot(2)
		setBotName(f, 2, "Bot A")
		f:addSidebarItem(516, "Target")
		local task = startItemLookup(f)
		f.deferTerminate = true
		if mode == "throw" then
			task.isRunning = function() error("isRunning boom") end
		else
			task.isRunning = function() return nil end
		end
		f:setGuard(false)
		assert(task.terminated)
		assert(tempPathExists(task.stdoutPath) and tempPathExists(task.stderrPath),
			mode .. " unknown running state must not delete temp files")
		local cleanupTimer = f:activeTimers()[1]
		assert(cleanupTimer, mode .. " unknown state must keep polling")
		cleanupTimer.stopped = true
		cleanupTimer.callback()
		assert(tempPathExists(task.stdoutPath) and tempPathExists(task.stderrPath),
			mode .. " polling with unknown state must not delete temp files")
		local nextTimer = f:activeTimers()[1]
		assert(nextTimer, mode .. " unknown state must reschedule polling")
		task.running = false
		task.isRunning = function() return false end
		nextTimer.stopped = true
		nextTimer.callback()
		assertTempOutputsRemoved(task, mode .. " once exit is confirmed")
		assert(#f:activeTimers() == 0)
		f:teardown()
	end
end)

test("item command retries retained temp paths when os.remove fails", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	f:addSidebarItem(516, "Target")
	local task = startItemLookup(f)
	local stdoutPath = task.stdoutPath
	local failedOnce = false
	local realRemove = os.remove
	os.remove = function(path)
		if path == stdoutPath and not failedOnce then
			failedOnce = true
			return nil, "simulated remove failure"
		end
		return realRemove(path)
	end
	local ok, err = pcall(function()
		f:finishTask(task, 4, "", "failure")
		assert(failedOnce, "simulated removal failure should be triggered")
		assert(tempPathExists(stdoutPath), "failed removal must leave the tracked path on disk")
		assert(not tempPathExists(task.stderrPath), "other temp path should still be removed")
		assert(f.alerts[#f.alerts]:find("退出码 4", 1, true))
		-- The next command retries retained cleanup paths before creating new ones.
		local nextTask = startItemLookup(f)
		assert(not tempPathExists(stdoutPath), "retained temp path must be retried later")
		f:finishTask(nextTask, 4, "", "second failure")
		assertTempOutputsRemoved(nextTask, "next command")
	end)
	os.remove = realRemove
	if not ok then error(err, 0) end
	f:teardown()
end)

test("item command retains temp paths when remove and inspect both fail", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	f:addSidebarItem(516, "Target")
	local task = startItemLookup(f)
	local stdoutPath = task.stdoutPath
	local realOpen, realRemove = io.open, os.remove
	local openCalls = 0
	io.open = function(path, mode)
		if path == stdoutPath and mode == "rb" then
			openCalls = openCalls + 1
			if openCalls >= 2 then error("simulated io.open failure") end
		end
		return realOpen(path, mode)
	end
	os.remove = function(path)
		if path == stdoutPath then return nil, "simulated remove failure" end
		return realRemove(path)
	end
	local ok, err = pcall(function()
		f:finishTask(task, 4, "", "failure")
	end)
	io.open, os.remove = realOpen, realRemove
	if not ok then error(err, 0) end
	assert(openCalls >= 2, "inspection failure must be exercised")
	assert(tempPathExists(stdoutPath), "path with unverifiable state must stay tracked on disk")
	assert(not tempPathExists(task.stderrPath), "other temp path should still be removed")
	local nextTask = startItemLookup(f)
	assert(not tempPathExists(stdoutPath), "tracked path must be retried later")
	f:finishTask(nextTask, 4, "", "done")
	f:teardown()
end)

test("item command handles temp path creation and file read errors without deleting error text", function()
	-- Second tmpname failure must not pass the error string to os.remove.
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	f:addSidebarItem(516, "Target")
	local realTmpname, realRemove = os.tmpname, os.remove
	local created, removed = {}, {}
	local calls = 0
	os.tmpname = function()
		calls = calls + 1
		if calls == 1 then
			local path = realTmpname()
			created[#created + 1] = path
			return path
		end
		error("second tmpname failed")
	end
	os.remove = function(path)
		removed[#removed + 1] = path
		return realRemove(path)
	end
	local ok, err = pcall(function()
		local started, reason = f.module.perform("activate_item")
		assert(started == true, tostring(reason))
		assert(#f.tasks == 0)
		assert(f.alerts[#f.alerts]:find("无法创建 orca 临时输出文件", 1, true), f.alerts[#f.alerts])
	end)
	os.tmpname, os.remove = realTmpname, realRemove
	if not ok then error(err, 0) end
	assert(#created == 1 and #removed == 1 and removed[1] == created[1],
		"only the real first temp path may be removed")
	assert(not removed[1]:find("second tmpname failed", 1, true))
	assert(not tempPathExists(created[1]))
	f:teardown()

	-- file:read returning nil plus an error must fail instead of becoming empty output.
	local g = fixture()
	g:selectBot(2)
	setBotName(g, 2, "Bot A")
	g:addSidebarItem(516, "Target")
	local task = startItemLookup(g)
	local stdoutPath = task.stdoutPath
	local realOpen = io.open
	local fakeUsed = false
	local okRead, readErr = pcall(function()
		g.afterTaskOutputWritten = function()
			io.open = function(path, mode)
				if path == stdoutPath and mode == "rb" and not fakeUsed then
					fakeUsed = true
					return {
						read = function() return nil, "simulated read error" end,
						close = function() return true end,
					}
				end
				return realOpen(path, mode)
			end
		end
		g:finishTask(task, 0, "ignored")
	end)
	io.open = realOpen
	g.afterTaskOutputWritten = nil
	if not okRead then error(readErr, 0) end
	assert(fakeUsed, "simulated file read error must be hit")
	assert(g.alerts[#g.alerts]:find("无法读取 orca 命令输出", 1, true), g.alerts[#g.alerts])
	assert(#g.presses == 0 and #g:activeTimers() == 0)
	assertTempOutputsRemoved(task, "read error")
	g:teardown()
end)

test("activate item redacts unclosed quoted token when the closing quote is outside the scan window", function()
	local quote = string.char(34)
	local key = "tok" .. "en"
	local marker = "unclosed-prefix-value"
	local payloadPrefix = key .. "=" .. quote .. marker
	local fillerLength = 2049 - #payloadPrefix - 1
	local payload = payloadPrefix .. string.rep("x", fillerLength) .. quote
	assert(#payload == 2049, "closing quote must fall just outside the 2048-char scan window")
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	f:addSidebarItem(516, "Target")
	local task = startItemLookup(f)
	f:finishTask(task, 5, "", payload)
	local alert = f.alerts[#f.alerts]
	assert(alert:find("[REDACTED]", 1, true), alert)
	assert(not alert:find(marker, 1, true), "unclosed token prefix must not leak: " .. alert)
	assert(not alert:find("xxxx", 1, true), "unclosed token body must not leak: " .. alert)
	f:teardown()
end)

test("selectItemTarget and orderItemTargets follow Home panel grouping", function()
	local f = fixture({ noInit = true })
	local number, err, fromHome = f.module.selectItemTarget({
		{ number = 10, status = "working", chat = { kind = "automation" } },
		{ number = 11, status = "needs_you", chat = { kind = "home" } },
	})
	assert(number == 11 and err == nil and fromHome == true)
	local items = {
		{ number = 12, status = "in_progress", chat = { kind = "home" }, lastActivityAt = 900 },
		{ number = 13, status = "needs_you", chat = { kind = "automation" }, lastActivityAt = 500 },
		{ number = 14, status = "needs_you", chat = { kind = "home" }, lastActivityAt = 100, snoozedUntil = 2000 },
	}
	number, err, fromHome = f.module.selectItemTarget(items, 1000)
	assert(number == 13 and err == nil and fromHome == false)
	number, err, fromHome = f.module.selectItemTarget(items, 2000)
	assert(number == 14 and err == nil and fromHome == true)
	local ordered = assert(f.module.orderItemTargets({
		{ number = 20, status = "in_progress", lastActivityAt = 500 },
		{ number = 21, status = "needs_you", lastActivityAt = 100 },
		{ number = 22, status = "needs_you", lastActivityAt = 300 },
		{ number = 23, status = "waiting", lastActivityAt = 999 },
	}))
	assert(ordered[1].number == 22 and ordered[2].number == 21 and ordered[3].number == 20 and ordered[4].number == 23)
	-- Snoozed items move to the snoozed group only while snoozedUntil is in the future;
	-- expired snoozes fall back to their status group. CLI JSON lacks seen/unread
	-- and stale fields, so those two Home-panel tie-breaks are intentionally absent.
	local snoozed = assert(f.module.orderItemTargets({
		{ number = 30, status = "needs_you", snoozedUntil = 500, lastActivityAt = 100 },
		{ number = 31, status = "needs_you", snoozedUntil = 5000, lastActivityAt = 200 },
		{ number = 32, status = "needs_you", lastActivityAt = 300 },
		{ number = 33, status = "working", snoozedUntil = 3000, lastActivityAt = 900 },
		{ number = 34, status = "planned", snoozedUntil = 3000, lastActivityAt = 100 },
		{ number = 35, status = "waiting", snoozedUntil = 2000, lastActivityAt = 800 },
	}, 1000))
	-- Expired snooze raises effective activity (30: max(100,500)=500 > 32:300);
	-- future-snoozed group sorts by snoozedUntil asc, then number desc.
	assert(snoozed[1].number == 30 and snoozed[2].number == 32
		and snoozed[3].number == 35 and snoozed[4].number == 34 and snoozed[5].number == 33)
	assert(f.module.selectItemTarget({}) == nil and select(2, f.module.selectItemTarget({})) == "no_open_items")
	assert(f.module.selectItemTarget({ { number = 0 } }) == nil)
	assert(f.module.selectItemTarget({ { number = 1.5 } }) == nil)
	assert(f.module.selectItemTarget("bad") == nil)
	f:teardown()
end)

test("guard deactivation and cleanup cancel pending item lookups and retry timers", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	f:addSidebarItem(516, "Target")
	local task = startItemLookup(f)
	f:setGuard(false)
	assert(task.terminated and task.cleared and task.clearCount == 1)
	assert(f.alerts[#f.alerts]:find("打开 Orca Item 失败", 1, true))
	assert(f.alerts[#f.alerts]:find("已取消", 1, true))
	f:setGuard(true)
	-- A retry timer is cancelled by shutdown as well.
	local task2 = startItemLookup(f)
	finishItemLookup(f, task2, { { number = 999, chat = { kind = "home" } } })
	local retryTimer = f:activeTimers()[1]
	assert(retryTimer and retryTimer.delay == 0.15)
	f.hs.shutdownCallback()
	assert(retryTimer.stopped, "shutdown must stop a pending item retry timer")
	assert(#f:activeTimers() == 0)
	f.moduleInitialized = false
	package.loaded["orca_bots"] = nil
end)

test("Cmd+Ctrl+h is a no-op when already on the Bot Home item list", function()
	local f = fixture()
	assert(f.module.perform("open_bot_home"))
	assert(#f.presses == 0 and #f:activeTimers() == 0 and #f.alerts == 0)
	local binding = f:hotkey({ "cmd", "ctrl" }, "h")
	binding.callback()
	assert(#f.presses == 0 and #f:activeTimers() == 0 and #f.alerts == 0)
	f:teardown()
end)

test("Cmd+Ctrl+h expands a collapsed right sidebar with Need you labels and dedupes the toggle", function()
	for index, case in ipairs({
		{ label = "Show panel · 1 need you", keepClass = true },
		{ label = "Show panel · 2 needs you", keepClass = false },
	}) do
		local f = fixture()
		removeRightSidebarTabs(f)
		f.sidebarToggle.attrs.AXTitle = nil
		f.sidebarToggle.attrs.AXDescription = case.label
		if not case.keepClass then
			f.sidebarToggle.attrs.AXDOMClassList = { "mr-1" }
		end
		local before = #f.presses
		local started, startReason = f.module.perform("open_bot_home")
		assert(started, "sidebar case " .. index .. " should start: " .. tostring(startReason))
		assert(#f.presses == before + 1 and f.presses[#f.presses] == f.sidebarToggle)
		pulseUiRetry(f)
		assert(f.presses[#f.presses] == f.sidebarToggle)
		assert(#f:activeTimers() == 0 and #f.alerts == 0, "expanded sidebar should reach Home")
		f:teardown()
	end
	-- A missing Home tab after the single toggle attempt fails cleanly instead of looping.
	local f = fixture()
	removeRightSidebarTabs(f)
	f.sidebarToggle.onPress = function() end
	assert(f.module.perform("open_bot_home"))
	assert(f.presses[#f.presses] == f.sidebarToggle)
	for _ = 1, 8 do
		local timer = f:activeTimers()[1]
		if not timer then break end
		pulseUiRetry(f)
	end
	assert(#f.presses == 1, "toggle must not be pressed again during retries")
	assert(f.alerts[#f.alerts]:find("未找到右侧栏 Home 标签", 1, true), f.alerts[#f.alerts])
	assert(#f:activeTimers() == 0)
	f:teardown()
end)

test("Cmd+Ctrl+h returns from a subtab and Item detail while distinguishing badge Home 1 from content back", function()
	local f = fixture()
	f.tabs.home.attrs.AXTitle = "Home 1"
	-- Connectors is active, Home is not.
	for i = #f.tabs.home.attrs.AXDOMClassList, 1, -1 do
		if f.tabs.home.attrs.AXDOMClassList[i] == "bg-pill-active-bg" then
			table.remove(f.tabs.home.attrs.AXDOMClassList, i)
		end
	end
	table.insert(f.tabs.connectors.attrs.AXDOMClassList, "bg-pill-active-bg")
	local back = f:showItemDetail(537, "Sample item", { backTitle = "← Home" })
	back.onPress = function() f:showItemList() end
	assert(f.module.perform("open_bot_home"))
	assert(#f.presses == 1 and f.presses[1] == f.tabs.home,
		"must press the top Home 1 tab, not the content back button")
	assert(f.presses[1].attrs.AXDOMClassList[1] == "right-sidebar-header-no-drag")
	pulseUiRetry(f)
	assert(#f.presses == 2 and f.presses[2] == back,
		"after Home is active, the content ← Home button must be pressed")
	pulseUiRetry(f)
	assert(#f.presses == 2 and #f:activeTimers() == 0 and #f.alerts == 0)
	assert(f.pane.attrs.AXDOMClassList[1] == "@container")
	f:teardown()
end)

test("Cmd+Ctrl+h exits Bot settings via Back to Home and Cmd+Ctrl+, is a no-op when already in settings", function()
	local f = fixture()
	local back = f:showBotSettings()
	back.onPress = function() f:showItemList() end
	assert(f.module.perform("open_bot_home"))
	assert(#f.presses == 1 and f.presses[1] == back)
	assert(f.presses[1] ~= f.tabs.home, "Back to Home is not the top Home tab")
	pulseUiRetry(f)
	assert(#f.presses == 1 and #f:activeTimers() == 0 and #f.alerts == 0)
	-- Already on the settings page: Cmd+Ctrl+, does nothing even through its hotkey.
	local settings = fixture()
	settings:showBotSettings()
	local binding = settings:hotkey({ "cmd", "ctrl" }, ",")
	binding.callback()
	assert(#settings.presses == 0 and #settings:activeTimers() == 0 and #settings.alerts == 0)
	f:teardown()
	settings:teardown()
end)

test("Cmd+Ctrl+, leaves Item detail for Home before pressing the Bot settings gear", function()
	local f = fixture()
	local back = f:showItemDetail(516, "Target")
	assert(f.settingsButton == nil, "gear must be absent from Item detail AX tree")
	back.onPress = function() f:showItemList() end
	assert(f.module.perform("open_bot_settings"))
	assert(#f.presses == 1 and f.presses[1] == back)
	assert(#f.presses == 1, "must not try to press gear while in Item detail")
	pulseUiRetry(f)
	assert(#f.presses == 2 and f.presses[2] == f.settingsButton)
	assert(f.settingsButton.attrs.AXTitle == "Bot settings…")
	assert(#f:activeTimers() == 0 and #f.alerts == 0)
	-- Also recognize a localized gear description and route through AXPress.
	local localized = fixture()
	local gear = localized.settingsButton
	gear.attrs.AXTitle = nil
	gear.attrs.AXDescription = "Bot 设置"
	local binding = localized:hotkey({ "cmd", "ctrl" }, ",")
	binding.callback()
	assert(#localized.presses == 1 and localized.presses[1] == gear)
	assert(#localized:activeTimers() == 0 and #localized.alerts == 0)
	f:teardown()
	localized:teardown()
end)

test("Bot Home and settings UI jobs dedupe, supersede, release busy after exceptions, and cancel on guard loss", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	setTabActive(f, "connectors")
	assert(f.module.perform("open_bot_home"))
	assert(#f.presses == 1 and f.presses[1] == f.tabs.home)
	assert(#f:activeTimers() == 1)
	local okBusy, reasonBusy = f.module.perform("open_bot_home")
	assert(okBusy == false and reasonBusy == "ui_busy")
	-- A different navigation action supersedes the pending one and invalidates its retry.
	local oldTimer = f:activeTimers()[1]
	assert(f.module.perform("open_bot_settings"))
	assert(oldTimer.stopped, "new action must cancel the old UI retry timer")
	assert(#f:activeTimers() == 0)
	assert(f.presses[#f.presses] == f.settingsButton)
	local pressesAfterSettings = #f.presses
	oldTimer.callback()
	assert(#f.presses == pressesAfterSettings, "stale retry callback from the superseded action must not run")
	-- Exception inside a retry callback must release the busy marker and timer.
	setTabActive(f, "connectors")
	assert(f.module.perform("open_bot_home"))
	assert(f.presses[#f.presses] == f.tabs.home)
	assert(#f:activeTimers() == 1)
	local helpers = f.realBots.helpers
	local originalClassListHas = helpers.classListHas
	helpers.classListHas = function() error("classList boom") end
	pulseUiRetry(f)
	assert(#f:activeTimers() == 0)
	assert(f.alerts[#f.alerts]:find("AX 查询失败", 1, true), f.alerts[#f.alerts])
	helpers.classListHas = originalClassListHas
	-- Restore Home active so the next call completes immediately.
	setTabActive(f, "home")
	local pressesBefore = #f.presses
	assert(f.module.perform("open_bot_home"))
	assert(#f.presses == pressesBefore and #f:activeTimers() == 0)
	-- Exception during the initial attempt also releases busy.
	helpers.classListHas = function() error("initial classList boom") end
	local okThrow, reasonThrow = f.module.perform("open_bot_home")
	assert(okThrow == false and reasonThrow:find("AX 查询失败", 1, true), tostring(reasonThrow))
	helpers.classListHas = originalClassListHas
	assert(f.module.perform("open_bot_home"))
	-- Throw on the second windowElement call (inside attemptUiJob after pendingUiJob exists).
	local originalWindowElement = f.hs.axuielement.windowElement
	local windowCalls = 0
	f.hs.axuielement.windowElement = function(window)
		windowCalls = windowCalls + 1
		if windowCalls == 2 then error("attempt window boom") end
		return originalWindowElement(window)
	end
	local okAttempt, reasonAttempt = f.module.perform("open_bot_home")
	assert(okAttempt == false and reasonAttempt:find("AX 查询失败", 1, true), tostring(reasonAttempt))
	assert(windowCalls == 2, "fault must hit the attempt window lookup")
	f.hs.axuielement.windowElement = originalWindowElement
	local pressesAfterAttempt = #f.presses
	assert(f.module.perform("open_bot_home"))
	assert(#f.presses == pressesAfterAttempt and #f:activeTimers() == 0)
	-- A pending navigation is cancelled when the shared Orca guard deactivates.
	setTabActive(f, "connectors")
	assert(f.module.perform("open_bot_home"))
	local pendingTimer = f:activeTimers()[1]
	assert(pendingTimer)
	f:setGuard(false)
	assert(pendingTimer.stopped and #f:activeTimers() == 0)
	f:setGuard(true)
	f:teardown()
end)

test("Bot Home/settings ignore decoy left chat titles and fail closed on ambiguous controls", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	f:addBotChat(2, { title = "Review bot settings shortcuts" })
	f:addBotChat(2, { title = "Back to Home" })
	f:addBotChat(2, { title = "Show panel when I need your help" })
	assert(f.module.perform("open_bot_settings"))
	assert(#f.presses == 1 and f.presses[1] == f.settingsButton)
	local back = f:showItemDetail(10, "Item")
	back.onPress = function() f:showItemList() end
	assert(f.module.perform("open_bot_home"))
	assert(f.presses[#f.presses] == back and #f.presses == 2)
	pulseUiRetry(f)
	assert(#f:activeTimers() == 0 and #f.alerts == 0)
	removeRightSidebarTabs(f)
	assert(f.module.perform("open_bot_home"))
	assert(f.presses[#f.presses] == f.sidebarToggle)
	for _, pressed in ipairs(f.presses) do
		local title = pressed.attrs.AXTitle
		assert(title ~= "Review bot settings shortcuts" and title ~= "Back to Home"
			and title ~= "Show panel when I need your help", "decoy chat was pressed")
	end
	f:teardown()
	-- Multiple exact gear buttons must fail closed without pressing either.
	local ambiguousGear = fixture()
	ambiguousGear:selectBot(2)
	setBotName(ambiguousGear, 2, "Bot A")
	ambiguousGear:addBotSettingsButton()
	local okGear, reasonGear = ambiguousGear.module.perform("open_bot_settings")
	assert(okGear == false and reasonGear == "ambiguous_settings_button", tostring(reasonGear))
	assert(#ambiguousGear.presses == 0 and #ambiguousGear:activeTimers() == 0)
	assert(ambiguousGear.alerts[#ambiguousGear.alerts]:find("检测到多个 Bot 设置按钮", 1, true))
	-- Multiple exact Back to Home buttons must fail closed as well.
	ambiguousGear:showBotSettings()
	ambiguousGear.addChild(ambiguousGear.pane, ambiguousGear.node("AXButton", { AXTitle = "Back to Home" }))
	local okBack, reasonBack = ambiguousGear.module.perform("open_bot_home")
	assert(okBack == false and reasonBack == "ambiguous_back_home", tostring(reasonBack))
	assert(ambiguousGear.alerts[#ambiguousGear.alerts]:find("检测到多个返回主页入口", 1, true))
	-- Multiple exact sidebar toggles must fail closed too.
	local ambiguousToggle = fixture()
	ambiguousToggle:selectBot(2)
	setBotName(ambiguousToggle, 2, "Bot A")
	removeRightSidebarTabs(ambiguousToggle)
	ambiguousToggle.addChild(ambiguousToggle.window.ax, ambiguousToggle.node("AXButton", {
		AXTitle = "Toggle right sidebar",
		AXDOMClassList = { "sidebar-toggle" },
	}))
	local okToggle, reasonToggle = ambiguousToggle.module.perform("open_bot_home")
	assert(okToggle == false and reasonToggle == "ambiguous_toggle", tostring(reasonToggle))
	assert(#ambiguousToggle.presses == 0)
	assert(ambiguousToggle.alerts[#ambiguousToggle.alerts]:find("检测到多个右侧栏切换按钮", 1, true))
	ambiguousGear:teardown()
	ambiguousToggle:teardown()
end)

test("Bot Home/settings and item lookup supersede each other's stale async navigation", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	local _, itemButton = f:addSidebarItem(516, "Target")
	local task = startItemLookup(f)
	local oldCallback = task.callback
	assert(f.module.perform("open_bot_home"))
	assert(task.terminated and task.cleared, "pending item lookup must be cancelled by h")
	oldCallback(0, f:json({ ok = true, result = { items = { { number = 516, chat = { kind = "home" } } } } }), "")
	assert(#f.presses == 0, "stale o completion must not press Item after h")
	assert(#f:activeTimers() == 0)
	local g = fixture()
	g:selectBot(2)
	setBotName(g, 2, "Bot A")
	setTabActive(g, "connectors")
	local _, itemButton2 = g:addSidebarItem(517, "Target")
	assert(g.module.perform("open_bot_home"))
	local uiTimer = g:activeTimers()[1]
	assert(uiTimer)
	local uiCallback = uiTimer.callback
	local tasksBefore = #g.tasks
	assert(g.module.perform("activate_item"))
	assert(uiTimer.stopped, "o must cancel pending UI navigation")
	assert(#g.tasks == tasksBefore + 1)
	local pressesBefore = #g.presses
	uiCallback()
	assert(#g.presses == pressesBefore, "cancelled UI retry must not press Home tab")
	local itemTask = g:lastTask()
	finishItemLookup(g, itemTask, { { number = 517, chat = { kind = "home" } } })
	assert(g.presses[#g.presses] == itemButton2)
	assert(itemButton ~= itemButton2)
	f:teardown()
	g:teardown()
end)

test("UI retries abort when the active Bot changes during a transition", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	setTabActive(f, "connectors")
	assert(f.module.perform("open_bot_home"))
	assert(#f.presses == 1 and f.presses[1] == f.tabs.home)
	setBotName(f, 2, "Bot B")
	local pressesBefore = #f.presses
	pulseUiRetry(f)
	assert(#f.presses == pressesBefore)
	assert(f.alerts[#f.alerts]:find("当前 Bot 或远端环境已变化", 1, true), f.alerts[#f.alerts])
	assert(#f:activeTimers() == 0)
	f:teardown()
end)

test("Bot Home recognizes settings subpages and fails closed on unknown right-sidebar pages", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	local settingsBack
	local sub = f:showBotSettings({ title = "Back to Settings" })
	sub.onPress = function()
		settingsBack = f:showBotSettings({ title = "Back to Home" })
		settingsBack.onPress = function() f:showItemList() end
	end
	assert(f.module.perform("open_bot_home"))
	assert(#f.presses == 1 and f.presses[1] == sub)
	pulseUiRetry(f)
	assert(#f.presses == 2 and f.presses[2] == settingsBack)
	pulseUiRetry(f)
	assert(#f.presses == 2 and #f:activeTimers() == 0 and #f.alerts == 0)
	-- Settings action from a settings subpage reaches the main settings page and stops.
	local g = fixture()
	g:selectBot(2)
	setBotName(g, 2, "Bot A")
	local sub2 = g:showBotSettings({ title = "Back to Settings" })
	sub2.onPress = function() g:showBotSettings({ title = "Back to Home" }) end
	assert(g.module.perform("open_bot_settings"))
	assert(#g.presses == 1 and g.presses[1] == sub2)
	pulseUiRetry(g)
	assert(#g.presses == 1 and #g:activeTimers() == 0 and #g.alerts == 0)
	-- Unknown pane content must not be mistaken for the Home item list.
	local h = fixture()
	h:selectBot(2)
	setBotName(h, 2, "Bot A")
	h.pane.attrs.AXChildren = {}
	h.pane.attrs.AXDOMClassList = { "@container", "flex" }
	h.settingsButton = nil
	h.detailBack = nil
	h.settingsBack = nil
	assert(h.module.perform("open_bot_home"))
	for _ = 1, 10 do
		if not h:activeTimers()[1] then break end
		pulseUiRetry(h)
	end
	assert(#h.presses == 0)
	assert(h.alerts[#h.alerts]:find("无法确认当前处于 Bot 明细首页", 1, true), h.alerts[#h.alerts])
	assert(#h:activeTimers() == 0)
	f:teardown()
	g:teardown()
	h:teardown()
end)

test("Bot Home/settings skip huge left chat lists within the scan budget", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	for index = 1, 2600 do
		f:addBotChat(2, { title = "Chat " .. index })
	end
	f:addBotChat(2, { title = "Review bot settings shortcuts" })
	local readsBefore = f.reads
	local clockBefore = f.clockNs
	assert(f.module.perform("open_bot_settings"))
	assert(#f.presses == 1 and f.presses[1] == f.settingsButton)
	assert(f.reads - readsBefore < 5000,
		"left chat list must be skipped, reads=" .. tostring(f.reads - readsBefore))
	assert(f.clockNs - clockBefore < 250e6,
		"UI scan exceeded budget: " .. tostring(f.clockNs - clockBefore))
	f:teardown()
end)

test("Cmd+Ctrl+h and Cmd+Ctrl+, hotkeys dispatch through their navigation state machines", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	local back = f:showItemDetail(1, "Item")
	back.onPress = function() f:showItemList() end
	f:hotkey({ "cmd", "ctrl" }, "h").callback()
	assert(f.presses[1] == back)
	pulseUiRetry(f)
	assert(#f.presses == 1)
	local back2 = f:showItemDetail(2, "Other")
	back2.onPress = function() f:showItemList() end
	f:hotkey({ "cmd", "ctrl" }, ",").callback()
	assert(f.presses[#f.presses] == back2)
	pulseUiRetry(f)
	assert(f.presses[#f.presses] == f.settingsButton)
	assert(#f:activeTimers() == 0 and #f.alerts == 0)
	f:teardown()
end)

test("Bot Home/settings recognize Simplified Chinese labels for tabs, back buttons, gear and toggles", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	removeRightSidebarTabs(f)
	f.sidebarToggle.attrs.AXTitle = nil
	f.sidebarToggle.attrs.AXDescription = "显示面板 · 1 需要你"
	f.sidebarToggle.attrs.AXDOMClassList = { "mr-1" }
	f.sidebarToggle.onPress = function()
		if not f.tabs.home then
			f.tabs.home = f.addChild(f.rightSidebar, f.node("AXButton", {
				AXTitle = "主页 1",
				AXDOMClassList = { "right-sidebar-header-no-drag", "bg-pill-active-bg" },
			}))
		end
	end
	local back = f:showItemDetail(10, "Item", { backTitle = "← 主页" })
	back.onPress = function()
		f:showItemList()
		f.settingsButton.attrs.AXTitle = nil
		f.settingsButton.attrs.AXDescription = "Bot 设置"
	end
	assert(f.module.perform("open_bot_home"))
	assert(f.presses[1] == f.sidebarToggle)
	pulseUiRetry(f)
	assert(f.presses[2] == back)
	pulseUiRetry(f)
	assert(#f.presses == 2 and #f:activeTimers() == 0 and #f.alerts == 0)
	assert(f.module.perform("open_bot_settings"))
	assert(f.presses[#f.presses] == f.settingsButton)
	local settings = fixture()
	settings:selectBot(2)
	setBotName(settings, 2, "Bot A")
	local settingsBack = settings:showBotSettings({ title = "返回主页" })
	settingsBack.onPress = function() settings:showItemList() end
	assert(settings.module.perform("open_bot_home"))
	assert(settings.presses[1] == settingsBack)
	pulseUiRetry(settings)
	assert(#settings.presses == 1 and #settings:activeTimers() == 0 and #settings.alerts == 0)
	f:teardown()
	settings:teardown()
end)

test("right sidebar container selection excludes thread containers and fails closed on ambiguity", function()
	-- A preceding @container/thread decoy with its own Back to Home must be ignored.
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	local children = f.rightSidebar.attrs.AXChildren
	local paneIndex
	for i, child in ipairs(children) do
		if child == f.pane then paneIndex = i; break end
	end
	assert(paneIndex)
	local decoy = f.addChild(f.rightSidebar, f.node("AXGroup", {
		AXDOMClassList = { "@container/thread", "flex" },
	}))
	table.remove(children)
	table.insert(children, paneIndex, decoy)
	f.addChild(decoy, f.node("AXButton", { AXTitle = "Back to Home" }))
	assert(f.module.perform("open_bot_home"))
	assert(#f.presses == 0 and #f.alerts == 0)
	assert(f.module.perform("open_bot_settings"))
	assert(#f.presses == 1 and f.presses[1] == f.settingsButton)
	f:teardown()
	-- Multiple top-level right sidebar containers fail closed.
	local g = fixture()
	g:selectBot(2)
	setBotName(g, 2, "Bot A")
	g.addChild(g.rightSidebar, g.node("AXGroup", {
		AXDOMClassList = { "@container", "flex" },
	}))
	local okG, reasonG = g.module.perform("open_bot_home")
	assert(okG == false and reasonG == "ambiguous_right_sidebar", tostring(reasonG))
	assert(#g.presses == 0 and #g:activeTimers() == 0)
	assert(g.alerts[#g.alerts]:find("检测到多个右侧栏容器", 1, true))
	g:teardown()
	-- Multiple nested @container/item-pane elements fail closed.
	local h = fixture()
	h:selectBot(2)
	setBotName(h, 2, "Bot A")
	h.pane.attrs.AXDOMClassList = { "@container", "flex" }
	h.pane.attrs.AXChildren = {}
	h.settingsButton = nil
	local pane1 = h.addChild(h.pane, h.node("AXGroup", {
		AXDOMClassList = { "@container/item-pane", "flex" },
	}))
	local pane2 = h.addChild(h.pane, h.node("AXGroup", {
		AXDOMClassList = { "@container/item-pane", "flex" },
	}))
	assert(pane1 ~= pane2)
	local okH, reasonH = h.module.perform("open_bot_home")
	assert(okH == false and reasonH == "ambiguous_item_pane", tostring(reasonH))
	assert(#h.presses == 0 and #h:activeTimers() == 0)
	assert(h.alerts[#h.alerts]:find("检测到多个 Item 详情容器", 1, true))
	h:teardown()
end)

test("real Orca 1.4.324 sidebar structure returns from Item detail and opens Bot settings", function()
	local f = fixture()
	assert(f.tabs.home.attrs.AXParent == f.rightSidebar,
		"Home tab AXParent must be the right sidebar shell")
	assert(f.rightSidebar.attrs.AXParent == f.appRoot,
		"right sidebar shell AXParent must be the app root")
	assert(f.appRoot.attrs.AXDOMIdentifier == "root")
	assert(contains(f.rightSidebar.attrs.AXDOMClassList, "flex-row")
		and contains(f.rightSidebar.attrs.AXDOMClassList, "overflow-visible"))
	assert(not f.rightSidebarHeader, "real Orca 1.4.324 has no right-sidebar-header container")
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	local back = f:showItemDetail(516, "Target", { backTitle = "← Home" })
	back.onPress = function() f:showItemList() end
	f:hotkey({ "cmd", "ctrl" }, "h").callback()
	assert(f.presses[1] == back, "Cmd+Ctrl+h must press ← Home inside the real right sidebar")
	pulseUiRetry(f)
	assert(#f.presses == 1 and #f:activeTimers() == 0 and #f.alerts == 0)
	assert(f.settingsButton ~= nil)
	local backForSettings = f:showItemDetail(517, "Settings target", { backTitle = "← Home" })
	backForSettings.onPress = function() f:showItemList() end
	f:hotkey({ "cmd", "ctrl" }, ",").callback()
	assert(f.presses[#f.presses] == backForSettings,
		"Cmd+Ctrl+, must press ← Home inside the real right sidebar")
	pulseUiRetry(f)
	assert(f.presses[#f.presses] == f.settingsButton,
		"Cmd+Ctrl+, must locate the Bot settings gear inside the real right sidebar")
	assert(#f:activeTimers() == 0 and #f.alerts == 0)
	f:teardown()
end)

test("legacy right-sidebar-header wrapper still resolves its parent sidebar shell", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	local header = f.addChild(f.rightSidebar, f.node("AXGroup", {
		AXDOMClassList = { "right-sidebar-header-drag", "right-sidebar-header-inset", "flex", "items-center" },
	}))
	for _, key in ipairs({ "home", "connectors", "chats", "people", "files" }) do
		local tab = f.tabs[key]
		assert(removeNodeFromParent(f.rightSidebar, tab))
		f.addChild(header, tab)
	end
	assert(f.tabs.home.attrs.AXParent == header and header.attrs.AXParent == f.rightSidebar)
	local back = f:showItemDetail(10, "Item", { backTitle = "← Home" })
	back.onPress = function() f:showItemList() end
	assert(f.module.perform("open_bot_home"))
	assert(#f.presses == 1 and f.presses[1] == back)
	pulseUiRetry(f)
	assert(#f.presses == 1 and #f:activeTimers() == 0 and #f.alerts == 0)
	f:teardown()
end)

test("real Orca 1.4.324 loading sidebar never scans root or presses another column's decoy container", function()
	for _, action in ipairs({ "open_bot_home", "open_bot_settings" }) do
		local f = fixture()
		assert(f.tabs.home.attrs.AXParent == f.rightSidebar
			and f.rightSidebar.attrs.AXParent == f.appRoot
			and f.appRoot.attrs.AXDOMIdentifier == "root")
		f:selectBot(2)
		setBotName(f, 2, "Bot A")
		removeRightSidebarPane(f)
		assert(not hasChild(f.rightSidebar, f.pane),
			"Home tab stays active while the right sidebar content is still loading")
		local decoyPressed = false
		local decoy = f.addChild(f.appRoot, f.node("AXGroup", {
			AXDOMClassList = { "@container", "flex", "min-w-0", "flex-1" },
		}))
		for _, title in ipairs({ "← Home", "Back to Settings", "Bot settings…" }) do
			local button = f.addChild(decoy, f.node("AXButton", { AXTitle = title }))
			button.onPress = function() decoyPressed = true end
		end
		assert(f.module.perform(action), action .. " should start while the sidebar loads")
		assert(#f.presses == 0 and not decoyPressed,
			action .. " must not scan the app root or press another column's decoy")
		for _ = 1, 8 do
			local timer = f:activeTimers()[1]
			if not timer then break end
			timer.stopped = true
			timer.callback()
		end
		assert(#f.presses == 0 and not decoyPressed,
			action .. " decoy must remain untouched through retries")
		assert(#f:activeTimers() == 0)
		assert(f.alerts[#f.alerts]:find("未找到右侧栏", 1, true), f.alerts[#f.alerts])
		assertNoTimeoutAlerts(f, action)
		f:teardown()
	end
end)

test("real Orca 1.4.324 sidebar structure locates settings-view pages for h and comma", function()
	local f = fixture()
	assert(f.tabs.home.attrs.AXParent == f.rightSidebar
		and f.rightSidebar.attrs.AXParent == f.appRoot
		and f.appRoot.attrs.AXDOMIdentifier == "root"
		and not f.rightSidebarHeader)
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	local back = f:showBotSettings({ title = "Back to Home" })
	back.onPress = function() f:showItemList() end
	assert(f.pane.attrs.AXDOMClassList[1] == "@container/settings-view")
	assert(f.module.perform("open_bot_home"))
	assert(#f.presses == 1 and f.presses[1] == back,
		"Cmd+Ctrl+h must locate @container/settings-view in the real sidebar")
	pulseUiRetry(f)
	assert(#f.presses == 1 and #f:activeTimers() == 0 and #f.alerts == 0)
	f:showBotSettings({ title = "Back to Home" })
	local pressesBefore = #f.presses
	assert(f.module.perform("open_bot_settings"))
	assert(#f.presses == pressesBefore and #f:activeTimers() == 0 and #f.alerts == 0,
		"Cmd+Ctrl+, must recognize the settings-view page in the real sidebar")
	f:teardown()
end)

test("UI retries abort if a Bot identity appears after the initial identity was unknown", function()
	local f = fixture()
	setTabActive(f, "connectors")
	assert(f.module.perform("open_bot_home"))
	assert(#f.presses == 1 and f.presses[1] == f.tabs.home)
	assert(#f:activeTimers() == 1)
	f:selectBot(2)
	setBotName(f, 2, "New Bot")
	local pressesBefore = #f.presses
	pulseUiRetry(f)
	assert(#f.presses == pressesBefore, "must not click controls after a Bot identity appears")
	assert(f.alerts[#f.alerts]:find("当前 Bot 或远端环境已变化", 1, true), f.alerts[#f.alerts])
	assert(#f:activeTimers() == 0)
	f:teardown()
end)

test("Home overview detection accepts item rows without a gear button", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	f.pane.attrs.AXChildren = {}
	f.settingsButton = nil
	f:addSidebarItem(41, "Only item row")
	assert(f.module.perform("open_bot_home"))
	assert(#f.presses == 0 and #f:activeTimers() == 0 and #f.alerts == 0)
	f:teardown()
end)

test("one navigation step shares a single AX scan budget across all finders", function()
	local f = fixture({ readCostNs = 100e3 })
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	f.pane.attrs.AXChildren = {}
	f.settingsButton = nil
	for index = 1, 80 do
		f:addSidebarItem(100 + index, "Item " .. index, {
			frame = { x = 1130, y = 170 + (index - 1) * 20, w = 410, h = 18 },
		})
	end
	f:addBotSettingsButton()
	local ok, reason = f.module.perform("open_bot_home")
	assert(ok == false and reason == "scan_timeout", tostring(reason))
	assert(f.alerts[#f.alerts]:find("AX 查询超时", 1, true), f.alerts[#f.alerts])
	assert(#f.presses == 0 and #f:activeTimers() == 0)
	f:teardown()
end)

test("item shortcut fails closed instead of pressing the sidebar toggle on duplicate Home tabs", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	f.pane.attrs.AXChildren = {}
	f.settingsButton = nil
	local _, itemButton = f:addSidebarItem(516, "Target")
	f.addChild(f.appRoot, f.node("AXButton", {
		AXTitle = "Home",
		AXDOMClassList = { "right-sidebar-header-no-drag", "bg-pill-active-bg" },
	}))
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(f.alerts[#f.alerts]:find("检测到多个右侧栏 Home 标签", 1, true), f.alerts[#f.alerts])
	assert(#f.presses == 0)
	assert(#f:activeTimers() == 0)
	assert(itemButton ~= nil)
	f:teardown()
end)

test("Simplified Chinese toggle labels are exact, work without class, and ignore thread decoys", function()
	for _, label in ipairs({ "切换右侧边栏", "显示面板 · 1 个需要你" }) do
		local f = fixture()
		f:selectBot(2)
		setBotName(f, 2, "Bot A")
		removeRightSidebarTabs(f)
		f.sidebarToggle.attrs.AXTitle = nil
		f.sidebarToggle.attrs.AXDescription = label
		f.sidebarToggle.attrs.AXDOMClassList = { "mr-1" }
		assert(f.module.perform("open_bot_home"))
		assert(f.presses[1] == f.sidebarToggle, "label should match: " .. label)
		assert(#f.alerts == 0)
		f:teardown()
	end
	-- A thread titled with a longer 显示面板…需要你处理… string must not hijack the real toggle.
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	local children = f.appRoot.attrs.AXChildren
	removeRightSidebarTabs(f)
	f.sidebarToggle.attrs.AXTitle = "切换右侧边栏"
	f.sidebarToggle.attrs.AXDescription = nil
	f.sidebarToggle.attrs.AXDOMClassList = { "mr-1" }
	local toggleIndex
	for i, child in ipairs(children) do
		if child == f.sidebarToggle then toggleIndex = i; break end
	end
	assert(toggleIndex)
	local decoy = f.addChild(f.appRoot, f.node("AXButton", {
		AXTitle = "显示面板 · 3 需要你处理, …",
	}))
	table.remove(children)
	table.insert(children, toggleIndex, decoy)
	assert(f.module.perform("open_bot_home"))
	assert(f.presses[1] == f.sidebarToggle)
	assert(#f.presses == 1)
	f:teardown()
end)

test("Cmd+Ctrl+, dispatches from a collapsed sidebar and non-Home tabs", function()
	local collapsed = fixture()
	collapsed:selectBot(2)
	setBotName(collapsed, 2, "Bot A")
	removeRightSidebarTabs(collapsed)
	collapsed:hotkey({ "cmd", "ctrl" }, ",").callback()
	assert(collapsed.presses[1] == collapsed.sidebarToggle)
	pulseUiRetry(collapsed)
	assert(collapsed.presses[2] == collapsed.settingsButton)
	assert(#collapsed.presses == 2 and #collapsed:activeTimers() == 0 and #collapsed.alerts == 0)
	local subtab = fixture()
	subtab:selectBot(2)
	setBotName(subtab, 2, "Bot A")
	setTabActive(subtab, "chats")
	subtab:hotkey({ "cmd", "ctrl" }, ",").callback()
	assert(subtab.presses[1] == subtab.tabs.home)
	pulseUiRetry(subtab)
	assert(subtab.presses[2] == subtab.settingsButton)
	assert(#subtab.presses == 2 and #subtab:activeTimers() == 0 and #subtab.alerts == 0)
	collapsed:teardown()
	subtab:teardown()
end)

test("Bot settings-view covers English and Chinese main and subpages for h and comma", function()
	local languages = {
		{ name = "en", backHome = "Back to Home", backSettings = "Back to Settings" },
		{ name = "zh", backHome = "返回主页", backSettings = "返回设置" },
	}
	for _, lang in ipairs(languages) do
		-- main settings page + h
		local mainHome = fixture()
		mainHome:selectBot(2)
		setBotName(mainHome, 2, "Bot A")
		local mainBack = mainHome:showBotSettings({ title = lang.backHome })
		mainBack.onPress = function() mainHome:showItemList() end
		assert(mainHome.pane.attrs.AXDOMClassList[1] == "@container/settings-view")
		assert(mainHome.module.perform("open_bot_home"), lang.name .. " settings main h")
		assert(#mainHome.presses == 1 and mainHome.presses[1] == mainBack)
		pulseUiRetry(mainHome)
		assert(#mainHome.presses == 1 and #mainHome:activeTimers() == 0 and #mainHome.alerts == 0)
		-- main settings page + comma (already there, no-op)
		local mainComma = fixture()
		mainComma:selectBot(2)
		setBotName(mainComma, 2, "Bot A")
		mainComma:showBotSettings({ title = lang.backHome })
		assert(mainComma.module.perform("open_bot_settings"), lang.name .. " settings main comma")
		assert(#mainComma.presses == 0 and #mainComma:activeTimers() == 0 and #mainComma.alerts == 0)
		-- settings subpage + h
		local subHome = fixture()
		subHome:selectBot(2)
		setBotName(subHome, 2, "Bot A")
		local subBack = subHome:showBotSettings({ title = lang.backSettings })
		local subMainBack
		subBack.onPress = function()
			subMainBack = subHome:showBotSettings({ title = lang.backHome })
			subMainBack.onPress = function() subHome:showItemList() end
		end
		assert(subHome.module.perform("open_bot_home"), lang.name .. " settings sub h")
		assert(#subHome.presses == 1 and subHome.presses[1] == subBack)
		pulseUiRetry(subHome)
		assert(#subHome.presses == 2 and subHome.presses[2] == subMainBack)
		pulseUiRetry(subHome)
		assert(#subHome.presses == 2 and #subHome:activeTimers() == 0 and #subHome.alerts == 0)
		-- settings subpage + comma (reaches main settings page and stops)
		local subComma = fixture()
		subComma:selectBot(2)
		setBotName(subComma, 2, "Bot A")
		local subCommaBack = subComma:showBotSettings({ title = lang.backSettings })
		local settingsLanding
		subCommaBack.onPress = function()
			settingsLanding = subComma:showBotSettings({ title = lang.backHome })
		end
		assert(subComma.module.perform("open_bot_settings"), lang.name .. " settings sub comma")
		assert(#subComma.presses == 1 and subComma.presses[1] == subCommaBack)
		pulseUiRetry(subComma)
		assert(#subComma.presses == 1 and #subComma:activeTimers() == 0 and #subComma.alerts == 0)
		assert(settingsLanding and subComma.pane.attrs.AXDOMClassList[1] == "@container/settings-view")
		mainHome:teardown()
		mainComma:teardown()
		subHome:teardown()
		subComma:teardown()
	end
end)

test("flat BotSettingsView AX tree returns home from settings main and subpages and rejects duplicate back buttons", function()
	local languages = {
		{ name = "en", nav = "Bot settings", region = "Settings", backHome = "Back to Home", backSettings = "Back to Settings" },
		{ name = "zh", nav = "Bot 设置", region = "设置", backHome = "返回主页", backSettings = "返回设置" },
	}
	for _, lang in ipairs(languages) do
		-- Main settings page: nav + region hang directly from the sidebar shell;
		-- the unlabeled @container/settings-view wrapper is absent from AX.
		local homeF = fixture()
		homeF:selectBot(2)
		setBotName(homeF, 2, "Bot A")
		local back = addFlatBotSettings(homeF, {
			navLabel = lang.nav, regionLabel = lang.region, title = lang.backHome,
		})
		assert(not hasChild(homeF.rightSidebar, homeF.pane))
		assert(homeF.flatSettings.nav.attrs.AXParent == homeF.rightSidebar)
		assert(homeF.flatSettings.region.attrs.AXParent == homeF.rightSidebar)
		back.onPress = function() restoreHomePane(homeF) end
		assert(homeF.module.perform("open_bot_home"), lang.name .. " flat settings main h should start")
		assert(#homeF.presses == 1 and homeF.presses[1] == back,
			lang.name .. " must press Back to Home in flat settings view")
		pulseUiRetry(homeF)
		assert(#homeF.presses == 1 and #homeF:activeTimers() == 0 and #homeF.alerts == 0)
		-- Cmd+Ctrl+, on flat main settings is a no-op.
		local commaF = fixture()
		commaF:selectBot(2)
		setBotName(commaF, 2, "Bot A")
		addFlatBotSettings(commaF, { navLabel = lang.nav, title = lang.backHome })
		assert(commaF.module.perform("open_bot_settings"))
		assert(#commaF.presses == 0 and #commaF:activeTimers() == 0 and #commaF.alerts == 0)
		-- Flat settings subpage: Back to Settings -> main settings -> Back to Home.
		local subF = fixture()
		subF:selectBot(2)
		setBotName(subF, 2, "Bot A")
		local subBack = addFlatBotSettings(subF, {
			navLabel = lang.nav, title = lang.backSettings,
		})
		local mainBack
		subBack.onPress = function()
			mainBack = addFlatBotSettings(subF, {
				navLabel = lang.nav, title = lang.backHome,
			})
			mainBack.onPress = function() restoreHomePane(subF) end
		end
		assert(subF.module.perform("open_bot_home"), lang.name .. " flat settings sub h")
		assert(#subF.presses == 1 and subF.presses[1] == subBack)
		pulseUiRetry(subF)
		assert(#subF.presses == 2 and subF.presses[2] == mainBack)
		pulseUiRetry(subF)
		assert(#subF.presses == 2 and #subF:activeTimers() == 0 and #subF.alerts == 0)
		-- A skipped @container/thread decoy must not hijack the flat settings view.
		local decoyF = fixture()
		decoyF:selectBot(2)
		setBotName(decoyF, 2, "Bot A")
		local thread = decoyF.addChild(decoyF.rightSidebar, decoyF.node("AXGroup", {
			AXDOMClassList = { "@container/thread", "flex" },
		}))
		decoyF.addChild(thread, decoyF.node("AXButton", { AXTitle = lang.backHome }))
		local actualBack = addFlatBotSettings(decoyF, {
			navLabel = lang.nav, title = lang.backHome,
		})
		actualBack.onPress = function() restoreHomePane(decoyF) end
		assert(decoyF.module.perform("open_bot_home"))
		assert(#decoyF.presses == 1 and decoyF.presses[1] == actualBack)
		pulseUiRetry(decoyF)
		assert(#decoyF.presses == 1 and #decoyF:activeTimers() == 0 and #decoyF.alerts == 0)
		homeF:teardown()
		commaF:teardown()
		subF:teardown()
		decoyF:teardown()
	end
	-- Duplicate Back to Home buttons in flat settings tree fail closed.
	local dupF = fixture()
	dupF:selectBot(2)
	setBotName(dupF, 2, "Bot A")
	addFlatBotSettings(dupF, { title = "Back to Home" })
	dupF.addChild(dupF.flatSettings.nav, dupF.node("AXButton", { AXTitle = "Back to Home" }))
	local okDup, reasonDup = dupF.module.perform("open_bot_home")
	assert(okDup == false and reasonDup == "ambiguous_back_home", tostring(reasonDup))
	assert(#dupF.presses == 0 and #dupF:activeTimers() == 0)
	assert(dupF.alerts[#dupF.alerts]:find("检测到多个返回主页入口", 1, true))
	-- Duplicate Back to Settings buttons also fail closed.
	local dupSub = fixture()
	dupSub:selectBot(2)
	setBotName(dupSub, 2, "Bot A")
	addFlatBotSettings(dupSub, { title = "Back to Settings" })
	dupSub.addChild(dupSub.flatSettings.nav, dupSub.node("AXButton", { AXTitle = "Back to Settings" }))
	local okSub, reasonSub = dupSub.module.perform("open_bot_home")
	assert(okSub == false and reasonSub == "ambiguous_back_settings", tostring(reasonSub))
	assert(#dupSub.presses == 0 and #dupSub:activeTimers() == 0)
	dupF:teardown()
	dupSub:teardown()
end)

test("flat BotSettingsView fallback requires enabled settings nav and rejects mixed back buttons", function()
	local function assertNoFallback(f, label)
		assert(f.module.perform("open_bot_home"), label .. " action should start")
		for _ = 1, 10 do
			local timer = f:activeTimers()[1]
			if not timer then break end
			pulseUiRetry(f)
		end
		assert(#f.presses == 0, label .. " must not press any fallback control")
		assert(f.alerts[#f.alerts] and f.alerts[#f.alerts]:find("未找到右侧栏", 1, true),
			label .. " alert: " .. tostring(f.alerts[#f.alerts]))
		assert(#f:activeTimers() == 0)
	end

	-- Without a Bot settings nav, an AXHelp-only Back to Home button must not enable fallback.
	local noNav = fixture()
	noNav:selectBot(2)
	setBotName(noNav, 2, "Bot A")
	removeRightSidebarPane(noNav)
	local decoy = noNav.addChild(noNav.rightSidebar, noNav.node("AXButton", {
		AXHelp = "Back to Home",
	}))
	decoy.onPress = function() error("AXHelp-only decoy must not be pressed") end
	assertNoFallback(noNav, "no settings nav with AXHelp decoy")
	noNav:teardown()

	-- A disabled Bot settings nav must not count as settings context.
	local disabledNav = fixture()
	disabledNav:selectBot(2)
	setBotName(disabledNav, 2, "Bot A")
	local disabledBack = addFlatBotSettings(disabledNav, {
		navLabel = "Bot settings", title = "Back to Home",
	})
	disabledNav.flatSettings.nav.attrs.AXEnabled = false
	disabledBack.onPress = function() error("disabled-nav back button must not be pressed") end
	assertNoFallback(disabledNav, "disabled settings nav")
	disabledNav:teardown()

	-- An ordinary AXGroup with only AXHelp="Bot settings" is not a trusted nav.
	local fakeNav = fixture()
	fakeNav:selectBot(2)
	setBotName(fakeNav, 2, "Bot A")
	removeRightSidebarPane(fakeNav)
	local helpNav = fakeNav.addChild(fakeNav.rightSidebar, fakeNav.node("AXGroup", {
		AXHelp = "Bot settings",
	}))
	local helpNavBack = fakeNav.addChild(helpNav, fakeNav.node("AXButton", {
		AXTitle = "Back to Home",
	}))
	helpNavBack.onPress = function() error("AXHelp-only fake nav must not be used") end
	assertNoFallback(fakeNav, "AXHelp-only fake nav")
	fakeNav:teardown()

	-- A real nav does not make an unrelated button with AXHelp="Back to Home" trusted.
	local helpButton = fixture()
	helpButton:selectBot(2)
	setBotName(helpButton, 2, "Bot A")
	local helpBack = addFlatBotSettings(helpButton, {
		navLabel = "Bot settings", title = "Delete item",
	})
	helpBack.attrs.AXHelp = "Back to Home"
	helpBack.onPress = function() error("AXHelp-only back button must not be pressed") end
	assertNoFallback(helpButton, "AXHelp-only back button in trusted nav")
	helpButton:teardown()

	-- nav Back to Settings + region Back to Home is ambiguous and must fail closed.
	local mixed = fixture()
	mixed:selectBot(2)
	setBotName(mixed, 2, "Bot A")
	local subBack = addFlatBotSettings(mixed, {
		navLabel = "Bot settings", title = "Back to Settings",
	})
	local homeBack = mixed.addChild(mixed.flatSettings.region, mixed.node("AXButton", {
		AXTitle = "Back to Home",
	}))
	subBack.onPress = function() error("ambiguous subpage back must not be pressed") end
	homeBack.onPress = function() error("ambiguous home back must not be pressed") end
	local okMixed, reasonMixed = mixed.module.perform("open_bot_home")
	assert(okMixed == false and reasonMixed == "ambiguous_back_home", tostring(reasonMixed))
	assert(#mixed.presses == 0 and #mixed:activeTimers() == 0)
	assert(mixed.alerts[#mixed.alerts]:find("检测到多个返回主页入口", 1, true))
	mixed:teardown()
end)

test("right sidebar scans prune nested thread containers and nested duplicate item-panes", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	local actualBack = f:showBotSettings()
	actualBack.onPress = function() f:showItemList() end
	local thread = f.addChild(f.pane, f.node("AXGroup", {
		AXDOMClassList = { "@container/thread", "flex" },
	}))
	f.addChild(thread, f.node("AXButton", { AXTitle = "Back to Home" }))
	assert(f.module.perform("open_bot_home"))
	assert(#f.presses == 1 and f.presses[1] == actualBack)
	pulseUiRetry(f)
	assert(#f.presses == 1 and #f:activeTimers() == 0 and #f.alerts == 0)
	f:teardown()
	-- An outer container that is itself item-pane plus a nested second item-pane must fail closed.
	local g = fixture()
	g:selectBot(2)
	setBotName(g, 2, "Bot A")
	g:showItemDetail(10, "Item")
	g.addChild(g.pane, g.node("AXGroup", {
		AXDOMClassList = { "@container/item-pane", "flex" },
	}))
	local ok, reason = g.module.perform("open_bot_home")
	assert(ok == false and reason == "ambiguous_item_pane", tostring(reason))
	assert(#g.presses == 0 and #g:activeTimers() == 0)
	assert(g.alerts[#g.alerts]:find("检测到多个 Item 详情容器", 1, true))
	g:teardown()
end)

test("item lookup heading and back controls are scoped to the confirmed item detail pane", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	f.pane.attrs.AXDOMClassList = { "@container", "flex" }
	f.pane.attrs.AXChildren = {}
	f.settingsButton = nil
	f.addChild(f.pane, f.node("AXHeading", { AXTitle = "#999 Decoy heading" }))
	local decoyBack = f.addChild(f.pane, f.node("AXButton", { AXTitle = "Home" }))
	local detail = f.addChild(f.pane, f.node("AXGroup", {
		AXDOMClassList = { "@container/item-pane", "flex" },
		AXFrame = { x = 1100, y = 66, w = 450, h = 600 },
	}))
	f.addChild(detail, f.node("AXHeading", {
		AXTitle = "#400 Other",
		AXFrame = { x = 1130, y = 106, w = 200, h = 20 },
	}))
	local actualBack = f.addChild(detail, f.node("AXButton", { AXTitle = "Home" }))
	local decoyPressed = false
	decoyBack.onPress = function() decoyPressed = true end
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(not decoyPressed, "must not press Home button outside item-pane")
	assert(f.presses[#f.presses] == actualBack, "must press the back button inside item-pane")
	f:teardown()
end)

test("long Home chat and item activity keep Cmd+Ctrl+h fast across subtabs and Item detail", function()
	for _, tabKey in ipairs({ "connectors", "chats", "people", "files" }) do
		local f = fixture({ readCostNs = 100e3 })
		f:selectBot(2)
		setBotName(f, 2, "Bot A")
		addLongHomeChat(f)
		setTabActive(f, tabKey)
		local back = f:showItemDetail(538, "Sample item")
		addLongItemActivity(f)
		back.onPress = function() f:showItemList() end
		local before = f.clockNs
		assert(f.module.perform("open_bot_home"), tabKey .. " h should start")
		assert(f.presses[#f.presses] == f.tabs.home, tabKey .. " must press Home tab")
		assertNoTimeoutAlerts(f, tabKey .. " after Home tab")
		pulseUiRetry(f)
		assert(f.presses[#f.presses] == back, tabKey .. " must press Item detail back")
		assertNoTimeoutAlerts(f, tabKey .. " after detail back")
		pulseUiRetry(f)
		assert(#f.presses == 2 and #f:activeTimers() == 0 and #f.alerts == 0)
		local elapsed = f.clockNs - before
		assert(elapsed < 250e6, string.format("%s Cmd+Ctrl+h too slow: %.1fms", tabKey, elapsed / 1e6))
		f:teardown()
	end
end)

test("long Home chat and item activity keep Cmd+Ctrl+, fast with sidebar open", function()
	local f = fixture({ readCostNs = 100e3 })
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	addLongHomeChat(f)
	local back = f:showItemDetail(538, "Sample item")
	addLongItemActivity(f)
	back.onPress = function()
		f:showItemList()
		addLongItemActivity(f)
	end
	local before = f.clockNs
	assert(f.module.perform("open_bot_settings"))
	assert(f.presses[#f.presses] == back, "comma must press the Item detail back button")
	assertNoTimeoutAlerts(f, "after detail back")
	pulseUiRetry(f)
	assert(f.presses[#f.presses] == f.settingsButton, "comma must press the settings gear")
	assert(#f.presses == 2 and #f:activeTimers() == 0 and #f.alerts == 0)
	local elapsed = f.clockNs - before
	assert(elapsed < 250e6, string.format("Cmd+Ctrl+, too slow: %.1fms", elapsed / 1e6))
	f:teardown()
end)

test("collapsed right sidebar with long Home chat expands fast for h and comma labels", function()
	for _, label in ipairs({ "Show panel · 3 need you", "显示面板 · 2 需要你" }) do
		for _, action in ipairs({ "open_bot_home", "open_bot_settings" }) do
			local f = fixture({ readCostNs = 100e3 })
			f:selectBot(2)
			setBotName(f, 2, "Bot A")
			collapseRightSidebar(f)
			assert(not f.tabs.home and not hasChild(f.rightSidebar, f.pane))
			addLongHomeChat(f)
			f.sidebarToggle.attrs.AXTitle = nil
			f.sidebarToggle.attrs.AXDescription = label
			f.sidebarToggle.attrs.AXDOMClassList = { "mr-1" }
			local before = f.clockNs
			assert(f.module.perform(action), action .. " should start with " .. label)
			assert(f.presses[1] == f.sidebarToggle, "must press the sidebar toggle once for " .. label)
			assertNoTimeoutAlerts(f, label .. " toggle")
			pulseUiRetry(f)
			if action == "open_bot_home" then
				assert(#f.presses == 1 and #f:activeTimers() == 0 and #f.alerts == 0)
			else
				assert(#f.presses == 2 and f.presses[2] == f.settingsButton)
				assert(#f:activeTimers() == 0 and #f.alerts == 0)
			end
			local elapsed = f.clockNs - before
			assert(elapsed < 250e6, string.format("%s %s too slow: %.1fms", action, label, elapsed / 1e6))
			f:teardown()
		end
	end
end)

test("right sidebar scans skip huge workspace tab groups and their duplicate decoy controls", function()
	local f = fixture({ readCostNs = 100e3 })
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	local workspace = f.addChild(f.appRoot, f.node("AXGroup", {
		AXDOMClassList = { "group/tab-group", "relative", "flex", "flex-col" },
	}))
	local children = f.appRoot.attrs.AXChildren
	table.remove(children)
	local insertAt = #children + 1
	for index, child in ipairs(children) do
		local isSidebar = child == f.rightSidebar or child == f.sidebarToggle
		if not isSidebar then
			for _, tab in pairs(f.tabs) do
				if tab == child then isSidebar = true; break end
			end
		end
		if isSidebar then insertAt = index; break end
	end
	table.insert(children, insertAt, workspace)
	for index = 1, 400 do
		local row = f.addChild(workspace, f.node("AXGroup", {
			AXDOMClassList = { "pane-card", "flex" },
		}))
		f.addChild(row, f.node("AXStaticText", { AXValue = "workspace " .. index }))
		f.addChild(row, f.node("AXButton", {
			AXTitle = "Home",
			AXDOMClassList = { "right-sidebar-header-no-drag", "bg-pill-active-bg" },
		}))
		f.addChild(row, f.node("AXButton", {
			AXTitle = "Toggle right sidebar",
			AXDOMClassList = { "sidebar-toggle" },
		}))
	end
	local before = f.clockNs
	assert(f.module.perform("open_bot_home"))
	assert(#f.presses == 0 and #f:activeTimers() == 0 and #f.alerts == 0)
	local elapsed = f.clockNs - before
	assert(elapsed < 250e6, string.format("workspace tab group scan too slow: %.1fms", elapsed / 1e6))
	f:teardown()
end)

test("loading right sidebar ignores another column decoy container for h and comma", function()
	for _, action in ipairs({ "open_bot_home", "open_bot_settings" }) do
		local f = fixture({ readCostNs = 100e3 })
		f:selectBot(2)
		setBotName(f, 2, "Bot A")
		removeRightSidebarPane(f)
		local decoyPressed = false
		local decoy = f.addChild(f.appRoot, f.node("AXGroup", {
			AXDOMClassList = { "@container", "flex", "min-w-0", "flex-1" },
		}))
		local decoyButton = f.addChild(decoy, f.node("AXButton", {
			AXTitle = "Back to Settings",
		}))
		decoyButton.onPress = function() decoyPressed = true end
		assert(not hasChild(f.rightSidebar, f.pane))
		assert(f.module.perform(action), action .. " should start while loading")
		assert(#f.presses == 0 and not decoyPressed, action .. " must not press the other column decoy")
		for _ = 1, 8 do
			local timer = f:activeTimers()[1]
			if not timer then break end
			timer.stopped = true
			timer.callback()
		end
		assert(#f.presses == 0 and not decoyPressed, action .. " decoy must stay untouched during retries")
		assert(#f:activeTimers() == 0)
		assert(f.alerts[#f.alerts]:find("未找到右侧栏", 1, true), f.alerts[#f.alerts])
		assertNoTimeoutAlerts(f, action)
		f:teardown()
	end
end)

test("delayed final AXChildren read returns scan_timeout without pressing Home", function()
	local f = fixture({ readCostNs = 100e3 })
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	setTabActive(f, "connectors")
	local botsHeader = f.sectionButtons.bots
	local original = botsHeader.attributeValue
	local childReads = 0
	local delayed = false
	botsHeader.attributeValue = function(self, key)
		if key == "AXChildren" then
			childReads = childReads + 1
			if childReads == 3 then
				delayed = true
				f.clockNs = f.clockNs + 260e6
			end
		end
		return original(self, key)
	end
	local botChecks = 0
	local botRow = f.botRows[2]
	local originalBotAttr = botRow.attributeValue
	botRow.attributeValue = function(self, key)
		if key == "AXChildren" then botChecks = botChecks + 1 end
		return originalBotAttr(self, key)
	end
	local ok, reason = f.module.perform("open_bot_home")
	assert(delayed, "test must delay the final AXChildren read")
	assert(ok == false and reason == "scan_timeout", tostring(reason))
	assert(#f.presses == 0, "expired scan must not press Home")
	assert(botChecks == 2, "timeout must not enter a third Bot revalidation, got " .. tostring(botChecks))
	assert(f.alerts[#f.alerts]:find("AX 查询超时", 1, true), f.alerts[#f.alerts])
	assert(#f:activeTimers() == 0)
	f:teardown()
end)

test("slow actionNames and second AXWindow abort before AXPress without mouse fallback", function()
	for _, case in ipairs({ "actionNames", "axwindow" }) do
		local f = fixture({ readCostNs = 100e3 })
		f:selectBot(2)
		setBotName(f, 2, "Bot A")
		setTabActive(f, "connectors")
		local target = f.tabs.home
		target.attrs.AXFrame = { x = 1200, y = 70, w = 80, h = 30 }
		f.hitElement = target
		local pressAttempts = 0
		local originalPerform = target.performAction
		target.performAction = function(self, action)
			pressAttempts = pressAttempts + 1
			return originalPerform(self, action)
		end
		if case == "actionNames" then
			target.actionNames = function()
				f.clockNs = f.clockNs + 260e6
				return { "AXPress" }
			end
		else
			local originalAttr = target.attributeValue
			local windowReads = 0
			target.attributeValue = function(self, key)
				if key == "AXWindow" then
					windowReads = windowReads + 1
					if windowReads == 2 then f.clockNs = f.clockNs + 260e6 end
				end
				return originalAttr(self, key)
			end
		end
		local ok, reason = f.module.perform("open_bot_home")
		assert(ok == false and reason == "scan_timeout", case .. ": " .. tostring(reason))
		assert(pressAttempts == 0 and #f.presses == 0 and #f.events == 0,
			case .. " must not call AXPress or fall back to mouse click")
		assert(f.alerts[#f.alerts]:find("AX 查询超时", 1, true), case .. ": " .. f.alerts[#f.alerts])
		assert(#f:activeTimers() == 0)
		f:teardown()
	end
end)

test("slow failed AXPress and delayed click hit-test never post mouseDown", function()
	-- Slow AXPress failure must not fall back to a synthetic mouse click.
	local f = fixture({ readCostNs = 100e3 })
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	setTabActive(f, "connectors")
	local target = f.tabs.home
	target.attrs.AXFrame = { x = 1200, y = 70, w = 80, h = 30 }
	f.hitElement = target
	local pressAttempts = 0
	target.performAction = function()
		pressAttempts = pressAttempts + 1
		f.clockNs = f.clockNs + 260e6
		return nil
	end
	local ok, reason = f.module.perform("open_bot_home")
	assert(ok == false and reason == "scan_timeout", tostring(reason))
	assert(pressAttempts == 1 and #f.presses == 0 and #f.events == 0,
		"slow AXPress failure must not fall back to mouseDown")
	assert(f.alerts[#f.alerts]:find("AX 查询超时", 1, true), f.alerts[#f.alerts])
	f:teardown()

	-- A delay inside the fallback click hit-test must abort before mouseDown.
	local g = fixture({ readCostNs = 100e3 })
	g:selectBot(2)
	setBotName(g, 2, "Bot A")
	setTabActive(g, "connectors")
	local fallback = g.tabs.home
	fallback.actions = { "AXShowMenu" }
	fallback.attrs.AXFrame = { x = 1200, y = 70, w = 80, h = 30 }
	g.hitElement = fallback
	local originalHit = g.hs.axuielement.systemElementAtPosition
	local hitCalls = 0
	g.hs.axuielement.systemElementAtPosition = function(point)
		hitCalls = hitCalls + 1
		if hitCalls == 2 then g.clockNs = g.clockNs + 260e6 end
		return originalHit(point)
	end
	local okClick, reasonClick = g.module.perform("open_bot_home")
	assert(okClick == false and reasonClick == "scan_timeout", tostring(reasonClick))
	assert(hitCalls >= 2 and #g.events == 0 and #g.presses == 0,
		"delayed click fallback must abort before mouseDown")
	assert(g.alerts[#g.alerts]:find("AX 查询超时", 1, true), g.alerts[#g.alerts])
	f:teardown()
	g:teardown()
end)

test("UI scan plus slow pre-press Bot revalidation uses independent budgets", function()
	local f = fixture({ readCostNs = 100e3 })
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	setTabActive(f, "connectors")
	local uiDelay = f.addChild(f.appRoot, f.node("AXStaticText", { AXValue = "ui-delay" }))
	local originalUiAttr = uiDelay.attributeValue
	local uiDelayed = false
	uiDelay.attributeValue = function(self, key)
		if not uiDelayed then
			uiDelayed = true
			f.clockNs = f.clockNs + 35.1e6
		end
		return originalUiAttr(self, key)
	end
	local row = f.botRows[2]
	local original = row.attributeValue
	local childReads = 0
	row.attributeValue = function(self, key)
		if key == "AXChildren" then
			childReads = childReads + 1
			if childReads == 3 then f.clockNs = f.clockNs + 216.8e6 end
		end
		return original(self, key)
	end
	local started, startReason = f.module.perform("open_bot_home")
	assert(started, tostring(startReason))
	assert(uiDelayed, "test must exercise the UI scan delay")
	assert(childReads >= 3, "test must delay the pre-press Bot revalidation")
	assert(#f.presses == 1 and f.presses[1] == f.tabs.home,
		"combined UI and Bot revalidation time must not time out before pressing Home")
	assert(#f:activeTimers() == 1 and #f.alerts == 0)
	pulseUiRetry(f)
	assert(#f.presses == 1 and #f:activeTimers() == 0 and #f.alerts == 0)
	f:teardown()
end)

test("pre-press Bot revalidation exceeding its own budget still fails closed", function()
	local f = fixture({ readCostNs = 100e3 })
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	setTabActive(f, "connectors")
	local row = f.botRows[2]
	local original = row.attributeValue
	local childReads = 0
	row.attributeValue = function(self, key)
		if key == "AXChildren" then
			childReads = childReads + 1
			if childReads == 3 then f.clockNs = f.clockNs + 260e6 end
		end
		return original(self, key)
	end
	local ok, reason = f.module.perform("open_bot_home")
	assert(childReads >= 3, "test must reach the pre-press Bot revalidation")
	assert(ok == false and reason == "scan_timeout", tostring(reason))
	assert(#f.presses == 0 and #f:activeTimers() == 0)
	assert(f.alerts[#f.alerts]:find("AX 查询超时", 1, true), f.alerts[#f.alerts])
	f:teardown()
end)

test("slow Bot revalidation does not consume the independent UI scan budget", function()
	local f = fixture({ readCostNs = 100e3 })
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	local row = f.botRows[2]
	local original = row.attributeValue
	local childReads = 0
	row.attributeValue = function(self, key)
		if key == "AXChildren" then
			childReads = childReads + 1
			if childReads == 2 then f.clockNs = f.clockNs + 235e6 end
		end
		return original(self, key)
	end
	assert(f.module.perform("open_bot_home"))
	assert(childReads >= 2, "test must delay revalidateUiBot")
	assert(#f.presses == 0 and #f:activeTimers() == 0 and #f.alerts == 0)
	f:teardown()
end)

test("Cmd+Ctrl+o focuses the confirmed target detail pane and fails silently", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	local _, button = f:addSidebarItem(516, "Target")
	button.onPress = function() f:showItemDetail(516, "Target") end
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(f.presses[#f.presses] == button)
	assert(#f.focuses == 1 and f.focuses[1] == f.pane, "must focus the opened target detail pane")
	assert(f.axApp.attrs.AXFocusedUIElement == f.pane)
	assert(#f.presses == 1 and #f:activeTimers() == 0 and #f.alerts == 0)
	-- Already-open target detail is focused without pressing any control again.
	local task2 = startItemLookup(f)
	finishItemLookup(f, task2, { { number = 516, chat = { kind = "home" } } })
	assert(#f.presses == 1, "already-open detail must not be pressed again")
	assert(#f.focuses == 2 and f.focuses[2] == f.pane)
	-- Focus setter failure stays silent and does not retry Home or mouse clicks.
	f:showItemList()
	local _, target2 = f:addSidebarItem(516, "Target")
	target2.onPress = function() f:showItemDetail(516, "Target") end
	f.axApp.attrs.AXFocusedUIElement = f.appRoot
	f.pane.focusFails = true
	local task3 = startItemLookup(f)
	finishItemLookup(f, task3, { { number = 516, chat = { kind = "home" } } })
	assert(#f.presses == 2 and f.presses[2] == target2)
	assert(#f.focuses == 3)
	assert(#f.alerts == 0 and #f:activeTimers() == 0 and #f.events == 0)
	-- AX focus verification failure is also silent.
	f.pane.focusFails = false
	f.focusIgnored = true
	f.axApp.attrs.AXFocusedUIElement = f.appRoot
	f:showItemList()
	local _, target3 = f:addSidebarItem(516, "Target")
	target3.onPress = function() f:showItemDetail(516, "Target") end
	local task4 = startItemLookup(f)
	finishItemLookup(f, task4, { { number = 516, chat = { kind = "home" } } })
	assert(#f.focuses == 4 and #f.alerts == 0 and #f:activeTimers() == 0)
	-- Another item detail (#400) must never be focused for target #516.
	f.focusIgnored = false
	local back = f:showItemDetail(400, "Other")
	local task5 = startItemLookup(f)
	finishItemLookup(f, task5, { { number = 516, chat = { kind = "home" } } })
	assert(f.presses[#f.presses] == back)
	assert(#f.focuses == 4, "must not focus a different item detail")
	assert(#f.alerts == 0)
	f:teardown()
end)

local function addMainChatComposer(f, parent, attrs)
	local nodeAttrs = {
		AXEnabled = true, AXEditable = true,
		AXFrame = { x = 320, y = 600, w = 640, h = 120 },
	}
	for key, value in pairs(attrs or {}) do nodeAttrs[key] = value end
	return f.addChild(parent or f.appRoot, f.node("AXTextArea", nodeAttrs))
end

test("main chat composer focus accepts one visible editable AXTextArea and skips chrome", function()
	local f = fixture()
	local chat = f.addChild(f.appRoot, f.node("AXGroup", { AXDOMClassList = { "flex", "flex-1", "min-w-0", "flex-col" } }))
	local composer = addMainChatComposer(f, chat)
	addMainChatComposer(f, f.leftSidebar)
	addMainChatComposer(f, f.list)
	addMainChatComposer(f, f.rightSidebar)
	local itemPane = f.addChild(f.appRoot, f.node("AXGroup", { AXDataBotItemPane = true }))
	addMainChatComposer(f, itemPane)
	local hidden = f.addChild(f.appRoot, f.node("AXGroup", { AXHidden = true }))
	addMainChatComposer(f, hidden)
	local dialog = f.addChild(f.appRoot, f.node("AXDialog"))
	addMainChatComposer(f, dialog)
	local sidebarId = f.addChild(f.appRoot, f.node("AXGroup", { AXDOMIdentifier = "right-sidebar" }))
	addMainChatComposer(f, sidebarId)
	local worktreeSidebar = f.addChild(f.appRoot, f.node("AXGroup", {
		AXDOMClassList = { "worktree-sidebar-scrollbar" },
	}))
	addMainChatComposer(f, worktreeSidebar)
	local settingsView = f.addChild(f.appRoot, f.node("AXGroup", {
		AXDOMClassList = { "@container/settings-view" },
	}))
	addMainChatComposer(f, settingsView)
	local context = f.realBots.helpers.foregroundWindow()
	assert(context)
	assert(f.module.findMainChatComposer(context) == composer)
	assert(f.focusChatCallback(context) == true)
	assert(#f.focuses == 1 and f.focuses[1] == composer)
	assert(f.axApp.attrs.AXFocusedUIElement == composer)
	-- Existing focus inside a sheet must block stealing focus.
	local sheet = f.node("AXSheet")
	local focused = f.node("AXTextArea", { AXParent = sheet })
	f.axApp.attrs.AXFocusedUIElement = focused
	assert(f.module.findMainChatComposer(context) == nil)
	assert(f.focusChatCallback(context) == false)
	assert(#f.focuses == 1)
	f:teardown()
end)

test("main chat composer focus fails closed on decoys, multiplicity, AX errors and cycles", function()
	local f = fixture()
	addMainChatComposer(f, f.appRoot, { AXEnabled = true, AXReadOnly = true, AXHelp = "Message main chat input" })
	addMainChatComposer(f, f.appRoot, { AXEnabled = false, AXHelp = "Message main chat input" })
	f.addChild(f.appRoot, f.node("AXStaticText", { AXHelp = "Message main chat input" }))
	f.addChild(f.appRoot, f.node("AXTextField", { AXEnabled = true, AXHelp = "Message main chat input" }))
	local context = f.realBots.helpers.foregroundWindow()
	assert(f.module.findMainChatComposer(context) == nil)
	assert(f.focusChatCallback(context) == false and #f.focuses == 0)

	local f2 = fixture()
	local chat2 = f2.addChild(f2.appRoot, f2.node("AXGroup", {}))
	addMainChatComposer(f2, chat2)
	addMainChatComposer(f2, chat2)
	local context2 = f2.realBots.helpers.foregroundWindow()
	assert(f2.module.findMainChatComposer(context2) == nil)
	assert(f2.focusChatCallback(context2) == false and #f2.focuses == 0)

	local f3 = fixture()
	local composer3 = addMainChatComposer(f3, f3.appRoot)
	composer3.readError = "AXRole"
	local context3 = f3.realBots.helpers.foregroundWindow()
	assert(f3.module.findMainChatComposer(context3) == nil)
	assert(f3.focusChatCallback(context3) == false and #f3.focuses == 0)

	local f4 = fixture()
	local chat4 = f4.addChild(f4.appRoot, f4.node("AXGroup", {}))
	addMainChatComposer(f4, chat4)
	chat4.attrs.AXChildren[#chat4.attrs.AXChildren + 1] = chat4
	local context4 = f4.realBots.helpers.foregroundWindow()
	assert(f4.module.findMainChatComposer(context4) == nil)
	assert(f4.focusChatCallback(context4) == false and #f4.focuses == 0)

	local f5 = fixture()
	local wrapper5 = f5.addChild(f5.appRoot, f5.node("AXGroup", { AXVisible = false }))
	addMainChatComposer(f5, wrapper5)
	local context5 = f5.realBots.helpers.foregroundWindow()
	assert(f5.module.findMainChatComposer(context5) == nil)
	assert(f5.focusChatCallback(context5) == false and #f5.focuses == 0)
	f:teardown()
	f2:teardown()
	f3:teardown()
	f4:teardown()
	f5:teardown()
end)

test("main chat composer focus rechecks foreground and target before writing", function()
	local f = fixture()
	local composer = addMainChatComposer(f, f.appRoot)
	local context = f.realBots.helpers.foregroundWindow()
	local original = composer.attributeValue
	local reads = 0
	composer.attributeValue = function(self, key)
		local value = original(self, key)
		if key == "AXEnabled" then
			reads = reads + 1
			if reads == 1 then f.orca._front = false end
		end
		return value
	end
	assert(f.module.findMainChatComposer(context) == nil)
	assert(f.focusChatCallback(context) == false and #f.focuses == 0)

	local f2 = fixture()
	local composer2 = addMainChatComposer(f2, f2.appRoot)
	local context2 = f2.realBots.helpers.foregroundWindow()
	local original2 = composer2.attributeValue
	local enabledReads = 0
	composer2.attributeValue = function(self, key)
		if key == "AXEnabled" then
			enabledReads = enabledReads + 1
			if enabledReads >= 2 then return false end
		end
		return original2(self, key)
	end
	assert(f2.focusChatCallback(context2) == false and #f2.focuses == 0)
	f:teardown()
	f2:teardown()
end)

test("post-press item focus re-queries the current Home column and target pane", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	local _, button = f:addSidebarItem(516, "Target")
	local newPane
	button.onPress = function()
		local children = f.rightSidebar.attrs.AXChildren
		for index = #children, 1, -1 do
			if children[index] == f.pane then table.remove(children, index) end
		end
		newPane = f.addChild(f.rightSidebar, f.node("AXGroup", {
			AXDOMClassList = { "@container/item-pane", "flex", "min-h-0", "flex-1", "flex-col" },
			AXFrame = { x = 1100, y = 66, w = 450, h = 600 },
		}))
		f.addChild(newPane, f.node("AXHeading", {
			AXTitle = "#516 Target",
			AXFrame = { x = 1130, y = 100, w = 300, h = 20 },
		}))
	end
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(f.presses[#f.presses] == button)
	assert(#f.focuses == 1 and f.focuses[1] == newPane, "must focus the freshly re-queried pane")
	assert(f.axApp.attrs.AXFocusedUIElement == newPane and #f.alerts == 0)

	local g = fixture()
	g:selectBot(2)
	setBotName(g, 2, "Beta Bot")
	local _, oldButton = g:addSidebarItem(516, "Target")
	oldButton.onPress = function()
		local children = g.rightSidebar.attrs.AXChildren
		for index = #children, 1, -1 do
			if children[index] == g.pane then table.remove(children, index) end
		end
		g.pane.attrs.AXDOMClassList = { "@container/item-pane", "flex" }
		g.pane.attrs.AXChildren = {}
		g.addChild(g.pane, g.node("AXHeading", {
			AXTitle = "#516 Target",
			AXFrame = { x = 1130, y = 100, w = 300, h = 20 },
		}))
	end
	local task2 = startItemLookup(g)
	finishItemLookup(g, task2, { { number = 516, chat = { kind = "home" } } })
	assert(g.presses[#g.presses] == oldButton)
	assert(#g.focuses == 0 and #g.alerts == 0, "detached old pane must not be focused")

	local h = fixture()
	h:selectBot(2)
	setBotName(h, 2, "Beta Bot")
	local _, dupButton = h:addSidebarItem(516, "Target")
	dupButton.onPress = function()
		h:showItemDetail(516, "Target")
		h.addChild(h.pane, h.node("AXGroup", {
			AXDOMClassList = { "@container/item-pane", "flex" },
			AXFrame = { x = 1100, y = 300, w = 450, h = 300 },
		}))
	end
	local task3 = startItemLookup(h)
	finishItemLookup(h, task3, { { number = 516, chat = { kind = "home" } } })
	assert(h.presses[#h.presses] == dupButton)
	assert(#h.focuses == 0 and #h.alerts == 0, "ambiguous panes must skip focus")

	local k = fixture()
	k:selectBot(2)
	setBotName(k, 2, "Beta Bot")
	local _, botChangeButton = k:addSidebarItem(516, "Target")
	botChangeButton.onPress = function()
		k:showItemDetail(516, "Target")
		setBotName(k, 2, "Other Bot")
	end
	local task4 = startItemLookup(k)
	finishItemLookup(k, task4, { { number = 516, chat = { kind = "home" } } })
	assert(#k.focuses == 0 and #k.alerts == 0, "changed Bot must skip focus")
	f:teardown()
	g:teardown()
	h:teardown()
	k:teardown()
end)

test("item detail heading ignores AXHelp and hidden decoy headings", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	local back = f:showItemDetail(400, "Other")
	f.addChild(f.pane, f.node("AXHeading", {
		AXTitle = "#516 Hidden", AXHidden = true,
		AXFrame = { x = 1140, y = 200, w = 300, h = 20 },
	}))
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(f.presses[#f.presses] == back and #f.focuses == 0,
		"hidden heading must not focus another item detail")

	local g = fixture()
	g:selectBot(2)
	setBotName(g, 2, "Beta Bot")
	local back2 = g:showItemDetail(400, "Other")
	g.detailHeading.attrs.AXHelp = "#516 Target"
	local task2 = startItemLookup(g)
	finishItemLookup(g, task2, { { number = 516, chat = { kind = "home" } } })
	assert(g.presses[#g.presses] == back2 and #g.focuses == 0,
		"AXHelp must not establish a heading match")

	local h = fixture()
	h:selectBot(2)
	setBotName(h, 2, "Beta Bot")
	local _, button = h:addSidebarItem(516, "Target")
	button.onPress = function()
		h:showItemDetail(516, "Target")
		h.detailHeading.attrs.AXTitle = "#516 Target"
		h.detailHeading.attrs.AXDescription = "#516 Target"
		h.detailHeading.attrs.AXHelp = "#400 Decoy"
	end
	local task3 = startItemLookup(h)
	finishItemLookup(h, task3, { { number = 516, chat = { kind = "home" } } })
	assert(#h.focuses == 1 and h.focuses[1] == h.pane,
		"trusted visible title/description must match and ignore AXHelp")

	local k = fixture()
	k:selectBot(2)
	setBotName(k, 2, "Beta Bot")
	local _, conflictButton = k:addSidebarItem(516, "Target")
	conflictButton.onPress = function()
		k:showItemDetail(516, "Target")
		k.detailHeading.attrs.AXTitle = "#516 Target"
		k.detailHeading.attrs.AXDescription = "#400 Other"
	end
	local task4 = startItemLookup(k)
	finishItemLookup(k, task4, { { number = 516, chat = { kind = "home" } } })
	assert(#k.focuses == 0, "conflicting trusted labels must not match")
	f:teardown()
	g:teardown()
	h:teardown()
	k:teardown()
end)

test("main composer focus rejects AXModal and AXApplicationDialog at scan and write", function()
	local function assertBlocked(addCandidate, mutateFocus)
		local f = fixture()
		addCandidate(f)
		if mutateFocus then mutateFocus(f) end
		local context = f.realBots.helpers.foregroundWindow()
		assert(context)
		assert(f.module.findMainChatComposer(context) == nil)
		assert(f.focusChatCallback(context) == false and #f.focuses == 0)
		f:teardown()
	end
	assertBlocked(function(f)
		local modal = f.addChild(f.appRoot, f.node("AXGroup", { AXModal = true }))
		addMainChatComposer(f, modal)
	end)
	assertBlocked(function(f)
		local modal = f.addChild(f.appRoot, f.node("AXGroup", { AXSubrole = "AXApplicationDialog" }))
		addMainChatComposer(f, modal)
	end)
	assertBlocked(function(f)
		addMainChatComposer(f, f.appRoot)
	end, function(f)
		local modal = f.node("AXGroup", { AXModal = true })
		f.axApp.attrs.AXFocusedUIElement = f.node("AXTextArea", { AXParent = modal })
	end)
	assertBlocked(function(f)
		addMainChatComposer(f, f.appRoot)
	end, function(f)
		local modal = f.node("AXGroup", { AXSubrole = "AXApplicationDialog" })
		f.axApp.attrs.AXFocusedUIElement = f.node("AXTextArea", { AXParent = modal })
	end)
	assertBlocked(function(f)
		local modal = f.addChild(f.appRoot, f.node("AXGroup", { AXSubrole = "AXApplicationAlertDialog" }))
		addMainChatComposer(f, modal)
	end)
	assertBlocked(function(f)
		addMainChatComposer(f, f.appRoot)
	end, function(f)
		local modal = f.node("AXGroup", { AXSubrole = "AXApplicationAlertDialog" })
		f.axApp.attrs.AXFocusedUIElement = f.node("AXTextArea", { AXParent = modal })
	end)
end)

test("main composer focus uses one full confirmation and fast sync checks before writing", function()
	local f = fixture()
	local composer = addMainChatComposer(f, f.appRoot)
	local context = f.realBots.helpers.foregroundWindow()
	local confirmCalls, syncCalls = 0, 0
	assert(f.focusChatCallback(context, function()
		confirmCalls = confirmCalls + 1
		return true
	end, function()
		syncCalls = syncCalls + 1
		return false
	end) == false)
	assert(confirmCalls == 1 and syncCalls >= 1)
	assert(#f.focuses == 0, "sync confirmation loss must skip AXFocused")
	assert(f.axApp.attrs.AXFocusedUIElement ~= composer)

	local failed = fixture()
	addMainChatComposer(failed, failed.appRoot)
	local failedContext = failed.realBots.helpers.foregroundWindow()
	local failedConfirmCalls = 0
	assert(failed.focusChatCallback(failedContext, function()
		failedConfirmCalls = failedConfirmCalls + 1
		return false
	end, function() return true end) == false)
	assert(failedConfirmCalls == 1 and #failed.focuses == 0)

	local okFixture = fixture()
	local composer = addMainChatComposer(okFixture, okFixture.appRoot)
	local context = okFixture.realBots.helpers.foregroundWindow()
	local confirmCalls = 0
	local syncCalls = 0
	assert(okFixture.focusChatCallback(context, function()
		confirmCalls = confirmCalls + 1
		return true
	end, function()
		syncCalls = syncCalls + 1
		return true
	end) == true)
	assert(#okFixture.focuses == 1 and okFixture.focuses[1] == composer)
	assert(confirmCalls == 1 and syncCalls >= 1)
	f:teardown()
	failed:teardown()
	okFixture:teardown()
end)

test("main composer focus rejects zero-area, out-of-window and uneditable boxes", function()
	local function rejected(build)
		local f = fixture()
		build(f)
		local context = f.realBots.helpers.foregroundWindow()
		assert(f.module.findMainChatComposer(context) == nil)
		assert(f.focusChatCallback(context) == false and #f.focuses == 0)
		f:teardown()
	end
	rejected(function(f)
		addMainChatComposer(f, f.appRoot, { AXFrame = { x = 320, y = 600, w = 0, h = 120 } })
	end)
	rejected(function(f)
		addMainChatComposer(f, f.appRoot, { AXFrame = { x = 320, y = 600, w = 120, h = 0 } })
	end)
	rejected(function(f)
		addMainChatComposer(f, f.appRoot, { AXFrame = { x = 5000, y = 600, w = 120, h = 40 } })
	end)
	rejected(function(f)
		f.addChild(f.appRoot, f.node("AXTextArea", { AXEnabled = true }))
	end)
	rejected(function(f)
		addMainChatComposer(f, f.appRoot, { AXReadOnly = true })
	end)
	rejected(function(f)
		addMainChatComposer(f, f.appRoot, { AXEnabled = false })
	end)
	rejected(function(f)
		addMainChatComposer(f, f.appRoot, { AXEditable = false })
	end)
	rejected(function(f)
		local sidebar = f.addChild(f.appRoot, f.node("AXGroup", {
			AXDOMClassList = { "worktree-sidebar-scrollbar" },
		}))
		addMainChatComposer(f, sidebar)
	end)
	rejected(function(f)
		local settings = f.addChild(f.appRoot, f.node("AXGroup", {
			AXDOMClassList = { "@container/settings-view" },
		}))
		addMainChatComposer(f, settings)
	end)
end)

test("main composer focus rechecks editability before writing", function()
	local f = fixture()
	local composer = addMainChatComposer(f, f.appRoot)
	local context = f.realBots.helpers.foregroundWindow()
	local original = composer.attributeValue
	local readonlyReads = 0
	composer.attributeValue = function(self, key)
		if key == "AXReadOnly" then
			readonlyReads = readonlyReads + 1
			if readonlyReads >= 2 then return true end
		end
		return original(self, key)
	end
	assert(f.focusChatCallback(context) == false and #f.focuses == 0)
	assert(readonlyReads >= 2)
	f:teardown()
end)

test("main composer focus rejects scans where the last AX read crosses the deadline", function()
	local f = fixture()
	local composer = addMainChatComposer(f, f.appRoot)
	local original = composer.attributeValue
	composer.attributeValue = function(self, key)
		local value = original(self, key)
		if key == "AXChildren" then f.clockNs = f.clockNs + 300e6 end
		return value
	end
	local context = f.realBots.helpers.foregroundWindow()
	assert(f.module.findMainChatComposer(context) == nil)
	assert(f.focusChatCallback(context) == false and #f.focuses == 0)
	f:teardown()
end)

test("main composer focus requires final sync confirmation and scan-end stability", function()
	local f = fixture()
	local composer = addMainChatComposer(f, f.appRoot)
	local context = f.realBots.helpers.foregroundWindow()
	local syncCalls = 0
	assert(f.focusChatCallback(context, function() return true end, function()
		syncCalls = syncCalls + 1
		return false
	end) == false)
	assert(#f.focuses == 0 and syncCalls >= 1)
	assert(f.axApp.attrs.AXFocusedUIElement ~= composer)

	local f2 = fixture()
	local composer2 = addMainChatComposer(f2, f2.appRoot)
	local context2 = f2.realBots.helpers.foregroundWindow()
	local original2 = composer2.attributeValue
	local mutated2 = false
	composer2.attributeValue = function(self, key)
		local value = original2(self, key)
		if key == "AXChildren" and not mutated2 then
			mutated2 = true
			f2.orca._front = false
		end
		return value
	end
	assert(f2.focusChatCallback(context2) == false and #f2.focuses == 0 and mutated2)

	local f3 = fixture()
	local composer3 = addMainChatComposer(f3, f3.appRoot)
	local context3 = f3.realBots.helpers.foregroundWindow()
	local original3 = composer3.attributeValue
	local editableReads = 0
	composer3.attributeValue = function(self, key)
		local value = original3(self, key)
		if key == "AXEditable" then
			editableReads = editableReads + 1
			if editableReads == 2 then
				local modal = f3.node("AXGroup", { AXModal = true })
				f3.axApp.attrs.AXFocusedUIElement = f3.node("AXTextArea", { AXParent = modal })
			end
		end
		return value
	end
	assert(f3.focusChatCallback(context3) == false and #f3.focuses == 0 and editableReads >= 2)

	local f4 = fixture()
	local composer4 = addMainChatComposer(f4, f4.appRoot)
	local context4 = f4.realBots.helpers.foregroundWindow()
	assert(f4.focusChatCallback(context4, function() return true end, function() return true end) == true)
	assert(#f4.focuses == 1 and f4.focuses[1] == composer4)
	f:teardown()
	f2:teardown()
	f3:teardown()
	f4:teardown()
end)

test("item detail unknown geometry or hidden pane stays open without pressing Home", function()
	local function runCase(mutate, label)
		local f = fixture()
		f:selectBot(2)
		setBotName(f, 2, "Beta Bot")
		f:showItemDetail(516, "Target")
		mutate(f)
		local task = startItemLookup(f)
		finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
		assert(#f.presses == 0, label)
		assert(#f.focuses == 0 and #f.alerts == 0 and #f:activeTimers() == 0, label)
		f:teardown()
	end
	runCase(function(f) f.detailHeading.attrs.AXFrame = nil end, "missing heading frame")
	runCase(function(f) f.pane.attrs.AXHidden = true end, "hidden pane")
	runCase(function(f) f.pane.attrs.AXFrame = { x = 1100, y = 66, w = 0, h = 600 } end, "zero-area pane")
end)

test("item heading lookup ignores out-of-window and out-of-pane headings", function()
	local function runCase(headingFrame, label)
		local f = fixture()
		f:selectBot(2)
		setBotName(f, 2, "Beta Bot")
		local back = f:showItemDetail(400, "Other")
		f.addChild(f.pane, f.node("AXHeading", {
			AXTitle = "#516 Decoy", AXFrame = headingFrame,
		}))
		local task = startItemLookup(f)
		finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
		assert(f.presses[#f.presses] == back, label)
		assert(#f.focuses == 0 and #f.alerts == 0, label)
		f:teardown()
	end
	runCase({ x = 3000, y = 40, w = 200, h = 20 }, "out-of-window heading must not match")
	runCase({ x = 200, y = 100, w = 200, h = 20 }, "out-of-pane heading must not match")
end)

test("item detail pre-write recheck catches Bot, tab and pane changes during heading reads", function()
	local function runCase(mutate, label)
		local f = fixture()
		f:selectBot(2)
		setBotName(f, 2, "Beta Bot")
		f:showItemDetail(516, "Target")
		local original = f.detailHeading.attributeValue
		local mutated = false
		f.detailHeading.attributeValue = function(self, key)
			local value = original(self, key)
			if key == "AXTitle" and not mutated then
				mutated = true
				mutate(f)
			end
			return value
		end
		local task = startItemLookup(f)
		finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
		assert(mutated, label)
		assert(#f.focuses == 0 and #f.alerts == 0 and #f.presses == 0, label)
		f:teardown()
	end
	runCase(function(f) setBotName(f, 2, "Other Bot") end, "Bot change during heading read")
	runCase(function(f)
		local classes = f.tabs.home.attrs.AXDOMClassList
		for index = #classes, 1, -1 do
			if classes[index] == "bg-pill-active-bg" then table.remove(classes, index) end
		end
	end, "Home tab deactivation during heading read")
	runCase(function(f)
		local children = f.rightSidebar.attrs.AXChildren
		for index = #children, 1, -1 do
			if children[index] == f.pane then table.remove(children, index) end
		end
	end, "pane detachment during heading read")
end)

test("item focus errors are isolated from a successful open", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	f:showItemDetail(516, "Target")
	f.detailHeading.readError = "AXTitle"
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(#f.alerts == 0 and #f.presses == 0 and #f.focuses == 0 and #f:activeTimers() == 0)

	local g = fixture()
	g:selectBot(2)
	setBotName(g, 2, "Beta Bot")
	local _, button = g:addSidebarItem(516, "Target")
	button.onPress = function()
		g:showItemDetail(516, "Target")
		g.tabs.home.readError = "AXParent"
	end
	local task2 = startItemLookup(g)
	finishItemLookup(g, task2, { { number = 516, chat = { kind = "home" } } })
	assert(g.presses[#g.presses] == button and #g.presses == 1)
	assert(#g.alerts == 0 and #g.focuses == 0 and #g:activeTimers() == 0)

	local h = fixture()
	h:selectBot(2)
	setBotName(h, 2, "Beta Bot")
	local _, buttonH = h:addSidebarItem(516, "Target")
	buttonH.onPress = function()
		h:showItemDetail(516, "Target")
		h.detailHeading.readError = "AXTitle"
	end
	local task3 = startItemLookup(h)
	finishItemLookup(h, task3, { { number = 516, chat = { kind = "home" } } })
	assert(h.presses[#h.presses] == buttonH and #h.presses == 1)
	assert(#h.alerts == 0 and #h.focuses == 0 and #h:activeTimers() == 0)
	f:teardown()
	g:teardown()
	h:teardown()
end)

test("item focus aborts when heading title read crosses the focus deadline", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	f:showItemDetail(516, "Target")
	local original = f.detailHeading.attributeValue
	f.detailHeading.attributeValue = function(self, key)
		local value = original(self, key)
		if key == "AXTitle" then f.clockNs = f.clockNs + 700e6 end
		return value
	end
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(#f.focuses == 0 and #f.alerts == 0 and #f.presses == 0 and #f:activeTimers() == 0)
	f:teardown()
end)

test("item detail heading skips sticky Activity headings above the item title", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	f:showItemDetail(555, "Target")
	f.detailHeading.attrs.AXFrame = { x = 1130, y = 106, w = 350, h = 42 }
	f.addChild(f.pane, f.node("AXHeading", {
		AXTitle = "Activity",
		AXFrame = { x = 1130, y = 102, w = 350, h = 1 },
	}))
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 555, chat = { kind = "home" } } })
	assert(#f.presses == 0)
	assert(#f.focuses == 1 and f.focuses[1] == f.pane)
	assert(f.axApp.attrs.AXFocusedUIElement == f.pane)
	assert(#f.alerts == 0 and #f:activeTimers() == 0)

	local g = fixture()
	g:selectBot(2)
	setBotName(g, 2, "Beta Bot")
	local back = g:showItemDetail(555, "Target")
	g.detailHeading.attrs.AXFrame = { x = 1130, y = 106, w = 350, h = 42 }
	g.addChild(g.pane, g.node("AXHeading", {
		AXTitle = "Activity",
		AXFrame = { x = 1130, y = 102, w = 350, h = 1 },
	}))
	local task2 = startItemLookup(g)
	finishItemLookup(g, task2, { { number = 516, chat = { kind = "home" } } })
	assert(#g.presses == 1 and g.presses[1] == back, "sticky heading must not hide a different item title")
	assert(#g.focuses == 0 and #g.alerts == 0)
	f:teardown()
	g:teardown()
end)

test("item focus uses an independent budget after slow pre-scans", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	f:showItemDetail(516, "Target")
	local original = f.detailHeading.attributeValue
	f.detailHeading.attributeValue = function(self, key)
		local value = original(self, key)
		if key == "AXTitle" then f.clockNs = f.clockNs + 245e6 end
		return value
	end
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(f.clockNs > 250e6, "test must exhaust the discovery budget")
	assert(#f.presses == 0)
	assert(#f.focuses == 1 and f.focuses[1] == f.pane)
	assert(f.axApp.attrs.AXFocusedUIElement == f.pane)
	assert(#f.alerts == 0 and #f:activeTimers() == 0)
	f:teardown()
end)

test("item focus is not swallowed when discovery classification returns unknown", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	f:showItemDetail(516, "Target")
	local original = f.pane.attributeValue
	local frameReads = 0
	f.pane.attributeValue = function(self, key)
		local value = original(self, key)
		if key == "AXFrame" then
			frameReads = frameReads + 1
			if frameReads == 2 then f.clockNs = f.clockNs + 245e6 end
		end
		return value
	end
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(f.clockNs > 250e6, "test must exhaust the discovery budget")
	assert(#f.presses == 0)
	assert(#f.focuses == 1 and f.focuses[1] == f.pane)
	assert(f.axApp.attrs.AXFocusedUIElement == f.pane)
	assert(#f.alerts == 0 and #f:activeTimers() == 0)
	f:teardown()
end)

test("main composer focus requires positive editability evidence", function()
	local function rejected(build)
		local f = fixture()
		build(f)
		local context = f.realBots.helpers.foregroundWindow()
		assert(f.module.findMainChatComposer(context) == nil)
		assert(f.focusChatCallback(context) == false and #f.focuses == 0)
		f:teardown()
	end
	rejected(function(f)
		f.addChild(f.appRoot, f.node("AXTextArea", {
			AXEnabled = true, AXFrame = { x = 320, y = 600, w = 640, h = 120 },
		}))
	end)
	rejected(function(f)
		local node = f.addChild(f.appRoot, f.node("AXTextArea", {
			AXEnabled = true, AXFrame = { x = 320, y = 600, w = 640, h = 120 }, AXValue = "text",
		}))
		node.isAttributeSettable = function() return false end
	end)
	rejected(function(f)
		addMainChatComposer(f, f.appRoot, { AXEditable = false })
	end)
	rejected(function(f)
		addMainChatComposer(f, f.appRoot, { AXEditable = false, AXValue = "text" })
	end)
	local f = fixture()
	local composer = f.addChild(f.appRoot, f.node("AXTextArea", {
		AXEnabled = true, AXFrame = { x = 320, y = 600, w = 640, h = 120 }, AXValue = "",
	}))
	local context = f.realBots.helpers.foregroundWindow()
	assert(f.module.findMainChatComposer(context) == composer)
	assert(f.focusChatCallback(context) == true and #f.focuses == 1 and f.focuses[1] == composer)
	f:teardown()
end)

test("main composer focus fails closed when any candidate read throws", function()
	for _, key in ipairs({ "AXFrame", "AXParent" }) do
		local f = fixture()
		addMainChatComposer(f, f.appRoot)
		local bad = addMainChatComposer(f, f.appRoot)
		bad.readError = key
		local context = f.realBots.helpers.foregroundWindow()
		assert(f.module.findMainChatComposer(context) == nil, key)
		assert(f.focusChatCallback(context) == false and #f.focuses == 0, key)
		f:teardown()
	end
end)

test("main composer focus aborts when the final AXEditable read crosses the deadline", function()
	local f = fixture()
	local composer = addMainChatComposer(f, f.appRoot)
	local context = f.realBots.helpers.foregroundWindow()
	local original = composer.attributeValue
	local editableReads = 0
	composer.attributeValue = function(self, key)
		local value = original(self, key)
		if key == "AXEditable" then
			editableReads = editableReads + 1
			if editableReads == 1 then f.clockNs = f.clockNs + 300e6 end
		end
		return value
	end
	assert(f.focusChatCallback(context) == false and #f.focuses == 0 and editableReads >= 1)
	f:teardown()
end)

test("main composer focus survives realistic full confirmation and scan latency", function()
	local f = fixture()
	local composer = addMainChatComposer(f, f.appRoot)
	local context = f.realBots.helpers.foregroundWindow()
	local original = composer.attributeValue
	local scanDelayed = false
	composer.attributeValue = function(self, key)
		local value = original(self, key)
		if key == "AXRole" and not scanDelayed then
			scanDelayed = true
			f.clockNs = f.clockNs + 155e6
		end
		return value
	end
	local confirmCalls, syncCalls = 0, 0
	local ok = f.focusChatCallback(context, function()
		confirmCalls = confirmCalls + 1
		f.clockNs = f.clockNs + 180e6
		return true
	end, function()
		syncCalls = syncCalls + 1
		f.clockNs = f.clockNs + 0.37e6
		return true
	end)
	assert(scanDelayed, "test must exercise the 155ms scan")
	assert(ok == true)
	assert(confirmCalls == 1 and syncCalls >= 1)
	assert(#f.focuses == 1 and f.focuses[1] == composer)
	assert(f.axApp.attrs.AXFocusedUIElement == composer)
	assert(f.clockNs < 800e6)
	f:teardown()
end)

test("focus verification polls for asynchronous AXFocusedUIElement updates", function()
	local f = fixture()
	f.hs.timer.usleep = function(microseconds)
		f.clockNs = f.clockNs + microseconds * 1000
	end
	local composer = addMainChatComposer(f, f.appRoot)
	local context = f.realBots.helpers.foregroundWindow()
	f.axApp.attrs.AXFocusedUIElement = f.appRoot
	local readyAt = nil
	composer.setAttributeValue = function(self, attribute, value)
		assert(attribute == "AXFocused" and value == true)
		f.focuses[#f.focuses + 1] = self
		readyAt = f.clockNs + 5e6
		return self
	end
	local originalAppAttr = f.axApp.attributeValue
	f.axApp.attributeValue = function(self, key)
		if key == "AXFocusedUIElement" and readyAt and f.clockNs >= readyAt then
			self.attrs.AXFocusedUIElement = composer
			readyAt = nil
		end
		return originalAppAttr(self, key)
	end
	assert(f.focusChatCallback(context) == true)
	assert(#f.focuses == 1 and f.focuses[1] == composer)
	assert(f.axApp.attrs.AXFocusedUIElement == composer)
	assert(f.clockNs >= 5e6)

	local slow = fixture()
	slow.hs.timer.usleep = function(microseconds)
		slow.clockNs = slow.clockNs + microseconds * 1000
	end
	addMainChatComposer(slow, slow.appRoot)
	slow.axApp.attrs.AXFocusedUIElement = slow.appRoot
	local slowComposer = slow.appRoot.attrs.AXChildren[#slow.appRoot.attrs.AXChildren]
	slowComposer.setAttributeValue = function(self)
		slow.focuses[#slow.focuses + 1] = self
		return self
	end
	local slowContext = slow.realBots.helpers.foregroundWindow()
	assert(slow.focusChatCallback(slowContext) == false)
	assert(#slow.focuses == 1)
	assert(slow.clockNs >= 60e6 and slow.clockNs < 150e6)
	f:teardown()
	slow:teardown()
end)

test("init is idempotent and re-init after stop creates a fresh hotkey set", function()
	local f = fixture()
	f.module.init()
	assert(#f.hotkeys == 7, "double init must not duplicate hotkeys")
	assert(#f.taps == 0, "init must not install an event tap")
	f.hs.shutdownCallback()
	f.moduleInitialized = false
	for index = 1, 7 do assert(f.hotkeys[index].deleted) end
	f.module.init()
	f.moduleInitialized = true
	assert(#f.hotkeys == 14)
	assert(f.hotkeys[8].enabled)
	f.hs.shutdownCallback()
	f.moduleInitialized = false
	for index = 8, 14 do assert(f.hotkeys[index].deleted) end
	assert(#f.taps == 0)
	package.loaded["orca_bots"] = nil
end)


test("activate item retries only focus when the target detail pane appears asynchronously", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	local _, button = f:addSidebarItem(516, "Target")
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(#f.presses == 1 and f.presses[1] == button)
	assert(#f.focuses == 0, "pane is not rendered yet")
	local timer = f:activeTimers()[1]
	assert(timer and timer.delay == 0.15, "focus retry timer must be scheduled")
	f:showItemDetail(516, "Target")
	timer.stopped = true
	timer.callback()
	assert(#f.presses == 1, "focus retry must never press the item row again")
	assert(#f.focuses == 1 and f.focuses[1] == f.pane, "retry must focus the async detail pane")
	assert(#f:activeTimers() == 0)
	-- The shortcut is released while the optional focus retry is pending.
	local g = fixture()
	g:selectBot(2)
	setBotName(g, 2, "Beta Bot")
	local _, buttonG = g:addSidebarItem(516, "Target")
	local taskG = startItemLookup(g)
	finishItemLookup(g, taskG, { { number = 516, chat = { kind = "home" } } })
	assert(#g.timers >= 1 and g:activeTimers()[1].delay == 0.15)
	local nextTask = startItemLookup(g)
	assert(nextTask ~= nil, "focus retry must not keep item_busy")
	assert(buttonG ~= nil)
	g:teardown()
	f:teardown()
end)

test("activate item rejects a reused item row before delivery", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	local _, button = f:addSidebarItem(516, "Target")
	button.actionNames = function()
		button.attrs.AXTitle = "#999 Other"
		return { "AXPress" }
	end
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	assert(#f.presses == 0, "reused row must not be pressed")
	assert(#f.alerts == 1 and f.alerts[1]:find("失败", 1, true), f.alerts[#f.alerts])
	f:teardown()
end)

test("multi-selected Bot rows fail closed instead of choosing the first", function()
	local f = fixture()
	f:selectBot(2)
	f.botRows[1].attrs.AXDOMClassList = { "group/row-end", "worktree-sidebar-card-hover" }
	f.botRows[1].attrs.AXSelected = true
	local ok, reason = f.module.perform("toggle_bot_chats")
	assert(ok == false and reason == "ambiguous_active_bot", tostring(reason))
	assert(#f.presses == 0)
	local okItem, itemReason = f.module.perform("activate_item")
	assert(okItem == false and itemReason == "ambiguous_active_bot", tostring(itemReason))
	assert(#f.tasks == 0)
	f:teardown()
end)

test("deep remote host markers fail closed instead of falling back to local", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	local parent = f.botRows[2]
	for _ = 1, 17 do
		local wrapper = f.node("AXGroup", { AXDOMClassList = { "wrapper" } })
		f.addChild(parent, wrapper)
		parent = wrapper
	end
	f.addChild(parent, f.node("AXImage", {
		AXTitle = "Runs on remote-host-a",
		AXDescription = "Runs on remote-host-a",
	}))
	local ok, reason = f.module.perform("activate_item")
	assert(ok == false and reason == "scan_depth", tostring(reason))
	assert(#f.tasks == 0)
	f:teardown()
end)

test("section and chat press paths honor the scan deadline", function()
	for _, action in ipairs({ "toggle_bots_section", "toggle_bot_chats" }) do
		local f = fixture({ readCostNs = 100e3 })
		f:selectBot(2)
		local target = action == "toggle_bots_section" and f.sectionButtons.bots
			or f.botRows[2].foldButton
		target.actionNames = function() f.clockNs = f.clockNs + 260e6; return { "AXPress" } end
		local ok, reason = f.module.perform(action)
		assert(ok == false and reason == "scan_timeout", action .. ": " .. tostring(reason))
		assert(#f.presses == 0 and #f.events == 0, action .. " must not deliver after timeout")
		f:teardown()
	end
end)

local function finishLateRedirect(f, task)
	assert(task.running and tempPathExists(task.stdoutPath) and tempPathExists(task.stderrPath))
	for _, path in ipairs({ task.stdoutPath, task.stderrPath }) do
		local output = assert(io.open(path, "wb"))
		assert(output:write("late output"))
		assert(output:close())
	end
	task:finishTermination()
	local timer = assert(f:activeTimers()[1])
	timer.stopped = true
	timer.callback()
	assertTempOutputsRemoved(task, "late redirect")
	assert(#f:activeTimers() == 0)
end

test("cleanup polling survives 100 attempts without blocking waitUntilExit", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	f:addSidebarItem(516, "Target")
	local task = startItemLookup(f)
	f.deferTerminate = true
	f:setGuard(false)
	task.waitUntilExit = function() error("polling must not call blocking waitUntilExit") end
	assert(task.running and task.stdoutPath)
	for _ = 1, 130 do
		local timer = f:activeTimers()[1]
		if not timer then break end
		timer.stopped = true
		timer.callback()
	end
	assert(#f:activeTimers() == 1, "live process must stay tracked")
	assert((task.waitUntilExitCount or 0) == 0, "non-blocking cleanup must not wait")
	finishLateRedirect(f, task)
	f:teardown()
end)

test("timer creation failure releases item busy state", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	f:addSidebarItem(516, "Target")
	f.timerCreateErrorDelay = 15
	assert(f.module.perform("activate_item"))
	local bad = f:lastTask()
	assert(f.alerts[#f.alerts]:find("无法创建查询超时定时器", 1, true), f.alerts[#f.alerts])
	assert(bad.terminated and bad.cleared)
	f.timerCreateErrorDelay = nil
	local retry = startItemLookup(f)
	assert(retry ~= nil and retry.started)
	f:teardown()
end)

test("Orca error redaction handles multiline credentials and 8 KiB unbroken words", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	f:addSidebarItem(516, "Target")
	local key = "tok" .. "en"
	local quote = string.char(34)
	local cases = {
		'payload ' .. key .. '=' .. quote .. 'line-one\nline-two-secret' .. quote .. ' tail',
		'upstream \27[31mBearer\27[0m ansi-secret-value failed',
		'bad flag --token cli-secret-value ignored',
	}
	for index, stderr in ipairs(cases) do
		local task = startItemLookup(f)
		f:finishTask(task, 5, "", stderr)
		local alert = f.alerts[#f.alerts]
		assert(alert:find("[REDACTED]", 1, true), alert)
		for _, leaked in ipairs({ "line-two-secret", "ansi-secret-value", "cli-secret-value" }) do
			assert(not alert:find(leaked, 1, true), index .. " leaked " .. leaked .. ": " .. alert)
		end
		assert(not alert:find("\27", 1, true), alert)
		f:showItemList()
		f:addSidebarItem(516, "Target")
	end
	local perf = fixture()
	perf:selectBot(2)
	setBotName(perf, 2, "Beta Bot")
	perf:addSidebarItem(516, "Target")
	local task = startItemLookup(perf)
	local started = os.clock()
	perf:finishTask(task, 6, "", string.rep("a", 8192))
	local elapsed = os.clock() - started
	assert(elapsed < 0.2, string.format("8 KiB word redaction took %.3fs", elapsed))
	assert(perf.alerts[#perf.alerts]:find("退出码 6", 1, true))
	perf:teardown()
	f:teardown()
end)


test("module stop cleans pending outputs without blocking waitUntilExit", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Bot A")
	f:addSidebarItem(516, "Target")
	local task = startItemLookup(f)
	f.deferTerminate = true
	task.waitUntilExit = function() error("stop must not call blocking waitUntilExit") end
	f.module.stop()
	f.moduleInitialized = false
	assert(task.terminated)
	assert((task.waitUntilExitCount or 0) == 0)
	finishLateRedirect(f, task)
	f:teardown()
end)

test("JSON error.message redaction handles cross-line credentials", function()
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
		local f = fixture()
		f:selectBot(2)
		setBotName(f, 2, "Beta Bot")
		f:addSidebarItem(516, "Target")
		local task = startItemLookup(f)
		f:finishTask(task, 1, { ok = false, error = { message = detail } }, "")
		local alert = f.alerts[#f.alerts]
		assert(alert:find("[REDACTED]", 1, true), index .. ": " .. alert)
		assert(not alert:find("JSON_SECRET_MARKER", 1, true), index .. " leaked: " .. alert)
		assert(not alert:find("\27", 1, true), index .. " leaked ANSI: " .. alert)
		f:teardown()
	end
end)

test("item mouse fallback stays within budget with 50 leading chats", function()
	local f = fixture({ readCostNs = 50e3 })
	f:selectBot(nil)
	for index = 1, 2 do f.botRows[index].foldButton.attrs.AXTitle = "Fold Bot " .. index end
	for index = 1, 50 do addBotChat(f, 1, { title = "Leading " .. index }) end
	addBotChat(f, 2, { active = true })
	setBotName(f, 2, "Beta Bot")
	local _, button = f:addSidebarItem(516, "Target")
	button.actions = { "AXShowMenu" }
	f.hitElement = button
	local task = startItemLookup(f)
	local start, delivered = f.clockNs
	button.onPress = function() delivered = f.clockNs - start end
	f.clickElement = button
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	print(("50 leading chats, mouse delivery %.2f ms, callback %.2f ms (virtual AX clock)"):format(
		(delivered or 0) / 1e6, (f.clockNs - start) / 1e6))
	assert(#f.events == 2 and #f.presses == 0 and #f.alerts == 0, f.alerts[1])
	assert(delivered and delivered < 170e6)
	f:teardown()
end)

test("item delivery rejects changes during the final Bot read", function()
	for _, action in ipairs({ "AXPress", "AXShowMenu" }) do
		for _, mode in ipairs({ "Bot", "item", "covered", "focus", "detached", "host" }) do
			local f = fixture()
			f:selectBot(2)
			setBotName(f, 2, "Beta Bot")
			local _, button = f:addSidebarItem(516, "Target")
			local armed, changed, reads = false, false, 0
			local lastRead = action == "AXPress" and 2 or 3
			button.actionNames = function() armed = true; return { action } end
			f.hitOverride = function()
				if changed and mode == "covered" then return f.unrelatedButton end
				return button
			end
			local fold = f.botRows[2].foldButton
			local original = fold.attributeValue
			function fold:attributeValue(key)
				local value = original(self, key)
				if armed and key == "AXChildren" then reads = reads + 1 end
				if reads == lastRead and not changed then
					changed = true
					if mode == "Bot" then f:selectBot(1)
					elseif mode == "item" then button.attrs.AXTitle = "#999 Other"
					elseif mode == "focus" then f.orca._front = false
					elseif mode == "detached" then removeRightSidebarPane(f)
					elseif mode == "host" then addBotHost(f, 2, "other-host") end
				end
				return value
			end
			local task = startItemLookup(f)
			finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
			assert(changed, mode)
			assert(#f.presses == 0 and #f.events == 0, action .. " " .. mode)
			f:teardown()
		end
	end
end)

test("item AXPress rechecks focus, Bot and deadline after last AXTitle read", function()
	local mutations = {
		{ name = "focus loss", apply = function(f) f.orca._front = false end,
			reason = "AX 查询超时" },
		{ name = "Bot switch", apply = function(f) f:selectBot(1) end,
			reason = "AX 查询超时" },
	}
	for _, case in ipairs(mutations) do
		local f = fixture()
		f:selectBot(2)
		setBotName(f, 2, "Beta Bot")
		local _, button = f:addSidebarItem(516, "Target")
		local originalAttr = button.attributeValue
		local armed, mutated = false, false
		local originalActions = button.actionNames
		button.actionNames = function(self)
			armed = true
			return originalActions(self)
		end
		button.attributeValue = function(self, key)
			local value = originalAttr(self, key)
			if key == "AXTitle" and armed and not mutated then
				mutated = true
				case.apply(f)
			end
			return value
		end
		local task = startItemLookup(f)
		finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
		assert(mutated, case.name .. " mutation must run during AXTitle read")
		assert(#f.presses == 0 and #f.events == 0, case.name .. " must abort before AXPress")
		assert(f.alerts[#f.alerts]:find("失败", 1, true), f.alerts[#f.alerts])
		f:teardown()
	end

	local deadlineF = fixture()
	deadlineF:selectBot(2)
	setBotName(deadlineF, 2, "Beta Bot")
	local _, deadlineButton = deadlineF:addSidebarItem(516, "Target")
	local originalDeathAttr = deadlineButton.attributeValue
	local armedDeadline, mutatedDeadline = false, false
	deadlineButton.actionNames = function(self)
		armedDeadline = true
		return { "AXPress" }
	end
	deadlineButton.attributeValue = function(self, key)
		local value = originalDeathAttr(self, key)
		if key == "AXTitle" and armedDeadline and not mutatedDeadline then
			mutatedDeadline = true
			deadlineF.clockNs = deadlineF.clockNs + 260e6
		end
		return value
	end
	local deadlineTask = startItemLookup(deadlineF)
	finishItemLookup(deadlineF, deadlineTask, { { number = 516, chat = { kind = "home" } } })
	assert(mutatedDeadline)
	assert(#deadlineF.presses == 0 and #deadlineF.events == 0, "deadline must abort AXPress")
	assert(deadlineF.alerts[#deadlineF.alerts]:find("超时", 1, true), deadlineF.alerts[#deadlineF.alerts])
	deadlineF:teardown()
end)

test("item click fallback rechecks reused row identity and deadline before delivery", function()
	for _, mode in ipairs({ "title", "deadline" }) do
		local f = fixture()
		f:selectBot(2)
		setBotName(f, 2, "Beta Bot")
		local _, button = f:addSidebarItem(516, "Target")
		button.actions = { "AXShowMenu" }
		local originalAttr = button.attributeValue
		local mutated = false
		button.attributeValue = function(self, key)
			local value = originalAttr(self, key)
			if key == "AXTitle" and not mutated then
				mutated = true
				if mode == "title" then
					self.attrs.AXTitle = "#999 Other"
				else
					f.clockNs = f.clockNs + 260e6
				end
			end
			return value
		end
		local task = startItemLookup(f)
		finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
		assert(mutated, mode .. " mutation must occur during AXTitle read")
		assert(#f.presses == 0 and #f.events == 0, mode .. " must abort before mouse delivery")
		f:teardown()
	end
end)

test("cross-list multi-select and expanded-chat conflicts fail closed", function()
	local cross = fixture()
	cross:selectBot(2)
	local secondList = cross.addChild(cross.window.ax, cross.node("AXGroup", {
		AXDOMClassList = { "bot-sidebar-scrollbar", "relative" },
		AXFrame = { x = 360, y = 150, w = 300, h = 200 },
	}))
	cross.addChild(secondList, cross.node("AXGroup", {
		AXDOMClassList = { "group/row-end" },
		AXSelected = true,
		AXEnabled = true,
		AXFrame = { x = 360, y = 150, w = 300, h = 48 },
		AXChildren = { cross.node("AXStaticText", { AXValue = "Other Bot" }) },
	}))
	local okToggle, toggleReason = cross.module.perform("toggle_bot_chats")
	assert(okToggle == false and toggleReason == "ambiguous_bot_lists", tostring(toggleReason))
	local okItem, itemReason = cross.module.perform("activate_item")
	assert(okItem == false and itemReason == "ambiguous_bot_lists", tostring(itemReason))
	assert(#cross.presses == 0 and #cross.tasks == 0)
	cross:teardown()

	local conflict = fixture()
	conflict:selectBot(nil)
	conflict.botRows[1].foldButton.attrs.AXTitle = "Fold Bot 1"
	conflict.botRows[2].foldButton.attrs.AXTitle = "Unfold Bot 2"
	conflict.botRows[3].foldButton.attrs.AXTitle = "Unfold Bot 3"
	addBotChat(conflict, 2, { active = true })
	local okChats, chatsReason = conflict.module.perform("toggle_bot_chats")
	assert(okChats == false and chatsReason == "ambiguous_active_bot", tostring(chatsReason))
	assert(#conflict.presses == 0)
	conflict:teardown()
end)

test("later navigation and composer focus cancel old detail focus retry", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	f:addSidebarItem(516, "Target")
	local task = startItemLookup(f)
	finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
	local oldTimer = f:activeTimers()[1]
	assert(oldTimer and oldTimer.delay == 0.15)
	assert(f.module.perform("open_bot_home"))
	assert(oldTimer.stopped, "new Home navigation must cancel old detail focus retry")
	oldTimer.callback()
	assert(#f.focuses == 0, "cancelled detail focus retry must not focus")
	f:teardown()

	local g = fixture()
	g:selectBot(2)
	setBotName(g, 2, "Beta Bot")
	g:addSidebarItem(516, "Target")
	local taskG = startItemLookup(g)
	finishItemLookup(g, taskG, { { number = 516, chat = { kind = "home" } } })
	local oldFocusTimer = g:activeTimers()[1]
	assert(oldFocusTimer and oldFocusTimer.delay == 0.15)
	g.focusChatCallback({})
	assert(oldFocusTimer.stopped, "composer focus must cancel old detail focus retry")
	oldFocusTimer.callback()
	assert(#g.focuses == 0)
	g:teardown()
end)

test("manual input focus cancels a pending detail retry even during heading reads", function()
	for _, mode in ipairs({ "composer", "field", "during", "already focused" }) do
		local f = fixture()
		f:selectBot(2)
		setBotName(f, 2, "Beta Bot")
		f:addSidebarItem(516, "Target")
		local input = f.node(mode == "field" and "AXTextField" or "AXTextArea")
		local function focusInput() f.axApp.attrs.AXFocusedUIElement = input end
		if mode == "already focused" then focusInput() end
		local task = startItemLookup(f)
		finishItemLookup(f, task, { { number = 516, chat = { kind = "home" } } })
		f:showItemDetail(516, "Target")
		if mode == "during" then
			local read = f.detailHeading.attributeValue
			function f.detailHeading:attributeValue(key)
				if key == "AXTitle" then focusInput() end
				return read(self, key)
			end
		else
			focusInput()
		end
		if mode ~= "already focused" then
			local timer = assert(f:activeTimers()[1])
			timer.stopped = true
			timer.callback()
		end
		assert(f.axApp.attrs.AXFocusedUIElement == input and #f.focuses == 0, mode)
		assert(#f:activeTimers() == 0 and #f.presses == 1 and #f.alerts == 0, mode)
		f:teardown()
	end
end)

test("8 KiB hyphen runs redact in linear time", function()
	local f = fixture()
	f:selectBot(2)
	setBotName(f, 2, "Beta Bot")
	f:addSidebarItem(516, "Target")
	local task = startItemLookup(f)
	local started = os.clock()
	f:finishTask(task, 6, "", string.rep("-", 8192))
	local elapsed = os.clock() - started
	assert(f.alerts[#f.alerts]:find("退出码 6", 1, true), f.alerts[#f.alerts])
	print(("8 KiB hyphens %.3f ms CPU"):format(elapsed * 1000))
	assert(elapsed < 0.2, string.format("8 KiB hyphen stderr took %.3fs", elapsed))
	f:teardown()
end)

print(("%d Orca key shortcut tests passed"):format(passed))

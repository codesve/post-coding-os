-- Run from the L2-hammerspoon directory: lua tests/test_cheatsheet.lua
local source = "hammerspoon/cheatsheet.lua"
local passed, failed = 0, 0

local rexGuideFixture = table.concat({
	"# Rex shortcuts",
	"| before | ignored |",
	"## 日常键位",
	"| 按键 | Rex 中的操作 |",
	"| :--- | ---: |",
	"| 前缀 `\\|` / `%` | 分屏 `left\\|right` |",
	"| ``Ctrl+A`` | 中文 English 搜索 |",
	"| `Ctrl+\\` | 按布局顺序选择前一个 Rex 窗格 |",
	"| `Ctrl+H/J/K/L` | 切换窗格 |",
	"| `Ctrl+A > [` | 复制 |",
	"## 后续小节",
	"| 键 | 描述 |",
	"|---|---|",
	"| ignored | Legacy tmux entry |",
}, "\n")

local karabinerFixture = {
	profiles = {
		{
			complex_modifications = {
				rules = {
					{
						description = "Open app layer",
						manipulators = {
							{
								description = "Open Test App",
								from = { key_code = "a" },
								conditions = { { type = "variable_if", name = "open_app", value = 1 } },
								to = { { shell_command = "open -g 'hammerspoon://app?name=Test%20App'" } },
							},
							{
								description = "Hammerspoon: toggle-cheatsheet",
								from = { key_code = "slash" },
								conditions = { { type = "variable_if", name = "open_app_sublayer_h", value = 1 } },
								to = { { shell_command = "open -g 'hammerspoon://toggle-cheatsheet'" } },
							},
						},
					},
				},
			},
		},
	},
}
local neovimFixture = table.concat({
	'keymap("n", "<leader>ff", "", { action = "workbench.action.quickOpen" })',
	'keymap("n", "<leader>sg", "", { action = "workbench.action.findInFiles" })',
}, "\n")

local function readFixture(relative)
	if relative == "sources/rex-guide.md" then return rexGuideFixture end
	if relative == "sources/neovim-keymaps.lua" then return neovimFixture end
	return nil
end

local function environment(options)
	options = options or {}
	local root = "/fixture/settings"
	local env = { opened = {}, events = {}, englishSwitches = 0 }
	local function record(kind, value)
		table.insert(env.events, { kind = kind, value = value })
	end
	local function read(path)
		if options.missingSources then return nil end
		local prefix = root .. "/"
		if path:sub(1, #prefix) ~= prefix then return nil end
		local relative = path:sub(#prefix + 1)
		local content = readFixture(relative)
		if not content then return nil end
		return content
	end
	local mockHs = {
		configdir = options.configdir or root,
		application = {
			frontmostApplication = function()
				if options.frontmostBundleId == nil then return nil end
				local app = { _bundle = options.frontmostBundleId }
				function app:bundleID() return self._bundle end
				return app
			end,
		},
		fs = {
			pathToAbsolute = function(path) return path end,
		},
		json = { decode = function(raw)
			assert(type(raw) == "string" and raw == "fixture-karabiner", "expected Karabiner fixture JSON")
			return karabinerFixture
		end },
		chooser = { new = function(callback)
			local chooser = { visible = false, callback = callback }
			function chooser:choices(choices) self.items = choices end
			function chooser:queryChangedCallback(changed) self.changed = changed end
			function chooser:rows() end
			function chooser:width() end
			function chooser:bgDark() end
			function chooser:isVisible() return self.visible end
			function chooser:show() self.visible = true end
			function chooser:hide() self.visible = false end
			env.chooser = chooser
			return chooser
		end },
		urlevent = { openURL = function(url) record("url", url) end },
		eventtap = { keyStroke = function(mods, key, _, targetApp)
			record("keystroke", table.concat(mods, "+") .. "+" .. key)
			env.events[#env.events].targetBundle = targetApp and targetApp._bundle or nil
		end },
		task = { new = function(command, _, args)
			assert(command == "/usr/bin/open")
			return { start = function() record("open_path", args[1]) end }
		end },
		alert = { show = function(message) record("alert", message) end },
	}
	local mockIo = { open = function(path, mode)
		table.insert(env.opened, path)
		local prefix = root .. "/"
		assert(path:sub(1, #prefix) == prefix, "wrong config root: " .. path)
		local relative = path:sub(#prefix + 1)
		if relative == "sources/karabiner.json" and not options.missingSources then
			return { read = function() return "fixture-karabiner" end, close = function() end }
		end
		local content = read(path)
		if content then
			return { read = function() return content end, close = function() end }
		end
		return nil
	end }
	local sandbox = setmetatable({
		hs = mockHs,
		io = mockIo,
		require = function(name)
			if name == "input_source" then
				return { switchToEnglish = function() env.englishSwitches = env.englishSwitches + 1 end }
			elseif name == "window" then
				return { focusApp = function(app) record("launch", app) end }
			elseif name == "orca_keys" then
				return { perform = function(action) record("orca_key", action); return true end }
			elseif name == "orca_bots" then
				return {
					newChat = function() record("orca_new_chat", "newChat"); return true, "confirming" end,
					select = function(index, callback)
						record("orca_select", tostring(index))
						if options.orcaSelectFailure then
							if callback then callback(options.orcaSelectFailure) end
							return false, options.orcaSelectFailure
						end
						return true, "verifying"
					end,
				}
			end
			error("unexpected module: " .. name)
		end,
	}, { __index = _G })
	env.module = assert(loadfile(source, "t", sandbox))()
	env.module.toggle()
	function env.choices(query)
		if query ~= nil then env.chooser.changed(query) end
		local choices = {}
		for _, choice in ipairs(env.chooser.items) do
			if not choice.isRunTop then table.insert(choices, choice) end
		end
		return choices
	end
	return env
end

local function findChoice(choices, app, key, desc)
	for _, choice in ipairs(choices) do
		local item = choice.item
		if item.app == app and (not key or item.key == key) and (not desc or item.desc == desc) then
			return choice
		end
	end
end

local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed = passed + 1
		print("PASS " .. name)
	else
		failed = failed + 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end

test("toggle renders every fixture guide row with plain keys and descriptions", function()
	local env = environment()
	local choices = env.choices("group:rex")
	assert(#choices == 5, "fixture guide and chooser entry counts differ")
	local finding = assert(findChoice(choices, "Rex", "Ctrl+A > | / %", "分屏 left|right"))
	assert(finding.text == "Ctrl+A > | / %  ->  分屏 left|right")
	assert(finding.subText == "[Rex/Core] Rex")
	assert(env.chooser.visible and env.englishSwitches == 1)
	assert(env.module.generateChoices == nil, "test must not require a new production API")
end)

test("escaped pipe is displayed literally and Ctrl+backslash is preserved", function()
	local choices = environment().choices("group:rex")
	assert(findChoice(choices, "Rex", "Ctrl+A > | / %", "分屏 left|right"))
	assert(findChoice(choices, "Rex", "Ctrl+\\", "按布局顺序选择前一个 Rex 窗格"))
end)

test("Markdown headers and separators are ignored and later sections are excluded", function()
	local choices = environment().choices("group:rex")
	assert(#choices == 5)
	assert(not findChoice(choices, "Rex", "ignored", "Legacy tmux entry"))
end)

test("Rex search supports English and Chinese aliases", function()
	local env = environment()
	for _, query in ipairs({ "rex", "ReX", "terminal", "终端", "session", "会话", "pane", "窗格" }) do
		local choices = env.choices("group:rex " .. query)
		assert(#choices == 5, "alias misses Rex rows: " .. query)
	end
	for _, query in ipairs({ "Rex 复制", "Rex copy", "Rex clipboard" }) do
		assert(findChoice(env.choices(query), "Rex", "Ctrl+A > ["))
	end
	assert(findChoice(env.choices("group:rex control"), "Rex", "Ctrl+H/J/K/L"))
	env.choices("terminal")
	assert(env.chooser.items[1].isRunTop, "normal search must keep the Run Top Result action")
end)

test("choices and searches contain no legacy terminal entries", function()
	local env = environment()
	for _, choice in ipairs(env.choices()) do
		local text = (choice.text .. " " .. choice.subText):lower()
		for _, old in ipairs({ "tmux", "tpm", "resurrect" }) do
			assert(not text:find(old, 1, true), "legacy entry: " .. choice.text)
		end
	end
	for _, query in ipairs({ "tmux", "TPM", "resurrect" }) do
		assert(#env.choices(query) == 0, "legacy search still matches: " .. query)
	end
end)

test("Neovim navigation explains the Rex boundary", function()
	local choices = environment().choices("group:neovim 边界")
	assert(findChoice(choices, "Neovim", "Ctrl-h/j/k/l", "切换 NeoVim 分屏，到边界后切换 Rex 窗格"))
end)

test("source lookup reads only from the configured directory", function()
	local env = environment()
	assert(#env.choices("group:rex") == 5)
	for _, path in ipairs(env.opened) do
		assert(path:sub(1, 20) == "/fixture/settings/so", "unexpected source path: " .. path)
	end
end)

test("missing sources still retains built-in shortcuts", function()
	local env = environment({ missingSources = true })
	assert(#env.choices("group:rex") == 0)
	assert(findChoice(env.choices("group:karabiner"), "Karabiner", "Space-h/j/k/l"))
	assert(findChoice(env.choices("group:macos"), "macOS", "Cmd-space", "Spotlight"))
	assert(findChoice(env.choices("group:vimium"), "Vimium", "f"))
end)

test("application launch, keystroke and folder actions are preserved", function()
	local env = environment()
	local function select(query, app, key, desc)
		env.chooser.callback(assert(findChoice(env.choices(query), app, key, desc)))
	end
	select("Spotlight", "macOS", "Cmd-space")
	select("Open Documents", "macOS", "Cmd-Shift-O (Finder)")
	assert(#env.events == 2)
	assert(env.events[1].kind == "keystroke" and env.events[1].value == "cmd+space")
	assert(env.events[2].kind == "open_path" and env.events[2].value == (os.getenv("HOME") or "~") .. "/Documents")
end)


test("Orca shortcut catalog includes new Bot and Hammerspoon fallback entries", function()
	local env = environment()
	local choices = env.choices("group:orca")
	assert(findChoice(choices, "Orca", "Cmd-Opt-n"))
	assert(findChoice(choices, "Orca", "Cmd-Ctrl-o",
		"打开当前 Bot 的待办 Item（优先 Needs you，组内优先 Home 会话，再按列表顺序；Hammerspoon）"))
	for _, key in ipairs({ "Cmd-Ctrl-b", "Cmd-Ctrl-p", "Cmd-Ctrl-t", "Cmd-Ctrl-e",
		"Cmd-Ctrl-o", "Cmd-Ctrl-h", "Cmd-Ctrl-," }) do
		assert(findChoice(choices, "Orca", key), "missing Orca fallback: " .. key)
	end
	assert(findChoice(env.choices("group:orca hammerspoon"), "Orca", "Cmd-Ctrl-h"))
end)

test("Orca fallback actions dispatch only while Orca is frontmost", function()
	local env = environment({ frontmostBundleId = "com.stablyai.orca" })
	local function select(query, app, key)
		env.chooser.callback(assert(findChoice(env.choices(query), app, key)))
	end
	select("Cmd-Ctrl-h", "Orca", "Cmd-Ctrl-h")
	assert(env.events[1].kind == "orca_key" and env.events[1].value == "open_bot_home")
	select("Cmd-Ctrl-o", "Orca", "Cmd-Ctrl-o")
	assert(env.events[2].kind == "orca_key" and env.events[2].value == "activate_item")
	select("Cmd-Opt-n", "Orca", "Cmd-Opt-n")
	assert(env.events[3].kind == "orca_new_chat")
	select("Cmd-1 Orca", "Orca", "Cmd-1")
	local foundSelect = false
	for _, item in ipairs(env.events) do
		if item.kind == "orca_select" and item.value == "1" then foundSelect = true end
	end
	assert(foundSelect, "Orca bot number shortcut must delegate to orca_bots.select")

	local blocked = environment({ frontmostBundleId = "com.example.other" })
	local function selectBlocked(query, app, key)
		blocked.chooser.callback(assert(findChoice(blocked.choices(query), app, key)))
	end
	selectBlocked("Cmd-Ctrl-h", "Orca", "Cmd-Ctrl-h")
	selectBlocked("Cmd-Opt-n", "Orca", "Cmd-Opt-n")
	assert(#blocked.events == 2 and blocked.events[1].kind == "alert" and blocked.events[2].kind == "alert")
end)

print(string.format("%d passed, %d failed", passed, failed))
os.exit(failed == 0 and 0 or 1)

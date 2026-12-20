-- Ctrl+A remains the prefix; Rex owns all sessions, tabs and panes.
local terminal = "com.superlogical.terminal"

local function checked(result, err)
  if err then error(err, 0) end
  return result
end

local function current_directory()
  local process = checked(rex.block.call(terminal, "process", {}))
  return process.foreground and process.foreground.cwd
    or process.child and process.child.cwd or process.home
end

local function shell_here()
  return rex.layout.block{
    flavor = "com.superlogical.terminal.shell",
    options = { cwd = current_directory() },
  }
end

rex.action{
  name = "new_tab_here",
  title = "New Tab in Current Directory",
  run = function() return checked(rex.session.new_window{ layout = shell_here(), focus = true }) end,
}
for name, direction in pairs({ right = "horizontal", down = "vertical" }) do
  local axis = direction
  rex.action{
    name = "split_" .. name .. "_here",
    title = "Split " .. name .. " in Current Directory",
    run = function(ctx)
      return checked(rex.session.new_split{
        anchor_id = ctx.block_id, direction = axis, side = "after",
        ratio = 0.5, layout = shell_here(), focus = true,
      })
    end,
  }
end

local function directory_label()
  local cwd = current_directory()
  if not cwd then error("The focused terminal has no working directory", 0) end
  local git = rex.exec({ "git", "-C", cwd, "rev-parse", "--show-toplevel" })
  local path = git and git.ok and git.stdout:gsub("%s+$", "") or cwd
  return path:gsub("/+$", ""):match("([^/]+)$") or "root"
end

rex.action{
  name = "rename_session_from_directory",
  title = "Rename Session from Directory",
  run = function()
    return checked(rex.session.set_label{ label = directory_label() })
  end,
}

rex.action{
  name = "rename_tab_from_directory",
  title = "Rename Tab from Directory",
  run = function()
    local view = checked(rex.session.view{})
    return checked(rex.session.set_window_label{
      window_id = view.active_window_id,
      label = directory_label(),
    })
  end,
}

local prefix = "ctrl+a>"
rex.action{
  name = "copy_mode",
  title = "Open Copy Snapshot",
  run = require("copy_mode").open,
}
rex.bind(prefix .. "ctrl+a", "pane.send_key", { key = "ctrl+a" })
rex.bind(prefix .. "shift+n", "session.new")
rex.bind(prefix .. "s", "session.switch")
rex.bind(prefix .. "shift+s", "session.switch")
rex.bind(prefix .. "space", "session.switch")
rex.bind(prefix .. "n", "session.next")
rex.bind(prefix .. "p", "session.previous")
rex.bind(prefix .. "ctrl+n", "client.tab.next")
rex.bind(prefix .. "ctrl+p", "client.tab.previous")
rex.bind(prefix .. "shift+r", "rename_session_from_directory")
rex.bind(prefix .. "shift+4", "session.rename") -- $
rex.bind(prefix .. "shift+w", "rename_tab_from_directory")
rex.bind(prefix .. ",", "client.tab.rename")
rex.bind(prefix .. "shift+t", "pane.rename")
rex.bind(prefix .. "c", "new_tab_here")
rex.bind(prefix .. "shift+1", "pane.move_to_new_tab") -- !
rex.bind(prefix .. "o", "pane.focus_next")
rex.bind(prefix .. "shift+\\", "split_right_here") -- |
rex.bind(prefix .. "shift+5", "split_right_here") -- %
rex.bind(prefix .. "-", "split_down_here")
rex.bind(prefix .. "shift+'", "split_down_here") -- "
rex.bind(prefix .. "m", "pane.zoom")
rex.bind(prefix .. "z", "pane.zoom")
rex.bind(prefix .. "r", "client.config.reload")
rex.bind(prefix .. "ctrl+t", "client.sidebar.toggle")
rex.bind(prefix .. "ctrl+l", "pane.send_key", { key = "ctrl+l" })
rex.bind(prefix .. "[", "pane.copy_mode.enter")
rex.bind(prefix .. "]", "pane.paste")
rex.bind(prefix .. "/", "client.find.open")
rex.bind(prefix .. "=", "pane.balance")
rex.bind(prefix .. "shift+e", "pane.balance")
-- Require confirmation even for panes the client does not consider busy.
rex.bind(prefix .. "x>y", "pane.close")
rex.bind(prefix .. "shift+7>y", "client.tab.close") -- & then y
for index = 1, 9 do
  rex.bind(prefix .. index, "client.tab.goto", { index = index })
end

-- Preserve application keys in editors and TUIs. NeoVim forwards navigation
-- at its split edges through config.rex_navigation instead of using Tmux.
local function application_handles_keys()
  local process = rex.block.call(terminal, "process", {})
  if not process then return true end -- do not swallow keys on inspection failure
  local foreground = process.foreground or process.child or {}
  local name = (foreground.name or ""):match("([^/]+)$") or ""
  if name:match("n?vim") or name:match("^g?view$") or name == "fzf"
    or name == "claude" or name == "codex" or name == "agy"
    or name == "antigravity" or name == "gemini"
    or name:match("^python%d?%.?%d*$") or name == "node" then
    return true
  end
  local modes = rex.block.call(terminal, "modes", {})
  return not modes or modes.screen == "alternate"
end

for key, direction in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  local dir = direction
  rex.bind(prefix .. dir, "pane.focus", { direction = dir })
  rex.bind(prefix .. key, "pane.resize", { direction = dir, amount = 5 })
  rex.bind("ctrl+" .. key, function()
    if application_handles_keys() then return false end
    checked(rex.session.focus_direction{ direction = dir, wrap = false })
    return true
  end)
  local resize = "resize_" .. dir
  rex.action{
    name = resize,
    title = "Resize Pane " .. dir,
    run = function() rex.client.queue("pane.resize", { direction = dir, amount = 5 }) end,
  }
  rex.bind("ctrl+" .. dir, function()
    if application_handles_keys() then return false end
    checked(rex.invoke(resize))
    return true
  end)
end
-- Rex has previous-in-layout navigation, not Tmux's last-active-pane toggle.
rex.bind("ctrl+\\", "pane.focus_previous")

-- Rex exposes scrollback capture, but no keyboard selection cursor API.
-- Use a temporary, read-only NeoVim viewer inside a native floating layer.
local M = {}
local terminal = "com.superlogical.terminal"
-- Rex's module loader reports only a relative chunk name to debug.getinfo.
local config = os.getenv("REX_CONFIG")
local base = os.getenv("XDG_CONFIG_HOME")
if not base or base == "" then base = os.getenv("HOME") .. "/.config" end
local directory = config and config ~= "" and (config:match("^(.+)/[^/]+$") or ".") or base .. "/rex"

local function checked(result, err)
  if not result then error(err or "Rex request failed", 0) end
  return result
end

function M.open(ctx)
  local temp = checked(rex.exec({ "mktemp", "-d", "/tmp/rex-copy.XXXXXXXX" }))
  if not temp.ok then error("Cannot create the copy snapshot directory: " .. temp.stderr, 0) end
  local folder = temp.stdout:gsub("%s+$", "")
  local snapshot = folder .. "/snapshot.txt"
  local file
  local ok, result = pcall(function()
    local view = checked(rex.session.view{})
    local window
    for _, candidate in ipairs(view.windows or {}) do
      for _, layer in ipairs(candidate.layers or {}) do
        for _, block in ipairs(layer.blocks or {}) do
          if block.block_id == ctx.block_id then window = candidate.window_id end
        end
      end
    end
    if not window then error("The source terminal is not in a window", 0) end
    local content = checked(rex.block.call(terminal, "format", {
      block_id = ctx.block_id, format = "text", trim = true, unwrap = true, max_bytes = 983040,
    }))
    file = checked(io.open(snapshot, "wb"))
    checked(file:write(content.content))
    if content.id then
      local offset = #content.content
      while true do
        local part = checked(rex.block.call(terminal, "blob_read", {
          block_id = ctx.block_id, id = content.id, offset = offset, max_bytes = 983040,
        }))
        checked(file:write(part.data))
        offset = offset + #part.data
        if part.eof then break end
        if #part.data == 0 then error("Rex returned an empty scrollback chunk", 0) end
      end
    end
    checked(file:close())
    file = nil
    return checked(rex.session.new_layer{
      window_id = window, bounds = { 0, 0, 1, 1 }, focus = true,
      layout = rex.layout.block{
        flavor = "com.superlogical.terminal.shell", label = "Copy Mode",
        options = {
          command = { "nvim", "--noplugin", "-n", "-i", "NONE", "-R", "-u", directory .. "/copy_view.lua", snapshot },
          exit = { on_completion = true },
        },
      },
    })
  end)
  if not ok then
    if file then file:close() end
    os.remove(snapshot)
    os.remove(folder)
    error(result, 0)
  end
  return result
end

return M

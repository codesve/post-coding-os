local M = {}
local directions = { h = "left", j = "down", k = "up", l = "right" }

function M.navigate(key)
  local before = vim.api.nvim_get_current_win()
  vim.cmd("wincmd " .. key)
  if vim.api.nvim_get_current_win() ~= before then return end
  if not vim.env.REX_SESSION or not vim.env.REX_BLOCK then return end

  -- Match this terminal's server and executable, even after shell PATH changes.
  local executable = vim.env.REX_BIN_DIR and (vim.env.REX_BIN_DIR .. "/rex") or "rex"
  local result = vim.system({ executable, "focus", "-s", vim.env.REX_SESSION, directions[key] },
    { text = true }):wait(2000)
  if result.code ~= 0 then
    vim.notify("Rex navigation: " .. (result.stderr or "command failed"), vim.log.levels.WARN)
  end
end

function M.setup()
  for key, direction in pairs(directions) do
    local move = key
    vim.keymap.set("n", "<C-" .. move .. ">", function() M.navigate(move) end,
      { desc = "Navigate " .. direction .. " across NeoVim and Rex" })
  end
end

return M

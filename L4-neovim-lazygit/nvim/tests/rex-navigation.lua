-- Run from the archive root: nvim --headless -u NONE -l nvim/tests/rex-navigation.lua
local root = vim.fn.getcwd()
-- Isolate module lookup from any user Neovim runtimepath so the archive copy is loaded.
vim.o.runtimepath = root .. "/nvim"
package.path = root .. "/nvim/lua/?.lua;" .. package.path
local calls = {}
vim.env.REX_SESSION = "session:test"
vim.env.REX_BLOCK = "block:test"
vim.env.REX_BIN_DIR = "/test/rex/bin"
vim.system = function(argv)
  calls[#calls + 1] = argv
  return { wait = function() return { code = 0, stderr = "" } end }
end

-- Load the active keymap entry point in an isolated headless Neovim. REX_SESSION
-- must make config.keymaps call config.rex_navigation.setup(), and maparg must
-- report all four real edge mappings rather than trusting source text.
require("config.keymaps")
local expected_directions = {
  ["<C-h>"] = "left",
  ["<C-j>"] = "down",
  ["<C-k>"] = "up",
  ["<C-l>"] = "right",
}
for key, direction in pairs(expected_directions) do
  local mapping = vim.fn.maparg(key, "n", false, true)
  assert(type(mapping) == "table" and mapping.desc and mapping.desc:find(direction),
    "missing active Rex edge keymap: " .. key)
end

local navigation = require("config.rex_navigation")
vim.cmd("vsplit")
vim.cmd("wincmd h")
local left = vim.api.nvim_get_current_win()
navigation.navigate("l")
assert(vim.api.nvim_get_current_win() ~= left, "must move inside NeoVim first")
assert(#calls == 0, "must not call Rex for an internal split")
navigation.navigate("l")
assert(#calls == 1, "must call Rex at the edge")
assert(vim.deep_equal(calls[1], { "/test/rex/bin/rex", "focus", "-s", "session:test", "right" }))
navigation.navigate("h")
assert(vim.api.nvim_get_current_win() == left)
navigation.navigate("h")
assert(calls[2][5] == "left")
vim.env.REX_SESSION = nil
navigation.navigate("h")
assert(#calls == 2, "must not invoke a backend outside Rex")
print("NeoVim Rex edge navigation and maparg assertions: passed")
vim.cmd("qa!")

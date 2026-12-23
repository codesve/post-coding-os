-- Manual full LazyVim startup check. Kept out of verify.sh: it needs installed LazyVim plugins and REX_SESSION.
-- In offline temporary retests the assertions printed passed while VimLeavePre saw exit value 0, but the process
-- intermittently exited 1; the cause is unknown and there is no evidence yet attributing it to a VimLeavePre event.
-- Unresolved and not counted as a stable pass.
-- Headless startup has no UIEnter: explicitly trigger LazyVim's keymap loading.
local ok, err = pcall(function()
  assert(vim.env.REX_SESSION and vim.env.REX_SESSION ~= "", "run this test with a Rex test environment")
  vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy" })
  local map = vim.fn.maparg("<C-h>", "n", false, true)
  assert(map.desc and map.desc:find("Rex"), "LazyVim overwrote the Rex navigation mapping")
  assert(not require("lazy.core.config").plugins["vim-tmux-navigator"], "Tmux navigator is enabled inside Rex")
end)
if not ok then
  io.stderr:write(tostring(err) .. "\n")
  vim.cmd("cquit 1")
else
  print("Full LazyVim Rex setup: passed")
  vim.cmd("qa!")
end

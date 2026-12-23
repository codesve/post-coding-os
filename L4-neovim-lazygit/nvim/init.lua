if vim.g.vscode then
  -- VSCode extension
  require("config.vscode_keymaps")
else
  -- ordinary Neovim
  -- bootstrap lazy.nvim, LazyVim and your plugins
  require("config.lazy")
end

vim.opt["clipboard"] = "unnamedplus"

-- Switch back to the ABC input source when leaving Insert mode or changing buffers.
-- The live setup hardcodes the Homebrew path; this archive resolves im-select from PATH.
local im_select = vim.fn.exepath("im-select")
if im_select ~= "" then
  vim.api.nvim_create_autocmd({ "InsertLeave", "BufCreate", "BufEnter", "BufLeave" }, {
    pattern = { "*" },
    callback = function()
      vim.system({ im_select, "com.apple.keylayout.ABC" }):wait(200)
    end,
  })
end

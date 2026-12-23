-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here

local augroup = vim.api.nvim_create_augroup("GlowPreview", { clear = true })

-- Core refresh helper: find the terminal window with filetype glowpreview and reload silently
local function reload_preview(filepath)
  local wins = vim.api.nvim_list_wins()
  local preview_win = nil
  for _, win in ipairs(wins) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.bo[buf].filetype == "glowpreview" then
      preview_win = win
      break
    end
  end

  if preview_win then
    local current_win = vim.api.nvim_get_current_win()
    -- Temporarily focus the preview window to regenerate the terminal
    vim.api.nvim_set_current_win(preview_win)
    local old_buf = vim.api.nvim_get_current_buf()

    local escaped_path = vim.fn.shellescape(filepath)
    -- tail -f /dev/null keeps the terminal command blocking forever, so Neovim never prints [Command was successful]
    vim.cmd("terminal clear && glow " .. escaped_path .. " && tail -f /dev/null")

    local new_buf = vim.api.nvim_get_current_buf()
    vim.bo[new_buf].filetype = "glowpreview"
    vim.bo[new_buf].bufhidden = "wipe"

    pcall(vim.api.nvim_buf_delete, old_buf, { force = true })
    -- Return to the editing window
    vim.api.nvim_set_current_win(current_win)
  end
end

-- Two-column Glow live preview inside the terminal for Markdown (toggle with one key)
vim.keymap.set("n", "<leader>mp", function()
  local filepath = vim.api.nvim_buf_get_name(0)
  if filepath == "" or vim.bo.filetype ~= "markdown" then
    print("Markdown Preview: Please open a saved Markdown file first!")
    return
  end

  local wins = vim.api.nvim_list_wins()
  local preview_win = nil
  for _, win in ipairs(wins) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.bo[buf].filetype == "glowpreview" then
      preview_win = win
      break
    end
  end

  if preview_win then
    local preview_buf = vim.api.nvim_win_get_buf(preview_win)
    vim.api.nvim_win_close(preview_win, true)
    pcall(vim.api.nvim_buf_delete, preview_buf, { force = true })
    print("Glow Preview Closed")
  else
    local escaped_path = vim.fn.shellescape(filepath)
    vim.cmd("vsplit")
    -- First launch: force blocking with tail -f /dev/null
    vim.cmd("terminal clear && glow " .. escaped_path .. " && tail -f /dev/null")

    local term_buf = vim.api.nvim_get_current_buf()
    vim.bo[term_buf].filetype = "glowpreview"
    vim.bo[term_buf].bufhidden = "wipe"

    vim.cmd("wincmd h") -- Move focus back to the editor on the left
    print("Glow Preview Opened")
  end
end, { desc = "Markdown Glow Split Preview Toggle" })

-- Refresh on save
vim.api.nvim_create_autocmd("BufWritePost", {
  pattern = "*.md",
  callback = function()
    local filepath = vim.api.nvim_buf_get_name(0)
    reload_preview(filepath)
  end,
  group = augroup,
})

-- User keymaps load after LazyVim defaults, so Rex edge navigation wins.
if vim.env.REX_SESSION and vim.env.REX_SESSION ~= "" then
  require("config.rex_navigation").setup()
end

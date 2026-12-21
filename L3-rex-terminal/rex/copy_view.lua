-- Standalone viewer: never load the user's editing plugins or write a session.
vim.opt.modeline = false
vim.opt.exrc = false
vim.opt.swapfile = false
vim.opt.backup = false
vim.opt.writebackup = false
vim.opt.undofile = false
vim.opt.shadafile = "NONE"
vim.opt.number = false
vim.opt.relativenumber = false
vim.opt.signcolumn = "no"
vim.opt.wrap = false
vim.opt.laststatus = 2
vim.opt.showmode = true
vim.opt.mouse = ""
vim.opt.statusline = " COPY | h/j/k/l move | v/V select | y copy | / search | q quit "

local function remove_snapshot()
  local path = vim.fn.argv(0)
  if type(path) == "string" and path:match("^/tmp/rex%-copy%.[^/]+/snapshot%.txt$") then
    os.remove(path)
    vim.fn.delete(vim.fn.fnamemodify(path, ":h"), "d")
  end
end

function _G.RexCopyYank()
  local result = vim.system({ "/usr/bin/pbcopy" }, { stdin = vim.fn.getreg("z"), text = true }):wait(2000)
  if result.code ~= 0 then
    vim.notify("Copy failed: " .. (result.stderr or "clipboard unavailable"), vim.log.levels.ERROR)
    return
  end
  vim.cmd("qa!")
end

vim.keymap.set("x", "y", '"zy<Cmd>lua RexCopyYank()<CR>', { silent = true })
vim.keymap.set("n", "q", "<Cmd>qa!<CR>", { silent = true })
vim.keymap.set("n", "<Esc>", "<Cmd>qa!<CR>", { silent = true })
vim.keymap.set("x", "q", "<Esc><Cmd>qa!<CR>", { silent = true })

vim.api.nvim_create_autocmd("VimEnter", {
  once = true,
  callback = function()
    remove_snapshot()
    vim.bo.buftype = "nofile"
    vim.bo.bufhidden = "wipe"
    vim.bo.modifiable = false
    vim.cmd("normal! G0")
  end,
})
vim.api.nvim_create_autocmd("VimLeavePre", { once = true, callback = remove_snapshot })

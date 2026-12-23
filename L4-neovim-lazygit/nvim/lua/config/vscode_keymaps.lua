local keymap = vim.keymap.set
local opts = { noremap = true, silent = true }

-- remap leader key
keymap("n", "<Space>", "", opts)
vim.g.mapleader = " "
vim.g.maplocalleader = " "

-- removes highlighting after escaping vim search
keymap("n", "<Esc>", "<Esc>:noh<CR>", opts)
keymap({"n", "v"}, "<leader>h", "<Esc>:noh<CR>")

keymap({"n", "v"}, "<leader>f", "<cmd>lua require('vscode').action('workbench.action.quickOpen')<CR>")
keymap({"n", "v"}, "<leader>w", "<cmd>lua require('vscode').action('workbench.action.files.save')<CR>")
keymap({"n", "v"}, "<leader>c", "<cmd>lua require('vscode').action('workbench.action.closeActiveEditor')<CR>")
keymap({"n", "v"}, "<leader>t", "<cmd>lua require('vscode').action('workbench.action.terminal.toggleTerminal')<CR>")
keymap({"n", "v"}, "<leader>e", "<cmd>lua require('vscode').action('workbench.view.explorer')<CR>")
-- lsp
keymap({"n", "v"}, "<leader>lf", "<cmd>lua require('vscode').action('editor.action.formatDocument')<CR>")
keymap({"n", "v"}, "<leader>ls", "<cmd>lua require('vscode').action('workbench.action.gotoSymbol')<CR>")
keymap({"n", "v"}, "<leader>lr", "<cmd>lua require('vscode').action('editor.action.rename')<CR>")
keymap({"n", "v"}, "<leader>/", "<cmd>lua require('vscode').action('editor.action.commentLine')<CR>")
-- Error navigation
keymap({"n", "v"}, "<leader>lj", "<cmd>lua require('vscode').action('editor.action.marker.next')<CR>")
keymap({"n", "v"}, "<leader>lk", "<cmd>lua require('vscode').action('editor.action.marker.prev')<CR>")
-- Change navigation
keymap({"n", "v"}, "<leader>gj", "<cmd>lua require('vscode').action('editor.action.dirtydiff.next')<CR>")
keymap({"n", "v"}, "<leader>gk", "<cmd>lua require('vscode').action('editor.action.dirtydiff.prev')<CR>")
-- lazygit
keymap({"n", "v"}, "<leader>gg", "<cmd>lua require('vscode').action('lazygit-vscode.toggle')<CR>")
-- Tabs
keymap({"n", "v"}, "<leader>bn", "<cmd>lua require('vscode').action('workbench.action.nextEditor')<CR>")
keymap({"n", "v"}, "<leader>bb", "<cmd>lua require('vscode').action('workbench.action.previousEditor')<CR>")
keymap({"n", "v"}, "<leader>bh", "<cmd>lua require('vscode').action('workbench.action.closeEditorsToTheLeft')<CR>")
keymap({"n", "v"}, "<leader>bl", "<cmd>lua require('vscode').action('workbench.action.closeEditorsToTheRight')<CR>")
keymap({"n", "v"}, "<leader>bo", "<cmd>lua require('vscode').action('workbench.action.closeOtherEditors')<CR>")
keymap({"n", "v"}, "<leader>bj1", "<cmd>lua require('vscode').action('workbench.action.openEditorAtIndex1')<CR>")
keymap({"n", "v"}, "<leader>bj2", "<cmd>lua require('vscode').action('workbench.action.openEditorAtIndex2')<CR>")
keymap({"n", "v"}, "<leader>bj3", "<cmd>lua require('vscode').action('workbench.action.openEditorAtIndex3')<CR>")
keymap({"n", "v"}, "<leader>bj4", "<cmd>lua require('vscode').action('workbench.action.openEditorAtIndex4')<CR>")
keymap({"n", "v"}, "<leader>bj5", "<cmd>lua require('vscode').action('workbench.action.openEditorAtIndex5')<CR>")
keymap({"n", "v"}, "<leader>bj6", "<cmd>lua require('vscode').action('workbench.action.openEditorAtIndex6')<CR>")
keymap({"n", "v"}, "<leader>bj7", "<cmd>lua require('vscode').action('workbench.action.openEditorAtIndex7')<CR>")
keymap({"n", "v"}, "<leader>bj8", "<cmd>lua require('vscode').action('workbench.action.openEditorAtIndex8')<CR>")
keymap({"n", "v"}, "<leader>bj9", "<cmd>lua require('vscode').action('workbench.action.openEditorAtIndex9')<CR>")

-- Folding
keymap({"n", "v"}, "za", "<cmd>lua require('vscode').action('editor.toggleFold')<CR>")
keymap({"n", "v"}, "zo", "<cmd>lua require('vscode').action('editor.unfold')<CR>")
keymap({"n", "v"}, "zc", "<cmd>lua require('vscode').action('editor.fold')<CR>")
keymap({"n", "v"}, "zm", "<cmd>lua require('vscode').action('editor.foldAll')<CR>")
keymap({"n", "v"}, "zr", "<cmd>lua require('vscode').action('editor.unfoldAll')<CR>")

keymap({"n", "v"}, "<leader>sc", "<cmd>lua require('vscode').action('workbench.action.showCommands')<CR>")

-- Window switching mappings (compatible with VS Code splits)
keymap("n", "<C-h>", "<C-w>h", opts)
keymap("n", "<C-j>", "<C-w>j", opts)
keymap("n", "<C-k>", "<C-w>k", opts)
keymap("n", "<C-l>", "<C-w>l", opts)

-- System clipboard interaction
keymap({"n", "v"}, "<leader>y", '"+y', opts)
keymap({"n", "v"}, "<leader>p", '"+p', opts)

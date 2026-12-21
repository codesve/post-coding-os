return {
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        lua_ls = {
          settings = {
            Lua = {
              workspace = {
                checkThirdParty = false,
                library = {
                  -- Add local Lua annotation directories here when needed.
                  -- The live setup points at a local Hammerspoon Spoon path; it is omitted here.
                },
              },
            },
          },
        },
      },
    },
  },
}

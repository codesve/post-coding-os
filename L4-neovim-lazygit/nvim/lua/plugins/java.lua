return {
  {
    "mfussenegger/nvim-jdtls",
    opts = function(_, opts)
      -- Inject the headless flag to avoid the macOS "not responding" warning
      if opts.full_cmd then
        local old_full_cmd = opts.full_cmd
        opts.full_cmd = function(options)
          local cmd = old_full_cmd(options)
          if cmd and cmd[1] == "java" then
            table.insert(cmd, 2, "-Djava.awt.headless=true")
          end
          return cmd
        end
      end
    end,
  },
}

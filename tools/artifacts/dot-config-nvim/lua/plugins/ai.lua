return {
  -- Make Copilot inline dismissable with <Esc> while staying in insert mode
  {
    "zbirenbaum/copilot.lua",
    opts = function(_, opts)
      opts.suggestion = vim.tbl_deep_extend("force", opts.suggestion or {}, {
        keymap = vim.tbl_extend("force", opts.suggestion and opts.suggestion.keymap or {}, {
          dismiss = "<Esc>",
        }),
      })
    end,
  },

  {
    "yetone/avante.nvim",
    optional = true,
    dependencies = {
      { "ColinKennedy/mega.cmdparse", dependencies = { "ColinKennedy/mega.logging" } },
    },
    opts = {
      -- Keep exactly one provider selection active, or switch at runtime with <leader>ap.
      -- Each provider signs in once inside Neovim with `:Avante <name> login`,
      -- where <name> is claude, chatgpt or copilot.
      provider = "claude",
      -- provider = "openai",
      -- provider = "copilot",
      providers = {
        -- Claude Pro/Max subscription.
        claude = {
          auth_type = "subscription",
          model = "claude-opus-5-5",
        },
        -- ChatGPT subscription; no OpenAI API key needed.
        openai = {
          auth_type = "subscription",
          model = "gpt-6.1-sol",
        },
        copilot = {
          model = "gpt-6-luna",
        },
      },
    },
  },
}

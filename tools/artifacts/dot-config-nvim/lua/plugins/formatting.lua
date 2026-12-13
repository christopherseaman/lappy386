return {
  -- Configure prettier for markdown with 4-space indents
  {
    "stevearc/conform.nvim",
    opts = {
      formatters = {
        prettier = {
          prepend_args = {
            "--tab-width", "4",
            "--print-width", "80",
            "--prose-wrap", "preserve",
          },
        },
      },
    },
  },
}

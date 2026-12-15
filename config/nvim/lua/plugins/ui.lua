return {
  {
    "folke/snacks.nvim",
    opts = {
      dashboard = {
        sections = {
          { section = "keys", gap = 1, padding = 1 },
          { section = "startup" },
        },
      },
      lazygit = {
        win = {
          -- Let LazyGit handle double Esc instead of switching Neovim to Normal mode.
          keys = { term_normal = false },
        },
      },
      picker = {
        sources = {
          -- Show dotfiles. Snacks defaults to hidden = false, and .git stays excluded.
          files = { hidden = true },
          grep = { hidden = true },
          grep_word = { hidden = true },
          explorer = { hidden = true },
        },
      },
    },
  },
}

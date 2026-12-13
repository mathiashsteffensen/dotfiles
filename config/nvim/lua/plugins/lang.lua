return {
  {
    "mason-org/mason.nvim",
    opts = function(_, opts)
      -- Prefer tools installed by install.sh (Homebrew and active rbenv) over Mason copies.
      opts.PATH = "append"
      local installed_by_dotfiles = { prettier = true, shfmt = true }
      opts.ensure_installed = vim.tbl_filter(function(pkg)
        return not installed_by_dotfiles[pkg]
      end, opts.ensure_installed or {})
    end,
  },

  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        -- Reuse the servers installed by install.sh instead of installing duplicates via Mason.
        bashls = { mason = false },
        cssls = { mason = false },
        dockerls = { mason = false },
        gopls = { mason = false },
        helm_ls = { mason = false },
        html = { mason = false },
        jsonls = { mason = false },
        rubocop = { mason = false },
        -- Ruby LSP supplies navigation and completion; RuboCop owns linting and formatting.
        ruby_lsp = {
          mason = false,
          init_options = {
            formatter = "none",
            enabledFeatures = { diagnostics = false },
          },
        },
        terraformls = { mason = false },
        tsc = { mason = false },
        yamlls = { mason = false },
      },
    },
  },

  {
    "stevearc/conform.nvim",
    opts = {
      formatters_by_ft = {
        bash = { "shfmt" },
        ["yaml.helm-values"] = { "prettier" },
      },
    },
  },

  {
    "nvim-treesitter/nvim-treesitter",
    opts = {
      ensure_installed = { "css" },
    },
  },
}

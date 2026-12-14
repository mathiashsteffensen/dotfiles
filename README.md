# Dotfiles

My personal dotfiles configuration for Bash, Ghostty, Kero, Zed, Neovim, gh-dash, and lazygit.

## Overview

This repository contains my Bash configuration files and scripts to manage them across different machines. It follows the standard dotfiles pattern using symbolic links and separates machine-specific configurations from the shared ones.

## Files

### Standard Configuration Files

- `.bash_profile` - Login shell configuration
- `.bashrc` - Interactive shell configuration
- `.bash_functions` - Custom helper functions
- `.inputrc` - Readline key bindings
- `.gitconfig` - Git global configuration
- `.gitignore` - Global Git ignore patterns (installed as `~/.gitignore_global`)

### Local Configuration Files (not tracked by Git)

- `.bash_profile.local` - Machine-specific login shell settings
- `.bashrc.local` - Machine-specific interactive shell settings
- `.gitconfig.local` - Machine-specific Git user settings

### Application Configuration

- `config/ghostty/config` - Ghostty terminal settings
- `config/kero/config` - Kero terminal settings
- `config/zed/settings.json` - Zed editor settings
- `config/nvim/` - LazyVim configuration, enabled extras, and pinned plugin versions
- `config/gh-dash/config.yml` - gh-dash diff pager and keybindings for tuicr and ENHANCE
- `config/lazygit/config.yml` - lazygit diff pager and keybindings for tuicr, PR merge, and New tag

## Installation

1. Clone this repository to your home directory:

   ```bash
   cd ~
   git clone git@github.com:mathiashsteffensen/dotfiles.git
   ```

2. Run the install script:

   ```bash
   cd dotfiles
   ./install.sh
   ```

3. Open a new terminal or run:
   ```bash
   source ~/.bash_profile
   ```

The installer also installs the tooling I regularly use from the terminal during my development workflow:

- [JULIA coding harness](https://github.com/mathiashsteffensen/julia-cli), updated to the latest commit on each run
- Homebrew Bash (macOS only) and `bash-completion@2`
- Ghostty, Kero, and FiraCode Nerd Font (macOS only)
- Go compiler and `gopls`
- `rbenv`, `ruby-build`, and the latest stable Ruby
- Ruby LSP via RubyGems
- lazygit
- GitHub CLI (`gh`) with the gh-dash and gh-enhance extensions, delta, and tuicr for pull request review
- lazysql
- Zed (macOS only) and Neovim text editors
- Node.js runtime
- Neovim language servers for Bash, JavaScript/TypeScript, Terraform, Dockerfiles, HTML/CSS/JSON, YAML, and Helm
- Terraform and Helm CLIs, Prettier, ripgrep, `fd`, `fzf`, and `tree-sitter-cli`

The installer links Ghostty, Kero, Zed, Neovim, and gh-dash settings under `${XDG_CONFIG_HOME:-$HOME/.config}`. It links lazygit settings into the directory that `lazygit --print-config-dir` reports; on macOS that is `~/Library/Application Support/lazygit` unless `XDG_CONFIG_HOME` is set. It installs `rbenv`, `ruby-build`, and the latest stable Ruby known to `ruby-build`, then selects it as rbenv’s global default. Zed is configured to automatically install its Ruby and Terraform extensions; TypeScript and Go support are built in. The installer also installs `gopls`, `ruby-lsp`, RuboCop, and a standalone `terraform-ls` for Neovim. Existing files and directories are backed up as `.bak` (or `.bak.1`, `.bak.2`, etc. when needed) before being replaced with symbolic links.

Kero's configuration enables a Tailscale listener on port 7373. By default, Kero permits connections from the Tailscale user who owns the machine; authorized connections can run programs as the local account.

On each run, the installer installs or updates JULIA with `go install github.com/mathiashsteffensen/julia-cli/cmd/julia@latest`. Because julia-cli is a private repository, it sets `GOPRIVATE` for that command and fetches the repository over SSH, so your SSH key must have access to it. After installation, run `julia doctor` to check the setup.

JULIA's language servers are in `config/julia/lsp.toml`. Because `~/.config/julia/config.shared.toml` also holds local secrets, the installer does not link it: it copies `lsp.toml` into that file between two marker lines and replaces that block on each run. All JULIA profiles get these servers. Run the installer again after you edit `lsp.toml`. Do not edit the block in `config.shared.toml` directly.

On Linux (tested on Ubuntu 26.04), the installer uses Homebrew in `/home/linuxbrew/.linuxbrew` and skips the macOS-only casks (Ghostty, Kero, FiraCode Nerd Font, and Zed). It starts by installing [Homebrew's Linux requirements](https://docs.brew.sh/Homebrew-on-Linux#requirements) and [ruby-build's suggested Ubuntu packages](https://github.com/rbenv/ruby-build/wiki#ubuntudebianmint) with `apt-get`, which asks for your sudo password, and it builds Ruby against Ubuntu's OpenSSL and libyaml.

### Neovim

Run `nvim .` from a project directory. Zed is the shell and Git editor when it is installed; otherwise Neovim is. Neovim uses [LazyVim](https://www.lazyvim.org/) with a custom `julia` colorscheme that matches JULIA's active theme (`amber`, `cobalt`, `violet`, `jade`, or `crimson`) and updates live when JULIA changes themes; font and font size come from the terminal.

Requires Neovim 0.11.2+ and TypeScript 7+ (which includes the native `tsc --lsp` server). The installer installs Neovim when it is missing or older than 0.11.3, plus LazyVim's CLI tools (`fd`, `fzf`, `ripgrep`, `lazygit`, and `tree-sitter-cli`), but otherwise only adds missing tools and does not upgrade existing ones; use `brew upgrade typescript` if needed. On first launch, [lazy.nvim](https://lazy.folke.io/) downloads LazyVim, its plugins, and Treesitter parsers; this needs internet access. Enabled LazyVim extras are tracked in `config/nvim/lazyvim.json` (manageable with `:LazyExtras`), and plugin revisions are tracked in `config/nvim/lazy-lock.json` (`:Lazy restore` restores them; `:Lazy update` updates them and the lockfile).

Language support uses LazyVim's language extras (`lang.ruby`, `lang.go`, `lang.typescript` with native `tsc`, `lang.terraform`, `lang.docker`, `lang.json`, `lang.yaml`, `lang.helm`, and `formatting.prettier`) plus `bashls`, `html`, and `cssls`. The servers installed by `install.sh` run directly from `PATH` (`mason = false` and `mason.nvim` `PATH = "append"`), while Mason installs supplemental tools such as `lua_ls`, `stylua`, `goimports`, `gofumpt`, `golangci-lint`, `tflint`, and `hadolint`:

| Language                            | Language server              | Save formatter                      |
| ----------------------------------- | ---------------------------- | ----------------------------------- |
| Ruby                                | `ruby-lsp` + `rubocop --lsp` | RuboCop safe autocorrection         |
| Go                                  | `gopls`                      | `goimports` + `gofumpt`             |
| JavaScript / TypeScript / JSX / TSX | TypeScript 7's native `tsc`  | Prettier                            |
| Terraform                           | `terraform-ls`               | `terraform fmt`                     |
| Dockerfile                          | `docker-langserver`          | None                                |
| HTML / CSS / JSON                   | VS Code language servers     | Prettier                            |
| YAML / Helm values                  | `yaml-language-server`       | Prettier                            |
| Helm templates                      | `helm_ls`                    | Disabled to protect template syntax |
| Bash / Shell                        | `bash-language-server`       | `shfmt`                             |

Ruby executables come from the active rbenv version, without a `bundle exec` wrapper, matching Zed's launch behavior. Install `ruby-lsp` and `rubocop` for each Ruby version you use. Ruby LSP can manage its own bundle internally. RuboCop alone owns Ruby linting and save formatting to avoid duplicate diagnostics/formatters. Prettier prefers a project's local installation when available. Helm file associations come from `helm-ls.nvim` and match Zed's `templates/**/*.tpl`, `templates/**/*.yaml`, and `templates/**/*.yml` patterns.

In Go and Ruby buffers, `T` in normal mode opens the matching test file, matching Zed's `Shift-T` shortcut: `file.go` → `file_test.go`, and `app/path/file.rb` or `lib/path/file.rb` → `specs/path/file_test.rb`. Existing test files stay open. `Space ;` opens the dashboard. Common LazyVim shortcuts (`Space` is the leader; pause after `Space` for which-key):

| Keys                                      | Action                                                      |
| ----------------------------------------- | ----------------------------------------------------------- |
| `Space e`                                 | Toggle file explorer                                        |
| `Space ff` / `Space /` / `Space fb`       | Find files / search project text / switch buffers           |
| `gd` / `gr` / `K`                         | Definition / references / documentation (with LSP attached) |
| `Space cr` / `Space ca`                   | Rename symbol / code action                                 |
| `Space cd` / `[d` / `]d`                  | Line diagnostics / previous / next diagnostic               |
| `Space gg`                                | Open lazygit                                                |
| `Ctrl-n` / `Ctrl-p` / `Ctrl-y` / `Ctrl-e` | Next / previous / accept / dismiss completion               |

`:Tutor` starts the interactive Vim tutorial; `:LazyHealth`, `:checkhealth vim.lsp`, and `:ConformInfo` diagnose plugins, language servers, and formatters. LazyVim uses Nerd Font icons (Ghostty bundles Symbols Nerd Font; other terminals need a Nerd Font or Symbols Nerd Font to display glyphs).

### Pull request review

Sign in once with `gh auth login`; gh-dash, tuicr, and ENHANCE all use that login. Run `gh dash` to see the pull requests that need your review. In the pull request list:

| Key | Action                                            |
| --- | ------------------------------------------------- |
| `T` | Review the selected PR in tuicr                   |
| `E` | Show the selected PR's checks and logs in ENHANCE |
| `d` | Show the selected PR's diff in delta              |

In tuicr, `c` comments on a line, `v` selects a range to comment on, and `:submit` posts all comments as one GitHub review: comment, approve, request changes, or draft. Quit tuicr to return to gh-dash. To skip the dashboard, run `tuicr pr <number>` in a checkout or `tuicr pr <url>` anywhere.

In ENHANCE, `h` and `l` move between the run, job, step, and log panes, and `/` searches the focused pane. `Ctrl-r` reruns the selected run or job, `o` opens the selection in the browser, and `?` lists all keys. Quit ENHANCE to return to gh-dash.

In lazygit, these keys act on the selected branch in the Local branches panel:

| Key      | Action                                                            |
| -------- | ----------------------------------------------------------------- |
| `T`      | Review the branch's PR in tuicr                                   |
| `Ctrl-m` | Merge the branch's PR with `gh pr merge`                          |
| `Ctrl-t` | New tag, moved from `T`; replaces the external diff tool key here |

The PR is the branch's open one, or else the most recent. Quit tuicr, then press Enter to return to lazygit. `Ctrl-m` asks for the merge method, which is also the confirmation; Esc cancels. It needs a terminal with the kitty keyboard protocol, such as Ghostty. In other terminals `Ctrl-m` is Enter; run the command from the `?` menu there.

## Local Configuration Management

To set up local configurations:

1. Copy any `.example` file to remove the `.example` extension
2. Customize the copied file with your machine-specific settings
3. Run the install script again to link the new files

## Structure

The configuration follows these conventions:

- Standard configs are tracked in Git
- Local configs are intentionally ignored by Git
- The install script handles backup and linking of existing files and directories
- Machine-specific overrides are loaded automatically

## Contributing

Feel free to fork and modify for your own use. If you find improvements, PRs are welcome!

## License

MIT

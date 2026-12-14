#!/usr/bin/env bash
set -e
set -o pipefail
shopt -s nullglob dotglob

function title() {
    echo ""
    echo "================================================================================"
    echo "$1"
    echo "================================================================================"
    echo ""
}

function section_end() {
    echo ""
    echo "================================================================================"
    echo ""
}

function is_macos() {
    [[ "$OSTYPE" == darwin* ]]
}

function link_config() {
    local source="$1"
    local target="$2"

    if [[ -L "$target" && "$(readlink "$target")" == "$source" ]]; then
        rm "$target"
    elif [[ -L "$target" || -e "$target" ]]; then
        local backup_path
        backup_path="$(next_available_backup_path "${target}.bak")"
        echo "Backing up existing $target to $backup_path"
        mv "$target" "$backup_path"
    fi

    echo "Linking $source -> $target"
    ln -s "$source" "$target"
}

function next_available_backup_path() {
    local requested_path="$1"
    local candidate="$requested_path"
    local suffix=1

    while [[ -e "$candidate" || -L "$candidate" ]]; do
        candidate="${requested_path}.${suffix}"
        suffix=$((suffix + 1))
    done

    printf '%s\n' "$candidate"
}

# config.shared.toml holds local secrets and JULIA has no include, so the language
# servers are copied into it between markers instead of linking the file.
function write_julia_lsp_config() {
    local source="$1"
    local target="$2"
    local begin_marker="# BEGIN dotfiles language servers (install.sh rewrites this block from config/julia/lsp.toml)"
    local end_marker="# END dotfiles language servers"
    local own_settings
    local language_servers

    touch "$target"
    own_settings="$(awk -v begin="$begin_marker" -v end="$end_marker" '
        $0 == begin { in_block = 1 }
        !in_block { print }
        $0 == end { in_block = 0 }
    ' "$target")"
    language_servers="$(cat "$source")"

    echo "Writing $source into $target"
    printf '%s\n\n%s\n%s\n%s\n' "$own_settings" "$begin_marker" "$language_servers" "$end_marker" > "$target"
}

function install_command_if_not_present() {
    local cmd_name="$1"
    local display_name="$2"
    local install_script="$3"

    if ! command -v "$cmd_name" >/dev/null 2>&1; then
        title "Installing $display_name..."
        bash -o pipefail -c "$install_script"
    fi
}

function install_brew_formula_if_not_present() {
    local formula="$1"
    local display_name="$2"

    if ! brew list --formula "$formula" >/dev/null 2>&1; then
        title "Installing $display_name..."
        brew install "$formula"
    fi
}

# LazyVim requires Neovim 0.11.2+, so an older Neovim, such as Ubuntu's 0.9.5
# package, must be replaced.
function ensure_neovim() {
    local version
    local major
    local minor

    if command -v nvim >/dev/null 2>&1; then
        version="$(nvim --version | head -n 1 | sed 's/^NVIM v//')"
        major="${version%%.*}"
        minor="${version#*.}"
        minor="${minor%%.*}"

        if (( 10#$major > 0 || 10#$minor >= 11 )); then
            return
        fi

        echo "Neovim $version is older than 0.11.3; installing a newer one."
    fi

    title "Installing Neovim..."
    if brew list --formula neovim >/dev/null 2>&1; then
        brew upgrade neovim
    else
        brew install neovim
    fi
}

function initialize_homebrew() {
    local brew_prefix

    if ! command -v brew >/dev/null 2>&1; then
        for brew_prefix in /opt/homebrew /usr/local /home/linuxbrew/.linuxbrew; do
            if [[ -x "$brew_prefix/bin/brew" ]]; then
                export PATH="$brew_prefix/bin:$PATH"
                break
            fi
        done
    fi

    if command -v brew >/dev/null 2>&1; then
        eval "$(brew shellenv)"
    fi
}

# julia-cli is a private repository, so Go must fetch it from GitHub itself, not through the
# public module proxy and checksum database. Git fetches it over SSH, so no HTTPS login is needed.
function install_or_update_julia() {
    local go_bin_dir
    local installed

    # A julia outside Go's bin directory belongs to another installer, such as the agent sandbox's
    # /usr/local/bin/julia. That VM has no GitHub SSH key, and building julia there runs out of memory.
    go_bin_dir="$(go env GOBIN)"
    go_bin_dir="${go_bin_dir:-$(go env GOPATH)/bin}"
    installed="$(command -v julia || true)"
    if [[ -n "$installed" && "$installed" != "$go_bin_dir/julia" ]]; then
        return
    fi

    title "Installing or updating JULIA..."
    GOPRIVATE="github.com/mathiashsteffensen/julia-cli" \
        GIT_CONFIG_COUNT=1 \
        GIT_CONFIG_KEY_0="url.ssh://git@github.com/.insteadOf" \
        GIT_CONFIG_VALUE_0="https://github.com/" \
        go install github.com/mathiashsteffensen/julia-cli/cmd/julia@latest
}

function install_ruby_gem_if_not_present() {
    local gem_name="$1"
    local installed_gems

    installed_gems="$(gem list --local --exact "$gem_name" 2>/dev/null)"
    if [[ "$installed_gems" != "$gem_name ("* ]]; then
        title "Installing $gem_name..."
        gem install "$gem_name" --no-document
    fi
}

# `gh extension list` needs a gh login, and the agent sandboxes have none, so it
# reports nothing there and the install runs on every setup. Check the directory
# that `gh extension install` fills instead.
function install_gh_extension_if_not_present() {
    local repository="$1"
    local name="${repository#*/}"
    local extensions_dir="${XDG_DATA_HOME:-$HOME/.local/share}/gh/extensions"

    if [[ -d "$extensions_dir/$name" ]]; then
        return
    fi

    title "Installing $repository..."
    gh extension install "$repository"
}

# Homebrew's Linux requirements (https://docs.brew.sh/Homebrew-on-Linux#requirements) and
# ruby-build's suggested Ubuntu build environment (https://github.com/rbenv/ruby-build/wiki).
function install_linux_build_packages() {
    title "Installing Linux build packages..."
    sudo apt-get update
    sudo apt-get install -y build-essential procps curl file git \
        autoconf libssl-dev libyaml-dev zlib1g-dev libffi-dev libgmp-dev rustc
}

function install_latest_ruby_if_not_present() {
    local latest_ruby
    local rbenv_root

    latest_ruby="$(rbenv install -l | awk '$0 ~ /^[0-9]+\.[0-9]+\.[0-9]+$/ { print }' | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1)"
    if [[ -z "$latest_ruby" ]]; then
        echo "Could not determine the latest Ruby version from ruby-build."
        return 1
    fi

    rbenv_root="$(rbenv root)"
    if [[ ! -d "$rbenv_root/versions/$latest_ruby" ]]; then
        title "Installing Ruby $latest_ruby..."
        if is_macos; then
            rbenv install "$latest_ruby"
        else
            # Homebrew's OpenSSL and libyaml are not on Linux's runtime library path, so build against Ubuntu's.
            RUBY_CONFIGURE_OPTS="--with-openssl-dir=/usr --with-libyaml-dir=/usr" rbenv install "$latest_ruby"
        fi
    fi

    rbenv global "$latest_ruby"
}

title "Installing development tooling..."
export PATH="${BUN_INSTALL:-$HOME/.bun}/bin:$PATH"
if ! is_macos; then
    install_linux_build_packages
fi
initialize_homebrew
install_command_if_not_present "brew" "Homebrew" 'installer="$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" && /bin/bash -c "$installer"'
initialize_homebrew
if is_macos; then
    # macOS ships Bash 3.2; Ghostty and Kero use Homebrew's Bash for bash-completion@2.
    install_brew_formula_if_not_present "bash" "Bash"
    install_command_if_not_present "ghostty" "Ghostty" "brew install --cask ghostty"
    install_command_if_not_present "kero" "Kero" "brew install --cask kero"
    if ! brew list --cask font-fira-code-nerd-font >/dev/null 2>&1; then
        title "Installing FiraCode Nerd Font..."
        brew install --cask font-fira-code-nerd-font
    fi
    install_command_if_not_present "zed" "Zed" "brew install --cask zed"
fi
install_brew_formula_if_not_present "bash-completion@2" "bash-completion@2"
install_command_if_not_present "go" "Go" "brew install go"
install_command_if_not_present "node" "Node.js" "brew install node"
# From Homebrew, not `go install`: JULIA's sandbox can run /opt/homebrew/bin but not Go's bin directory.
install_command_if_not_present "gopls" "gopls" "brew install gopls"
install_or_update_julia
install_command_if_not_present "rbenv" "rbenv" "brew install rbenv"
install_command_if_not_present "ruby-build" "ruby-build" "brew install ruby-build"
eval "$(rbenv init - --no-rehash bash)"
install_latest_ruby_if_not_present
if command -v gem >/dev/null 2>&1 && ruby -rrubygems -e 'abort if Gem::Version.new(RUBY_VERSION) < Gem::Version.new("3.0")'; then
    install_ruby_gem_if_not_present "ruby-lsp"
    install_ruby_gem_if_not_present "rubocop"
elif command -v gem >/dev/null 2>&1; then
    echo "Skipping ruby-lsp: Ruby 3.0 or newer is required."
else
    echo "Skipping ruby-lsp: RubyGems is not installed."
fi
install_command_if_not_present "lazygit" "lazygit" "brew install lazygit"
install_command_if_not_present "gh" "GitHub CLI" "brew install gh"
install_gh_extension_if_not_present "dlvhdr/gh-dash"
install_gh_extension_if_not_present "dlvhdr/gh-enhance"
install_command_if_not_present "delta" "delta" "brew install git-delta"
install_command_if_not_present "tuicr" "tuicr" "brew install tuicr"
install_command_if_not_present "lazysql" "lazysql" "brew install lazysql"
ensure_neovim
install_command_if_not_present "fd" "fd" "brew install fd"
install_command_if_not_present "fzf" "fzf" "brew install fzf"
install_command_if_not_present "tree-sitter" "tree-sitter CLI" "brew install tree-sitter-cli"
install_command_if_not_present "shellcheck" "ShellCheck" "brew install shellcheck"
install_command_if_not_present "shfmt" "shfmt" "brew install shfmt"
install_command_if_not_present "bash-language-server" "Bash language server" "brew install bash-language-server"
install_command_if_not_present "rg" "ripgrep" "brew install ripgrep"
install_command_if_not_present "tsc" "TypeScript (with native language server)" "brew install typescript"
install_command_if_not_present "terraform" "Terraform" "brew install hashicorp/tap/terraform"
install_command_if_not_present "terraform-ls" "Terraform language server" "brew install terraform-ls"
install_command_if_not_present "docker-langserver" "Dockerfile language server" "brew install dockerfile-language-server"
install_command_if_not_present "vscode-html-language-server" "HTML, CSS, and JSON language servers" "brew install vscode-langservers-extracted"
install_command_if_not_present "yaml-language-server" "YAML language server" "brew install yaml-language-server"
install_command_if_not_present "helm" "Helm" "brew install helm"
install_command_if_not_present "helm_ls" "Helm language server" "brew install helm-ls"
install_command_if_not_present "prettier" "Prettier" "brew install prettier"
section_end

DOTFILES_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"

title "Installing Bash dotfiles..."
for source in "$DOTFILES_DIR"/*; do
    [[ -f "$source" ]] || continue
    [[ "$source" == *.example ]] && continue
    [[ "$source" == *.md ]] && continue
    [[ "$source" == *.sh ]] && continue

    relative="${source#"$DOTFILES_DIR"/}"
    if [[ "$relative" == ".gitignore" ]]; then
        target="$HOME/.gitignore_global"
    else
        target="$HOME/$relative"
    fi
    link_config "$source" "$target"
done
section_end

title "Installing application configuration..."
xdg_config_dir="${XDG_CONFIG_HOME:-$HOME/.config}"
# On macOS lazygit reads ~/Library/Application Support unless XDG_CONFIG_HOME is set.
lazygit_config_dir="$(lazygit --print-config-dir)"
mkdir -p "$xdg_config_dir/ghostty" "$xdg_config_dir/kero" "$xdg_config_dir/zed" "$xdg_config_dir/gh-dash" "$xdg_config_dir/julia" "$lazygit_config_dir"
link_config "$DOTFILES_DIR/config/ghostty/config" "$xdg_config_dir/ghostty/config"
link_config "$DOTFILES_DIR/config/kero/config" "$xdg_config_dir/kero/config"
link_config "$DOTFILES_DIR/config/zed/settings.json" "$xdg_config_dir/zed/settings.json"
link_config "$DOTFILES_DIR/config/zed/keymap.json" "$xdg_config_dir/zed/keymap.json"
link_config "$DOTFILES_DIR/config/zed/tasks.json" "$xdg_config_dir/zed/tasks.json"
link_config "$DOTFILES_DIR/config/zed/go-to-test.sh" "$xdg_config_dir/zed/go-to-test.sh"
link_config "$DOTFILES_DIR/config/zed/snippets" "$xdg_config_dir/zed/snippets"
link_config "$DOTFILES_DIR/config/nvim" "$xdg_config_dir/nvim"
link_config "$DOTFILES_DIR/config/gh-dash/config.yml" "$xdg_config_dir/gh-dash/config.yml"
link_config "$DOTFILES_DIR/config/lazygit/config.yml" "$lazygit_config_dir/config.yml"
write_julia_lsp_config "$DOTFILES_DIR/config/julia/lsp.toml" "$xdg_config_dir/julia/config.shared.toml"
section_end

title "Done! Your configuration is linked."
echo "Open a new terminal or run: source ~/.bash_profile"
echo ""
echo "To set up local configurations:"
echo "1. Copy any .example file to remove the .example extension"
echo "2. Customize the copied file with your machine-specific settings"
echo "3. Run this script again to link the new files"
section_end

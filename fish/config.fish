set -q XDG_CONFIG_HOME || set -gx XDG_CONFIG_HOME "$HOME/.config"
set -q XDG_DATA_HOME || set -gx XDG_DATA_HOME "$HOME/.local/share"
set -q XDG_CACHE_HOME || set -gx XDG_CACHE_HOME "$HOME/.cache"

set -g FISH_CONFIG_DIR "$XDG_CONFIG_HOME/fish"
set -g FISH_CONFIG "$FISH_CONFIG_DIR/config.fish"

if type -q direnv
    direnv hook fish | source
end

if type -q zoxide
    zoxide init fish | source
end

for file in $FISH_CONFIG_DIR/config/*.fish
    source $file
end

if status is-interactive
    if not set -q __ABBR_TIPS_KEYS; and functions -q __abbr_tips_init
        emit abbr_tips_install
    end
end

set -gx ABBR_TIPS_PROMPT "\n[abbr] {{ .abbr }} => {{ .cmd }}"

set -gx theme_nerd_fonts yes
set -gx BIT_THEME monochrome
if test (uname) = Darwin
    set -gx COLIMA_HOME "$HOME/.config/colima"
    set -gx DOCKER_CONFIG "$HOME/.config/docker"
    # Always point Docker at the Colima socket path so shells started before
    # `colima start` do not fall back to /var/run/docker.sock.
    set -gx DOCKER_HOST "unix://$COLIMA_HOME/default/docker.sock"
end

set -l theme_file "$FISH_CONFIG_DIR/themes/kanagawa.fish"
if test -f $theme_file
    source $theme_file
end

if test -f /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.fish
    source /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.fish
end

# PATH
fish_add_path "/etc/profiles/per-user/$USER/bin"
fish_add_path "$HOME/.nix-profile/bin"
fish_add_path "$HOME/.local/bin"
if test -d /opt/homebrew/bin
    fish_add_path /opt/homebrew/bin
end
fish_add_path "$HOME/.cargo/bin"

set -gx BUN_INSTALL "$HOME/.bun"
fish_add_path "$BUN_INSTALL/bin"

if test (uname) = Darwin
    set -gx PNPM_HOME "$HOME/Library/pnpm"
else
    set -gx PNPM_HOME "$XDG_DATA_HOME/pnpm"
end
fish_add_path "$PNPM_HOME"

fish_add_path "$HOME/.deno/bin"

fish_add_path "$HOME/.local/state/home-manager/gcroots/current-home/home-path/bin"

# Omarchy paths (keep agent-accounts ahead of /usr/bin so account switching works)
if test -d /usr/share/omarchy/bin
    fish_add_path /usr/share/omarchy/bin
end
if test -d "$HOME/.gemini/antigravity-cli/bin"
    fish_add_path "$HOME/.gemini/antigravity-cli/bin"
end
if test -d "$HOME/.local/state/omarchy/agent-accounts/bin"
    fish_add_path --prepend "$HOME/.local/state/omarchy/agent-accounts/bin"
end

if type -q mise
    if status is-interactive
        mise activate fish | source
    else
        mise activate fish --shims | source
    end
end

set -gx EDITOR nvim
set -gx GIT_EDITOR nvim
set -gx VISUAL nvim

# prompt（PATH 設定より後に置く）
if status is-interactive; and type -q starship
    starship init fish | source
    # 過去のプロンプト行を ❯ だけに畳む（starship init が定義する関数）
    enable_transience
end

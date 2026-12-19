{ pkgs, ... }:
{
  # op 更新後も手動で sudo ~/.local/bin/omarchy-apply-op を実行する。
  # Nix ストアは変更せず、公式 CLI のコピーにのみ専用の実効グループを付ける。
  dotfiles.githubAuth.onePassword.opBin = "/usr/local/bin/op";
  home.file.".local/bin/omarchy-apply-op".source = pkgs.writeShellScript "omarchy-apply-op" ''
    set -euo pipefail
    export PATH=/usr/bin
    src=${pkgs._1password-cli}/bin/op
    dst=/usr/local/bin/op
    group=onepassword-cli
    if (( EUID != 0 )); then echo "Run with sudo" >&2; exit 1; fi
    if [[ -L $dst || -e $dst ]]; then
      if [[ -L $dst || ! -f $dst || $(stat -c %u:%G:%a "$dst") != 0:$group:2755 ]]; then
        echo "Refusing to replace unmanaged $dst" >&2; exit 1
      fi
      if cmp -s "$src" "$dst"; then echo "Already installed"; exit 0; fi
    fi
    if ! getent group "$group" >/dev/null; then groupadd --system "$group"; fi
    [[ $(getent group "$group" | cut -d: -f3) != 0 ]]
    tmp=$(mktemp /usr/local/bin/.op.XXXXXXXX)
    trap 'rm -f -- "$tmp"' EXIT
    install -o root -g "$group" -m 2755 "$src" "$tmp"
    cmp "$src" "$tmp"
    mv -T "$tmp" "$dst"
    stat -c '%n %U:%G %a' "$dst"
  '';
}

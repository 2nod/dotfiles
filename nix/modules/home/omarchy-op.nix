{ pkgs, ... }:
{
  # nix run .#switch 時は Home Manager 成功後に --check を一般権限で実行し、
  # 差分時のみ対話端末から Nix ストア上の固定スクリプトを sudo 実行する。
  # Nix ストアは変更せず、公式 CLI のコピーにのみ専用の実効グループ (GID >= 1000) を付ける。
  dotfiles.githubAuth.onePassword.opBin = "/usr/local/bin/op";
  home.file.".local/bin/omarchy-apply-op".source = pkgs.writeShellScript "omarchy-apply-op" ''
    set -euo pipefail
    export PATH=/usr/bin
    src=${pkgs._1password-cli}/bin/op
    dst=/usr/local/bin/op
    group=onepassword-cli
    target_gid=31002
    mode=apply
    if (( $# == 1 )) && [[ $1 == --check ]]; then
      mode=check
    elif (( $# != 0 )); then
      echo "Usage: $0 [--check]" >&2; exit 2
    fi
    if [[ $mode == check ]]; then
      entry=$(getent group "$group") || exit 1
      IFS=: read -r _ _ gid _ <<< "$entry"
      [[ $gid =~ ^[0-9]+$ ]] && (( 10#$gid >= 1000 && 10#$gid != 65534 )) || exit 1
      [[ -f $dst && ! -L $dst ]] || exit 1
      [[ $(stat -c %u:%g:%a "$dst") == 0:$gid:2755 ]] || exit 1
      cmp -s "$src" "$dst"
      exit $?
    fi
    if (( EUID != 0 )); then echo "Run with sudo" >&2; exit 1; fi
    if [[ -L $dst || -e $dst ]]; then
      if [[ -L $dst || ! -f $dst || $(stat -c %u:%G:%a "$dst") != 0:$group:2755 ]]; then
        echo "Refusing to replace unmanaged $dst" >&2; exit 1
      fi
    fi
    if ! entry=$(getent group "$group"); then
      if getent group "$target_gid" >/dev/null; then
        echo "GID $target_gid is already in use" >&2; exit 1
      fi
      groupadd -g "$target_gid" "$group"
      entry=$(getent group "$group")
    fi
    IFS=: read -r _ _ gid members <<< "$entry"
    if [[ $gid == 958 ]]; then
      if [[ -n $members ]] || getent passwd | awk -F: '$4 == 958 { found = 1 } END { exit !found }'; then
        echo "Refusing to renumber $group (gid=958 is in use)" >&2; exit 1
      fi
      if getent group "$target_gid" >/dev/null; then
        echo "GID $target_gid is already in use" >&2; exit 1
      fi
      groupmod -g "$target_gid" "$group"
      gid=$(getent group "$group" | cut -d: -f3)
    fi
    if [[ ! $gid =~ ^[0-9]+$ ]] || (( 10#$gid < 1000 || 10#$gid == 65534 )); then
      echo "Invalid GID $gid for $group (expected >= 1000 and != 65534)" >&2; exit 1
    fi
    if [[ -f $dst && ! -L $dst && $(stat -c %u:%g:%a "$dst") == 0:$gid:2755 ]] && cmp -s "$src" "$dst"; then
      echo "Already installed"; exit 0
    fi
    tmp=$(mktemp "''${dst%/*}/.op.XXXXXXXX")
    trap 'rm -f -- "$tmp"' EXIT
    install -o root -g "$group" -m 2755 "$src" "$tmp"
    cmp "$src" "$tmp"
    mv -T "$tmp" "$dst"
    stat -c '%n %U:%G (%g) %a' "$dst"
  '';
}

{ config, pkgs, ... }:
let
  polkitPolicy =
    pkgs.runCommand "com.1password.1Password.policy"
      {
        nativeBuildInputs = [ pkgs.python3 ];
        guiSrc = pkgs.unstable._1password-gui.src;
        policyOwner = "unix-user:${config.home.username}";
      }
      ''
        tar -xOf "$guiSrc" --wildcards "*/com.1password.1Password.policy.tpl" > tpl
        python3 - tpl "$policyOwner" "$out" <<'PY'
        import re, sys, xml.etree.ElementTree as ET

        tpl, owner, out = sys.argv[1:4]
        assert re.fullmatch(r"unix-user:[A-Za-z0-9._-]+", owner), owner
        tree = ET.parse(tpl)
        root = tree.getroot()
        assert root.tag == "policyconfig"
        kept = {"com.1password.1Password.unlock", "com.1password.1Password.authorizeCLI"}
        owners = 0
        for action in list(root.findall("action")):
            aid = action.get("id")
            if aid == "com.1password.1Password.authorizeSshAgent":
                root.remove(action)
                continue
            assert aid in kept, aid
            defs = action.find("defaults")
            assert defs is not None and {c.tag for c in defs} == {"allow_any", "allow_inactive", "allow_active"}
            assert all((c.text or "").strip() == "auth_self" for c in defs)
            for ann in action.findall("annotate"):
                if ann.get("key") == "org.freedesktop.policykit.owner":
                    assert (ann.text or "").strip() == "''${POLICY_OWNERS}"
                    ann.text = owner
                    owners += 1
        assert {a.get("id") for a in root.findall("action")} == kept and len(root.findall("action")) == 2
        assert owners == 1
        tree.write(out, encoding="utf-8", xml_declaration=True)
        PY
      '';
in
{
  # nix run .#switch 時は Home Manager 成功後に --check を一般権限で実行し、
  # 差分時のみ対話端末から Nix ストア上の固定スクリプトを sudo 実行する。
  # Nix ストアは変更せず、公式 CLI のコピーにのみ専用の実効グループ (GID >= 1000) を付け、
  # unlock / authorizeCLI 用の Polkit ポリシーもあわせて配置する。
  dotfiles.githubAuth.onePassword.opBin = "/usr/local/bin/op";
  home.file.".local/bin/omarchy-apply-op".source = pkgs.writeShellScript "omarchy-apply-op" ''
    set -euo pipefail
    export PATH=/usr/bin
    src=${pkgs._1password-cli}/bin/op
    dst=/usr/local/bin/op
    group=onepassword-cli
    target_gid=31002
    policy_src=${polkitPolicy}
    policy_dst=/usr/share/polkit-1/actions/com.1password.1Password.policy
    mode=apply
    if (( $# == 1 )) && [[ $1 == --check ]]; then
      mode=check
    elif (( $# != 0 )); then
      echo "Usage: $0 [--check]" >&2; exit 2
    fi
    policy_matches() {
      [[ -f $policy_dst && ! -L $policy_dst && $(stat -c %u:%g:%a "$policy_dst") == 0:0:644 ]] && cmp -s "$policy_src" "$policy_dst"
    }
    if [[ $mode == check ]]; then
      policy_matches || exit 1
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
    if [[ -L $policy_dst || -e $policy_dst ]] && ! policy_matches; then
      echo "Refusing to replace unmanaged $policy_dst" >&2; exit 1
    fi
    if [[ ! -e $policy_dst ]] && [[ ! -d ''${policy_dst%/*} || -L ''${policy_dst%/*} ]]; then
      echo "Missing or unmanaged directory ''${policy_dst%/*}" >&2; exit 1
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
    tmp=""
    trap 'if [[ -n $tmp ]]; then rm -f -- "$tmp"; fi' EXIT
    changed=0
    if [[ ! -f $dst || -L $dst || $(stat -c %u:%g:%a "$dst") != 0:$gid:2755 ]] || ! cmp -s "$src" "$dst"; then
      tmp=$(mktemp "''${dst%/*}/.op.XXXXXXXX")
      install -o root -g "$group" -m 2755 "$src" "$tmp"
      cmp "$src" "$tmp"
      mv -T "$tmp" "$dst"
      tmp=""
      stat -c '%n %U:%G (%g) %a' "$dst"
      changed=1
    fi
    if ! policy_matches; then
      tmp=$(mktemp "''${policy_dst%/*}/.com.1password.1Password.policy.XXXXXXXX")
      install -o root -g root -m 0644 "$policy_src" "$tmp"
      cmp "$policy_src" "$tmp"
      ln "$tmp" "$policy_dst"
      rm -f -- "$tmp"
      tmp=""
      stat -c '%n %U:%G %a' "$policy_dst"
      changed=1
    fi
    if (( changed == 0 )); then echo "Already installed"; fi
  '';
}

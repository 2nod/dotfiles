{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.ssh.agentHosts;

  enabled = cfg.selfHost != null;

  selfEntry =
    if enabled then
      cfg.hosts.${cfg.selfHost}
        or (throw "dotfiles.ssh.agentHosts.selfHost '${cfg.selfHost}' is not defined in dotfiles.ssh.agentHosts.hosts")
    else
      null;

  peerHosts = lib.filterAttrs (name: _: name != cfg.selfHost) cfg.hosts;
  peerNames = lib.sort (a: b: a < b) (builtins.attrNames peerHosts);

  peerPublicKeys = map (name: peerHosts.${name}.publicKey) peerNames;

  renderPeerBlock =
    name:
    let
      peer = peerHosts.${name};
    in
    ''
      Host ${name}
        HostName ${peer.tailscaleIp}
        User ${peer.user}
        IdentityFile ${selfEntry.identityFile}
        IdentitiesOnly yes
        StrictHostKeyChecking accept-new
    '';

  generatedPeersConfig =
    if enabled && peerNames != [ ] then
      pkgs.writeText "dotfiles-agent-hosts.conf" (
        "# Managed by dotfiles (nix/modules/home/ssh-agent-hosts.nix). Do not edit manually.\n\n"
        + lib.concatStringsSep "\n" (map renderPeerBlock peerNames)
      )
    else
      pkgs.writeText "dotfiles-agent-hosts.conf" "";

  syncConfigPython = pkgs.writeText "sync-ssh-agent-hosts-config.py" ''
    import os
    from pathlib import Path
    import stat
    import sys
    import tempfile

    BEGIN_MARKER = "# BEGIN dotfiles-managed agent-hosts include"
    END_MARKER = "# END dotfiles-managed agent-hosts include"
    MANAGED_FILENAME = "dotfiles-agent-hosts.conf"
    INCLUDE_LINE = f"Include ~/.ssh/config.d/{MANAGED_FILENAME}"


    def atomic_write(path: Path, text: str, mode: int = 0o600) -> None:
        tmp_fd, tmp_name = tempfile.mkstemp(prefix=f".{path.name}.tmp.", dir=str(path.parent))
        try:
            with os.fdopen(tmp_fd, "w", encoding="utf-8") as fh:
                os.fchmod(fh.fileno(), mode)
                fh.write(text)
                fh.flush()
                os.fsync(fh.fileno())
            os.replace(tmp_name, path)
        except Exception:
            try:
                os.unlink(tmp_name)
            except OSError:
                pass
            raise


    def ensure_dir(path: Path, mode: int = 0o700) -> None:
        if not path.exists():
            path.mkdir(parents=True, mode=mode, exist_ok=True)
        if stat.S_IMODE(path.stat().st_mode) != mode:
            os.chmod(path, mode)


    def main() -> int:
        if len(sys.argv) != 3:
            print(f"Usage: {sys.argv[0]} <ssh-dir> <peers-conf-file>", file=sys.stderr)
            return 2

        ssh_dir = Path(sys.argv[1])
        peers_src = Path(sys.argv[2])
        config_path = ssh_dir / "config"
        config_d = ssh_dir / "config.d"
        managed_conf = config_d / MANAGED_FILENAME
        dry_run = bool(os.environ.get("DRY_RUN"))

        desired_peers = peers_src.read_text(encoding="utf-8")
        has_peers = bool(desired_peers.strip())

        if os.path.lexists(config_path) and not config_path.exists():
            print(f"Error: {config_path} is a broken symlink; refusing to overwrite.", file=sys.stderr)
            return 1
        if config_path.exists() and config_path.is_dir():
            print(f"Error: {config_path} is a directory.", file=sys.stderr)
            return 1

        config_exists = config_path.exists()
        config_is_symlink = config_path.is_symlink()
        existing_config = config_path.read_text(encoding="utf-8") if config_exists else None
        existing_lines = existing_config.splitlines() if existing_config is not None else []

        begins = [i for i, line in enumerate(existing_lines) if line == BEGIN_MARKER]
        ends = [i for i, line in enumerate(existing_lines) if line == END_MARKER]

        if not begins and not ends:
            block_span = None
        elif len(begins) == 1 and len(ends) == 1 and begins[0] < ends[0]:
            block_span = (begins[0], ends[0])
        else:
            print(f"Error: malformed managed markers in {config_path}; refusing to modify.", file=sys.stderr)
            return 1

        if not has_peers:
            if block_span is None and not os.path.lexists(managed_conf):
                return 0
            if block_span is not None:
                start, end = block_span
                new_lines = existing_lines[:start] + existing_lines[end + 1 :]
                while new_lines and new_lines[0] == "":
                    new_lines.pop(0)
            else:
                new_lines = existing_lines
            new_config = ("\n".join(new_lines) + "\n") if new_lines else ""
            if dry_run:
                print(f"[dry-run] would remove managed SSH agent-hosts config from {ssh_dir}")
                return 0
            if os.path.lexists(managed_conf):
                managed_conf.unlink()
            if config_exists and (config_is_symlink or existing_config != new_config):
                ensure_dir(ssh_dir, 0o700)
                atomic_write(config_path, new_config, 0o600)
            elif config_exists and stat.S_IMODE(config_path.stat().st_mode) != 0o600:
                os.chmod(config_path, 0o600)
            return 0

        block = [BEGIN_MARKER, INCLUDE_LINE, END_MARKER]
        if block_span is None:
            # OpenSSH requires top-level Include before any Host/Match section.
            if existing_lines:
                new_lines = [*block, "", *existing_lines]
            else:
                new_lines = block
        else:
            start, end = block_span
            new_lines = existing_lines[:start] + block + existing_lines[end + 1 :]

        new_config = "\n".join(new_lines) + "\n"

        managed_exists = managed_conf.exists() and not managed_conf.is_symlink()
        existing_managed = managed_conf.read_text(encoding="utf-8") if managed_exists else None

        needs_conf_write = (not managed_exists) or (existing_managed != desired_peers)
        needs_config_write = (not config_exists) or config_is_symlink or (existing_config != new_config)

        if dry_run:
            if needs_conf_write or needs_config_write:
                print(f"[dry-run] would update {managed_conf} and {config_path}")
            return 0

        ensure_dir(ssh_dir, 0o700)
        ensure_dir(config_d, 0o700)

        if needs_conf_write:
            atomic_write(managed_conf, desired_peers, 0o600)
        elif stat.S_IMODE(managed_conf.stat().st_mode) != 0o600:
            os.chmod(managed_conf, 0o600)

        if needs_config_write:
            atomic_write(config_path, new_config, 0o600)
        elif stat.S_IMODE(config_path.stat().st_mode) != 0o600:
            os.chmod(config_path, 0o600)

        return 0


    if __name__ == "__main__":
        raise SystemExit(main())
  '';

  syncConfigScript = pkgs.writeShellScript "sync-ssh-agent-hosts-config" ''
    set -euo pipefail
    exec ${pkgs.python3}/bin/python3 ${syncConfigPython} "$@"
  '';

  hostSubmodule = lib.types.submodule {
    options = {
      os = lib.mkOption {
        type = lib.types.enum [
          "darwin"
          "omarchy"
          "linux"
        ];
        description = "OS / distribution class of this agent host.";
      };
      system = lib.mkOption {
        type = lib.types.str;
        description = "Nix system tuple (e.g. aarch64-darwin, x86_64-linux).";
      };
      user = lib.mkOption {
        type = lib.types.str;
        description = "SSH / OS login username on this host.";
      };
      githubUser = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Optional GitHub username when different from OS user.";
      };
      tailscaleIp = lib.mkOption {
        type = lib.types.str;
        description = "Tailscale IPv4 address used for peer SSH.";
      };
      identityFile = lib.mkOption {
        type = lib.types.str;
        description = "Private key path on this host when initiating outbound SSH.";
      };
      publicKey = lib.mkOption {
        type = lib.types.str;
        description = "Public key string authorized on all other agent hosts.";
      };
    };
  };
in
{
  options.dotfiles.ssh.agentHosts = {
    selfHost = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Key in dotfiles.ssh.agentHosts.hosts representing this machine.";
    };

    hosts = lib.mkOption {
      type = lib.types.attrsOf hostSubmodule;
      default = { };
      description = "Registry of always-on agent hosts for mutual SSH discovery and authorization.";
    };

    extraAuthorizedKeys = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Additional hub/operator public keys authorized on this host (e.g. muse-agent).";
    };

    configSyncScript = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = syncConfigScript;
      description = "Executable wrapper for testing ~/.ssh/config agent-hosts sync.";
    };
  };

  config = lib.mkIf enabled {
    dotfiles.ssh.authorizedKeys = cfg.extraAuthorizedKeys ++ peerPublicKeys;

    home.activation.syncSshAgentHostsConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      ${syncConfigScript} "${config.home.homeDirectory}/.ssh" "${generatedPeersConfig}"
    '';
  };
}

{
  config,
  lib,
  pkgs,
  profile ? { },
  ...
}:
let
  cfg = config.dotfiles.githubAuth.onePassword;
  isLinux = pkgs.stdenv.hostPlatform.isLinux;
  isOmarchy = profile.omarchy or false;

  keychainHelper = pkgs.runCommandCC "gh-keychain" { } ''
    mkdir -p "$out/bin"
    substitute ${./gh-keychain.c} helper.c --replace-fail '@op@' '${pkgs._1password-cli}/bin/op'
    $CC -Wno-deprecated-declarations helper.c -framework Security -o "$out/bin/gh-keychain"
  '';

  resolverPython = pkgs.writeText "gh-op-exec.py" ''
    import hashlib
    import os
    from pathlib import Path
    import shutil
    import stat
    import subprocess
    import sys
    import tempfile
    import time

    REAL_GH = os.environ.get("DOTFILES_GH_AUTH_REAL_GH") or ${builtins.toJSON "${pkgs.gh}/bin/gh"}
    DEFAULT_OP_BIN = ${builtins.toJSON (if cfg.opBin != null then cfg.opBin else "")}
    DEFAULT_SECRET_REF = ${builtins.toJSON cfg.secretRef}
    KEYCHAIN = ${
      builtins.toJSON (
        if pkgs.stdenv.hostPlatform.isDarwin then "${keychainHelper}/bin/gh-keychain" else ""
      )
    }
    ENCRYPTED_SA = ${if isOmarchy then "True" else "False"}
    DEFAULT_SA_TOKEN_FILE = ${builtins.toJSON cfg.serviceAccountTokenFile}
    DEFAULT_CACHE_TTL = ${toString cfg.cacheTtlSeconds}
    REQUIRE_FINE_GRAINED = ${if cfg.requireFineGrainedPat then "True" else "False"}
    ALLOW_GH_AUTH_LOGIN = ${if cfg.allowGhAuthLogin then "True" else "False"}

    BYPASS_FIRST_ARGS = frozenset(
        {"--version", "-v", "version", "--help", "-h", "help", "completion"}
    )


    def fail(msg: str, code: int = 1) -> int:
        print(f"gh-op-auth: {msg}", file=sys.stderr)
        return code


    def get_secret_ref() -> str:
        return os.environ.get("DOTFILES_GH_AUTH_SECRET_REF") or DEFAULT_SECRET_REF


    def get_cache_ttl() -> int:
        raw = os.environ.get("DOTFILES_GH_AUTH_CACHE_TTL")
        if raw is None or raw == "":
            return DEFAULT_CACHE_TTL
        try:
            val = int(raw)
        except ValueError:
            return DEFAULT_CACHE_TTL
        return max(0, val)


    def get_sa_token_file() -> Path:
        raw = os.environ.get("DOTFILES_GH_AUTH_SA_TOKEN_FILE") or DEFAULT_SA_TOKEN_FILE
        return Path(os.path.expanduser(raw))


    def resolve_op_bin() -> str | None:
        override = os.environ.get("DOTFILES_GH_AUTH_OP_BIN")
        if override:
            return override if os.access(override, os.X_OK) else None
        if DEFAULT_OP_BIN and os.access(DEFAULT_OP_BIN, os.X_OK):
            return DEFAULT_OP_BIN
        for candidate in ("/opt/homebrew/bin/op", "/usr/local/bin/op"):
            if os.access(candidate, os.X_OK):
                return candidate
        return shutil.which("op")


    def resolve_cache_dir() -> Path:
        override = os.environ.get("DOTFILES_GH_AUTH_CACHE_DIR")
        if override:
            return Path(override)
        euid = os.geteuid()
        xdg_runtime = os.environ.get("XDG_RUNTIME_DIR")
        if xdg_runtime and Path(xdg_runtime).is_dir():
            return Path(xdg_runtime) / "dotfiles-gh-auth"
        run_user = Path(f"/run/user/{euid}")
        if run_user.is_dir():
            try:
                if run_user.stat().st_uid == euid:
                    return run_user / "dotfiles-gh-auth"
            except OSError:
                pass
        tmpdir = os.environ.get("TMPDIR")
        if tmpdir and Path(tmpdir).is_dir():
            return Path(tmpdir) / f"dotfiles-gh-auth-{euid}"
        xdg_cache = os.environ.get("XDG_CACHE_HOME") or str(Path.home() / ".cache")
        return Path(xdg_cache) / "dotfiles-gh-auth"


    def ensure_secure_dir(path: Path) -> None:
        euid = os.geteuid()
        if os.path.lexists(path):
            st = os.lstat(path)
            if stat.S_ISLNK(st.st_mode) or not stat.S_ISDIR(st.st_mode):
                raise RuntimeError(f"cache directory {path} is not a regular directory")
            if st.st_uid != euid:
                raise RuntimeError(f"cache directory {path} is not owned by current user")
            if stat.S_IMODE(st.st_mode) != 0o700:
                os.chmod(path, 0o700)
        else:
            path.mkdir(parents=True, mode=0o700, exist_ok=True)
            os.chmod(path, 0o700)


    def cache_file_path(cache_dir: Path, secret_ref: str) -> Path:
        digest = hashlib.sha256(secret_ref.encode("utf-8")).hexdigest()[:16]
        return cache_dir / f"token-{digest}.cache"


    def validate_github_token(token: str) -> str:
        token = token.rstrip("\r\n")
        if not token or any(ch.isspace() for ch in token):
            raise RuntimeError("fetched GitHub token is empty or contains whitespace")
        if REQUIRE_FINE_GRAINED and not token.startswith("github_pat_"):
            raise RuntimeError(
                "fetched token is not a GitHub fine-grained PAT "
                "(expected 'github_pat_' prefix); refusing to authenticate"
            )
        return token


    def read_cached_token(cache_file: Path, ttl: int) -> str | None:
        if ttl <= 0 or not os.path.lexists(cache_file):
            return None
        euid = os.geteuid()
        try:
            st = os.lstat(cache_file)
        except OSError:
            return None
        if stat.S_ISLNK(st.st_mode) or not stat.S_ISREG(st.st_mode):
            return None
        if st.st_uid != euid or stat.S_IMODE(st.st_mode) != 0o600:
            return None
        age = time.time() - st.st_mtime
        if age < 0 or age >= ttl:
            return None
        try:
            raw = cache_file.read_text(encoding="utf-8")
            return validate_github_token(raw)
        except (OSError, RuntimeError):
            return None


    def atomic_write_secret(path: Path, value: str) -> None:
        tmp_fd, tmp_name = tempfile.mkstemp(prefix=".token.", dir=str(path.parent))
        try:
            with os.fdopen(tmp_fd, "w", encoding="utf-8") as fh:
                os.fchmod(fh.fileno(), 0o600)
                fh.write(value)
                fh.flush()
                os.fsync(fh.fileno())
            os.replace(tmp_name, path)
        except Exception:
            try:
                os.unlink(tmp_name)
            except OSError:
                pass
            raise


    def encrypted_sa_token() -> str:
        cred = Path(DEFAULT_SA_TOKEN_FILE)
        try:
            for path, mode in [(cred.parent, stat.S_IFDIR | 0o700), (cred, stat.S_IFREG | 0o600)]:
                meta = path.lstat()
                if meta.st_uid != os.geteuid() or meta.st_mode != mode:
                    raise RuntimeError("unsafe encrypted credential permissions")
            proc = subprocess.run(
                ["/usr/bin/systemd-creds", "--user", "--name=hermes-op", "decrypt", "-", "-"],
                input=cred.read_bytes(), capture_output=True, timeout=15, check=True,
                env={"PATH": "/usr/bin"},
            )
            value = proc.stdout.decode("ascii").rstrip("\r\n")
        except (OSError, subprocess.SubprocessError, UnicodeError):
            raise RuntimeError("cannot load encrypted credential") from None
        if not value.startswith("ops_") or any(ch.isspace() for ch in value):
            raise RuntimeError("invalid encrypted credential")
        return value


    def load_service_account_token() -> str:
        env_token = os.environ.get("OP_SERVICE_ACCOUNT_TOKEN", "").rstrip("\r\n")
        if env_token:
            if any(ch.isspace() for ch in env_token):
                raise RuntimeError("OP_SERVICE_ACCOUNT_TOKEN contains whitespace")
            return env_token

        if ENCRYPTED_SA and not os.environ.get("DOTFILES_GH_AUTH_SA_TOKEN_FILE"):
            return encrypted_sa_token()
        token_file = get_sa_token_file()
        if not os.path.lexists(token_file):
            raise RuntimeError(
                f"1Password service account token file not found: {token_file}\n"
                f"Create it with chmod 600 (see INSTALLS.md)."
            )
        if not token_file.exists():
            raise RuntimeError(f"1Password service account token path is a broken symlink: {token_file}")
        st = token_file.stat()
        if not stat.S_ISREG(st.st_mode):
            raise RuntimeError(f"1Password service account token path is not a regular file: {token_file}")
        if st.st_uid != os.geteuid():
            raise RuntimeError(f"1Password service account token file is not owned by current user: {token_file}")
        mode = stat.S_IMODE(st.st_mode)
        if mode & 0o077:
            raise RuntimeError(
                f"1Password service account token file {token_file} has insecure permissions ({oct(mode)}); "
                f"run: chmod 600 '{token_file}'"
            )
        raw = token_file.read_text(encoding="utf-8").rstrip("\r\n")
        if not raw or any(ch.isspace() for ch in raw):
            raise RuntimeError(f"1Password service account token file is empty or invalid: {token_file}")
        return raw


    def login_keychain_token() -> str:
        # SSH and GUI sessions have separate keychain lock states. Only run
        # the fixed GitHub reader in the current console user's GUI domain.
        import ctypes
        import hmac
        import plistlib
        import pwd
        import secrets
        import socket

        uid = os.getuid()
        if not uid or os.stat('/dev/console').st_uid != uid:
            raise RuntimeError('login Keychain: console user unavailable')
        domain = f'gui/{uid}'
        label = 'local.agents.github.' + secrets.token_hex(8)
        ctl = '/bin/launchctl'
        base = Path(pwd.getpwuid(uid).pw_dir) / '.cache'
        child = (
            'import os,socket,sys; s=socket.socket(socket.AF_UNIX); '
            's.connect(sys.argv[1]); s.sendall(os.environ.pop("CHECK").encode()); '
            'os.dup2(s.fileno(),1); os.execve(sys.argv[2],[sys.argv[2],"github"],{})'
        )
        with tempfile.TemporaryDirectory(dir=base, prefix='gh-') as d, socket.socket(socket.AF_UNIX) as listener:
            path = d + '/s'
            listener.bind(path)
            listener.listen(1)
            listener.settimeout(10)
            nonce = secrets.token_hex(24)
            job = dict(Label=label, RunAtLoad=True, EnvironmentVariables={'CHECK': nonce},
                       ProgramArguments=['/usr/bin/python3', '-I', '-c', child, path, KEYCHAIN],
                       StandardOutPath='/dev/null', StandardErrorPath='/dev/null')
            p = Path(d) / 'job.plist'
            p.write_bytes(plistlib.dumps(job))
            subprocess.run([ctl, 'bootstrap', domain, str(p)], env={}, capture_output=True, check=True, timeout=10)
            try:
                with listener.accept()[0] as conn:
                    conn.settimeout(28)
                    u, g = ctypes.c_uint(), ctypes.c_uint()
                    if (ctypes.CDLL(None).getpeereid(conn.fileno(), ctypes.byref(u), ctypes.byref(g))
                            or u.value != uid
                            or not hmac.compare_digest(conn.recv(48, socket.MSG_WAITALL), nonce.encode())):
                        raise RuntimeError('login Keychain: unexpected peer')
                    data = conn.recv(8192, socket.MSG_WAITALL)
                    if not data or len(data) >= 8192:
                        raise RuntimeError('login Keychain: GitHub credential unavailable')
                    return validate_github_token(data.decode('ascii'))
            finally:
                subprocess.run([ctl, 'bootout', domain + '/' + label], env={}, capture_output=True, check=True, timeout=10)


    def fetch_from_onepassword(secret_ref: str) -> str:
        if KEYCHAIN and not os.environ.get("DOTFILES_GH_AUTH_SA_TOKEN_FILE"):
            if secret_ref != "op://Agents/GitHub/token" or os.environ.get("DOTFILES_GH_AUTH_OP_BIN"):
                raise RuntimeError("login Keychain: unexpected authentication override")
            try:
                return login_keychain_token()
            except (OSError, subprocess.SubprocessError, UnicodeError):
                raise RuntimeError("login Keychain: GitHub credential unavailable") from None
        use_encrypted = ENCRYPTED_SA and not os.environ.get("DOTFILES_GH_AUTH_SA_TOKEN_FILE")
        if use_encrypted and secret_ref != DEFAULT_SECRET_REF:
            raise RuntimeError("unexpected reference for encrypted credential")
        op_bin = DEFAULT_OP_BIN if use_encrypted else resolve_op_bin()
        if not op_bin:
            raise RuntimeError("1Password CLI ('op') not found on PATH or configured location")

        sa_token = load_service_account_token()

        op_env: dict[str, str] = {"OP_SERVICE_ACCOUNT_TOKEN": sa_token}
        for key in (
            "HOME",
            "PATH",
            "XDG_CONFIG_HOME",
            "XDG_CACHE_HOME",
            "TMPDIR",
            "HTTP_PROXY",
            "HTTPS_PROXY",
            "NO_PROXY",
            "http_proxy",
            "https_proxy",
            "no_proxy",
            "SSL_CERT_FILE",
            "NIX_SSL_CERT_FILE",
        ):
            val = os.environ.get(key)
            if val is not None:
                op_env[key] = val

        try:
            proc = subprocess.run(
                [op_bin, "read", "--no-newline", secret_ref],
                env=op_env,
                capture_output=True,
                text=True,
                timeout=20,
                check=False,
            )
        except subprocess.TimeoutExpired as exc:
            raise RuntimeError(f"timed out reading {secret_ref} from 1Password") from exc
        except OSError as exc:
            raise RuntimeError(f"failed to execute {op_bin}: {exc}") from exc

        if proc.returncode != 0:
            err = (proc.stderr or "").strip().replace(sa_token, "<redacted>")
            detail = f": {err}" if err else ""
            raise RuntimeError(f"failed to read {secret_ref} via op (exit {proc.returncode}){detail}")

        return validate_github_token(proc.stdout)


    def resolve_github_token(*, force_refresh: bool = False) -> str:
        secret_ref = get_secret_ref()
        ttl = get_cache_ttl()
        cache_dir = resolve_cache_dir()
        cache_file = cache_file_path(cache_dir, secret_ref)

        if not force_refresh:
            cached = read_cached_token(cache_file, ttl)
            if cached is not None:
                return cached

        token = fetch_from_onepassword(secret_ref)
        if ttl > 0:
            ensure_secure_dir(cache_dir)
            atomic_write_secret(cache_file, token)
        elif os.path.lexists(cache_file):
            try:
                cache_file.unlink()
            except OSError:
                pass
        return token


    def should_bypass_gh(args: list[str]) -> bool:
        if not args:
            return True
        if args[0] in BYPASS_FIRST_ARGS:
            return True
        if len(args) >= 2 and args[0] == "auth" and args[1] == "logout":
            return True
        return False


    def is_blocked_gh_login(args: list[str]) -> bool:
        if ALLOW_GH_AUTH_LOGIN or os.environ.get("DOTFILES_GH_AUTH_ALLOW_LOGIN") == "1":
            return False
        return len(args) >= 2 and args[0] == "auth" and args[1] == "login"


    def main(argv: list[str]) -> int:
        if len(argv) < 2:
            return fail("missing mode (--gh, --exec, or --refresh)", 2)

        mode = argv[1]
        rest = argv[2:]
        force_refresh = os.environ.get("DOTFILES_GH_AUTH_REFRESH") == "1"

        if mode == "--refresh":
            if rest:
                return fail("--refresh takes no arguments", 2)
            try:
                resolve_github_token(force_refresh=True)
            except RuntimeError as exc:
                return fail(str(exc), 1)
            print("Refreshed GitHub token cache from 1Password.")
            return 0

        if mode == "--gh":
            if should_bypass_gh(rest):
                os.execv(REAL_GH, [REAL_GH, *rest])
            if is_blocked_gh_login(rest):
                return fail(
                    "interactive 'gh auth login' is disabled on this agent host "
                    "(uses 1Password fine-grained PAT). "
                    "Set DOTFILES_GH_AUTH_ALLOW_LOGIN=1 to override.",
                    2,
                )
            existing = os.environ.get("GH_TOKEN", "")
            if existing and not force_refresh:
                os.execv(REAL_GH, [REAL_GH, *rest])
            try:
                token = resolve_github_token(force_refresh=force_refresh)
            except RuntimeError as exc:
                return fail(str(exc), 1)
            os.environ["GH_TOKEN"] = token
            os.execv(REAL_GH, [REAL_GH, *rest])

        if mode == "--exec":
            if not rest:
                return fail("usage: gh-with-token <command> [args...]", 2)
            existing = os.environ.get("GH_TOKEN", "")
            if not existing or force_refresh:
                try:
                    token = resolve_github_token(force_refresh=force_refresh)
                except RuntimeError as exc:
                    return fail(str(exc), 1)
                os.environ["GH_TOKEN"] = token
            os.execvp(rest[0], rest)

        return fail(f"unknown mode: {mode}", 2)


    if __name__ == "__main__":
        raise SystemExit(main(sys.argv))
  '';

  execWithTokenScript = pkgs.writeShellScript "gh-op-exec" ''
    set -euo pipefail
    exec ${pkgs.python3}/bin/python3 ${resolverPython} "$@"
  '';

  wrappedGh = pkgs.symlinkJoin {
    name = "gh-1password-${pkgs.gh.version}";
    paths = [ pkgs.gh ];
    postBuild = ''
      rm "$out/bin/gh"
      printf '%s\n' \
        '#!${pkgs.runtimeShell}' \
        'exec ${execWithTokenScript} --gh "$@"' \
        > "$out/bin/gh"
      chmod +x "$out/bin/gh"
    '';
    meta.mainProgram = "gh";
  };

  ghWithTokenBin = pkgs.writeShellScriptBin "gh-with-token" ''
    exec ${execWithTokenScript} --exec "$@"
  '';

  ghAuthRefreshBin = pkgs.writeShellScriptBin "gh-auth-refresh" ''
    exec ${execWithTokenScript} --refresh "$@"
  '';
in
{
  # 常駐エージェント機向けの GitHub CLI (gh) 認証モジュール。
  #
  # 既定では無効（personal / work プロファイルでは通常の pkgs.gh のみ配置）。
  # 有効化すると、1Password Service Account 経由で fine-grained PAT を取得し、
  # gh 実行時のみ GH_TOKEN として注入するラッパーに差し替える。
  # 取得失敗時は keyring へフォールバックせず fail-closed で終了する。
  options.dotfiles.githubAuth.onePassword = {
    enable = lib.mkEnableOption "1Password-backed fine-grained PAT injection for gh";

    secretRef = lib.mkOption {
      type = lib.types.str;
      default = "op://Agents/GitHub/token";
      description = "fine-grained PAT を保存した 1Password の secret reference（op://Vault/Item/field）。";
    };

    serviceAccountTokenFile = lib.mkOption {
      type = lib.types.str;
      default =
        if isOmarchy then
          "${config.home.homeDirectory}/.local/share/hermes-op/hermes-op.cred"
        else
          "${config.xdg.configHome}/agent-host/op-service-account-token";
      description = "1Password Service Account トークンを配置するローカルファイル（chmod 600、Git 管理外）。";
    };

    cacheTtlSeconds = lib.mkOption {
      type = lib.types.ints.unsigned;
      default = 3600;
      description = "取得済み PAT のローカルキャッシュ有効期間（秒）。0 でキャッシュ無効。";
    };

    requireFineGrainedPat = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "取得したトークンが github_pat_ プレフィックスであることを必須にする。";
    };

    allowGhAuthLogin = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "常駐機上で誤って OAuth で gh auth login することを許可するか。";
    };

    opBin = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = if isLinux then "${pkgs._1password-cli}/bin/op" else null;
      description = "1Password CLI (op) のパス。null の場合は /opt/homebrew/bin/op と PATH を探索する。";
    };

    wrappedGh = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = wrappedGh;
      description = "1Password 認証ラッパー付き gh パッケージ（git credential helper / テスト用）。";
    };

    execWithTokenScript = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = execWithTokenScript;
      description = "トークン解決・注入スクリプト（テスト用）。";
    };
  };

  config = lib.mkMerge [
    (lib.mkIf (!cfg.enable) {
      home.packages = [ pkgs.gh ];
    })
    (lib.mkIf cfg.enable {
      home.packages = [
        wrappedGh
        ghWithTokenBin
        ghAuthRefreshBin
      ]
      ++ lib.optionals (isLinux && !isOmarchy) [
        pkgs._1password-cli
      ];
    })
  ];
}

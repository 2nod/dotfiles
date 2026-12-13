{
  config,
  lib,
  user,
  ...
}:
let
  cfg = config.dotfiles.security;
in
{
  options.dotfiles.security.sshHardening = {
    enable = lib.mkEnableOption "public-key-only SSH access for the profile user";
    tailscaleOnly = lib.mkEnableOption "restricting SSH clients to Tailscale address ranges";
  };

  options.dotfiles.security.firewall = {
    enable = lib.mkEnableOption "the macOS application firewall";
    enableStealthMode = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "アプリケーションファイアウォールのステルスモードを有効にするか。";
    };
  };

  config.services.openssh = lib.mkIf cfg.sshHardening.enable {
    # Remote Login のオン・オフは macOS 側で管理する。
    extraConfig = ''
      PubkeyAuthentication yes
      PasswordAuthentication no
      KbdInteractiveAuthentication no
      PermitRootLogin no
      AllowUsers ${user}
    ''
    + lib.optionalString cfg.sshHardening.tailscaleOnly ''
      Match Address *,!100.64.0.0/10,!fd7a:115c:a1e0::/48
        DenyUsers *
      Match all
    '';
  };

  config.networking.applicationFirewall = lib.mkIf cfg.firewall.enable {
    enable = true;
    blockAllIncoming = false;
    allowSigned = true;
    allowSignedApp = true;
    inherit (cfg.firewall) enableStealthMode;
  };
}
